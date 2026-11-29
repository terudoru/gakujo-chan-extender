import 'dart:io';

import 'package:test/test.dart';

void main() {
  test(
    'native bridges register before the Flutter view and window plugins',
    () {
      final window = File('macos/Runner/MainFlutterWindow.swift')
          .readAsStringSync();
      final delegate = File('macos/Runner/AppDelegate.swift')
          .readAsStringSync();
      final register = window.indexOf(
        'nativeBridges.register(controller: flutterViewController, mainWindow: self)',
      );
      expect(register, greaterThan(window.indexOf('FlutterViewController()')));
      expect(
        register,
        lessThan(window.indexOf('self.contentViewController =')),
      );
      expect(register, lessThan(window.indexOf('RegisterGeneratedPlugins(')));
      expect(window, contains('let nativeBridges = MacosNativeBridges()'));
      final launch = delegate.substring(
        0,
        delegate.indexOf('final class MacosNativeBridges'),
      );
      expect(launch, isNot(contains('Bridge.register(')));
      expect(
        launch,
        contains('nativeBridges.rememberLaunchResponse(response)'),
      );
      expect(
        delegate,
        isNot(contains('contentViewController as? FlutterViewController')),
      );
      for (final bridge in [
        'downloadsBridge',
        'notificationsBridge',
        'calendarBridge',
        'inputFocusBridge',
      ]) {
        expect(delegate, contains('$bridge.register('));
      }
    },
  );
}
