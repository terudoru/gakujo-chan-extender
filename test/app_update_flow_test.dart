import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/app_update_android.dart';
import 'package:morebettergakujo_flutter/src/app_update_flow.dart';
import 'package:morebettergakujo_flutter/src/app_update_installer.dart';
import 'package:morebettergakujo_flutter/src/app_update_method.dart';
import 'package:morebettergakujo_flutter/src/app_update_service.dart';
import 'package:morebettergakujo_flutter/src/gakujo_activity_store.dart';
import 'package:morebettergakujo_flutter/src/gakujo_notification_service.dart';

const _info = AppUpdateInfo(
  currentVersion: '1.0.0',
  latestVersion: 'v2.0.0',
  releaseUrl: 'https://github.com/example/app/releases',
  hasUpdate: true,
);
final _asset = AppUpdateAsset(
  name: 'Gakujo.exe',
  downloadUrl: Uri.parse('https://github.com/example/Gakujo.exe'),
  size: 5000,
  sha256: 'a' * 64,
);
final _file = File('verified-update');

class _Downloader extends AppUpdateDownloader {
  final completed = Completer<File>();
  String? fileName;

  @override
  Future<File> download(
    AppUpdateAsset asset, {
    required String localFileName,
    required void Function(int received, int total) onProgress,
    AppUpdateCancelToken? cancelToken,
  }) {
    fileName = localFileName;
    return completed.future;
  }
}

class _Installer extends AppUpdateInstaller {
  _Installer(this.result);

  final Future<void> Function() result;
  final installs = <(File, AppUpdateAsset)>[];

  @override
  bool get requiresAppExit => true;

  @override
  Future<void> install(File file, AppUpdateAsset asset) {
    installs.add((file, asset));
    return result();
  }
}

Future<BuildContext> _mount(WidgetTester tester) async {
  late BuildContext context;
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (value) {
            context = value;
            return const SizedBox();
          },
        ),
      ),
    ),
  );
  return context;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('notification history across updates', () {
    const notifications = MethodChannel(
      'net.yoshida.morebettergakujo/notifications',
    );
    const url = 'https://gakujo.iess.niigata-u.ac.jp/campusweb/campusportal.do';
    const oldEntry = {
      'title': '旧版の通知',
      'body': '本文',
      'postedAtMillis': 1700000000000,
      'url': url,
    };
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    GakujoNotificationService service() =>
        GakujoNotificationService(activeAccount: () => 'a');

    tearDown(() {
      debugDefaultTargetPlatformOverride = null;
      messenger.setMockMethodCallHandler(notifications, null);
      FlutterSecureStorage.setMockInitialValues({});
    });

    for (final platform in [TargetPlatform.windows, TargetPlatform.linux]) {
      test(
        'update waits for a pending post and keeps old entries on $platform',
        () async {
          debugDefaultTargetPlatformOverride = platform;
          FlutterSecureStorage.setMockInitialValues({
            'more_better_gakujo_notification_history': jsonEncode([
              {'account': 'a', ...oldEntry},
              {'account': 'b', ...oldEntry, 'title': '別アカウント'},
            ]),
          });
          final store = GakujoActivityStore();
          final coordinator = GakujoDeadlineNotificationCoordinator(
            activityStore: store,
            notificationService: service(),
          );
          await store.mergeDeadlines([
            GakujoDeadlineEntry(
              title: '更新直前',
              url: url,
              dueText: '提出期限 2099/07/01 17:00',
              detectedAt: DateTime.now(),
              notificationAccount: 'a',
            ),
          ]);
          final posting = Completer<void>();
          final accepted = Completer<bool>();
          messenger.setMockMethodCallHandler(notifications, (call) async {
            if (call.method == 'requestPermission') return true;
            expect(call.method, 'notifyDeadline');
            posting.complete();
            return accepted.future;
          });
          final sent = coordinator.notifyPendingDeadlines(
            notificationsEnabled: true,
          );
          await posting.future;
          var ready = false;
          final saved = coordinator.saveHistoryBeforeUpdate().then(
            (_) => ready = true,
          );
          await Future<void>.delayed(Duration.zero);
          expect(ready, isFalse);
          accepted.complete(true);
          await saved;
          expect(await store.loadNotifiedDeadlineKeys(), hasLength(1));
          final entries = await service().loadHistory('a');
          expect(entries.map((entry) => entry.title), ['提出期限', '旧版の通知']);
          expect(entries.first.body, contains('更新直前'));
          expect(entries.last.url, oldEntry['url']);
          expect(
            entries.last.postedAt.millisecondsSinceEpoch,
            oldEntry['postedAtMillis'],
          );
          await sent;
        },
      );
    }

    testWidgets(
      'Apple saves delivered notifications before update handoff',
      (tester) async {
        final context = await _mount(tester);
        final delivered = [oldEntry];
        final saved = <Map<String, Object>>[];
        messenger.setMockMethodCallHandler(notifications, (call) async {
          if (call.method != 'loadNotificationHistory') {
            throw MissingPluginException();
          }
          saved.addAll(delivered);
          return call.arguments == null ? [] : saved;
        });
        final isStore = Theme.of(context).platform == TargetPlatform.iOS;
        final coordinator = GakujoDeadlineNotificationCoordinator(
          activityStore: GakujoActivityStore(),
          notificationService: service(),
        );
        final update = runAppUpdate(
          context: context,
          info: _info,
          method: isStore
              ? const AppUpdateStore([
                  AppUpdateStoreLink('SideStore', 'sidestore://install'),
                ])
              : AppUpdateNative(() async => delivered.clear()),
          downloader: _Downloader(),
          prepareForUpdate: coordinator.saveHistoryBeforeUpdate,
          openReleasePage: () async => fail('Opened release page'),
          openStoreLink: (_) async {
            delivered.clear();
            return true;
          },
          protectPreviewEdit: () => false,
          exitApp: () async => fail('Exited app'),
        );
        if (isStore) {
          await tester.pumpAndSettle();
          await tester.tap(find.text('SideStore'));
          await tester.pumpAndSettle();
        }
        await update;
        expect(delivered, isEmpty);
        final entries = await service().loadHistory('a');
        expect(entries.single.title, oldEntry['title']);
        expect(entries.single.body, oldEntry['body']);
        expect(entries.single.url, oldEntry['url']);
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.iOS,
        TargetPlatform.macOS,
      }),
    );
  });

  for (final action in ['SideStore', 'リリースページ', 'キャンセル', 'AltStore']) {
    testWidgets('store choice: $action', (tester) async {
      final context = await _mount(tester);
      final sideStore = 'sidestore://install';
      final altStore = 'altstore://install';
      String? opened;
      var releasePages = 0;
      var prepared = false;
      final result = runAppUpdate(
        context: context,
        info: _info,
        method: AppUpdateStore([
          AppUpdateStoreLink('SideStore', sideStore),
          AppUpdateStoreLink('AltStore', altStore),
        ]),
        downloader: _Downloader(),
        prepareForUpdate: () async => prepared = true,
        openReleasePage: () async {
          releasePages++;
        },
        protectPreviewEdit: () => fail('Asked for the edit guard'),
        exitApp: () async => fail('Exited for an iOS handoff'),
        openStoreLink: (link) async {
          opened = link;
          return link != altStore;
        },
      );
      await tester.pumpAndSettle();
      expect(find.text('SideStore'), findsOneWidget);
      expect(find.text('AltStore'), findsOneWidget);
      await tester.tap(find.text(action));
      await tester.pumpAndSettle();
      if (action == 'AltStore') {
        expect(opened, altStore);
        expect(find.text('アップデートできませんでした'), findsOneWidget);
        await tester.tap(find.text('リリースページ'));
        await tester.pumpAndSettle();
      } else {
        expect(opened, action == 'SideStore' ? sideStore : isNull);
      }
      await result;
      expect(prepared, action != 'キャンセル');
      expect(releasePages, ['リリースページ', 'AltStore'].contains(action) ? 1 : 0);
    });
  }

  testWidgets('standard LiveContainer choice copies the IPA URL', (
    tester,
  ) async {
    final context = await _mount(tester);
    final ipa = Uri.parse('https://github.com/example/Gakujo.ipa');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final clipboardWrites = <Object?>[];
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboardWrites.add(call.arguments);
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final result = runAppUpdate(
      context: context,
      info: _info,
      method: AppUpdateStore.copyIpa(ipa),
      downloader: _Downloader(),
      prepareForUpdate: () async {},
      openReleasePage: () async => fail('Opened the release page'),
      protectPreviewEdit: () => false,
      exitApp: () async => fail('Exited the app'),
      openStoreLink: (_) async => fail('Opened a store'),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('LiveContainer を再起動'), findsOneWidget);
    expect(find.text('リリースページ'), findsOneWidget);
    expect(find.text('キャンセル'), findsOneWidget);
    await tester.tap(find.text('IPA の URL をコピー'));
    await tester.pumpAndSettle();
    await result;
    expect(clipboardWrites, [
      {'text': ipa.toString()},
    ]);
  });

  for (final stage in [
    'before confirmation',
    'before installation',
    'cancelled',
    'failed',
    'restart failed',
    'installed',
  ]) {
    testWidgets('installer with app exit: $stage', (tester) async {
      final context = await _mount(tester);
      final downloader = _Downloader();
      final steps = <String>[];
      final installer = _Installer(() async {
        steps.add('install');
        if (stage == 'cancelled') throw const AppUpdateCancelled();
        if (stage == 'failed') throw StateError('Installer failed');
        if (stage == 'restart failed') throw const AppUpdateRestartException();
      });
      var editing = stage == 'before confirmation';
      var exited = false;
      final result = runAppUpdate(
        context: context,
        info: _info,
        method: AppUpdateDownload(
          asset: _asset,
          localFileName: 'update.exe',
          installer: installer,
        ),
        downloader: downloader,
        prepareForUpdate: () async => steps.add('save'),
        openReleasePage: () async => fail('Opened the release page'),
        protectPreviewEdit: () => editing,
        exitApp: () async {
          steps.add('exit');
          exited = true;
        },
      );
      await tester.pumpAndSettle();
      if (editing) {
        expect(find.text('更新'), findsNothing);
        expect(downloader.fileName, isNull);
      } else {
        expect(find.textContaining('アプリが再起動します。'), findsOneWidget);
        await tester.tap(find.text('更新'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(downloader.fileName, 'update.exe');
        editing = stage == 'before installation';
        downloader.completed.complete(_file);
        await tester.pumpAndSettle();
      }
      final failure = find.text('アップデートできませんでした');
      expect(failure, stage == 'failed' ? findsOneWidget : findsNothing);
      expect(
        find.text('再起動できませんでした。アプリを開き直してください。'),
        stage == 'restart failed' ? findsOneWidget : findsNothing,
      );
      if (stage == 'failed' || stage == 'restart failed') {
        await tester.tap(find.text('閉じる'));
        await tester.pumpAndSettle();
      }
      await result;
      expect(
        installer.installs.length,
        ['cancelled', 'failed', 'restart failed', 'installed'].contains(stage)
            ? 1
            : 0,
      );
      if (installer.installs.isNotEmpty) {
        final (file, asset) = installer.installs.single;
        expect(file, same(_file));
        expect(asset, same(_asset));
      }
      expect(exited, stage == 'installed');
      if (exited) expect(steps, ['save', 'install', 'save', 'exit']);
    });
  }

  for (final allowed in [false, true]) {
    testWidgets('Android permission and package installer: $allowed', (
      tester,
    ) async {
      final context = await _mount(tester);
      const channel = MethodChannel('test.app_installer');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        if (call.method == 'canInstall') return allowed;
        if (call.method == 'openInstallSettings') return true;
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final downloader = _Downloader();
      var prepared = false;
      final result = runAppUpdate(
        context: context,
        info: _info,
        method: AppUpdateDownload(
          asset: _asset,
          localFileName: 'update.apk',
          installer: const AndroidAppInstaller(channel: channel),
        ),
        downloader: downloader,
        prepareForUpdate: () async => prepared = true,
        openReleasePage: () async => fail('Opened the release page'),
        protectPreviewEdit: () => fail('Asked for the edit guard'),
        exitApp: () async => fail('Exited the app'),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('アプリが再起動します。'), findsNothing);
      await tester.tap(find.text('更新'));
      await tester.pump();
      if (allowed) {
        await tester.pump(const Duration(milliseconds: 300));
        expect(downloader.fileName, 'update.apk');
        downloader.completed.complete(_file);
        await tester.pumpAndSettle();
        expect(calls.map((call) => call.method), ['canInstall', 'install']);
        expect(calls.last.arguments, {'path': _file.path});
      } else {
        await tester.pumpAndSettle();
        expect(find.text('インストールの許可が必要です'), findsOneWidget);
        await tester.tap(find.text('設定'));
        await tester.pumpAndSettle();
        expect(calls.map((call) => call.method), [
          'canInstall',
          'openInstallSettings',
        ]);
        expect(downloader.fileName, isNull);
      }
      await result;
      expect(prepared, allowed);
    });
  }
}
