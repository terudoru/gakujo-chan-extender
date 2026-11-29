import 'dart:io';

import 'package:test/test.dart';

void main() {
  test('native bridges use the retained Flutter controller after wrapping', () {
    final window = File('macos/Runner/MainFlutterWindow.swift')
        .readAsStringSync();
    final delegate = File('macos/Runner/AppDelegate.swift').readAsStringSync();
    final retain = window.indexOf(
      'self.flutterViewController = flutterViewController',
    );
    expect(retain, greaterThanOrEqualTo(0));
    expect(retain, lessThan(window.indexOf('RegisterGeneratedPlugins(')));
    expect(
      delegate,
      contains(
        '(mainFlutterWindow as? MainFlutterWindow)?.flutterViewController',
      ),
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
  });
}
