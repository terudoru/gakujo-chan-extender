import 'package:flutter/services.dart';

import 'app_update_method.dart';
import 'app_update_service.dart';

const _channel = MethodChannel('net.yoshida.morebettergakujo/app_update');

Future<AppUpdateMethod?> resolveMacosUpdate(AppUpdateInfo info) async {
  // Older releases only have a DMG. Keep their manual download path.
  if (!info.assetNames.contains('appcast.xml') ||
      info.assetForSuffix('.dmg') == null) {
    return null;
  }
  try {
    if (await _channel.invokeMethod<bool>('available') != true) return null;
  } on Object {
    return null;
  }
  return AppUpdateNative(() async {
    if (await _channel.invokeMethod<bool>('start') != true) {
      throw StateError('Sparkle could not start the update');
    }
  });
}
