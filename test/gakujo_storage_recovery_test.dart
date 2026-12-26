import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind, kForwardMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/gakujo_app_settings.dart';
import 'package:morebettergakujo_flutter/src/gakujo_local_prefs_store.dart';
import 'package:morebettergakujo_flutter/src/gakujo_web_app.dart';
import 'package:morebettergakujo_flutter/src/generated/history_marker.g.dart';
import 'package:morebettergakujo_flutter/src/generated/preview_navigate.g.dart';
import 'package:morebettergakujo_flutter/src/linux_overlay_guard.dart';
import 'package:morebettergakujo_flutter/src/linux_session_settings.dart';
import 'package:morebettergakujo_flutter/src/planner_bridge/planner_page.dart';
import 'package:morebettergakujo_flutter/src/widgets/linux_download_strip.dart';
import 'package:morebettergakujo_flutter/src/widgets/linux_find_bar.dart';
import 'package:morebettergakujo_flutter/src/widgets/linux_snack_bar_strip.dart';
import 'package:morebettergakujo_flutter/src/widgets/settings_workspace.dart';
import 'package:webview_flutter_linux/webview_flutter_linux.dart';
import 'package:webview_flutter_windows/webview_flutter_windows.dart'
    as windows;

class _StartupLocalPrefsStore extends GakujoLocalPrefsStore {
  _StartupLocalPrefsStore({required this.onObservation});

  final void Function(String) onObservation;

  // Recovery must use the secure store's setup flag, not this startup mirror.
  @override
  Future<GakujoLocalPrefs?> load() async {
    onObservation('localPrefs.load.called:setupCompleted=true');
    onObservation('localPrefs.load.completed:setupCompleted=true');
    return const GakujoLocalPrefs(
      appSettings: GakujoAppSettings(setupCompleted: true),
    );
  }

  @override
  Future<void> saveAppSettings(GakujoAppSettings settings) async {
    onObservation(
      'localPrefs.saveAppSettings.called:setupCompleted=${settings.setupCompleted}',
    );
    onObservation(
      'localPrefs.saveAppSettings.completed:setupCompleted=${settings.setupCompleted}',
    );
  }
}

class _MemoryToolbarLinksStore extends GakujoToolbarLinksStore {
  @override
  Future<GakujoToolbarLayout> loadLayout() async => GakujoToolbarLayout.defaults(links);

  @override
  Future<void> saveLayout(GakujoToolbarLayout value) async {
    links = value.menu.map((id) => value.links[id]).nonNulls.toList();
  }

  List<GakujoToolbarLink> links = GakujoToolbarLink.defaults;

  @override
  Future<List<GakujoToolbarLink>> load() async => links;

  @override
  Future<void> save(List<GakujoToolbarLink> value) async => links = value;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const storage = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  const window = MethodChannel('net.yoshida.morebettergakujo/window');
  const paths = MethodChannel('plugins.flutter.io/path_provider');
  const downloads = MethodChannel('net.yoshida.morebettergakujo/downloads');
  const notifications = MethodChannel(
    'net.yoshida.morebettergakujo/notifications',
  );
  const windowsPlugin = MethodChannel('io.jns.webview.win');
  const windowsView = MethodChannel('io.jns.webview.win/73');
  const windowsEvents = EventChannel('io.jns.webview.win/73/events');
  const linuxView = MethodChannel('com.abandoft.webview_all_linux/91');
  const linuxEvents = EventChannel('com.abandoft.webview_all_linux/91/events');
  const loginProbeResult = <String, bool>{
    'hasLoginFields': true,
    'hasTwoFactorField': false,
    'hasAuthenticatedMarker': false,
  };
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Completer<void> unlock;
  late int settingsReads;
  late int loginProbes;
  final eventSinks = <String, MockStreamHandlerEventSink>{};
  final methodCalls = <String>[];
  var channelGuardScripts = 0;
  var retrying = false;
  var setupCompleted = false;
  var twoFactorFixture = false;
  var linuxAuthResult = loginProbeResult;
  var failSetupWrites = false;
  final failedSetupWrites = <String>[];
  final loadedUrls = <String>[];
  final navigationDecisions = <int, bool>{};
  bool? menuBack;
  var previewVisible = false;
  var readPreviewMarker = false;
  String? previewResult(Object? script) {
    if (!previewVisible) return null;
    if (script == gakujoHistoryMarkerJs({'action': 'read'}) && !readPreviewMarker) {
      readPreviewMarker = true;
      return jsonEncode({'active': 'visible', 'activeToken': 'fixture-preview'});
    }
    if (script == gakujoPreviewNavigateJs({'direction': 'back'})) {
      methodCalls.add('preview.back');
      return 'true';
    }
    return null;
  }
  Completer<void>? popupPause;

  setUp(() {
    LinuxWebViewPlatform.registerWith();
    unlock = Completer<void>();
    settingsReads = 0;
    loginProbes = 0;
    eventSinks.clear();
    methodCalls.clear();
    navigationDecisions.clear();
    menuBack = null;
    previewVisible = false;
    readPreviewMarker = false;
    channelGuardScripts = 0;
    retrying = false;
    setupCompleted = false;
    twoFactorFixture = false;
    linuxAuthResult = loginProbeResult;
    failSetupWrites = false;
    failedSetupWrites.clear();
    loadedUrls.clear();
    popupPause = null;
    messenger.setMockMethodCallHandler(storage, (call) async {
      methodCalls.add('storage.${call.method}');
      if (failSetupWrites && call.method == 'write') {
        failedSetupWrites.add(call.arguments['key'] as String);
        throw PlatformException(code: 'KeyringLocked');
      }
      if (call.method == 'containsKey') return false;
      if (twoFactorFixture &&
          call.method == 'read' &&
          (call.arguments as Map)['key'] == 'more_better_gakujo_2fa_secret') {
        return 'JBSWY3DPEHPK3PXP';
      }
      if (call.method == 'readAll' ||
          (call.method == 'read' &&
              (call.arguments as Map)['key'] ==
                  'more_better_gakujo_setup_completed')) {
        settingsReads++;
        if (!retrying) {
          throw PlatformException(code: 'KeyringLocked');
        }
        methodCalls.add(
          'storage.${call.method}.unlockWaiting:setupCompleted=$setupCompleted',
        );
        if (!unlock.isCompleted) await unlock.future;
        methodCalls.add(
          'storage.${call.method}.unlockCompleted:setupCompleted=$setupCompleted',
        );
        if (call.method == 'readAll') {
          return <String, String>{
            if (setupCompleted) 'more_better_gakujo_setup_completed': 'true',
          };
        }
        return setupCompleted ? 'true' : null;
      }
      return null;
    });
    messenger.setMockMethodCallHandler(window, (call) async {
      methodCalls.add('window.${call.method}');
      if (call.method == 'secretServiceStatus') return 'running';
      return null;
    });
    messenger.setMockMethodCallHandler(paths, (call) async {
      methodCalls.add('paths.${call.method}');
      throw MissingPluginException('No local preferences in this test');
    });
    messenger.setMockMethodCallHandler(downloads, (call) async {
      methodCalls.add('downloads.${call.method}');
      if (call.method == 'getDownloadRoot') return {'isConfigured': false};
      throw MissingPluginException();
    });
    messenger.setMockMethodCallHandler(notifications, (call) async {
      methodCalls.add('notifications.${call.method}');
      if (call.method == 'takePendingNotificationUrl') return null;
      throw MissingPluginException();
    });
    messenger.setMockMethodCallHandler(windowsPlugin, (call) async {
      methodCalls.add('windowsPlugin.${call.method}');
      if (call.method == 'initialize') return {'textureId': 73};
      return null;
    });
    messenger.setMockMethodCallHandler(windowsView, (call) async {
      methodCalls.add('windowsView.${call.method}');
      if (call.method == 'loadUrl') {
        loadedUrls.add(call.arguments as String);
      }
      if (call.method == 'executeScript' && previewVisible) {
        final result = previewResult(call.arguments);
        if (result != null) return jsonEncode(result);
        if (call.arguments == gakujoPortalAuthStateProbeScript) {
          return jsonEncode(loginProbeResult);
        }
        return jsonEncode('');
      }
      if (call.method == 'executeScript' && popupPause != null) {
        final script = call.arguments as String;
        if (script == gakujoPortalAuthStateProbeScript) {
          return jsonEncode({
            ...loginProbeResult,
            'hasLoginFields': !twoFactorFixture,
            'hasTwoFactorField': twoFactorFixture,
          });
        }
        // Classify the scripts without storing their configs.
        final timeoutHook = script.indexOf(
          '// web_scripts/src/timeout_popup/main.ts',
        );
        if (timeoutHook >= 0) {
          methodCalls.add(
            script.indexOf('window.__MBG_LOGIN_OBSERVER_INSTALLED') >
                    timeoutHook
                ? 'loginAndTimeoutHooks'
                : 'timeoutPopup',
          );
          await popupPause!.future;
        } else if (script.contains(
          '// web_scripts/src/login_autofill_assist/main.ts',
        )) {
          methodCalls.add('passwordAutofill');
        } else if (script.contains(
          '// web_scripts/src/two_factor_autofill/main.ts',
        )) {
          methodCalls.add('twoFactorAutofill');
        }
      }
      return null;
    });
    messenger.setMockMethodCallHandler(LinuxWebViewController.rootChannel, (
      call,
    ) async {
      methodCalls.add('linuxRoot.${call.method}');
      if (call.method == 'createWebView') return 91;
      return null;
    });
    messenger.setMockMethodCallHandler(linuxView, (call) async {
      methodCalls.add('linuxView.${call.method}');
      if (call.method == 'setHistoryMenuState') {
        menuBack = call.arguments['back'] as bool;
      }
      if (call.method == 'holdFormResubmission') return true;
      if (call.method == 'completeNavigationRequest') {
        navigationDecisions[call.arguments['requestId'] as int] =
            call.arguments['allow'] as bool;
      }
      if (call.method == 'loadRequest') {
        loadedUrls.add(call.arguments['url'] as String);
      }
      if (call.method == 'runJavaScript' &&
          ((call.arguments as Map)['script'] as String).contains(
            '// web_scripts/src/channel_guard/main.ts',
          )) {
        // Classify the install call without retaining its script/capability.
        channelGuardScripts++;
        methodCalls.add('channelGuardInstallObserved');
      }
      if (call.method == 'runJavaScriptReturningResult') {
        final script = (call.arguments as Map)['script'];
        final result = previewResult(script);
        if (result != null) return result;
        if (script == gakujoPortalAuthStateProbeScript) {
          loginProbes++;
          return linuxAuthResult;
        }
        return '';
      }
      return null;
    });
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    for (final channel in [
      storage,
      window,
      paths,
      downloads,
      notifications,
      windowsPlugin,
      windowsView,
      LinuxWebViewController.rootChannel,
      linuxView,
    ]) {
      messenger.setMockMethodCallHandler(channel, null);
    }
    for (final channel in [windowsEvents, linuxEvents]) {
      messenger.setMockStreamHandler(channel, null);
    }
  });

  testWidgets('toolbar links are edited from Settings and navigate in saved order', (tester) async {
    retrying = true;
    setupCompleted = true;
    unlock.complete();
    final menuStore = _MemoryToolbarLinksStore();
    const gradeUrl = 'https://gakujo.iess.niigata-u.ac.jp/campusweb/campusportal.do?page=main&tabId=si';
    final visited = <String>[];
    messenger.setMockMethodCallHandler(windowsView, (call) async {
      if (call.method == 'loadUrl' && call.arguments is String) {
        visited.add(call.arguments as String);
      }
      return null;
    });
    await tester.pumpWidget(MaterialApp(home: GakujoWebApp(toolbarLinksStore: menuStore)));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('メニュー'));
    await tester.pumpAndSettle();
    expect(find.text('ツールバーとメニューを編集'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip(RegExp(r'^設定(?: \(|$)')));
    await tester.pumpAndSettle();
    final settings = find.text('ツールバーと画面');
    await tester.ensureVisible(settings);
    await tester.tap(settings);
    await tester.pumpAndSettle();
    final editor = find.text('ツールバーとメニューを編集');
    await tester.ensureVisible(editor);
    await tester.tap(editor);
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('初期状態に戻す'));
    await tester.tap(find.text('初期状態に戻す'));
    await tester.pumpAndSettle();
    final existing = find.text('成績');
    await tester.ensureVisible(existing);
    await tester.tap(existing);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, '成績表');
    await tester.tap(find.text('適用'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    if (find.byKey(SettingsWorkspace.searchKey).evaluate().isNotEmpty) {
      await tester.tap(find.byTooltip('閉じる'));
      await tester.pumpAndSettle();
    }

    await tester.tap(find.byTooltip('メニュー'));
    await tester.pumpAndSettle();
    expect(find.text('ツールバーとメニューを編集'), findsNothing);
    expect(find.text('成績'), findsNothing);
    expect(menuStore.links.first.label, '成績表');
    await tester.tap(find.text('成績表'));
    await tester.pumpAndSettle();
    expect(visited, contains(gradeUrl));
    await tester.pumpWidget(const SizedBox());
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}), skip: !Platform.isWindows);

  for (final twoFactor in [false, true]) {
    testWidgets(
      'autofill follows the combined login and timeout hooks (2FA=$twoFactor)',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        twoFactorFixture = twoFactor;
        retrying = true;
        setupCompleted = true;
        unlock.complete();
        messenger.setMockStreamHandler(
          windowsEvents,
          MockStreamHandler.inline(
            onListen: (_, sink) {
              eventSinks[windowsEvents.name] = sink;
            },
          ),
        );
        await tester.pumpWidget(
          MaterialApp(
            home: GakujoWebApp(
              localPrefsStore: _StartupLocalPrefsStore(
                onObservation: methodCalls.add,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        const url =
            'https://gakujo.iess.niigata-u.ac.jp/campusweb/campusportal.do';
        final sink = eventSinks[windowsEvents.name]!;
        sink.success({'type': 'urlChanged', 'value': url});
        await tester.pumpAndSettle();
        expect(find.text('読み込み中: $url'), findsNothing);

        final pendingHooks = popupPause = Completer<void>();
        final autofill = methodCalls.where((call) => call.endsWith('Autofill'));
        try {
          methodCalls.clear();
          sink.success({
            'type': 'loadingStateChanged',
            'value': windows.LoadingState.navigationCompleted.index,
          });
          await tester.pumpAndSettle();
          expect(autofill, isEmpty);
          expect(
            methodCalls.where((call) => call == 'loginAndTimeoutHooks'),
            hasLength(1),
          );
        } finally {
          pendingHooks.complete();
        }
        await tester.pumpAndSettle();
        expect(
          autofill.firstOrNull,
          twoFactor ? 'twoFactorAutofill' : 'passwordAutofill',
          reason: methodCalls.join(', '),
        );
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
        debugDefaultTargetPlatformOverride = null;
      },
      skip: !Platform.isWindows,
    );
  }

  Future<void> openLinuxPortal(
    WidgetTester tester, {
    bool locked = false,
    Future<bool> Function()? reachable,
  }) async {
    retrying = !locked;
    unlock.complete();
    messenger.setMockStreamHandler(
      linuxEvents,
      MockStreamHandler.inline(
        onListen: (_, sink) {
          eventSinks[linuxEvents.name] = sink;
        },
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: GakujoWebApp(
          gakujoReachable: reachable,
          localPrefsStore: _StartupLocalPrefsStore(
            onObservation: methodCalls.add,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  const portal = 'https://gakujo.iess.niigata-u.ac.jp/campusweb/';
  const failed = '${portal}offline';
  const external = 'https://www.niigata-u.ac.jp/news/';

  Future<void> linuxFailure(WidgetTester tester, {String url = failed}) async {
    final events = eventSinks[linuxEvents.name]!;
    events.success({
      'type': 'webResourceError',
      'errorType': 'connect',
      'description': 'Connection refused',
      'isForMainFrame': true,
      'url': url,
    });
    await tester.pump();
    // WebKitGTK can finish at the URL of the previous document.
    events.success({'type': 'pageFinished', 'url': portal});
    await tester.pump();
  }

  testWidgets(
    'Linux saved notices identify the actual download folder',
    (tester) async {
      setupCompleted = true;
      await openLinuxPortal(tester);
      try {
        final events = eventSinks[linuxEvents.name]!;
        final home = Platform.environment['HOME']!;
        final folders = {
          '/example/Downloads': '「Downloads」に保存しました',
          '/example/授業資料': '「授業資料」に保存しました',
          home: 'ホームフォルダに保存しました',
          '/example/${'前期' * 25}配布資料': '「${'前期' * 8}…前期前期配布資料」に保存しました',
          '/': '「/」に保存しました',
        };
        for (final folder in folders.entries) {
          events.success({
            'type': 'downloadSaved',
            'url': '${portal}file',
            'path': '${folder.key == '/' ? '' : folder.key}/file.pdf',
          });
          await tester.pumpAndSettle();
          expect(find.text(folder.value), findsOneWidget);
        }
        expect(find.text('file.pdf'), findsNWidgets(folders.length));
      } finally {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
    skip: !Platform.isLinux,
  );

  testWidgets(
    'Linux messages keep the page anchored at minimum window size',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(960, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      setupCompleted = true;
      await openLinuxPortal(tester);
      try {
        final events = eventSinks[linuxEvents.name]!;
        Rect page() => tester.getRect(find.byType(LinuxOverlayGuard));
        final initial = page();
        events.success({'type': 'downloadFailed', 'url': '${portal}missing.pdf'});
        await tester.pumpAndSettle();
        expect(find.textContaining('missing.pdf'), findsOneWidget);
        expect(page().top, initial.top);
        for (var i = 0; i < 5; i++) {
          events.success({
            'type': 'downloadSaved',
            'url': '${portal}file$i',
            'path': '/Downloads/file$i.pdf',
          });
          events.success({
            'type': 'unmanagedDownloadProgress',
            'id': 'job$i',
            'suggestedFilename': 'next$i.pdf',
            'bytesReceived': 10,
            'totalBytes': 100,
            'status': 'downloading',
          });
        }
        await tester.pumpAndSettle();
        expect(find.text('file4.pdf'), findsOneWidget);
        expect(find.byType(LinuxDownloadStrip), findsNWidgets(5));
        expect(page().top, initial.top);
        expect(page().height, greaterThanOrEqualTo(initial.height * .55 - 1));
        await tester.pump(const Duration(seconds: 13));
        await tester.pumpAndSettle();
        expect(find.textContaining('missing.pdf'), findsNothing);
        expect(find.text('file4.pdf'), findsNothing);
        expect(page().top, initial.top);
      } finally {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
    skip: !Platform.isLinux,
  );

  testWidgets(
    'Linux planner owns its messages, dialog focus, zoom and page search',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      setupCompleted = true;
      await openLinuxPortal(tester);
      const view = MethodChannel('com.abandoft.webview_all_linux/92');
      const stream = EventChannel('com.abandoft.webview_all_linux/92/events');
      const launcher = MethodChannel('plugins.flutter.io/url_launcher');
      final calls = <MethodCall>[];
      final tooltips = <String?>[];
      messenger.setMockMethodCallHandler(LinuxWebViewController.rootChannel,
          (call) async {
        if (call.method == 'setFlutterTooltip') {
          tooltips.add(call.arguments['message'] as String?);
        }
        return call.method == 'createWebView' ? 92 : null;
      });
      messenger.setMockMethodCallHandler(view, (call) async {
        calls.add(call);
        return call.method == 'hasFocus' ? true : null;
      });
      messenger.setMockStreamHandler(stream, MockStreamHandler.inline(
        onListen: (_, sink) {
          eventSinks[stream.name] = sink;
        },
      ));
      messenger.setMockMethodCallHandler(launcher, (call) async => false);
      try {
        await tester.tap(find.byTooltip('メニュー'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('履修手帖'));
        await tester.tap(find.text('履修手帖'));
        await tester.pumpAndSettle();
        final planner = find.byType(HostedPlannerPage);
        expect(planner, findsOneWidget);
        final scope = calls.firstWhere((c) => c.method == 'setBlobDownloadScope');
        expect(scope.arguments, {'scope': 'https://gakujo.terudoru.com/syllabus/'});
        expect(calls.indexOf(scope), lessThan(calls.indexWhere((c) => c.method == 'loadRequest')));
        expect(methodCalls, isNot(contains('linuxView.setBlobDownloadScope')));
        final events = eventSinks[stream.name]!;
        events.success({
          'type': 'navigationRequest',
          'requestId': 123,
          'url': 'https://example.invalid/manual',
        });
        await tester.pumpAndSettle();
        final strip = find.descendant(
          of: planner, matching: find.byType(LinuxSnackBarStrip),
        );
        expect(find.descendant(
          of: strip, matching: find.text('外部ブラウザで開けませんでした'),
        ), findsOneWidget);
        final guard = find.descendant(
          of: planner, matching: find.byType(LinuxOverlayGuard),
        );
        expect(tester.getRect(strip).top, tester.getRect(guard).bottom);
        events.success({'type': 'findRequested'});
        await tester.pumpAndSettle();
        expect(find.byType(LinuxFindBar), findsOneWidget);
        await tester.enterText(find.byType(TextField), '授業');
        await tester.pump(const Duration(milliseconds: 180));
        expect(calls.lastWhere((c) => c.method == 'findText').arguments,
            {'text': '授業', 'forward': true});
        events.success({'type': 'findResult', 'matches': 3, 'found': true});
        await tester.pumpAndSettle();
        expect(find.text('3件'), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.byType(LinuxFindBar), findsNothing);
        expect(calls.lastWhere((c) => c.method == 'findFinish').arguments,
            {'focusPage': true});
        events.success({'type': 'keyZoom', 'action': 'in'});
        events.success({'type': 'wheelZoom', 'dy': -1, 'x': 0, 'y': 0});
        events.success({'type': 'keyZoom', 'action': 'reset'});
        await tester.pump();
        final zooms = calls.where((c) => c.method == 'setZoomFactor')
            .map((c) => c.arguments['zoomFactor']);
        expect(zooms, [1.1, closeTo(1.2, .001), 1.0]);
        unawaited(showDialog<void>(
          context: tester.element(planner),
          builder: (context) => AlertDialog(actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('OK'),
            ),
          ]),
        ));
        await tester.pumpAndSettle();
        expect(tester.widget<LinuxOverlayGuard>(guard).forceObscured, isTrue);
        expect(calls.any((c) => c.method == 'takeSnapshot'), isTrue);
        const blob = 'blob:https://gakujo.terudoru.com/381f178c-43f3-405a-870a-777708c1cd27';
        events.success({'type': 'downloadFailed', 'url': blob, 'description': blob});
        await tester.pumpAndSettle();
        expect(find.descendant(
          of: strip, matching: find.text('ファイルを保存できませんでした'),
        ), findsOneWidget);
        expect(find.textContaining('381f178c'), findsNothing);
        events.success({'type': 'keyZoom', 'action': 'out'});
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        expect(zooms.length, 3);
        expect(calls.any((c) => c.method == 'requestFocus'), isTrue);
        expect(tester.widget<LinuxOverlayGuard>(guard).forceObscured, isFalse);
        void progress(String status) => events.success({
          'type': 'unmanagedDownloadProgress',
          'id': 'planner-export',
          'suggestedFilename': '時間割.png',
          'bytesReceived': 30,
          'totalBytes': 100,
          'status': status,
        });
        progress('downloading');
        await tester.pumpAndSettle();
        expect(find.text('30%'), findsOneWidget);
        await tester.tap(find.text('キャンセル'));
        await tester.pumpAndSettle();
        expect(calls.lastWhere((c) => c.method == 'cancelDownload').arguments,
            {'id': 'planner-export'});
        progress('cancelled');
        events.success({
          'type': 'downloadSaved',
          'url': blob,
          'path': 'file://network.invalid/時間割.ics',
        });
        await tester.pumpAndSettle();
        expect(find.byType(LinuxDownloadStrip), findsNothing);
        expect(find.text('時間割.ics を保存しました'), findsOneWidget);
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer();
        await mouse.moveTo(tester.getCenter(find.text('時間割.ics を保存しました')));
        await tester.pump();
        expect(tooltips.last, '時間割.ics');
        await mouse.removePointer();
        // Exercise the real open action without making any filesystem request.
        await tester.tap(find.text('開く'));
        await tester.pumpAndSettle();
        expect(find.text('ネットワーク上の保存先は開けません'), findsOneWidget);
        progress('downloading');
        await tester.pumpAndSettle();
        Navigator.pop(tester.element(planner));
        await tester.pumpAndSettle();
        progress('completed');
        events.success({'type': 'downloadFailed', 'url': blob});
        await tester.pumpAndSettle();
        expect(find.byType(LinuxDownloadStrip), findsNothing);
        expect(find.byType(LinuxSnackBarStrip), findsNothing);
        eventSinks[linuxEvents.name]!.success({'type': 'findRequested'});
        await tester.pumpAndSettle();
        expect(find.byType(LinuxFindBar), findsOneWidget);
        expect(find.text('授業'), findsNothing);
      } finally {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
        messenger.setMockMethodCallHandler(view, null);
        messenger.setMockStreamHandler(stream, null);
        messenger.setMockMethodCallHandler(launcher, null);
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
    skip: !Platform.isLinux,
  );

  testWidgets(
    'cancelling a form reload keeps Back attached to the open preview',
    (tester) async {
      setupCompleted = true;
      previewVisible = true;
      if (Platform.isWindows) {
        messenger.setMockStreamHandler(windowsEvents, MockStreamHandler.inline(
          onListen: (_, sink) {
            eventSinks[windowsEvents.name] = sink;
          },
        ));
      }
      await openLinuxPortal(tester);
      try {
        if (Platform.isWindows) {
          final sink = eventSinks[windowsEvents.name]!;
          sink.success({'type': 'urlChanged', 'value': portal});
          await tester.pump();
          sink.success({
            'type': 'loadingStateChanged',
            'value': windows.LoadingState.navigationCompleted.index,
          });
        } else {
          final sink = eventSinks[linuxEvents.name]!;
          sink.success({'type': 'pageStarted', 'url': portal});
          await tester.pump();
          sink.success({'type': 'pageFinished', 'url': portal});
        }
        await tester.pumpAndSettle();
        // A mouse history request reads the current preview marker even if
        // startup scripts have not yet finished installing.
        if (Platform.isWindows) {
          await tester.tap(
            find.byType(windows.Webview),
            kind: PointerDeviceKind.mouse,
            buttons: kForwardMouseButton,
          );
          await tester.pumpAndSettle();
        } else {
          eventSinks[linuxEvents.name]!.success({
            'type': 'mouseHistoryNavigation',
            'direction': 'forward',
          });
          await tester.pumpAndSettle();
          expect(menuBack, isTrue);
        }
        final back = find.byTooltip(RegExp(r'^前のページ'));
        expect(back, findsOneWidget);
        expect(readPreviewMarker, isTrue);
        bool backEnabled() => tester.widget<GakujoNavigationActions>(
          find.byType(GakujoNavigationActions),
        ).canGoBack;
        expect(backEnabled(), isTrue);
        await tester.tap(find.byTooltip(RegExp(r'^再読み込み')));
        await tester.pump();
        Future<ByteData?>? reply;
        if (Platform.isWindows) {
          reply = messenger.handlePlatformMessage(
            windowsView.name,
            const StandardMethodCodec().encodeMethodCall(
              const MethodCall('confirmFormResubmission'),
            ),
            null,
          );
        } else {
          eventSinks[linuxEvents.name]!.success({
            'type': 'navigationRequest',
            'requestId': 27,
            'url': portal,
            'isFormResubmission': true,
          });
        }
        await tester.pumpAndSettle();
        await tester.tap(find.text('キャンセル'));
        await tester.pumpAndSettle();
        if (reply != null) {
          expect(const StandardMethodCodec().decodeEnvelope((await reply)!), isFalse);
        } else {
          expect(navigationDecisions[27], isFalse);
        }
        expect(find.byType(LinearProgressIndicator), findsNothing);
        expect(backEnabled(), isTrue);
        methodCalls.clear();
        await tester.tap(back);
        await tester.pumpAndSettle();
        expect(methodCalls, contains('preview.back'));

        // Only a subsequent accepted reload may discard this page's state.
        if (Platform.isWindows) {
          eventSinks[windowsEvents.name]!.success({
            'type': 'navigationStarting',
            'value': portal,
            'isReload': true,
          });
        } else {
          eventSinks[linuxEvents.name]!.success({'type': 'reloadAccepted'});
        }
        await tester.pumpAndSettle();
        expect(backEnabled(), isFalse);
      } finally {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      }
    },
    variant: TargetPlatformVariant.only(
      Platform.isWindows ? TargetPlatform.windows : TargetPlatform.linux,
    ),
    skip: !Platform.isLinux && !Platform.isWindows,
  );

  testWidgets(
    'Linux portal discards a form confirmation after navigation',
    (tester) async {
      setupCompleted = true;
      await openLinuxPortal(tester);
      try {
        final events = eventSinks[linuxEvents.name]!;
        for (final id in [1, 2, 3]) {
          events.success({
            'type': 'navigationRequest',
            'requestId': id,
            'url': portal,
            'isFormResubmission': true,
          });
          await tester.pumpAndSettle();
          expect(find.text('フォームを再送信しますか？'), findsOneWidget);
          expect(navigationDecisions.containsKey(id), isFalse);
          if (id == 3) {
            events.success({'type': 'pageStarted', 'url': '${portal}other'});
            await tester.pump();
            events.success({'type': 'pageFinished', 'url': '${portal}other'});
            await tester.pumpAndSettle();
          }
          await tester.tap(find.text(id == 1 ? 'キャンセル' : '再送信'));
          await tester.pumpAndSettle();
          expect(navigationDecisions[id], id == 2);
        }
      } finally {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
    skip: !Platform.isLinux,
  );

  for (final action in ['toolbar', 'reload', 'bypass']) {
    testWidgets(
      'Linux $action retries the failed address, then reloads normally',
      (tester) async {
        setupCompleted = true;
        await openLinuxPortal(tester, reachable: () async => false);
        try {
          final events = eventSinks[linuxEvents.name]!;
          Future<void> reload() async {
            if (action == 'toolbar') {
              await tester.tap(find.byTooltip('再読み込み (Ctrl+R)'));
            } else {
              events.success({
                'type': 'reloadRequested',
                'bypassCache': action == 'bypass',
              });
            }
            await tester.pump();
          }

          for (final (previous, target) in [
            (false, failed),
            (true, failed),
            (true, external),
          ]) {
            if (previous) {
              events.success({'type': 'pageStarted', 'url': portal});
              await tester.pump();
              events.success({'type': 'pageFinished', 'url': portal});
              await tester.pumpAndSettle();
            }
            events.success({
              'type': 'pageStarted',
              'url': previous ? '${portal}redirect' : failed,
            });
            await tester.pump();
            await linuxFailure(tester, url: target);
            expect(find.textContaining('オフライン'), findsOneWidget);
            loadedUrls.clear();
            methodCalls.clear();
            await reload();
            expect(loadedUrls, [target]);
            expect(methodCalls, isNot(contains('linuxView.reload')));
          }
          events.success({'type': 'pageStarted', 'url': failed});
          await tester.pump();
          events.success({'type': 'pageFinished', 'url': failed});
          await tester.pumpAndSettle();
          expect(find.textContaining('オフライン'), findsNothing);
          loadedUrls.clear();
          methodCalls.clear();
          await reload();
          expect(loadedUrls, isEmpty);
          expect(methodCalls.where((c) => c.startsWith('linuxView.reload')), [
            action == 'bypass' ? 'linuxView.reloadBypassCache' : 'linuxView.reload',
          ]);
        } finally {
          await tester.pumpWidget(const SizedBox());
          await tester.pumpAndSettle();
        }
      },
      variant: TargetPlatformVariant.only(TargetPlatform.linux),
      skip: !Platform.isLinux,
    );
  }

  testWidgets(
    'Linux refuses a blocked redirect target on retry',
    (tester) async {
      setupCompleted = true;
      await openLinuxPortal(tester, reachable: () async => false);
      try {
        final events = eventSinks[linuxEvents.name]!;
        events.success({'type': 'pageStarted', 'url': failed});
        await tester.pump();
        await linuxFailure(tester, url: 'https://example.invalid/redirect');
        loadedUrls.clear();
        events.success({'type': 'reloadRequested', 'bypassCache': false});
        await tester.pump();
        expect(loadedUrls, [failed]);
      } finally {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
    skip: !Platform.isLinux,
  );

  for (final input in ['toolbar', 'native']) {
    testWidgets(
      'Linux $input Back dismisses the failure without skipping the visible page',
      (tester) async {
        setupCompleted = true;
        await openLinuxPortal(tester, reachable: () async => true);
        try {
          final events = eventSinks[linuxEvents.name]!;
          events.success({'type': 'pageStarted', 'url': portal});
          await tester.pump();
          events.success({'type': 'pageFinished', 'url': portal});
          await tester.pumpAndSettle();
          expect(menuBack, isFalse);
          final previousInstalls = channelGuardScripts;
          events.success({'type': 'pageStarted', 'url': failed});
          await tester.pump();
          await linuxFailure(tester);
          await tester.pumpAndSettle();
          expect(find.textContaining('オフライン'), findsOneWidget);
          loadedUrls.clear();
          methodCalls.clear();
          expect(menuBack, isTrue);
          if (input == 'toolbar') {
            await tester.tap(find.byTooltip('前のページ (Alt+←)'));
          } else {
            events.success({'type': 'mouseHistoryNavigation', 'direction': 'back'});
          }
          await tester.pumpAndSettle();
          await tester.pump(const Duration(seconds: 10));
          expect(find.textContaining('オフライン'), findsNothing);
          expect(channelGuardScripts, greaterThan(previousInstalls));
          expect(menuBack, isFalse);
          expect(methodCalls, isNot(contains('linuxView.goBack')));
          expect(loadedUrls, isEmpty);
          events.success({'type': 'reloadRequested', 'bypassCache': false});
          await tester.pump();
          expect(methodCalls, contains('linuxView.reload'));
          expect(loadedUrls, isEmpty);
        } finally {
          await tester.pumpWidget(const SizedBox());
          await tester.pumpAndSettle();
        }
      },
      variant: TargetPlatformVariant.only(TargetPlatform.linux),
      skip: !Platform.isLinux,
    );
  }

  testWidgets(
    'Linux keeps the committed document when a load becomes a download',
    (tester) async {
      setupCompleted = true;
      await openLinuxPortal(tester);
      try {
        final events = eventSinks[linuxEvents.name]!;
        events.success({'type': 'pageStarted', 'url': portal});
        await tester.pump();
        events.success({'type': 'pageFinished', 'url': portal});
        await tester.pumpAndSettle();
        final probes = loginProbes;
        events.success({'type': 'pageStarted', 'url': '${portal}attachment'});
        await tester.idle();
        await tester.pump();
        expect(find.byType(LinearProgressIndicator), findsOneWidget);
        // A policy interruption is consumed natively. The previous URL
        // is still current when WebKit delivers the matching finish.
        events.success({'type': 'pageFinished', 'url': portal});
        await tester.pumpAndSettle();
        expect(loginProbes, greaterThan(probes));
        expect(find.byType(LinearProgressIndicator), findsNothing);
        expect(find.text('ページを読み込めません'), findsNothing);
        loadedUrls.clear();
        methodCalls.clear();
        await tester.tap(find.byTooltip('再読み込み (Ctrl+R)'));
        await tester.pump();
        expect(loadedUrls, isEmpty);
        expect(methodCalls, contains('linuxView.reload'));
      } finally {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
    skip: !Platform.isLinux,
  );

  for (final beforeHide in [true, false]) {
    testWidgets(
      'Linux retries without focus (failure before hiding: $beforeHide)',
      (tester) async {
        setupCompleted = true;
        var probes = 0;
        await openLinuxPortal(tester, reachable: () async {
          probes++;
          return true;
        });
        final lifecycle = tester.binding.handleAppLifecycleStateChanged;
        try {
          eventSinks[linuxEvents.name]!.success({'type': 'pageStarted', 'url': failed});
          await tester.pump();
          loadedUrls.clear();
          if (beforeHide) await linuxFailure(tester, url: external);
          lifecycle(AppLifecycleState.inactive);
          lifecycle(AppLifecycleState.hidden);
          await tester.pump(const Duration(seconds: 10));
          expect(probes, 0);
          expect(loadedUrls, isEmpty);
          lifecycle(AppLifecycleState.inactive);
          if (!beforeHide) await linuxFailure(tester);
          await tester.pump(const Duration(seconds: 10));
          expect(probes, 1);
          expect(loadedUrls, [beforeHide ? external : failed]);
          lifecycle(AppLifecycleState.resumed);
          await tester.pump(const Duration(seconds: 10));
          expect(probes, 1);
          expect(loadedUrls, [beforeHide ? external : failed]);
        } finally {
          if (tester.binding.lifecycleState != AppLifecycleState.resumed) {
            lifecycle(AppLifecycleState.resumed);
          }
          await tester.pumpWidget(const SizedBox());
          await tester.pumpAndSettle();
        }
      },
      variant: TargetPlatformVariant.only(TargetPlatform.linux),
      skip: !Platform.isLinux,
    );
  }

  testWidgets(
    'Linux distinguishes first sign-in and logout from an expired session',
    (tester) async {
      setupCompleted = true;
      await openLinuxPortal(tester);
      try {
        final events = eventSinks[linuxEvents.name]!;
        const base = 'https://gakujo.iess.niigata-u.ac.jp/campusweb/';
        final warning = find.text('ログインが切れた可能性があります');
        Future<void> load(String page, Map<String, bool> result) async {
          linuxAuthResult = result;
          final probes = loginProbes;
          events.success({'type': 'pageStarted', 'url': '$base$page'});
          await tester.pump();
          events.success({'type': 'pageFinished', 'url': '$base$page'});
          await tester.pumpAndSettle();
          expect(loginProbes, greaterThan(probes), reason: page);
        }

        await load('campusportal.do', loginProbeResult);
        expect(warning, findsNothing);
        await load('login.do', {'hasTwoFactorField': true});
        expect(warning, findsNothing);
        await load('campussquare.do?_eventId=timeout', loginProbeResult);
        expect(warning, findsOneWidget);
        await load('logout.do', loginProbeResult);
        expect(warning, findsNothing);
        await load('campusportal.do', {'hasAuthenticatedMarker': true});
        await load('campusportal.do', loginProbeResult);
        expect(warning, findsOneWidget);
      } finally {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
    skip: !Platform.isLinux,
  );

  testWidgets(
    'Linux shortcuts work after setup without clicking the web page',
    (tester) async {
      await openLinuxPortal(tester);
      try {
        await tester.tap(find.text('あとで'));
        await tester.pumpAndSettle();
        expect(find.text('初回セットアップ'), findsNothing);
        final search = find.widgetWithText(TextField, 'ページ内を検索');
        const ctrl = LogicalKeyboardKey.controlLeft;
        const shift = LogicalKeyboardKey.shiftLeft;
        for (final keys in const [
          [ctrl, LogicalKeyboardKey.keyF],
          [LogicalKeyboardKey.f3],
          [shift, LogicalKeyboardKey.f3],
          [ctrl, LogicalKeyboardKey.keyG],
          [ctrl, shift, LogicalKeyboardKey.keyG],
        ]) {
          for (final key in keys) {
            await tester.sendKeyDownEvent(key);
          }
          for (final key in keys.reversed) {
            await tester.sendKeyUpEvent(key);
          }
          await tester.pumpAndSettle();
          expect(search, findsOneWidget, reason: keys.toString());
          expect(tester.widget<TextField>(search).focusNode!.hasFocus, isTrue);
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
          expect(search, findsNothing);
        }
      } finally {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
    skip: !Platform.isLinux,
  );

  testWidgets(
    'Linux Escape clears a settings search before dismissing settings',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await openLinuxPortal(tester, locked: true);
      try {
        await tester.tap(find.text('このまま使う'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('あとで'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip(RegExp(r'^設定(?: \(|$)')));
        final search = find.byKey(SettingsWorkspace.searchKey);
        for (var frame = 0; frame < 20 && search.evaluate().isEmpty; frame++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        await tester.pumpAndSettle();
        expect(search, findsOneWidget);
        await tester.enterText(search, 'abc');
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(search).controller!.text, isEmpty);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(search, findsNothing);
        await tester.sendKeyEvent(LogicalKeyboardKey.f3);
        await tester.pumpAndSettle();
        expect(find.widgetWithText(TextField, 'ページ内を検索'), findsOneWidget);
      } finally {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
    skip: !Platform.isLinux,
  );

  testWidgets(
    'Linux setup applies its choices for the session when secure writes fail',
    (tester) async {
      retrying = true;
      failSetupWrites = true;
      unlock.complete();
      for (final channel in [windowsEvents, linuxEvents]) {
        messenger.setMockStreamHandler(
          channel,
          MockStreamHandler.inline(onListen: (_, _) {}),
        );
      }
      final observations = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: GakujoWebApp(
            localPrefsStore: _StartupLocalPrefsStore(
              onObservation: observations.add,
            ),
            gakujoReachable: () async => false,
          ),
        ),
      );
      try {
        await tester.pumpAndSettle();
        expect(find.text('初回セットアップ'), findsOneWidget);
        final mobileMode = find.text('モバイル版');
        await tester.ensureVisible(mobileMode);
        await tester.tap(mobileMode);
        await tester.pumpAndSettle();
        await tester.tap(find.text('完了'));
        await tester.pumpAndSettle();

        expect(failedSetupWrites, contains('more_better_gakujo_page_mode'));
        expect(
          failedSetupWrites,
          isNot(contains('more_better_gakujo_setup_completed')),
        );
        expect(find.text('初回セットアップ'), findsNothing);
        expect(find.text(LinuxSessionSettings.message), findsOneWidget);
        expect(loadedUrls, isNotEmpty);
        expect(loadedUrls.last, GakujoPageMode.mobile.startUrl);
        expect(
          observations,
          isNot(
            contains('localPrefs.saveAppSettings.called:setupCompleted=true'),
          ),
        );
      } finally {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      }
    },
    variant: const TargetPlatformVariant({TargetPlatform.linux}),
    skip: Platform.isMacOS,
  );

  for (final platform in [TargetPlatform.linux, TargetPlatform.windows]) {
    for (final completed in [false, true]) {
      testWidgets(
        '$platform storage retry opens setup only when incomplete ($completed)',
        (tester) async {
          final uiSnapshots = <String>[];
          int countCalls(String method) =>
              methodCalls.where((call) => call == method).length;
          void recordUi(String stage) {
            final texts = tester
                .widgetList<Text>(find.byType(Text, skipOffstage: false))
                .map((text) => text.data)
                .whereType<String>();
            final ui = <String, bool>{
              'loading': find
                  .byType(LinearProgressIndicator)
                  .evaluate()
                  .isNotEmpty,
              'recovery': texts.contains('保存データの復旧'),
              'setup': texts.contains('初回セットアップ'),
            };
            uiSnapshots.add(
              '$stage: createWebView=${countCalls('linuxRoot.createWebView')}, '
              'loadRequest=${countCalls('linuxView.loadRequest')}, '
              'channelGuardScripts=$channelGuardScripts, '
              'loginProbes=$loginProbes, sinks=${eventSinks.keys.toList()}, '
              'ui=$ui',
            );
          }

          String diagnostics() =>
              'Storage recovery diagnostics (method names/counts and synthetic UI only):\n'
              '${uiSnapshots.join('\n')}\n'
              'methodCalls=${methodCalls.asMap().entries.map((entry) => '${entry.key}:${entry.value}').join(', ')}';

          expect(
            gakujoPortalAuthStateFromJavaScriptResult(loginProbeResult),
            GakujoPortalAuthState.login,
          );
          debugDefaultTargetPlatformOverride = platform;
          setupCompleted = completed;
          // Create the event streams in this widget test's FakeAsync zone.
          for (final channel in [windowsEvents, linuxEvents]) {
            messenger.setMockStreamHandler(
              channel,
              MockStreamHandler.inline(
                onListen: (arguments, sink) {
                  eventSinks[channel.name] = sink;
                  methodCalls.add('listen:${channel.name}');
                },
              ),
            );
          }
          await tester.pumpWidget(
            MaterialApp(
              home: GakujoWebApp(
                localPrefsStore: _StartupLocalPrefsStore(
                  onObservation: methodCalls.add,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          recordUi('initial pumpAndSettle completed');
          final recovery = find.ancestor(
            of: find.text('保存データの復旧'),
            matching: find.byWidgetPredicate((widget) => widget is AlertDialog),
          );
          if (Platform.isMacOS) {
            // macOS starts from the local mirror without touching Keychain.
            expect(settingsReads, 0, reason: diagnostics());
            expect(find.text('初回セットアップ'), findsNothing);
            expect(recovery, findsNothing);
            // Only macOS needs a login page to begin the secure-settings read.
            const url =
                'https://gakujo.iess.niigata-u.ac.jp/campusweb/campusportal.do';
            final sink = eventSinks[linuxEvents.name]!;
            methodCalls.add('send:pageStarted');
            sink.success({'type': 'pageStarted', 'url': url});
            recordUi('after pageStarted queued');
            methodCalls.add('send:pageFinished');
            sink.success({'type': 'pageFinished', 'url': url});
            recordUi('after pageFinished queued');
            // Preserve the failing event/pump order; queued UI can predate
            // delivery, while the settled snapshot shows rendered effects.
            await tester.pumpAndSettle();
            recordUi('after events pumpAndSettle completed');
            expect(loginProbes, greaterThan(0), reason: diagnostics());
          } else {
            expect(settingsReads, greaterThan(0), reason: diagnostics());
          }
          expect(settingsReads, greaterThan(0), reason: diagnostics());
          final initialReads = settingsReads;
          expect(recovery, findsOneWidget, reason: diagnostics());
          expect(find.text('初回セットアップ'), findsNothing);
          final route = ModalRoute.of(tester.element(recovery))!;
          var recoveryDismissed = false;
          unawaited(route.completed.then((_) => recoveryDismissed = true));

          retrying = true;
          await tester.tap(find.text('再試行'));
          await tester.pump();
          expect(settingsReads, greaterThan(initialReads));
          expect(find.text('初回セットアップ'), findsNothing);
          expect(recoveryDismissed, isFalse);

          await tester.runAsync(() async {
            unlock.complete();
            await Future<void>.delayed(Duration.zero);
          });
          await tester.pump();
          expect(find.text('初回セットアップ'), findsNothing);
          await tester.pumpAndSettle();
          recordUi('after retry pumpAndSettle completed');
          expect(recoveryDismissed, isTrue);
          expect(recovery, findsNothing);
          expect(
            find.text('初回セットアップ'),
            completed ? findsNothing : findsOneWidget,
            reason: diagnostics(),
          );
          if (!completed) {
            Navigator.of(tester.element(find.text('初回セットアップ'))).pop();
            await tester.pumpAndSettle();
            expect(find.text('初回セットアップ'), findsNothing);
          }
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
          await tester.pumpAndSettle();
          debugDefaultTargetPlatformOverride = null;
        },
      );
    }
  }
}
