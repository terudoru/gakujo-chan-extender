import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gakujo_theme/gakujo_theme.dart';

import 'app_update_installer.dart';
import 'app_update_service.dart';

/// Answers on Android that the app may install the update itself.
bool canUpdateInApp(AppUpdateInfo info, TargetPlatform platform) =>
    platform == TargetPlatform.android && info.androidApk != null;

String _formatMegabytes(int bytes) =>
    '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';

enum _UpdateChoice { update, releasePage }

/// Asks, downloads and verifies the new APK, then opens the Android installer.
/// Anything that goes wrong ends with the option to use the release page.
Future<void> runAndroidUpdate({
  required BuildContext context,
  required AppUpdateInfo info,
  required AppUpdateDownloader downloader,
  required AndroidAppInstaller installer,
  required Future<void> Function() openReleasePage,
}) async {
  final apk = info.androidApk;
  if (apk == null) {
    await openReleasePage();
    return;
  }
  final choice = await showGakujoDialog<_UpdateChoice>(
    context: context,
    builder: (dialogContext) => GakujoAlertDialog(
      title: const Text('アップデート'),
      content: Text(
        '${info.latestVersion} をダウンロードして更新します'
        '（${_formatMegabytes(apk.size)}）',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('キャンセル'),
        ),
        TextButton(
          onPressed: () =>
              Navigator.of(dialogContext).pop(_UpdateChoice.releasePage),
          child: const Text('リリースページ'),
        ),
        TextButton(
          onPressed: () =>
              Navigator.of(dialogContext).pop(_UpdateChoice.update),
          child: const Text('更新'),
        ),
      ],
    ),
  );
  if (choice == null) return;
  if (choice == _UpdateChoice.releasePage) {
    await openReleasePage();
    return;
  }
  if (!context.mounted) return;

  try {
    if (!await installer.canInstall()) {
      if (!context.mounted) return;
      await _askForInstallPermission(context, installer);
      return;
    }
  } on PlatformException {
    if (!context.mounted) return;
    await _showFailure(context, 'インストールの許可を確認できませんでした。', openReleasePage);
    return;
  }
  if (!context.mounted) return;

  final token = AppUpdateCancelToken();
  final progress = ValueNotifier<double?>(null);
  BuildContext? progressContext;
  unawaited(
    showGakujoDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        progressContext = dialogContext;
        return PopScope(
          canPop: false,
          child: GakujoAlertDialog(
            title: const Text('ダウンロード中'),
            content: ValueListenableBuilder<double?>(
              valueListenable: progress,
              builder: (_, value, _) => Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  LinearProgressIndicator(value: value),
                  const SizedBox(height: 8),
                  Text(
                    value == null
                        ? '準備しています'
                        : '${(value * apk.size / (1024 * 1024)).toStringAsFixed(1)}'
                              ' / ${_formatMegabytes(apk.size)}',
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: token.cancel, child: const Text('キャンセル')),
            ],
          ),
        );
      },
    ),
  );

  void closeProgress() {
    final dialogContext = progressContext;
    if (dialogContext != null && dialogContext.mounted) {
      Navigator.of(dialogContext).pop();
    }
    progressContext = null;
  }

  var downloaded = false;
  try {
    final file = await downloader.download(
      apk,
      cancelToken: token,
      onProgress: (received, total) => progress.value = received / total,
    );
    downloaded = true;
    closeProgress();
    await installer.install(file);
  } on AppUpdateCancelled {
    closeProgress();
  } on AppUpdateDownloadException catch (error) {
    closeProgress();
    if (context.mounted) {
      await _showFailure(context, error.message, openReleasePage);
    }
  } on PlatformException {
    closeProgress();
    if (context.mounted) {
      await _showFailure(context, 'インストーラーを開けませんでした。', openReleasePage);
    }
  } on Object {
    closeProgress();
    if (context.mounted) {
      await _showFailure(
        context,
        downloaded ? 'インストーラーを開けませんでした。' : 'ダウンロードできませんでした。通信を確認してください。',
        openReleasePage,
      );
    }
  } finally {
    progress.dispose();
  }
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
          child: const Text('設定を開く'),
        ),
      ],
    ),
  );
}

Future<void> _showFailure(
  BuildContext context,
  String message,
  Future<void> Function() openReleasePage,
) {
  return showGakujoDialog<void>(
    context: context,
    builder: (dialogContext) => GakujoAlertDialog(
      title: const Text('アップデートできませんでした'),
      content: Text('$message\nリリースページから手動でダウンロードできます。'),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('閉じる'),
        ),
        TextButton(
          onPressed: () {
            Navigator.of(dialogContext).pop();
            unawaited(openReleasePage());
          },
          child: const Text('リリースページを開く'),
        ),
      ],
    ),
  );
}
