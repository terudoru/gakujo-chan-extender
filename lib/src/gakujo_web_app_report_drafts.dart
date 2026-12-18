part of 'gakujo_web_app.dart';

extension _GakujoWebAppReportDrafts on _GakujoWebAppState {
  Future<bool> _hasReportDraftPage() async {
    final url = await _controller.currentUrl();
    if (!mounted) return false;
    if (AllowedWebOrigins.canLoad(url, debugAllowed: _debugAllowed)) {
      return true;
    }
    _showSnackBar('学務情報システムのページを開いてから使ってください');
    return false;
  }

  Future<(List<Map<String, dynamic>>, bool)> _loadReportDrafts() async {
    await _ensureStarSyncLoaded();
    if (!await _starSyncEngine.prepareLocalDrafts()) {
      throw StateError('Draft clear is pending');
    }
    final result = await _controller.runJavaScriptReturningResult(
      GakujoReportDraftScript.buildList(),
    );
    final decoded = jsonDecode(_stringFromJavaScriptResult(result));
    if (decoded case {'partial': true, 'entries': final List entries}) {
      return (entries.cast<Map<String, dynamic>>(), true);
    }
    if (decoded is! List) {
      throw const FormatException('Invalid report draft list');
    }
    return (decoded.cast<Map<String, dynamic>>(), false);
  }

  Future<void> _showReportDraftsDialog(ModalRoute<void> settingsRoute) async {
    try {
      if (!await _hasReportDraftPage()) return;
      var (drafts, partial) = await _loadReportDrafts();
      var deleting = false;
      if (!mounted || !settingsRoute.isActive) return;
      await showGakujoDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (dialogContext, setDialogState) => GakujoAlertDialog(
            title: const Text('下書き'),
            content: SizedBox(
              width: 620,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('下書きは端末内に14日間保存'),
                  const SizedBox(height: 12),
                  if (partial && drafts.isNotEmpty)
                    const Text('一部の下書きを読み込めませんでした。'),
                  if (drafts.isEmpty)
                    DialogEmptyState(
                      icon: LucideIcons.filePenLine,
                      message: partial
                          ? '下書きの一覧を再度開いてください。'
                          : '保存済みの下書きはありません。',
                    )
                  else
                    Flexible(
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: drafts.length,
                        itemBuilder: (context, index) {
                          final draft = drafts[index];
                          final savedAt = DateTime.fromMillisecondsSinceEpoch(
                            (draft['savedAt'] as num).toInt(),
                          );
                          return ListTile(
                            title: Text(draft['heading'] as String),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(_formatDateTime(savedAt)),
                                Text(draft['preview'] as String),
                                Wrap(
                                  spacing: 8,
                                  children: [
                                    TextButton.icon(
                                      onPressed: () async {
                                        final text = draft['text'] as String;
                                        // Choice answers are stored as option
                                        // values, which make no sense pasted.
                                        if (text.trim().isEmpty) {
                                          _showSnackBar(
                                            'この下書きにはコピーできる文章がありません。'
                                            '選択した回答はページを開くと復元されます',
                                          );
                                          return;
                                        }
                                        try {
                                          await Clipboard.setData(
                                            ClipboardData(text: text),
                                          );
                                        } on Object {
                                          if (dialogContext.mounted) {
                                            _showSnackBar('下書きをコピーできませんでした');
                                          }
                                          return;
                                        }
                                        if (!dialogContext.mounted) return;
                                        _showSnackBar('下書きをコピーしました');
                                      },
                                      icon: const Icon(
                                        LucideIcons.copy,
                                        size: 18,
                                      ),
                                      label: const Text('コピー'),
                                    ),
                                    TextButton.icon(
                                      style: gakujoDestructiveStyle(context),
                                      onPressed: deleting ? null : () async {
                                        if (deleting || ModalRoute.of(dialogContext)?.isCurrent != true) {
                                          return;
                                        }
                                        final confirmed =
                                            await showGakujoDialog<bool>(
                                          context: dialogContext,
                                          builder: (confirmContext) =>
                                              GakujoAlertDialog(
                                            title: const Text('下書きの削除'),
                                            // Old drafts share a generic page
                                            // title, so show which one this is.
                                            content: Text(
                                              '${draft['heading']}\n'
                                              '${_formatDateTime(savedAt)} 保存\n'
                                              '${draft['preview']}',
                                            ),
                                            actions: [
                                              TextButton(
                                                onPressed: () => Navigator.of(
                                                  confirmContext,
                                                ).pop(false),
                                                child: const Text('キャンセル'),
                                              ),
                                              TextButton(
                                                style: gakujoDestructiveStyle(context),
                                                onPressed: () => Navigator.of(
                                                  confirmContext,
                                                ).pop(true),
                                                child: const Text('削除'),
                                              ),
                                            ],
                                          ),
                                        );
                                        if (confirmed != true ||
                                            !dialogContext.mounted ||
                                            ModalRoute.of(dialogContext)?.isCurrent != true) {
                                          return;
                                        }
                                        setDialogState(() => deleting = true);
                                        var removed = false;
                                        try {
                                          if (!await _hasReportDraftPage()) {
                                            return;
                                          }
                                          final result = await _controller
                                              .runJavaScriptReturningResult(
                                            GakujoReportDraftScript.buildDelete(
                                              draft['key'] as String,
                                              expectedSavedAt: draft['savedAt'] as num,
                                            ),
                                          );
                                          removed = _boolFromJavaScriptResult(result);
                                          if (removed) _scheduleDraftSync();
                                          if (!dialogContext.mounted) return;
                                          final refreshed =
                                              await _loadReportDrafts();
                                          if (!dialogContext.mounted) return;
                                          setDialogState(() {
                                            (drafts, partial) = refreshed;
                                          });
                                          if (!removed) {
                                            _showSnackBar(
                                              '下書きを削除できませんでした。最新の内容を確認してください',
                                            );
                                          }
                                        } on Object catch (error, stackTrace) {
                                          developer.log(
                                            removed
                                                ? 'Failed to refresh report drafts'
                                                : 'Failed to delete report draft',
                                            name: 'MoreBetterGakujo',
                                            error: error,
                                            stackTrace: stackTrace,
                                          );
                                          if (!dialogContext.mounted) return;
                                          if (removed) {
                                            partial = true;
                                            drafts = drafts.where((item) => item != draft).toList();
                                            _showSnackBar('下書きを削除しましたが、一覧を更新できませんでした');
                                          } else {
                                            _showSnackBar('下書きを削除できませんでした');
                                          }
                                        } finally {
                                          if (dialogContext.mounted) {
                                            setDialogState(() => deleting = false);
                                          }
                                        }
                                      },
                                      icon: const Icon(
                                        LucideIcons.trash2,
                                        size: 18,
                                      ),
                                      label: const Text('削除'),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('閉じる'),
              ),
            ],
          ),
        ),
      );
    } on Object catch (error, stackTrace) {
      developer.log('Failed to load report drafts',
          name: 'MoreBetterGakujo', error: error, stackTrace: stackTrace);
      if (mounted) _showSnackBar('下書きを読み込めませんでした');
    }
  }
}
