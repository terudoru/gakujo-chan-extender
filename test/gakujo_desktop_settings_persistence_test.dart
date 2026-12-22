import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/gakujo_app_settings.dart';
import 'package:morebettergakujo_flutter/src/gakujo_web_app.dart';
import 'package:morebettergakujo_flutter/src/star_sync/star_sync_google_auth.dart';

import 'support/desktop_settings_fixture.dart';

void main() {
  const windows = TargetPlatformVariant({TargetPlatform.windows});

  testWidgets(
    'failed Drive opt-out stays off and reports the failure',
    (tester) async {
      final fixture = DesktopSettingsFixture(tester);
      await fixture.start();
      await fixture.openSettings();
      await fixture.tap(find.text('アカウントと連携').first);
      final sharing = find.widgetWithText(SettingsSwitchTile, '履修手帖と連携');
      expect(tester.widget<SettingsSwitchTile>(sharing).value, isTrue);
      fixture.beforeWrite = (key) async {
        if (key == desktopPlannerSharingKey) {
          throw PlatformException(code: 'write_failed');
        }
      };
      await fixture.tap(sharing);
      expect(tester.widget<SettingsSwitchTile>(sharing).value, isFalse);
      expect(fixture.data[desktopPlannerSharingKey], 'true');
      expect(
        find.descendant(
          of: find.ancestor(of: sharing, matching: find.byType(Scaffold)),
          matching: find.text('保存できませんでした'),
        ),
        findsOneWidget,
      );
      fixture.beforeWrite = null;
      await fixture.tap(sharing);
      await fixture.tap(sharing);
      expect(fixture.data[desktopPlannerSharingKey], 'false');
    },
    variant: windows,
    skip: !Platform.isWindows || !const StarSyncGoogleAuthConfig().isAvailable,
  );

  for (final barrier in [false, true]) {
    testWidgets(
      'pending setup cannot be dismissed (barrier=$barrier)',
      (tester) async {
        final fixture = DesktopSettingsFixture(tester, setupComplete: false);
        await fixture.start();
        final wizard = find.text('初回セットアップ');
        final route = ModalRoute.of(tester.element(wizard))!;
        final started = Completer<void>();
        final release = Completer<void>();
        fixture.beforeWrite = (key) async {
          if (key != desktopPageModeKey) return;
          started.complete();
          await release.future;
        };
        try {
          await fixture.tap(find.text('完了'));
          expect(started.isCompleted, isTrue);
          if (barrier) {
            await tester.tapAt(const Offset(10, 10));
            await tester.pumpAndSettle();
          } else {
            await fixture.tap(find.text('あとで'));
          }
          expect(route.isCurrent, isTrue);
        } finally {
          release.complete();
          await tester.pumpAndSettle();
        }
        expect(wizard, findsNothing);
        expect(find.byType(GakujoWebApp), findsOneWidget);
        expect(fixture.data[desktopSetupCompletedKey], 'true');
      },
      variant: windows,
      skip: !Platform.isWindows,
    );
  }

  testWidgets(
    'failed setup preference leaves setup open for retry',
    (tester) async {
      final fixture = DesktopSettingsFixture(tester, setupComplete: false);
      await fixture.start();
      await fixture.tap(find.text('モバイル版'));
      fixture.beforeWrite = (key) async {
        if (key == desktopPageModeKey) {
          throw PlatformException(code: 'write_failed');
        }
      };
      await fixture.tap(find.text('完了'));
      expect(fixture.data[desktopPageModeKey], 'desktop');
      expect(fixture.data[desktopSetupCompletedKey], isNull);
      expect(find.text('初回セットアップ'), findsOneWidget);
      expect(find.text('保存できませんでした'), findsOneWidget);
      expect(
        tester
            .widget<GakujoPageModeSection>(find.byType(GakujoPageModeSection))
            .pageMode,
        GakujoPageMode.mobile,
      );
      fixture.beforeWrite = null;
      await fixture.tap(find.text('完了'));
      expect(fixture.data[desktopPageModeKey], 'mobile');
      expect(fixture.data[desktopSetupCompletedKey], 'true');
      expect(find.text('初回セットアップ'), findsNothing);
    },
    variant: windows,
    skip: !Platform.isWindows,
  );
}
