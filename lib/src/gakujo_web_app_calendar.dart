part of 'gakujo_web_app.dart';

const _gakujoNativeDownloadsChannel = MethodChannel(
  'net.yoshida.morebettergakujo/downloads',
);

@visibleForTesting
DateTime gakujoCalendarDateAfterDays(DateTime value, int days) {
  return DateTime(value.year, value.month, value.day + days);
}

@visibleForTesting
DateTime? parseManualCalendarDate(String raw) {
  return parseCalendarDate(GakujoDatedActivity.normalizeDateText(raw));
}

@visibleForTesting
String gakujoManualCalendarUidNamespace({
  required GakujoCalendarTermRange termRange,
}) {
  final academicYear = GakujoAcademicCalendar.academicYearFor(termRange.start);
  final termIdentity = _manualTermIdentityForRange(termRange);
  final termNumber = switch (termIdentity) {
    'first' => 1,
    'second' => 2,
    'third' => 3,
    _ => 4,
  };
  return 'niigata-$academicYear-第$termNumberターム';
}

/// A period typed in by hand carries no holidays, so "授業なしの日・授業振替日
/// を反映する" did nothing for it. Add the official no-class days and class
/// day swaps that fall inside the period, and the vacation days between
/// terms of an academic year the official calendar covers.
@visibleForTesting
GakujoCalendarTermRange gakujoManualTermRangeWithOfficialDays(
  GakujoCalendarTermRange range,
  Iterable<GakujoAcademicTerm> officialTerms,
) {
  DateTime day(DateTime value) => DateTime(value.year, value.month, value.day);
  bool inRange(DateTime value) =>
      !day(value).isBefore(day(range.start)) &&
      !day(value).isAfter(day(range.end));
  final coveredYears = {for (final term in officialTerms) term.academicYear};
  final noClassDates = <DateTime>{
    for (final date in range.noClassDates) day(date),
    for (final term in officialTerms)
      for (final date in term.noClassDates)
        if (inRange(date)) day(date),
    for (var date = day(range.start);
        !date.isAfter(day(range.end));
        date = DateTime(date.year, date.month, date.day + 1))
      if (coveredYears.contains(GakujoAcademicCalendar.academicYearFor(date)) &&
          !officialTerms.any((term) => term.contains(date)))
        date,
  };
  final swapsByDate = <DateTime, GakujoClassDaySwap>{
    for (final term in officialTerms)
      for (final swap in term.classDaySwaps)
        if (inRange(swap.date)) day(swap.date): swap,
    for (final swap in range.classDaySwaps) day(swap.date): swap,
  };
  return GakujoCalendarTermRange(
    start: range.start,
    end: range.end,
    sourceText: range.sourceText,
    noClassDates: noClassDates.toList()..sort(),
    classDaySwaps: swapsByDate.values.toList()
      ..sort((a, b) => a.date.compareTo(b.date)),
  );
}

@visibleForTesting
String gakujoLegacyManualIcsUidNamespace(GakujoCalendarTermRange termRange) {
  String stamp(DateTime value) {
    String twoDigits(int number) => number.toString().padLeft(2, '0');
    return '${value.year}${twoDigits(value.month)}${twoDigits(value.day)}';
  }

  return 'manual-${stamp(termRange.start)}-${stamp(termRange.end)}';
}

String _manualTermIdentityForRange(GakujoCalendarTermRange range) {
  final start =
      DateTime.utc(range.start.year, range.start.month, range.start.day);
  final end = DateTime.utc(range.end.year, range.end.month, range.end.day);
  final midpoint = start.add(Duration(days: end.difference(start).inDays ~/ 2));
  return switch (midpoint.month) {
    4 || 5 => 'first',
    6 || 7 || 8 || 9 => 'second',
    10 || 11 => 'third',
    _ => 'fourth',
  };
}

@visibleForTesting
bool isAllowedGakujoGoogleCalendarUrl(String rawUrl) {
  final uri = Uri.tryParse(rawUrl.trim());
  if (uri == null ||
      uri.scheme.toLowerCase() != 'https' ||
      uri.userInfo.isNotEmpty ||
      (uri.hasPort && uri.port != 443)) {
    return false;
  }
  final host = uri.host.toLowerCase();
  return host == 'calendar.google.com';
}

@visibleForTesting
Set<int> initialGakujoAmbiguousCourseTermSelections(
  GakujoCalendarCourse course,
) {
  final normalized = course.termHint
      .replaceAll('１', '1')
      .replaceAll('２', '2')
      .replaceAll('３', '3')
      .replaceAll('４', '4');
  return {
    for (final match in RegExp(r'第\s*([1-4])\s*ターム').allMatches(normalized))
      ?int.tryParse(match.group(1) ?? ''),
  };
}

@visibleForTesting
List<GakujoCalendarCourse> applyGakujoAmbiguousCourseTermSelections(
  List<GakujoCalendarCourse> courses,
  Map<String, Set<int>> selections,
) {
  return [
    for (final course in courses)
      if (!GakujoCalendarExport.hasAmbiguousTermCode(course))
        course
      else if ((selections[GakujoCalendarExport.courseIdentityKey(course)] ??
              const <int>{})
          case final selectedTerms when selectedTerms.isNotEmpty)
        course.copyWith(
          termHint: (selectedTerms.toList()..sort())
              .map((term) => '第$termターム')
              .join(' '),
        ),
  ];
}

@visibleForTesting
Future<String?> pickGakujoCalendarSavePath({
  required String fileName,
  String? initialDirectory,
}) async {
  const types = [
    XTypeGroup(
      label: 'iCalendar',
      extensions: ['ics'],
      mimeTypes: ['text/calendar'],
    ),
  ];
  if (defaultTargetPlatform == TargetPlatform.linux) {
    const channel = MethodChannel('net.yoshida.morebettergakujo/window');
    return channel.invokeMethod<String>('pickSaveFile', {
      'initialDirectory': initialDirectory,
      'suggestedName': fileName,
      'allowedTypeGroups': [
        for (final type in types)
          {
            'label': type.label,
            'extensions': type.extensions,
            'mimeTypes': type.mimeTypes,
          },
      ],
    });
  }
  return (await getSaveLocation(
    initialDirectory: initialDirectory,
    suggestedName: fileName,
    confirmButtonText: '保存',
    acceptedTypeGroups: types,
    canCreateDirectories: true,
  ))?.path;
}

@visibleForTesting
Future<File> saveGakujoCalendarFile(
  String? selected,
  String ics, {
  required Future<bool> Function(String path) confirmOverwrite,
}) async {
  final appendExtension = selected != null &&
      (defaultTargetPlatform == TargetPlatform.linux ||
          defaultTargetPlatform == TargetPlatform.windows) &&
      !selected.toLowerCase().endsWith('.ics');
  final path = appendExtension ? '$selected.ics' : selected;
  // The native picker only confirmed the exact path the user entered.
  if (path == null ||
      (appendExtension &&
          await FileSystemEntity.type(path, followLinks: false) !=
              FileSystemEntityType.notFound &&
          !await confirmOverwrite(path))) {
    throw PlatformException(code: 'cancelled', message: '保存をキャンセルしました');
  }
  final bytes = utf8.encode(ics);
  // The macOS sandbox grants access to the selected file only. Creating a
  // sibling for the atomic rename can require a separate directory grant.
  if (defaultTargetPlatform == TargetPlatform.macOS) {
    return File(path).writeAsBytes(bytes, flush: true);
  }
  await writeDownloadFileAtomically(path, Stream.value(bytes));
  return File(path);
}

@visibleForTesting
Future<GakujoDownloadResult> exportGakujoCalendarWithNativePicker({
  required String ics,
  required String fileName,
}) async {
  return exportGakujoFileWithNativePicker(
    bytes: Uint8List.fromList(utf8.encode(ics)),
    fileName: fileName,
    mimeType: 'text/calendar',
  );
}

@visibleForTesting
Future<GakujoDownloadResult> exportGakujoFileWithNativePicker({
  required Uint8List bytes,
  required String fileName,
  required String mimeType,
}) async {
  final raw =
      await _gakujoNativeDownloadsChannel.invokeMethod<Map<dynamic, dynamic>>(
    'exportDownloadedFile',
    {
      'bytes': bytes,
      'fileName': fileName,
      'mimeType': mimeType,
    },
  );
  return GakujoDownloadResult.fromMap(raw);
}

@visibleForTesting
String gakujoCalendarSourceMissingMessage(
  GakujoPortalAuthState authState, {
  required String fallback,
}) {
  return switch (authState) {
    GakujoPortalAuthState.login => '学情に再ログインして実行してください',
    GakujoPortalAuthState.twoFactor => '2段階認証を済ませてから実行してください',
    _ => fallback,
  };
}

String gakujoCalendarPermissionSettingsHint() {
  if (Platform.isMacOS) {
    return 'システム設定＞プライバシーとセキュリティ＞カレンダーで許可できます';
  }
  if (Platform.isIOS) {
    return '設定アプリ＞プライバシーとセキュリティ＞カレンダーで許可できます';
  }
  return '端末の設定＞アプリ＞More Better Gakujo＞権限で許可できます';
}

@visibleForTesting
bool isBroadGakujoScheduleExtraction(GakujoCalendarExtraction extraction) {
  final weekdayCount = extraction.courses
      .where((course) => course.weekday >= 1 && course.weekday <= 7)
      .map((course) => course.weekday)
      .toSet()
      .length;
  final codedCourseCount = extraction.courses
      .where((course) => course.courseCode.trim().isNotEmpty)
      .length;
  return weekdayCount >= 3 && codedCourseCount >= 4;
}

@visibleForTesting
bool isUsableGakujoScheduleExtraction(
  GakujoCalendarExtraction extraction, {
  required bool isOfficial,
}) {
  if (extraction.courses.isEmpty) {
    return false;
  }
  return isOfficial || isBroadGakujoScheduleExtraction(extraction);
}

int _gakujoScheduleCourseEvidenceScore(
  GakujoCalendarExtraction extraction,
) {
  return extraction.courses.length +
      (isBroadGakujoScheduleExtraction(extraction) ? 10000 : 0);
}

@visibleForTesting
GakujoCalendarExtraction mergeGakujoScheduleExtractionEvidence(
  GakujoCalendarExtraction current,
  GakujoCalendarExtraction candidate,
) {
  final candidateWins = _gakujoScheduleCourseEvidenceScore(candidate) >
      _gakujoScheduleCourseEvidenceScore(current);
  final winner = candidateWins ? candidate : current;
  final other = candidateWins ? current : candidate;
  return GakujoCalendarExtraction(
    courses: winner.courses,
    termRange: winner.termRange ?? other.termRange,
    locationCandidates: winner.locationCandidates,
  );
}

@visibleForTesting
Future<GakujoCalendarTermRange?> showGakujoCalendarTermRangeDialog({
  required BuildContext context,
  required String title,
  String? description,
  required String actionLabel,
  DateTime? initialDate,
}) async {
  return await showGakujoDialog<GakujoCalendarTermRange>(
    context: context,
    builder: (dialogContext) => _GakujoCalendarTermRangeDialog(
      title: title,
      description: description,
      actionLabel: actionLabel,
      initialDate: initialDate ?? DateTime.now(),
    ),
  );
}

class _GakujoCalendarTermRangeDialog extends StatefulWidget {
  const _GakujoCalendarTermRangeDialog({
    required this.title,
    required this.description,
    required this.actionLabel,
    required this.initialDate,
  });

  final String title;
  final String? description;
  final String actionLabel;
  final DateTime initialDate;

  @override
  State<_GakujoCalendarTermRangeDialog> createState() =>
      _GakujoCalendarTermRangeDialogState();
}

class _GakujoCalendarTermRangeDialogState
    extends State<_GakujoCalendarTermRangeDialog> {
  late final TextEditingController _startController;
  late final TextEditingController _endController;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    final date = widget.initialDate;
    _startController = TextEditingController(
      text: '${date.year}/${date.month.toString().padLeft(2, '0')}/01',
    );
    _endController = TextEditingController();
  }

  @override
  void dispose() {
    _startController.dispose();
    _endController.dispose();
    super.dispose();
  }

  void _submit() {
    final start = parseManualCalendarDate(_startController.text);
    final end = parseManualCalendarDate(_endController.text);
    if (start == null || end == null || end.isBefore(start)) {
      setState(() {
        _errorText = '終了日は開始日以降（YYYY/MM/DD）';
      });
      return;
    }
    Navigator.of(context).pop(
      GakujoCalendarTermRange(start: start, end: end),
    );
  }

  @override
  Widget build(BuildContext context) {
    return GakujoAlertDialog(
      title: Text(widget.title),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.description case final description?) ...[
            Text(description),
            const SizedBox(height: 12),
          ],
          TextField(
            controller: _startController,
            decoration: const InputDecoration(
              labelText: '開始日',
              hintText: '2026/06/11',
            ),
            keyboardType: TextInputType.datetime,
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _endController,
            decoration: const InputDecoration(
              labelText: '終了日',
              hintText: '2026/08/08',
            ),
            keyboardType: TextInputType.datetime,
            onSubmitted: (_) => _submit(),
          ),
          if (_errorText != null) ...[
            const SizedBox(height: 8),
            Text(
              _errorText!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('キャンセル'),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(widget.actionLabel),
        ),
      ],
    );
  }
}

/// loadUrl can complete before the WebView even reports navigationStarting.
/// Wait for the restored document before the connector binds its preview to it.
@visibleForTesting
Future<bool> restoreConnectorPage({
  required String url,
  required Future<String?> Function() waitForFinish,
  required Future<void> Function() load,
  required bool Function() isCurrent,
}) async {
  final finished = waitForFinish();
  await load();
  return await finished == url && isCurrent();
}

extension _GakujoWebAppCalendar on _GakujoWebAppState {
  Future<void> _exportCurrentScheduleToCalendar({
    GakujoCalendarImportSettings? importSettings,
    void Function(List<GakujoCalendarEvent>, String, GakujoCalendarTermRange,
        List<GakujoClassChange>?, String?)? previewOnly,
  }) async {
    void reportProblem(String message) {
      if (previewOnly != null) throw ConnectorException(message);
      _showSnackBar(message);
    }

    void cancelled() {
      if (previewOnly != null) {
        throw const ConnectorException('授業予定の取得をキャンセルしました。');
      }
    }

    if (!_canRunPageScripts) {
      reportProblem('スケジュールページを開いてください');
      return;
    }

    final rawSettings = importSettings ?? _appSettings.calendarImportSettings;
    final settings = _effectiveCalendarImportSettings(rawSettings);
    if (previewOnly == null &&
        settings.method == GakujoCalendarImportMethod.officialGoogle) {
      await _ensureSchedulePageForCalendarImport();
      await _openOfficialGoogleScheduleIntegration(
        showMissingMessage: true,
        successMessage: '学情のGoogleスケジュール連携を開きました',
      );
      return;
    }

    List<GakujoCalendarCourse>? fallbackCourses;
    GakujoCalendarTermRange? fallbackTermRange;
    String? fallbackUidNamespace;
    String? fallbackTermLabel;
    // The import drives the WebView through several Gakujo pages; bring the
    // student back to where they started unless it opened a page for them.
    String? returnUrl;
    var keepCurrentPage = false;
    var previewReady = false;

    try {
      returnUrl = await _currentActionableUrl();
      final preferredTerm = settings.termSource ==
              GakujoCalendarTermSource.officialAcademicCalendar
          ? await _resolveCalendarTerm(
              settings: settings,
              allowManualRange: false,
            )
          : null;
      final extraction = await _readCalendarScheduleForImport(
        preferredTermRange: preferredTerm?.termRange,
      );
      var extractedCourses = extraction.courses;
      var locationCandidates = extraction.locationCandidates;
      if (extractedCourses.isEmpty &&
          (preferredTerm != null || extraction.termRange != null)) {
        await _showCalendarSourceMissingMessage(
          '取り込める授業がありません。スケジュールページで再試行してください',
          report: reportProblem,
        );
        return;
      }
      if (extractedCourses.isEmpty &&
          preferredTerm == null &&
          extraction.termRange == null) {
        final authState = await _readPortalAuthState();
        if (authState == GakujoPortalAuthState.login ||
            authState == GakujoPortalAuthState.twoFactor) {
          reportProblem(
            gakujoCalendarSourceMissingMessage(
              authState,
              fallback:
                  '取り込める授業がありません。スケジュールページで再試行してください',
            ),
          );
          return;
        }
      }

      final resolvedTerm = preferredTerm ??
          await _resolveCalendarTerm(
            extraction: extraction,
            settings: settings,
            manualActionLabel: previewOnly == null ? '書き出し' : '内容を確認',
          );
      if (resolvedTerm == null) {
        cancelled();
        return;
      }
      if (preferredTerm == null && extraction.termRange == null) {
        // The page gave no period, so the export ran with Gakujo's default
        // window before the student typed one; read again for that period so
        // one-off meetings outside the default window are not lost.
        final rangedExtraction = await _readCalendarScheduleForImport(
          preferredTermRange: resolvedTerm.termRange,
        );
        if (rangedExtraction.courses.isEmpty) {
          await _showCalendarSourceMissingMessage(
            '授業を読み込めません。スケジュールページで再試行してください',
            report: reportProblem,
          );
          return;
        }
        extractedCourses = rangedExtraction.courses;
        locationCandidates = rangedExtraction.locationCandidates;
      }
      final termRange = resolvedTerm.termRange;
      final uidNamespace = resolvedTerm.uidNamespace;
      final icsUidNamespace = resolvedTerm.termName == null
          ? gakujoLegacyManualIcsUidNamespace(termRange)
          : uidNamespace;
      final termLabel = resolvedTerm.label;
      final coursesWithResolvedAmbiguousTerms =
          await _resolveAmbiguousCalendarCourseTerms(extractedCourses);
      if (coursesWithResolvedAmbiguousTerms == null) {
        cancelled();
        return;
      }
      var courses = GakujoCalendarExport.filterCoursesForTerm(
        courses: GakujoCalendarExport.applyClassDaySwaps(
          coursesWithResolvedAmbiguousTerms,
          resolvedTerm.knownClassDaySwaps,
          noClassDates: resolvedTerm.knownNoClassDates,
        ),
        termRange: termRange,
        termName: resolvedTerm.termName ?? '',
      );
      courses = GakujoCalendarExport.withPageLocations(
        courses,
        locationCandidates,
        termName: resolvedTerm.termName,
        termRange: termRange,
      );
      List<GakujoClassChange>? previewChanges;
      if (settings.applyClassChanges && courses.isNotEmpty) {
        final changes = await _readClassChanges(termRange);
        if (changes == null) {
          reportProblem(
            previewOnly != null
                ? '休講・補講の情報を取得できません。再試行するか、授業予定を外してください。'
                : '休講・補講を取得できず、更新を中止しました。再試行してください',
          );
          return;
        }
        if (previewOnly != null) previewChanges = [];
        courses = GakujoCalendarExport.applyClassChanges(
          courses,
          changes,
          termRange: termRange,
          onMatched: previewChanges?.add,
        );
      }
      if (courses.isEmpty) {
        reportProblem(
            '${resolvedTerm.termName ?? '選択した期間'}に追加できる授業が見つかりませんでした');
        return;
      }
      fallbackCourses = courses;
      fallbackTermRange = termRange;
      fallbackUidNamespace = icsUidNamespace;
      fallbackTermLabel = termLabel;
      final shouldUseDirect =
          settings.method == GakujoCalendarImportMethod.deviceCalendar ||
              (settings.method == GakujoCalendarImportMethod.automatic &&
                  _calendarService.supportsDirectSync);
      if (previewOnly != null ||
          (shouldUseDirect && _calendarService.supportsDirectSync)) {
        final events = GakujoCalendarEventBuilder.buildEvents(
          courses: courses,
          rangeStart: termRange.start,
          rangeEnd: termRange.end,
          noClassDates: termRange.noClassDates,
          classDaySwaps: termRange.classDaySwaps,
          uidNamespace: uidNamespace,
          termLabel: termLabel,
        );
        if (previewOnly != null) {
          final today = japanWallClock(DateTime.now());
          final next = resolvedTerm.termName != null &&
              termRange.start.isAfter(DateTime(today.year, today.month, today.day));
          previewOnly(events, next ? '次のターム（$termLabel）' : termLabel,
              termRange, previewChanges, resolvedTerm.termName);
          previewReady = true;
          return;
        }
        // The iOS and macOS bridges still refuse an empty replacement, so
        // only Android clears a range whose last class was cancelled.
        if (events.isEmpty && (Platform.isIOS || Platform.isMacOS)) {
          _showSnackBar(
            '${resolvedTerm.termName ?? '選択した期間'}に追加できる授業日がありませんでした',
          );
          return;
        }
        final result = await _calendarService.syncEvents(
          events: events,
          rangeStart: termRange.start,
          rangeEnd: termRange.end,
          calendarTitle: settings.effectiveCalendarTitle,
          uidNamespace: uidNamespace,
        );
        _showSnackBar(
          _calendarSyncMessage(
            result,
            resolvedTerm.termName,
          ),
        );
        return;
      }
      if (settings.method == GakujoCalendarImportMethod.icsFile ||
          settings.method == GakujoCalendarImportMethod.deviceCalendar) {
        await _writeCalendarFallbackFile(
          courses: courses,
          termRange: termRange,
          uidNamespace: icsUidNamespace,
          termLabel: termLabel,
          calendarName: settings.effectiveCalendarTitle,
          reason: settings.method == GakujoCalendarImportMethod.deviceCalendar
              ? 'この環境では端末のカレンダーへ直接追加できないため'
              : null,
        );
        return;
      }
      final openedOfficial = await _openOfficialGoogleScheduleIntegration(
        showMissingMessage: false,
        successMessage: '直接追加できないため学情のGoogle連携を開きました',
      );
      if (openedOfficial) {
        keepCurrentPage = true;
        return;
      }
      await _writeCalendarFallbackFile(
        courses: courses,
        termRange: termRange,
        uidNamespace: icsUidNamespace,
        termLabel: termLabel,
        calendarName: settings.effectiveCalendarTitle,
        reason: null,
      );
    } on PlatformException catch (error) {
      if (isCancelledDownloadError(error)) {
        cancelled();
        return;
      }
      if (previewOnly != null) {
        throw const ConnectorException('学情のスケジュールを読み込めません。ページを開き直してください。');
      }
      if (_calendarService.supportsDirectSync &&
          (error.code == 'calendar_permission_denied' ||
              error.code == 'calendar_sync_failed')) {
        developer.log(
          'Falling back to iCalendar file after direct calendar sync failed',
          name: 'MoreBetterGakujo',
          error: error,
        );
        final courses = fallbackCourses;
        final termRange = fallbackTermRange;
        final uidNamespace = fallbackUidNamespace;
        final termLabel = fallbackTermLabel;
        if (termRange == null ||
            courses == null ||
            courses.isEmpty ||
            uidNamespace == null ||
            termLabel == null) {
          _showSnackBar('端末のカレンダーに追加できませんでした: ${error.message ?? error.code}');
          return;
        }
        final reason = error.code == 'calendar_permission_denied'
            ? 'カレンダーへのアクセスが許可されていないため'
                '（${gakujoCalendarPermissionSettingsHint()}）'
            : '端末のカレンダーに追加できなかったため';
        // The fallback runs inside this catch block, so its own exceptions
        // (notably the user cancelling the save dialog) would otherwise escape
        // unhandled. Swallow cancellation and report only real failures.
        try {
          await _writeCalendarFallbackFile(
            courses: courses,
            termRange: termRange,
            uidNamespace: uidNamespace,
            termLabel: termLabel,
            calendarName: settings.effectiveCalendarTitle,
            reason: reason,
          );
        } on PlatformException catch (fallbackError) {
          if (!isCancelledDownloadError(fallbackError)) {
            _showSnackBar('カレンダー用ファイルを作成できませんでした: '
                '${fallbackError.message ?? fallbackError.code}');
          }
        } on Object catch (fallbackError, stackTrace) {
          developer.log(
            'Failed to write the calendar fallback file',
            name: 'MoreBetterGakujo',
            error: fallbackError,
            stackTrace: stackTrace,
          );
          _showSnackBar('カレンダー用ファイルを作成できませんでした: $fallbackError');
        }
        return;
      }
      developer.log(
        'Failed to export calendar file',
        name: 'MoreBetterGakujo',
        error: error,
      );
      _showSnackBar('カレンダー用ファイルを作成できませんでした: ${error.message ?? error.code}');
    } on ConnectorException {
      rethrow;
    } on TimeoutException {
      reportProblem('学情が応答しません。再試行してください');
    } on Object catch (error, stackTrace) {
      if (previewOnly != null) return;
      developer.log(
        'Failed to export calendar file',
        name: 'MoreBetterGakujo',
        error: error,
        stackTrace: stackTrace,
      );
      _showSnackBar('カレンダー用ファイルを作成できませんでした: $error');
    } finally {
      if (!keepCurrentPage) {
        await _returnAfterCalendarImport(returnUrl, previewReady: previewReady);
      }
    }
  }

  Future<void> _returnAfterCalendarImport(String? returnUrl, {
    required bool previewReady,
  }) async {
    if (!mounted ||
        returnUrl == null ||
        !AllowedWebOrigins.canRestoreLastPage(
          returnUrl,
          debugAllowed: _debugAllowed,
        )) {
      return;
    }
    try {
      final currentUrl = await _currentActionableUrl();
      if (!mounted ||
          currentUrl == returnUrl ||
          AllowedWebOrigins.isLoginOrTimeoutPage(currentUrl)) {
        return;
      }
      Future<void> restore() =>
          _loadAllowedPageUrl(returnUrl, ownsPageNavigationOperation: true);
      if (!previewReady) {
        await restore();
        return;
      }
      final restored = await restoreConnectorPage(
        url: returnUrl,
        waitForFinish: () => _waitForNextPageFinished(
          timeout: const Duration(seconds: 8),
        ),
        load: restore,
        isCurrent: () => mounted && _currentPageUrl == returnUrl &&
            _pendingPageFinishedNavigationRevision == null,
      );
      if (!restored) {
        throw const ConnectorException('元の画面に戻れませんでした。学情のホームから再試行してください。');
      }
    } on ConnectorException {
      rethrow;
    } on Object catch (error, stackTrace) {
      if (previewReady) {
        throw const ConnectorException('元の画面に戻れませんでした。学情のホームから再試行してください。');
      }
      developer.log(
        'Failed to return after calendar import',
        name: 'MoreBetterGakujo',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  /// Calendar import reads the logged-in schedule page. When the session has
  /// expired the portal shows its login form instead, and the generic "not
  /// found" message would send the student to the wrong fix.
  Future<void> _showCalendarSourceMissingMessage(
    String fallback, {
    void Function(String)? report,
  }) async {
    final authState = await _readPortalAuthState();
    (report ?? _showSnackBar)(
      gakujoCalendarSourceMissingMessage(authState, fallback: fallback),
    );
  }

  GakujoCalendarImportSettings _effectiveCalendarImportSettings(
    GakujoCalendarImportSettings settings,
  ) {
    if (!_calendarService.supportsDirectSync &&
        settings.method == GakujoCalendarImportMethod.deviceCalendar) {
      return settings.copyWith(method: GakujoCalendarImportMethod.icsFile);
    }
    if (_calendarService.supportsDirectSync &&
        settings.method == GakujoCalendarImportMethod.officialGoogle) {
      return settings.copyWith(
          method: GakujoCalendarImportMethod.deviceCalendar);
    }
    return settings;
  }

  List<GakujoCalendarImportMethod> _calendarImportMethodChoices() {
    if (!_calendarService.supportsDirectSync) {
      return GakujoCalendarImportMethod.values
          .where(
              (method) => method != GakujoCalendarImportMethod.deviceCalendar)
          .toList(growable: false);
    }
    return GakujoCalendarImportMethod.values
        .where((method) => method != GakujoCalendarImportMethod.officialGoogle)
        .toList(growable: false);
  }

  Future<_ResolvedCalendarTerm?> _resolveCalendarTerm({
    required GakujoCalendarImportSettings settings,
    GakujoCalendarExtraction? extraction,
    bool allowManualRange = true,
    String manualTitle = 'ターム期間を入力',
    String manualDescription = 'ターム期間を取得できません。授業期間を入力してください',
    String manualActionLabel = '書き出し',
  }) async {
    if (settings.termSource ==
        GakujoCalendarTermSource.officialAcademicCalendar) {
      final officialTerm = await _officialAcademicTermFor(
        japanWallClock(DateTime.now()),
        target: settings.termTarget,
      );
      if (officialTerm != null) {
        final termRange = _calendarTermRangeForOfficial(
          officialTerm,
          includeNoClassDates: settings.includeNoClassDates,
        );
        return _ResolvedCalendarTerm(
          termRange: termRange,
          uidNamespace:
              'niigata-${officialTerm.academicYear}-${officialTerm.name}',
          label: '${officialTerm.academicYear}年度 ${officialTerm.name}',
          termName: officialTerm.name,
          knownClassDaySwaps: officialTerm.classDaySwaps,
          knownNoClassDates: officialTerm.noClassDates,
        );
      }
    }

    final pageRange = extraction?.termRange;
    if (pageRange == null && !allowManualRange) {
      return null;
    }
    final termRange = pageRange ??
        await _askCalendarTermRange(
          title: manualTitle,
          description: manualDescription,
          actionLabel: manualActionLabel,
        );
    if (termRange == null) {
      return null;
    }
    final effectiveRange = settings.includeNoClassDates
        ? gakujoManualTermRangeWithOfficialDays(
            termRange,
            GakujoAcademicCalendar.officialTerms,
          )
        : GakujoCalendarTermRange(
            start: termRange.start,
            end: termRange.end,
            sourceText: termRange.sourceText,
          );
    return _ResolvedCalendarTerm(
      termRange: effectiveRange,
      uidNamespace: gakujoManualCalendarUidNamespace(
        termRange: termRange,
      ),
      label: _calendarRangeLabel(termRange),
      termName: null,
      knownClassDaySwaps: [
        ...termRange.classDaySwaps,
        for (final term in GakujoAcademicCalendar.officialTerms)
          ...term.classDaySwaps,
      ],
      knownNoClassDates: [
        for (final term in GakujoAcademicCalendar.officialTerms)
          ...term.noClassDates,
      ],
    );
  }

  GakujoCalendarTermRange _calendarTermRangeForOfficial(
    GakujoAcademicTerm officialTerm, {
    required bool includeNoClassDates,
  }) {
    return GakujoCalendarTermRange(
      start: officialTerm.start,
      end: officialTerm.end,
      sourceText:
          '${officialTerm.academicYear}年度 ${officialTerm.name} 公式授業暦 ${officialTerm.sourceUrl}',
      noClassDates: includeNoClassDates ? officialTerm.noClassDates : const [],
      classDaySwaps:
          includeNoClassDates ? officialTerm.classDaySwaps : const [],
    );
  }

  Future<List<GakujoCalendarCourse>?> _resolveAmbiguousCalendarCourseTerms(
    List<GakujoCalendarCourse> courses,
  ) async {
    final uniqueAmbiguous = <String, GakujoCalendarCourse>{};
    for (final course in courses) {
      if (GakujoCalendarExport.hasAmbiguousTermCode(course)) {
        uniqueAmbiguous.putIfAbsent(
          GakujoCalendarExport.courseIdentityKey(course),
          () => course,
        );
      }
    }
    if (uniqueAmbiguous.isEmpty) {
      return courses;
    }

    final selections = await _askAmbiguousCalendarCourseTerms(
      uniqueAmbiguous.values.toList(growable: false),
    );
    if (selections == null) {
      return null;
    }
    return applyGakujoAmbiguousCourseTermSelections(courses, selections);
  }

  Future<Map<String, Set<int>>?> _askAmbiguousCalendarCourseTerms(
    List<GakujoCalendarCourse> courses,
  ) {
    if (!mounted) {
      return Future<Map<String, Set<int>>?>.value(null);
    }
    final selections = <String, Set<int>>{
      for (final course in courses)
        GakujoCalendarExport.courseIdentityKey(course):
            initialGakujoAmbiguousCourseTermSelections(course),
    };
    return showGakujoDialog<Map<String, Set<int>>>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return GakujoAlertDialog(
              title: const Text('期間不明の授業を確認'),
              content: SizedBox(
                width: 560,
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        '開講番号の3桁目が0の授業はタームを選択',
                      ),
                      const SizedBox(height: 12),
                      for (final course in courses) ...[
                        _AmbiguousCalendarCourseTermSelector(
                          course: course,
                          selectedTerms:
                              selections[GakujoCalendarExport.courseIdentityKey(
                                    course,
                                  )] ??
                                  <int>{},
                          onChanged: (term, selected) {
                            final key =
                                GakujoCalendarExport.courseIdentityKey(course);
                            final next = {
                              ...(selections[key] ?? <int>{}),
                            };
                            if (selected) {
                              next.add(term);
                            } else {
                              next.remove(term);
                            }
                            selections[key] = next;
                            setDialogState(() {});
                          },
                        ),
                        const Divider(height: 20),
                      ],
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop({}),
                  child: const Text('すべてスキップ'),
                ),
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('キャンセル'),
                ),
                FilledButton(
                  onPressed: () => Navigator.of(dialogContext).pop(
                    selections.map(
                      (key, value) => MapEntry(key, Set<int>.of(value)),
                    ),
                  ),
                  child: const Text('適用'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _showScheduleIntegrationDialog() async {
    if (!_tryStartPageNavigationOperation()) {
      _showSnackBar('カレンダー連携を処理中です');
      return;
    }
    TextEditingController? controllerToDispose;
    ModalRoute<_ScheduleIntegrationDialogResult>? dialogRoute;
    try {
      final initialSettings = _effectiveCalendarImportSettings(
        _appSettings.calendarImportSettings,
      );
      final calendarTitleController = TextEditingController(
        text: initialSettings.effectiveCalendarTitle,
      );
      controllerToDispose = calendarTitleController;
      var selectedSettings = initialSettings;
      final result = await showGakujoDialog<_ScheduleIntegrationDialogResult>(
        context: context,
        builder: (dialogContext) {
          dialogRoute = ModalRoute.of<_ScheduleIntegrationDialogResult>(
            dialogContext,
          );
          return StatefulBuilder(
            builder: (context, setDialogState) {
              final usesOfficialGoogleAutomaticImport =
                  !_calendarService.supportsDirectSync &&
                      selectedSettings.method ==
                          GakujoCalendarImportMethod.automatic;

              GakujoCalendarImportSettings currentSettings() {
                return selectedSettings.copyWith(
                  calendarTitle: calendarTitleController.text,
                );
              }

              void popWith(_ScheduleIntegrationAction action) {
                if (calendarTitleController.text.trim() ==
                    GakujoCalendarImportSettings.validationCalendarTitle) {
                  ScaffoldMessenger.of(dialogContext).showSnackBar(
                    GakujoSnackBar(
                      content: Text('「More Better Gakujo 検証」は検証用の名前のため、カレンダー名に使えません'),
                    ),
                  );
                  return;
                }
                Navigator.of(dialogContext).pop(
                  _ScheduleIntegrationDialogResult(
                    action: action,
                    settings: currentSettings(),
                  ),
                );
              }

              return GakujoAlertDialog(
                title: const Text('Googleスケジュール連携'),
                content: SizedBox(
                  width: 400,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        GakujoDropdownButtonFormField<GakujoCalendarImportMethod>(
                          isExpanded: true,
                          initialValue: selectedSettings.method,
                          decoration: const InputDecoration(
                            labelText: '取り込み方法',
                          ),
                          items: [
                            for (final method in _calendarImportMethodChoices())
                              DropdownMenuItem(
                                value: method,
                                child: Text(
                                  method.label,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: (method) {
                            if (method == null) {
                              return;
                            }
                            selectedSettings = selectedSettings.copyWith(
                              method: method,
                            );
                            setDialogState(() {});
                          },
                        ),
                        const SizedBox(height: 16),
                        GakujoDropdownButtonFormField<GakujoCalendarTermSource>(
                          isExpanded: true,
                          initialValue: selectedSettings.termSource,
                          decoration: const InputDecoration(
                            labelText: 'ターム期間の決め方',
                          ),
                          items: [
                            for (final source in GakujoCalendarTermSource.values)
                              DropdownMenuItem(
                                value: source,
                                child: Text(
                                  source.label,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: usesOfficialGoogleAutomaticImport
                              ? null
                              : (source) {
                                  if (source == null) {
                                    return;
                                  }
                                  selectedSettings = selectedSettings.copyWith(
                                    termSource: source,
                                  );
                                  setDialogState(() {});
                                },
                        ),
                        if (selectedSettings.termSource ==
                            GakujoCalendarTermSource
                                .officialAcademicCalendar) ...[
                          const SizedBox(height: 16),
                          GakujoDropdownButtonFormField<GakujoCalendarTermTarget>(
                            isExpanded: true,
                            initialValue: selectedSettings.termTarget,
                            decoration: const InputDecoration(
                              labelText: '追加するターム',
                            ),
                            items: [
                              for (final target
                                  in GakujoCalendarTermTarget.values)
                                DropdownMenuItem(
                                  value: target,
                                  child: Text(
                                    target.label,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                            onChanged: usesOfficialGoogleAutomaticImport
                                ? null
                                : (target) {
                                    if (target == null) {
                                      return;
                                    }
                                    selectedSettings = selectedSettings.copyWith(
                                      termTarget: target,
                                    );
                                    setDialogState(() {});
                                  },
                          ),
                        ],
                        const SizedBox(height: 8),
                        SwitchListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: const Text('授業なしの日・授業振替日を反映する'),
                          value: selectedSettings.includeNoClassDates,
                          onChanged: usesOfficialGoogleAutomaticImport
                              ? null
                              : (value) {
                                  selectedSettings = selectedSettings.copyWith(
                                    includeNoClassDates: value,
                                  );
                                  setDialogState(() {});
                                },
                        ),
                        SwitchListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: const Text('休講・補講・教室変更を反映する'),
                          value: selectedSettings.applyClassChanges,
                          onChanged: usesOfficialGoogleAutomaticImport
                              ? null
                              : (value) {
                                  selectedSettings = selectedSettings.copyWith(
                                    applyClassChanges: value,
                                  );
                                  setDialogState(() {});
                                },
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          controller: calendarTitleController,
                          enabled: !usesOfficialGoogleAutomaticImport,
                          decoration: const InputDecoration(
                            labelText: '追加先カレンダー名',
                          ),
                          onChanged: (_) => setDialogState(() {}),
                        ),
                        // Rarely used; kept here so the buttons below stay on
                        // one row instead of taking half the dialog.
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          children: [
                            TextButton.icon(
                              onPressed: () =>
                                  popWith(_ScheduleIntegrationAction.validation),
                              icon: const Icon(LucideIcons.flaskConical),
                              label: const Text('検証'),
                            ),
                            if (_calendarService.supportsDirectSync)
                              TextButton.icon(
                                onPressed: () => popWith(
                                  _ScheduleIntegrationAction.deleteDeviceCalendar,
                                ),
                                icon: const Icon(LucideIcons.calendarX),
                                label: const Text('追加済みを削除'),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    child: const Text('閉じる'),
                  ),
                  FilledButton.icon(
                    onPressed: () =>
                        popWith(_ScheduleIntegrationAction.syncCalendar),
                    icon: const Icon(LucideIcons.calendarCheck),
                    label: const Text('適用'),
                  ),
                ],
              );
            },
          );
        },
      );
      if (result == null) {
        return;
      }
      if (!await _trySaveSettings(
        () => _saveCalendarImportSettings(result.settings),
      )) {
        return;
      }
      switch (result.action) {
        case _ScheduleIntegrationAction.syncCalendar:
          await _exportCurrentScheduleToCalendar(
            importSettings: result.settings,
          );
          return;
        case _ScheduleIntegrationAction.deleteDeviceCalendar:
          await _deleteAddedCalendarEvents(
            importSettings: result.settings,
          );
          return;
        case _ScheduleIntegrationAction.validation:
          await _showCalendarValidationDialog();
          return;
      }
    } finally {
      await dialogRoute?.completed;
      controllerToDispose?.dispose();
      await _finishPageNavigationOperation();
    }
  }

  Future<_OfficialGoogleScheduleIntegration>
      _runOfficialGoogleScheduleIntegrationScript({
    required bool activate,
  }) async {
    final result = await _controller.runJavaScriptReturningResult(
      GakujoCalendarExport.officialGoogleScheduleIntegrationScript(
        activate: activate,
      ),
    );
    return _OfficialGoogleScheduleIntegration.fromJson(
      _stringFromJavaScriptResult(result),
    );
  }

  Future<_OfficialGoogleScheduleIntegration>
      _runOfficialScheduleExportExecutionScript({
    required bool activate,
    GakujoCalendarTermRange? termRange,
  }) async {
    final result = await _controller.runJavaScriptReturningResult(
      GakujoCalendarExport.officialScheduleExportExecutionScript(
        activate: activate,
        startDate: termRange == null ? '' : _formatDate(termRange.start),
        endDate: termRange == null ? '' : _formatDate(termRange.end),
      ),
    );
    return _OfficialGoogleScheduleIntegration.fromJson(
      _stringFromJavaScriptResult(result),
    );
  }

  Future<_OfficialScheduleExportFetch> _runOfficialScheduleExportFetchScript({
    GakujoCalendarTermRange? termRange,
  }) async {
    final result = await _controller
        .runJavaScriptReturningResult(
          GakujoCalendarExport.officialScheduleExportFetchScript(
            startDate: termRange == null ? '' : _formatDate(termRange.start),
            endDate: termRange == null ? '' : _formatDate(termRange.end),
          ),
        )
        .timeout(const Duration(seconds: 90));
    return _OfficialScheduleExportFetch.fromJson(
      _stringFromJavaScriptResult(result),
    );
  }

  Future<bool> _openOfficialGoogleScheduleIntegration({
    required bool showMissingMessage,
    String? successMessage,
    bool showSuccessMessage = true,
    bool waitForNavigation = false,
  }) async {
    if (!_canRunPageScripts) {
      if (showMissingMessage) {
        _showSnackBar('スケジュールページを開いてください');
      }
      return false;
    }

    try {
      final pageFinished = waitForNavigation
          ? _waitForNextPageFinished(timeout: const Duration(seconds: 6))
          : Future<String?>.value(null);
      final integration = await _runOfficialGoogleScheduleIntegrationScript(
        activate: true,
      );
      developer.log(
        'Official Google schedule integration status=${integration.status}',
        name: 'MoreBetterGakujo',
      );
      if (integration.status == 'url' && integration.url.isNotEmpty) {
        final uri = Uri.tryParse(integration.url);
        if (uri == null) {
          if (showMissingMessage) {
            _showSnackBar('学情のGoogle連携のURLを開けませんでした');
          }
          return false;
        }
        if (isAllowedGakujoGoogleCalendarUrl(integration.url)) {
          final launched = await launchHostUrl(uri);
          if (waitForNavigation) {
            _nextPageFinishedCompleter = null;
          }
          if (!launched) {
            _showSnackBar('学情のGoogle連携を外部ブラウザで開けませんでした');
          }
          return launched;
        }
        if (AllowedWebOrigins.canNavigate(
          integration.url,
          debugAllowed: _debugAllowed,
        )) {
          await _controller.loadUrl(integration.url);
          if (waitForNavigation) {
            await pageFinished;
          }
          return true;
        }
        if (showMissingMessage) {
          _showSnackBar('学情のGoogle連携のURLは許可されていません');
        }
        if (waitForNavigation) {
          _nextPageFinishedCompleter = null;
        }
        return false;
      }
      if (integration.status == 'clicked') {
        if (waitForNavigation) {
          await pageFinished;
        }
        if (showSuccessMessage) {
          _showSnackBar(successMessage ?? '学情のGoogleスケジュール連携を開きました');
        }
        return true;
      }
      if (showMissingMessage) {
        await _showCalendarSourceMissingMessage(
          'Google連携が見つかりません。スケジュールタブで再試行してください',
        );
      }
      if (waitForNavigation) {
        _nextPageFinishedCompleter = null;
      }
      return false;
    } on Object catch (error, stackTrace) {
      developer.log(
        'Failed to open official Google schedule integration',
        name: 'MoreBetterGakujo',
        error: error,
        stackTrace: stackTrace,
      );
      if (showMissingMessage) {
        _showSnackBar('学情のGoogleスケジュール連携を開けませんでした: $error');
      }
      return false;
    }
  }

  String _calendarSyncMessage(
    GakujoCalendarSyncResult result,
    String? term,
  ) {
    final termText = term == null ? '' : ' ($term)';
    final removedText = result.removed > 0 ? '、古い予定${result.removed}件を更新' : '';
    return '${result.added}件の授業予定をカレンダーに追加$removedTextしました$termText';
  }

  Future<void> _deleteAddedCalendarEvents({
    GakujoCalendarImportSettings? importSettings,
  }) async {
    if (!_calendarService.supportsDirectSync) {
      _showSnackBar(
        '一括削除できません。予定はカレンダーアプリで削除してください',
      );
      return;
    }

    final settings = importSettings ?? _appSettings.calendarImportSettings;
    try {
      final resolvedTerm = await _resolveCalendarTerm(
        settings: settings,
        manualTitle: '削除するターム期間を入力',
        manualDescription: '削除対象にする期間を入力してください。',
        manualActionLabel: '次へ',
      );
      if (resolvedTerm == null) {
        return;
      }
      final termRange = resolvedTerm.termRange;

      final confirmed = await _confirmDeleteCalendarEvents(
        termRange: termRange,
        termName: resolvedTerm.termName,
        calendarTitle: settings.effectiveCalendarTitle,
      );
      if (confirmed != true) {
        return;
      }

      final result = await _calendarService.deleteAddedEvents(
        rangeStart: termRange.start,
        rangeEnd: termRange.end,
        calendarTitle: settings.effectiveCalendarTitle,
      );
      _showSnackBar(_calendarDeleteMessage(result, resolvedTerm.termName));
    } on PlatformException catch (error) {
      developer.log(
        'Failed to delete calendar events',
        name: 'MoreBetterGakujo',
        error: error,
      );
      _showSnackBar('カレンダー予定を削除できませんでした: ${error.message ?? error.code}');
    } on Object catch (error, stackTrace) {
      developer.log(
        'Failed to delete calendar events',
        name: 'MoreBetterGakujo',
        error: error,
        stackTrace: stackTrace,
      );
      _showSnackBar('カレンダー予定を削除できませんでした: $error');
    }
  }

  Future<bool?> _confirmDeleteCalendarEvents({
    required GakujoCalendarTermRange termRange,
    required String? termName,
    required String calendarTitle,
  }) {
    if (!mounted) {
      return Future<bool?>.value(false);
    }
    final termText = termName == null ? '' : ' ($termName)';
    return showGakujoDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return GakujoAlertDialog(
          title: const Text('カレンダー追加を取り消し'),
          content: Text(
            'More Better Gakujo が追加した授業予定だけを削除します。\n'
            '対象カレンダー: $calendarTitle\n'
            '対象期間: ${_formatDate(termRange.start)}〜${_formatDate(termRange.end)}$termText\n'
            '手動で作成した予定や他アプリの予定は削除しません。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('キャンセル'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('削除'),
            ),
          ],
        );
      },
    );
  }

  String _calendarDeleteMessage(
      GakujoCalendarDeleteResult result, String? term) {
    final termText = term == null ? '' : ' ($term)';
    if (result.removed == 0) {
      return '削除対象の授業予定はありませんでした$termText';
    }
    return '${result.removed}件の追加済み授業予定を削除しました$termText';
  }

  Future<void> _showCalendarValidationDialog() async {
    if (!mounted) {
      return;
    }
    final termRange = _calendarValidationTermRange();
    final events = _calendarValidationEvents(termRange);
    final action = await showGakujoDialog<_CalendarValidationAction>(
      context: context,
      builder: (dialogContext) {
        return GakujoAlertDialog(
          title: const Text('カレンダー連携を検証'),
          content: Text(
            '専用カレンダー「$_calendarValidationTitle」に検証用予定${events.length}件を追加します。\n'
            '対象期間: ${_formatDate(termRange.start)}〜${_formatDate(termRange.end)}\n'
            '通常の授業予定とは別のカレンダーで検証できます。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('キャンセル'),
            ),
            if (_calendarService.supportsDirectSync)
              TextButton(
                onPressed: () => Navigator.of(dialogContext)
                    .pop(_CalendarValidationAction.delete),
                child: const Text('検証予定を削除'),
              ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext)
                  .pop(_CalendarValidationAction.add),
              child: const Text('検証予定を追加'),
            ),
          ],
        );
      },
    );

    switch (action) {
      case _CalendarValidationAction.add:
        await _addCalendarValidationEvents(termRange);
        return;
      case _CalendarValidationAction.delete:
        await _deleteCalendarValidationEvents(termRange);
        return;
      case null:
        return;
    }
  }

  Future<void> _addCalendarValidationEvents(
    GakujoCalendarTermRange termRange,
  ) async {
    final courses = _calendarValidationCourses(termRange);
    final events = GakujoCalendarEventBuilder.buildEvents(
      courses: courses,
      rangeStart: termRange.start,
      rangeEnd: termRange.end,
      uidNamespace: _calendarValidationUidNamespace,
      termLabel: 'カレンダー連携検証',
    );
    if (_calendarService.supportsDirectSync) {
      try {
        final result = await _calendarService.syncEvents(
          events: events,
          rangeStart: termRange.start,
          rangeEnd: termRange.end,
          calendarTitle: _calendarValidationTitle,
          uidNamespace: _calendarValidationUidNamespace,
        );
        _showSnackBar(
          '検証用カレンダーに${result.added}件の予定を追加しました'
          '${result.removed > 0 ? '、古い検証予定${result.removed}件を更新しました' : ''}',
        );
        return;
      } on PlatformException catch (error) {
        developer.log(
          'Failed to validate direct calendar sync',
          name: 'MoreBetterGakujo',
          error: error,
        );
        _showSnackBar('検証用予定を追加できませんでした: ${error.message ?? error.code}');
        return;
      } on Object catch (error, stackTrace) {
        developer.log(
          'Failed to validate direct calendar sync',
          name: 'MoreBetterGakujo',
          error: error,
          stackTrace: stackTrace,
        );
        _showSnackBar('検証用予定を追加できませんでした: $error');
        return;
      }
    }

    try {
      await _writeCalendarFallbackFile(
        courses: courses,
        termRange: termRange,
        uidNamespace: _calendarValidationUidNamespace,
        termLabel: 'カレンダー連携検証',
        calendarName: _calendarValidationTitle,
        reason: 'この環境では端末のカレンダーと直接連携できないため検証用のiCalendarファイルとして',
        fileName: 'more-better-gakujo-calendar-validation.ics',
      );
    } on PlatformException catch (error) {
      if (isCancelledDownloadError(error)) {
        return;
      }
      _showSnackBar('検証用予定を書き出せませんでした: ${error.message ?? error.code}');
    } on Object catch (error, stackTrace) {
      developer.log(
        'Failed to export validation calendar file',
        name: 'MoreBetterGakujo',
        error: error,
        stackTrace: stackTrace,
      );
      _showSnackBar('検証用予定を書き出せませんでした: $error');
    }
  }

  Future<void> _deleteCalendarValidationEvents(
    GakujoCalendarTermRange termRange,
  ) async {
    if (!_calendarService.supportsDirectSync) {
      _showSnackBar(
        'この環境では端末のカレンダーから直接削除できません。取り込んだ検証用の予定はカレンダーアプリで削除してください',
      );
      return;
    }

    try {
      final now = DateTime.now().toLocal();
      final result = await _calendarService.deleteAddedEvents(
        rangeStart: gakujoCalendarDateAfterDays(now, -400),
        rangeEnd: gakujoCalendarDateAfterDays(now, 400),
        calendarTitle: _calendarValidationTitle,
      );
      if (result.removed == 0) {
        _showSnackBar('削除対象の検証予定はありませんでした');
        return;
      }
      _showSnackBar('検証用カレンダーから${result.removed}件の予定を削除しました');
    } on PlatformException catch (error) {
      developer.log(
        'Failed to delete validation calendar events',
        name: 'MoreBetterGakujo',
        error: error,
      );
      _showSnackBar('検証用予定を削除できませんでした: ${error.message ?? error.code}');
    } on Object catch (error, stackTrace) {
      developer.log(
        'Failed to delete validation calendar events',
        name: 'MoreBetterGakujo',
        error: error,
        stackTrace: stackTrace,
      );
      _showSnackBar('検証用予定を削除できませんでした: $error');
    }
  }

  GakujoCalendarTermRange _calendarValidationTermRange() {
    final now = DateTime.now().toLocal();
    final start = gakujoCalendarDateAfterDays(now, 1);
    return GakujoCalendarTermRange(
      start: start,
      end: gakujoCalendarDateAfterDays(start, 1),
      sourceText: 'More Better Gakujo カレンダー検証',
    );
  }

  List<GakujoCalendarCourse> _calendarValidationCourses(
    GakujoCalendarTermRange termRange,
  ) {
    final nextDay = gakujoCalendarDateAfterDays(termRange.start, 1);
    return [
      GakujoCalendarCourse(
        title: '[検証] 1限カレンダー連携',
        weekday: termRange.start.weekday,
        period: 1,
        location: '検証教室 A',
        teacher: 'More Better Gakujo',
      ),
      GakujoCalendarCourse(
        title: '[検証] 2限カレンダー連携',
        weekday: termRange.start.weekday,
        period: 2,
        location: '検証教室 B',
        teacher: 'More Better Gakujo',
      ),
      GakujoCalendarCourse(
        title: '[検証] 翌日3限カレンダー連携',
        weekday: nextDay.weekday,
        period: 3,
        location: '検証教室 C',
        teacher: 'More Better Gakujo',
      ),
    ];
  }

  List<GakujoCalendarEvent> _calendarValidationEvents(
    GakujoCalendarTermRange termRange,
  ) {
    return GakujoCalendarEventBuilder.buildEvents(
      courses: _calendarValidationCourses(termRange),
      rangeStart: termRange.start,
      rangeEnd: termRange.end,
      uidNamespace: _calendarValidationUidNamespace,
      termLabel: 'カレンダー連携検証',
    );
  }

  Future<void> _writeCalendarFallbackFile({
    required List<GakujoCalendarCourse> courses,
    required GakujoCalendarTermRange termRange,
    required String uidNamespace,
    required String termLabel,
    required String calendarName,
    required String? reason,
    String fileName = 'more-better-gakujo-classes.ics',
  }) async {
    final ics = GakujoCalendarExport.buildIcs(
      courses: courses,
      rangeStart: termRange.start,
      rangeEnd: termRange.end,
      noClassDates: termRange.noClassDates,
      classDaySwaps: termRange.classDaySwaps,
      uidNamespace: uidNamespace,
      termLabel: termLabel,
      calendarName: calendarName,
    );
    final prefix = reason == null ? '' : '$reason、';
    // file_selector cannot show a save dialog on iOS or Android, and a file in
    // the app's private documents folder cannot be opened by a calendar app,
    // so both platforms hand the bytes to the system document picker.
    if (Platform.isIOS || Platform.isAndroid) {
      final result = await exportGakujoCalendarWithNativePicker(
        ics: ics,
        fileName: fileName,
      );
      final location = result.location?.trim();
      final destination =
          location == null || location.isEmpty ? result.fileName : location;
      _showSnackBar(
        '$prefix${courses.length}件の授業を${_formatDate(termRange.start)}〜${_formatDate(termRange.end)}で書き出しました。カレンダーアプリで取り込んでください: $destination',
      );
      return;
    }
    final file = await _writeCalendarFile(ics, fileName: fileName);
    unawaited(_openSavedDownload(
      file.path,
      savedMessage: '$prefix${courses.length}件の授業を'
          '${_formatDate(termRange.start)}〜${_formatDate(termRange.end)}で'
          '書き出しました。保存先は ${file.path} です。',
    ));
  }

  Future<GakujoCalendarExtraction> _readCalendarScheduleFromPage() async {
    final result = await _controller.runJavaScriptReturningResult(
      GakujoCalendarExport.extractionScript(),
    );
    final raw = _stringFromJavaScriptResult(result);
    final extraction = GakujoCalendarExport.extractionFromJson(raw);
    developer.log(
      'Calendar page extraction courses=${extraction.courses.length} '
      'hasTermRange=${extraction.termRange != null}',
      name: 'MoreBetterGakujo',
    );
    return extraction;
  }

  /// Classes on the registration page, used only for their classrooms: the
  /// schedule export has none, and the schedule page shows only one month.
  Future<List<GakujoCalendarCourse>>
      _readRegistrationCoursesForLocations() async {
    try {
      final result = await _controller.runJavaScriptReturningResult(
        GakujoCalendarExport.registrationPageFetchScript(),
      ).timeout(const Duration(seconds: 60));
      final decoded = jsonDecode(_stringFromJavaScriptResult(result));
      final html = decoded is Map ? decoded['text']?.toString() ?? '' : '';
      return GakujoCalendarExport.coursesFromRegistrationPage(html);
    } on Object catch (error, stackTrace) {
      developer.log(
        'Failed to read the registration page for classrooms',
        name: 'MoreBetterGakujo',
        error: error,
        stackTrace: stackTrace,
      );
      return const [];
    }
  }

  Future<GakujoCalendarExtraction> _withClassroomCandidates(
    GakujoCalendarExtraction official,
    List<GakujoCalendarCourse> pageCourses,
  ) async {
    return GakujoCalendarExtraction(
      courses: official.courses,
      locationCandidates: [
        ...pageCourses,
        ...await _readRegistrationCoursesForLocations(),
      ],
      termRange: official.termRange,
    );
  }

  /// 休講・補講・教室変更 in [termRange], from the 休講補講 page.
  /// Returns null if any page could not be read.
  Future<List<GakujoClassChange>?> _readClassChanges(
    GakujoCalendarTermRange termRange,
  ) async {
    try {
      final result = await _controller.runJavaScriptReturningResult(
        GakujoCalendarExport.classChangesFetchScript(
          start: termRange.start,
          end: termRange.end,
        ),
        // One synchronous request per week; a stalled one must not hold the
        // calendar gate forever.
      ).timeout(const Duration(minutes: 3));
      return GakujoCalendarExport.classChangesFromJson(
        _stringFromJavaScriptResult(result),
      );
    } on Object catch (error, stackTrace) {
      developer.log(
        'Failed to read class changes',
        name: 'MoreBetterGakujo',
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  Future<GakujoCalendarExtraction> _readCalendarScheduleForImport({
    GakujoCalendarTermRange? preferredTermRange,
  }) async {
    var fallbackExtraction = await _readCalendarScheduleFromPage();

    final scheduleReady = await _ensureSchedulePageForCalendarImport(
      forceReload: true,
    );
    if (!scheduleReady) {
      final postLoadExtraction = await _waitForBetterScheduleExtraction(
        fallback: fallbackExtraction,
      );
      if (isUsableGakujoScheduleExtraction(
        postLoadExtraction,
        isOfficial: false,
      )) {
        return postLoadExtraction;
      }
      return const GakujoCalendarExtraction(courses: [], termRange: null);
    }

    await _activateScheduleMonthViewForCalendarImport();
    fallbackExtraction = await _readCalendarScheduleFromPage();

    final waitedExtraction = await _waitForScheduleCoursesOrOfficial(
      termRange: preferredTermRange ?? fallbackExtraction.termRange,
    );
    if (waitedExtraction != null && waitedExtraction.courses.isNotEmpty) {
      return waitedExtraction;
    }

    final officialExtraction = await _readOfficialGoogleScheduleAfterActivation(
      termRange: preferredTermRange ?? fallbackExtraction.termRange,
    );
    if (officialExtraction != null &&
        isUsableGakujoScheduleExtraction(
          officialExtraction,
          isOfficial: true,
        )) {
      return _withClassroomCandidates(
        officialExtraction,
        fallbackExtraction.courses,
      );
    }

    final timetableExtraction = await _readCourseTimetableForCalendarImport(
      preferredTermRange: preferredTermRange ?? fallbackExtraction.termRange,
    );
    if (isBroadGakujoScheduleExtraction(timetableExtraction)) {
      return timetableExtraction;
    }

    return isBroadGakujoScheduleExtraction(fallbackExtraction)
        ? fallbackExtraction
        : const GakujoCalendarExtraction(courses: [], termRange: null);
  }

  Future<void> _activateScheduleMonthViewForCalendarImport() async {
    if (!_canRunPageScripts) {
      return;
    }
    for (var attempt = 1; attempt <= 6; attempt += 1) {
      try {
        final result = await _controller.runJavaScriptReturningResult(
          GakujoCalendarExport.scheduleMonthViewActivationScript(),
        );
        final raw = _stringFromJavaScriptResult(result);
        if (raw.contains('"clicked"') || raw.contains('clicked')) {
          await Future<void>.delayed(const Duration(milliseconds: 1200));
          return;
        }
        if (raw.contains('"ready"') || raw.contains('ready')) {
          return;
        }
      } catch (error, stackTrace) {
        developer.log(
          'Failed activating schedule month view',
          name: 'MoreBetterGakujo',
          error: error,
          stackTrace: stackTrace,
        );
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
  }

  Future<GakujoCalendarExtraction> _waitForBetterScheduleExtraction({
    required GakujoCalendarExtraction fallback,
  }) async {
    var best = fallback;
    for (var attempt = 1; attempt <= 5; attempt += 1) {
      await Future<void>.delayed(const Duration(milliseconds: 600));
      final extraction = await _readCalendarScheduleFromPage();
      best = mergeGakujoScheduleExtractionEvidence(best, extraction);
      // A term range alone does not prove that the course list is complete.
      if (isBroadGakujoScheduleExtraction(best)) {
        break;
      }
    }
    return best;
  }

  Future<GakujoCalendarExtraction?> _waitForScheduleCoursesOrOfficial({
    GakujoCalendarTermRange? termRange,
  }) async {
    for (var attempt = 1; attempt <= 12; attempt += 1) {
      await Future<void>.delayed(const Duration(seconds: 1));

      final extraction = await _readCalendarScheduleFromPage();

      final integration = await _runOfficialGoogleScheduleIntegrationScript(
        activate: false,
      );
      if (integration.url.isNotEmpty ||
          integration.status == 'clickable' ||
          integration.status == 'clicked') {
        final officialExtraction =
            await _readOfficialGoogleScheduleAfterActivation(
          termRange: termRange ?? extraction.termRange,
        );
        if (officialExtraction != null &&
            isUsableGakujoScheduleExtraction(
              officialExtraction,
              isOfficial: true,
            )) {
          return _withClassroomCandidates(officialExtraction, extraction.courses);
        }
        final timetableExtraction = await _readCourseTimetableForCalendarImport(
          preferredTermRange: termRange ?? extraction.termRange,
        );
        if (isBroadGakujoScheduleExtraction(timetableExtraction)) {
          return timetableExtraction;
        }
        if (isBroadGakujoScheduleExtraction(extraction)) {
          return extraction;
        }
      }
      if (isUsableGakujoScheduleExtraction(
        extraction,
        isOfficial: false,
      )) {
        return extraction;
      }
    }
    return null;
  }

  Future<GakujoCalendarExtraction> _readCourseTimetableForCalendarImport({
    GakujoCalendarTermRange? preferredTermRange,
  }) async {
    if (!_canRunPageScripts) {
      return const GakujoCalendarExtraction(courses: [], termRange: null);
    }

    try {
      final pageFinished = _waitForNextPageFinished(
        timeout: const Duration(seconds: 8),
      );
      final jumped = await _quickJumpTo(
        '履修',
        ownsPageNavigationOperation: true,
      );
      if (!jumped) {
        _nextPageFinishedCompleter = null;
        return const GakujoCalendarExtraction(courses: [], termRange: null);
      }
      await pageFinished;
      await Future<void>.delayed(const Duration(milliseconds: 900));

      var best = const GakujoCalendarExtraction(courses: [], termRange: null);
      for (var attempt = 1; attempt <= 6; attempt += 1) {
        final extraction = await _readCalendarScheduleFromPage();
        best = mergeGakujoScheduleExtractionEvidence(best, extraction);
        if (isBroadGakujoScheduleExtraction(best)) {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 700));
      }

      if (best.courses.isEmpty) {
        return const GakujoCalendarExtraction(courses: [], termRange: null);
      }
      return GakujoCalendarExtraction(
        courses: best.courses,
        termRange: best.termRange ?? preferredTermRange,
      );
    } on Object catch (error, stackTrace) {
      _nextPageFinishedCompleter = null;
      developer.log(
        'Failed to read course timetable for calendar import',
        name: 'MoreBetterGakujo',
        error: error,
        stackTrace: stackTrace,
      );
      return const GakujoCalendarExtraction(courses: [], termRange: null);
    }
  }

  Future<GakujoCalendarExtraction?> _readOfficialGoogleScheduleAfterActivation({
    GakujoCalendarTermRange? termRange,
  }) async {
    if (!_canRunPageScripts) {
      return null;
    }

    try {
      final pageFinished = _waitForNextPageFinished(
        timeout: const Duration(seconds: 6),
      );
      final integration = await _runOfficialGoogleScheduleIntegrationScript(
        activate: true,
      );
      developer.log(
        'Official Google schedule import status=${integration.status}',
        name: 'MoreBetterGakujo',
      );
      if (integration.status == 'url' && integration.url.isNotEmpty) {
        final isGoogleCalendarUrl =
            isAllowedGakujoGoogleCalendarUrl(integration.url);
        // The integration script reports only the first template link, while
        // a schedule page carries one link per class. Use all of them.
        final courses = isGoogleCalendarUrl
            ? GakujoCalendarExport.officialGoogleCourses(
                pageCourses: (await _readCalendarScheduleFromPage()).courses,
                urls: [integration.url],
              )
            : const <GakujoCalendarCourse>[];
        developer.log(
          'Official Google schedule URL courses=${courses.length}',
          name: 'MoreBetterGakujo',
        );
        if (courses.isNotEmpty) {
          _nextPageFinishedCompleter = null;
          return GakujoCalendarExtraction(
            courses: courses,
            termRange: termRange,
          );
        }

        final uri = Uri.tryParse(integration.url);
        if (uri != null &&
            !isGoogleCalendarUrl &&
            AllowedWebOrigins.canNavigate(
              integration.url,
              debugAllowed: _debugAllowed,
            )) {
          await _controller.loadUrl(integration.url);
          await pageFinished;
          await Future<void>.delayed(const Duration(milliseconds: 700));
          final extraction = await _readCalendarScheduleFromPage();
          return GakujoCalendarExtraction(
            courses: extraction.courses,
            termRange: extraction.termRange ?? termRange,
          );
        }

        _nextPageFinishedCompleter = null;
        return null;
      }

      if (integration.status == 'clicked') {
        await pageFinished;
        await Future<void>.delayed(const Duration(milliseconds: 700));
        final currentUrl = await _controller.currentUrl();
        final extraction = await _readCalendarScheduleFromPage();
        final courses = GakujoCalendarExport.officialGoogleCourses(
          pageCourses: extraction.courses,
          urls: [?currentUrl],
        );
        if (courses.isNotEmpty) {
          return GakujoCalendarExtraction(
            courses: courses,
            termRange: termRange,
          );
        }
        final exportExtraction =
            await _readOfficialScheduleExportAfterExecution(
          termRange: termRange ?? extraction.termRange,
        );
        if (exportExtraction != null && exportExtraction.courses.isNotEmpty) {
          return exportExtraction;
        }
        return null;
      }

      _nextPageFinishedCompleter = null;
      return null;
    } on TimeoutException {
      _nextPageFinishedCompleter = null;
      rethrow;
    } on Object catch (error, stackTrace) {
      _nextPageFinishedCompleter = null;
      developer.log(
        'Failed to read official Google schedule integration',
        name: 'MoreBetterGakujo',
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  Future<GakujoCalendarExtraction?> _readOfficialScheduleExportAfterExecution({
    GakujoCalendarTermRange? termRange,
  }) async {
    if (!_canRunPageScripts) {
      return null;
    }

    final inspect = await _runOfficialScheduleExportExecutionScript(
      activate: false,
      termRange: termRange,
    );
    if (inspect.status != 'clickable') {
      return null;
    }

    final fetched = await _runOfficialScheduleExportFetchScript(
      termRange: termRange,
    );
    final fetchedCourses =
        GakujoCalendarExport.coursesFromOfficialScheduleExportText(
      fetched.text,
    );
    final fetchedGoogleCourses =
        GakujoCalendarExport.coursesFromOfficialGoogleCalendarUrls([
      fetched.text,
    ]);
    final fetchedUsableCourses =
        fetchedCourses.isNotEmpty ? fetchedCourses : fetchedGoogleCourses;
    if (fetchedUsableCourses.isNotEmpty) {
      return GakujoCalendarExtraction(
        courses: fetchedUsableCourses,
        termRange: termRange,
      );
    }

    final pageFinished = _waitForNextPageFinished(
      timeout: const Duration(seconds: 8),
    );
    final execution = await _runOfficialScheduleExportExecutionScript(
      activate: true,
      termRange: termRange,
    );
    if (execution.status != 'clicked') {
      _nextPageFinishedCompleter = null;
      return null;
    }

    await pageFinished;
    await Future<void>.delayed(const Duration(milliseconds: 900));
    final currentUrl = await _controller.currentUrl();
    final courses = GakujoCalendarExport.coursesFromOfficialGoogleCalendarUrls([
      ?currentUrl,
    ]);
    if (courses.isNotEmpty) {
      return GakujoCalendarExtraction(
        courses: courses,
        termRange: termRange,
      );
    }

    final extraction = await _readCalendarScheduleFromPage();
    final integration = await _runOfficialGoogleScheduleIntegrationScript(
      activate: false,
    );
    if (integration.url.isNotEmpty) {
      return _readOfficialGoogleScheduleAfterActivation(
        termRange: termRange ?? extraction.termRange,
      );
    }
    return null;
  }

  Future<bool> _ensureSchedulePageForCalendarImport({
    bool forceReload = false,
  }) async {
    final currentUrl =
        ((await _controller.currentUrl()) ?? _currentPageUrl ?? '')
            .toLowerCase();
    if (!forceReload && currentUrl.contains('tabid=sch')) {
      return true;
    }

    final pageFinished = _waitForNextPageFinished(
      timeout: const Duration(seconds: 8),
    );
    await _loadAllowedPageUrl(
      _schedulePortalUrl,
      ownsPageNavigationOperation: true,
    );
    final finishedUrl = await pageFinished;
    await Future<void>.delayed(const Duration(milliseconds: 700));
    final afterUrl = ((await _controller.currentUrl()) ?? _currentPageUrl ?? '')
        .toLowerCase();
    return afterUrl.contains('tabid=sch') ||
        (finishedUrl ?? '').toLowerCase().contains('tabid=sch');
  }

  Future<GakujoAcademicTerm?> _officialAcademicTermFor(
    DateTime date, {
    GakujoCalendarTermTarget target = GakujoCalendarTermTarget.current,
  }) async {
    Future<List<GakujoAcademicTerm>> termsFor(int academicYear) async {
      try {
        final fetched = await _academicCalendarResolver
            .fetchTermsForAcademicYear(academicYear);
        if (fetched.isNotEmpty) {
          return fetched;
        }
      } on Object catch (error, stackTrace) {
        developer.log(
          'Failed to fetch official academic calendar PDF',
          name: 'MoreBetterGakujo',
          error: error,
          stackTrace: stackTrace,
        );
      }
      return GakujoAcademicCalendar.officialTerms
          .where((term) => term.academicYear == academicYear)
          .toList(growable: false);
    }

    final academicYear = GakujoAcademicCalendar.academicYearFor(date);
    final terms = await termsFor(academicYear);
    final planningYear =
        GakujoAcademicCalendar.planningAcademicYearFor(date, terms);
    final picked = GakujoAcademicCalendar.selectTerm(
      date,
      planningYear == academicYear
          ? terms
          : [...terms, ...await termsFor(planningYear)],
      termName: target.termName,
    );
    return picked == null
        ? null
        : GakujoAcademicCalendar.mergeWithBuiltInDetails(picked);
  }

  Future<GakujoCalendarTermRange?> _askCalendarTermRange({
    String title = 'ターム期間を入力',
    String description = 'ターム期間を取得できません。授業期間を入力してください',
    String actionLabel = '書き出し',
  }) async {
    if (!mounted) {
      return null;
    }
    return showGakujoCalendarTermRangeDialog(
      context: context,
      title: title,
      description: description,
      actionLabel: actionLabel,
    );
  }

  Future<File> _writeCalendarFile(
    String ics, {
    String fileName = 'more-better-gakujo-classes.ics',
  }) async {
    final String? path;
    try {
      path = await pickGakujoCalendarSavePath(
        initialDirectory: await _defaultExportDirectoryPath(),
        fileName: fileName,
      );
    } on MissingPluginException {
      return _writeCalendarFileToDocuments(fileName: fileName, ics: ics);
    } on UnimplementedError {
      return _writeCalendarFileToDocuments(fileName: fileName, ics: ics);
    }
    return saveGakujoCalendarFile(
      path,
      ics,
      confirmOverwrite: (target) async {
        if (!mounted) return false;
        return await showGakujoDialog<bool>(
          context: context,
          builder: (dialogContext) => GakujoAlertDialog(
            title: const Text('カレンダーファイルを上書きしますか？'),
            content: Text('同じ名前のファイルが既にあります。\n$target'),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('キャンセル'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('上書き'),
              ),
            ],
          ),
        ) ?? false;
      },
    );
  }

  Future<File> _writeCalendarFileToDocuments({
    required String fileName,
    required String ics,
  }) async {
    final documents = await getApplicationDocumentsDirectory();
    final directory =
        Directory(p.join(documents.path, 'MoreBetterGakujoCalendar'));
    await directory.create(recursive: true);
    final file = File(p.join(directory.path, fileName));
    await writeDownloadFileAtomically(file.path, Stream.value(utf8.encode(ics)));
    return file;
  }

  Future<String?> _defaultExportDirectoryPath() async {
    try {
      return (await getApplicationDocumentsDirectory()).path;
    } on Object {
      return null;
    }
  }

  String _formatDate(DateTime value) {
    String two(int number) => number.toString().padLeft(2, '0');
    return '${value.year}/${two(value.month)}/${two(value.day)}';
  }

  String _calendarRangeLabel(GakujoCalendarTermRange termRange) {
    return '${_formatDate(termRange.start)}〜${_formatDate(termRange.end)}';
  }
}
