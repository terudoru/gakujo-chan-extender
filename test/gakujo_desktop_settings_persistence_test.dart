import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/gakujo_app_settings.dart';
import 'package:morebettergakujo_flutter/src/gakujo_web_app.dart';
import 'package:morebettergakujo_flutter/src/star_sync/star_sync_google_auth.dart';

import 'support/desktop_settings_fixture.dart';
import 'support/real_io_wait.dart';

class _SavedGoogle extends Fake implements StarSyncGoogleAuth {
  final restoreResult = Completer<String?>();
  int restores = 0;
  int tokens = 0;
  @override
  int generation = 0;
  @override
  String? currentEmail;

  @override
  Future<String?> restore({String? expectedEmail}) async {
    restores++;
    return currentEmail = await restoreResult.future;
  }

  @override
  Future<String> accessToken({bool forceRefresh = false}) async {
    tokens++;
    throw const StarSyncGoogleAuthException(StarSyncGoogleAuthErrorKind.network);
  }

  @override
  void cancelPendingSignIn() {}

  @override
  Future<void> signOut() async {
    generation++;
    currentEmail = null;
  }
}

void main() {
  const windows = TargetPlatformVariant({TargetPlatform.windows});

  testWidgets(
    'a saved login restores without sharing and cleanup requires confirmation on the same account',
    (tester) async {
      const owner = 'saved@example.invalid';
      const cleanup = '以前共有した学情データを削除';
      final auth = _SavedGoogle();
      final fixture = DesktopSettingsFixture(tester, googleAuth: auth);
      await fixture.start();
      expect(await waitForRealIo(tester, () => auth.restores > 0), isTrue);
      await fixture.openSettings();
      await fixture.tap(find.text('アカウントと連携').first);
      expect(find.textContaining('履修手帖'), findsNothing);
      expect(find.text(cleanup), findsNothing);
      auth.restoreResult.complete(owner);
      await tester.pumpAndSettle();
      expect(find.text(owner), findsOneWidget);
      expect(auth.tokens, 0);

      await fixture.tap(find.text(cleanup));
      expect(find.textContaining('履修手帖'), findsNothing);
      expect(find.textContaining('成績・履修情報・時間割'), findsOneWidget);
      await fixture.tap(find.text('キャンセル').last);
      expect(auth.tokens, 0);

      await fixture.tap(find.text(cleanup));
      auth.generation++;
      auth.currentEmail = 'other@example.invalid';
      await fixture.tap(find.text('削除').last);
      expect(auth.tokens, 0);
      auth.currentEmail = owner;
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();

      await fixture.tap(find.text(cleanup));
      await fixture.tap(find.text('削除').last);
      expect(auth.tokens, 1);
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      await fixture.tap(find.byTooltip(owner));
      await fixture.tap(find.text('ログアウト'));
      expect(auth.currentEmail, isNull);
      expect(find.text(cleanup), findsNothing);
      await tester.pump(const Duration(minutes: 2));
      expect(auth.restores, 1);
      expect(fixture.data[desktopPlannerSharingKey], 'true');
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
