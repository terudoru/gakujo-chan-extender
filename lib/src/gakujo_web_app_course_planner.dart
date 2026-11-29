part of 'gakujo_web_app.dart';

enum _PlannerDestination { clipboard, registrationClipboard }

extension _CoursePlannerActions on _GakujoWebAppState {
  String? _confirmedPlannerStudentScope() {
    final account = _activeLoginAccount;
    if (!_loginIdentity.pageConfirmed || account == null) return null;
    return _plannerStudentScopeFor(account);
  }

  String? _plannerStudentScopeFor(String account) {
    final id = _appSettings.savedLoginId;
    return _plannerStudentScopes[account] ??
        (starSyncAccountHash(id) == account
            ? plannerStudentScope(id?.trim())
            : null);
  }

  void _retryPlannerSharing({bool restoreGoogle = false}) {
    if (_plannerShareLoaded && !_plannerShareEnabled) return;
    if (restoreGoogle) _plannerGoogleRetryEpoch = _plannerShareEpoch;
    _plannerShareRetry ??= Timer(const Duration(minutes: 5), () {
      final retryGoogle = _plannerGoogleRetryEpoch == _plannerShareEpoch;
      _plannerGoogleRetryEpoch = null;
      _plannerShareRetry = null;
      if (!_plannerShareLoaded) unawaited(_loadPlannerSharing());
      if (_starSyncGoogleAuth.currentEmail == null) {
        if (retryGoogle) unawaited(_restorePlannerGoogleSession());
      } else {
        unawaited(_autoSharePlannerResults());
      }
    });
  }

  Future<void> _loadPlannerSharing() async {
    if (_plannerShareLoaded) return;
    try {
      final value = await SecureStorageFactory.create().read(
        key: 'planner_drive_sharing_enabled',
      );
      if (!mounted || _plannerShareLoaded) return;
      _setPlannerSharingLoaded(value != 'false');
      unawaited(_autoSharePlannerResults());
    } on Object {
      developer.log('Planner sharing settings unavailable');
      if (mounted && !_plannerShareLoaded) _retryPlannerSharing();
    }
  }

  Future<void> _autoSharePlannerResults() async {
    if (!_plannerShareLoaded ||
        !_plannerShareEnabled ||
        _plannerShareDeleting ||
        !mounted ||
        !_loginIdentity.pageConfirmed ||
        _activeLoginAccount == null ||
        _starSyncGoogleAuth.currentEmail == null) {
      return;
    }
    if (_plannerShareBusy) {
      _plannerSharePending = true;
      return;
    }
    _plannerShareBusy = true;
    final account = _activeLoginAccount!;
    final student = _confirmedPlannerStudentScope();
    final revision = _loginIdentity.revision;
    final epoch = _plannerShareEpoch;
    final navigation = _navigationRevision;
    final starts = _plannerNavigationStarts;
    final session = StarSyncGoogleAuthSession(
      _starSyncGoogleAuth,
      email: _starSyncGoogleAuth.currentEmail,
    );
    bool allowed() =>
        mounted &&
        _plannerShareEnabled &&
        !_plannerShareDeleting &&
        epoch == _plannerShareEpoch &&
        revision == _loginIdentity.revision &&
        account == _activeLoginAccount &&
        _loginIdentity.pageConfirmed &&
        session.generation == _starSyncGoogleAuth.generation &&
        session.email == _starSyncGoogleAuth.currentEmail;
    bool captureAllowed() =>
        allowed() &&
        navigation == _navigationRevision &&
        starts == _plannerNavigationStarts;
    void checkCurrent() {
      session.checkCurrent();
      if (!allowed()) throw const GoogleDriveAccountChanged();
    }

    StarSyncGoogleDriveTransport? transport;
    var retryCapture = false;
    String? captureKey;
    try {
      final storage = SecureStorageFactory.create();
      final googleAccount = starSyncAccountHash(session.email);
      // Refresh the academic report once after upgrading to the scoped format.
      final version = student == null ? 'v3' : 'v5';
      final key = 'planner_drive_capture_${version}_${account}_$googleAccount';
      captureKey = key;
      final last = await storage.read(key: key);
      final now = DateTime.now().toUtc();
      final attempt = _plannerShareAttempts[key];
      retryCapture = plannerCaptureDue(last, now);
      final background =
          retryCapture &&
          (attempt == null ||
              now.difference(attempt) >= const Duration(minutes: 5));
      if (!captureAllowed()) return;
      if (background) _plannerShareAttempts[key] = now;
      final activeTransport = StarSyncGoogleDriveTransport(
        accessToken: session.accessToken,
        automatic: true,
        checkCurrent: checkCurrent,
      );
      transport = activeTransport;
      // Publish the account marker before a portal request can stall.
      var timetableShare = PlannerTimetableShare.complete;
      if (student != null && background) {
        timetableShare = await retryPlannerDriveConflict(() => shareDrivePlannerTimetable(
          transport: activeTransport,
          student: student,
          captured: const [],
          allowed: allowed,
          capturedAt: now,
        ));
        if (timetableShare == PlannerTimetableShare.cancelled) return;
      }
      final displayed = await captureCoursePlannerHandoffs(
        _controller,
        captureAllowed,
        background: false,
      );
      if (!captureAllowed()) return;
      final displayedAt = DateTime.now().toUtc();
      Object? displayedTimetable;
      if (student != null && displayed.any((entry) => entry.$1 == CoursePlannerImportKind.registration)) {
        try {
          displayedTimetable = await CoursePlannerSource(_controller, captureAllowed).captureTimetable();
        } on Object {
          // A timetable capture failure must not discard the registration report.
        }
      }
      var fetched = const <(CoursePlannerImportKind, String)>[];
      var fetchedTimetable = const <Object?>[];
      var complete = false;
      if (background) {
        try {
          (fetched, fetchedTimetable, complete) =
              await fetchCoursePlannerCapture(_controller, captureAllowed);
        } on Object {
          // The displayed inquiry is still available while the portal retries.
        }
      }
      final pageChanged = !captureAllowed();
      if (pageChanged) {
        // A verified snapshot can outlive its document, but never its login.
        if (!allowed() || student == null || (displayed.isEmpty && displayedTimetable == null)) return;
        fetched = const [];
        fetchedTimetable = const [];
        complete = false;
      }
      final timetable = {
        for (final term in [...fetchedTimetable, displayedTimetable])
          if (term is Map<String, dynamic>) (term['year'], term['semester']): term,
      }.values.toList();
      // Background registration combines multiple terms. The displayed page can
      // supply a missing kind without replacing the wider registration capture.
      final byKind = <CoursePlannerImportKind, String>{
        for (final (kind, token) in fetched) kind: token,
      };
      for (final (kind, token) in displayed) {
        final backgroundToken = byKind[kind];
        if (kind == CoursePlannerImportKind.grades && student != null && backgroundToken != null) {
          final combined = mergeCoursePlannerGrades(backgroundToken, token);
          if (combined != null) byKind[kind] = combined.token;
          complete &= combined?.pending == false;
          continue;
        }
        byKind[kind] = switch (kind) {
          CoursePlannerImportKind.profile =>
            reuseCoursePlannerEnrollmentFacts(token, backgroundToken),
          CoursePlannerImportKind.registration when backgroundToken != null =>
            mergeCoursePlannerRegistration(backgroundToken, token) ??
                backgroundToken,
          CoursePlannerImportKind.balances
              when backgroundToken != null && hasCoursePlannerSplitBalances(backgroundToken) =>
            backgroundToken,
          _ => token,
        };
      }
      final captured = [
        for (final kind in coursePlannerHandoffOrder)
          if (byKind[kind] case final token?) (kind, token),
      ];
      final capturedAt = pageChanged ? displayedAt : DateTime.now().toUtc();
      if (!allowed() || (captured.isEmpty && !background && timetable.isEmpty)) return;
      if (student != null && (timetable.isNotEmpty || !background)) {
        timetableShare = await retryPlannerDriveConflict(() => shareDrivePlannerTimetable(
          transport: activeTransport,
          student: student,
          captured: timetable,
          allowed: allowed,
          capturedAt: capturedAt,
        ));
        if (timetableShare == PlannerTimetableShare.cancelled) return;
      }
      final timetablePending = timetableShare != PlannerTimetableShare.complete;
      complete &= !timetablePending;
      Future<bool> shareReport({String? scope}) =>
          retryPlannerDriveConflict(() => shareDrivePlannerHandoffs(
            transport: activeTransport,
            captured: captured,
            allowed: allowed,
            capturedAt: capturedAt,
            preserveAcademicHistory: student != null,
            student: scope,
          ));
      final scoped = captured.isEmpty || student == null || await shareReport(scope: student);
      final legacy = captured.isEmpty ||
          pageChanged ||
          timetableShare == PlannerTimetableShare.unverified ||
          await shareReport();
      final success = scoped && legacy;
      if ((timetablePending || !success) && !retryCapture && allowed()) {
        await storage.delete(key: key);
        retryCapture = true;
      }
      if (success && background && allowed() && complete) {
        await storage.write(key: key, value: plannerTimestamp(capturedAt));
        retryCapture = false;
        _plannerShareRetry?.cancel();
        _plannerShareRetry = null;
      }
    } on Object catch (error) {
      retryCapture = error is! PlannerTimetableStudentMismatch;
      if (error is PlannerDriveConflict && captureKey != null && allowed()) {
        try {
          await SecureStorageFactory.create().delete(key: captureKey);
        } on Object {
          // A later inquiry can still retry the Drive update.
        }
      }
      developer.log(
        'Planner inquiry sharing skipped',
        name: 'MoreBetterGakujo',
      );
    } finally {
      transport?.close();
      if (retryCapture && allowed()) _retryPlannerSharing();
      _plannerShareBusy = false;
      if (_plannerSharePending) {
        _plannerSharePending = false;
        unawaited(_autoSharePlannerResults());
      }
    }
  }

  Future<void> _deleteSharedPlannerResults() async {
    if (_plannerShareDeleting) return;
    if (_starSyncGoogleAuth.currentEmail == null) {
      if (mounted) _showSnackBar('削除できませんでした。通信を確認してください');
      return;
    }
    final confirmed = await showGakujoDialog<bool>(
      context: context,
      builder: (dialog) => GakujoAlertDialog(
        title: const Text('履修手帖用のデータを削除'),
        content: const Text('この端末の履修手帖用キャッシュと、このアプリがGoogle DriveのappDataFolderに作成した照会結果・時間割の3ファイルを削除します。連携がオンの場合は次回の照会で再び共有します。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('キャンセル')),
          TextButton(style: gakujoDestructiveStyle(context), onPressed: () => Navigator.pop(dialog, true), child: const Text('削除')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    _plannerShareEpoch++;
    _plannerShareDeleting = true;
    _plannerSharePending = false;
    _plannerShareRetry?.cancel();
    _plannerShareRetry = null;
    StarSyncGoogleDriveTransport? transport;
    try {
      final session = StarSyncGoogleAuthSession(
        _starSyncGoogleAuth,
        email: _starSyncGoogleAuth.currentEmail,
      );
      transport = StarSyncGoogleDriveTransport(
        accessToken: session.accessToken,
        checkCurrent: session.checkCurrent,
      );
      final storage = SecureStorageFactory.create();
      await deleteDrivePlannerData(
        transport: transport,
        readCache: storage.readAll,
        deleteCache: (key) => storage.delete(key: key),
      );
      _plannerShareAttempts.clear();
      if (mounted) {
        _showSnackBar('共有データを削除しました。自動共有がオンなら次回の照会で共有します');
      }
    } on Object {
      developer.log(
        'Planner shared inquiry deletion failed',
        name: 'MoreBetterGakujo',
      );
      if (mounted) _showSnackBar('削除できませんでした。通信を確認してください');
    } finally {
      transport?.close();
      _plannerShareDeleting = false;
    }
  }

  Future<void> _openCoursePlanner(_PlannerDestination destination) async {
    if (_plannerOpening) return;
    _plannerOpening = true;
    try {
      final nav = _navigationRevision;
      final starts = _plannerNavigationStarts;
      final revision = _loginIdentity.revision;
      final account = _activeLoginAccount;
      bool currentPage() =>
          mounted &&
          nav == _navigationRevision &&
          starts == _plannerNavigationStarts;
      bool currentStudent() =>
          currentPage() &&
          _loginIdentity.pageConfirmed &&
          account != null &&
          _activeLoginAccount == account &&
          revision == _loginIdentity.revision;
      String? url;
      try {
        url = await _controller.currentUrl();
      } on Object {
        // Failure to read the portal URL cannot authorize a capture.
      }
      if (!mounted) return;
      if (!currentPage()) url = null;
      CoursePlannerSource? source;
      CoursePlannerImportKind? choice;
      if (!currentStudent() ||
          !AllowedWebOrigins.canLoad(url, debugAllowed: false)) {
        _showSnackBar(
          destination == _PlannerDestination.clipboard
              ? '学務にログインしてから、もう一度お試しください。'
              : '学務にログインし、成績・履修の照会画面を開いてください',
        );
        return;
      }
      if (destination == _PlannerDestination.clipboard) {
        var handoffs = await captureCoursePlannerHandoffs(
          _controller,
          currentStudent,
          displayedFallback: false,
        );
        if (!mounted) return;
        if (!currentStudent()) {
          _showSnackBar('学務の画面が変わりました。再試行してください');
          return;
        }
        if (handoffs.isNotEmpty) {
          handoffs = await supplementCoursePlannerHandoffs(
            _controller,
            currentStudent,
            handoffs,
          );
          if (!mounted) return;
          if (!currentStudent()) {
            _showSnackBar('学務の画面が変わりました。再試行してください');
            return;
          }
          if (handoffs.isNotEmpty) {
            await _copyCoursePlannerHandoffs(handoffs, currentStudent);
            return;
          }
        }
      }
      source = CoursePlannerSource(_controller, currentStudent);
      final kinds = await source.choices(includeProfile: true);
      if (!mounted) return;
      if (kinds.isEmpty || !currentStudent()) {
        _showSnackBar('「単位修得状況照会」または「履修登録・登録状況照会」で対象の表を表示してください。');
        return;
      }
      if (destination == _PlannerDestination.registrationClipboard) {
        if (!kinds.contains(CoursePlannerImportKind.registration)) {
          _showSnackBar('コピーできる履修登録状況が表示されていません。');
          return;
        }
        choice = CoursePlannerImportKind.registration;
      } else {
        choice = await showGakujoDialog<CoursePlannerImportKind>(
          context: context,
          builder: (dialog) => GakujoSimpleDialog(
            title: const Text('履修手帖に渡す内容'),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Text('表示中の表からコピーする項目を選んでください。'),
              ),
              for (final kind in kinds)
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(dialog, kind),
                  child: Text('${kind.label}をコピー'),
                ),
              SimpleDialogOption(
                onPressed: () => Navigator.pop(dialog),
                child: const Text('キャンセル'),
              ),
            ],
          ),
        );
      }
      if (choice == null || !mounted) return;
      if (!currentStudent()) {
        _showSnackBar('学務の画面が変わりました。照会画面で再試行してください');
        return;
      }
      await _copyCoursePlannerPacket(source, choice);
    } on Object {
      if (mounted) {
        _showSnackBar('照会結果をコピーできません');
      }
    } finally {
      _plannerOpening = false;
    }
  }

  Future<void> _copyCoursePlannerPacket(
    CoursePlannerSource source,
    CoursePlannerImportKind kind,
  ) async {
    final approved = await showGakujoDialog<bool>(
      context: context,
      builder: (dialog) => GakujoAlertDialog(
        title: Text('${kind.label}を履修手帖用にコピー'),
        content: const Text('成績などの個人情報です。履修手帖にだけ貼り付けてください'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('キャンセル'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('コピー'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    if (!source.stillCurrent()) {
      _showSnackBar('学務の画面が変わりました。照会画面で再試行してください');
      return;
    }
    final packet = await source.capture(kind);
    if (!mounted) return;
    final token = encodeCoursePlannerHandoff(packet, kind);
    if (token == null || !source.stillCurrent()) {
      _showSnackBar('照会結果を読み取れません。画面を確認してください');
      return;
    }
    await Clipboard.setData(ClipboardData(text: token));
    if (mounted) {
      _showCoursePlannerCopied(
        'コピー完了。履修手帖の設定 →「More Better Gakujo から貼り付け」',
      );
    }
  }

  Future<void> _copyCoursePlannerHandoffs(
    List<(CoursePlannerImportKind, String)> handoffs,
    bool Function() stillCurrent,
  ) async {
    final labels = handoffs.map((handoff) => handoff.$1.label).join('、');
    final approved = await showGakujoDialog<bool>(
      context: context,
      builder: (dialog) => GakujoAlertDialog(
        title: Text('$labelsを履修手帖用にコピー'),
        content: const Text('成績などの個人情報です。履修手帖にだけ貼り付けてください'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('キャンセル'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('コピー'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    if (!stillCurrent()) {
      _showSnackBar('学務の画面が変わりました。再試行してください');
      return;
    }
    await Clipboard.setData(
      ClipboardData(text: joinCoursePlannerHandoffs(handoffs)),
    );
    if (mounted) {
      _showCoursePlannerCopied(
        '${handoffs.length}件コピー完了。履修手帖の設定 →「More Better Gakujo から貼り付け」',
      );
    }
  }

  void _showCoursePlannerCopied(String message) {
    _showSnackBar(
      message,
      action: SnackBarAction(
        label: '履修手帖を開く',
        onPressed: () =>
            unawaited(_handleToolbarAction(_ToolbarAction.coursePlanner)),
      ),
    );
  }
}
