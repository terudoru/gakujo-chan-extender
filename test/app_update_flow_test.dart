import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/app_update_android.dart';
import 'package:morebettergakujo_flutter/src/app_update_flow.dart';
import 'package:morebettergakujo_flutter/src/app_update_installer.dart';
import 'package:morebettergakujo_flutter/src/app_update_method.dart';
import 'package:morebettergakujo_flutter/src/app_update_service.dart';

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
  for (final action in ['SideStore', 'リリースページ', 'キャンセル', 'AltStore']) {
    testWidgets('store choice: $action', (tester) async {
      final context = await _mount(tester);
      final sideStore = 'sidestore://install';
      final altStore = 'altstore://install';
      String? opened;
      var releasePages = 0;
      final result = runAppUpdate(
        context: context,
        info: _info,
        method: AppUpdateStore([
          AppUpdateStoreLink('SideStore', sideStore),
          AppUpdateStoreLink('AltStore', altStore),
        ]),
        downloader: _Downloader(),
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
      final installer = _Installer(() async {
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
        openReleasePage: () async => fail('Opened the release page'),
        protectPreviewEdit: () => editing,
        exitApp: () async {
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
      final result = runAppUpdate(
        context: context,
        info: _info,
        method: AppUpdateDownload(
          asset: _asset,
          localFileName: 'update.apk',
          installer: const AndroidAppInstaller(channel: channel),
        ),
        downloader: downloader,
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
    });
  }
}
