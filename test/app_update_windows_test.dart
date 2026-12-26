import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/app_update_method.dart';
import 'package:morebettergakujo_flutter/src/app_update_service.dart';
import 'package:morebettergakujo_flutter/src/app_update_windows.dart';
import 'package:path/path.dart' as p;

AppUpdateAsset _asset(String extension) => AppUpdateAsset(
  name: 'MoreBetterGakujo-v2.0.0.$extension',
  downloadUrl: Uri.parse('https://example.com/update.$extension'),
  size: 100,
  sha256: 'a' * 64,
);

AppUpdateInfo _update(List<AppUpdateAsset> assets) => AppUpdateInfo(
  currentVersion: '1.0.0',
  latestVersion: 'v2.0.0',
  releaseUrl: 'https://example.com/releases/v2.0.0',
  hasUpdate: true,
  assets: assets,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Windows updates the Inno installation in place', () async {
    final directory = await Directory.systemTemp.createTemp('mbg-install ');
    addTearDown(() => directory.delete(recursive: true));
    final executable = p.join(directory.path, 'morebettergakujo_flutter.exe');
    final installer = _asset('EXE');
    final zip = _asset('zip');
    final info = _update([zip, installer]);

    expect(
      await resolveWindowsUpdate(info, executablePath: executable),
      isNull,
    );

    await File(p.join(directory.path, 'unins000.exe')).create();
    expect(
      await resolveWindowsUpdate(_update([zip]), executablePath: executable),
      isNull,
    );
    final method = await resolveWindowsUpdate(
      info,
      executablePath: executable,
    ) as AppUpdateDownload;
    expect(method.asset, same(installer));
    expect(method.localFileName, 'update.exe');
    expect(method.installer.requiresAppExit, isTrue);
  });

  test(
    'Windows passes the verified digest and reports UAC cancellation',
    () async {
      const channel = MethodChannel(
        'net.yoshida.morebettergakujo/windows_app_installer',
      );
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final file = File(p.join('app_update', 'update.exe'));
      final asset = _asset('exe');
      bool? started = true;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'install');
        expect(call.arguments, {'path': file.path, 'sha256': asset.sha256});
        return started;
      });

      const installer = WindowsAppInstaller();
      await installer.install(file, asset);
      started = false;
      await expectLater(
        installer.install(file, asset),
        throwsA(isA<AppUpdateCancelled>()),
      );
      started = null;
      await expectLater(
        installer.install(file, asset),
        throwsA(isA<PlatformException>()),
      );
    },
  );
}
