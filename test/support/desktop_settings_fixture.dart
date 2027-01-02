import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/gakujo_app_settings.dart';
import 'package:morebettergakujo_flutter/src/gakujo_local_prefs_store.dart';
import 'package:morebettergakujo_flutter/src/gakujo_report_draft_script.dart';
import 'package:morebettergakujo_flutter/src/gakujo_web_app.dart';
import 'package:morebettergakujo_flutter/src/star_sync/star_sync_google_auth.dart';
import 'package:morebettergakujo_flutter/src/web_view_service.dart';
import 'package:morebettergakujo_flutter/src/widgets/settings_workspace.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:webview_flutter_windows/webview_flutter_windows.dart' as windows;

import 'real_io_wait.dart';

const desktopPageModeKey = 'more_better_gakujo_page_mode';
const desktopSetupCompletedKey = 'more_better_gakujo_setup_completed';
const desktopPlannerSharingKey = 'planner_drive_sharing_enabled';

class _Prefs extends Fake implements GakujoLocalPrefsStore {
  _Prefs(this.initial, this.onSave);

  final Future<void> Function(GakujoAppearance)? onSave;

  @override
  Future<void> saveAppearance(GakujoAppearance value) async {
    await onSave?.call(value);
  }

  final GakujoLocalPrefs? initial;

  @override
  Future<GakujoLocalPrefs?> load() async => initial;

  @override
  Future<void> saveAppSettings(GakujoAppSettings settings) async {}
}

class _GoogleAuth extends Fake implements StarSyncGoogleAuth {
  @override
  String? get currentEmail => null;

  @override
  int get generation => 0;

  @override
  Future<String?> restore({String? expectedEmail}) async => null;

  @override
  void cancelPendingSignIn() {}
}

class DesktopSettingsFixture {
  DesktopSettingsFixture(
    this.tester, {
    bool setupComplete = true,
    this.initialLocalPrefs,
    this.googleAuth,
  }) : data = {
        if (setupComplete) desktopSetupCompletedKey: 'true',
        desktopPageModeKey: 'desktop',
        desktopPlannerSharingKey: 'true',
        'more_better_gakujo_disabled_feature_flags': 'update_notice',
      };

  final WidgetTester tester;
  final GakujoLocalPrefs? initialLocalPrefs;
  final StarSyncGoogleAuth? googleAuth;
  final Map<String, String> data;
  final loads = <String>[];
  Future<void> Function(String)? beforeWrite;
  late MockStreamHandlerEventSink _sink;

  Future<void> start({
    Future<void> Function(GakujoAppearance)? saveAppearance,
    ValueChanged<GakujoAppearance>? onAppearanceChanged,
    Widget Function(Widget)? wrapApp,
  }) async {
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
    final disposed = Completer<void>();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 4));
      await tester.pumpAndSettle();
      await waitForRealIo(
        tester,
        () => disposed.isCompleted,
        fakeSteps: 100,
        fakeStep: const Duration(milliseconds: 10),
      );
      for (final channel in [
        storage,
        plugin,
        view,
        notifications,
        downloads,
        SystemChannels.platform,
      ]) {
        messenger.setMockMethodCallHandler(channel, null);
      }
      messenger.setMockStreamHandler(events, null);
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    messenger.setMockMethodCallHandler(storage, (call) async {
      final key = call.arguments['key'] as String?;
      switch (call.method) {
        case 'read':
          return data[key];
        case 'containsKey':
          return data.containsKey(key);
        case 'readAll':
          return Map.of(data);
        case 'write':
          await beforeWrite?.call(key!);
          data[key!] = call.arguments['value'] as String;
        case 'delete':
          data.remove(key);
        default:
          throw UnsupportedError(call.method);
      }
      return null;
    });
    messenger.setMockStreamHandler(
      events,
      MockStreamHandler.inline(
        onListen: (_, value) {
          _sink = value;
        },
      ),
    );
    messenger.setMockMethodCallHandler(plugin, (call) async {
      if (call.method == 'initialize') return {'textureId': 85};
      if (call.method == 'dispose' && !disposed.isCompleted) {
        disposed.complete();
      }
      return null;
    });
    messenger.setMockMethodCallHandler(view, (call) async {
      if (call.method == 'loadUrl') loads.add(call.arguments as String);
      if (call.method == 'addScriptToExecuteOnDocumentCreated') return 'script';
      if (call.method == 'executeScript') {
        if (call.arguments == gakujoPortalAuthStateProbeScript) {
          return jsonEncode({'hasLoginFields': true});
        }
        if (call.arguments == GakujoReportDraftScript.buildExportAll()) {
          return jsonEncode('{}');
        }
        return jsonEncode('');
      }
      return null;
    });
    for (final channel in [notifications, downloads, SystemChannels.platform]) {
      messenger.setMockMethodCallHandler(channel, (_) async => null);
    }
    PackageInfo.setMockInitialValues(
      appName: 'Example',
      packageName: 'example.test',
      version: '1.0.0',
      buildNumber: '1',
      buildSignature: '',
    );
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1400, 1000);
    final home = GakujoWebApp(
      webViewService: const WindowsGakujoWebViewService(),
      localPrefsStore: _Prefs(initialLocalPrefs, saveAppearance),
      onAppearanceChanged: onAppearanceChanged,
      googleAuth: googleAuth ?? _GoogleAuth(),
      gakujoReachable: () async => false,
    );
    await tester.pumpWidget(wrapApp?.call(home) ?? MaterialApp(home: home));
    await tester.pumpAndSettle();
    final portal = GakujoPageMode.desktop.startUrl;
    _sink.success({'type': 'navigationStarting', 'value': portal});
    await tester.idle();
    _sink.success({'type': 'urlChanged', 'value': portal});
    await tester.pumpAndSettle();
  }

  Future<void> finishPageLoad() async {
    _sink.success({
      'type': 'loadingStateChanged',
      'value': windows.LoadingState.navigationCompleted.index,
    });
    await tester.pumpAndSettle();
  }

  Future<void> postPageMessage(String channel, String message) async {
    _sink.success({
      'type': 'webMessageReceived',
      'value': jsonEncode({'channel': channel, 'message': message}),
    });
    await tester.pumpAndSettle();
  }

  Future<void> openSettings() async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.comma);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.byKey(SettingsWorkspace.searchKey), findsOneWidget);
  }

  Future<void> tap(Finder target) async {
    await tester.ensureVisible(target);
    await tester.tap(target.hitTestable());
    await tester.pumpAndSettle();
  }
}
