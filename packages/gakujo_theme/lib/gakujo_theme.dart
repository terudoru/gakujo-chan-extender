import 'package:animations/animations.dart';
import 'package:flex_color_scheme/flex_color_scheme.dart';
import 'package:flutter/material.dart';

import 'gakujo_surfaces.dart';

export 'gakujo_dropdown.dart';
export 'gakujo_motion.dart';
export 'gakujo_surfaces.dart';

/// Shared by settings sections and dialog titles.
TextStyle? gakujoSectionTitleStyle(ThemeData theme, {required bool kawaii}) =>
    theme.textTheme.titleSmall?.copyWith(
      fontSize: 15,
      fontWeight: kawaii ? FontWeight.w400 : FontWeight.w600,
      color: theme.colorScheme.onSurface,
    );

ThemeData gakujoTheme({
  required TargetPlatform platform,
  String? fontFamily,
  List<String>? fontFamilyFallback,
  bool windowBackdrop = false,
  bool previewChrome = false,
  bool kawaii = false,
  Color? accent,
}) {
  return _gakujoTheme(
    platform: platform,
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    windowBackdrop: windowBackdrop,
    previewChrome: previewChrome,
    kawaii: kawaii,
    accent: accent,
    dark: false,
  );
}

ThemeData gakujoDarkTheme({
  required TargetPlatform platform,
  String? fontFamily,
  List<String>? fontFamilyFallback,
  bool windowBackdrop = false,
  bool previewChrome = false,
  bool kawaii = false,
  Color? accent,
}) {
  return _gakujoTheme(
    platform: platform,
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    windowBackdrop: windowBackdrop,
    previewChrome: previewChrome,
    kawaii: kawaii,
    accent: accent,
    dark: true,
  );
}

ColorScheme _kawaiiColors(bool dark) => ColorScheme.fromSeed(
  seedColor: const Color(0xffa43b66),
  brightness: dark ? Brightness.dark : Brightness.light,
  primary: Color(dark ? 0xffffadc9 : 0xffa43b66),
  onPrimary: Color(dark ? 0xff52172d : 0xffffffff),
  secondary: Color(dark ? 0xffcdb6ff : 0xff7352a3),
  onSecondary: Color(dark ? 0xff34175e : 0xffffffff),
  tertiary: Color(dark ? 0xffffc97b : 0xffa4670b),
  onTertiary: Color(dark ? 0xff432800 : 0xffffffff),
  onSurface: Color(dark ? 0xfff8e8f0 : 0xff392335),
  onSurfaceVariant: Color(dark ? 0xffd6bfce : 0xff694e60),
  surface: Color(dark ? 0xff21191f : 0xfffff0f4),
  surfaceContainerLowest: Color(dark ? 0xff191217 : 0xfffffcfd),
  surfaceContainerLow: Color(dark ? 0xff291e26 : 0xfffff0f4),
  surfaceContainer: Color(dark ? 0xff33262f : 0xfff7e5ed),
  surfaceContainerHigh: Color(dark ? 0xff40313b : 0xfff1dce5),
  surfaceContainerHighest: Color(dark ? 0xff4b3945 : 0xffebd4de),
);

// Keep the chosen hue, using a readable tone for text on either surface.
ColorScheme gakujoAccentColors(Color accent, Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final gray = HSVColor.fromColor(accent).saturation == 0;
  final palette = ColorScheme.fromSeed(
    seedColor: accent,
    brightness: brightness,
    // Fidelity can put the unmodified seed behind selection labels, even
    // when the seed is almost white in dark mode.
    dynamicSchemeVariant: gray
        ? DynamicSchemeVariant.monochrome
        : DynamicSchemeVariant.tonalSpot,
    primaryContainer: gray ? Color(dark ? 0xff414141 : 0xffdedede) : null,
    onPrimaryContainer: gray ? (dark ? Colors.white : Colors.black) : null,
  );
  final background = dark
      ? palette.surfaceContainer
      : palette.surfaceContainerLow;
  final a = accent.computeLuminance() + .05;
  final b = background.computeLuminance() + .05;
  if ((dark ? a / b : b / a) < 4.5) return palette;
  return palette.copyWith(
    primary: accent,
    onPrimary: dark ? Colors.black : Colors.white,
  );
}

ThemeData _gakujoTheme({
  required TargetPlatform platform,
  required String? fontFamily,
  required List<String>? fontFamilyFallback,
  required bool windowBackdrop,
  required bool previewChrome,
  required bool kawaii,
  required Color? accent,
  required bool dark,
}) {
  final isDesktop = switch (platform) {
    TargetPlatform.linux ||
    TargetPlatform.macOS ||
    TargetPlatform.windows => true,
    _ => false,
  };
  final buildTheme = dark ? FlexThemeData.dark : FlexThemeData.light;
  final custom = accent != null
      ? gakujoAccentColors(accent, dark ? Brightness.dark : Brightness.light)
      : kawaii
      ? _kawaiiColors(dark)
      : null;
  final theme = buildTheme(
    colorScheme: custom,
    colors: custom != null
        ? null
        : dark
        ? const FlexSchemeColor(
            primary: Color(0xff7faf97),
            primaryContainer: Color(0xff385044),
            secondary: Color(0xff3e7a5e),
            tertiary: Color(0xff4f8a6e),
          )
        : FlexSchemeColor.from(primary: const Color(0xff276749)),
    keyColors: FlexKeyColors(
      useKeyColors: custom == null,
      keepPrimary: true,
      keepSecondary: dark,
      keepTertiary: dark,
      keepPrimaryContainer: dark,
    ),
    tones: dark
        ? const FlexTones.dark(
            primaryTone: 68,
            onPrimaryTone: 12,
            onSecondaryTone: 96,
            onTertiaryTone: 96,
            onSurfaceTone: 91,
            onSurfaceVariantTone: 68,
            surfaceTone: 8,
            surfaceContainerLowTone: 11,
            surfaceContainerTone: 14,
            surfaceContainerHighTone: 17,
            surfaceContainerHighestTone: 20,
            primaryContainerTone: 35,
            outlineVariantTone: 45,
            neutralChroma: 2,
            neutralVariantChroma: 2,
          )
        : const FlexTones.light(neutralChroma: 0, neutralVariantChroma: 0),
    blendLevel: 0,
    useMaterial3: true,
    visualDensity: isDesktop ? VisualDensity.compact : null,
    appBarElevation: 0,
    subThemesData: FlexSubThemesData(
      filledButtonSchemeColor: dark && custom == null
          ? SchemeColor.secondary
          : null,
      switchSchemeColor: dark && custom == null ? SchemeColor.tertiary : null,
      switchThumbSchemeColor: dark && custom == null
          ? SchemeColor.onTertiary
          : null,
      defaultRadius: gakujoControlRadius,
      filledButtonRadius: gakujoControlRadius,
      outlinedButtonRadius: gakujoControlRadius,
      textButtonRadius: gakujoControlRadius,
      elevatedButtonRadius: gakujoControlRadius,
      segmentedButtonRadius: gakujoControlRadius,
      dialogRadius: 16,
      dialogBackgroundSchemeColor: SchemeColor.surfaceContainerLow,
      popupMenuRadius: 10,
      popupMenuElevation: 4,
      menuRadius: 10,
      menuElevation: 4,
      inputDecoratorBorderType: FlexInputBorderType.outline,
      inputDecoratorIsFilled: false,
      tooltipRadius: 8,
      tooltipSchemeColor: SchemeColor.surfaceContainerHighest,
      chipSelectedSchemeColor: dark
          ? SchemeColor.primaryContainer
          : SchemeColor.surfaceContainerHigh,
      appBarBackgroundSchemeColor: SchemeColor.surface,
      appBarScrolledUnderElevation: 0,
    ),
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
  );
  final desktopMaterial =
      platform == TargetPlatform.windows || platform == TargetPlatform.macOS;
  final surfaces = GakujoSurfaceTheme(
    kawaii: kawaii,
    windowBackdrop: desktopMaterial && windowBackdrop,
    frostedChrome:
        !dark && ((desktopMaterial && windowBackdrop) || previewChrome),
    frostedOverlays: desktopMaterial || previewChrome,
  );
  final colors = theme.colorScheme;
  final disabled = colors.onSurfaceVariant;
  ButtonStyle outlinedFocus(ButtonStyle? style, {bool readable = true}) =>
      (style ?? const ButtonStyle()).copyWith(
        side: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.focused) &&
              FocusManager.instance.highlightMode ==
                  FocusHighlightMode.traditional) {
            return BorderSide(color: colors.primary, width: 2);
          }
          return style?.side?.resolve(states);
        }),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (readable && states.contains(WidgetState.disabled)) {
            return disabled;
          }
          return style?.foregroundColor?.resolve(states);
        }),
      );
  final outline = BorderSide(color: colors.outlineVariant);
  RoundedRectangleBorder surfaceShape(double radius, {BorderSide? side}) =>
      RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radius),
        side: side ?? outline,
      );
  final themed = custom != null;
  final panel = dark ? colors.surfaceContainer : colors.surfaceContainerLowest;
  final overlayColor = themed
      ? panel
      : colors.surfaceContainerLow.withValues(alpha: .88);
  return theme.copyWith(
    extensions: [...theme.extensions.values, surfaces],
    disabledColor: disabled,
    badgeTheme: theme.badgeTheme.copyWith(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    ),
    textButtonTheme: TextButtonThemeData(
      style: outlinedFocus(theme.textButtonTheme.style),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: outlinedFocus(theme.outlinedButtonTheme.style),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: outlinedFocus(theme.filledButtonTheme.style),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: outlinedFocus(theme.elevatedButtonTheme.style),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: outlinedFocus(theme.iconButtonTheme.style, readable: false),
    ),
    pageTransitionsTheme: _gakujoPageTransitions,
    scaffoldBackgroundColor: colors.surface,
    dividerTheme: dark
        ? theme.dividerTheme.copyWith(color: colors.outlineVariant)
        : null,
    chipTheme: dark
        ? theme.chipTheme.copyWith(
            showCheckmark: true,
            labelStyle: theme.chipTheme.labelStyle?.copyWith(
              color: colors.onSurface,
            ),
            checkmarkColor: colors.onPrimaryContainer,
            side: WidgetStateBorderSide.resolveWith((states) {
              if (states.contains(WidgetState.disabled)) return outline;
              return states.contains(WidgetState.selected)
                  ? BorderSide(color: colors.primary)
                  : outline;
            }),
          )
        : theme.chipTheme.copyWith(
            color: WidgetStateProperty.resolveWith(
              (states) =>
                  states.contains(WidgetState.selected) &&
                      !states.contains(WidgetState.disabled)
                  ? Color.alphaBlend(
                      colors.primary.withValues(alpha: .14),
                      colors.surface,
                    )
                  : theme.chipTheme.color?.resolve(states),
            ),
          ),
    bottomSheetTheme: themed
        ? theme.bottomSheetTheme.copyWith(
            backgroundColor: panel,
            modalBackgroundColor: panel,
            surfaceTintColor: Colors.transparent,
          )
        : null,
    popupMenuTheme: themed || surfaces.frostedOverlays
        ? theme.popupMenuTheme.copyWith(
            color: overlayColor,
            shape: kawaii
                ? RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  )
                : surfaceShape(10),
            surfaceTintColor: Colors.transparent,
            labelTextStyle: themed
                ? WidgetStateProperty.resolveWith(
                    (states) => theme.textTheme.labelLarge?.copyWith(
                      color: states.contains(WidgetState.disabled)
                          ? disabled
                          : colors.onSurface,
                    ),
                  )
                : null,
          )
        : null,
    tooltipTheme: themed || surfaces.frostedOverlays
        ? theme.tooltipTheme.copyWith(
            decoration: BoxDecoration(
              color: overlayColor,
              borderRadius: BorderRadius.circular(8),
              border: Border.fromBorderSide(outline),
            ),
            textStyle: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurface,
            ),
          )
        : null,
    snackBarTheme: theme.snackBarTheme.copyWith(
      behavior: SnackBarBehavior.floating,
      insetPadding: const EdgeInsets.all(gakujoSnackBarMargin),
      backgroundColor: themed
          ? panel
          : dark
          ? colors.surfaceContainerHigh
          : surfaces.frostedOverlays
          ? overlayColor
          : colors.surfaceContainerLow,
      shape: surfaceShape(
        gakujoControlRadius,
        side: dark ? BorderSide(color: colors.outline) : null,
      ),
      contentTextStyle: theme.textTheme.bodyMedium?.copyWith(
        color: colors.onSurface,
      ),
      actionTextColor: colors.primary,
      closeIconColor: colors.onSurfaceVariant,
    ),
    dialogTheme: theme.dialogTheme.copyWith(
      titleTextStyle: gakujoSectionTitleStyle(theme, kawaii: kawaii),
      contentTextStyle: theme.textTheme.bodyMedium?.copyWith(
        fontSize: 14,
        color: colors.onSurface,
      ),
      constraints: const BoxConstraints(minWidth: 280, maxWidth: 560),
      backgroundColor: themed
          ? panel
          : dark
          ? colors.surfaceContainerHigh.withValues(
              alpha: surfaces.frostedOverlays ? .96 : 1,
            )
          : surfaces.frostedOverlays
          ? overlayColor
          : null,
      barrierColor: surfaces.frostedOverlays
          ? colors.scrim.withValues(alpha: .22)
          : null,
      shape: surfaces.frostedOverlays ? surfaceShape(16) : null,
      clipBehavior: surfaces.frostedOverlays ? Clip.antiAlias : null,
    ),
    appBarTheme: theme.appBarTheme.copyWith(
      backgroundColor: dark
          ? colors.surfaceContainerLow
          : previewChrome
          ? colors.surface.withValues(alpha: .85)
          : null,
      shape: Border(
        bottom: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
    ),
  );
}

Color gakujoSearchMatchColor(ColorScheme colors) =>
    colors.brightness == Brightness.dark
    ? colors.primaryContainer
    : colors.primary.withValues(alpha: .13);

final _gakujoPageTransitions = _pageTransitions(
  const Duration(milliseconds: 220),
);
final _noPageTransitions = _pageTransitions(Duration.zero);

PageTransitionsTheme _pageTransitions(Duration duration) =>
    PageTransitionsTheme(
      builders: {
        for (final target in TargetPlatform.values)
          target: _GakujoPageTransitionsBuilder(duration),
      },
    );

/// Lets the navigator use zero-duration routes when reduced motion is enabled.
Widget gakujoMotionBuilder(BuildContext context, Widget? child) {
  if (child == null) return const SizedBox.shrink();
  if (!MediaQuery.disableAnimationsOf(context)) return child;
  return Theme(
    data: Theme.of(context).copyWith(pageTransitionsTheme: _noPageTransitions),
    child: child,
  );
}

class _GakujoPageTransitionsBuilder extends PageTransitionsBuilder {
  const _GakujoPageTransitionsBuilder(this.transitionDuration);

  @override
  final Duration transitionDuration;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (transitionDuration == Duration.zero ||
        MediaQuery.disableAnimationsOf(context)) {
      return child;
    }
    return SharedAxisTransition(
      animation: animation,
      secondaryAnimation: secondaryAnimation,
      transitionType: SharedAxisTransitionType.horizontal,
      fillColor: GakujoSurfaceTheme.of(context).windowBackdrop
          ? Colors.transparent
          : Theme.of(context).colorScheme.surface,
      child: child,
    );
  }
}

/// Applies the fade-scale effect while keeping Material's dialog route.
Future<T?> showGakujoDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  bool? requestFocus,
  bool useSafeArea = true,
}) {
  final reduceMotion = MediaQuery.disableAnimationsOf(context);
  return showDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    requestFocus: requestFocus,
    useSafeArea: useSafeArea,
    animationStyle: reduceMotion
        ? AnimationStyle.noAnimation
        : const AnimationStyle(
            duration: Duration(milliseconds: 180),
            // The package transition drives the dialog opacity and scale.
            // Flutter still drives the barrier and owns focus and dismissal.
            curve: Threshold(0),
            reverseCurve: Threshold(0),
          ),
    builder: (dialogContext) {
      final child = builder(dialogContext);
      final animation = ModalRoute.of(dialogContext)?.animation;
      if (animation == null || MediaQuery.disableAnimationsOf(dialogContext)) {
        return child;
      }
      return FadeScaleTransition(animation: animation, child: child);
    },
  );
}
