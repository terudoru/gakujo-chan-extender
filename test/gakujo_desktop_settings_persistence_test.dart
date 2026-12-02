import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/gakujo_app_settings.dart';
import 'package:morebettergakujo_flutter/src/gakujo_local_prefs_store.dart';
import 'package:morebettergakujo_flutter/src/gakujo_web_app.dart';
import 'package:morebettergakujo_flutter/src/star_sync/star_sync_google_auth.dart';
import 'package:morebettergakujo_flutter/src/widgets/settings_sections.dart';
import 'package:package_info_plus/package_info_plus.dart';

const _pageMode = 'more_better_gakujo_page_mode';
const _setup = 'more_better_gakujo_setup_completed';
const _sharing = 'planner_drive_sharing_enabled';

class _Prefs extends Fake implements GakujoLocalPrefsStore {
  @override
  Future<GakujoLocalPrefs?> load() async => null;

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

class _Fixture {
  _Fixture(this.tester, {bool setupComplete = true})
    : data = {
        if (setupComplete) _setup: 'true',
        _pageMode: 'desktop',
        _sharing: 'true',
        'more_better_gakujo_disabled_feature_flags': 'update_notice',
      };

  final WidgetTester tester;
  final Map<String, String> data;
  final loads = <String>[];
  Future<void> Function(String)? beforeWrite;

  Future<void> start() async {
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
      for (var i = 0; !disposed.isCompleted && i < 100; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 10));
      }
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
      if (call.method == 'dispose' && !disposed.isCompleted)
        disposed.complete();
      return null;
    });
    messenger.setMockMethodCallHandler(view, (call) async {
      if (call.method == 'loadUrl') loads.add(call.arguments as String);
      if (call.method == 'addScriptToExecuteOnDocumentCreated') return 'script';
      if (call.method == 'executeScript') return jsonEncode('');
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
    await tester.pumpWidget(
      MaterialApp(
        home: GakujoWebApp(
          localPrefsStore: _Prefs(),
          googleAuth: _GoogleAuth(),
          gakujoReachable: () async => false,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final portal = GakujoPageMode.desktop.startUrl;
    sink.success({'type': 'navigationStarting', 'value': portal});
    await tester.idle();
    sink.success({'type': 'urlChanged', 'value': portal});
    await tester.pumpAndSettle();
  }

  Future<void> openSettings() => tap(find.byTooltip(RegExp(r'^設定(?: \(|$)')));

  Future<void> tap(Finder target) async {
    await tester.ensureVisible(target);
    await tester.tap(target.hitTestable());
    await tester.pumpAndSettle();
  }
}

void main() {
  const windows = TargetPlatformVariant({TargetPlatform.windows});

  testWidgets(
    'failed Drive opt-out stays off and reports the failure',
    (tester) async {
      final fixture = _Fixture(tester);
      await fixture.start();
      await fixture.openSettings();
      await fixture.tap(find.text('外部連携'));
      final sharing = find.widgetWithText(SettingsSwitchTile, '履修手帖と連携');
      expect(tester.widget<SettingsSwitchTile>(sharing).value, isTrue);
      fixture.beforeWrite = (key) async {
        if (key == _sharing) throw PlatformException(code: 'write_failed');
      };
      await fixture.tap(sharing);
      expect(tester.widget<SettingsSwitchTile>(sharing).value, isFalse);
      expect(fixture.data[_sharing], 'true');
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
      expect(fixture.data[_sharing], 'false');
    },
    variant: windows,
    skip: !Platform.isWindows || !const StarSyncGoogleAuthConfig().isAvailable,
  );

  for (final barrier in [false, true]) {
    testWidgets(
      'pending setup cannot be dismissed (barrier=$barrier)',
      (tester) async {
        final fixture = _Fixture(tester, setupComplete: false);
        await fixture.start();
        final wizard = find.text('初回セットアップ');
        final route = ModalRoute.of(tester.element(wizard))!;
        final started = Completer<void>();
        final release = Completer<void>();
        fixture.beforeWrite = (key) async {
          if (key != _pageMode) return;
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
        expect(fixture.data[_setup], 'true');
      },
      variant: windows,
      skip: !Platform.isWindows,
    );
  }

  testWidgets(
    'failed setup preference leaves setup open for retry',
    (tester) async {
      final fixture = _Fixture(tester, setupComplete: false);
      await fixture.start();
      await fixture.tap(find.text('モバイル版'));
      fixture.beforeWrite = (key) async {
        if (key == _pageMode) throw PlatformException(code: 'write_failed');
      };
      await fixture.tap(find.text('完了'));
      expect(fixture.data[_pageMode], 'desktop');
      expect(fixture.data[_setup], isNull);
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
      expect(fixture.data[_pageMode], 'mobile');
      expect(fixture.data[_setup], 'true');
      expect(find.text('初回セットアップ'), findsNothing);
    },
    variant: windows,
    skip: !Platform.isWindows,
  );
}
