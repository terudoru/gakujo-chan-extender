import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gakujo_theme/gakujo_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'dialog_empty_state.dart';
import 'settings_card.dart';
import 'settings_picker_row.dart';
import 'settings_search.dart';
import 'phone_dialog.dart';
import 'settings_sections.dart';
import 'settings_segments.dart';

enum SettingsSectionId {
  login,
  portal,
  coursework,
  downloads,
  notifications,
  calendar,
  sync,
  about,
}

class SettingsPageSection {
  const SettingsPageSection({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.child,
    this.startsGroup = false,
    this.onShown,
  });

  final SettingsSectionId id;
  final String title;
  final String subtitle;
  final bool startsGroup;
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
    this.actions = const [],
  });

  static const wideBreakpoint = 1000.0;
  static const searchKey = ValueKey('settings-search');
  static const listKey = ValueKey('settings-section-list');
  static const sidebarKey = ValueKey('settings-sidebar');
  static const paneKey = ValueKey('settings-pane');
  static const highlightKey = ValueKey('settings-search-highlight');

  final List<SettingsPageSection> sections;
  final SettingsSectionId? initialSection;
  final ValueChanged<SettingsSectionId> onSelected;
  final List<Widget> actions;

  @override
  State<SettingsWorkspace> createState() => SettingsWorkspaceState();
}

typedef _SettingLabel = ({
  String title,
  String subtitle,
  Element element,
  List<Element> rows,
  Element? headingGroup,
});
typedef _SearchResult = ({
  SettingsSectionId section,
  String? label,
  Element? target,
});

class SettingsWorkspaceState extends State<SettingsWorkspace> {
  final _search = TextEditingController();
  final _searchFocus = FocusNode(debugLabel: 'Settings search');
  final _pageFocus = FocusNode(debugLabel: 'Settings page', skipTraversal: true);
  final _listScroll = ScrollController(keepScrollOffset: false);
  double _listOffset = 0;
  final _sidebarRows = FocusScopeNode(
    debugLabel: 'Settings navigation rows',
    traversalEdgeBehavior: TraversalEdgeBehavior.parentScope,
  );
  final _viewport = GlobalKey();
  final _paneScroll = ScrollController(keepScrollOffset: false);
  final _sectionOffsets = <SettingsSectionId, double>{};
  int _scrollRevision = 0;
  bool _restoringOffset = false;
  List<String> _searchTerms = const [];
  final _sectionBodies = {
    for (final section in SettingsSectionId.values) section: GlobalKey(),
  };
  final _searchFieldKey = GlobalKey();
  late SettingsSectionId _selected =
      widget.initialSection ?? widget.sections.first.id;
  bool _sectionOpen = false;
  List<_SearchResult> _results = const [];
  Set<BuildContext> _visibleResults = const {};
  Rect? _highlight;
  Timer? _highlightTimer;
  int _revealRevision = 0;

  bool _wide = false;
  bool _phone = false;
  bool _keyboardNavigation = false;
  bool _animatePane = false;
  bool get _searching => _searchTerms.isNotEmpty;

  SettingsPageSection _section(SettingsSectionId id) =>
      widget.sections.firstWhere((section) => section.id == id);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _wide && !_sectionOpen) {
        _section(_selected).onShown?.call();
      }
    });
  }

  @override
  void didUpdateWidget(SettingsWorkspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_searching) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _searching) _refreshResults();
      });
    }
  }

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    _pageFocus.dispose();
    _listScroll.dispose();
    _sidebarRows.dispose();
    _paneScroll.dispose();
    _highlightTimer?.cancel();
    super.dispose();
  }

  void _remember(SettingsPageSection section) {
    widget.onSelected(section.id);
    section.onShown?.call();
  }

  void _select(SettingsSectionId id, {bool animate = true}) {
    _animatePane = animate;
    _revealRevision++;
    if (_selected != id || (!_wide && !_sectionOpen)) {
      _saveSectionOffset();
      if (!_sidebarRows.hasFocus) _pageFocus.requestFocus();
      if (!_wide && _listScroll.hasClients) _listOffset = _listScroll.offset;
      setState(() {
        _selected = id;
        _sectionOpen = true;
        if (!_wide) _sectionOffsets.remove(id);
      });
      _restorePaneOffset();
      _remember(_section(id));
    }
    _clearHighlight();
  }

  void _clearHighlight() {
    _highlightTimer?.cancel();
    if (_highlight != null) setState(() => _highlight = null);
  }

  /// Opens the section and scrolls to the control.
  Future<void> reveal(SettingsSectionId id, GlobalKey target) {
    if (_searching) _clearSearch();
    return _reveal(id, () => target.currentContext, highlight: false);
  }

  KeyEventResult handlePageKey(FocusNode node, KeyEvent event) {
    final mac = defaultTargetPlatform == TargetPlatform.macOS;
    final find = SingleActivator(
      LogicalKeyboardKey.keyF,
      control: !mac,
      meta: mac,
    );
    if (find.accepts(event, HardwareKeyboard.instance)) {
      if (!_wide) {
        if (_sectionOpen) _backToList();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_listScroll.hasClients) _listScroll.jumpTo(0);
        });
      }
      _searchFocus.requestFocus();
      return KeyEventResult.handled;
    }
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.escape &&
        ModalRoute.of(context)?.isCurrent == true) {
      if (_wide && _searching) {
        _clearSearch();
        _searchFocus.requestFocus();
      } else {
        unawaited(Navigator.of(context).maybePop());
      }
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
    _select(id, animate: false);
    final revision = ++_revealRevision;
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || revision != _revealRevision) return;
    final target = locate();
    if (target == null ||
        !target.mounted ||
        ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    await Scrollable.ensureVisible(
      target,
      duration: Duration.zero,
      alignment: .08,
    );
    if (!mounted ||
        !target.mounted ||
        revision != _revealRevision ||
        !highlight) {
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
    final rect = origin & item.size;
    final padded = target.widget is SettingsSubheading
        ? Rect.fromLTRB(
            rect.left - 8,
            rect.top - 6,
            rect.right + 8,
            rect.bottom + 6,
          )
        : rect.inflate(4);
    final bounds = padded.intersect(Offset.zero & viewport.size);
    if (bounds.isEmpty) return;
    setState(() => _highlight = bounds);
    _highlightTimer = Timer(const Duration(milliseconds: 700), _clearHighlight);
  }

  void _searchChanged(String value) {
    final normalized = settingsSearchText(value);
    final terms = normalized.isEmpty ? const <String>[] : normalized.split(' ');
    if (listEquals(terms, _searchTerms)) return;
    _revealRevision++;
    _clearHighlight();
    final wasSearching = _searching;
    if (!wasSearching) _saveSectionOffset();
    _searchTerms = terms;
    _refreshResults(force: true);
    if (_searching || wasSearching) _restorePaneOffset();
  }

  void _saveSectionOffset() {
    if ((_wide || _sectionOpen) &&
        !_searching &&
        !_restoringOffset &&
        _paneScroll.hasClients) {
      _sectionOffsets[_selected] = _paneScroll.offset;
    }
  }

  void _restorePaneOffset() {
    final revision = ++_scrollRevision;
    _restoringOffset = true;
    final offset = _searching ? 0.0 : _sectionOffsets[_selected] ?? 0.0;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || revision != _scrollRevision) return;
      _restoringOffset = false;
      if (_paneScroll.hasClients) {
        _paneScroll.jumpTo(
          offset.clamp(0.0, _paneScroll.position.maxScrollExtent),
        );
      }
    });
  }

  void _refreshResults({bool force = false}) {
    final terms = _searchTerms;
    final matches = <_SearchResult>[];
    final visible = <BuildContext>{};
    if (terms.isNotEmpty) {
      for (final section in widget.sections) {
        final sectionText = compactSettingsLabel(section.title);
        final remaining = terms
            .where((term) => !sectionText.contains(term))
            .toList();
        final titles = <String>{};
        for (final label in _labels(section.id)) {
          // Keep field boundaries even when the label itself contains spaces.
          late final title = compactSettingsLabel(label.title);
          late final subtitle = compactSettingsLabel(label.subtitle);
          if (!remaining.every(
            (term) => title.contains(term) || subtitle.contains(term),
          )) {
            continue;
          }
          if (titles.add(label.title)) {
            matches.add((
              section: section.id,
              label: label.title,
              target: label.element,
            ));
          }
          visible.addAll(label.rows);
          if (label.headingGroup case final group?) visible.add(group);
        }
        if (titles.isEmpty &&
            remaining.every(compactSettingsLabel(section.subtitle).contains)) {
          matches.add((section: section.id, label: null, target: null));
        }
      }
    }
    if (!force &&
        listEquals(matches, _results) &&
        setEquals(visible, _visibleResults)) {
      return;
    }
    setState(() {
      _results = matches;
      _visibleResults = visible;
    });
  }

  void _clearSearch() {
    _search.clear();
    _searchChanged('');
  }

  void _openResult(_SearchResult result) {
    _clearSearch();
    FocusScope.of(context).unfocus();
    unawaited(
      _reveal(result.section, () {
        if (result.label == null) {
          return _sectionBodies[result.section]?.currentContext;
        }
        if (result.target case final target? when target.mounted) return target;
        return _labels(result.section)
            .where((label) => label.title == result.label)
            .firstOrNull
            ?.element;
      }, highlight: result.label != null),
    );
  }

  // The same mounted widget provides both the search text and scroll target.
  List<_SettingLabel> _labels(SettingsSectionId section) {
    final labels = <_SettingLabel>[];
    void visit(Element element, List<Element> rows, (Element, Widget)? group) {
      final widget = element.widget;
      if (widget is SettingsSearchRow) rows = [...rows, element];
      if (widget case SettingsSearchColumn(heading: final heading?)) {
        group = (element, heading);
      }
      final (title, subtitle) = switch (widget) {
        SettingsSubheading(:final title, :final searchAlias) => (
          title,
          searchAlias,
        ),
        SettingsPickerRow(:final label, :final searchAlias, :final value) => (
          label,
          '$searchAlias ${value ?? ''}',
        ),
        InputDecorator(:final decoration) => (
          decoration.labelText ?? _widgetText(decoration.label),
          '',
        ),
        SettingsNavigationRow(:final label, :final subtitle) => (
          label,
          subtitle ?? '',
        ),
        ListTile(:final title, :final subtitle) => (
          _widgetText(title),
          _widgetText(subtitle),
        ),
        SettingsSegment(:final label) => (label, ''),
        FilterChip(:final label) => (_widgetText(label), ''),
        InputChip(:final label) => (_widgetText(label), ''),
        ButtonStyleButton() => (_firstText(element), ''),
        _ => (null, ''),
      };
      if (title != null && title.isNotEmpty) {
        labels.add((
          title: title,
          subtitle: subtitle ?? '',
          element: element,
          rows: rows,
          headingGroup: identical(widget, group?.$2) ? group?.$1 : null,
        ));
      }
      if (widget is! SettingsPickerRow && widget is! SettingsNavigationRow) {
        element.visitChildren((child) => visit(child, rows, group));
      }
    }

    _sectionBodies[section]?.currentContext?.visitChildElements(
      (child) => visit(child, const [], null),
    );
    return labels;
  }

  Widget _body(SettingsPageSection section) => ListTileTheme(
    data: ListTileTheme.of(context).copyWith(
      minTileHeight: _phone ? 48 : 40,
      titleTextStyle: Theme.of(context).textTheme.bodyMedium
          ?.copyWith(color: Theme.of(context).colorScheme.onSurface),
      subtitleTextStyle: Theme.of(context).textTheme.bodySmall
          ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
    ),
    child: KeyedSubtree(key: _sectionBodies[section.id], child: section.child),
  );

  Widget _searchField() => KeyedSubtree(
    key: _searchFieldKey,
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
        filled: true,
        fillColor: settingsCardColor(context),
        enabledBorder: const OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(gakujoControlRadius)),
          borderSide: BorderSide.none,
        ),
        prefixIcon: const Icon(LucideIcons.search, size: 16),
        isDense: !_phone,
        suffixIconConstraints: _phone
            ? const BoxConstraints.tightFor(width: 48, height: 48)
            : null,
        suffixIcon: _searching
            ? GakujoIconButton(
                tooltip: '検索をクリア',
                icon: const Icon(LucideIcons.x, size: 16),
                onPressed: _clearSearch,
              )
            : null,
      ),
    ),
  );

  void _backToList() {
    _pageFocus.requestFocus();
    _revealRevision++;
    _clearHighlight();
    setState(() => _sectionOpen = false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_listScroll.hasClients) return;
      _listScroll.jumpTo(
        _listOffset.clamp(0.0, _listScroll.position.maxScrollExtent),
      );
    });
  }

  Widget _narrowList() {
    final groups = <List<SettingsPageSection>>[];
    for (final section in widget.sections) {
      if (groups.isEmpty || section.startsGroup) groups.add([]);
      groups.last.add(section);
    }
    return SingleChildScrollView(
      key: SettingsWorkspace.listKey,
      controller: _listScroll,
      padding: EdgeInsets.fromLTRB(_phone ? 16 : 24, 12, _phone ? 16 : 24, 32),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 16,
            children: [
              _searchField(),
              if (_searching)
                if (_results.isEmpty)
                  const DialogEmptyState(
                    icon: LucideIcons.search,
                    message: '該当なし',
                  )
                else
                  SettingsCard(
                    child: Column(
                      children: [
                        for (final (index, result) in _results.indexed) ...[
                          if (index > 0) const SettingsHairline(),
                          _navigationTile(
                            context,
                            title: _resultTitle(
                              result,
                              Theme.of(context).colorScheme,
                            ),
                            onTap: () => _openResult(result),
                          ),
                        ],
                      ],
                    ),
                  )
              else
                for (final group in groups)
                  SettingsCard(
                    child: Column(
                      children: [
                        for (final (index, section) in group.indexed) ...[
                          if (index > 0) const SettingsHairline(),
                          SettingsNavigationRow(
                            label: section.title,
                            subtitle: section.subtitle,
                            icon: section.icon,
                            onTap: () => _select(section.id),
                          ),
                        ],
                      ],
                    ),
                  ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sidebar(BuildContext context, double availableWidth) {
    final colors = Theme.of(context).colorScheme;
    final fontSize = Theme.of(context).textTheme.bodyMedium?.fontSize ?? 14;
    final scale = MediaQuery.textScalerOf(context).scale(fontSize) / fontSize;
    return SizedBox(
      key: SettingsWorkspace.sidebarKey,
      width: math.min(232 * scale.clamp(1.0, 1.6), availableWidth - 560),
      child: Material(
        color: settingsBackground(context),
        child: Listener(
          onPointerDown: (_) {
            if (_keyboardNavigation) {
              setState(() => _keyboardNavigation = false);
            }
          },
          child: Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: (_, event) {
              if (!_keyboardNavigation) {
                setState(() => _keyboardNavigation = true);
              }
              return KeyEventResult.ignored;
            },
            child: CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                    _moveSidebarFocus(TraversalDirection.down),
                const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                    _moveSidebarFocus(TraversalDirection.up),
                if (_searching)
                  const SingleActivator(LogicalKeyboardKey.escape):
                      _clearSearch,
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 16, 12, 8),
                    child: _searchField(),
                  ),
                  Expanded(
                    child: FocusTraversalGroup(
                      policy: WidgetOrderTraversalPolicy(),
                      child: FocusScope(
                        node: _sidebarRows,
                        child: ListView(
                          key: ValueKey(_searchTerms),
                          padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                          children: [
                            if (!_searching)
                              for (final section in widget.sections) ...[
                                if (section.startsGroup)
                                  const SizedBox(height: 12),
                                _navigationTile(
                                  context,
                                  title: Text(section.title),
                                  icon: section.icon,
                                  selected: section.id == _selected,
                                  onTap: () => _select(section.id),
                                ),
                              ]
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
    return _SettingsNavigationFocus(
      keyboardNavigation: _keyboardNavigation,
      child: AnimatedContainer(
        duration: gakujoMotionOf(context),
        curve: gakujoMotionCurve,
        decoration: BoxDecoration(
          color: colors.primary.withValues(alpha: selected ? .12 : 0),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: ListTile(
            autofocus: selected,
            dense: true,
            visualDensity: VisualDensity.standard,
            contentPadding: const EdgeInsets.symmetric(horizontal: 10),
            minVerticalPadding: 6,
            minTileHeight: _phone ? 48 : 40,
            minLeadingWidth: 16,
            horizontalTitleGap: 8,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
            selected: selected,
            focusColor: Colors.transparent,
            leading: icon == null
                ? null
                : Icon(
                    icon,
                    size: 18,
                    color: selected ? colors.primary : colors.onSurfaceVariant,
                  ),
            titleTextStyle: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurface,
              fontWeight: selected ? FontWeight.w600 : null,
            ),
            title: title,
            onTap: onTap,
          ),
        ),
      ),
    );
  }

  Widget _heading(BuildContext context, SettingsPageSection section) {
    final theme = Theme.of(context);
    return Semantics(
      header: true,
      child: Row(
        children: [
          Icon(section.icon, size: 22, color: theme.colorScheme.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              section.title,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _scrollPane(Widget child) => SingleChildScrollView(
    controller: _paneScroll,
    padding: _wide
        ? const EdgeInsets.fromLTRB(32, 24, 32, 32)
        : EdgeInsets.fromLTRB(_phone ? 16 : 24, 12, _phone ? 16 : 24, 32),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: SizedBox(width: double.infinity, child: child),
      ),
    ),
  );

  // Keep settings in the same render tree as the query changes. Filtering
  // preserves field focus, controllers, and in-progress actions.
  Widget _sectionPane(
    BuildContext context,
    SettingsPageSection section,
    Map<SettingsSectionId, bool> groups,
    List<String> terms,
  ) {
    final matches = groups.containsKey(section.id);
    final visible = _wide && _searching
        ? matches
        : section.id == _selected && (_wide || _sectionOpen);
    return Offstage(
      key: ValueKey(section.id),
      offstage: !visible,
      child: TickerMode(
        enabled: visible,
        child: ExcludeFocus(
          excluding: !visible,
          child: SettingsSearchScope(
            terms: matches ? terms : const [],
            visible: _visibleResults,
            showAll: !matches || groups[section.id]!,
            child: GakujoFadeIn(
              active: _animatePane && !_searching && visible,
              offset: 0,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_wide) ...[
                    _heading(context, section),
                    SizedBox(height: _searching ? 10 : 16),
                  ],
                  _body(section),
                  if (_searching) const SizedBox(height: 20),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _pane(BuildContext context) {
    final theme = Theme.of(context);
    final groups = <SettingsSectionId, bool>{};
    if (_searching) {
      for (final result in _results) {
        groups[result.section] = result.label == null;
      }
    }
    final terms = _searchTerms;
    return Material(
      key: SettingsWorkspace.paneKey,
      color: settingsBackground(context),
      child: Stack(
        key: _viewport,
        fit: StackFit.expand,
        children: [
          NotificationListener<UserScrollNotification>(
            onNotification: (_) {
              _clearHighlight();
              return false;
            },
            child: SettingsScrollFade(
              child: _scrollPane(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final section in widget.sections)
                      _sectionPane(context, section, groups, terms),
                  ],
                ),
              ),
            ),
          ),
          if (_searching && groups.isEmpty)
            const DialogEmptyState(icon: LucideIcons.search, message: '該当なし'),
          if (_highlight case final bounds?)
            Positioned.fromRect(
              rect: bounds,
              child: IgnorePointer(
                child: DecoratedBox(
                  key: SettingsWorkspace.highlightKey,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primary.withValues(alpha: .08),
                    border: Border.all(color: theme.colorScheme.primary),
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      _phone = isGakujoPhone(context);
      final wasWide = _wide;
      _wide =
          !_phone && constraints.maxWidth >= SettingsWorkspace.wideBreakpoint;
      if (wasWide && !_wide) _sectionOpen = !_searching;
      final showList = !_wide && !_sectionOpen;
      return PopScope(
        canPop: _wide || (!_sectionOpen && !_searching),
        onPopInvokedWithResult: (didPop, _) {
          if (didPop || _wide) return;
          if (_sectionOpen) {
            _backToList();
          } else if (_searching) {
            _searchFocus.unfocus();
            _clearSearch();
          }
        },
        child: Scaffold(
          backgroundColor: settingsBackground(context),
          appBar: AppBar(
            backgroundColor: settingsBackground(context),
            shape: const Border(),
            leading: GakujoIconButton(
              icon: const Icon(LucideIcons.arrowLeftDir),
              iconSize: 20,
              tooltip: !_wide && _sectionOpen ? '戻る' : '閉じる',
              onPressed: () => Navigator.of(context).maybePop(),
            ),
            title: Text(
              !_wide && _sectionOpen ? _section(_selected).title : '設定',
            ),
            actions: widget.actions,
          ),
          body: SafeArea(
            top: false,
            child: Focus(
              focusNode: _pageFocus,
              onKeyEvent: handlePageKey,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_wide) _sidebar(context, constraints.maxWidth),
                  Expanded(
                    key: const ValueKey('settings-content'),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Offstage(offstage: showList, child: _pane(context)),
                        if (showList) SettingsScrollFade(child: _narrowList()),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

String? _widgetText(Widget? widget) => switch (widget) {
  SettingsSearchLabel(:final text) => text,
  Text(:final data, :final textSpan) => data ?? textSpan?.toPlainText(),
  _ => null,
};

String? _firstText(Element element) {
  final text = _widgetText(element.widget);
  if (text != null) return text;
  String? childText;
  element.visitChildren((child) => childText ??= _firstText(child));
  return childText;
}

// A focus fill resembles selection; reserve the outline for keyboard navigation.
class _SettingsNavigationFocus extends StatefulWidget {
  const _SettingsNavigationFocus({
    required this.keyboardNavigation,
    required this.child,
  });

  final bool keyboardNavigation;
  final Widget child;

  @override
  State<_SettingsNavigationFocus> createState() =>
      _SettingsNavigationFocusState();
}

class _SettingsNavigationFocusState extends State<_SettingsNavigationFocus> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    onFocusChange: (focused) => setState(() => _focused = focused),
    child: DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: _focused && widget.keyboardNavigation
            ? Border.all(color: Theme.of(context).colorScheme.primary, width: 2)
            : null,
      ),
      child: widget.child,
    ),
  );
}
