import 'dart:developer' as developer;
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_acrylic/flutter_acrylic.dart';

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
    await Window.setEffect(effect: effect, dark: false);
    return true;
  } on PlatformException catch (error) {
    developer.log('Window material unavailable: ${error.code}');
  } on MissingPluginException {
    return false;
  }
  return false;
}
