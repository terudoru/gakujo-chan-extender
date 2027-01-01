part of 'gakujo_web_app.dart';

extension _GakujoWebAppMessageStars on _GakujoWebAppState {
  Future<void> _injectMessageStars() async {
    if (!_canRunPageScripts) return;
    try {
      final entries = await _activityStore.loadStarredMessages();
      if (!mounted || !_canRunPageScripts) return;
      await _controller.runJavaScript(
        gakujoPageScriptBuilders(
          _appSettings,
          starredIds: entries.map((entry) => entry.id),
        )['stars']!(),
      );
    } on Object catch (error, stackTrace) {
      developer.log(
        'Failed to inject message stars',
        name: 'MoreBetterGakujo',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  Future<void> _refreshMessageStars() async {
    if (!_canRunPageScripts) return;
    try {
      final entries = await _activityStore.loadStarredMessagesForBackup();
      if (!mounted || !_canRunPageScripts) return;
      await _controller.runJavaScript(
        GakujoMessageStarScript.buildRefresh(entries.map((entry) => entry.id)),
      );
    } on Object catch (error, stackTrace) {
      developer.log(
        'Failed to refresh message star buttons',
        name: 'MoreBetterGakujo',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  Future<void> _handleMessageStarMessage(String message) async {
    if (!_canRunPageScripts) return;
    try {
      final data = jsonDecode(message);
      if (data is Map && data['type'] == 'reportVisible') {
        await _rememberViewedReport(data['revision']);
        return;
      }
      if (data is Map && data['type'] == 'gakujoLoginSubmitted') {
        final loginId = data['loginId'];
        if (loginId is String) {
          final account = starSyncAccountHash(loginId);
          if (account != null) {
            _plannerStudentScopes[account] = plannerStudentScope(loginId.trim())!;
          }
          if (account != null) _submitLoginAccount(account);
        }
        return;
      }
    } on FormatException {
      // Other channel messages are parsed below.
    }

    if (handleReportDraftSavedMessage(message, _scheduleDraftSync)) return;
    String? action;
    try {
      final data = jsonDecode(message);
      if (data is! Map<String, dynamic>) return;
      action = data['action']?.toString();
      if (action != 'toggle' && action != 'detail') return;
      final entry = GakujoStarredMessage.fromJson({
        ...data,
        'starredAt': DateTime.now().toIso8601String(),
      });
      if (!entry.isValid) return;
      if (action == 'detail') {
        await _activityStore.refreshStarredMessage(entry);
      } else {
        final starred = await _activityStore.toggleStarredMessage(entry);
        _scheduleStarSync();
        if (mounted) {
          _showSnackBar(starred ? 'スターを付けました' : 'スターを外しました');
        }
        await _refreshMessageStars();
      }
    } on Object catch (error, stackTrace) {
      developer.log(
        'Failed to save message star',
        name: 'MoreBetterGakujo',
        error: error,
        stackTrace: stackTrace,
      );
      if (mounted && action == 'toggle') {
        _showSnackBar('スターを保存できません');
      }
    }
  }

  Future<void> _showStarredMessagesDialog({int? returnRevision}) async {
    Future<List<GakujoStarredMessage>?> readStars() => readGakujoSavedData(
      _activityStore.loadStarredMessagesForBackup,
      showSnackBar: _showSnackBar,
    );
    final loaded = await readStars();
    if (loaded == null || !mounted || _isStaleDialogReturn(returnRevision)) return;
    var entries = loaded;

    final returned = returnRevision != null;
    final searchController = TextEditingController();
    final searchIndex = GakujoMessageSearch();
    ModalRoute<void>? dialogRoute;
    var sort = GakujoStarredMessageSort.starredNewest;
    Future<void> Function()? refreshStarredMessages;
    var syncing = false;
    var syncedOnOpen = false;
    String? syncError;
    var needsGoogleLogin = false;
    var startedGoogleLogin = false;
    await showGakujoPhoneDialog<void>(
      context: context,
      builder: (dialogContext) {
        dialogRoute = ModalRoute.of(dialogContext);
        if (returned) _returnedDialogContext = dialogContext;
        return _historyDialogInput(
          returned: returned,
          child: StatefulBuilder(
            builder: (context, setDialogState) {
              refreshStarredMessages ??= () async {
                final updatedEntries = await readStars();
                if (updatedEntries == null || !dialogContext.mounted) return;
                setDialogState(() => entries = updatedEntries);
              };
              _refreshOpenStarredMessages = refreshStarredMessages;
              Future<void> syncStars([
                StarSyncTrigger trigger = StarSyncTrigger.manual,
              ]) async {
                if (syncing || !dialogContext.mounted) return;
                setDialogState(() {
                  syncing = true;
                  syncError = null;
                  needsGoogleLogin = false;
                });
                String? error;
                var expired = false;
                try {
                  final result = await _syncStarsNow(trigger);
                  error = starSyncIncompleteMessage(
                    _starSyncEngine.status.value, result,
                  );
                  expired = _starSyncEngine.status.value.status ==
                      StarSyncStatus.needsGoogleSignIn;
                } on Object catch (caught) {
                  error = starSyncErrorMessage(caught);
                  expired = starSyncNeedsSignIn(caught);
                }
                if (!dialogContext.mounted) return;
                setDialogState(() {
                  syncing = false;
                  syncError = error;
                  needsGoogleLogin = expired;
                });
              }

              Future<void> syncOnOpen() async {
                try {
                  await _ensureStarSyncLoaded();
                } on Object {
                  return;
                }
                if (_starSyncEngine.config != null) {
                  await syncStars(StarSyncTrigger.opened);
                }
              }

              if (!syncedOnOpen) {
                syncedOnOpen = true;
                WidgetsBinding.instance.addPostFrameCallback(
                  (_) => unawaited(syncOnOpen()),
                );
              }

              Future<void> logInAndSync() async {
                startedGoogleLogin = true;
                final loggedIn = await _logInToGoogle(sync: false);
                startedGoogleLogin = false;
                if (loggedIn && dialogContext.mounted) await syncStars();
              }

              final phone = isGakujoPhone(context);
              // Without sync set up there is nothing newer to fetch.
              final syncButton = ValueListenableBuilder(
                valueListenable: _starSyncEngine.status,
                builder: (_, status, _) => status.enabled
                    ? IconButton(
                        tooltip: '今すぐ同期',
                        style: IconButton.styleFrom(
                          fixedSize: const Size.square(48),
                          visualDensity: VisualDensity.standard,
                        ),
                        onPressed: syncing ? null : syncStars,
                        icon: syncing
                            ? const SizedBox.square(
                                dimension: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  semanticsLabel: '同期中',
                                ),
                              )
                            : const Icon(LucideIcons.refreshCw, size: 18),
                      )
                    : const SizedBox.shrink(),
              );
              Widget pullToSync(Widget child) => ValueListenableBuilder(
                valueListenable: _starSyncEngine.status,
                child: child,
                builder: (_, status, child) => RefreshIndicator(
                  onRefresh: syncStars,
                  notificationPredicate: (notification) =>
                      phone && status.enabled && notification.depth == 0,
                  child: child!,
                ),
              );
              final query = searchController.text;
              final visible = queryStarredMessages(
                entries, query, sort, search: searchIndex,
              );
              final size = MediaQuery.sizeOf(context);
              final searchHeight =
                  72 + (MediaQuery.textScalerOf(context).scale(16) - 16) * 2;
              final search = TextField(
                controller: searchController,
                decoration: InputDecoration(
                  labelText: phone ? '通知を検索' : '保存した通知を検索',
                  hintText: '表題・本文・差出人など',
                  prefixIcon: query.isEmpty
                      ? const Icon(LucideIcons.search, size: 18)
                      : null,
                  suffixIcon: query.isEmpty
                      ? null
                      : IconButton(
                          tooltip: '検索をクリア',
                          icon: const Icon(LucideIcons.x, size: 18),
                          onPressed: () => setDialogState(searchController.clear),
                        ),
                ),
                onChanged: (_) => setDialogState(() {}),
              );
              const sortItems = [
                DropdownMenuItem(
                  value: GakujoStarredMessageSort.starredNewest,
                  child: Text('スターを付けた順'),
                ),
                DropdownMenuItem(
                  value: GakujoStarredMessageSort.postedNewest,
                  child: Text('掲載日の新しい順'),
                ),
                DropdownMenuItem(
                  value: GakujoStarredMessageSort.postedOldest,
                  child: Text('掲載日の古い順'),
                ),
                DropdownMenuItem(
                  value: GakujoStarredMessageSort.title,
                  child: Text('表題順'),
                ),
              ];
              final sortControl =
                  GakujoDropdownButton<GakujoStarredMessageSort>(
                    value: sort,
                    items: sortItems,
                    onChanged: (value) {
                      if (value != null) {
                        setDialogState(() => sort = value);
                      }
                    },
                  );
              final emptyState = DialogEmptyState(
                icon: entries.isEmpty
                    ? gakujoLayoutItemIcon('messageStars')
                    : LucideIcons.search,
                message: entries.isEmpty ? 'スター付き通知なし' : '一致する通知はありません。',
              );
              return PhoneDialog(
                title: _historyDialogTitle(
                  phone ? 'スター付き通知' : 'スター付き連絡通知',
                  returned,
                ),
                appBarActions: phone
                    ? [
                        syncButton,
                        if (entries.isNotEmpty) SizedBox.square(
                          dimension: 48,
                          child: PopupMenuButton<GakujoStarredMessageSort>(
                            tooltip: '並べ替え',
                            icon: const Icon(LucideIcons.arrowDownUp),
                            style: IconButton.styleFrom(
                              fixedSize: const Size.square(48),
                              visualDensity: VisualDensity.standard,
                            ),
                            initialValue: sort,
                            onSelected: (value) =>
                                setDialogState(() => sort = value),
                            itemBuilder: (_) => [
                              for (final item in sortItems)
                                CheckedPopupMenuItem(
                                  value: item.value,
                                  checked: item.value == sort,
                                  child: item.child,
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                      ]
                    : null,
                appBarBottom: phone && entries.isNotEmpty
                    ? PreferredSize(
                        preferredSize: Size.fromHeight(searchHeight),
                        child: SizedBox(
                          height: searchHeight,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                            child: search,
                          ),
                        ),
                      )
                    : null,
                content: SizedBox(
                  width: 512,
                  height: visible.isEmpty ? null : size.height * .70,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!phone) ...[
                        if (entries.isNotEmpty) ...[
                          search,
                          const SizedBox(height: 12),
                        ],
                        Wrap(
                          spacing: 16,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (entries.isNotEmpty) ...[
                              Text('${visible.length} / ${entries.length} 件'),
                              sortControl,
                            ],
                            syncButton,
                          ],
                        ),
                      ],
                      if (!phone && entries.isNotEmpty) const Divider(),
                      if (syncError != null)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Text(
                            syncError!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                      if (needsGoogleLogin)
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: ValueListenableBuilder(
                              valueListenable: _googleLoginRunning,
                              builder: (_, running, _) => Wrap(
                                spacing: 8,
                                children: [
                                  FilledButton(
                                    onPressed: running || syncing
                                        ? null
                                        : logInAndSync,
                                    child: const Text('Google に再ログイン'),
                                  ),
                                  if (running &&
                                      (Platform.isWindows ||
                                          Platform.isMacOS ||
                                          Platform.isLinux))
                                    TextButton(
                                      onPressed: _cancelGoogleSignIn,
                                      child: const Text('キャンセル'),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      if (visible.isEmpty)
                        phone
                            ? Expanded(
                                child: pullToSync(
                                  CustomScrollView(
                                    physics:
                                        const AlwaysScrollableScrollPhysics(),
                                    slivers: [
                                      SliverFillRemaining(
                                        hasScrollBody: false,
                                        child: emptyState,
                                      ),
                                    ],
                                  ),
                                ),
                              )
                            : emptyState
                      else
                        Expanded(
                          child: pullToSync(ListView.separated(
                            key: ValueKey((query, sort)),
                            physics: phone
                                ? const AlwaysScrollableScrollPhysics()
                                : null,
                            itemCount: visible.length,
                            separatorBuilder: (_, _) =>
                                const Divider(height: 1),
                            itemBuilder: (context, index) {
                              final entry = visible[index];
                              return ListTile(
                                leading: Icon(
                                  LucideIcons.star,
                                  color: GakujoSurfaceTheme.of(context).kawaii
                                      ? Theme.of(context).colorScheme.tertiary
                                      : const Color(0xFFF5B700),
                                ),
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 8,
                                ),
                                title: Text(
                                  entry.title,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                subtitle: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      [entry.genre, entry.sender]
                                          .where((text) => text.isNotEmpty)
                                          .join('・'),
                                    ),
                                    if (entry.postedAt.isNotEmpty)
                                      Text(entry.postedAt),
                                    if (entry.body.isNotEmpty)
                                      Text(
                                        entry.body,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                  ],
                                ),
                                onTap: () {
                                  Navigator.of(dialogContext).pop();
                                  unawaited(_openStarredMessage(entry));
                                },
                                trailing: GakujoPopupMenuButton<String>(
                                  tooltip: '連絡通知の操作',
                                  icon: Icon(gakujoLayoutItemIcon('menu')),
                                  iconSize: 18,
                                  itemBuilder: (_) => [
                                    const PopupMenuItem(
                                      value: 'open',
                                      child: Text('学情で開く'),
                                    ),
                                    const PopupMenuItem(
                                      value: 'saved',
                                      child: Text('保存した内容'),
                                    ),
                                    PopupMenuItem(
                                      value: 'remove',
                                      child: Text(
                                        'スターを外す',
                                        style: TextStyle(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .error,
                                        ),
                                      ),
                                    ),
                                  ],
                                  onSelected: (action) async {
                                    if (action == 'remove') {
                                      try {
                                        await _activityStore
                                            .removeStarredMessage(entry.id);
                                        _scheduleStarSync();
                                        unawaited(_refreshMessageStars());
                                        if (!dialogContext.mounted) return;
                                        setDialogState(() {
                                          entries = entries
                                              .where((item) => item.id != entry.id)
                                              .toList();
                                        });
                                        _showSnackBar('スターを外しました');
                                      } on Object {
                                        if (mounted) {
                                          _showSnackBar('スターを外せませんでした');
                                        }
                                      }
                                      return;
                                    }
                                    Navigator.of(dialogContext).pop();
                                    if (action == 'saved') {
                                      await _showSavedMessage(entry);
                                    } else {
                                      await _openStarredMessage(entry);
                                    }
                                  },
                                ),
                              );
                            },
                          )),
                        ),
                    ],
                  ),
                ),
                actions: [
                  if (!phone)
                    TextButton(
                      onPressed: () => Navigator.of(dialogContext).pop(),
                      child: const Text('閉じる'),
                    ),
                ],
              );
            },
          ),
        );
      },
    );
    // A login left waiting would hold the Drive queue for its full timeout.
    if (startedGoogleLogin) _cancelGoogleSignIn();
    if (identical(_refreshOpenStarredMessages, refreshStarredMessages)) {
      _refreshOpenStarredMessages = null;
    }
    await gakujoWaitForDialogDismissal(dialogRoute);
    searchController.dispose();
  }

  Future<void> _showSavedMessage(GakujoStarredMessage entry) async {
    if (!mounted) return;
    await showGakujoDialog<void>(
      context: context,
      builder: (dialogContext) => GakujoAlertDialog(
        title: const Text('保存した連絡通知'),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: SelectableText(
              [
                entry.title,
                if (entry.genre.isNotEmpty) 'ジャンル: ${entry.genre}',
                if (entry.sender.isNotEmpty) '連絡通知元: ${entry.sender}',
                if (entry.period.isNotEmpty) '連絡通知期間: ${entry.period}',
                if (entry.postedAt.isNotEmpty) '掲載・送信日時: ${entry.postedAt}',
                'スターを付けた日時: ${entry.starredAt.toLocal()}',
                '',
                entry.body.isEmpty
                    ? '学情で詳細を開くと本文を4,000文字まで保存'
                    : entry.body,
              ].join('\n'),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('閉じる'),
          ),
        ],
      ),
    );
  }

  Future<void> _openStarredMessage(GakujoStarredMessage entry) async {
    _setPendingReturnDialog('starred');
    // Each selection starts its own expiry timer, even for the same message.
    final returnTimer = _pendingReturnDialogTimer;
    void clearReturnIfOwned() {
      if (identical(_pendingReturnDialogTimer, returnTimer)) {
        _setPendingReturnDialog(null);
      }
    }

    if (_calendarOperationGate.isRunning) {
      clearReturnIfOwned();
      _showSnackBar('カレンダー連携・再検出の完了を待ってください');
      return;
    }
    if (!_canRunPageScripts) {
      clearReturnIfOwned();
      _showSnackBar('学情へのログインが必要です');
      return;
    }
    _setPendingMessageUrl(null);
    final navigationRevision = ++_navigationRevision;
    final url = _currentPageUrl;
    final inFlight = _messageOpenProcessing;
    if (inFlight != null) {
      await inFlight.future;
    }
    if (url == null ||
        !_isCurrentPageCallback(url, navigationRevision) ||
        _calendarOperationGate.isRunning ||
        _messageOpenProcessing != null) {
      clearReturnIfOwned();
      return;
    }
    final processing = Completer<void>();
    _messageOpenProcessing = processing;
    var opened = false;
    try {
      final result = await _controller.runJavaScriptReturningResult(
        GakujoMessageStarScript.buildOpen(
          keijitype: entry.keijitype,
          genrecd: entry.genrecd,
          seqNo: entry.seqNo,
        ),
      );
      final decoded = jsonDecode(_stringFromJavaScriptResult(result));
      if (!_isCurrentPageCallback(url, navigationRevision)) return;
      if (decoded is! Map) throw const FormatException('Invalid open result');
      switch (decoded['status']) {
        case 'ok':
          await _loadAllowedPageUrl(decoded['url'].toString());
          opened = true;
          return;
        case 'gone':
          _showSnackBar('学情で見つからないため保存内容を表示');
          await _showSavedMessage(entry);
          return;
        case 'missing':
          _showSnackBar('学情へのログインが必要です');
          return;
        default:
          _showSnackBar('学情で通知を開けません');
      }
    } on Object catch (error, stackTrace) {
      developer.log(
        'Failed to open starred message',
        name: 'MoreBetterGakujo',
        error: error,
        stackTrace: stackTrace,
      );
      if (_isCurrentPageCallback(url, navigationRevision)) {
        _showSnackBar('学情で連絡通知を開けませんでした');
      }
    } finally {
      if (!opened) clearReturnIfOwned();
      _messageOpenProcessing = null;
      processing.complete();
    }
  }
}
