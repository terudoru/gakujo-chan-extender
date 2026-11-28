part of 'gakujo_web_app.dart';

@visibleForTesting
Map<String, Object?> redactGakujoDiagnosticBackup(Map<String, Object?> backup) {
  final redacted = Map<String, Object?>.of(backup);
  final starredMessages = redacted.remove('starredMessages');
  redacted['starredMessageCount'] =
      starredMessages is List ? starredMessages.length : 0;
  final deadlines = redacted['deadlines'];
  if (deadlines is List) {
    redacted['deadlines'] = [
      for (final deadline in deadlines)
        if (deadline is Map)
          _redactGakujoDiagnosticDeadline(deadline)
        else
          deadline,
    ];
  }
  final notifiedKeys = redacted['notifiedDeadlineKeys'];
  if (notifiedKeys is List) {
    // Keys outlive their deadline entries, so none can rely on source metadata.
    redacted['notifiedDeadlineKeys'] = [
      for (final key in notifiedKeys)
        if (key is String) _redactGakujoDiagnosticDeadlineKey(key) else key,
    ];
  }
  return redacted;
}

Map<Object?, Object?> _redactGakujoDiagnosticDeadline(Map deadline) {
  final redacted = Map<Object?, Object?>.of(deadline)..remove('messageText');
  final dueText = deadline['dueText'];
  if ((deadline.containsKey('messageText') || deadline['source'] == '連絡通知') &&
      dueText is String) {
    redacted['dueText'] = GakujoDatedActivity.dateExpressionsOnly(dueText);
  }
  return redacted;
}

String _redactGakujoDiagnosticDeadlineKey(String key) {
  // kind|url|title|dueText; the body itself may also contain pipes.
  var separator = -1;
  for (var index = 0; index < 3; index++) {
    separator = key.indexOf('|', separator + 1);
    if (separator < 0) {
      return key;
    }
  }
  return '${key.substring(0, separator + 1)}'
      '${GakujoDatedActivity.dateExpressionsOnly(key.substring(separator + 1))}';
}

@visibleForTesting
Map<String, Object?> gakujoDiagnosticSettingsPayload({
  required GakujoAppSettings settings,
  required DownloadDestinationSettings downloadRoot,
  required bool includeStoredData,
}) {
  final calendarSettings = settings.calendarImportSettings.toJson();
  if (!includeStoredData) {
    calendarSettings.remove('calendarTitle');
  }
  return {
    'downloadRootConfigured': downloadRoot.isConfigured,
    if (includeStoredData)
      'downloadRootLabel': downloadRootLabel(downloadRoot, includePath: true),
    'downloadSaveMode': settings.downloadSaveMode.storageValue,
    'pageMode': settings.pageMode.storageValue,
    'calendarImportSettings': calendarSettings,
    'loginCredentialsConfigured': settings.hasLoginCredentials,
  };
}

extension _GakujoWebAppDiagnostics on _GakujoWebAppState {
  Future<void> _createErrorReportPackage() async {
    final includeStoredData = await _confirmDetailedErrorReport();
    if (includeStoredData == null) {
      return;
    }
    try {
      final payload = await _diagnosticPayload(
        includeStoredData: includeStoredData,
      );
      final file = await _writeJsonFile(
        directoryName: 'MoreBetterGakujoReports',
        fileName: 'error-report-${DateTime.now().microsecondsSinceEpoch}.json',
        payload: payload,
      );
      await Clipboard.setData(
        ClipboardData(
          text: const JsonEncoder.withIndent('  ').convert(payload),
        ),
      );
      _showSnackBar('エラー報告パッケージを作成してコピーしました: ${file.path}');
    } on Object catch (error, stackTrace) {
      developer.log(
        'Failed to create error report package',
        name: 'MoreBetterGakujo',
        error: error,
        stackTrace: stackTrace,
      );
      _showSnackBar('エラー報告パッケージを作成できませんでした: $error');
    }
  }

  Future<bool?> _confirmDetailedErrorReport() {
    if (!mounted) {
      return Future.value(null);
    }
    return showGakujoDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return GakujoAlertDialog(
          title: const Text('エラー報告パッケージ'),
          content: Text(
            '軽量版は件数と設定状態だけを含みます。詳細版は履歴、URL、失敗したダウンロード、保存済み課題一覧も含みます。'
            '${reportEndpointUrl == null ? '' : '\n「アプリから報告する」のバグ報告では、軽量版を自動で添えられます。'}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(null),
              child: const Text('キャンセル'),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('軽量版'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('詳細版'),
            ),
          ],
        );
      },
    );
  }

  Future<Map<String, Object?>> _diagnosticPayload({
    required bool includeStoredData,
  }) async {
    final hasTwoFactorSecret = await _secretStore.hasSecret();
    final historyCount = (await _downloadHistoryStore.load()).length;
    final failedDownloadCount =
        (await _downloadHistoryStore.loadFailedDownloads()).length;
    final deadlines = await _activityStore.loadDeadlines();
    final favorites = await _activityStore.loadFavorites();
    final reportLists = await _activityStore.loadReportLists();
    final payload = <String, Object?>{
      'app': 'More Better Gakujo',
      'platform': defaultTargetPlatform.name,
      'createdAt': DateTime.now().toIso8601String(),
      'canGoBack': _canGoBack,
      'canGoForward': _canGoForward,
      ...gakujoDiagnosticSettingsPayload(
        settings: _appSettings,
        downloadRoot: _downloadRoot,
        includeStoredData: includeStoredData,
      ),
      'twoFactorSecretConfigured': hasTwoFactorSecret,
      'desktopZoom': _desktopZoom,
      'downloadHistoryCount': historyCount,
      'failedDownloadCount': failedDownloadCount,
      'deadlineCount': deadlines.length,
      'favoriteCount': favorites.length,
      'cachedReportListCount': reportLists.length,
    };
    if (includeStoredData) {
      payload['currentUrl'] = sanitizeGakujoExternalUrl(_currentPageUrl ?? '');
      payload['lastAllowedUrl'] = sanitizeGakujoExternalUrl(_lastAllowedPageUrl ?? '');
      payload['backup'] = redactGakujoDiagnosticBackup(await _backupPayload());
      payload['failedDownloads'] =
          (await _downloadHistoryStore.loadFailedDownloads())
              .map((entry) => entry.toExternalJson())
              .toList();
    }
    return payload;
  }
}
