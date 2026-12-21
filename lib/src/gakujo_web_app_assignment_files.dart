part of 'gakujo_web_app.dart';

extension _AssignmentFileActions on _GakujoWebAppState {
  static const _attachmentLimit = 64 * 1024 * 1024;
  static const _attachmentChunkSize = 256 * 1024;

  bool get _supportsIncomingAttachments => Platform.isAndroid || Platform.isIOS;

  void _initializeIncomingAttachments() {
    _incomingAttachments.pending.addListener(_onIncomingAttachmentChanged);
    _incomingAttachments.error.addListener(_onIncomingAttachmentError);
    unawaited(_incomingAttachments.initialize());
  }

  void _onIncomingAttachmentError() {
    final message = _incomingAttachments.error.value;
    if (mounted && message != null) _showSnackBar(message);
  }

  void _onIncomingAttachmentChanged() {
    if (!mounted) return;
    if (_incomingAttachments.pending.value != null) {
      _showSnackBar(
        '共有ファイルは課題の添付欄で選択',
        action: SnackBarAction(
          label: '課題一覧',
          onPressed: () => unawaited(_loadAllowedPageUrl(_reportListPortalUrl)),
        ),
      );
    }
    unawaited(_updateAssignmentFileControls());
  }

  void _onAttachmentAccountChanged() {
    if (mounted && Platform.isLinux &&
        _controller is WebViewFlutterGakujoWebViewController) {
      unawaited(_controller.clearLinuxUploadFolder());
    }
    if (mounted && _canRunPageScripts && Platform.isLinux) {
      unawaited(_linuxPreview.accountChanged(_controller.runJavaScript));
    } else {
      _linuxPreview.cancel();
    }
    _pdfPreviewServer.keepEdit = null;
    _editNavigation = null;
    final cleared = _editedAttachment.clear();
    if (!mounted) return;
    if (cleared) {
      _showSnackBar('ログイン状態が変わったため、未添付の編集コピーを破棄しました');
    } else {
      unawaited(_updateAssignmentFileControls());
    }
  }

  Future<void> _updateAssignmentFileControls() async {
    final drop = Platform.isWindows || Platform.isMacOS || Platform.isLinux;
    if ((!_supportsIncomingAttachments && !drop) || !_canRunPageScripts) return;
    final account = _activeLoginAccount;
    final revision = _navigationRevision;
    if (account != null && _editNavigation != revision) {
      _editNavigation = revision;
      _pdfPreviewServer.keepEdit = (copy) async {
        if (!mounted ||
            !_canRunPageScripts ||
            _activeLoginAccount != account ||
            revision != _navigationRevision) {
          return false;
        }
        _editedAttachment.keep(account, copy);
        _showSnackBar('編集したコピーを最長30分間保持します。提出先の「編集したファイルを添付」で選んでください。');
        return true;
      };
    }
    try {
      await _controller.runJavaScript(
        gakujoAssignmentAttachmentJs({
          'scan': Platform.isIOS,
          'drop': drop,
          'linuxFileDrop': Platform.isLinux,
          'shared': _incomingAttachments.pending.value != null,
          'edited': _editedAttachment.forAccount(account) != null,
          'editEndpoint': _pdfPreviewServer.editEndpoint,
        }),
      );
    } catch (_) {
      // The WebView can move to another page while a share enters the app.
    }
  }

  Future<void> _handleAssignmentAttachment(String message) async {
    if (!_canRunPageScripts ||
        _receivingAssignmentAttachment ||
        message.length > 2048) {
      return;
    }
    final dynamic data;
    try {
      data = jsonDecode(message);
    } on FormatException {
      return;
    }
    if (data is! Map<String, dynamic>) return;
    final id = data['id'];
    final kind = data['kind'];
    final accept = data['accept'];
    if (id is! String ||
        !RegExp(r'^[0-9a-f]{32}$').hasMatch(id) ||
        accept is! String ||
        accept.length > 1024 ||
        (kind != 'edited' &&
            !(kind == 'share' && _supportsIncomingAttachments) &&
            !(kind == 'scan' && Platform.isIOS))) {
      return;
    }

    final revision = _navigationRevision;
    final edited = kind == 'edited'
        ? _editedAttachment.forAccount(_activeLoginAccount)
        : null;
    if (kind == 'edited' && edited == null) return;
    final origin = jsonEncode(Uri.parse(AllowedWebOrigins.gakujoUrl).origin);
    bool samePage() =>
        mounted && _canRunPageScripts && revision == _navigationRevision;
    bool current() =>
        samePage() &&
        (edited == null ||
            identical(
              edited,
              _editedAttachment.forAccount(_activeLoginAccount),
            ));
    Future<bool> call(String method, List<Object> args) async {
      if (!current()) return false;
      final arguments = args.map(jsonEncode).join(',');
      final result = await _controller.runJavaScriptReturningResult(
        '(location.origin === $origin && '
        'window.__MBG_ASSIGNMENT_ATTACHMENT?.$method($arguments) === true)',
      );
      return current() && (result == true || result.toString() == 'true');
    }

    _receivingAssignmentAttachment = true;
    XFile? scanned;
    try {
      if (!await call('pending', [id])) return;
      final pending = kind == 'share'
          ? _incomingAttachments.pending.value
          : null;
      if (kind == 'share' && pending == null) return;
      if (edited != null || pending != null) {
        if (pending != null && !pending.supportsAccept(accept.split(','))) {
          _showSnackBar('添付に対応していない形式です');
          return;
        }
        if (!mounted) return;
        final confirmed = await showGakujoDialog<bool>(
          context: context,
          builder: (dialogContext) => GakujoAlertDialog(
            title: Text(edited != null ? '編集したファイルを添付' : '共有したファイルを添付'),
            content: Text(
              edited != null
                  ? '${edited.name}\n\nこの欄に添付します。課題とファイルを確認してから提出してください。'
                  : pending!.name,
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('キャンセル'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('この欄に添付'),
              ),
            ],
          ),
        );
        if (confirmed != true ||
            !current() ||
            (pending != null &&
                !identical(pending, _incomingAttachments.pending.value))) {
          return;
        }
      } else {
        if (!mounted) return;
        scanned = await showGakujoPhotoPdfScanner(context);
        if (scanned == null || !current()) return;
      }

      final file = edited == null ? File(pending?.path ?? scanned!.path) : null;
      final name = edited?.name ?? pending?.name ?? scanned!.name;
      final mime = edited?.mime ?? pending?.mimeType ?? 'application/pdf';
      final size = edited?.bytes.length ?? await file!.length();
      if (!current()) return;
      if (size < 1 || size > _attachmentLimit) {
        _showSnackBar('このファイルのサイズでは添付できません');
        return;
      }
      if (!await call('begin', [id, name, mime, size])) {
        if (current()) {
          _showSnackBar(
            edited != null
                ? '空の添付欄と、指定されたファイル形式を確認してください'
                : '添付欄の状態が変わりました。もう一度選んでください',
          );
        }
        return;
      }
      final handle = await file?.open();
      try {
        var remaining = size;
        var index = 0;
        while (remaining > 0) {
          if (!current()) return;
          final length = remaining < _attachmentChunkSize
              ? remaining
              : _attachmentChunkSize;
          final bytes = edited != null
              ? Uint8List.sublistView(
                  edited.bytes,
                  size - remaining,
                  size - remaining + length,
                )
              : await handle!.read(length);
          if (bytes.length != length ||
              !await call('chunk', [id, index, base64Encode(bytes)])) {
            if (current()) _showSnackBar('ファイルを添付できませんでした');
            return;
          }
          remaining -= length;
          index += 1;
        }
        if (!await call('finish', [id])) {
          if (current()) _showSnackBar('ファイルを添付できませんでした');
          return;
        }
      } finally {
        await handle?.close();
      }
      if (pending != null) _incomingAttachments.clear(pending);
      if (current()) {
        if (edited != null) _editedAttachment.clear();
        _showSnackBar(
          edited == null ? 'ファイルを添付しました' : '編集したファイルを添付しました。まだ提出していません',
        );
      }
    } catch (_) {
      if (current()) _showSnackBar('ファイルを添付できませんでした');
    } finally {
      if (samePage()) {
        try {
          await _controller.runJavaScript(
            'window.__MBG_ASSIGNMENT_ATTACHMENT?.cancel(${jsonEncode(id)})',
          );
        } catch (_) {}
      }
      _receivingAssignmentAttachment = false;
      if (scanned != null) await discardGakujoPhotoPdf(scanned);
    }
  }

  Future<void> _handleLinuxPreviewAction(String message) {
    final revision = _navigationRevision;
    final account = _activeLoginAccount;
    return _linuxPreview.handle(
      message,
      server: _pdfPreviewServer,
      current: () => mounted && _canRunPageScripts &&
          revision == _navigationRevision && account == _activeLoginAccount,
      evaluate: (script) async => _stringFromJavaScriptResult(
        await _controller.runJavaScriptReturningResult(script),
      ),
    );
  }

  Future<void> _handlePdfReadingProgress(String message) async {
    if (!_canRunPageScripts || message.length > 256) return;
    final dynamic data;
    try {
      data = jsonDecode(message);
    } on FormatException {
      return;
    }
    if (data is! Map<String, dynamic>) return;
    final key = data['key'];
    if (key is! String || !RegExp(r'^[a-f0-9]{64}$').hasMatch(key)) return;
    final page = data['page'];
    if (page is int && page >= 1 && page <= GakujoPdfReadingProgress.maxPage) {
      try {
        await _pdfReadingProgress.save(key, page);
      } catch (_) {
        // Reading can continue if the application data cannot be saved.
      }
      return;
    }
    final request = data['request'];
    if (request is! int || request < 1 || request > 0x7fffffff) return;
    final revision = _navigationRevision;
    try {
      final saved = await _pdfReadingProgress.read(key);
      if (!mounted || !_canRunPageScripts || revision != _navigationRevision) {
        return;
      }
      await _controller.runJavaScript(
        'window.__MBG_PDF_READING_PROGRESS?.($request, ${saved ?? 'null'})',
      );
    } catch (_) {
      // The viewer can still open at the first page.
    }
  }
}
