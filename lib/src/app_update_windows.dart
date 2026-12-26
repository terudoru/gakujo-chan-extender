import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import 'app_update_method.dart';
import 'app_update_service.dart';

Future<AppUpdateMethod?> resolveWindowsUpdate(
  AppUpdateInfo info, {
  String? executablePath,
}) async {
  final asset = info.assetForSuffix('.exe');
  if (asset == null) return null;

  final directory = p.dirname(executablePath ?? Platform.resolvedExecutable);
  if (!await File(p.join(directory, 'unins000.exe')).exists()) return null;

  return AppUpdateDownload(
    asset: asset,
    localFileName: 'update.exe',
    installer: const WindowsAppInstaller(),
  );
}

class WindowsAppInstaller extends AppUpdateInstaller {
  const WindowsAppInstaller();

  static const _channel = MethodChannel(
    'net.yoshida.morebettergakujo/windows_app_installer',
  );

  @override
  bool get requiresAppExit => true;

  @override
  Future<void> install(File file, AppUpdateAsset asset) async {
    final started = await _channel.invokeMethod<bool>('install', {
      'path': file.path,
      'sha256': asset.sha256,
    });
    if (started == false) throw const AppUpdateCancelled();
    if (started == null) throw PlatformException(code: 'launch_failed');
  }
}
