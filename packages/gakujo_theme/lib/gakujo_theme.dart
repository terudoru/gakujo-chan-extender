import 'package:flex_color_scheme/flex_color_scheme.dart';
import 'package:flutter/material.dart';

ThemeData gakujoTheme({
  required TargetPlatform platform,
  String? fontFamily,
  List<String>? fontFamilyFallback,
}) {
  final isDesktop = switch (platform) {
    TargetPlatform.linux ||
    TargetPlatform.macOS ||
    TargetPlatform.windows => true,
    _ => false,
  };
  final theme = FlexThemeData.light(
    colors: FlexSchemeColor.from(primary: const Color(0xff276749)),
    keyColors: const FlexKeyColors(keepPrimary: true),
    tones: const FlexTones.light(neutralChroma: 0, neutralVariantChroma: 0),
    blendLevel: 0,
    useMaterial3: true,
    visualDensity: isDesktop ? VisualDensity.compact : null,
    appBarElevation: 0,
    subThemesData: const FlexSubThemesData(
      defaultRadius: 10,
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
      chipSelectedSchemeColor: SchemeColor.surfaceContainerHigh,
      appBarBackgroundSchemeColor: SchemeColor.surface,
      appBarScrolledUnderElevation: 0,
    ),
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
  );
  return theme.copyWith(
    snackBarTheme: theme.snackBarTheme.copyWith(
      backgroundColor: theme.colorScheme.inverseSurface,
      contentTextStyle: theme.textTheme.bodyMedium?.copyWith(
        color: theme.colorScheme.onInverseSurface,
      ),
      actionTextColor: theme.colorScheme.inversePrimary,
    ),
    dialogTheme: theme.dialogTheme.copyWith(
      constraints: const BoxConstraints(minWidth: 280, maxWidth: 560),
    ),
    appBarTheme: theme.appBarTheme.copyWith(
      shape: Border(
        bottom: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
    ),
  );
}
