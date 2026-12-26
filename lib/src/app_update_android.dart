import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gakujo_theme/gakujo_theme.dart';

import 'app_update_method.dart';
import 'app_update_service.dart';

Future<AppUpdateMethod?> resolveAndroidUpdate(AppUpdateInfo info) async {
  final apk = info.assetForSuffix('.apk');
  if (apk == null) return null;
  return AppUpdateDownload(
    asset: apk,
    localFileName: 'update.apk',
    installer: const AndroidAppInstaller(),
  );
}

/// Hands a downloaded APK to Android's package installer.
class AndroidAppInstaller extends AppUpdateInstaller {
  const AndroidAppInstaller({
    this.channel = const MethodChannel(
      'net.yoshida.morebettergakujo/app_installer',
    ),
  });

  final MethodChannel channel;

  @override
  bool get requiresAppExit => false;

  @override
  Future<bool> requestPermission(BuildContext context) async {
    if (await canInstall()) return true;
    if (context.mounted) await _askForInstallPermission(context, this);
    return false;
  }

  /// Whether the user has allowed this app to install packages.
  Future<bool> canInstall() async =>
      await channel.invokeMethod<bool>('canInstall') ?? false;

  /// Opens the system page where that permission is granted.
  Future<bool> openInstallSettings() async =>
      await channel.invokeMethod<bool>('openInstallSettings') ?? false;

  /// Opens the system installer for [apk]. The user still confirms there.
  @override
  Future<void> install(File apk, AppUpdateAsset asset) =>
      channel.invokeMethod<void>('install', {'path': apk.path});
}

Future<void> _askForInstallPermission(
  BuildContext context,
  AndroidAppInstaller installer,
) {
  return showGakujoDialog<void>(
    context: context,
    builder: (dialogContext) => GakujoAlertDialog(
      title: const Text('インストールの許可が必要です'),
      content: const Text(
        'アプリ内でアップデートするには、このアプリに「この提供元のアプリを許可」を設定してください。'
        '許可したあと、もう一度「更新」を押してください。',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('キャンセル'),
        ),
        TextButton(
          onPressed: () {
            Navigator.of(dialogContext).pop();
            unawaited(installer.openInstallSettings().catchError((_) => false));
          },
          child: const Text('設定'),
        ),
      ],
    ),
  );
}
