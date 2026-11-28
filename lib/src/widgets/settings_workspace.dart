import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gakujo_theme/gakujo_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../gakujo_app_settings.dart';
import 'settings_sections.dart';

enum SettingsSectionId {
  login,
  portal,
  downloads,
  notifications,
  integrations,
  sync,
  savedData,
  about,
}

class SettingsPageSection {
  const SettingsPageSection({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.child,
    this.onShown,
  });

  final SettingsSectionId id;
  final String title;
  final String subtitle;
  final IconData icon;
  final Widget child;
  final VoidCallback? onShown;
}

class SettingsWorkspace extends StatefulWidget {
  const SettingsWorkspace({
    super.key,
    required this.sections,
    required this.initialSection,
    required this.onSelected,
  });

  static const wideBreakpoint = 1000.0;
  static const searchKey = ValueKey('settings-search');
  static const sidebarKey = ValueKey('settings-sidebar');
  static const paneKey = ValueKey('settings-pane');
  static const highlightKey = ValueKey('settings-search-highlight');

  final List<SettingsPageSection> sections;
  final SettingsSectionId? initialSection;
  final ValueChanged<SettingsSectionId> onSelected;

  @override
  State<SettingsWorkspace> createState() => SettingsWorkspaceState();
}

typedef _SettingLabel = ({String title, String subtitle, Element element});
typedef _SearchResult = ({SettingsSectionId section, String? label});

class SettingsWorkspaceState extends State<SettingsWorkspace> {
  final _search = TextEditingController();
  final _searchFocus = FocusNode(debugLabel: 'Settings search');
  final _sidebarRows = FocusScopeNode(
    debugLabel: 'Settings navigation rows',
    traversalEdgeBehavior: TraversalEdgeBehavior.parentScope,
  );
  final _viewport = GlobalKey();
  final _sectionBodies = {
    for (final section in SettingsSectionId.values) section: GlobalKey(),
  };
  final _accordion = {
    for (final section in SettingsSectionId.values)
      section: ExpansibleController(),
  };
  late SettingsSectionId _selected =
      widget.initialSection ?? widget.sections.first.id;
  bool _selectedInSession = false;
  List<_SearchResult> _results = const [];
  Rect? _highlight;
  Timer? _highlightTimer;
  int _revealRevision = 0;

  bool _wide = false;
  bool get _searching => _search.text.trim().isNotEmpty;

  SettingsPageSection _section(SettingsSectionId id) =>
      widget.sections.firstWhere((section) => section.id == id);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && (_wide || widget.initialSection != null)) {
        _section(_selected).onShown?.call();
      }
    });
  }

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    _sidebarRows.dispose();
    _highlightTimer?.cancel();
    for (final controller in _accordion.values) {
      controller.dispose();
    }
    super.dispose();
  }

  void _remember(SettingsPageSection section) {
    _selectedInSession = true;
    widget.onSelected(section.id);
    section.onShown?.call();
  }

  void _select(SettingsSectionId id) {
    _revealRevision++;
    if (_selected != id) {
      if (!_sidebarRows.hasFocus) FocusScope.of(context).unfocus();
      setState(() => _selected = id);
      _remember(_section(id));
    }
    _clearHighlight();
  }

  void _clearHighlight() {
    _highlightTimer?.cancel();
    if (_highlight != null) setState(() => _highlight = null);
  }

  /// Opens the same section in the sidebar or accordion before revealing a control.
  Future<void> reveal(SettingsSectionId id, GlobalKey target) {
    if (_searching) _clearSearch();
    return _reveal(id, () => target.currentContext, highlight: false);
  }

  KeyEventResult handlePageKey(FocusNode node, KeyEvent event) {
    if (!_wide) return KeyEventResult.ignored;
    const find = SingleActivator(LogicalKeyboardKey.keyF, control: true);
    if (find.accepts(event, HardwareKeyboard.instance)) {
      _searchFocus.requestFocus();
      return KeyEventResult.handled;
    }
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (_searching && event.logicalKey == LogicalKeyboardKey.escape) {
      _clearSearch();
      _searchFocus.requestFocus();
      return KeyEventResult.handled;
    }
    if (!node.hasPrimaryFocus) return KeyEventResult.ignored;
    final direction = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowDown => TraversalDirection.down,
      LogicalKeyboardKey.arrowUp => TraversalDirection.up,
      _ => null,
    };
    if (direction == null) return KeyEventResult.ignored;
    _moveSidebarFocus(direction);
    return KeyEventResult.handled;
  }

  void _moveSidebarFocus(TraversalDirection direction) {
    final current = _sidebarRows.focusedChild;
    if (_sidebarRows.hasFocus && current != null) {
      current.focusInDirection(direction);
      return;
    }
    if (_sidebarRows.traversalDescendants.isEmpty) return;
    final policy = FocusTraversalGroup.of(_sidebarRows.context!);
    final target = direction == TraversalDirection.down
        ? policy.findFirstFocus(_sidebarRows, ignoreCurrentFocus: true)
        : policy.findLastFocus(_sidebarRows, ignoreCurrentFocus: true);
    if (target != null) {
      FocusTraversalPolicy.defaultTraversalRequestFocusCallback(target);
    }
  }

  Future<void> _reveal(
    SettingsSectionId id,
    BuildContext? Function() locate, {
    required bool highlight,
  }) async {
    final expandedAccordion = !_wide && !_accordion[id]!.isExpanded;
    if (_wide) {
      _select(id);
    } else {
      _accordion[id]!.expand();
    }
    final revision = ++_revealRevision;
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    await _waitForLayout(expandedAccordion && !reducedMotion);
    if (!mounted || revision != _revealRevision) return;
    final target = locate();
    if (target == null ||
        !target.mounted ||
        ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    final nested = ExpansibleController.maybeOf(target);
    if (nested != null && !nested.isExpanded) {
      nested.expand();
      await _waitForLayout(!reducedMotion);
      if (!mounted || !target.mounted || revision != _revealRevision) return;
    }
    await Scrollable.ensureVisible(
      target,
      duration: reducedMotion
          ? Duration.zero
          : const Duration(milliseconds: 240),
      curve: Curves.easeOut,
      alignment: .08,
    );
    if (!mounted ||
        !target.mounted ||
        revision != _revealRevision ||
        !highlight ||
        !_wide) {
      return;
    }
    final viewport = _viewport.currentContext?.findRenderObject();
    final item = target.findRenderObject();
    if (viewport is! RenderBox ||
        item is! RenderBox ||
        !viewport.hasSize ||
        !item.hasSize) {
      return;
    }
    final origin = item.localToGlobal(Offset.zero, ancestor: viewport);
    final bounds = (origin & item.size)
        .inflate(4)
        .intersect(Offset.zero & viewport.size);
    if (bounds.isEmpty) return;
    setState(() => _highlight = bounds);
    _highlightTimer = Timer(const Duration(milliseconds: 700), _clearHighlight);
  }

  Future<void> _waitForLayout(bool expanding) async {
    await WidgetsBinding.instance.endOfFrame;
    if (expanding) {
      await Future<void>.delayed(settingsExpansionDuration);
      await WidgetsBinding.instance.endOfFrame;
    }
  }

  void _searchChanged(String value) {
    _revealRevision++;
    _clearHighlight();
    final terms = _searchText(value)
        .split(' ')
        .where((word) => word.isNotEmpty);
    final matches = <_SearchResult>[];
    if (terms.isNotEmpty) {
      bool matchesTerms(String text) {
        final normalized = _searchText(text);
        return terms.every(normalized.contains);
      }

      for (final section in widget.sections) {
        final labels = _labels(section.id);
        final settings = labels.where(
          (label) =>
              matchesTerms('${section.title} ${label.title} ${label.subtitle}'),
        );
        if (settings.isNotEmpty) {
          matches.addAll(
            settings.map((label) => (section: section.id, label: label.title)),
          );
        } else if (matchesTerms('${section.title} ${section.subtitle}')) {
          matches.add((section: section.id, label: null));
        }
      }
    }
    setState(() => _results = matches);
  }

  void _clearSearch() {
    _search.clear();
    _searchChanged('');
  }

  void _openResult(_SearchResult result) {
    _clearSearch();
    FocusScope.of(context).unfocus();
    unawaited(
      _reveal(
        result.section,
        () => result.label == null
            ? _sectionBodies[result.section]?.currentContext
            : _labels(result.section)
                  .where((label) => label.title == result.label)
                  .firstOrNull
                  ?.element,
        highlight: result.label != null,
      ),
    );
  }

  // Discover controls in the mounted section bodies, including its closed
  // expansion tiles. The same widget provides both the text and scroll target.
  List<_SettingLabel> _labels(SettingsSectionId section) {
    final labels = <String, _SettingLabel>{};
    void visit(Element element) {
      final widget = element.widget;
      final (title, subtitle) = switch (widget) {
        SettingsSubheading(:final title) => (title, ''),
        InputDecorator(:final decoration) => (
          decoration.labelText ?? _widgetText(decoration.label),
          '',
        ),
        ListTile(:final title, :final subtitle) => (
          _widgetText(title),
          _widgetText(subtitle),
        ),
        FilterChip(:final label) => (_widgetText(label), ''),
        ButtonStyleButton() => (_firstText(element), ''),
        _ => (null, ''),
      };
      if (title != null && title.isNotEmpty) {
        labels.putIfAbsent(
          title,
          () => (title: title, subtitle: subtitle ?? '', element: element),
        );
      }
      element.visitChildren(visit);
    }

    _sectionBodies[section]?.currentContext?.visitChildElements(visit);
    return labels.values.toList();
  }

  Widget _body(SettingsPageSection section) =>
      KeyedSubtree(key: _sectionBodies[section.id], child: section.child);

  Widget _narrow() => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (index, section) in widget.sections.indexed) ...[
              if (index > 0) const Divider(height: 1),
              SettingsExpansionSection(
                title: section.title,
                subtitle: section.subtitle,
                icon: section.icon,
                controller: _accordion[section.id],
                initiallyExpanded:
                    section.id == _selected &&
                    (_selectedInSession || widget.initialSection != null),
                onExpansionChanged: (expanded) {
                  if (!expanded) return;
                  _selected = section.id;
                  _remember(section);
                },
                child: _body(section),
              ),
            ],
          ],
        ),
      ),
    ),
  );

  Widget _sidebar(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final surface = GakujoSurfaceTheme.of(context);
    return SizedBox(
      key: SettingsWorkspace.sidebarKey,
      width: 232,
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          border: Border(right: BorderSide(color: colors.outlineVariant)),
        ),
        child: GakujoFrostedSurface(
          chrome: true,
          color: colors.surfaceContainerLow.withValues(
            alpha: surface.windowBackdrop ? .82 : 1,
          ),
          child: CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                  _moveSidebarFocus(TraversalDirection.down),
              const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                  _moveSidebarFocus(TraversalDirection.up),
              if (_searching)
                const SingleActivator(LogicalKeyboardKey.escape): _clearSearch,
            },
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 16, 12, 8),
                  child: TextField(
                    key: SettingsWorkspace.searchKey,
                    controller: _search,
                    focusNode: _searchFocus,
                    onChanged: _searchChanged,
                    onSubmitted: (_) {
                      if (_results.isNotEmpty) _openResult(_results.first);
                    },
                    decoration: InputDecoration(
                      hintText: '設定を検索',
                      prefixIcon: const Icon(LucideIcons.search, size: 16),
                      isDense: true,
                      suffixIcon: _searching
                          ? GakujoIconButton(
                              tooltip: '検索をクリア',
                              icon: const Icon(LucideIcons.x, size: 16),
                              onPressed: _clearSearch,
                            )
                          : null,
                    ),
                  ),
                ),
                Expanded(
                  child: FocusTraversalGroup(
                    child: FocusScope(
                      node: _sidebarRows,
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                        children: [
                          if (!_searching)
                            for (final section in widget.sections)
                              _navigationTile(
                                context,
                                title: Text(
                                  section.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                icon: section.icon,
                                selected: section.id == _selected,
                                onTap: () => _select(section.id),
                              )
                          else
                            for (final result in _results)
                              _navigationTile(
                                context,
                                title: _resultTitle(result, colors),
                                onTap: () => _openResult(result),
                              ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _resultTitle(_SearchResult result, ColorScheme colors) {
    final section = _section(result.section);
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: result.label == null ? section.title : '${section.title} › ',
            style: TextStyle(color: colors.onSurfaceVariant),
          ),
          if (result.label case final label?) TextSpan(text: label),
        ],
      ),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );
  }

  Widget _navigationTile(
    BuildContext context, {
    required Widget title,
    required VoidCallback onTap,
    IconData? icon,
    bool selected = false,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return SizedBox(
      height: 40,
      child: ListTile(
        autofocus: selected,
        dense: true,
        visualDensity: VisualDensity.standard,
        contentPadding: const EdgeInsets.symmetric(horizontal: 10),
        minVerticalPadding: 0,
        minTileHeight: 40,
        minLeadingWidth: 16,
        horizontalTitleGap: 8,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        selected: selected,
        selectedTileColor: colors.onSurface.withValues(alpha: .08),
        focusColor: colors.primary.withValues(alpha: .12),
        leading: icon == null
            ? null
            : Icon(
                icon,
                size: 18,
                color: selected ? colors.primary : colors.onSurfaceVariant,
              ),
        titleTextStyle: theme.textTheme.bodyMedium?.copyWith(
          color: colors.onSurface,
        ),
        title: title,
        onTap: onTap,
      ),
    );
  }

  Widget _heading(BuildContext context, SettingsPageSection section) {
    final theme = Theme.of(context);
    return Semantics(
      header: true,
      child: Row(
        children: [
          Icon(
            section.icon,
            size: 22,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(section.title, style: theme.textTheme.titleLarge),
          ),
        ],
      ),
    );
  }

  Widget _scrollPane(Widget child) => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(32, 24, 32, 32),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: SizedBox(width: double.infinity, child: child),
      ),
    ),
  );

  Widget _searchPane(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    if (_results.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(LucideIcons.search, size: 20, color: colors.onSurfaceVariant),
            const SizedBox(height: 8),
            Text('該当なし', style: theme.textTheme.bodyMedium),
          ],
        ),
      );
    }
    final groups = <SettingsSectionId, List<_SearchResult>>{};
    for (final result in _results) {
      (groups[result.section] ??= []).add(result);
    }
    return _scrollPane(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final MapEntry(key: id, value: results) in groups.entries) ...[
            _heading(context, _section(id)),
            const SizedBox(height: 10),
            for (final result in results)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: colors.onSurface,
                    padding: EdgeInsets.zero,
                  ),
                  onPressed: () => _openResult(result),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(4),
                      color: colors.primary.withValues(alpha: .10),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 3,
                      ),
                      child: Text(result.label ?? _section(id).subtitle),
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 20),
          ],
        ],
      ),
    );
  }

  Widget _widePane(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sidebar(context),
        Expanded(
          child: Material(
            key: SettingsWorkspace.paneKey,
            color: theme.scaffoldBackgroundColor,
            child: Stack(
              key: _viewport,
              fit: StackFit.expand,
              children: [
                for (final section in widget.sections)
                  Offstage(
                    offstage: _searching || section.id != _selected,
                    child: TickerMode(
                      enabled: !_searching && section.id == _selected,
                      child: ExcludeFocus(
                        excluding: _searching || section.id != _selected,
                        child: NotificationListener<UserScrollNotification>(
                          onNotification: (_) {
                            _clearHighlight();
                            return false;
                          },
                          child: _scrollPane(
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _heading(context, section),
                                const SizedBox(height: 20),
                                _body(section),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                if (_searching)
                  _searchPane(context)
                else if (_highlight case final bounds?)
                  Positioned.fromRect(
                    rect: bounds,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        key: SettingsWorkspace.highlightKey,
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primary.withValues(
                            alpha: .08,
                          ),
                          border: Border.all(color: theme.colorScheme.primary),
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      _wide = constraints.maxWidth >= SettingsWorkspace.wideBreakpoint;
      return _wide
          ? _widePane(context)
          : Material(
              color: Theme.of(context).scaffoldBackgroundColor,
              child: _narrow(),
            );
    },
  );
}

String? _widgetText(Widget? widget) =>
    widget is Text ? widget.data ?? widget.textSpan?.toPlainText() : null;

String? _firstText(Element element) {
  final text = _widgetText(element.widget);
  if (text != null) return text;
  String? childText;
  element.visitChildren((child) => childText ??= _firstText(child));
  return childText;
}

String _searchText(String value) => normalizeGakujoSearchText(
  String.fromCharCodes(
    value.runes.map(
      (code) => code >= 0x3041 && code <= 0x3096 ? code + 0x60 : code,
    ),
  ),
);
