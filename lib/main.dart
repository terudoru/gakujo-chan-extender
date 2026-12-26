import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:gakujo_theme/gakujo_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'src/app_licenses.dart';
import 'src/debug_launch_config.dart';
import 'src/desktop_window_material.dart';
import 'src/gakujo_web_app.dart';
import 'src/linux_overlay_guard.dart';
import 'src/web_view_popup_dismissal.dart';
import 'src/web_view_service.dart';
import 'src/widgets/keyboard_dismiss.dart';

const gakujoLocale = Locale('ja');

Future<void> main() async {
  LucideIcons.forceCompileTimeTreeShaking();
  WidgetsFlutterBinding.ensureInitialized();
  registerBundledLicenses();
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) {
    await configureWindowsWebViewEnvironment();
  }
  final hasWindowMaterial = await initializeDesktopWindowMaterial();
  final debugLaunchConfig = await DebugLaunchConfig.load();
  runApp(
    MoreBetterGakujoApp(
      debugLaunchConfig: debugLaunchConfig,
      hasWindowMaterial: hasWindowMaterial,
    ),
  );
}

@visibleForTesting
ThemeData buildGakujoTheme(
  TargetPlatform platform, {
  bool hasWindowMaterial = false,
  bool dark = false,
}) => (dark ? gakujoDarkTheme : gakujoTheme)(
  platform: platform,
  windowBackdrop: hasWindowMaterial,
  fontFamily: platform == TargetPlatform.linux ? 'Noto Sans CJK JP' : null,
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

class MoreBetterGakujoApp extends StatefulWidget {
  const MoreBetterGakujoApp({
    required this.debugLaunchConfig,
    this.hasWindowMaterial = false,
    super.key,
  });

  final DebugLaunchConfig debugLaunchConfig;
  final bool hasWindowMaterial;

  @override
  State<MoreBetterGakujoApp> createState() => _MoreBetterGakujoAppState();
}

class _MoreBetterGakujoAppState extends State<MoreBetterGakujoApp>
    with WidgetsBindingObserver {
  final _linuxOverlayObserver = LinuxOverlayObserver();
  final _webViewPopupObserver = WebViewPopupObserver();

  @override
  void initState() {
    super.initState();
    if (widget.hasWindowMaterial) WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangePlatformBrightness() {
    unawaited(updateDesktopWindowMaterial());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _linuxOverlayObserver.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      locale: gakujoLocale,
      supportedLocales: const [gakujoLocale],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      builder: (context, child) =>
          GakujoKeyboardDismiss(child: gakujoMotionBuilder(context, child)),
      navigatorObservers: [_linuxOverlayObserver, _webViewPopupObserver],
      title: 'More Better Gakujo',
      theme: buildGakujoTheme(
        defaultTargetPlatform,
        hasWindowMaterial: widget.hasWindowMaterial,
      ),
      darkTheme: buildGakujoTheme(
        defaultTargetPlatform,
        hasWindowMaterial: widget.hasWindowMaterial,
        dark: true,
      ),
      themeMode: ThemeMode.system,
      home: GakujoWebApp(
        startUrl: widget.debugLaunchConfig.startUrl,
        initialTwoFactorSecret: widget.debugLaunchConfig.twoFactorSecret,
        linuxOverlayObscured: _linuxOverlayObserver.obscured,
        onNativePagePointerDown: _webViewPopupObserver.onPagePointerDown,
      ),
    );
  }
}
