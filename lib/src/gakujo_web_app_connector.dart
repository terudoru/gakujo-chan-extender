part of 'gakujo_web_app.dart';

extension _GakujoConnectorActions on _GakujoWebAppState {
  void _clearViewedReports() {
    _viewedReports = null;
    _reportWatchRevision++;
    _reportWatchNavigation = -1;
  }

  Future<void> _watchReportHeadings() async {
    if (!mounted || !_canRunPageScripts) return;
    final account = _activeLoginAccount;
    final enabled =
        account != null && !_hidesPersonalInfo && _loginIdentity.pageConfirmed;
    if (enabled) {
      if (_viewedReports?.account != account ||
          _viewedReports?.revision != _loginIdentity.revision) {
        _viewedReports = GakujoViewedReports(account, _loginIdentity.revision);
      }
      _reportWatchNavigation = _navigationRevision;
    }
    final revision = ++_reportWatchRevision;
    try {
      await _controller.runJavaScript(
        gakujoReportWatchJs({'revision': enabled ? revision : -1}),
      );
    } on Object {
      // The document may already have been replaced.
    }
  }

  Future<Map?> _readOpenReport() async {
    try {
      final value = await _controller
          .runJavaScriptReturningResult(gakujoReportInstructionsJs)
          .timeout(const Duration(seconds: 10));
      final candidate = jsonDecode(_stringFromJavaScriptResult(value));
      if (candidate is Map) return candidate;
    } on Object {
      // Do not log a page result or a URL on failure.
    }
    return null;
  }

  Future<void> _rememberViewedReport(Object? revision) async {
    final memory = _viewedReports;
    if (memory == null) return;
    bool valid() =>
        mounted &&
        !_hidesPersonalInfo &&
        _canRunPageScripts &&
        _loginIdentity.pageConfirmed &&
        identical(memory, _viewedReports) &&
        memory.account == _activeLoginAccount &&
        memory.revision == _loginIdentity.revision &&
        revision == _reportWatchRevision &&
        _navigationRevision == _reportWatchNavigation;
    if (!valid()) return;
    final candidate = await _readOpenReport();
    if (candidate != null && valid()) {
      memory.remember(candidate, DateTime.now());
    }
  }

  Future<bool> _disconnectDeviceShares({bool resetStorage = false}) async {
    final confirmed = await showGakujoDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialog) => GakujoDeviceDisconnectDialog(
        resetStorage: resetStorage,
        revoke: () {
          return GakujoConnector.revokeDeviceShares(
            current: () => mounted && dialog.mounted,
            operations: _connectorOperations,
          );
        },
      ),
    );
    return confirmed == true && mounted;
  }

  Future<void> _showGakujoConnector() async {
    final account = _activeLoginAccount;
    final revision = _loginIdentity.revision;
    if (_hidesPersonalInfo ||
        account == null ||
        !_loginIdentity.pageConfirmed) {
      final disconnect = await showGakujoDialog<bool>(
        context: context,
        builder: (dialog) => GakujoAlertDialog(
          title: const Text('コネクタ'),
          content: Text(
            _hidesPersonalInfo
                ? '個人情報の非表示を解除してから開いてください。'
                : '学情にログインすると、授業予定や課題、連絡を選んでコピーしたり、自分のサーバーで共有したりできます。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('この端末の共有を停止'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('閉じる'),
            ),
          ],
        ),
      );
      if (disconnect == true && mounted) await _disconnectDeviceShares();
      return;
    }
    bool current() =>
        mounted &&
        !_hidesPersonalInfo &&
        _loginIdentity.pageConfirmed &&
        _activeLoginAccount == account &&
        _loginIdentity.revision == revision;
    final connector = GakujoConnector(
      account: account,
      current: current,
      operations: _connectorOperations,
    );
    var unreadRequestStarted = false;
    var listedAttachments = false;
    final disconnect = await showGakujoDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialog) => ListenableBuilder(
        listenable: Listenable.merge([
          _notificationHistoryAccount,
          _linuxOverlayNavigation,
        ]),
        builder: (_, _) => current()
            ? GakujoConnectorDialog(
                connector: connector,
                onDisconnectDevice: () => Navigator.pop(dialog, true),
                loadReport: (agenda, prepare) =>
                    _loadPreviewDetail(connector, agenda, prepare),
                loadNotice: (agenda, prepare) =>
                    _loadPreviewDetail(connector, agenda, () {
                      final request = prepare();
                      if (request['listAttachments'] == true) {
                        listedAttachments = true;
                      }
                      if (request['openUnread'] == true) {
                        unreadRequestStarted = true;
                      }
                      return request;
                    }),
                capture: (classes, assignments, extras) =>
                    _captureAgenda(connector, classes, assignments, extras),
              )
            : GakujoAlertDialog(
                title: const Text('学情のログイン状態が変わりました'),
                content: unreadRequestStarted
                    ? const Text('開こうとした未読の連絡は、学情で既読になった可能性があります。')
                    : null,
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(dialog),
                    child: const Text('閉じる'),
                  ),
                ],
              ),
      ),
    );
    if (listedAttachments && mounted) {
      try {
        await _controller.runJavaScript('window.__mbgConnectorFiles?.clear()');
      } on Object {
        // Navigation discards the old document and its download handles.
      }
    }
    if (disconnect == true && mounted) await _disconnectDeviceShares();
  }

  Future<Map?> _readConnectorPage(
    Map<String, Object?> config,
    void Function() checkPage,
  ) async {
    final attempt = DateTime.now().microsecondsSinceEpoch.toString();
    final owner = jsonEncode(attempt);
    Future<Object?> evaluate(String script) => _controller
        .runJavaScriptReturningResult(script)
        .timeout(const Duration(seconds: 5));
    checkPage();
    final timer = Stopwatch()..start();
    try {
      var result = await evaluate(
        gakujoConnectorReadJs({...config, 'attempt': attempt}),
      );
      checkPage();
      final file = config['attachment'] != null;
      final listing =
          config['readMessages'] == true || config['unreadMessages'] == true;
      final timeout = Duration(
        seconds: listing ? 120 : (file || config['notice'] != null ? 45 : 15),
      );
      final messages = StringBuffer();
      final bytes = BytesBuilder(copy: false);
      while (true) {
        if (timer.elapsed >= timeout) return null;
        if (result == 'pending' || result == '"pending"') {
          await Future<void>.delayed(const Duration(milliseconds: 150));
        } else {
          final parsed = jsonDecode(_stringFromJavaScriptResult(result));
          if (parsed is! Map) return null;
          if (listing &&
              (messages.isNotEmpty || parsed.containsKey('messageChunk'))) {
            final last = parsed.containsKey('messageEnd');
            final part = parsed[last ? 'messageEnd' : 'messageChunk'];
            if (part is! String || part.isEmpty || part.length > 65536) {
              return null;
            }
            messages.write(part);
            if (last) return jsonDecode(messages.toString()) as Map?;
          } else {
            if (!file || parsed['tooLarge'] == true) return parsed;
            if (parsed['complete'] == true) return {'bytes': bytes.takeBytes()};
            final chunk = parsed['chunk'];
            if (chunk is! String || chunk.isEmpty || chunk.length > 131072) {
              return null;
            }
            final part = base64Decode(chunk);
            if (part.isEmpty ||
                bytes.length + part.length > AgendaDocument.limit) {
              return null;
            }
            bytes.add(part);
          }
        }
        checkPage();
        result = await evaluate(
          'window.__mbgConnectorRead?.take($owner) ?? null',
        );
        checkPage();
      }
    } on ConnectorException {
      rethrow;
    } on Object {
      return null;
    } finally {
      try {
        await evaluate('window.__mbgConnectorRead?.cancel($owner) ?? null');
      } on Object {
        // A navigation also cancels the request in the WebView.
      }
    }
  }

  Future<Map?> _loadPreviewDetail(
    GakujoConnector connector,
    GakujoAgenda agenda,
    Map<String, Object?> Function() prepare,
  ) async {
    void checkPage() {
      connector.check();
      agenda.checkCurrent();
    }

    checkPage();
    if (!_tryStartPageNavigationOperation()) {
      throw const ConnectorException('ほかの処理が終わってからお試しください。');
    }
    try {
      if (await _readPortalAuthState(stillValid: connector.current) !=
          GakujoPortalAuthState.authenticated) {
        throw const ConnectorException('学情のホームを開いてから再試行してください。');
      }
      checkPage();
      // Only consume a preview attempt after navigation and login checks pass.
      return await _readConnectorPage(prepare(), checkPage);
    } finally {
      await _finishPageNavigationOperation();
    }
  }

  Future<void> _readReportReferences(
    List<GakujoAssignment> reports,
    Map<GakujoAssignment, String> references,
    Map<GakujoAssignment, String> instructions,
    bool includePast,
    DateTime now,
    void Function() checkPage,
  ) async {
    final today = japanWallClock(now).toIso8601String().substring(0, 10);
    // Count the entire list, including past reports and rows without a
    // reference button. A reused title must never select another report.
    final counts = <(String, String), int>{};
    for (final report in reports) {
      if (report.kind != 'レポート') continue;
      final key = (report.courseCode, report.title);
      counts[key] = (counts[key] ?? 0) + 1;
    }
    for (final MapEntry(key: item, value: period) in references.entries) {
      if (instructions.containsKey(item) ||
          counts[(item.courseCode, item.title)] != 1 ||
          (!includePast &&
              item.dueInJapan
                      .toIso8601String()
                      .substring(0, 10)
                      .compareTo(today) <
                  0)) {
        continue;
      }
      final result = await _readConnectorPage({
        'code': item.courseCode,
        'title': item.title,
        'period': period,
      }, checkPage);
      checkPage();
      if (result?['stop'] == true) break;
      final content = result?['content'];
      if (result?['kind'] == 'レポート' &&
          result?['title'] == item.title &&
          result?['code'] == item.courseCode &&
          content is String &&
          content.length <= 10000) {
        instructions[item] = content;
      }
    }
  }

  Future<GakujoAgenda> _captureAgenda(
    GakujoConnector connector,
    bool classes,
    bool assignments,
    Set<AgendaExtra> extras,
  ) async {
    connector.check();
    if (!_tryStartPageNavigationOperation()) {
      throw const ConnectorException('ほかの処理が終わってからお試しください。');
    }
    try {
      final navigation = _navigationRevision;
      final document = _courseDocument;
      final readReportContent =
          assignments && extras.contains(AgendaExtra.reportContent);
      void checkPage() {
        connector.check();
        // WebView2 can reload the document without reporting a URL change.
        if (navigation != _navigationRevision || document != _courseDocument) {
          throw const ConnectorException('学情の画面が変わりました。内容を再取得してください。');
        }
      }

      if (await _readPortalAuthState(stillValid: connector.current) !=
          GakujoPortalAuthState.authenticated) {
        throw const ConnectorException('学情のホームを開いてから再試行してください。');
      }
      checkPage();
      final now = DateTime.now();
      Map? openReport;
      Map<GakujoAssignment, String>? instructions;
      if (readReportContent) {
        // Read the current document before calendar collection can navigate.
        openReport = await _readOpenReport();
        instructions = {};
        checkPage();
      }
      Map? unreadList;
      Map? readList;
      bool current() =>
          connector.current() &&
          navigation == _navigationRevision &&
          document == _courseDocument;
      AgendaRows? registrationList;
      List<List<Map<String, Object>>>? semesters;
      List<Map<String, Object>>? syllabi;
      AgendaRows? creditList;
      AgendaYear? annualCalendar;
      final includeRegistrations = extras.contains(AgendaExtra.registrations);
      final includeTeachers = extras.contains(AgendaExtra.teachers);
      final enrichClasses = classes &&
          (includeTeachers || extras.contains(AgendaExtra.classDetails));
      if (includeRegistrations || enrichClasses) {
        try {
          if (enrichClasses || extras.contains(AgendaExtra.registrationSchedule)) {
            final result = await readConnectorRegistrationSchedule(
              _controller,
              current,
            );
            registrationList = (rows: result.rows, complete: result.complete);
            semesters = result.semesters;
          } else {
            registrationList = await readConnectorRegistrations(
              _controller,
              current,
            );
          }
        } on Object {
          checkPage();
          if (enrichClasses) {
            throw const ConnectorException(
              '履修時間割を取得できません。再試行するか、授業の開講番号・時限、担当教員、履修登録状況を外してください。',
            );
          }
          throw const ConnectorException(
            '履修登録状況を取得できませんでした。再試行するか、履修登録状況を外してください。',
          );
        }
        checkPage();
        final summaries = extras.contains(AgendaExtra.syllabus);
        final urls = extras.contains(AgendaExtra.syllabusUrl);
        if (summaries || urls) {
          try {
            syllabi = await readConnectorSyllabi(
              registrationList.rows,
              summaries: summaries,
              urls: urls,
            );
          } on Object {
            checkPage();
            throw const ConnectorException(
              'シラバスを読み込めませんでした。要点とURLを外してお試しください。',
            );
          }
          checkPage();
        }
      }
      if (extras.contains(AgendaExtra.creditBalances)) {
        try {
          creditList = await readConnectorBalances(_controller, current);
        } on Object {
          checkPage();
          throw const ConnectorException(
            '区分別の修得単位数を取得できませんでした。入力中の作業を終え、学情のホームか「単位修得状況照会」を開いてから再試行してください。区分表や確認表がない場合は、この項目を外してください。',
          );
        }
        checkPage();
      }
      if (extras.contains(AgendaExtra.annualCalendar)) {
        annualCalendar = await AgendaYear.load(
          GakujoAcademicCalendar.academicYearFor(japanWallClock(now)),
          _academicCalendarResolver.fetchTermsForAcademicYear,
          current,
        );
        checkPage();
      }
      final noticeOptions = {
        if (extras.contains(AgendaExtra.documents)) 'listAttachments': true,
        for (final extra in [
          AgendaExtra.messageContent,
          AgendaExtra.messageDetails,
          AgendaExtra.messageSender,
        ])
          if (extras.contains(extra)) extra.name: true,
      };
      if (extras.contains(AgendaExtra.read)) {
        readList = await _readConnectorPage({
          'readMessages': true,
          ...noticeOptions,
        }, checkPage);
        checkPage();
        if (readList?['status'] != 'ok') {
          throw const ConnectorException(
            '既読連絡の一覧を取得できません。再試行するか、既読連絡を外してください。',
          );
        }
      }
      // The notification scanner also supports genre pages with read
      // notices. Use only the unread reader, even for headings alone.
      if (extras.contains(AgendaExtra.unread)) {
        unreadList = await _readConnectorPage({
          'unreadMessages': true,
          ...noticeOptions,
        }, checkPage);
        checkPage();
      }
      List<GakujoAssignment>? reports;
      final pendingReports = <GakujoAssignment, PendingReportTarget>{};
      if (assignments) {
        final references = <GakujoAssignment, String>{};
        final list = await _readAssignmentList(
          now,
          notificationAccount: connector.account,
          stillSameAccount: connector.current,
          instructions: instructions,
          references: instructions == null ? null : references,
          pendingReports: instructions != null && openReport == null
              ? pendingReports
              : null,
        );
        checkPage();
        if (list == null || !list.whole) {
          throw const ConnectorException('課題の一覧をすべて取得できません。再試行するか、課題を外してください。');
        }
        reports = list.assignments;
        if (instructions != null &&
            openReport == null &&
            references.isNotEmpty) {
          await _readReportReferences(
            reports,
            references,
            instructions,
            extras.contains(AgendaExtra.pastAssignments),
            now,
            checkPage,
          );
          checkPage();
        }
      }
      List<GakujoCalendarEvent>? events;
      GakujoCalendarTermRange? term;
      List<GakujoClassChange>? changes;
      String? termLabel;
      String? termName;
      if (classes) {
        await _exportCurrentScheduleToCalendar(
          importSettings: const GakujoCalendarImportSettings(),
          previewOnly: (items, label, range, updates, name) {
            events = items;
            termLabel = label;
            termName = name;
            term = range;
            changes = updates;
          },
        );
        connector.check();
        if (events == null) {
          throw const ConnectorException('授業予定を取得できません。再試行するか、授業を外してください。');
        }
      }
      // Calendar collection can navigate intentionally. From this point on
      // even a reload of the same URL invalidates the review and pending PUT.
      final capturedPage = _navigationRevision;
      final capturedDocument = _courseDocument;
      bool stillCurrent() =>
          connector.current() &&
          capturedPage == _navigationRevision &&
          capturedDocument == _courseDocument;
      if (enrichClasses) {
        try {
          events = await enrichConnectorClasses(
            events!,
            term!,
            registrationList!.rows,
            semesters!,
            teachers: includeTeachers,
            termName: termName,
            changes: changes,
          );
        } on Object {
          connector.check();
          throw const ConnectorException('授業と履修時間割を照合できません。授業の開講番号・時限と担当教員を外して再試行してください。');
        }
        connector.check();
        if (!stillCurrent()) {
          throw const ConnectorException('学情の画面が変わりました。内容を再取得してください。');
        }
      }
      return GakujoAgenda.capture(
        now: now,
        account: connector.account,
        events: events,
        termLabel: termLabel,
        termName: termName,
        reports: reports,
        openReport: openReport,
        inlineReports: instructions ?? const {},
        pendingReports: pendingReports,
        viewedReports: _viewedReports,
        loginRevision: _loginIdentity.revision,
        extras: extras,
        term: term,
        classChanges: changes,
        unreadList: unreadList,
        readList: readList,
        registrationList: includeRegistrations ? registrationList : null,
        semesters: extras.contains(AgendaExtra.registrationSchedule) ? semesters : null,
        syllabi: syllabi,
        creditList: creditList,
        annualCalendar: annualCalendar,
        current: stillCurrent,
      );
    } finally {
      await _finishPageNavigationOperation();
    }
  }
}
