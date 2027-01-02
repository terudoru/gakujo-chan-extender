import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:gakujo_theme/gakujo_theme.dart';

import 'phone_dialog.dart';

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

/// Rows and headings share these heights, so cards start and end alike.
double settingsRowHeight(BuildContext context) =>
    isGakujoPhone(context) ? 56 : 48;

double settingsTwoLineRowHeight(BuildContext context) =>
    isGakujoPhone(context) ? 68 : 64;

double settingsRowVerticalPadding(BuildContext context) =>
    isGakujoPhone(context) ? 12 : 10;

ListTileThemeData settingsListTileTheme(BuildContext context) {
  final theme = Theme.of(context);
  return ListTileTheme.of(context).copyWith(
    minTileHeight: isGakujoPhone(context) ? 48 : 40,
    titleTextStyle: theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurface,
    ),
    subtitleTextStyle: theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    ),
  );
}

/// One tone for the header, sidebar and page, so only the cards stand out.
Color settingsBackground(BuildContext context) {
  final colors = Theme.of(context).colorScheme;
  return colors.brightness == Brightness.dark
      ? colors.surface
      : colors.surfaceContainerLow;
}

Color settingsCardColor(BuildContext context) {
  final colors = Theme.of(context).colorScheme;
  return colors.brightness == Brightness.dark
      ? colors.surfaceContainer
      : colors.surfaceContainerLowest;
}

/// A card without an outline: its edge melts into the page through a shadow.
class SettingsCard extends StatelessWidget {
  const SettingsCard({super.key, required this.child});

  static const _radius = BorderRadius.all(Radius.circular(14));

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: _radius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? .28 : .04),
            blurRadius: 20,
            offset: const Offset(0, 4),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? .2 : .04),
            blurRadius: 5,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: Material(
        color: settingsCardColor(context),
        borderRadius: _radius,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: child,
        ),
      ),
    );
  }
}

/// A line between rows that fades out before it reaches the edges.
class SettingsHairline extends StatelessWidget {
  const SettingsHairline({super.key, this.visible = true, this.child});

  final bool visible;
  final Widget? child;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: visible
        ? _HairlinePainter(
            Theme.of(context).colorScheme.outlineVariant.withValues(alpha: .6),
          )
        : null,
    child: child ?? const SizedBox(width: double.infinity, height: 1),
  );
}

class _HairlinePainter extends CustomPainter {
  const _HairlinePainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Rect.fromLTWH(0, 0, size.width, 1);
    final clear = color.withValues(alpha: 0);
    canvas.drawRect(
      line,
      Paint()
        ..shader = LinearGradient(
          colors: [clear, color, color, clear],
          stops: const [0, .12, .88, 1],
        ).createShader(line),
    );
  }

  @override
  bool shouldRepaint(_HairlinePainter oldDelegate) =>
      color != oldDelegate.color;
}

/// Dissolves content scrolling under the header instead of cutting it off.
class SettingsScrollFade extends StatelessWidget {
  const SettingsScrollFade({super.key, required this.child});

  static const _height = 16.0;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final color = settingsBackground(context);
    return Stack(
      fit: StackFit.passthrough,
      children: [
        child,
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: _height,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [color, color.withValues(alpha: 0)],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Lets a row's ink reach past the text column while its label stays aligned.
class SettingsBleed extends StatelessWidget {
  const SettingsBleed({
    super.key,
    required this.child,
    this.start = _bleed,
    this.end = _bleed,
  });

  final Widget child;

  /// Insets that offset the empty margin some controls carry around them.
  final double start;
  final double end;

  @override
  Widget build(BuildContext context) => _Bleed(
    child: GakujoFocusOutline(
      child: ListTileTheme.merge(
        contentPadding: EdgeInsetsDirectional.only(start: start, end: end),
        // Keeps wrapped labels off the hairlines.
        minVerticalPadding: settingsRowVerticalPadding(context),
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
