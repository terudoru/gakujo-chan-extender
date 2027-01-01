import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gakujo_theme/gakujo_theme.dart';
import 'package:url_launcher/url_launcher_string.dart';

import 'app_update_installer.dart';
import 'app_update_method.dart';
import 'app_update_service.dart';

String _formatMegabytes(int bytes) =>
    '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';

enum _UpdateChoice { update, releasePage, copyIpa }

Future<void> runAppUpdate({
  required BuildContext context,
  required AppUpdateInfo info,
  required AppUpdateMethod? method,
  required AppUpdateDownloader downloader,
  required Future<void> Function() prepareForUpdate,
  required Future<void> Function() openReleasePage,
  required bool Function() protectPreviewEdit,
  required Future<void> Function() exitApp,
  Future<bool> Function(String) openStoreLink = _openStoreLink,
}) async {
  Future<void> openManualUpdate() async {
    await prepareForUpdate();
    if (context.mounted) await openReleasePage();
  }

  switch (method) {
    case null:
      await openManualUpdate();
    case AppUpdateDownload():
      await _runDownloadUpdate(
        context: context,
        info: info,
        method: method,
        downloader: downloader,
        prepareForUpdate: prepareForUpdate,
        openReleasePage: openManualUpdate,
        protectPreviewEdit: protectPreviewEdit,
        exitApp: exitApp,
      );
    case AppUpdateStore():
      await _runStoreUpdate(
        context,
        method,
        openStoreLink,
        openManualUpdate,
        prepareForUpdate,
      );
    case AppUpdateNative():
      try {
        await prepareForUpdate();
        if (!context.mounted) return;
        await method.start();
      } on AppUpdateCancelled {
        return;
      } on Object {
        if (context.mounted) {
          await _showFailure(context, '更新を開始できませんでした。', openManualUpdate);
        }
      }
  }
}

// A parsed Uri lowercases BariStore's command, including the IPA path.
Future<bool> _openStoreLink(String url) =>
    launchUrlString(url, mode: LaunchMode.externalApplication);

Future<void> _runStoreUpdate(
  BuildContext context,
  AppUpdateStore method,
  Future<bool> Function(String) openStoreLink,
  Future<void> Function() openReleasePage,
  Future<void> Function() prepareForUpdate,
) async {
  final copyIpaUrl = method.copyIpaUrl;
  final choice = await showGakujoDialog<Object>(
    context: context,
    builder: (dialogContext) => GakujoAlertDialog(
      title: const Text('更新に使うアプリ'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (copyIpaUrl != null)
            const Text('LiveContainer を再起動し、コピーした URL からインストールしてください。'),
          if (copyIpaUrl != null)
            TextButton(
              onPressed: () =>
                  Navigator.of(dialogContext).pop(_UpdateChoice.copyIpa),
              child: const Text('IPA の URL をコピー'),
            ),
          for (final link in method.links)
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(link),
              child: Text(link.name),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () =>
              Navigator.of(dialogContext).pop(_UpdateChoice.releasePage),
          child: const Text('リリースページ'),
        ),
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('キャンセル'),
        ),
      ],
    ),
  );
  if (choice == null || !context.mounted) return;
  if (choice == _UpdateChoice.releasePage) {
    await openReleasePage();
    return;
  }
  await prepareForUpdate();
  if (!context.mounted) return;
  if (choice == _UpdateChoice.copyIpa && copyIpaUrl != null) {
    try {
      await Clipboard.setData(ClipboardData(text: copyIpaUrl.toString()));
    } on Object {
      if (context.mounted) {
        await _showFailure(context, 'URL をコピーできませんでした。', openReleasePage);
      }
    }
  } else if (choice is AppUpdateStoreLink) {
    try {
      if (await openStoreLink(choice.url)) return;
    } on Object {
      // Launcher errors get the same fallback as a rejected link.
    }
    if (context.mounted) {
      await _showFailure(context, '${choice.name} を開けませんでした。', openReleasePage);
    }
  }
}

Future<void> _runDownloadUpdate({
  required BuildContext context,
  required AppUpdateInfo info,
  required AppUpdateDownload method,
  required AppUpdateDownloader downloader,
  required Future<void> Function() prepareForUpdate,
  required Future<void> Function() openReleasePage,
  required bool Function() protectPreviewEdit,
  required Future<void> Function() exitApp,
}) async {
  final installer = method.installer;
  final asset = method.asset;
  final requiresAppExit = installer.requiresAppExit;
  if (requiresAppExit && protectPreviewEdit()) return;
  final choice = await showGakujoDialog<_UpdateChoice>(
    context: context,
    builder: (dialogContext) => GakujoAlertDialog(
      title: const Text('アップデート'),
      content: Text(
        '${info.latestVersion} をダウンロードして更新します'
        '（${_formatMegabytes(asset.size)}）'
        '${requiresAppExit ? '\nアプリが再起動します。' : ''}',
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
    if (!await installer.requestPermission(context)) return;
  } on AppUpdateCancelled {
    return;
  } on Object {
    if (!context.mounted) return;
    await _showFailure(context, 'インストールの許可を確認できませんでした。', openReleasePage);
    return;
  }
  if (!context.mounted) return;

  final token = AppUpdateCancelToken();
  final progress = ValueNotifier<double?>(null);
  ModalRoute<void>? progressRoute;
  unawaited(
    showGakujoDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        progressRoute = ModalRoute.of(dialogContext);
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
                        : '${(value * asset.size / (1024 * 1024)).toStringAsFixed(1)}'
                              ' / ${_formatMegabytes(asset.size)}',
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
    final route = progressRoute;
    final navigator = route?.navigator;
    if (route == null || navigator == null || !route.isActive) return;
    if (route.isCurrent) {
      navigator.pop();
    } else {
      navigator.removeRoute(route);
    }
    progressRoute = null;
  }

  var downloaded = false;
  try {
    // Build the progress dialog even if the download completes immediately.
    await WidgetsBinding.instance.endOfFrame;
    if (!context.mounted) {
      closeProgress();
      return;
    }
    final file = await downloader.download(
      asset,
      localFileName: method.localFileName,
      cancelToken: token,
      onProgress: (received, total) => progress.value = received / total,
    );
    downloaded = true;
    closeProgress();
    if (!context.mounted) return;
    await prepareForUpdate();
    if (!context.mounted || (requiresAppExit && protectPreviewEdit())) return;
    await installer.install(file, asset);
    if (requiresAppExit && context.mounted) {
      // More notifications can arrive while the installer is starting.
      await prepareForUpdate();
      if (context.mounted) await exitApp();
    }
  } on AppUpdateCancelled {
    closeProgress();
  } on AppUpdateRestartException {
    closeProgress();
    if (context.mounted) {
      await showGakujoDialog<void>(
        context: context,
        builder: (dialogContext) => GakujoAlertDialog(
          title: const Text('アップデート完了'),
          content: const Text('再起動できませんでした。アプリを開き直してください。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('閉じる'),
            ),
          ],
        ),
      );
    }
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
          child: const Text('リリースページ'),
        ),
      ],
    ),
  );
}
