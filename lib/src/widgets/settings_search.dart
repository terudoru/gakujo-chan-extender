import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:gakujo_theme/gakujo_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../gakujo_app_settings.dart';
import 'phone_dialog.dart';
import 'settings_card.dart';

InputDecoration settingsSearchDecoration(
  BuildContext context, {
  String? label,
  String? hint,
  required VoidCallback? onClear,
}) {
  final phone = isGakujoPhone(context);
  return InputDecoration(
    labelText: label,
    hintText: hint,
    filled: true,
    fillColor: settingsCardColor(context),
    enabledBorder: const OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(gakujoControlRadius)),
      borderSide: BorderSide.none,
    ),
    isDense: !phone,
    prefixIcon: const Icon(LucideIcons.search, size: 16),
    suffixIconConstraints: phone
        ? const BoxConstraints.tightFor(width: 48, height: 48)
        : null,
    suffixIcon: onClear == null
        ? null
        : GakujoIconButton(
            tooltip: '検索をクリア',
            icon: const Icon(LucideIcons.x, size: 16),
            onPressed: onClear,
          ),
  );
}

/// Filters presentation while leaving the original settings and their state mounted.
class SettingsSearchScope extends InheritedWidget {
  const SettingsSearchScope({
    super.key,
    required this.terms,
    required this.visible,
    required this.showAll,
    required super.child,
  });

  final List<String> terms;
  final Set<BuildContext> visible;
  final bool showAll;

  static SettingsSearchScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SettingsSearchScope>();

  @override
  bool updateShouldNotify(SettingsSearchScope oldWidget) =>
      showAll != oldWidget.showAll ||
      !listEquals(terms, oldWidget.terms) ||
      !setEquals(visible, oldWidget.visible);
}

class SettingsSearchRow extends StatelessWidget {
  SettingsSearchRow({required this.child})
    : super(key: child.key == null ? null : ObjectKey(child.key));

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final search = SettingsSearchScope.maybeOf(context);
    return Visibility(
      visible:
          search == null ||
          search.showAll ||
          _SearchGroup.showsAll(context) ||
          search.visible.contains(context),
      maintainState: true,
      child: child,
    );
  }
}

enum _ColumnLayout { plain, cards, rows }

/// Rows may also be arranged into a single setting with a shared heading.
class SettingsSearchColumn extends StatelessWidget {
  const SettingsSearchColumn({
    super.key,
    required this.children,
    this.heading,
    this.mainAxisSize = MainAxisSize.max,
    this.spacing = 0,
    this.crossAxisAlignment = CrossAxisAlignment.stretch,
  }) : _layout = _ColumnLayout.plain;

  /// Splits [children] into cards at each [settingsCardBreak].
  const SettingsSearchColumn.cards({super.key, required this.children})
    : heading = null,
      mainAxisSize = MainAxisSize.max,
      spacing = 16,
      crossAxisAlignment = CrossAxisAlignment.stretch,
      _layout = _ColumnLayout.cards;

  /// Separates [children] with hairlines.
  const SettingsSearchColumn.rows({
    super.key,
    required this.children,
    this.heading,
  }) : mainAxisSize = MainAxisSize.min,
       spacing = 0,
       crossAxisAlignment = CrossAxisAlignment.stretch,
       _layout = _ColumnLayout.rows;

  final _ColumnLayout _layout;
  final List<Widget> children;
  final Widget? heading;
  final MainAxisSize mainAxisSize;
  final double spacing;
  final CrossAxisAlignment crossAxisAlignment;

  List<Widget> _cards() {
    final cards = <Widget>[];
    var run = <Widget>[];
    void close() {
      if (run.isEmpty) return;
      cards.add(SettingsCard(child: SettingsSearchColumn(children: run)));
      run = [];
    }

    for (final child in children) {
      if (child is SettingsCardBreak) {
        close();
      } else if (child is SettingsCardGroup) {
        close();
        cards.add(child);
      } else {
        run.add(child);
      }
    }
    close();
    return cards;
  }

  // A filtered list can hide the row above a line, so it shows none.
  List<Widget> _divided({required bool filtered}) => [
    for (final (index, child) in children.indexed)
      SettingsHairline(
        key: child.key == null ? null : ObjectKey(child.key),
        visible: index > 0 && !filtered,
        child: child,
      ),
  ];

  @override
  Widget build(BuildContext context) {
    final search = SettingsSearchScope.maybeOf(context);
    final showAll =
        _SearchGroup.showsAll(context) ||
        (search?.visible.contains(context) ?? false);
    final rows = switch (_layout) {
      _ColumnLayout.plain => children,
      _ColumnLayout.cards => _cards(),
      _ColumnLayout.rows => _divided(
        filtered: !showAll && search?.showAll == false,
      ),
    };
    return _SearchGroup(
      showAll: showAll,
      child: Column(
        mainAxisSize: mainAxisSize,
        spacing: spacing,
        crossAxisAlignment: crossAxisAlignment,
        children: [
          if (heading case final header?) ...[
            Align(alignment: AlignmentDirectional.centerStart, child: header),
            const SizedBox(height: 4),
          ],
          ...settingsSearchRows(rows),
        ],
      ),
    );
  }
}

class _SearchGroup extends InheritedWidget {
  const _SearchGroup({required this.showAll, required super.child});

  final bool showAll;

  static bool showsAll(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_SearchGroup>()?.showAll ??
      false;

  @override
  bool updateShouldNotify(_SearchGroup oldWidget) =>
      showAll != oldWidget.showAll;
}

List<Widget> settingsSearchRows(List<Widget> children) => [
  for (final child in children) SettingsSearchRow(child: child),
];

String settingsSearchText(String value) => normalizeGakujoSearchText(
  String.fromCharCodes(
    value.runes.map(
      (code) => code >= 0x3041 && code <= 0x3096 ? code + 0x60 : code,
    ),
  ),
);

String compactSettingsLabel(String text) =>
    settingsSearchText(text).replaceAll(' ', '');

class SettingsSearchLabel extends StatelessWidget {
  const SettingsSearchLabel(this.text, {super.key, this.style});

  final String text;
  final TextStyle? style;

  static final _clusters = RegExp(
    r'[\s\u3000]+|.[\u3099\u309a\uff9e\uff9f]?',
    unicode: true,
    dotAll: true,
  );

  @override
  Widget build(BuildContext context) {
    final search = SettingsSearchScope.maybeOf(context);
    if (search == null || search.terms.isEmpty) return Text(text, style: style);

    final searchable = compactSettingsLabel(text);
    if (!search.terms.any(searchable.contains)) return Text(text, style: style);

    // Most labels map one-to-one. Only build source offsets when folding
    // changes the length, e.g. for spaces or a combining dakuten.
    final sourceRanges = <({int start, int end})>[];
    if (text.length != searchable.length) {
      for (final cluster in _clusters.allMatches(text)) {
        final value = cluster[0]!;
        if (value.trim().isEmpty) continue;
        final length = value.length == 1
            ? 1
            : compactSettingsLabel(value).length;
        for (var i = 0; i < length; i++) {
          sourceRanges.add((start: cluster.start, end: cluster.end));
        }
      }
    }
    final highlighted = List<bool>.filled(text.length, false);
    for (final term in search.terms) {
      for (
        var start = searchable.indexOf(term);
        start >= 0;
        start = searchable.indexOf(term, start + term.length)
      ) {
        final end = start + term.length;
        highlighted.fillRange(
          sourceRanges.isEmpty ? start : sourceRanges[start].start,
          sourceRanges.isEmpty ? end : sourceRanges[end - 1].end,
          true,
        );
      }
    }

    final colors = Theme.of(context).colorScheme;
    final emphasis = TextStyle(
      backgroundColor: gakujoSearchMatchColor(colors),
      color: colors.brightness == Brightness.dark
          ? colors.onPrimaryContainer
          : null,
    );
    final spans = <TextSpan>[];
    var start = 0;
    for (var i = 1; i <= text.length; i++) {
      if (i == text.length || highlighted[i] != highlighted[start]) {
        spans.add(
          TextSpan(
            text: text.substring(start, i),
            style: highlighted[start] ? emphasis : null,
          ),
        );
        start = i;
      }
    }
    return Text.rich(TextSpan(children: spans), style: style);
  }
}
