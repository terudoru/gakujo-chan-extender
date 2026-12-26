import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:gakujo_theme/gakujo_theme.dart';

import 'phone_dialog.dart';
import 'settings_search.dart';

double settingsTextWidth(BuildContext context, String text, TextStyle? style) =>
    TextPainter.computeWidth(
      text: TextSpan(
        text: text,
        style: DefaultTextStyle.of(context).style.merge(style),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.maybeLocaleOf(context),
    );

/// The options of the enclosing [RadioGroup] side by side, with a thumb that
/// slides to the chosen one.
class SettingsSegments<T> extends StatelessWidget {
  const SettingsSegments({
    super.key,
    required this.groupValue,
    required this.options,
    this.enabled = true,
  });

  final bool enabled;
  final T groupValue;
  final List<(T, String)> options;

  static const _inset = 3.0;

  // Measured at the selected weight so the width does not depend on it.
  static TextStyle? _style(BuildContext context) =>
      Theme.of(context).textTheme.bodyMedium
          ?.copyWith(fontWeight: FontWeight.w600);

  /// The width with room around each label, or null when even the
  /// tightest fit is wider than [maxWidth].
  double? widthWithin(BuildContext context, double maxWidth) {
    final style = _style(context);
    final widest = options.fold<double>(
      0,
      (width, option) =>
          math.max(width, settingsTextWidth(context, option.$2, style)),
    );
    double width(double padding, double min) =>
        math.max(widest + padding, min) * options.length + 2 * _inset;
    return width(24, 56) > maxWidth ? null : math.min(width(32, 60), maxWidth);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = colors.brightness == Brightness.dark;
    final phone = isGakujoPhone(context);
    final duration = gakujoMotionOf(context);
    final selected = options.indexWhere((option) => option.$1 == groupValue);
    final last = options.length - 1;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: dark ? colors.surfaceContainerHigh : colors.surfaceContainer,
        borderRadius: BorderRadius.circular(gakujoControlRadius),
      ),
      child: Padding(
        padding: const EdgeInsets.all(_inset),
        child: Stack(
          children: [
            if (selected >= 0)
              Positioned.fill(
                child: AnimatedAlign(
                  duration: duration,
                  curve: gakujoMotionCurve,
                  alignment: AlignmentDirectional(
                    last == 0 ? 0 : -1 + 2 * selected / last,
                    0,
                  ),
                  child: FractionallySizedBox(
                    widthFactor: 1 / options.length,
                    heightFactor: 1,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: dark
                            ? colors.primaryContainer
                            : colors.surfaceContainerLowest,
                        borderRadius: BorderRadius.circular(
                          gakujoControlRadius - _inset,
                        ),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x24000000),
                            blurRadius: 3,
                            offset: Offset(0, 1),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            Row(
              children: [
                for (final (index, (value, label)) in options.indexed)
                  Expanded(
                    child: SettingsSegment<T>(
                      value: value,
                      label: label,
                      selected: index == selected,
                      enabled: enabled,
                      height: phone ? 42 : 30,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class SettingsSegment<T> extends StatefulWidget {
  const SettingsSegment({
    super.key,
    required this.value,
    required this.label,
    required this.selected,
    required this.height,
    this.enabled = true,
  });

  final T value;
  final String label;
  final bool selected;
  final double height;
  final bool enabled;

  @override
  State<SettingsSegment<T>> createState() => _SettingsSegmentState<T>();
}

class _SettingsSegmentState<T> extends State<SettingsSegment<T>> {
  final _focus = FocusNode();
  bool _hovered = false;

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final emphasized = widget.selected || _hovered;
    return MergeSemantics(
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GakujoFocusOutline(
          radius: gakujoControlRadius - SettingsSegments._inset,
          child: RawRadio<T>(
            value: widget.value,
            mouseCursor: WidgetStateMouseCursor.clickable,
            toggleable: false,
            focusNode: _focus,
            autofocus: false,
            groupRegistry: RadioGroup.maybeOf<T>(context),
            enabled: widget.enabled,
            builder: (context, _) => ConstrainedBox(
              constraints: BoxConstraints(minHeight: widget.height),
              child: Center(
                heightFactor: 1,
                child: AnimatedDefaultTextStyle(
                  duration: gakujoMotionOf(context),
                  style: SettingsSegments._style(context)!.copyWith(
                    fontWeight: widget.selected
                        ? FontWeight.w600
                        : FontWeight.w400,
                    color: !widget.enabled
                        ? Theme.of(context).disabledColor
                        : emphasized
                        ? colors.onSurface
                        : colors.onSurfaceVariant,
                  ),
                  child: SettingsSearchLabel(widget.label),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
