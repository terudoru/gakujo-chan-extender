// ignore_for_file: invalid_use_of_protected_member

part of 'gakujo_web_app.dart';

class _DownloadNotice {
  const _DownloadNotice(this.fileName, this.message, this.location);

  final String fileName;
  final String message;
  final String? location;
}

@visibleForTesting
String gakujoNativeDownloadSuggestedName(
  String resultFilePath, {
  String? contentDisposition,
}) {
  final path = resultFilePath.replaceAll('\\', '/');
  final separator = path.lastIndexOf('/');
  final name = path.substring(separator + 1);
  final original = DownloadFileNamePolicy.fileNameFromContentDisposition(
    contentDisposition,
  );
  // A numbered server name is legitimate; the Downloads directory is no proof
  // that WebView2 added a collision suffix.
  return original == null || original.isEmpty ? name : original;
}

@visibleForTesting
Future<void> handleGakujoNativeDownload(
  GakujoWebViewDownload download, {
  required FutureOr<void> Function(GakujoDownloadRequest request) onDownload,
  required ValueChanged<String> showSnackBar,
}) async {
  final uri = Uri.tryParse(download.url);
  if (uri?.scheme == 'blob' || uri?.scheme == 'data') {
    showSnackBar('このファイルは保存できませんでした');
    return;
  }
  if (!AllowedWebOrigins.canLoad(download.url, debugAllowed: false)) {
    showSnackBar('学務情報システム以外のダウンロードをブロックしました');
    return;
  }
  // Only Gakujo's GET attachment links can be replayed without a POST body.
  // WebView2 keeps all other downloads and displays its own download UI.
  if (uri == null ||
      !RegExp(r'(^|&)_eventId=download(&|$)', caseSensitive: false)
          .hasMatch(uri.query)) {
    return;
  }

  final suggestedName = gakujoNativeDownloadSuggestedName(
    download.resultFilePath,
    contentDisposition: download.contentDisposition,
  );
  await onDownload(
    GakujoDownloadRequest(
      url: download.url,
      method: 'GET',
      // The existing download handler estimates the course from the page.
      courseName: '',
      fileName: DownloadFileNamePolicy.safeFileName(
        preferredName: suggestedName,
        url: download.url,
        mimeType: download.mimeType,
      ),
      formFields: const {},
    ),
  );
}

@visibleForTesting
String gakujoDriveDownloadCourseName(
  GakujoDownloadResult result,
  String courseName,
) => result.courseName.isEmpty ? courseName : result.courseName;

@visibleForTesting
String? resolveGakujoDownloadCourseName({
  required String? pageCourseName,
  required String? initialCourseName,
  required int navigationRevision,
  required int currentNavigationRevision,
}) => resolveGakujoDownloadCourseEstimate(
  pageEstimate: GakujoCourseEstimate.fromName(
    pageCourseName,
    isUsefulGakujoCourseName,
  ),
  initialCourseName: initialCourseName,
  navigationRevision: navigationRevision,
  currentNavigationRevision: currentNavigationRevision,
).courseName;

@visibleForTesting
GakujoCourseEstimate resolveGakujoDownloadCourseEstimate({
  required GakujoCourseEstimate pageEstimate,
  required String? initialCourseName,
  required int navigationRevision,
  required int currentNavigationRevision,
}) {
  if (navigationRevision == currentNavigationRevision &&
      pageEstimate.courseName != null) {
    return pageEstimate;
  }
  return GakujoCourseEstimate.fromName(
    initialCourseName,
    isUsefulGakujoCourseName,
  );
}

@visibleForTesting
String gakujoDownloadLocationLabel(String location) {
  // Keep the encoded path intact so malformed escapes survive the fallback.
  final match = RegExp(
    r'^(content|file)://([^/?#]*)([^?#]*)',
    caseSensitive: false,
  ).firstMatch(location);
  if (match == null) {
    return location;
  }

  String decodeComponent(String value) {
    try {
      return Uri.decodeComponent(value);
    } on FormatException {
      return value;
    } on ArgumentError {
      return value;
    }
  }

  final path = match.group(3)!;
  if (match.group(1)!.toLowerCase() == 'file') {
    final host = match.group(2)!;
    final decoded = decodeComponent(path);
    if (host.isNotEmpty && host.toLowerCase() != 'localhost') {
      return '//$host$decoded';
    }
    if (RegExp(r'^/[a-zA-Z]:/').hasMatch(decoded)) {
      return decoded.substring(1).replaceAll('/', '\\');
    }
    return decoded;
  }
  if (match.group(2)!.toLowerCase() !=
      'com.android.externalstorage.documents') {
    return decodeComponent(path.split('/').last);
  }

  const documentMarker = '/document/';
  const treeMarker = '/tree/';
  final documentIndex = path.lastIndexOf(documentMarker);
  final treeIndex = path.lastIndexOf(treeMarker);
  final documentId = decodeComponent(
    documentIndex >= 0
        ? path.substring(documentIndex + documentMarker.length)
        : treeIndex >= 0
            ? path.substring(treeIndex + treeMarker.length)
            : path.split('/').last,
  );
  final separator = documentId.indexOf(':');
  if (separator < 0) {
    return documentId;
  }
  final volume = documentId.substring(0, separator);
  final root = volume == 'primary' ? '内部ストレージ' : volume;
  return '$root/${documentId.substring(separator + 1)}';
}

/// Android saves downloads as SAF content URIs, which viewer apps can read
/// only through an intent that carries a read grant.
@visibleForTesting
bool opensSavedDownloadNatively(Uri uri, TargetPlatform platform) {
  return switch (platform) {
    TargetPlatform.android => uri.scheme == 'content',
    // iOS opens no file URL from another app; the app previews it.
    TargetPlatform.iOS => uri.scheme == 'file',
    // macOS must hold the chosen folder's security scope while opening.
    TargetPlatform.macOS => uri.scheme == 'file',
    _ => false,
  };
}

@visibleForTesting
Future<void> openGakujoSavedDownload(
  String location, {
  required TargetPlatform platform,
  required Future<bool> Function(Uri uri) openNative,
  required Future<bool> Function(Uri uri) openExternal,
  required ValueChanged<String> showSnackBar,
  String? savedMessage,
}) async {
  if (savedMessage != null) showSnackBar(savedMessage);
  void reportFailure(String reason) {
    showSnackBar(savedMessage == null ? reason : '$savedMessage\n$reason');
  }

  var opened = false;
  try {
    final windows = platform == TargetPlatform.windows;
    final path = savedDownloadLocation(location) ?? '';
    var uri = windows && RegExp(r'^[\\/]{2}').hasMatch(path)
        ? Uri.file(path, windows: true)
        : savedDownloadLocationUri(location);
    if (windows && uri.scheme == 'file') {
      final filePath = uri.toFilePath(windows: true);
      if (!RegExp(r'^[a-zA-Z]:\\').hasMatch(filePath)) {
        reportFailure(filePath.startsWith(r'\\')
            ? 'ネットワーク上の保存先は開けません'
            : 'ファイルを開けませんでした');
        return;
      }
      uri = Uri.file(filePath, windows: true);
    } else if (uri.scheme == 'file' && uri.host.isNotEmpty &&
        uri.host.toLowerCase() != 'localhost') {
      reportFailure('ネットワーク上の保存先は開けません');
      return;
    }
    if (opensSavedDownloadNatively(uri, platform)) {
      // macOS checks existence after acquiring the folder's security scope.
      opened = await openNative(uri);
    } else if (uri.scheme != 'file' || await File.fromUri(uri).exists()) {
      opened = await openExternal(uri);
    }
  } catch (error, stackTrace) {
    developer.log(
      'Failed to open saved download',
      name: 'MoreBetterGakujo',
      error: error,
      stackTrace: stackTrace,
    );
  }
  if (!opened) {
    reportFailure('ファイルを開けませんでした');
  }
}

@visibleForTesting
Future<bool> recordGakujoDownloadMetadataBestEffort({
  required GakujoDownloadHistoryStore historyStore,
  required GakujoDownloadHistoryEntry historyEntry,
  GakujoDownloadRequest? request,
  String? retryEntryId,
  void Function(Object error, StackTrace stackTrace)? onError,
}) async {
  var succeeded = true;
  try {
    await historyStore.add(historyEntry);
  } on Object catch (error, stackTrace) {
    succeeded = false;
    onError?.call(error, stackTrace);
  }

  try {
    if (retryEntryId != null) {
      await historyStore.removeFailedDownload(retryEntryId);
    } else if (request != null) {
      await historyStore.removeRetryableFailuresForRequest(request);
    }
  } on Object catch (error, stackTrace) {
    succeeded = false;
    onError?.call(error, stackTrace);
  }
  return succeeded;
}

@visibleForTesting
Future<Map<String, dynamic>> pollWindowsWebViewDownloadResult({
  required Future<String> Function() readState,
  Future<void> Function(Uint8List bytes)? onChunk,
  Duration timeout = const Duration(minutes: 5),
  Duration pollInterval = const Duration(milliseconds: 100),
}) async {
  PlatformException timeoutError() => PlatformException(
        code: 'download_timeout',
        message: 'ダウンロードがタイムアウトしました',
      );
  final elapsed = Stopwatch()..start();
  final collected = onChunk == null ? BytesBuilder(copy: false) : null;
  var nextChunkIndex = 0;
  var receivedBytes = 0;
  while (elapsed.elapsed < timeout) {
    final raw = await readState().timeout(
      timeout - elapsed.elapsed,
      onTimeout: () => throw timeoutError(),
    );
    if (raw.trim().isEmpty || raw.trim() == 'null') {
      throw PlatformException(
        code: 'download_interrupted',
        message: '取得を中断しました。元の画面で再試行してください',
      );
    }
    final state = jsonDecode(raw);
    if (state is! Map<String, dynamic>) {
      throw const FormatException(
        'WebView download state must be an object',
      );
    }
    if (state['state'] == 'chunk') {
      final encoded = state['bodyBase64'];
      if (state['index'] != nextChunkIndex ||
          encoded is! String ||
          encoded.length > 349528) {
        throw const FormatException('Invalid WebView download chunk');
      }
      final bytes = base64Decode(encoded);
      if (bytes.isEmpty || bytes.length > 256 * 1024) {
        throw const FormatException('Invalid WebView download chunk size');
      }
      nextChunkIndex++;
      receivedBytes += bytes.length;
      if (receivedBytes > maxGakujoDownloadBytes) {
        throw const FormatException('WebView download exceeds size limit');
      }
      if (onChunk != null) {
        final remaining = timeout - elapsed.elapsed;
        if (remaining <= Duration.zero) {
          throw timeoutError();
        }
        await onChunk(bytes).timeout(
          remaining,
          onTimeout: () => throw timeoutError(),
        );
      } else {
        collected!.add(bytes);
      }
      continue;
    }
    if (state['state'] == 'done') {
      final payload = state['payload'];
      if (payload is! Map<String, dynamic>) {
        throw const FormatException(
          'WebView download result must be an object',
        );
      }
      if (payload.containsKey('bodyBase64')) {
        throw const FormatException('Unexpected unchunked WebView download');
      }
      if (payload['ok'] == true ||
          payload.containsKey('bodyByteLength') ||
          nextChunkIndex > 0) {
        if (payload['bodyByteLength'] is! int ||
            payload['chunkCount'] is! int ||
            payload['bodyByteLength'] != receivedBytes ||
            payload['chunkCount'] != nextChunkIndex) {
          throw const FormatException('Incomplete WebView download body');
        }
        if (collected != null) payload['bodyBytes'] = collected.takeBytes();
      }
      return payload;
    }
    if (state['state'] == 'error') {
      final detail = state['message']?.toString().trim() ?? '';
      throw PlatformException(
        code: 'download_failed',
        message: state['code'] == 'page_response'
            ? detail
            : detail.isEmpty
                ? 'ダウンロード通信に失敗しました'
                : 'ダウンロード通信に失敗しました: $detail',
      );
    }
    if (state['state'] != 'pending') {
      throw const FormatException('Unknown WebView download state');
    }
    final remaining = timeout - elapsed.elapsed;
    if (remaining <= Duration.zero) {
      break;
    }
    await Future<void>.delayed(
      pollInterval < remaining ? pollInterval : remaining,
    );
  }
  throw timeoutError();
}

@visibleForTesting
Future<AuthenticatedDownloadedFile> receiveWindowsWebViewDownload({
  required GakujoDownloadRequest request,
  required Future<void> Function() start,
  required Future<String> Function() readState,
  required Future<void> Function() cleanup,
  Directory? temporaryRoot,
}) async {
  if (!AllowedWebOrigins.canLoad(request.url, debugAllowed: false)) {
    throw PlatformException(
        code: 'blocked_url', message: '学務情報システム以外のダウンロードをブロックしました');
  }
  final directory = await (temporaryRoot ?? Directory.systemTemp)
      .createTemp('mbg-webview-download-');
  final file = File(p.join(directory.path, 'payload'));
  RandomAccessFile? output;
  Future<void>? inFlightWrite;
  var transferred = false;
  var fileCleanupDeferred = false;
  try {
    output = await file.open(mode: FileMode.write);
    await start().timeout(const Duration(seconds: 15));
    final decoded = await pollWindowsWebViewDownloadResult(
      readState: readState,
      onChunk: (bytes) async {
        final write = output!.writeFrom(bytes).then<void>((_) {});
        inFlightWrite = write;
        try {
          await write;
        } finally {
          if (identical(inFlightWrite, write)) {
            inFlightWrite = null;
          }
        }
      },
    );
    await output.close();
    output = null;
    final status = int.tryParse(decoded['status']?.toString() ?? '') ?? 0;
    final finalUrl = decoded['finalUrl']?.toString() ?? request.url;
    if (decoded['blocked'] == true ||
        !AllowedWebOrigins.canLoad(finalUrl, debugAllowed: false)) {
      throw PlatformException(
          code: 'blocked_url', message: '学務情報システム以外へのリダイレクトをブロックしました');
    }
    if (status < 200 ||
        status > 299 ||
        status == HttpStatus.partialContent ||
        decoded['ok'] != true) {
      throw PlatformException(
          code: 'download_failed', message: 'ダウンロードに失敗しました（HTTP $status）');
    }
    final mimeType =
        decoded['mimeType']?.toString().split(';').first.trim().toLowerCase();
    final downloaded = AuthenticatedDownloadedFile.fromFile(
      file: file,
      cleanup: () async {
        await directory.delete(recursive: true);
      },
      finalUrl: finalUrl,
      mimeType: mimeType == null || mimeType.isEmpty ? null : mimeType,
      contentDispositionFileName:
          DownloadFileNamePolicy.fileNameFromContentDisposition(
              decoded['contentDisposition']?.toString()),
    );
    await downloaded.validateResponse(request.fileName,
        requestUrl: request.url);
    transferred = true;
    return downloaded;
  } finally {
    try {
      await cleanup().timeout(const Duration(seconds: 3));
    } on Object catch (error, stackTrace) {
      developer.log('Failed to clean up a Windows WebView download result',
          name: 'MoreBetterGakujo', error: error, stackTrace: stackTrace);
    }
    final pendingWrite = inFlightWrite;
    if (pendingWrite != null) {
      try {
        await pendingWrite.timeout(const Duration(seconds: 3));
      } on TimeoutException {
        final pendingOutput = output;
        output = null;
        fileCleanupDeferred = true;
        unawaited(() async {
          try {
            await pendingWrite;
          } on Object catch (error, stackTrace) {
            developer.log('A timed-out WebView download write failed',
                name: 'MoreBetterGakujo', error: error, stackTrace: stackTrace);
          }
          try {
            await pendingOutput?.close();
          } on Object catch (error, stackTrace) {
            developer.log('Failed to close a temporary WebView download',
                name: 'MoreBetterGakujo', error: error, stackTrace: stackTrace);
          }
          try {
            await directory.delete(recursive: true);
          } on Object catch (error, stackTrace) {
            developer.log('Failed to remove an incomplete WebView download',
                name: 'MoreBetterGakujo', error: error, stackTrace: stackTrace);
          }
        }());
      } on Object catch (error, stackTrace) {
        developer.log('A timed-out WebView download write failed',
            name: 'MoreBetterGakujo', error: error, stackTrace: stackTrace);
      }
    }
    try {
      await output?.close();
    } on Object catch (error, stackTrace) {
      developer.log('Failed to close a temporary WebView download',
          name: 'MoreBetterGakujo', error: error, stackTrace: stackTrace);
    }
    if (!transferred && !fileCleanupDeferred) {
      try {
        await directory.delete(recursive: true);
      } on Object catch (error, stackTrace) {
        developer.log('Failed to remove an incomplete WebView download',
            name: 'MoreBetterGakujo', error: error, stackTrace: stackTrace);
      }
    }
  }
}

typedef _DownloadCourseOrigin = ({
  int revision,
  int document,
  String? courseName,
});

extension _GakujoWebAppDownloads on _GakujoWebAppState {
  Future<void> _loadDownloadRoot() async {
    try {
      final previous = _downloadRoot;
      final root = await _downloadService.getDownloadRoot();
      if (!mounted || !identical(previous, _downloadRoot)) {
        return;
      }

      setState(() {
        _downloadRoot = root;
      });
      _refreshSetupWizard?.call();
    } on Object catch (error, stackTrace) {
      developer.log(
        'Failed to load download root',
        name: 'MoreBetterGakujo',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  Future<void> _showDownloadHistoryDialog(ModalRoute<void> settingsRoute) =>
      _showDownloadRecordsDialog(
        settingsRoute,
        load: _downloadHistoryStore.load,
        clear: _downloadHistoryStore.clear,
        title: 'ダウンロード履歴',
        width: 520,
        emptyIcon: LucideIcons.history,
        emptyMessage: 'まだ保存したファイルはありません。',
        clearLabel: '履歴を削除',
        clearFailureMessage: '履歴を削除できませんでした',
        clearLogMessage: 'Failed to clear download history',
        buildRow: (dialogContext, entry) => ListTile(
          leading: const Icon(LucideIcons.fileDown, size: 18),
          title: Text(entry.fileName),
          subtitle: Text(
            [
              entry.displayCourseName,
              _formatDateTime(entry.savedAt),
              if (entry.location != null)
                gakujoDownloadLocationLabel(entry.location!),
            ].join('\n'),
          ),
          isThreeLine: entry.location != null,
          trailing: _savedDownloadActions(dialogContext, entry.location),
        ),
      );

  Future<void> _showFailedDownloadsDialog(ModalRoute<void> settingsRoute) =>
      _showDownloadRecordsDialog(
        settingsRoute,
        load: _downloadHistoryStore.loadFailedDownloads,
        clear: _downloadHistoryStore.clearFailedDownloads,
        title: '失敗したダウンロード',
        width: 560,
        emptyIcon: LucideIcons.circleAlert,
        emptyMessage: '再試行待ちのダウンロードはありません。',
        clearLabel: '一覧を削除',
        clearFailureMessage: '一覧を削除できませんでした',
        clearLogMessage: 'Failed to clear failed downloads',
        buildRow: (dialogContext, entry) {
          final errorMessage = gakujoUserFacingMessage(
            entry.errorMessage,
            platform: defaultTargetPlatform,
          );
          return ListTile(
            leading: const Icon(LucideIcons.circleAlert, size: 18),
            title: Text(
              entry.request.fileName.trim().isEmpty
                  ? _displayUrl(entry.request.url)
                  : entry.request.fileName,
            ),
            subtitle: Text(
              '${entry.request.courseName.trim().isEmpty ? '未分類' : entry.request.courseName}\n'
              '${_formatDateTime(entry.failedAt)}\n'
              '$errorMessage',
            ),
            isThreeLine: true,
            trailing: GakujoIconButton(
              tooltip: entry.canRetry ? '再試行' : '元のページから再度ダウンロードしてください',
              icon: const Icon(LucideIcons.refreshCw, size: 18),
              onPressed: !entry.canRetry ? null : () async {
                Navigator.of(dialogContext).pop();
                await _handleDownloadRequest(
                  entry.request,
                  retryEntryId: entry.id,
                );
              },
            ),
          );
        },
      );

  Future<void> _showDownloadRecordsDialog<T>(
    ModalRoute<void> settingsRoute, {
    required Future<List<T>> Function() load,
    required Future<void> Function() clear,
    required String title,
    required double width,
    required IconData emptyIcon,
    required String emptyMessage,
    required String clearLabel,
    required String clearFailureMessage,
    required String clearLogMessage,
    required Widget Function(BuildContext dialogContext, T entry) buildRow,
  }) async {
    final loaded = await readGakujoSavedData(load, showSnackBar: _showSnackBar);
    if (loaded == null || !mounted || !settingsRoute.isActive) {
      return;
    }
    var entries = loaded;
    var clearing = false;

    await showGakujoDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return GakujoAlertDialog(
              title: Text(title),
              content: SizedBox(
                width: width,
                child: entries.isEmpty
                    ? DialogEmptyState(icon: emptyIcon, message: emptyMessage)
                    : ListView.separated(
                        shrinkWrap: true,
                        itemCount: entries.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (_, index) =>
                            buildRow(dialogContext, entries[index]),
                      ),
              ),
              actions: [
                TextButton(
                  style: gakujoDestructiveStyle(context),
                  onPressed: entries.isEmpty || clearing
                      ? null
                      : () async {
                          if (clearing) return;
                          setDialogState(() => clearing = true);
                          try {
                            await clear();
                            entries = const [];
                          } on Object catch (error, stackTrace) {
                            developer.log(
                              clearLogMessage,
                              name: 'MoreBetterGakujo',
                              error: error,
                              stackTrace: stackTrace,
                            );
                            if (dialogContext.mounted) {
                              _showSnackBar(clearFailureMessage);
                            }
                          } finally {
                            if (context.mounted) {
                              setDialogState(() => clearing = false);
                            }
                          }
                        },
                  child: Text(clearLabel),
                ),
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('閉じる'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _showCourseMaterialsDialog(ModalRoute<void> settingsRoute) async {
    final entries = await readGakujoSavedData(
      _downloadHistoryStore.load,
      showSnackBar: _showSnackBar,
    );
    if (entries == null || !mounted || !settingsRoute.isActive) {
      return;
    }

    final grouped = <String, List<GakujoDownloadHistoryEntry>>{};
    for (final entry in entries) {
      grouped.putIfAbsent(entry.displayCourseName, () => []).add(entry);
    }
    final courses = grouped.keys.toList()..sort();

    await showGakujoDialog<void>(
      context: context,
      builder: (dialogContext) {
        return GakujoAlertDialog(
          title: const Text('授業ごとの資料'),
          content: SizedBox(
            width: 560,
            child: courses.isEmpty
                ? const DialogEmptyState(
                    icon: LucideIcons.folders,
                    message: 'ダウンロードした資料がここに表示されます',
                  )
                : ListView.builder(
                    shrinkWrap: true,
                    itemCount: courses.length,
                    itemBuilder: (context, index) {
                      final course = courses[index];
                      final files = grouped[course]!;
                      return ExpansionTile(
                        title: Text(course),
                        subtitle: Text('${files.length}件'),
                        children: [
                          for (final file in files)
                            ListTile(
                              dense: true,
                              title: Text(file.fileName),
                              subtitle: Text(
                                [
                                  _formatDateTime(file.savedAt),
                                  if (file.location != null)
                                    gakujoDownloadLocationLabel(file.location!),
                                ].join('\n'),
                              ),
                              trailing: _savedDownloadActions(
                                dialogContext,
                                file.location,
                              ),
                            ),
                        ],
                      );
                    },
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('閉じる'),
            ),
          ],
        );
      },
    );
  }

  /// Loads PDF or Office libraries when the page asks to process a file.
  Future<void> _handleUploadCompressionLibraryRequest(String message) async {
    final kind = message.trim();
    if (!_canRunPageScripts) {
      return;
    }
    const previewKinds = {'preview', 'preview-office'};
    const compressionKinds = {'pdf', 'office'};
    if (!previewKinds.contains(kind) &&
        !(compressionKinds.contains(kind) &&
            _appSettings.isFeatureEnabled(GakujoFeatureFlag.uploadCompression))) {
      return;
    }
    final revision = _navigationRevision;
    try {
      await _uploadLibraryGate.run(
        revision: revision,
        kind: kind,
        inject: () async {
          if (kind == 'preview' &&
              (Platform.isWindows || Platform.isAndroid ||
                  Platform.isMacOS || Platform.isLinux || Platform.isIOS)) {
            final url = await _pdfPreviewServer.start();
            if (!mounted || !_canRunPageScripts || revision != _navigationRevision) {
              return false;
            }
            if (Platform.isLinux && _controller is WebViewFlutterGakujoWebViewController) {
              await _controller.bindLinuxPreview(url);
              if (!mounted || !_canRunPageScripts || revision != _navigationRevision) return false;
            }
            if (Platform.isMacOS || Platform.isIOS) {
              await const MethodChannel('net.yoshida.morebettergakujo/pdf_preview')
                  .invokeMethod<void>('setViewerURL', url.toString());
              if (!mounted || !_canRunPageScripts || revision != _navigationRevision) return false;
            }
            final result = await _controller.runJavaScriptReturningResult(
              gakujoPdfPreviewReadyJs({
                'url': _pdfPreviewServer.viewerUrl(url).toString(),
                'popup': Platform.isMacOS || Platform.isIOS,
              }),
            );
            return mounted && revision == _navigationRevision &&
                _stringFromJavaScriptResult(result) == 'mbg-ready';
          }
          final script = await GakujoUploadCompressionLibraries.scriptFor(kind);
          if (script == null || !mounted || !_canRunPageScripts ||
              revision != _navigationRevision) {
            return false;
          }
          final result = await _controller.runJavaScriptReturningResult(
            GakujoUploadCompressionLibraries.acknowledgedInjectionScript(kind, script),
          );
          return mounted &&
              revision == _navigationRevision &&
              _stringFromJavaScriptResult(result) == 'mbg-ready';
        },
      );
    } catch (error, stackTrace) {
      developer.log(
        'Failed to inject upload compression libraries',
        name: 'MoreBetterGakujo',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  Future<void> _handleNativeDownload(GakujoWebViewDownload download) async {
    if (!mounted ||
        !_appSettings.isFeatureEnabled(GakujoFeatureFlag.downloadCapture)) {
      return;
    }
    await handleGakujoNativeDownload(
      download,
      onDownload: _handleDownloadRequest,
      showSnackBar: _showSnackBar,
    );
  }

  Future<void> _handleDownloadMessage(String message) async {
    if (!_appSettings.isFeatureEnabled(GakujoFeatureFlag.downloadCapture)) {
      return;
    }
    late final GakujoDownloadRequest request;
    try {
      request = GakujoDownloadRequest.fromJsonText(message);
      if (kDebugMode) {
        debugPrint(
          'MoreBetterGakujo download candidate ${request.method} '
          '${_displayUrl(request.url)} as "${request.fileName}" '
          'course="${request.courseName}"',
        );
      }
    } on FormatException {
      _setStatus('保存エラー: ダウンロード情報を読めませんでした');
      _showSnackBar('ダウンロード情報を読めませんでした');
      return;
    }

    await _handleDownloadRequest(request);
  }

  _DownloadCourseOrigin _captureDownloadCourseOrigin() => (
    revision: _navigationRevision,
    document: _courseDocument,
    courseName: isGakujoSharedDownloadsUrl(_currentPageUrl)
        ? null
        : _currentCourseName,
  );

  Future<GakujoCourseEstimate> _estimateDownloadCourse(
    _DownloadCourseOrigin origin, {
    String? fallback,
  }) async {
    const absent = GakujoCourseEstimate.absent();
    final estimate = mounted &&
            origin.revision == _navigationRevision &&
            origin.document == _courseDocument
        ? await _estimateCourseNameFromPage()
        : absent;
    // A same-URL reload can replace the document between course script reads.
    return resolveGakujoDownloadCourseEstimate(
      pageEstimate: mounted && origin.document == _courseDocument
          ? estimate
          : absent,
      initialCourseName: fallback,
      navigationRevision: origin.revision,
      currentNavigationRevision: _navigationRevision,
    );
  }

  Future<void> _handleDownloadRequest(
    GakujoDownloadRequest request, {
    String? retryEntryId,
    _DownloadCourseOrigin? courseOrigin,
  }) async {
    if (!AllowedWebOrigins.canLoad(
      request.url,
      debugAllowed: _debugAllowed,
    )) {
      _setStatus('ブロック: ${_displayUrl(request.url)}');
      _showSnackBar('学務情報システム以外のダウンロードをブロックしました');
      return;
    }

    final operationKey = _downloadOperationGate.tryStart(request);
    if (operationKey == null) {
      if (_downloadOperationGate.atCapacity) {
        _showSnackBar('同時に実行できるダウンロード数の上限に達しました');
        return;
      }
      if (kDebugMode) {
        debugPrint(
          'Ignored duplicate in-flight download ${request.method} '
          '${_displayUrl(request.url)}',
        );
      }
      return;
    }

    final origin = courseOrigin ?? _captureDownloadCourseOrigin();
    try {
      await _driveDownloadsLoad.timeout(const Duration(seconds: 5));
    } on TimeoutException {
      // The local save must not wait on a keychain prompt.
    }
    final downloadAccount = _driveAccountHash;
    final downloadEmail = _starSyncGoogleAuth.currentEmail;
    // Any identity change meanwhile bumps this, even if it later changes back:
    // the file may have been fetched with the other person's session.
    final downloadGeneration = _driveUploads.generation;
    var effectiveRequest = request;
    GakujoDownloadSnapshot? uploadSnapshot;
    try {
      // A failed entry belongs to its original page, even when its course is unknown.
      if (retryEntryId == null &&
          !request.courseNameAmbiguous &&
          !isUsefulGakujoCourseName(request.courseName)) {
        final course = await _estimateDownloadCourse(
          origin,
          fallback: origin.courseName,
        );
        final courseName = course.courseName;
        if (courseName != null) {
          effectiveRequest = GakujoDownloadRequest(
            url: request.url,
            method: request.method,
            courseName: courseName,
            fileName: request.fileName,
            formFields: request.formFields,
            formFieldPairs: request.formFieldPairs,
            courseNameAmbiguous: course.isAmbiguous,
          );
        }
      }
      if (kDebugMode) {
        debugPrint(
          'Download request course="${effectiveRequest.courseName}" '
          'file="${effectiveRequest.fileName}"',
        );
      }

      var root = _downloadRoot;
      if (_appSettings.downloadSaveMode.needsConfiguredRoot) {
        root = await _downloadService.getDownloadRoot();
        if (!mounted) {
          return;
        }
        setState(() {
          _downloadRoot = root;
        });
      }
      if (_appSettings.downloadSaveMode.needsConfiguredRoot &&
          !root.isConfigured) {
        _showSnackBar('ダウンロード保存先を選択してください');
        root = await _downloadService.pickDownloadRoot();
        if (!mounted) {
          return;
        }
        setState(() {
          _downloadRoot = root;
        });
        if (!root.isConfigured) {
          return;
        }
      }

      final result = await _downloadService.download(
        effectiveRequest,
        userAgent: await _userAgent(),
        cookieHeader: await _cookieHeader(effectiveRequest.url),
        sharePositionOrigin: _sharePositionOrigin(),
        saveMode: _appSettings.downloadSaveMode,
        retainUploadSnapshot: _driveDownloadsEnabled,
      );
      uploadSnapshot = result.uploadSnapshot;
      final historyRecorded = await recordGakujoDownloadMetadataBestEffort(
        historyStore: _downloadHistoryStore,
        historyEntry: GakujoDownloadHistoryEntry(
          fileName: result.fileName,
          courseName: result.courseName.isEmpty
              ? effectiveRequest.courseName
              : result.courseName,
          savedAt: DateTime.now(),
          location: savedDownloadLocation(result.location),
        ),
        request: effectiveRequest,
        retryEntryId: retryEntryId,
        onError: (error, stackTrace) {
          developer.log(
            'Download was saved but its history metadata could not be updated',
            name: 'MoreBetterGakujo',
            error: error,
            stackTrace: stackTrace,
          );
        },
      );
      if (!historyRecorded) {
        _setStatus('ファイルは保存しましたが、履歴は更新できませんでした');
      }
      if (_queueDriveDownload(
        result, downloadAccount, downloadEmail, downloadGeneration,
        courseName: effectiveRequest.courseName,
      )) {
        uploadSnapshot = null;
      }
      _showDownloadSavedNotice(
        result,
        historyRecorded: historyRecorded,
      );
    } on PlatformException catch (error) {
      final message = error.message ?? error.code;
      if (isCancelledDownloadError(error)) {
        _showSnackBar(message);
        return;
      }
      await _recordFailedDownload(effectiveRequest, message);
    } on Object catch (error, stackTrace) {
      developer.log(
        'Unexpected error while preparing or saving a download',
        name: 'MoreBetterGakujo',
        error: error,
        stackTrace: stackTrace,
      );
      await _recordFailedDownload(effectiveRequest, error.toString());
    } finally {
      _downloadOperationGate.finish(operationKey);
      await uploadSnapshot?.dispose();
    }
  }

  Future<void> _recordFailedDownload(
    GakujoDownloadRequest request,
    String message,
  ) async {
    var queued = false;
    try {
      await _downloadHistoryStore.addFailedDownload(
        request: request,
        errorMessage: message,
      );
      queued = true;
    } on Object catch (error, stackTrace) {
      developer.log(
        'Failed to add a download to the retry queue',
        name: 'MoreBetterGakujo',
        error: error,
        stackTrace: stackTrace,
      );
    }
    if (!mounted) {
      return;
    }
    _setStatus('保存エラー: $message');
    _showSnackBar(
      queued ? '保存できませんでした。「失敗したダウンロード」に追加しました: $message' : '保存できませんでした: $message',
    );
  }

  Future<String?> _userAgent() async {
    final result = await _controller.runJavaScriptReturningResult(
      gakujoNavigatorUserAgentJs,
    );
    return _stringFromJavaScriptResult(result);
  }

  Rect? _sharePositionOrigin() {
    final renderObject = context.findRenderObject();
    if (renderObject is! RenderBox || !renderObject.hasSize) {
      return null;
    }
    return renderObject.localToGlobal(Offset.zero) & renderObject.size;
  }

  String? get _downloadDestinationHelperText {
    if (defaultTargetPlatform != TargetPlatform.iOS) {
      return null;
    }
    return 'iCloud Drive は科目別に保存できます。Google ドライブに手動保存する場合は「保存のたびに場所を選ぶ」';
  }

  Future<String?> _cookieHeader(String url) async {
    final cookieStoreHeader = await _controller.cookieHeaderForUrl(url);
    if (cookieStoreHeader != null && cookieStoreHeader.trim().isNotEmpty) {
      return cookieStoreHeader;
    }

    // WebView2 does not currently expose its complete cookie store through the
    // controller. document.cookie can contain only a non-HttpOnly subset and
    // would make the downloader skip the authenticated WebView-session path.
    if (Platform.isWindows) {
      return null;
    }

    if (!_canRunPageScripts) {
      return null;
    }

    try {
      final result = await _controller.runJavaScriptReturningResult(
        gakujoDocumentCookieJs,
      );
      return _stringFromJavaScriptResult(result);
    } catch (error, stackTrace) {
      developer.log(
        'Failed to read WebView cookie header',
        name: 'MoreBetterGakujo',
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  Future<AuthenticatedDownloadedFile> _downloadBytesWithWebViewSession(
    GakujoDownloadRequest request, {
    String? userAgent,
  }) async {
    if (!Platform.isWindows) {
      throw PlatformException(
        code: 'unsupported_platform',
        message: 'WebViewセッションでの取得はWindows専用です',
      );
    }
    if (!AllowedWebOrigins.canLoad(request.url, debugAllowed: false)) {
      throw PlatformException(
        code: 'blocked_url',
        message: '学務情報システム以外のダウンロードをブロックしました',
      );
    }

    final requestId = 'download-${DateTime.now().microsecondsSinceEpoch}-'
        '${_webViewDownloadRequestSequence++}';
    return receiveWindowsWebViewDownload(
      request: request,
      start: () => _controller.runJavaScript(
        WindowsWebViewAuthenticatedDownloadScript.start(
          requestId: requestId,
          request: request,
        ),
      ),
      readState: () async => _stringFromJavaScriptResult(
        await _controller.runJavaScriptReturningResult(
          WindowsWebViewAuthenticatedDownloadScript.poll(requestId),
        ),
      ),
      cleanup: () => _controller.runJavaScript(
        WindowsWebViewAuthenticatedDownloadScript.cleanup(requestId),
      ),
    );
  }

  Future<void> _injectDownloadCaptureIfAllowed() async {
    if (!_canRunPageScripts ||
        !_appSettings.isFeatureEnabled(GakujoFeatureFlag.downloadCapture)) {
      return;
    }

    try {
      await _controller.runJavaScript(GakujoDownloadCaptureScript.build());
    } catch (error, stackTrace) {
      developer.log(
        'Failed to inject download capture script',
        name: 'MoreBetterGakujo',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  bool _queueDriveDownload(
    GakujoDownloadResult result, String? account, String? email,
    int startGeneration, {
    required String courseName,
  }) {
    if (!_driveUploads.isCurrent(startGeneration)) return false;
    if (!_driveDownloadPreference.matchesUpload(
      _driveAccountHash, _starSyncGoogleAuth.currentEmail, account, email,
    )) {
      // Saving is still on, but the Google sign-in behind it has gone.
      if (_driveDownloadPreference.enabled && !_driveDownloadsSuspended &&
          _appSettingsLoaded && _starSyncGoogleAuth.currentEmail == null && mounted) {
        _showDriveLoginNeeded();
      }
      return false;
    }
    if (!_driveDownloadsEnabled) {
      if (!_driveDownloadsSuspended && _appSettingsLoaded &&
          _driveDownloadPreference.enabled && mounted) {
        _showSnackBar('ログインIDが変わったため Google ドライブに保存しませんでした');
      }
      return false;
    }
    final uploadBytes = result.uploadBytes;
    final uploadSnapshot = result.uploadSnapshot;
    final driveCourseName = gakujoDriveDownloadCourseName(result, courseName);
    final fileName = result.fileName;
    _driveUploads.add((generation) => _driveDownloadQueue.run(() async {
      bool allowed() => _driveUploads.isCurrent(generation) &&
          _driveDownloadsEnabled && _driveAccountHash == account &&
          _starSyncGoogleAuth.currentEmail == email &&
          _driveDownloadPreference.matches(account, email);
      if (!allowed()) return;
      try {
        late final int length;
        late final Stream<List<int>> Function() open;
        if (uploadBytes != null) {
          length = uploadBytes.length;
          open = () => Stream<List<int>>.value(uploadBytes);
        } else if (uploadSnapshot != null) {
          length = uploadSnapshot.length;
          open = uploadSnapshot.openRead;
        } else {
          throw StateError('Download upload snapshot is unavailable');
        }
        if (GoogleDriveFileSaver.isAutomaticFileTooLarge(length)) {
          throw const GoogleDriveSaveTooLarge();
        }
        if (!allowed()) return;
        if (email == null || _starSyncGoogleAuth.currentEmail != email) {
          throw const GoogleDriveAccountChanged();
        }
        if (!await _starSyncGoogleAuth.hasScope(googleDriveFileScope)) {
          throw const StarSyncGoogleAuthException(
            StarSyncGoogleAuthErrorKind.permissionDenied,
          );
        }
        if (!allowed()) return;
        if (_starSyncGoogleAuth.currentEmail != email) {
          throw const GoogleDriveAccountChanged();
        }
        if (_googleDriveFileSaver == null || _driveSaverEmail != email) {
          _driveSaverEmail = email;
          _googleDriveFileSaver?.close();
          _googleDriveFileSaver = GoogleDriveFileSaver(
            account: email,
            gakujoAccountHash: account,
            onPendingCheck: () {
              if (mounted) _showSnackBar('Google ドライブに未確認のファイルがあります。後で再確認します');
            },
            accessToken: ({bool forceRefresh = false}) async {
              if (!allowed()) throw const GoogleDriveAccountChanged();
              final token = await googleDriveTokenForAccount(
                _starSyncGoogleAuth, email, forceRefresh: forceRefresh,
              );
              if (!allowed()) throw const GoogleDriveAccountChanged();
              return token;
            },
          );
        }
        await _googleDriveFileSaver!.saveFile(
          courseName: driveCourseName,
          fileName: fileName,
          open: open,
          length: length,
          automatic: true,
          folderId: _driveDownloadPreference.folderIdFor(email),
        );
        if (allowed() && mounted) _showSnackBar('Google ドライブに保存しました');
      } on GoogleDriveSaveFolderMissing {
        if (allowed() && mounted) {
          _showSettingsSnackBar(
            'Google ドライブの保存先が見つかりません',
            SettingsSectionId.downloads,
          );
        }
      } on GoogleDriveSaveFolderShared catch (error) {
        if (allowed() && mounted) {
          _showSettingsSnackBar(
            error.toString(),
            SettingsSectionId.downloads,
          );
        }
      } on GoogleDriveSaveTooLarge {
        if (allowed() && mounted) _showSnackBar('ファイルが大きすぎて Google ドライブに自動保存できません');
      } on GoogleDriveSaveSoftLimit {
        if (!allowed()) return;
        try {
          if (await StarSyncQuotaMeter.shared.claimSaveNotice() && mounted) {
            _showSnackBar('Google ドライブへの自動保存を休止中です（24時間の上限）');
          }
        } on Object catch (error, stackTrace) {
          developer.log(
            'Failed to record Google Drive save quota notice',
            name: 'MoreBetterGakujo',
            error: error,
            stackTrace: stackTrace,
          );
        }
      } on StarSyncQuotaExceeded {
        if (!allowed()) return;
        try {
          if (await StarSyncQuotaMeter.shared.claimSaveNotice() && mounted) {
            _showSnackBar('Google ドライブへの自動保存を休止中です（24時間の上限）');
          }
        } on Object catch (error, stackTrace) {
          developer.log(
            'Failed to record Google Drive save quota notice',
            name: 'MoreBetterGakujo',
            error: error,
            stackTrace: stackTrace,
          );
        }
      } on GoogleDriveStorageFull {
        if (allowed() && mounted) _showSnackBar('Google ドライブの空き容量が不足しています');
      } on GoogleDriveDisabled {
        if (allowed() && mounted) _showSnackBar('組織が Google ドライブを制限しています');
      } on GoogleDrivePendingCheckException {
        // The saver has already shown the pending-verification notice.
      } on GoogleDriveAccountChanged {
        if (allowed() && mounted) _showSnackBar('Google アカウントが変わったため、保存を中止しました');
      } on StarSyncGoogleAuthException catch (error) {
        if (error.kind == StarSyncGoogleAuthErrorKind.revoked ||
            error.kind == StarSyncGoogleAuthErrorKind.notSignedIn) {
          // `allowed()` is already false here: the revoked token cleared the account.
          if (_driveUploads.isCurrent(generation) && mounted) {
            _showDriveLoginNeeded();
          }
        } else if (error.kind == StarSyncGoogleAuthErrorKind.permissionDenied) {
          if (allowed() && mounted) {
            _showSettingsSnackBar(
              'Google ドライブの保存権限がありません。オンにし直してください',
              SettingsSectionId.downloads,
            );
          }
        } else {
          if (!allowed()) return;
          developer.log('Failed to save download to Google Drive: ${error.runtimeType}',
              name: 'MoreBetterGakujo');
          if (mounted) _showSnackBar('Google ドライブに保存できませんでした');
        }
      } on Object catch (error) {
        if (!allowed()) return;
        developer.log('Failed to save download to Google Drive: ${error.runtimeType}',
            name: 'MoreBetterGakujo');
        if (allowed() && mounted) _showSnackBar('Google ドライブに保存できませんでした');
      }
    }), cleanUp: uploadSnapshot?.dispose);
    return true;
  }

  void _showDownloadSavedNotice(
    GakujoDownloadResult result, {
    required bool historyRecorded,
  }) {
    _addDownloadNotice(_DownloadNotice(
      result.fileName,
      result.alreadySaved
          ? '同じ内容のファイルが保存済みです'
          : historyRecorded
              ? '保存しました'
              : '保存しました（履歴を更新できませんでした）',
      savedDownloadLocation(result.location),
    ));
  }

  void _addDownloadNotice(_DownloadNotice notice) {
    if (!mounted) return;
    setState(() => _downloadNotices.insert(0, notice));

    // Keep the batch visible long enough to read after the last file finishes.
    _downloadNoticeTimer?.cancel();
    _downloadNoticeTimer = Timer(const Duration(seconds: 12), () {
      setState(_downloadNotices.clear);
    });
  }

  Widget _withDownloadNotices(Widget page) => LayoutBuilder(
    builder: (context, constraints) {
      final limit = constraints.maxHeight * .45;
      if (defaultTargetPlatform == TargetPlatform.linux) {
        // WebKitGTK covers Flutter overlays. Shrink from below so messages
        // never move the link under the pointer or crowd out the entire page.
        return Column(
          children: [
            Expanded(child: page),
            LinuxDownloadArea(
              maxHeight: limit,
              children: [
                if (_linuxSnackBar case final snack?)
                  LinuxSnackBarStrip(
                    snackBar: snack,
                    onDismiss: () => setState(() => _linuxSnackBar = null),
                  ),
                ValueListenableBuilder(
                  valueListenable: _status,
                  builder: (context, status, _) =>
                      status.kind == _StatusKind.notice
                          ? Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 4,
                              ),
                              child: Text(
                                status.message,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            )
                          : const SizedBox.shrink(),
                ),
                _buildDownloadNotices(),
                for (final progress in _linuxDownloads.values)
                  LinuxDownloadStrip(
                    key: ValueKey(progress.id),
                    progress: progress,
                    onCancel: () => _cancelLinuxDownload(progress.id),
                  ),
              ],
            ),
          ],
        );
      }
      return Stack(
        fit: StackFit.expand,
        children: [
          page,
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: _buildDownloadNotices(limit),
          ),
        ],
      );
    },
  );

  Widget _buildDownloadNotices([double? maxHeight]) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return GakujoNoticeColumn<_DownloadNotice>(
      items: _downloadNotices,
      // The WebKit view gives up its own height to these notices.
      animateSize: maxHeight != null,
      frameBuilder: (context, column) {
        final cards = Padding(padding: const EdgeInsets.all(12), child: column);
        return Align(
          alignment: Alignment.topRight,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 384,
              maxHeight: maxHeight ?? double.infinity,
            ),
            child: maxHeight == null
                ? cards
                : SingleChildScrollView(primary: false, child: cards),
          ),
        );
      },
      itemBuilder: (context, notice) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Material(
          color: colors.inverseSurface,
          borderRadius: BorderRadius.circular(12),
          elevation: 3,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    liveRegion: true,
                    child: DefaultTextStyle(
                      style: theme.textTheme.bodySmall!.copyWith(
                        color: colors.onInverseSurface,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(notice.message),
                          Tooltip(
                            message: notice.fileName,
                            excludeFromSemantics: true,
                            child: Text(
                              notice.fileName,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (notice.location case final location?)
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: colors.inversePrimary,
                    ),
                    onPressed: () {
                      setState(() => _downloadNotices.remove(notice));
                      unawaited(_openSavedDownload(location));
                    },
                    child: const Text('開く'),
                  ),
                IconButton(
                  tooltip: '通知を閉じる',
                  color: colors.onInverseSurface,
                  onPressed: () =>
                      setState(() => _downloadNotices.remove(notice)),
                  icon: const Icon(Icons.close, size: 18),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _cancelLinuxDownload(String id) async {
    final controller = _controller;
    if (controller is! WebViewFlutterGakujoWebViewController) return;
    try {
      await controller.cancelLinuxDownload(id);
    } catch (error, stackTrace) {
      developer.log('Failed to cancel a WebKit download',
          name: 'MoreBetterGakujo', error: error, stackTrace: stackTrace);
      if (mounted) _showSnackBar('ダウンロードをキャンセルできませんでした');
    }
  }

  /// WebKitGTK uses the configured XDG folder or falls back to the home folder.
  void _showWebKitDownloadSavedNotice(String path) {
    final parent = p.posix.dirname(path);
    final home = Platform.environment['HOME'];
    final name = p.posix.basename(parent).characters;
    final folder = name.length > 25
        ? '${name.take(16)}…${name.takeLast(8)}'
        : name.toString();
    _addDownloadNotice(_DownloadNotice(
      p.posix.basename(path),
      home != null && p.posix.equals(parent, home)
          ? 'ホームフォルダに保存しました'
          : '「$folder」に保存しました',
      path,
    ));
  }

  void _showWebKitDownloadFailedSnackBar(String url) {
    if (!mounted) {
      return;
    }
    var name = _displayUrl(url);
    try {
      // pathSegments throws for percent-escapes that are not valid UTF-8.
      final segments = Uri.tryParse(url)?.pathSegments ?? const <String>[];
      if (segments.isNotEmpty && segments.last.isNotEmpty) {
        name = segments.last;
      }
    } on FormatException {
      // Keep the URL.
    } on ArgumentError {
      // Keep the URL.
    }
    _showSnackBar('ダウンロードに失敗しました: $name');
  }

  Widget? _savedDownloadActions(BuildContext dialogContext, String? location) {
    if (location == null) return null;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        GakujoIconButton(
          tooltip: '保存場所をコピー',
          icon: const Icon(LucideIcons.copy, size: 18),
          onPressed: () async {
            final write = Clipboard.setData(
              ClipboardData(text: gakujoDownloadLocationLabel(location)),
            );
            Navigator.of(dialogContext).pop();
            try {
              await write;
            } on Object {
              _showSnackBar('保存場所をコピーできませんでした');
              return;
            }
            _showSnackBar('保存場所をコピーしました');
          },
        ),
        GakujoIconButton(
          tooltip: '開く',
          icon: const Icon(LucideIcons.externalLink, size: 18),
          onPressed: () {
            Navigator.of(dialogContext).pop();
            unawaited(_openSavedDownload(location));
          },
        ),
      ],
    );
  }

  Future<void> _openSavedDownload(String location, {String? savedMessage}) async {
    await openGakujoSavedDownload(
      location,
      platform: defaultTargetPlatform,
      openNative: _openSavedDownloadNatively,
      openExternal: launchHostUrl,
      showSnackBar: _showSnackBar,
      savedMessage: savedMessage,
    );
  }

  Future<bool> _openSavedDownloadNatively(Uri uri) async {
    try {
      final opened = await _gakujoNativeDownloadsChannel.invokeMethod<bool>(
        'openDownloadedFile',
        {'location': uri.toString()},
      );
      return opened ?? false;
    } on PlatformException catch (error, stackTrace) {
      developer.log(
        'Failed to open saved download',
        name: 'MoreBetterGakujo',
        error: error,
        stackTrace: stackTrace,
      );
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  String _downloadRootLabel(DownloadDestinationSettings root) {
    return downloadRootLabel(root, includePath: true);
  }
}
