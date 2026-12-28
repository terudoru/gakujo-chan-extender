import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/gakujo_app_settings.dart';
import 'package:morebettergakujo_flutter/src/gakujo_local_prefs_store.dart';
import 'package:morebettergakujo_flutter/src/gakujo_web_app.dart';
import 'package:morebettergakujo_flutter/src/generated/history_marker.g.dart';
import 'package:morebettergakujo_flutter/src/secure_storage_transaction.dart';
import 'package:morebettergakujo_flutter/src/star_sync/star_sync_google_auth.dart';
import 'package:morebettergakujo_flutter/src/star_sync/star_sync_engine.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:webview_flutter_windows/webview_flutter_windows.dart' as win;

import 'support/planner_multikind_fixture.dart';
import 'support/real_io_wait.dart';

const _portal = 'https://gakujo.iess.niigata-u.ac.jp';
const _a =
    '$_portal/campusweb%3BJSESSIONID%3Dfixture/campussquare.do'
    '?_flowId=example-flow&seqNo=12&token=example#fixture';
const _cleanA =
    '$_portal/campusweb/campussquare.do?_flowId=example-flow&seqNo=12';
const _form = 'https://docs.google.com/forms/d/e/public-fixture/viewform';
const _b =
    '$_form?entry.123=blue%20sky&state=fixture&entry.123=green&embedded=true#fixture';
const _cleanB = '$_form?entry.123=blue%20sky&entry.123=green&embedded=true';
const _previous = 'Fictional previous clipboard text';
const _success = 'URLをコピーしました';
const _failure = 'URLをコピーできませんでした';
const _academicPacket = {
  'v': 1,
  'kind': 'grades',
  'tables': [
    {
      'heading': '単位修得状況照会',
      'rows': [
        ['科目名', '単位数', '評価'],
        ['合成科目', '1', '認定'],
      ],
    },
  ],
};
class _Prefs extends Fake implements GakujoLocalPrefsStore {
  @override
  Future<GakujoLocalPrefs?> load() async => null;
  @override
  Future<void> saveAppSettings(GakujoAppSettings value) async {}
}

class _Pops extends NavigatorObserver {
  final routes = <Route<dynamic>>[];

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    routes.add(route);
  }
}

class _RestoringGoogleAuth extends Fake implements StarSyncGoogleAuth {
  _RestoringGoogleAuth(this.configuredEmail, {required this.failRestore});
  final String? configuredEmail;
  final bool failRestore;
  final tried = Completer<void>();
  final restored = Completer<void>();
  @override
  String? currentEmail;
  @override
  int generation = 0;
  @override
  Future<String?> restore({String? expectedEmail}) async {
    expect(expectedEmail, configuredEmail);
    if (!tried.isCompleted) {
      tried.complete();
      if (failRestore) {
        throw const StarSyncGoogleAuthException(StarSyncGoogleAuthErrorKind.network);
      }
    }
    currentEmail = configuredEmail ?? 'resumed@example.invalid';
    generation++;
    restored.complete();
    return currentEmail;
  }

  @override
  Future<String> accessToken({bool forceRefresh = false}) async {
    throw const StarSyncGoogleAuthException(StarSyncGoogleAuthErrorKind.network);
  }
}

class _CountingGoogleAuth extends Fake implements StarSyncGoogleAuth {
  _CountingGoogleAuth(this.email);
  final String email;
  final expectedEmails = <String?>[];
  @override
  String? currentEmail;
  @override
  int generation = 0;
  @override
  Future<String?> restore({String? expectedEmail}) async {
    expectedEmails.add(expectedEmail);
    generation++;
    return currentEmail = email;
  }

  @override
  Future<String> accessToken({bool forceRefresh = false}) async {
    throw const StarSyncGoogleAuthException(StarSyncGoogleAuthErrorKind.network);
  }

  @override
  Future<bool> hasScope(String scope) async => true;
}

void main() {
  testWidgets(
    'toolbar copy reports the clipboard reply and retains the selected URL',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1250, 1450));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var viewId = 80;
      final external = _Toolbar(tester, ++viewId);
      try {
        await external.mount();
        final launches = <MethodCall>[];
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          _Toolbar._launcher,
          (call) async {
            launches.add(call);
            return true;
          },
        );
        final open = find.text('外部ブラウザで開く');
        await external.tap(find.byTooltip('メニュー'));
        await external.tap(open);
        expect(launches.single.arguments, containsPair('url', _cleanA));

        launches.clear();
        await external.visit('$_portal/campusweb/campussquare.do?token=%FF');
        await external.tap(find.byTooltip('メニュー'));
        await external.tap(open);
        expect(launches, isEmpty);
        expect(external.notices, ['このページは外部ブラウザで開けません']);
      } finally {
        await external.close();
      }
      for (final result in ['success', 'false', 'throw']) {
        final page = _Toolbar(tester, ++viewId);
        try {
          await page.mount();
          final launches = <MethodCall>[];
          tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            _Toolbar._launcher,
            (call) async {
              launches.add(call);
              if (result == 'throw') {
                throw PlatformException(code: 'shell_failed');
              }
              return result == 'success';
            },
          );
          await page.tap(find.byTooltip('メニュー'));
          expect(find.byIcon(gakujoLayoutItemIcon('menu')), findsOneWidget);
          expect(find.text('履修プランナー'), findsNothing);
          await page.tap(find.text('履修手帖を開く'));
          expect(launches, hasLength(1));
          expect(launches.single.method, 'launch');
          expect(
            launches.single.arguments,
            containsPair('url', 'https://gakujo.terudoru.com/syllabus/'),
          );
          // url_launcher maps externalApplication to both embedded modes false.
          expect(launches.single.arguments, containsPair('useSafariVC', false));
          expect(launches.single.arguments, containsPair('useWebView', false));
          expect(page.home.isCurrent, isTrue);
          expect(
            page.notices,
            result == 'success' ? isEmpty : ['外部ブラウザで開けませんでした'],
          );
          await page.tap(find.byTooltip('メニュー'));
          await page.tap(find.text('Discussions'));
          expect(launches, hasLength(2));
          expect(
            launches.last.arguments,
            containsPair(
              'url',
              'https://github.com/terudoru/gakujo-chan-extender/discussions',
            ),
          );
          expect(launches.last.arguments, containsPair('useWebView', false));
          expect(tester.takeException(), isNull);
        } finally {
          await page.close();
        }
      }
      final importer = _Toolbar(tester, ++viewId, academicFixture: true);
      const copyLabel = '学情の照会結果を履修手帖用にコピー';
      try {
        await importer.mount();
        final launches = <MethodCall>[];
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          _Toolbar._launcher,
          (call) async {
            launches.add(call);
            return true;
          },
        );
        await importer.tap(find.byTooltip('メニュー'));
        expect(find.text('学情の照会結果をプランナーに取り込む'), findsNothing);
        expect(find.text(copyLabel), findsOneWidget);
        await importer.tap(find.text(copyLabel));
        await importer.tap(find.text('成績をコピー'));
        expect(find.textContaining('成績などの個人情報です'), findsOneWidget);
        expect(await importer.readClipboard(), _previous);
        await importer.tap(find.text('キャンセル'));
        expect(await importer.readClipboard(), _previous);
        await importer.tap(find.byTooltip('メニュー'));
        await importer.tap(find.text(copyLabel));
        await importer.tap(find.text('成績をコピー'));
        await importer.tap(find.text('コピー'));
        final token = (await importer.readClipboard())!;
        expect(token, startsWith('MBGPLAN1.'));
        expect(
          jsonDecode(
            utf8.decode(
              base64Url.decode(base64Url.normalize(token.substring(9))),
            ),
          ),
          _academicPacket,
        );
        expect(
          find.textContaining('More Better Gakujo から貼り付け'),
          findsOneWidget,
        );
        expect(importer.home.isCurrent, isTrue);
        await importer.tap(find.text('履修手帖'));
        expect(
          launches.last.arguments,
          containsPair('url', 'https://gakujo.terudoru.com/syllabus/'),
        );
        expect(launches.last.arguments, containsPair('useWebView', false));
        importer._clipboard = _previous;
        expect(launches, hasLength(1));
        expect(tester.takeException(), isNull);
      } finally {
        await importer.close();
      }

      // Multi-kind background fetch: one confirmation dialog, ordered multi-token copy,
      // and identity-change abort while the confirmation dialog is open.
      final autoFetch = _Toolbar(
        tester,
        ++viewId,
        academicFixture: true,
        fetchHandler: () async => jsonEncode(jsonEncode(plannerMultiFetchPayload)),
      );
      try {
        await autoFetch.mount();
        final launches = <MethodCall>[];
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          _Toolbar._launcher,
          (call) async {
            launches.add(call);
            return true;
          },
        );
        await autoFetch.tap(find.byTooltip('メニュー'));
        await autoFetch.tap(find.text(copyLabel));
        expect(find.text('履修手帖に渡す内容'), findsNothing);
        expect(
          find.text(
            '所属・学年（候補）、成績、区分別の既修得単位数、履修登録状況を履修手帖用にコピー',
          ),
          findsOneWidget,
        );
        expect(find.textContaining('成績などの個人情報です'), findsOneWidget);
        expect(await autoFetch.readClipboard(), _previous);
        await autoFetch.tap(find.text('キャンセル'));
        expect(await autoFetch.readClipboard(), _previous);

        await autoFetch.tap(find.byTooltip('メニュー'));
        await autoFetch.tap(find.text(copyLabel));
        await autoFetch.tap(find.text('コピー'));
        final copied = (await autoFetch.readClipboard())!;
        expect(
          copied,
          File('test/support/planner_handoff_multi.txt').readAsStringSync().trim(),
        );
        expect(copied.split('\n'), hasLength(4));
        expect(find.textContaining('4件コピー完了'), findsOneWidget);
        await autoFetch.tap(find.text('履修手帖'));
        expect(launches, hasLength(1));
        expect(
          launches.single.arguments,
          containsPair('url', 'https://gakujo.terudoru.com/syllabus/'),
        );

        // Identity/navigation change while confirmation dialog is open aborts copy.
        autoFetch._clipboard = _previous;
        await autoFetch.tap(find.byTooltip('メニュー'));
        await autoFetch.tap(find.text(copyLabel));
        expect(find.text('コピー'), findsOneWidget);
        await autoFetch.emit('navigationStarting', _portal);
        await autoFetch.tap(find.text('コピー'));
        expect(await autoFetch.readClipboard(), _previous);
        expect(
          find.textContaining('学情の画面が変わりました'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      } finally {
        await autoFetch.close();
      }

      // Partial background fetch (registration only) + displayed page offers grades
      // -> one confirmation dialog listing grades + registration, clipboard has both in order.
      const regOnlyFetchPayload = {
        'v': 1,
        'packets': {
          'registration': {
            'v': 1,
            'kind': 'registration',
            'tables': [
              {
                'heading': '履修登録・登録状況照会',
                'rows': [
                  ['開講番号', '登録状況'],
                  ['269G9001', '申請中'],
                ],
              },
            ],
            'year': '2026',
          },
        },
      };
      final partialFetch = _Toolbar(
        tester,
        ++viewId,
        academicFixture: true,
        fetchHandler: () async => jsonEncode(jsonEncode(regOnlyFetchPayload)),
      );
      try {
        await partialFetch.mount();
        await partialFetch.tap(find.byTooltip('メニュー'));
        await partialFetch.tap(find.text(copyLabel));
        expect(find.text('履修手帖に渡す内容'), findsNothing);
        expect(find.text('成績、履修登録状況を履修手帖用にコピー'), findsOneWidget);
        expect(find.textContaining('成績などの個人情報です'), findsOneWidget);
        await partialFetch.tap(find.text('コピー'));
        final copied = (await partialFetch.readClipboard())!;
        final tokens = copied.split('\n');
        expect(tokens, hasLength(2));
        expect(tokens[0], startsWith('MBGPLAN1.'));
        expect(tokens[1], startsWith('MBGPLAN1.'));
        final decoded = tokens
            .map(
              (t) => jsonDecode(
                utf8.decode(
                  base64Url.decode(base64Url.normalize(t.substring(9))),
                ),
              ),
            )
            .toList();
        expect(decoded[0], _academicPacket);
        expect(
          decoded[1],
          (regOnlyFetchPayload['packets'] as Map)['registration'],
        );
        expect(find.textContaining('2件コピー完了'), findsOneWidget);
        expect(tester.takeException(), isNull);
      } finally {
        await partialFetch.close();
      }

      // Partial background fetch where displayed-page capture fails must keep fetched registration.
      final partialFetchCaptureError = _Toolbar(
        tester,
        ++viewId,
        academicFixture: true,
        fetchHandler: () async => jsonEncode(jsonEncode(regOnlyFetchPayload)),
        captureThrows: true,
      );
      try {
        await partialFetchCaptureError.mount();
        await partialFetchCaptureError.tap(find.byTooltip('メニュー'));
        await partialFetchCaptureError.tap(find.text(copyLabel));
        expect(find.text('履修登録状況を履修手帖用にコピー'), findsOneWidget);
        await partialFetchCaptureError.tap(find.text('コピー'));
        final copied = (await partialFetchCaptureError.readClipboard())!;
        expect(copied.split('\n'), hasLength(1));
        expect(
          jsonDecode(
            utf8.decode(
              base64Url.decode(base64Url.normalize(copied.substring(9))),
            ),
          ),
          (regOnlyFetchPayload['packets'] as Map)['registration'],
        );
        expect(find.textContaining('1件コピー完了'), findsOneWidget);
        expect(tester.takeException(), isNull);
      } finally {
        await partialFetchCaptureError.close();
      }

      // Background fetch throws -> falls back to displayed-page chooser unchanged.
      final fallbackOnError = _Toolbar(
        tester,
        ++viewId,
        academicFixture: true,
        fetchHandler: () async =>
            throw PlatformException(code: 'js_error', message: 'boom'),
      );
      try {
        await fallbackOnError.mount();
        await fallbackOnError.tap(find.byTooltip('メニュー'));
        await fallbackOnError.tap(find.text(copyLabel));
        expect(find.text('履修手帖に渡す内容'), findsOneWidget);
        await fallbackOnError.tap(find.text('成績をコピー'));
        await fallbackOnError.tap(find.text('コピー'));
        expect(await fallbackOnError.readClipboard(), startsWith('MBGPLAN1.'));
        expect(tester.takeException(), isNull);
      } finally {
        await fallbackOnError.close();
      }

      // Identity/navigation change while background fetch is in flight aborts cleanly.
      final inflight = Completer<Object?>();
      final abortDuringFetch = _Toolbar(
        tester,
        ++viewId,
        academicFixture: true,
        fetchHandler: () => inflight.future,
      );
      try {
        await abortDuringFetch.mount();
        await abortDuringFetch.tap(find.byTooltip('メニュー'));
        final copyItem = find.text(copyLabel);
        await tester.ensureVisible(copyItem);
        await tester.pumpAndSettle();
        await tester.tap(copyItem.hitTestable());
        await tester.pump();
        await abortDuringFetch.emit('navigationStarting', _portal);
        inflight.complete(jsonEncode(jsonEncode(plannerMultiFetchPayload)));
        await tester.pumpAndSettle();
        expect(find.text('コピー'), findsNothing);
        expect(await abortDuringFetch.readClipboard(), _previous);
        expect(
          find.textContaining('学情の画面が変わりました'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      } finally {
        await abortDuringFetch.close();
      }

      // Not logged in -> updated prompt without telling the student to open inquiry page first.
      final loggedOut = _Toolbar(tester, ++viewId);
      try {
        await loggedOut.mount();
        await loggedOut.tap(find.byTooltip('メニュー'));
        await loggedOut.tap(find.text(copyLabel));
        expect(
          loggedOut.notices,
          ['学情にログインしてから、もう一度お試しください。'],
        );
        expect(tester.takeException(), isNull);
      } finally {
        await loggedOut.close();
      }

      Future<void> onPage(Future<void> Function(_Toolbar) exercise) async {
        final page = _Toolbar(tester, ++viewId);
        try {
          await page.mount();
          await exercise(page);
          expect(page.escaped, isEmpty);
          expect(tester.takeException(), isNull);
        } finally {
          await page.close();
        }
      }

      await onPage((page) async {
        await page.copy(_cleanA, hold: true);
        expect(page.notices, isEmpty);
        expect(await page.readClipboard(), _previous);
        await page.reply(accept: false);
        expect(await page.readClipboard(), _previous);
        expect(page.home.isCurrent, isTrue);
        expect(page.notices, [_failure]);

        await page.copy(_cleanA);
        expect(await page.readClipboard(), _cleanA);
        expect(page.notices, [_success]);

        await page.visit(_b);
        expect(page.notices, [_success]);
        await page.copy(_cleanB, hold: true);
        expect(page.notices, [_success]);
        expect(await page.readClipboard(), _cleanA);
        await page.reply(accept: false);
        expect(await page.readClipboard(), _cleanA);
        expect(page.home.isCurrent, isTrue);
        expect(page.notices, [_failure]);

        await page.copy(_cleanB);
        expect(await page.readClipboard(), _cleanB);
        expect(page.notices, [_success]);
      });

      await onPage((page) async {
        await page.copy(_cleanA, hold: true);
        await page.visit(_b);
        expect(page.notices, isEmpty);
        expect(await page.readClipboard(), _previous);
        await page.reply(accept: true);
        expect(await page.readClipboard(), _cleanA);
        expect(page.notices, [_success]);
        expect(page.home.isCurrent, isTrue);
        expect(find.textContaining(_b).hitTestable(), findsNothing);
        await page.copy(_cleanB);
        expect(await page.readClipboard(), _cleanB);
      });

      for (final accept in [true, false]) {
        await onPage((page) async {
          await page.copy(_cleanA, hold: true);
          await page.tap(find.byTooltip(RegExp(r'^設定(?: \(|$)')));
          final close = find.byTooltip('閉じる').hitTestable();
          final settings = ModalRoute.of(tester.element(close))!;
          expect(settings.isCurrent, isTrue);
          expect(page.home.isCurrent, isFalse);
          expect(page.notices, isEmpty);
          await page.reply(accept: accept);
          expect(settings.isCurrent, isTrue);
          final feedback = accept ? _success : _failure;
          expect(page.notices, [feedback]);
          expect(
            ModalRoute.of(tester.element(find.text(feedback).hitTestable())),
            same(settings),
          );
          expect(await page.readClipboard(), accept ? _cleanA : _previous);
          await page.tap(close);
          expect(page.home.isCurrent, isTrue);
          expect(page.notices, [feedback]);
          await page.copy(_cleanA);
          expect(await page.readClipboard(), _cleanA);
          expect(page.notices, [_success]);
        });

        await onPage((page) async {
          await page.copy(_cleanA, hold: true);
          await page.unmount();
          await page.reply(accept: accept);
          expect(await page.readClipboard(), accept ? _cleanA : _previous);
          expect(find.byType(SnackBar), findsNothing);
        });
      }

      // Academic sharing retries the account and settings without another action.
      for (final (configuredEmail, sharingPreference, failRestore) in [
        (null, null, true),
        (null, true, false),
        (null, false, false),
        ('configured@example.invalid', null, true),
      ]) {
        final auth = _RestoringGoogleAuth(configuredEmail, failRestore: failRestore);
        final page = _Toolbar(
          tester,
          ++viewId,
          academicFixture: true,
          googleAuth: auth,
          googleSyncEmail: configuredEmail,
          plannerSharingEnabled: sharingPreference,
        );
        try {
          await page.mount();
          await page._waitFor(auth.tried, 'restore Google login on startup');
          if (configuredEmail == null) {
            expect(page.plannerCaptureStarted.isCompleted, isFalse);
            await tester.pump(const Duration(minutes: 5));
          }
          // Star sync retries a failed restore before its first sync, so a
          // brief startup failure does not leave the login looking expired.
          await page._waitFor(auth.restored, 'retry the same Google login');
          if (sharingPreference != null) {
            await page._waitFor(page.plannerPreferenceRecovered, 'retry reading the sharing preference');
          }
          if (sharingPreference != false) {
            await page._waitFor(page.plannerCaptureStarted, 'start academic data transfer');
          } else {
            await tester.pumpAndSettle();
            expect(page.plannerCaptureStarted.isCompleted, isFalse);
          }
        } finally {
          await page.close();
        }
      }

      // Star sync and Drive saving must not restore the same login twice:
      // the second restore ends the session a running sync already holds.
      const email = 'shared@example.invalid';
      final auth = _CountingGoogleAuth(email);
      final page = _Toolbar(
        tester,
        ++viewId,
        googleAuth: auth,
        googleSyncEmail: email,
        driveSavingEmail: email,
      );
      try {
        await page.mount();
        await page._waitFor(page.drivePreferenceRead, 'load Drive saving');
        for (var i = 0; i < 100; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 5)),
          );
          await tester.pump(const Duration(milliseconds: 10));
        }
        expect(auth.expectedEmails, [email]);
        expect(auth.generation, 1);
      } finally {
        await page.close();
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
    skip: !Platform.isWindows,
  );
}

class _Toolbar {
  _Toolbar(
    this.tester,
    this.id, {
    this.academicFixture = false,
    this.fetchHandler,
    this.captureThrows = false,
    this.googleAuth,
    this.googleSyncEmail,
    this.plannerSharingEnabled,
    this.driveSavingEmail,
  });
  final bool academicFixture;
  final Future<Object?> Function()? fetchHandler;
  final bool captureThrows;
  final StarSyncGoogleAuth? googleAuth;
  final String? googleSyncEmail;
  final bool? plannerSharingEnabled;
  final String? driveSavingEmail;
  final drivePreferenceRead = Completer<void>();
  final plannerPreferenceRecovered = Completer<void>();
  final plannerCaptureStarted = Completer<void>();
  final WidgetTester tester;
  final int id;
  final _pops = _Pops();
  final _writes = <String>[];
  final _accepted = <bool>[];
  final escaped = <PlatformException>[];
  final _disposed = Completer<void>();
  Completer<bool>? _pending;
  String _clipboard = _previous;
  late MockStreamHandlerEventSink _sink;
  late ModalRoute<dynamic> home;

  static const _storage = MethodChannel(
    'plugins.it_nomads.com/flutter_secure_storage',
  );
  static const _plugin = MethodChannel('io.jns.webview.win');
  static const _notifications = MethodChannel(
    'net.yoshida.morebettergakujo/notifications',
  );
  static const _downloads = MethodChannel(
    'net.yoshida.morebettergakujo/downloads',
  );
  static const _launcher = MethodChannel('plugins.flutter.io/url_launcher');
  static const _paths = MethodChannel('plugins.flutter.io/path_provider');
  late final _view = MethodChannel('io.jns.webview.win/$id');
  late final _events = EventChannel('io.jns.webview.win/$id/events');
  final _menu = find.byTooltip('メニュー');
  final _pageFinished = Completer<void>();

  Future<void> mount() async {
    final messenger = tester.binding.defaultBinaryMessenger;
    final queue = StorageOperationQueue();
    var failedPlannerPreferenceRead = false;
    final data = {
      'more_better_gakujo_setup_completed': 'true',
      'more_better_gakujo_disabled_feature_flags': 'update_notice',
      if (plannerSharingEnabled != null)
        'planner_drive_sharing_enabled': '$plannerSharingEnabled',
      if (googleSyncEmail != null)
        starSyncConfigKey: jsonEncode({
          'backend': 'googleDrive', 'googleEmail': googleSyncEmail,
        }),
      if (googleSyncEmail != null)
        starSyncStateKey: jsonEncode(StarSyncState(
          deviceId: 'synthetic-device',
          dataKey: 'synthetic-key',
          keyId: 'synthetic-key',
          boundAccount: 'synthetic-account',
        ).toJson()),
      if (academicFixture || driveSavingEmail != null)
        'more_better_gakujo_active_login_account': 'synthetic-account',
      if (driveSavingEmail != null)
        'drive_downloads_preference': jsonEncode({
          'enabled': true,
          'boundAccount': 'synthetic-account',
          'boundGoogleEmail': driveSavingEmail,
        }),
      if (googleAuth != null)
        'more_better_gakujo_planner_login_scope': jsonEncode({
          'account': 'synthetic-account',
          'student': 's' * 43,
        }),
    };
    messenger.setMockMethodCallHandler(
      _storage,
      (call) => queue.run<Object?>(() async {
        final key = call.arguments['key'] as String?;
        switch (call.method) {
          case 'read':
            if (key == 'planner_drive_sharing_enabled' && plannerSharingEnabled != null) {
              if (!failedPlannerPreferenceRead) {
                failedPlannerPreferenceRead = true;
                throw PlatformException(code: 'storage-startup-unavailable');
              }
              if (!plannerPreferenceRecovered.isCompleted) plannerPreferenceRecovered.complete();
            }
            if (key == 'drive_downloads_preference' &&
                !drivePreferenceRead.isCompleted) {
              drivePreferenceRead.complete();
            }
            if (key?.startsWith('planner_drive_capture_') == true &&
                !plannerCaptureStarted.isCompleted) {
              plannerCaptureStarted.complete();
            }
            return data[key];
          case 'write':
            data[key!] = call.arguments['value'] as String;
          case 'delete':
            data.remove(key);
          case 'containsKey':
            return data.containsKey(key);
          case 'readAll':
            return Map.of(data);
          case 'deleteAll':
            data.clear();
          default:
            throw UnsupportedError(call.method);
        }
        return null;
      }),
    );
    messenger.setMockStreamHandler(
      _events,
      MockStreamHandler.inline(
        onListen: (_, sink) {
          _sink = sink;
        },
      ),
    );
    messenger.setMockMethodCallHandler(_plugin, (call) async {
      if (call.method == 'initialize') return {'textureId': id};
      if (call.method == 'dispose' && call.arguments == id) {
        _disposed.complete();
      }
      return null;
    });
    final loads = <String>[];
    final marker = gakujoHistoryMarkerJs({'action': 'read'});
    messenger.setMockMethodCallHandler(_view, (call) async {
      if (call.method == 'loadUrl') loads.add(call.arguments as String);
      if (call.method == 'addScriptToExecuteOnDocumentCreated') return 'id';
      if (call.method != 'executeScript') return null;
      if (fetchHandler != null &&
          (call.arguments as String).contains('web_scripts/src/course_planner/fetch.ts')) {
        return await fetchHandler!();
      }
      if (academicFixture &&
          (call.arguments as String).contains(
            'web_scripts/src/course_planner/capture.ts',
          )) {
        if (captureThrows) {
          throw PlatformException(code: 'js_error', message: 'capture boom');
        }
        return jsonEncode(
          jsonEncode(
            (call.arguments as String).contains('"kind":"grades"')
                ? _academicPacket
                : ['grades'],
          ),
        );
      }
      if (call.arguments == gakujoPortalAuthStateProbeScript) {
        return jsonEncode('{"hasAuthenticatedMarker":true}');
      }
      if (call.arguments == marker && !_pageFinished.isCompleted) {
        _pageFinished.complete();
      }
      return jsonEncode('');
    });
    for (final c in [_notifications, _downloads, _launcher]) {
      messenger.setMockMethodCallHandler(c, (_) async => null);
    }
    if (driveSavingEmail != null) {
      final support = Directory.systemTemp.createTempSync('mbg_toolbar_');
      addTearDown(() => support.deleteSync(recursive: true));
      messenger.setMockMethodCallHandler(_paths, (_) async => support.path);
    }
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') return {'text': _clipboard};
      if (call.method != 'Clipboard.setData') return null;
      final text = call.arguments['text'] as String;
      _writes.add(text);
      final pending = _pending;
      final accept = pending == null || await pending.future;
      _accepted.add(accept);
      if (!accept) {
        throw PlatformException(
          code: 'Clipboard error',
          message: 'Unable to open clipboard',
          details: 1,
        );
      }
      _clipboard = text;
      return null;
    });
    PackageInfo.setMockInitialValues(
      appName: 'Example',
      packageName: 'example.test',
      version: '1',
      buildNumber: '1',
      buildSignature: '',
    );
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [_pops],
        home: GakujoWebApp(
          localPrefsStore: _Prefs(),
          toolbarLinksStore: _PlannerMenuStore(),
          googleAuth: googleAuth,
          gakujoReachable: () async => false,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(loads, hasLength(1));
    await visit(_a);
    home = ModalRoute.of(tester.element(_menu))!;
    expect(home.isCurrent, isTrue);
  }

  Future<void> _waitFor(Completer<void> signal, String reason) async {
    await waitForRealIo(
      tester,
      () => signal.isCompleted,
      fakeStep: const Duration(milliseconds: 10),
      realStep: const Duration(milliseconds: 5),
    );
    expect(signal.isCompleted, isTrue, reason: reason);
  }

  Future<void> emit(String type, Object value) async {
    _sink.success({'type': type, 'value': value});
    await tester.idle();
  }

  Future<void> visit(String url) async {
    await emit('navigationStarting', url);
    await emit('urlChanged', url);
    await emit('loadingStateChanged', win.LoadingState.loading.index);
    await emit(
      'loadingStateChanged',
      win.LoadingState.navigationCompleted.index,
    );
    if (url == _a) await _waitFor(_pageFinished, 'portal page finished');
    await tester.pumpAndSettle();
    expect(find.textContaining(url).hitTestable(), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsNothing);
  }

  Future<void> tap(Finder target) async {
    if (target.hitTestable().evaluate().isEmpty &&
        target.evaluate().length == 1) {
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
    }
    expect(target.hitTestable(), findsOneWidget);
    await tester.tap(target.hitTestable());
    await tester.pumpAndSettle();
  }

  Future<void> copy(String expected, {bool hold = false}) async {
    final before = _writes.length;
    if (hold) _pending = Completer<bool>();
    // Observe only the simulated platform rejection if it escapes the menu's
    // unawaited selection, so the test can still inspect the resulting feedback.
    await runZonedGuarded<Future<void>>(
      () async {
        await tap(_menu);
        final item = find.text('URLをコピー');
        final popup = ModalRoute.of(tester.element(item))!;
        await tap(item);
        expect(
          _pops.routes.where((route) => identical(route, popup)),
          hasLength(1),
        );
      },
      (error, stack) {
        if (error is! PlatformException || error.code != 'Clipboard error') {
          Error.throwWithStackTrace(error, stack);
        }
        escaped.add(error);
      },
    );
    expect(_writes.skip(before), [expected]);
    expect(_accepted.length, before + (hold ? 0 : 1));
  }

  Future<void> reply({required bool accept}) async {
    final pops = _pops.routes.length;
    _pending!.complete(accept);
    _pending = null;
    await tester.pump();
    await tester.pumpAndSettle();
    expect(_accepted.length, _writes.length);
    expect(_accepted.last, accept);
    expect(_pops.routes.length, pops);
  }

  Future<String?> readClipboard() async =>
      (await Clipboard.getData(Clipboard.kTextPlain))?.text;
  List<String?> get notices => find
      .descendant(of: find.byType(SnackBar), matching: find.byType(Text))
      .hitTestable()
      .evaluate()
      .map((e) => (e.widget as Text).data)
      .toList();

  Future<void> unmount() async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    await _waitFor(_disposed, 'native adapter disposal for view $id');
  }

  Future<void> close() async {
    if (_pending != null) await reply(accept: true);
    if (!_disposed.isCompleted) await unmount();
    await tester.pump(const Duration(minutes: 4));
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockStreamHandler(_events, null);
    for (final c in [
      _storage,
      _plugin,
      _view,
      _notifications,
      _downloads,
      _launcher,
      _paths,
      SystemChannels.platform,
    ]) {
      messenger.setMockMethodCallHandler(c, null);
    }
  }
}

/// The planner helpers are no longer in the default menu; these tests use a
/// saved layout that still shows them.
class _PlannerMenuStore extends GakujoToolbarLinksStore {
  @override
  Future<GakujoToolbarLayout> loadLayout() async {
    final defaults = GakujoToolbarLayout.defaults();
    final menu = [...defaults.menu];
    menu.insertAll(menu.indexOf('hostedPlanner') + 1, const [
      'coursePlanner',
      'copyCoursePlanner',
      'registrationAssist',
    ]);
    return GakujoToolbarLayout.fromJson({
      'version': 1,
      'links': {
        for (final entry in defaults.links.entries)
          entry.key: entry.value.toJson(),
      },
      'toolbar': defaults.toolbar,
      'menu': menu,
    });
  }
}
