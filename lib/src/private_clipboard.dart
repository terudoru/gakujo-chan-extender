import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

Future<bool> clipboardOpenToOtherApps() async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
  try {
    return await const MethodChannel(
          'net.yoshida.morebettergakujo/device_auth_support',
        ).invokeMethod<bool>('clipboardOpenToOtherApps') ??
        false;
  } on Object {
    return false;
  }
}

Future<void> copyPrivateText(String text, {required bool clearLater}) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (!clearLater) return;
  Timer(const Duration(minutes: 3), () async {
    try {
      if ((await Clipboard.getData(Clipboard.kTextPlain))?.text == text) {
        await Clipboard.setData(const ClipboardData(text: ''));
      }
    } on Object {
      developer.log(
        'Failed to clear the private clipboard',
        name: 'MoreBetterGakujo',
      );
    }
  });
}
