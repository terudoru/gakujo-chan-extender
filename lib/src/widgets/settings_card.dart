import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:gakujo_theme/gakujo_theme.dart';

/// Starts the next card in a [SettingsSearchColumn.cards] list.
class SettingsCardBreak extends StatelessWidget {
  const SettingsCardBreak({super.key});

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

const settingsCardBreak = SettingsCardBreak();

/// Marks a section that builds its own cards and must not be put inside one.
abstract interface class SettingsCardGroup {}

/// Hover and focus shapes of the rows extend this far past the card's text.
const _bleed = 8.0;

class SettingsCard extends StatelessWidget {
  const SettingsCard({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Material(
      color: theme.brightness == Brightness.dark
          ? colors.surfaceContainerLow
          : colors.surfaceContainerLowest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: .6)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: child,
      ),
    );
  }
}

/// Lets a row's ink reach past the text column while its label stays aligned.
class SettingsBleed extends StatelessWidget {
  const SettingsBleed({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => _Bleed(
    child: GakujoFocusOutline(
      child: ListTileTheme.merge(
        contentPadding: const EdgeInsets.symmetric(horizontal: _bleed),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(gakujoControlRadius),
        ),
        child: child,
      ),
    ),
  );
}

class _Bleed extends SingleChildRenderObjectWidget {
  const _Bleed({required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderBleed();
}

class _RenderBleed extends RenderShiftedBox {
  _RenderBleed() : super(null);

  static BoxConstraints _widen(BoxConstraints constraints) =>
      constraints.copyWith(
        minWidth: constraints.minWidth + 2 * _bleed,
        maxWidth: constraints.maxWidth + 2 * _bleed,
      );

  static Size _narrow(Size size) => Size(size.width - 2 * _bleed, size.height);

  @override
  double computeMinIntrinsicWidth(double height) =>
      super.computeMinIntrinsicWidth(height) - 2 * _bleed;

  @override
  double computeMaxIntrinsicWidth(double height) =>
      super.computeMaxIntrinsicWidth(height) - 2 * _bleed;

  @override
  double computeMinIntrinsicHeight(double width) =>
      super.computeMinIntrinsicHeight(width + 2 * _bleed);

  @override
  double computeMaxIntrinsicHeight(double width) =>
      super.computeMaxIntrinsicHeight(width + 2 * _bleed);

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      constraints.constrain(_narrow(child!.getDryLayout(_widen(constraints))));

  @override
  void performLayout() {
    child!.layout(_widen(constraints), parentUsesSize: true);
    size = constraints.constrain(_narrow(child!.size));
    (child!.parentData! as BoxParentData).offset = const Offset(-_bleed, 0);
  }
}
