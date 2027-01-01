import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:morebettergakujo_flutter/src/gakujo_activity_store.dart';
import 'package:morebettergakujo_flutter/src/gakujo_app_settings.dart';
import 'package:morebettergakujo_flutter/src/gakujo_download_history_store.dart';
import 'package:morebettergakujo_flutter/src/gakujo_download_request.dart';
import 'package:morebettergakujo_flutter/src/gakujo_local_prefs_store.dart';
import 'package:morebettergakujo_flutter/src/gakujo_report_draft_script.dart';
import 'package:morebettergakujo_flutter/src/gakujo_web_app.dart';
import 'package:morebettergakujo_flutter/src/secure_storage_transaction.dart';
import 'package:morebettergakujo_flutter/src/star_sync/star_sync_google_auth.dart';
import 'package:morebettergakujo_flutter/src/widgets/settings_workspace.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'support/real_io_wait.dart';

const _history = 'more_better_gakujo_download_history';
const _failures = 'more_better_gakujo_failed_downloads';
const _favorites = 'more_better_gakujo_favorites';
const _reports = 'more_better_gakujo_cached_report_lists';
const _portal = 'https://gakujo.iess.niigata-u.ac.jp/campusweb/campusportal.do';

// Serialized output of the generated list script for one fictional local draft.
const _draftReply =
    '[{"key":"mbg-report-draft:v2:https://example.test/sample#fictional",'
    '"version":2,"savedAt":1799999990000,"heading":"Fixture draft",'
    '"preview":"Fictional paragraph","text":"Fictional paragraph"}]';

class _Prefs extends Fake implements GakujoLocalPrefsStore {
  @override
  Future<GakujoLocalPrefs?> load() async => null;

  @override
  Future<void> saveAppSettings(GakujoAppSettings settings) async {}
}

class _GoogleAuth extends Fake implements StarSyncGoogleAuth {
  @override
  String? currentEmail;

  @override
  int get generation => 0;

  @override
  Future<String?> restore({String? expectedEmail}) async => currentEmail;

  var signIns = 0;
  Completer<String>? pendingSignIn;

  @override
  Future<String> signIn({
    List<String> optionalScopes = const [],
    String? loginHint,
  }) async {
    signIns++;
    pendingSignIn = Completer<String>();
    return currentEmail = await pendingSignIn!.future;
  }

  @override
  Future<void> signOut() async => currentEmail = null;

  @override
  void cancelPendingSignIn() {
    final pending = pendingSignIn;
    if (pending != null && !pending.isCompleted) {
      pending.completeError(
        const StarSyncGoogleAuthException(
          StarSyncGoogleAuthErrorKind.cancelled,
        ),
      );
    }
  }
}

class _Observer extends NavigatorObserver {
  final pushes = <Route<dynamic>>[];
  final pops = <Route<dynamic>>[];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pushes.add(route);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pops.add(route);
  }
}

class _PendingRead {
  _PendingRead(this.storageKey);
  // Drafts wait for the WebView script reply, after the journal read.
  final String? storageKey;
  final started = Completer<void>();
  final release = Completer<void>();

  Future<void> pause() async {
    started.complete();
    await release.future;
  }
}

void main() => checkSettingsShortcuts(1400);

void checkSettingsShortcuts(double width) {
  testWidgets(
    'each saved-data shortcut reserves its active Settings route at $width',
    (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      const storage = MethodChannel(
        'plugins.it_nomads.com/flutter_secure_storage',
      );
      const plugin = MethodChannel('io.jns.webview.win');
      const view = MethodChannel('io.jns.webview.win/85');
      const events = EventChannel('io.jns.webview.win/85/events');
      const notifications = MethodChannel(
        'net.yoshida.morebettergakujo/notifications',
      );
      const downloads = MethodChannel('net.yoshida.morebettergakujo/downloads');
      const launcher = MethodChannel('plugins.flutter.io/url_launcher');
      final data = {
        'more_better_gakujo_setup_completed': 'true',
        'more_better_gakujo_disabled_feature_flags': 'update_notice',
      };
      final operations = <String>[];
      final fifo = StorageOperationQueue();
      _PendingRead? pending;
      String? rejectClear;
      String? rejectRead;
      ({String key, Completer<void> started, Completer<void> release})? pendingClear;
      messenger.setMockMethodCallHandler(
        storage,
        (call) => fifo.run(() async {
          final key = call.arguments['key'] as String?;
          operations.add('${call.method}:$key');
          switch (call.method) {
            case 'read':
              if (rejectRead != null && key == rejectRead) {
                throw PlatformException(code: 'synthetic_read_failure');
              }
              final read = pending;
              if (read != null &&
                  read.storageKey == key &&
                  !read.started.isCompleted) {
                await read.pause();
              }
              return data[key];
            case 'containsKey':
              return data.containsKey(key);
            case 'readAll':
              return Map.of(data);
            case 'write':
              data[key!] = call.arguments['value'] as String;
            case 'delete':
              if (rejectClear != null && key == rejectClear) {
                throw PlatformException(code: 'synthetic_clear_failure');
              }
              final clear = pendingClear;
              if (clear != null && clear.key == key) {
                clear.started.complete();
                await clear.release.future;
              }
              data.remove(key);
            case 'deleteAll':
              data.clear();
            default:
              throw UnsupportedError(call.method);
          }
          return null;
        }),
      );
      final loads = <String>[];
      final disposed = Completer<void>();
      late MockStreamHandlerEventSink sink;
      messenger.setMockStreamHandler(
        events,
        MockStreamHandler.inline(
          onListen: (_, value) {
            sink = value;
          },
        ),
      );
      messenger.setMockMethodCallHandler(plugin, (call) async {
        if (call.method == 'initialize') return {'textureId': 85};
        if (call.method == 'dispose' && call.arguments == 85) {
          disposed.complete();
        }
        return null;
      });
      var draftReply = _draftReply;
      var failDraftReload = false;
      messenger.setMockMethodCallHandler(view, (call) async {
        if (call.method == 'loadUrl') loads.add(call.arguments as String);
        if (call.method == 'addScriptToExecuteOnDocumentCreated') {
          return 'script';
        }
        if (call.method != 'executeScript') return null;
        if (call.arguments == GakujoReportDraftScript.buildDelete(
          'mbg-report-draft:v2:https://example.test/sample#fictional',
          expectedSavedAt: 1799999990000,
        )) {
          draftReply = _draftReply
              .replaceFirst('Fixture draft', 'Updated draft')
              .replaceFirst('1799999990000', '1799999990001');
          draftReply = jsonEncode({'partial': true, 'entries': jsonDecode(draftReply)});
          return jsonEncode(false);
        }
        if (call.arguments == GakujoReportDraftScript.buildDelete(
          'mbg-report-draft:v2:https://example.test/sample#fictional',
          expectedSavedAt: 1799999990001,
        )) {
          draftReply = '[]';
          failDraftReload = true;
          return jsonEncode(true);
        }
        if (call.arguments != GakujoReportDraftScript.buildList()) {
          return jsonEncode('');
        }
        expect(
          operations,
          contains('read:more_better_gakujo_pending_draft_clear'),
        );
        final read = pending;
        if (read != null &&
            read.storageKey == null &&
            !read.started.isCompleted) {
          await read.pause();
        }
        if (failDraftReload) {
          failDraftReload = false;
          throw PlatformException(code: 'simulated_reload_failure');
        }
        return jsonEncode(draftReply);
      });
      for (final channel in [
        notifications,
        downloads,
        launcher,
        SystemChannels.platform,
      ]) {
        messenger.setMockMethodCallHandler(channel, (_) async => null);
      }
      PackageInfo.setMockInitialValues(
        appName: 'Example',
        packageName: 'example.test',
        version: '1.0.0',
        buildNumber: '1',
        buildSignature: '',
      );

      final observer = _Observer();
      final googleAuth = _GoogleAuth();
      final home = find.byTooltip(RegExp(r'^学情のHOMEへ(?: \(|$)')).hitTestable();
      final close = find
          .byWidgetPredicate(
            (widget) => switch (widget) {
              IconButton(tooltip: '閉じる') ||
              TextButton(child: Text(data: '閉じる')) => true,
              _ => false,
            },
          )
          .hitTestable();
      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.tap(finder.hitTestable());
        await tester.pumpAndSettle();
      }

      final downloadsShortcut = find.widgetWithText(ListTile, 'ダウンロード記録');
      Future<ModalRoute<dynamic>> settings(Finder shortcut, String section) async {
        await tap(find.byTooltip(RegExp(r'^設定(?: \(|$)')));
        if (shortcut.evaluate().isEmpty) {
          await tap(find.text(section).first);
        }
        return ModalRoute.of(tester.element(shortcut))!;
      }

      // A narrow window returns from the section to the list before closing.
      Future<void> backToList() async {
        final back = find.descendant(
          of: find.byType(SettingsWorkspace),
          matching: find.byTooltip('戻る'),
        );
        if (back.hitTestable().evaluate().isNotEmpty) await tap(back);
      }

      Future<void> closeSettings() async {
        await backToList();
        await tap(close);
      }

      Future<Finder> savedDataAction(String title, Finder shortcut) async {
        if (shortcut != downloadsShortcut) return shortcut;
        await tap(shortcut);
        return find.widgetWithText(ListTile, title);
      }

      try {
        final now = DateTime.now();
        final history = GakujoDownloadHistoryStore();
        await history.replaceHistory([
          GakujoDownloadHistoryEntry(
            fileName: 'Sample saved.pdf',
            courseName: 'Sample course',
            savedAt: now,
          ),
        ]);
        await history.replaceFailedDownloads([
          GakujoFailedDownloadEntry(
            id: 'sample',
            request: const GakujoDownloadRequest(
              url: 'https://example.test/002',
              method: 'GET',
              courseName: 'Sample course',
              fileName: 'Sample failed.pdf',
              formFields: {},
            ),
            canRetry: false,
            failedAt: now,
            errorMessage: 'Synthetic failure',
          ),
        ]);
        final activity = GakujoActivityStore();
        await activity.replaceFavorites([
          GakujoFavoritePage(
            title: 'Fixture timetable',
            url: '$_portal?page=main&tabId=sch',
            addedAt: now,
          ),
        ]);
        await activity.replaceReportLists([
          GakujoCachedReportList(
            title: 'Fixture reports',
            url: '$_portal?page=main&tabId=en',
            capturedAt: now,
            items: const ['Example assignment'],
          ),
        ]);
        final original = {
          for (final k in [_history, _failures, _favorites, _reports])
            k: data[k]!,
        };
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(1400, 2300);
        await tester.pumpWidget(
          MaterialApp(
            navigatorObservers: [observer],
            home: GakujoWebApp(
              localPrefsStore: _Prefs(),
              googleAuth: googleAuth,
              gakujoReachable: () async => false,
            ),
          ),
        );
        await tester.pumpAndSettle();
        sink.success({'type': 'navigationStarting', 'value': _portal});
        await tester.idle();
        sink.success({'type': 'urlChanged', 'value': _portal});
        await tester.pumpAndSettle();

        tester.view.physicalSize = Size(width < 1000 ? 390 : width, 844);
        await tester.pumpAndSettle();
        await tap(find.byTooltip(RegExp(r'^設定(?: \(|$)')));
        final report = find.descendant(
          of: find.byType(AppBar),
          matching: find.byTooltip('報告・要望'),
        );
        expect(report.hitTestable(), findsOneWidget);
        expect(
          find.descendant(
            of: report,
            matching: find.byIcon(LucideIcons.bug),
          ),
          findsOneWidget,
        );
        await tap(report);
        expect(find.text('不具合').hitTestable(), findsOneWidget);
        await tap(find.text('キャンセル'));
        final google = find.byTooltip('Google にログイン');
        if (const StarSyncGoogleAuthConfig().isAvailable) {
          // Narrow layouts open with the list of sections.
          if (width < 1000) await tap(find.text('アカウントと連携'));
          // The Drive preference's file read completes outside fake time.
          await waitForRealIo(tester, () => google.evaluate().isNotEmpty);
          await tester.ensureVisible(google);
          await tester.pumpAndSettle();
          expect(google.hitTestable(), findsOneWidget);
          // Sign-in and its queue finish outside fake time.
          Future<void> until(bool Function() done) async {
            await waitForRealIo(tester, done);
            expect(done(), isTrue);
            await tester.pump();
          }

          final cancel = find.byTooltip('Google へのログインをキャンセル');
          await tester.tap(google);
          await until(() => googleAuth.signIns == 1);
          await tester.tap(cancel.hitTestable());
          await until(() => google.evaluate().isNotEmpty);
          expect(cancel, findsNothing);

          await tester.tap(google);
          await until(() => googleAuth.signIns == 2);
          googleAuth.pendingSignIn!.complete('fixture@example.test');
          final account = find.byTooltip('fixture@example.test');
          await until(() => account.evaluate().isNotEmpty);
          expect(google, findsNothing);

          await tap(account);
          await tap(find.text('ログアウト'));
          await until(() => google.evaluate().isNotEmpty);
          expect(googleAuth.currentEmail, isNull);
          expect(account, findsNothing);
        } else {
          expect(google, findsNothing);
        }
        await closeSettings();
        tester.view.physicalSize = Size(width, 2300);
        await tester.pumpAndSettle();

        for (final (title, key, marker) in [
          ('ダウンロード履歴', _history, 'Sample saved.pdf'),
          ('失敗したダウンロード', _failures, 'Sample failed.pdf'),
          ('授業ごとの資料', _history, 'Sample course'),
          ('保存済み課題一覧', _reports, 'Fixture reports'),
          ('下書き', null, 'Fixture draft'),
          ('お気に入り', _favorites, 'Fixture timetable'),
          ('データ管理', _reports, '新着情報・期限・予定'),
        ]) {
          final shortcut = switch (title) {
            'ダウンロード履歴' || '失敗したダウンロード' || '授業ごとの資料' => downloadsShortcut,
            _ => find.widgetWithText(ListTile, title),
          };
          final section = switch (title) {
            'ダウンロード履歴' || '失敗したダウンロード' || '授業ごとの資料' => 'ダウンロード',
            'お気に入り' => 'ツールバーと画面',
            'データ管理' => '同期とデータ管理',
            _ => '課題と連絡',
          };
          final owner = await settings(shortcut, section);
          final read = pending = _PendingRead(key);
          final action = await savedDataAction(title, shortcut);
          final before = observer.pushes.length;
          await tap(action);
          expect(read.started.isCompleted, isTrue, reason: title);
          expect(observer.pushes.length, before);
          final atHold = operations.length;
          await backToList();
          if (title == '失敗したダウンロード' || title == 'データ管理') {
            expect(await tester.binding.handlePopRoute(), isTrue);
            await tester.pumpAndSettle();
          } else {
            await tester.tap(close);
            await tester.pump();
          }
          expect(observer.pops.last, same(owner));
          expect(owner.isActive, isFalse);
          if (key == null) {
            // A popped route is already inactive during its reverse animation.
            expect(owner.subtreeContext?.mounted, isTrue);
          } else {
            await tester.pumpAndSettle();
            final previousLoads = loads.length;
            await tap(home);
            expect(loads.skip(previousLoads), [gakujoHomePortalUrl]);
          }
          final newOwner = key == _favorites ? await settings(shortcut, section) : null;
          if (newOwner != null) await tap(shortcut);
          if (key != null) expect(operations.length, atHold, reason: title);
          final pushes = observer.pushes.length;
          read.release.complete();
          await tester.pumpAndSettle();
          expect(
            observer.pushes.length - pushes,
            newOwner == null ? 0 : 1,
            reason: title,
          );
          if (newOwner == null) {
            expect(home, findsOneWidget);
          } else {
            expect(find.text(marker).hitTestable(), findsOneWidget);
            await tap(close);
            expect(newOwner.isCurrent, isTrue);
            await closeSettings();
          }

          final current = await settings(shortcut, section);
          final fresh = pending = _PendingRead(key);
          await tap(await savedDataAction(title, shortcut));
          expect(fresh.started.isCompleted, isTrue);
          ModalRoute<dynamic>? cover;
          if (key == _favorites) {
            await tap(find.byTooltip('報告・要望'));
            cover = ModalRoute.of(tester.element(find.text('不具合')))!;
            expect(current.isCurrent, isFalse);
            expect(current.isActive, isTrue);
          }
          fresh.release.complete();
          await tester.pumpAndSettle();
          expect(
            find.text(marker).hitTestable(),
            findsOneWidget,
            reason: title,
          );
          if (title == '下書き') {
            messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
              if (call.method == 'Clipboard.setData') {
                throw PlatformException(code: 'clipboard_unavailable');
              }
              return null;
            });
            await tap(find.text('コピー'));
            expect(find.text('下書きをコピーできませんでした'), findsWidgets);
            expect(find.text(marker).hitTestable(), findsOneWidget);
            messenger.setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
            await tap(find.text('コピー'));
            expect(find.text('下書きをコピーしました'), findsWidgets);
            await tap(find.text('削除').hitTestable());
            expect(find.text('下書きの削除'), findsOneWidget);
            await tap(find.text('削除').hitTestable().last);
            expect(find.text('Updated draft').hitTestable(), findsOneWidget);
            expect(find.text('一部の下書きを読み込めませんでした。'), findsOneWidget);
            expect(find.textContaining('最新の内容を確認してください'), findsWidgets);
            await tap(find.text('削除').hitTestable());
            await tap(find.text('削除').hitTestable().last);
            expect(draftReply, '[]');
            expect(find.text('Updated draft'), findsNothing);
            expect(find.text('保存済みの下書きはありません。'), findsNothing);
            expect(find.text('下書きの一覧を再度開いてください。'), findsOneWidget);
            expect(find.text('下書きを削除できませんでした'), findsNothing);
            expect(find.textContaining('削除しましたが、一覧を更新できませんでした'), findsWidgets);
          }
          if (title == 'データ管理') {
            final beforeConfirmation = List<String>.of(operations);
            await tap(find.text('この端末の保存データを削除'));
            expect(find.text('端末データの削除'), findsOneWidget);
            expect(find.textContaining('コネクタの共有は続きます'), findsOneWidget);
            expect(operations, beforeConfirmation);
            await tap(find.text('キャンセル'));
            expect(operations, beforeConfirmation);
          }
          await tap(close);
          if (cover != null) {
            expect(cover.isCurrent, isTrue);
            await tap(find.text('キャンセル'));
          }
          expect(current.isCurrent, isTrue);
          await closeSettings();
          expect({for (final k in original.keys) k: data[k]}, original);
        }

        pending = null;
        for (final (title, key, marker) in [
          ('保存済み課題一覧', _reports, 'Fixture reports'),
          ('お気に入り', _favorites, 'Fixture timetable'),
        ]) {
          final shortcut = find.widgetWithText(ListTile, title);
          final owner = await settings(shortcut, title == 'お気に入り' ? 'ツールバーと画面' : '課題と連絡');
          rejectRead = key;
          await tap(shortcut);
          expect(owner.isCurrent, isTrue, reason: title);
          expect(find.textContaining('保存データを読み込めません'), findsWidgets);
          expect(data[key], original[key]);
          rejectRead = null;
          await tap(shortcut);
          expect(find.text(marker).hitTestable(), findsOneWidget);
          await tap(close);
          await closeSettings();
        }
        for (final (title, key, marker, clearLabel, failure, empty) in [
          (
            'ダウンロード履歴', _history, 'Sample saved.pdf', '履歴を削除',
            '履歴を削除できませんでした', 'まだ保存したファイルはありません。',
          ),
          (
            '失敗したダウンロード', _failures, 'Sample failed.pdf', '一覧を削除',
            '一覧を削除できませんでした', '再試行待ちのダウンロードはありません。',
          ),
        ]) {
          final otherKey = key == _history ? _failures : _history;
          final settingsRoute = await settings(downloadsShortcut, 'ダウンロード');
          await tap(await savedDataAction(title, downloadsShortcut));
          final clear = find.widgetWithText(TextButton, clearLabel);
          final dialog = ModalRoute.of(tester.element(clear))!;
          final markerFinder = find.text(marker).hitTestable();
          final otherValue = data[otherKey];
          rejectClear = key;
          await tap(clear);
          expect(find.text(failure), findsWidgets);
          expect(markerFinder, findsOneWidget);
          expect(dialog.isCurrent, isTrue);
          expect(data[key], original[key]);
          expect(data[otherKey], otherValue);

          rejectClear = null;
          await tap(clear);
          expect(dialog.isCurrent, isTrue);
          expect(find.text(empty).hitTestable(), findsOneWidget);
          expect(tester.widget<TextButton>(clear).onPressed, isNull);
          expect(data.containsKey(key), isFalse);
          expect(data[otherKey], otherValue);
          await tap(close);
          expect(settingsRoute.isCurrent, isTrue);

          data[key] = original[key]!;
          await tap(await savedDataAction(title, downloadsShortcut));
          expect(markerFinder, findsOneWidget);
          final delayed = pendingClear = (
            key: key,
            started: Completer<void>(),
            release: Completer<void>(),
          );
          await tap(clear);
          expect(delayed.started.isCompleted, isTrue);
          expect(tester.widget<TextButton>(clear).onPressed, isNull);
          expect(markerFinder, findsOneWidget);
          await tap(close);
          expect(settingsRoute.isCurrent, isTrue);
          delayed.release.complete();
          await tester.pumpAndSettle();
          pendingClear = null;
          expect(settingsRoute.isCurrent, isTrue);
          expect(data.containsKey(key), isFalse);
          expect(data[otherKey], otherValue);
          expect(tester.takeException(), isNull);
          await closeSettings();
        }
      } finally {
        final release = pending?.release;
        if (release != null && !release.isCompleted) release.complete();
        final clearRelease = pendingClear?.release;
        if (clearRelease != null && !clearRelease.isCompleted) {
          clearRelease.complete();
        }
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(minutes: 4));
        await tester.pumpAndSettle();
        await waitForRealIo(
          tester,
          () => disposed.isCompleted,
          fakeSteps: 100,
          fakeStep: const Duration(milliseconds: 10),
        );
        expect(disposed.isCompleted, isTrue);
        for (final channel in [
          storage,
          plugin,
          view,
          notifications,
          downloads,
          launcher,
          SystemChannels.platform,
        ]) {
          messenger.setMockMethodCallHandler(channel, null);
        }
        messenger.setMockStreamHandler(events, null);
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
    skip: !Platform.isWindows,
  );
}
