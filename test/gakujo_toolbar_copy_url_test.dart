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
  int cancellations = 0;
  @override
  void cancelPendingSignIn() => cancellations++;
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
          expect(find.textContaining('履修手帖'), findsNothing);
          await page.tap(find.text('Discussions'));
          expect(launches, hasLength(1));
          expect(launches.single.method, 'launch');
          expect(launches.single.arguments, containsPair('useSafariVC', false));
          expect(page.home.isCurrent, isTrue);
          expect(
            page.notices,
            result == 'success' ? isEmpty : ['外部ブラウザで開けませんでした'],
          );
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

      // A saved Google session restores independently of the old sharing preference.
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
          await tester.pumpAndSettle();
          expect(page.plannerCaptureStarted.isCompleted, isFalse);
          expect(page.loads.where((url) => url.contains('gakujo.terudoru.com/syllabus')), isEmpty);
        } finally {
          await page.close();
        }
      }

      // Closing settings cancels a pending retry of the startup restore.
      final retryAuth = _RestoringGoogleAuth(null, failRestore: true);
      final retryPage = _Toolbar(tester, ++viewId, googleAuth: retryAuth);
      try {
        await retryPage.mount();
        await retryPage._waitFor(retryAuth.tried, 'attempt startup restore');
        await retryPage.tap(find.byTooltip(RegExp(r'^設定(?: \(|$)')));
        await retryPage.tap(find.byTooltip('閉じる').hitTestable());
        await tester.pump(const Duration(minutes: 2));
        expect(retryAuth.cancellations, 1);
        expect(retryAuth.restored.isCompleted, isFalse);
        expect(retryAuth.currentEmail, isNull);
      } finally {
        await retryPage.close();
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
    this.googleAuth,
    this.googleSyncEmail,
    this.plannerSharingEnabled,
    this.driveSavingEmail,
  });
  final bool academicFixture;
  final StarSyncGoogleAuth? googleAuth;
  final String? googleSyncEmail;
  final bool? plannerSharingEnabled;
  final String? driveSavingEmail;
  final drivePreferenceRead = Completer<void>();
  final plannerCaptureStarted = Completer<void>();
  final WidgetTester tester;
  final int id;
  final _pops = _Pops();
  final loads = <String>[];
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
    final marker = gakujoHistoryMarkerJs({'action': 'read'});
    messenger.setMockMethodCallHandler(_view, (call) async {
      if (call.method == 'loadUrl') loads.add(call.arguments as String);
      if (call.method == 'addScriptToExecuteOnDocumentCreated') return 'id';
      if (call.method != 'executeScript') return null;
      if ((call.arguments as String).contains('__mbgPlanner') &&
          !plannerCaptureStarted.isCompleted) {
        plannerCaptureStarted.complete();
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

/// Simulate a saved menu from before the built-in actions were retired.
class _PlannerMenuStore extends GakujoToolbarLinksStore {
  @override
  Future<GakujoToolbarLayout> loadLayout() async {
    final defaults = GakujoToolbarLayout.defaults();
    final menu = [...defaults.menu];
    menu.insertAll(0, const [
      'hostedPlanner',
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
