import 'package:flex_color_scheme/flex_color_scheme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'src/app_licenses.dart';
import 'src/debug_launch_config.dart';
import 'src/gakujo_web_app.dart';
import 'src/linux_overlay_guard.dart';
import 'src/web_view_service.dart';

Future<void> main() async {
  LucideIcons.forceCompileTimeTreeShaking();
  WidgetsFlutterBinding.ensureInitialized();
  registerBundledLicenses();
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) {
    await configureWindowsWebViewEnvironment();
  }
  final debugLaunchConfig = await DebugLaunchConfig.load();
  runApp(MoreBetterGakujoApp(debugLaunchConfig: debugLaunchConfig));
}

@visibleForTesting
ThemeData buildGakujoTheme(TargetPlatform platform) {
  final isLinux = platform == TargetPlatform.linux;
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
    fontFamily: isLinux ? 'Noto Sans CJK JP' : null,
    fontFamilyFallback: switch (platform) {
      TargetPlatform.linux => const [
        'Noto Sans JP',
        'Source Han Sans JP',
        'IPAexGothic',
        'IPAGothic',
        'VL Gothic',
      ],
      TargetPlatform.windows => const ['Yu Gothic UI', 'Meiryo UI', 'Meiryo'],
      _ => null,
    },
  );
  return theme.copyWith(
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

class MoreBetterGakujoApp extends StatefulWidget {
  const MoreBetterGakujoApp({
    required this.debugLaunchConfig,
    super.key,
  });

  final DebugLaunchConfig debugLaunchConfig;

  @override
  State<MoreBetterGakujoApp> createState() => _MoreBetterGakujoAppState();
}

class _MoreBetterGakujoAppState extends State<MoreBetterGakujoApp> {
  final _linuxOverlayObserver = LinuxOverlayObserver();

  @override
  void dispose() {
    _linuxOverlayObserver.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorObservers: [_linuxOverlayObserver],
      title: 'More Better Gakujo',
      theme: buildGakujoTheme(defaultTargetPlatform),
      home: GakujoWebApp(
        startUrl: widget.debugLaunchConfig.startUrl,
        initialTwoFactorSecret: widget.debugLaunchConfig.twoFactorSecret,
        linuxOverlayObscured: _linuxOverlayObserver.obscured,
      ),
    );
  }
}
