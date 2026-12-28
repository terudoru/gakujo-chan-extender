import 'dart:developer' as developer;
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_acrylic/flutter_acrylic.dart';
import 'package:gakujo_theme/gakujo_theme.dart';

@visibleForTesting
bool supportsWindowsMica(String version) {
  final match = RegExp(
    r'\bbuild (\d+)\b',
    caseSensitive: false,
  ).firstMatch(version);
  final build = int.tryParse(match?.group(1) ?? '');
  return build != null && build >= 22000;
}

Future<bool> initializeDesktopWindowMaterial() async {
  if (kIsWeb) return false;
  final WindowEffect effect;
  if (Platform.isWindows &&
      supportsWindowsMica(Platform.operatingSystemVersion)) {
    effect = WindowEffect.mica;
  } else if (Platform.isMacOS) {
    effect = WindowEffect.underWindowBackground;
  } else {
    return false;
  }

  try {
    await Window.initialize();
    await _setEffect(effect);
    return true;
  } on PlatformException catch (error) {
    developer.log('Window material unavailable: ${error.code}');
  } on MissingPluginException {
    return false;
  }
  return false;
}

Future<void> updateDesktopWindowMaterial({
  bool kawaii = false,
  Color? accent,
}) async {
  // AppKit vibrancy inherits the window's system appearance automatically.
  if (kIsWeb || !Platform.isWindows) return;
  try {
    await _setEffect(WindowEffect.mica, kawaii: kawaii, accent: accent);
  } on PlatformException catch (error) {
    developer.log('Window material unavailable: ${error.code}');
  } on MissingPluginException {
    return;
  }
}

Future<void> _setEffect(
  WindowEffect effect, {
  bool kawaii = false,
  Color? accent,
}) {
  final dark =
      WidgetsBinding.instance.platformDispatcher.platformBrightness ==
      Brightness.dark;
  return Window.setEffect(
    effect: Platform.isWindows && dark ? WindowEffect.solid : effect,
    color: Platform.isWindows && dark
        ? gakujoDarkTheme(
            platform: TargetPlatform.windows,
            kawaii: kawaii,
            accent: accent,
          ).colorScheme.surfaceContainerLow
        : const Color(0x00000000),
    dark: dark,
  );
}
