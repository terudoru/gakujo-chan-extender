import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/generated/calendar_settings_entry.g.dart';
import 'package:morebettergakujo_flutter/src/widgets/settings_workspace.dart';

import 'support/desktop_settings_fixture.dart';

void main() {
  test('calendar click capture preserves programmatic export', () async {
    final result = await Process.run('node', [
      'test/support/gakujo_calendar_settings_entry_harness.cts',
      gakujoCalendarSettingsEntryJs,
    ]);
    expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
  });

  test('calendar help links pass through on the schedule page', () async {
    final result = await Process.run('node', [
      'test/support/gakujo_calendar_settings_entry_harness.cts',
      gakujoCalendarSettingsEntryJs,
      'help',
    ]);
    expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
  });

  test('calendar export form captures only the export action', () async {
    final result = await Process.run('node', [
      'test/support/gakujo_calendar_settings_entry_harness.cts',
      gakujoCalendarSettingsEntryJs,
      'export-form',
    ]);
    expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
  });

  testWidgets(
    'calendar page message reveals the calendar in both Settings layouts',
    (tester) async {
      final fixture = DesktopSettingsFixture(tester);
      await fixture.start();
      final workspace = find.byType(SettingsWorkspace);

      await fixture.postPageMessage('MbgCalendarSettings', 'other');
      expect(workspace, findsNothing);

      for (final width in [1400.0, 900.0]) {
        tester.view.physicalSize = Size(width, 800);
        await tester.pumpAndSettle();
        await fixture.postPageMessage('MbgCalendarSettings', 'open');
        expect(workspace, findsOneWidget);
        expect(find.text('カレンダー').hitTestable(), findsOneWidget);
        expect(find.text('スケジュール連携').hitTestable(), findsOneWidget);
        Navigator.of(tester.element(workspace)).pop();
        await tester.pumpAndSettle();
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
    skip: !Platform.isWindows,
  );
}
