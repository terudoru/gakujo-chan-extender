import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'gakujo_academic_calendar.dart';
import 'gakujo_assignment.dart';
import 'gakujo_calendar_export.dart';
import 'gakujo_calendar_service.dart';
import 'keyring_lock_gate_storage.dart';
import 'secure_storage_factory.dart';
import 'secure_storage_transaction.dart';
import 'star_sync/star_sync_transport.dart';

part 'gakujo_connector_academics.dart';
part 'gakujo_connector_connections.dart';
part 'gakujo_connector_google.dart';

class ConnectorException implements Exception {
  const ConnectorException(this.message);
  final String message;
}

class ConnectorInviteFormatException extends ConnectorException {
  const ConnectorInviteFormatException()
    : super('半角の数字と英小文字 a〜f で32文字入力してください。');
}

enum AgendaExtra {
  classDetails('授業の開講番号・時限'),
  teachers('担当教員'),
  calendar('休講・補講・教室変更と学年暦'),
  assignmentDetails('課題の開講番号・開始日時'),
  pastAssignments('昨日までに締め切った課題'),
  reportContent('課題本文'),
  unread('未読連絡の見出し'),
  read('既読連絡の見出し'),
  messageDetails('連絡のジャンル・科目・掲示期間'),
  messageSender('連絡の発信元'),
  messageContent('連絡本文と添付件数'),
  term('ターム名と期間'),
  registrations('履修登録状況'),
  registrationSchedule('履修の学期・曜日・時限'),
  syllabus('シラバスの要点'),
  syllabusUrl('公式シラバスのURL'),
  creditBalances('区分別の修得単位数'),
  annualCalendar('年間学年暦'),
  documents('添付ファイル・授業資料のテキスト');

  const AgendaExtra(this.label);
  final String label;
}

typedef _ReportKey = (String, String, DateTime?, DateTime?);
typedef _ViewedReport = ({String content, DateTime viewedAt});

_ReportKey? _reportKey(GakujoAssignment item) =>
    item.kind != 'レポート' || item.courseCode.isEmpty
    ? null
    : (item.courseCode, item.title, item.opensAt, item.dueAt);

/// Only keep the teacher's instructions. Never store the page, channel
/// message, forms, or a link that might carry a session key.
class GakujoViewedReports {
  GakujoViewedReports(this.account, this.revision);
  final String account;
  final int revision;
  final _entries = <_ReportKey, _ViewedReport>{};

  void remember(Map page, DateTime now) {
    final item = _readReport(page, now);
    if (item == null) return;
    _entries.removeWhere(
      (k, _) =>
          k == item.key ||
          (k.$1 == item.key.$1 &&
              k.$2 == item.key.$2 &&
              (k.$4 == null || item.key.$4 == null)),
    );
    _entries[item.key] = (content: item.content, viewedAt: now);
  }

  static ({_ReportKey key, String content})? _readReport(
    Map data,
    DateTime now,
  ) {
    if (data['kind'] != 'レポート' ||
        [
          'title',
          'code',
        ].any((k) => data[k] is! String || (data[k] as String).length > 300) ||
        data['content'] is! String ||
        (data['content'] as String).length > 10000) {
      return null;
    }
    final content = GakujoAgenda._cleanContent(data['content'] as String);
    if (data['source'] == 'heading' && !data.containsKey('period')) {
      final code = data['code'] as String;
      final title = (data['title'] as String)
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (!RegExp(r'^\d{3}[A-Z][A-Z0-9]{4,5}$').hasMatch(code) ||
          title.isEmpty ||
          content.isEmpty) {
        return null;
      }
      return (key: (code, title, null, null), content: content);
    }
    if (data['period'] is! String || (data['period'] as String).length > 300) {
      return null;
    }
    final info = GakujoAssignment.fromReportRow(data, capturedAt: now);
    if (info == null || info.opensAt == null) return null;
    final key = _reportKey(info);
    return key == null || content.isEmpty ? null : (key: key, content: content);
  }
}

/// Only user-reviewed plain text can cross the connector boundary. File names,
/// paths, download handles and original file bytes have no representation here.
class AgendaDocument {
  static const formats = {'pdf', 'txt', 'md', 'csv', 'docx', 'pptx', 'xlsx'};
  static const limit = 5 * 1024 * 1024;
  final String format;
  final String title;
  final String content;

  AgendaDocument({
    required this.format,
    required String content,
    String title = '',
  }) : title = title.replaceAll(RegExp(r'[\x00-\x1f\x7f\s]+'), ' ').trim(),
       content = clean(content) {
    if (!formats.contains(format) || this.content.isEmpty) {
      throw const ConnectorException('取り込むテキストを確認してください。');
    }
    if (this.title.runes.length > 300 ||
        AgendaNotice._internalLine(this.title)) {
      throw const ConnectorException('見出しは学情の内部リンクを含めず300文字以内で入力してください。');
    }
    if (this.content.length > 30000) {
      throw const ConnectorException('本文は30,000文字以内にしてください。');
    }
  }

  static String clean(String value) => GakujoAgenda._cleanContent(value);

  Map<String, String> toJson() => {
    'format': format,
    if (title.isNotEmpty) 'title': title,
    'content': content,
  };

  String get label =>
      '${title.isEmpty ? '資料' : title}（${format.toUpperCase()}）\n$content';
}

typedef AgendaFileLink = ({String handle, String name, String format});

/// Portal identifiers are only needed to reopen the exact row in this preview.
/// Neither the credential record nor the shared snapshot contains them.
class AgendaNotice {
  AgendaNotice._(this.wasUnread, this.row, this._target, this._extras);

  final bool wasUnread;
  final Map<String, String> row;
  final Map<String, String>? _target;
  final Set<AgendaExtra> _extras;
  bool excluded = false;
  bool attempted = false;
  bool opened = false;
  int? attachmentCount;
  int? listedFileCount;
  final fileLinks = <AgendaFileLink>[];

  bool get canLoad =>
      _target != null &&
      !attempted &&
      !excluded &&
      (!wasUnread || _target['title'] == row['title']) &&
      (needsBody || _extras.contains(AgendaExtra.documents));

  bool get needsBody =>
      _extras.contains(AgendaExtra.messageContent) &&
      !row.containsKey('content');

  Map<String, Object?> request({required bool confirmUnread}) {
    if (!canLoad || wasUnread != confirmUnread) {
      throw const ConnectorException('この連絡を取得できません。');
    }
    attempted = true;
    return {
      'notice': _target,
      if (needsBody) 'messageContent': true,
      if (confirmUnread) 'openUnread': true,
      if (_extras.contains(AgendaExtra.documents)) 'listAttachments': true,
      if (_extras.contains(AgendaExtra.messageDetails)) 'messageDetails': true,
      if (_extras.contains(AgendaExtra.messageSender)) 'messageSender': true,
    };
  }

  void edit(String text) {
    if (!row.containsKey('contentStatus')) {
      throw StateError('No notice content');
    }
    final value = GakujoAgenda._cleanContent(text);
    if (value.isEmpty) {
      row.remove('content');
      row['contentStatus'] = 'not_captured';
      attachmentCount = null;
    } else {
      row['content'] = value;
      row['contentStatus'] = 'available';
    }
  }

  static final _internal = RegExp(
    r'_flowExecutionKey|_flowId=|_eventId|jsessionid|/campusweb(?:/|[?#]|$)',
    caseSensitive: false,
  );
  static final _escape = RegExp(r'%([0-9a-fA-F]{2})');
  // Strip invisible separators and directional overrides before testing
  // text for portal URLs. Keep normal joiners (including emoji sequences).
  static final _hiddenFormatting = RegExp(
    r'[\u200b\u202a-\u202e\u2060\u2066-\u2069\ufeff]',
  );

  // A portal URL may itself be a query parameter of another link. Inspect
  // nested escapes without altering the text we display or decoding forever.
  static bool _internalLine(String line) {
    line = line.replaceAll(_hiddenFormatting, '');
    for (var depth = 0; ; depth++) {
      if (_internal.hasMatch(line)) return true;
      if (!line.contains('%') || !_escape.hasMatch(line)) return false;
      if (depth == 3) return true;
      line = line.replaceAllMapped(
        _escape,
        (match) => String.fromCharCode(int.parse(match[1]!, radix: 16)),
      );
    }
  }

  bool accept(Map? data) {
    final value = data?['content'];
    if (!attempted || data == null) return false;
    if (!needsBody && data['files'] is! List) return false;
    if (_extras.contains(AgendaExtra.documents) && data['files'] is List) {
      for (final file in (data['files'] as List).whereType<Map>().take(20)) {
        final name = file['name'];
        final handle = file['handle'];
        final format = file['format'];
        if (name is String &&
            name.isNotEmpty &&
            name.length <= 300 &&
            !_internalLine(name) &&
            handle is String &&
            RegExp(r'^\d{1,24}-\d{1,3}$').hasMatch(handle) &&
            format is String &&
            AgendaDocument.formats.contains(format) &&
            name.toLowerCase().endsWith('.$format')) {
          fileLinks.add((name: name, handle: handle, format: format));
        }
      }
    }
    if (needsBody &&
        value is String &&
        value.length <= 10000 &&
        value.trim().isNotEmpty &&
        !_internal.hasMatch(value)) {
      edit(value);
    }
    if (!row.containsKey('content') &&
        fileLinks.isEmpty &&
        !(_extras.contains(AgendaExtra.documents) && data['files'] is List)) {
      return false;
    }
    opened = wasUnread;
    if (data['attachmentCount'] case final int n when n >= 0 && n <= 999) {
      if (_extras.contains(AgendaExtra.documents)) listedFileCount = n;
      if (row.containsKey('contentStatus')) attachmentCount = n;
    }
    for (final key in [
      if (_extras.contains(AgendaExtra.messageDetails)) ...[
        'course',
        'courseCode',
        'period',
      ],
      if (_extras.contains(AgendaExtra.messageSender)) 'sender',
    ]) {
      if (data[key] case final String raw) {
        final clean = raw.replaceAll(RegExp(r'[\s\x00-\x1f\x7f]+'), ' ').trim();
        if (clean.isNotEmpty &&
            !_internalLine(clean) &&
            !clean.contains('@') &&
            !clean.contains('://')) {
          row[key] = clean;
        }
      }
    }
    return row.containsKey('content') || !row.containsKey('contentStatus');
  }

  Map<String, Object> toJson() => {
    ...row,
    if (opened) 'opened': true,
    'attachmentCount': ?attachmentCount,
  };

  String get label => [
    [
      row['postedOn'] ?? '掲載日不明',
      row['genre'],
      row['title'],
    ].whereType<String>().join(' '),
    if (opened) '一覧取得時は未読・連絡を開きました',
    if (row['course'] case final name?) '科目 $name',
    if (row['courseCode'] case final code?) '開講番号 $code',
    if (row['period'] case final period?) '掲示期間 $period',
    if (row['sender'] case final sender?) '発信元 $sender',
    if (attachmentCount != null) '添付 $attachmentCount件',
    if (row['contentStatus'] != null) '本文　${row['content'] ?? '未取得'}',
  ].join('\n');
}

/// The preview, clipboard and remote connector share the same agenda items.
class GakujoAgenda {
  GakujoAgenda._(
    this._account,
    this.capturedAt,
    this.classes,
    this.assignments,
    this.termLabel,
    this.changes,
    this.academicDates,
    this.notices,
    this._unreadComplete,
    this._readComplete,
    this.term,
    this.registrations,
    this.registrationsComplete,
    this.creditList,
    this.annualCalendar,
    this.extras,
    this._viewedAt,
    this._pendingReports,
    this._current,
  );

  // Local only. A preview may outlive the dialog that requested it.
  final String _account;
  final String capturedAt;
  final List<Map<String, String>>? classes;
  final List<Map<String, String>>? assignments;
  final List<Map<String, String>>? changes;
  final List<Map<String, String>>? academicDates;
  final List<AgendaNotice> notices;
  final bool? _unreadComplete;
  final bool? _readComplete;
  Iterable<AgendaNotice> _included(bool unread) =>
      notices.where((n) => n.wasUnread == unread && !n.excluded);
  List<Map<String, String>>? get unreadMessages =>
      _unreadComplete == null ? null : [for (final n in _included(true)) n.row];
  List<Map<String, String>>? get readMessages =>
      _readComplete == null ? null : [for (final n in _included(false)) n.row];
  bool? get unreadComplete =>
      notices.any((n) => n.wasUnread && n.excluded) ? false : _unreadComplete;
  bool? get readComplete =>
      notices.any((n) => !n.wasUnread && n.excluded) ? false : _readComplete;
  int get noticeContentCount =>
      notices.where((n) => !n.excluded && n.row.containsKey('content')).length;
  bool get hasNoticeCounts =>
      notices.any((n) => !n.excluded && n.attachmentCount != null);
  final Map<String, String>? term;
  final List<Map<String, Object>>? registrations;
  final AgendaRows? creditList;
  final AgendaYear? annualCalendar;
  final _omittedCredits = <int>{};
  bool includesCredit(int index) => !_omittedCredits.contains(index);
  void includeCredit(int index, bool include) {
    if (include) {
      _omittedCredits.remove(index);
    } else {
      _omittedCredits.add(index);
    }
  }

  // A verified empty table is distinct from excluding every row in the preview.
  bool get hasCreditSelection =>
      creditList != null &&
      (_omittedCredits.isEmpty ||
          _omittedCredits.length < creditList!.rows.length);

  List<Map<String, String>>? get creditBalances => !hasCreditSelection
      ? null
      : [
          for (final (i, row) in creditList!.rows.indexed)
            if (includesCredit(i)) row,
        ];
  bool get creditBalancesComplete =>
      creditList?.complete == true && _omittedCredits.isEmpty;
  final bool? registrationsComplete;
  final Set<AgendaExtra> extras;
  final Map<Map<String, String>, String> _viewedAt;
  String? viewedAt(int index) => _viewedAt[assignments![index]];

  // Keep the private target attached to its row as the preview sorts by due date.
  final Map<Map<String, String>, Map<String, String>> _pendingReports;
  List<int> get pendingReportIndices => [
    if (assignments != null)
      for (final (i, row) in assignments!.indexed)
        if (_pendingReports.containsKey(row) && !row.containsKey('content')) i,
  ];

  Future<bool> readPendingReport(
    int index,
    Future<Map?> Function(Map<String, Object?> Function() prepare) load,
  ) async {
    checkCurrent();
    final row = assignments![index];
    final target = _pendingReports[row];
    if (target == null || row.containsKey('content')) return false;
    final result = await load(() {
      checkCurrent();
      if (row.containsKey('content') || _pendingReports.remove(row) != target) {
        throw const ConnectorException('対象のレポートが変わりました。内容を再取得してください。');
      }
      return target;
    });
    checkCurrent();
    if (result?['stop'] == true) {
      throw const ConnectorException('課題文の取得を中止しました。学情のホームからやり直してください。');
    }
    final text = result?['content'];
    if (result?['kind'] != 'レポート' ||
        result?['source'] != 'heading' ||
        result?['code'] != target['code'] ||
        result?['title'] != target['title'] ||
        text is! String ||
        text.length > 10000 ||
        row.containsKey('content')) {
      return false;
    }
    editReport(index, text);
    return row.containsKey('content');
  }

  final bool Function()? _current;
  bool get isCurrent => _current?.call() ?? true;

  void checkCurrent({String? account}) {
    if (account != null && account != _account) {
      throw const ConnectorException('別のアカウントの内容は共有できません。内容を再取得してください。');
    }
    if (!isCurrent) {
      throw const ConnectorException('学情の画面が変わりました。戻って内容を再取得してください。');
    }
  }

  // The local label is separate from the optional shared term.
  final String? termLabel;

  factory GakujoAgenda.capture({
    required DateTime now,
    required String account,
    List<GakujoCalendarEvent>? events,
    String? termLabel,
    String? termName,
    List<GakujoAssignment>? reports,
    Set<AgendaExtra> extras = const {},
    GakujoCalendarTermRange? term,
    List<GakujoClassChange>? classChanges,
    Map? openReport,
    Map<GakujoAssignment, String> inlineReports = const {},
    Map<GakujoAssignment, PendingReportTarget> pendingReports = const {},
    GakujoViewedReports? viewedReports,
    int? loginRevision,
    Map? unreadList,
    Map? readList,
    AgendaRows? registrationList,
    List<List<Map<String, Object>>>? semesters,
    List<Map<String, Object>>? syllabi,
    AgendaRows? creditList,
    AgendaYear? annualCalendar,
    bool Function()? current,
  }) {
    final unread = extras.contains(AgendaExtra.unread);
    final read = extras.contains(AgendaExtra.read);
    final includeTerm = extras.contains(AgendaExtra.term);
    final includeRegistrations = extras.contains(AgendaExtra.registrations);
    final credits = extras.contains(AgendaExtra.creditBalances);
    final annual = extras.contains(AgendaExtra.annualCalendar);
    final calendar = extras.contains(AgendaExtra.calendar);
    final bodies = extras.contains(AgendaExtra.reportContent);
    if (account.isEmpty ||
        (events == null &&
            reports == null &&
            !unread &&
            !read &&
            !includeRegistrations &&
            !credits &&
            !annual &&
            !extras.contains(AgendaExtra.documents))) {
      throw const ConnectorException('共有する項目を選んでください。');
    }
    if (includeTerm && (events == null || term == null || !term.isValid)) {
      throw const ConnectorException('タームの期間を確認できませんでした。');
    }
    if (includeRegistrations && registrationList == null) {
      throw const ConnectorException(
        '履修登録状況を取得できませんでした。再試行するか、履修登録状況を外してください。',
      );
    }
    if (annual && annualCalendar == null) {
      throw const ConnectorException('年間学年暦を取得できませんでした。年間学年暦を外してお試しください。');
    }
    if (extras.any(_registrationOptions.contains) && !includeRegistrations) {
      throw const ConnectorException('履修登録状況も選んでください。');
    }
    if (calendar && (term == null || classChanges == null || events == null)) {
      throw const ConnectorException('休講・補講と学年暦を確認できませんでした。');
    }
    String jst(DateTime wall) =>
        '${wall.toIso8601String().split('.').first}+09:00';
    String field(String value) =>
        value.replaceAll(RegExp(r'[\x00-\x1f\x7f\s]+'), ' ').trim();

    final today = jst(japanWallClock(now)).substring(0, 10);
    // Calendar events use local wall time in Japan, assignments are instants.
    String calendarTime(DateTime time) =>
        jst(time.isUtc ? japanWallClock(time) : time);
    String day(DateTime time) => jst(time).substring(0, 10);
    bool upcoming(DateTime date) =>
        day(date).compareTo(today) >= 0 &&
        day(date).compareTo(day(term!.start)) >= 0 &&
        day(date).compareTo(day(term.end)) <= 0;
    final changes = !calendar
        ? null
        : [
            for (final change in classChanges!)
              if (upcoming(change.date))
                {
                  'date': day(change.date),
                  'title': field(change.course),
                  'kind': switch (change.kind) {
                    GakujoClassChangeKind.cancelled => '休講',
                    GakujoClassChangeKind.makeUp => '補講',
                    GakujoClassChangeKind.roomChange => '教室変更',
                  },
                  'period': change.period.toString(),
                  'room': field(change.room),
                  'courseCode': field(change.courseCode),
                },
          ];
    // The event builder has already suppressed weekly recurrences on these
    // dates. Explicit meetings and make-up classes can still take place.
    final scheduledDays = {
      if (calendar)
        for (final event in events!) calendarTime(event.start).substring(0, 10),
    };
    final academicDates = !calendar
        ? null
        : [
            for (final date in term!.noClassDates)
              if (upcoming(date))
                {
                  'date': day(date),
                  'title': scheduledDays.contains(day(date))
                      ? '通常授業日外（学情に個別予定あり）'
                      : '授業なし',
                },
            for (final swap in term.classDaySwaps)
              if (upcoming(swap.date) && swap.weekday >= 1 && swap.weekday <= 7)
                {
                  'date': day(swap.date),
                  'title': '${"月火水木金土日"[swap.weekday - 1]}曜の授業に振替',
                },
          ];
    List<AgendaNotice> messages(Map? list, {required bool read}) {
      final items = list?['items'];
      if (list?['status'] != 'ok' ||
          items is! List ||
          items.any((item) => item is! Map || item['title'] is! String)) {
        final label = read ? '既読連絡' : '未読連絡';
        throw ConnectorException('$labelの一覧を取得できません。再試行するか、$labelを外してください。');
      }
      final details = extras.contains(AgendaExtra.messageDetails);
      final content = extras.contains(AgendaExtra.messageContent);
      return items.map((item) {
        final title = field(item['title'] as String);
        final posted = item['postedAt'];
        final id = item['id'];
        final source = item['source'];
        final target =
            (content || extras.contains(AgendaExtra.documents)) &&
                posted is String &&
                posted.isNotEmpty &&
                posted.length <= 100 &&
                id is String &&
                RegExp(r'^\d{1,24}/\d{1,24}/\d{1,24}$').hasMatch(id) &&
                source is String &&
                (read
                    ? const ['displayJugyo', 'displayOshirase'].contains(source)
                    : source == 'unread')
            ? {'id': id, 'source': source, 'title': title, 'postedAt': posted}
            : null;
        final row = {
          'title': AgendaNotice._internalLine(title) ? '［学情の内部リンクを省略］' : title,
          'postedOn': ?_postedOn(posted, item['text'], title),
          if (content) 'contentStatus': 'not_captured',
        };
        for (final key in [
          if (read || details) 'genre',
          if (details) ...['course', 'period'],
          if (extras.contains(AgendaExtra.messageSender)) 'sender',
        ]) {
          if (item[key] case final String raw) {
            final value = field(raw);
            if (value.isNotEmpty &&
                !AgendaNotice._internalLine(value) &&
                !value.contains('@') &&
                !value.contains('://')) {
              row[key] = value;
            }
          }
        }
        return AgendaNotice._(!read, row, target, extras);
      }).toList();
    }

    final classes = events == null
        ? null
        : [
            for (final event in events)
              if (calendarTime(event.start).compareTo(today) >= 0)
                {
                  'title': field(event.title),
                  'room': field(event.location),
                  'start': calendarTime(event.start),
                  'end': calendarTime(event.end),
                  if (extras.contains(AgendaExtra.classDetails)) ...{
                    'courseCode': field(event.courseCode),
                    if (event.period != null) 'period': event.period.toString(),
                  },
                  if (extras.contains(AgendaExtra.teachers))
                    'teacher': field(event.teacher),
                },
          ];
    final selected = reports
        ?.where(
          (item) =>
              item.notificationAccount == account &&
              (extras.contains(AgendaExtra.pastAssignments) ||
                  jst(item.dueInJapan).compareTo(today) >= 0),
        )
        .toList();
    final viewedAt = Map<Map<String, String>, String>.identity();
    final pending = Map<Map<String, String>, Map<String, String>>.identity();
    final assignments = selected == null
        ? null
        : [
            for (final item in selected)
              {
                'title': field(item.title),
                'course': field(item.course),
                'kind': field(item.kind),
                'due': jst(item.dueInJapan),
                'status': field(item.status),
                if (extras.contains(AgendaExtra.assignmentDetails)) ...{
                  'courseCode': field(item.courseCode),
                  if (item.opensAt case final start?)
                    'opensAt': jst(japanWallClock(start)),
                },
                if (bodies && item.kind == 'レポート')
                  'contentStatus': 'not_captured',
              },
          ];
    if (bodies && selected != null && assignments != null) {
      final live = openReport == null
          ? null
          : GakujoViewedReports._readReport(openReport, now);
      final remembered =
          viewedReports != null &&
              viewedReports.account == account &&
              viewedReports.revision == loginRevision
          ? viewedReports._entries
          : null;
      final unique = <_ReportKey, int?>{};
      // The report submission page has no dates. Count even the older rows
      // excluded from this share so a reused title cannot take their text.
      final counts = <(String, String), int>{};
      for (final item in reports!) {
        if (item.notificationAccount != account || item.kind != 'レポート') {
          continue;
        }
        counts.update(
          (item.courseCode, item.title),
          (n) => n + 1,
          ifAbsent: () => 1,
        );
      }
      for (final (index, item) in selected.indexed) {
        final key = _reportKey(item);
        if (key != null) unique[key] = unique.containsKey(key) ? null : index;
      }
      for (final entry in unique.entries) {
        final index = entry.value;
        if (index == null) continue;
        final row = assignments[index];
        final inline = _cleanContent(inlineReports[selected[index]] ?? '');
        final (code, title, _, _) = entry.key;
        final _ReportKey heading = (code, title, null, null);
        final single = counts[(code, title)] == 1;
        final recent =
            remembered?[entry.key] ?? (single ? (remembered?[heading]) : null);
        if (inline.isNotEmpty) {
          row['content'] = inline;
        } else if (live != null &&
            (live.key == entry.key || (single && live.key == heading))) {
          row['content'] = live.content;
        } else if (recent != null) {
          row['content'] = recent.content;
          viewedAt[row] = jst(japanWallClock(recent.viewedAt))
              .substring(0, 16)
              .replaceFirst('T', ' ');
        } else {
          final item = selected[index];
          final target = pendingReports[item];
          if (single &&
              target != null &&
              item.status == '未提出' &&
              openReport == null) {
            pending[row] = {
              'code': code,
              'title': title,
              'period': target.period,
              'pendingReport': target.id,
            };
          }
          continue;
        }
        row['contentStatus'] = 'available';
      }
    }
    classes?.sort((a, b) => a['start']!.compareTo(b['start']!));
    assignments?.sort((a, b) => a['due']!.compareTo(b['due']!));
    changes?.sort((a, b) => a['date']!.compareTo(b['date']!));
    academicDates?.sort((a, b) => a['date']!.compareTo(b['date']!));
    return GakujoAgenda._(
      account,
      jst(japanWallClock(now)),
      classes,
      assignments,
      events == null ? null : termLabel,
      changes,
      academicDates,
      [
        if (unread) ...messages(unreadList, read: false),
        if (read) ...messages(readList, read: true),
      ],
      unread ? (unreadList?['complete'] == true) : null,
      read ? (readList?['complete'] == true) : null,
      includeTerm
          ? {
              if (termName != null && termName.trim().isNotEmpty)
                'name': field(termName),
              'start': day(term!.start),
              'end': day(term.end),
            }
          : null,
      includeRegistrations
          ? _registrationRows(
              registrationList!.rows,
              extras,
              semesters,
              syllabi,
              field,
            )
          : null,
      includeRegistrations ? registrationList!.complete : null,
      credits ? _creditRows(creditList) : null,
      annual ? annualCalendar : null,
      Set.unmodifiable(extras),
      viewedAt,
      pending,
      current,
    );
  }

  static String? _postedOn(Object? postedAt, Object? legacyText, String title) {
    // Older rows concatenate non-empty fields. Without a date the title
    // comes first, and can itself start with a date.
    final text = postedAt ?? legacyText;
    if (text is! String) return null;
    if (postedAt == null && (text == title || text.startsWith('$title '))) {
      return null;
    }
    final m = RegExp(r'^(\d{4})/(\d{1,2})/(\d{1,2})(?!\d)').firstMatch(text);
    if (m == null) return null;
    final date = '${m[1]}-${m[2]!.padLeft(2, '0')}-${m[3]!.padLeft(2, '0')}';
    return DateTime.tryParse(date)?.toIso8601String().startsWith(date) == true
        ? date
        : null;
  }

  static String _cleanContent(String text) => text
      .replaceAll(AgendaNotice._hiddenFormatting, '')
      .replaceAll(RegExp(r'\r\n?'), '\n')
      .replaceAll(RegExp(r'[\x00-\x09\x0b-\x1f\x7f]'), ' ')
      .trim()
      .split('\n')
      .map((line) => AgendaNotice._internalLine(line) ? '［学情の内部リンクを省略］' : line)
      .join('\n');

  // A null parent means a separately selected document. Row identity matters
  // because subject lines and course titles are not unique.
  final _documents = Map<Map<String, String>?, List<AgendaDocument>>.identity();
  List<AgendaDocument> documentsFor([Map<String, String>? row]) =>
      List.unmodifiable(_documents[row] ?? const <AgendaDocument>[]);

  bool _includedParent(Map<String, String>? row) =>
      row == null ||
      (row['kind'] == 'レポート' && (assignments?.contains(row) ?? false)) ||
      notices.any((notice) => identical(notice.row, row) && !notice.excluded);

  int get selectedFileCount =>
      _documents.values.fold(0, (sum, files) => sum + files.length);
  int get documentCount => _documents.entries
      .where((e) => _includedParent(e.key))
      .fold(0, (sum, e) => sum + e.value.length);
  int get snapshotBytes => utf8.encode(jsonEncode(this)).length;
  bool get documentsOnly =>
      classes == null &&
      assignments == null &&
      registrations == null &&
      !hasCreditSelection &&
      annualCalendar == null &&
      _unreadComplete == null &&
      _readComplete == null;

  void updateDocument(
    Map<String, String>? row,
    AgendaDocument? previous,
    AgendaDocument? next,
  ) {
    checkCurrent();
    if (!extras.contains(AgendaExtra.documents) || !_includedParent(row)) {
      throw const ConnectorException('添付先を確認してください。');
    }
    final items = _documents[row] ?? [];
    if (previous != null) {
      final index = items.indexOf(previous);
      if (index < 0) throw const ConnectorException('資料を選び直してください。');
      if (next == null) {
        items.removeAt(index);
      } else {
        items[index] = next;
      }
    } else if (next != null) {
      if (selectedFileCount >= 10 || (row != null && items.length >= 5)) {
        throw const ConnectorException(
          '資料は合計10件、1件の連絡・レポートにつき5件までです。不要な資料を削除してください。',
        );
      }
      items.add(next);
      _documents[row] = items;
    }
    if (items.isEmpty) _documents.remove(row);
  }

  Map<String, Object> _withFiles(
    Map<String, String> row, [
    AgendaNotice? notice,
  ]) => {
    ...(notice?.toJson() ?? row),
    if (_documents[row] case final files?)
      'attachments': [for (final file in files) file.toJson()],
  };

  int get reportCount =>
      assignments?.where((r) => r.containsKey('contentStatus')).length ?? 0;

  int get contentCount =>
      assignments?.where((r) => r.containsKey('content')).length ?? 0;

  void editReport(int index, String text) {
    final row = assignments![index];
    if (!row.containsKey('contentStatus')) {
      throw StateError('Not a selected report');
    }
    final content = _cleanContent(text);
    _viewedAt.remove(row);
    if (content.isEmpty) {
      row.remove('content');
      row['contentStatus'] = 'not_captured';
    } else {
      row['content'] = content;
      row['contentStatus'] = 'available';
    }
  }

  Map<String, Object?> toJson() => {
    'capturedAt': capturedAt,
    'classes': classes,
    'assignments': assignments?.map((row) => _withFiles(row)).toList(),
    if (_documents[null] case final docs?)
      'documents': [for (final file in docs) file.toJson()],
    if (changes != null) 'changes': changes,
    if (academicDates != null) 'academicDates': academicDates,
    if (unreadMessages != null) ...{
      'unreadMessages': [for (final n in _included(true)) _withFiles(n.row, n)],
      'unreadComplete': unreadComplete,
    },
    if (readMessages != null) ...{
      'readMessages': [for (final n in _included(false)) _withFiles(n.row, n)],
      'readComplete': readComplete,
    },
    if (term != null) 'term': term,
    if (registrations != null) ...{
      'registrations': registrations,
      'registrationsComplete': registrationsComplete,
    },
    if (creditBalances case final balances?) ...{
      'creditBalances': balances,
      'creditBalancesComplete': creditBalancesComplete,
    },
    if (annualCalendar case final year?) 'annualCalendar': year.toJson(),
  };

  String get timestampLabel =>
      '${capturedAt.substring(0, 16).replaceFirst('T', ' ')} 取得（日本時間）';

  String get preview => '$timestampLabel\n$itemsLabel';

  // Mirror connector/src/agenda.js. A local copy must still be available
  // when the server cannot accept the complete selection.
  String? get sharingProblem {
    const fields = {
      'title': '題名',
      'room': '教室',
      'course': '科目',
      'kind': '種別',
      'status': '提出状況',
      'teacher': '担当教員',
      'courseCode': '開講番号',
      'period': '時限・掲示期間',
      'sender': '発信元',
      'genre': 'ジャンル',
      'year': '年度',
      'credits': '単位数',
    };
    if ((term?['name']?.runes.length ?? 0) > 300) {
      return 'ターム名が300文字を超えています。';
    }
    for (final (name, rows, limit) in [
      ('授業', classes, 500),
      ('課題', assignments, 200),
      ('授業変更', changes, 500),
      ('学年暦', academicDates, 500),
      ('未読連絡', unreadMessages, null),
      ('既読連絡', readMessages, null),
      ('履修登録', registrations, 200),
    ]) {
      if (rows == null) continue;
      if (limit != null && rows.length > limit) {
        return '$nameは$limit件まで共有できます（選択中 ${rows.length}件）。';
      }
      for (final (index, row) in rows.indexed) {
        // These timestamps all use the same fixed-width JST representation.
        if (row['start'] case final String start) {
          if (start.compareTo(row['end'] as String) > 0) {
            return '授業の${index + 1}件目の終了が開始より前です。';
          }
        }
        if (row['opensAt'] case final String start) {
          if (start.compareTo(row['due'] as String) > 0) {
            return '課題の${index + 1}件目の締切が開始より前です。';
          }
        }
        if (((row['title'] as String?) ?? '').trim().isEmpty) {
          return '$nameの${index + 1}件目に題名がありません。';
        }
        if (((row['content'] as String?)?.length ?? 0) > 10000) {
          return '$nameの${index + 1}件目の本文が10,000文字を超えています。';
        }
        for (final field in fields.entries) {
          if (((row[field.key] as String?)?.runes.length ?? 0) > 300) {
            return '$nameの${index + 1}件目の${field.value}が300文字を超えています。';
          }
        }
      }
    }
    if ((creditBalances?.length ?? 0) > 200) {
      return '修得単位は200件まで共有できます。不要な区分を外してください。';
    }
    if (documentsOnly && documentCount == 0) {
      if (_omittedCredits.isNotEmpty) return '共有する単位区分を1件以上選んでください。';
      return '共有する資料を追加してください。';
    }
    return null;
  }

  String get itemsLabel {
    String time(String iso) => iso.substring(0, 19).replaceFirst('T', ' ');
    String details(Map<String, String> row) => [
      if (row['courseCode'] case final code?)
        ' 開講番号 ${code.isEmpty ? '不明' : code}',
      if (row['period'] case final period?) ' $period限',
      if (row['teacher'] case final teacher?)
        ' 担当教員 ${teacher.isEmpty ? '不明' : teacher}',
      if (row['opensAt'] case final start?) ' ${time(start)}開始',
    ].join();
    return [
      if (_documents[null] case final docs?) ...[
        '資料 ${docs.length}件',
        for (final file in docs) file.label,
      ],
      if (term case final range?)
        '${range['name'] ?? 'ターム'}　${range['start']}〜${range['end']}',
      if (registrations case final rows?) ...[
        '履修登録 ${rows.length}件${registrationsComplete == true ? '' : '（一部のみ）'}',
        if (extras.contains(AgendaExtra.registrationSchedule))
          '時限が不明な科目があるときは、空き時間を判断できません。',
        if (extras.contains(AgendaExtra.syllabus))
          'シラバスは2026年度の収録分です。記載のない評価方法や授業計画は未収録です。',
        for (final row in rows) ...[
          [
            if (row['year'] case final year?) '$year年度',
            row['courseCode'],
            row['title'],
            row['status'],
            if (row['credits'] case final credits?) '$credits単位',
          ].whereType<String>().join(' '),
          ..._registrationLabels(row, extras),
        ],
      ],
      if (creditBalances case final rows?) ...[
        '区分別の修得単位数 ${rows.length}件${creditBalancesComplete ? '' : '（一部のみ）'}',
        for (final row in rows) '${row['category']}　${row['earned']}単位',
      ],
      if (annualCalendar case final year?) ...year.labels,
      if (classes case final rows?) ...[
        '授業 ${rows.length}件',
        for (final row in rows)
          '${time(row['start']!)}〜${row['end']!.substring(11, 16)} ${row['title']} ${row['room']}${details(row)}',
      ],
      if (changes case final rows?) ...[
        '授業変更 ${rows.length}件',
        for (final row in rows)
          '${row['date']} ${row['kind']} ${row['title']} ${row['room']}${details(row)}',
      ],
      if (academicDates case final rows?) ...[
        '学年暦 ${rows.length}件',
        for (final row in rows) '${row['date']} ${row['title']}',
      ],
      if (assignments case final rows?) ...[
        '課題 ${rows.length}件',
        for (final row in rows) ...[
          '${time(row['due']!)}締切 ${row['course']} ${row['kind']} ${row['title']} ${row['status']}${details(row)}',
          if (_viewedAt[row] case final stamp?) '閲覧時の本文（$stamp JST）',
          if (row['contentStatus'] != null) '本文　${row['content'] ?? '未取得'}',
          for (final file in documentsFor(row)) '添付　${file.label}',
        ],
      ],
      if (unreadMessages case final rows?) ...[
        '未読連絡 ${rows.length}件${unreadComplete == true ? '' : '（一覧の一部のみ）'}',
        for (final n in _included(true)) ...[
          n.label,
          for (final file in documentsFor(n.row)) '添付　${file.label}',
        ],
      ],
      if (readMessages case final rows?) ...[
        '既読連絡 ${rows.length}件${readComplete == true ? '' : '（一覧の一部のみ）'}',
        for (final n in _included(false)) ...[
          n.label,
          for (final file in documentsFor(n.row)) '添付　${file.label}',
        ],
      ],
    ].join('\n');
  }
}

Uri? connectorOrigin(String input) {
  final uri = Uri.tryParse(input.trim());
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment ||
      !{'', '/', '/mcp'}.contains(uri.path) ||
      uri.port != 443) {
    return null;
  }
  return Uri.parse(uri.origin);
}

typedef ConnectorRequest = Future<StarSyncHttpResponse> Function(
  String method,
  Uri uri,
  String key,
  List<int> bytes,
  void Function() check,
);

Future<StarSyncHttpResponse> _send(
  String method,
  Uri uri,
  String key,
  List<int> bytes,
  void Function() check,
) async {
  final client = HttpClient();
  try {
    return await starSyncRequest(
      client,
      method,
      uri,
      beforeSend: check,
      headers: {
        if (key.isNotEmpty) 'Authorization': 'Bearer $key',
        'Content-Type': 'application/json',
      },
      body: bytes,
      maxBytes: method == 'GET' && uri.path == _connectionsPath
          ? _connectionsLimit
          : 4096,
    );
  } finally {
    client.close(force: true);
  }
}

enum ShareOutcome { created, updated, reconnect }

enum JoinOutcome { accepted, recovered }

enum _Registration { none, pending, confirmed, required }

enum DeviceDisconnectResult {
  noRecords,
  disconnected,
  cleanupRequired,
  unconfirmed,
}

enum _ShareState { active, revoking, stopped, missing }

typedef _ShareSession = ({_ShareState state, int? expires});

/// One device-owned share per confirmed student. The management key never
/// appears in a server URL, an app backup, the clipboard or an OAuth grant.
class GakujoConnector {
  GakujoConnector({
    required this.account,
    required this.current,
    StorageOperationQueue? operations,
    FlutterSecureStorage? storage,
    ConnectorRequest? request,
  }) : _operations = operations ?? StorageOperationQueue(),
       _storage = storage ?? SecureStorageFactory.create(),
       _request = request ?? _send;

  final String account;
  final bool Function() current;
  final FlutterSecureStorage _storage;
  final ConnectorRequest _request;
  static const _storageKey = 'more_better_gakujo_connector';
  final StorageOperationQueue _operations;
  // Only the current upload can invalidate its preview. An unchecked
  // record from a previous session also has no confirmed scope.
  bool _lastUploadUnconfirmed = false;
  bool get lastUploadUnconfirmed => _lastUploadUnconfirmed;
  Map<String, dynamic>? _entry;
  String? _invalidRecord;
  // When storage is read-only even the pre-DELETE marker may be missing.
  // Only a successful PUT or status check in this session proves activity.
  static final _sessions = Expando<Map<String, _ShareSession>>();
  String? _recordId;
  void _setEntry(Map<String, dynamic>? entry) {
    _entry = entry;
    _recordId = entry == null
        ? null
        : sha256.convert(utf8.encode(jsonEncode([account, entry]))).toString();
  }

  _ShareSession? get _session =>
      _entry == null ? null : _sessions[_storage]?[_recordId];
  void _remember(_ShareSession? session) {
    final id = _recordId;
    if (id == null) return;
    if (session == null) {
      _sessions[_storage]?.remove(id);
    } else {
      (_sessions[_storage] ??= {})[id] = session;
    }
  }

  int? _recordCount;
  int? get recordCount => _recordCount;
  bool get invalidRecord => _invalidRecord != null;

  // Older uploads without a registration flag may have been followed by
  // an unanswered join. Only new records can rule out that possibility.
  _Registration? get _registration {
    if (_entry == null) return _Registration.none;
    return switch (_entry!['registration']) {
      'none' => _Registration.none,
      'pending' => _Registration.pending,
      'confirmed' => _Registration.confirmed,
      'required' => _Registration.required,
      _ => switch (_entry!['registered']) {
        true => _Registration.confirmed,
        false => _Registration.pending,
        _ => registrationOnly ? _Registration.pending : null,
      },
    };
  }

  // A saved join key alone is never evidence of a PUT, even after restart.
  bool get registrationOnly => _entry?['noShare'] == true;
  bool get registrationPending => _registration == _Registration.pending;
  bool get registrationConfirmed => _registration == _Registration.confirmed;
  bool get registrationRequired =>
      registrationOnly && _registration == _Registration.required;
  static const registrationRequiredMessage =
      '端末の再登録が必要です。「招待コードを使う」から登録してください。';
  bool get _canRecoverRegistration =>
      registrationPending || _registration == null;
  bool get retainedPersonalSlot => _entry?['retained'] == true;
  bool get cleanupRequired => _session?.state == _ShareState.stopped;
  bool get revocationPending =>
      cleanupRequired ||
      _session?.state == _ShareState.revoking ||
      _entry?['revoking'] == true;
  Uri? get origin => _entry == null ? null : _validatedOrigin(_entry!);
  bool get sharedClasses => _entry?['classes'] != false;
  bool get sharedAssignments => _entry?['assignments'] != false;
  bool sharedExtra(AgendaExtra extra) => _entry?[extra.name] == true;
  String get sharedNoticeLabel => switch (_entry?['noticeScope']) {
    'count' => '連絡の添付件数のみ',
    'body' => '連絡本文',
    _ => AgendaExtra.messageContent.label,
  };
  String? get _savedDate {
    if (revocationPending) return null;
    final date = _entry?['lastShared'];
    return date is String &&
            date.length >= 16 &&
            DateTime.tryParse(date) != null
        ? date
        : null;
  }

  bool get needsStatusCheck =>
      _entry != null &&
      !registrationOnly &&
      !revocationPending &&
      _session == null &&
      !expired;

  bool get uploadPending =>
      _entry != null &&
      !registrationOnly &&
      !retainedPersonalSlot &&
      !revocationPending &&
      _savedDate == null;

  bool get active =>
      _session?.state == _ShareState.active && !revocationPending && !expired;

  // A status response cannot distinguish a lost update from the previous
  // snapshot. Require a confirmed upload before connecting another client.
  bool get canPair => active && !uploadPending;

  // A different deadline means the stored selection may belong to an older
  // upload. A positive status still allows pairing, but proves no scope.
  String? get lastShared =>
      active && _session?.expires == _entry?['expires'] ? _savedDate : null;

  Duration? get remainingLifetime {
    if (revocationPending) return null;
    if (retainedPersonalSlot || _session?.state == _ShareState.missing) {
      return Duration.zero;
    }
    final deadline = _session?.expires ?? _entry?['expires'];
    final last = _savedDate;
    if (deadline is! int && last == null) return null;
    if (deadline is int && (deadline <= 0 || deadline > 253402300799)) {
      return Duration.zero;
    }
    final end = deadline is int
        ? DateTime.fromMillisecondsSinceEpoch(deadline * 1000, isUtc: true)
        : DateTime.parse(last!).add(const Duration(days: 30));
    return end.difference(DateTime.now());
  }

  bool get expired {
    final remaining = remainingLifetime;
    return remaining != null && remaining <= Duration.zero;
  }

  void check() {
    if (account.isEmpty || !current()) {
      throw const ConnectorException('学情のログイン状態が変わりました。画面を開き直してください。');
    }
  }

  Future<void> load() async {
    final raw = await _storage.read(key: _storageKey);
    check();
    final records = _records(raw);
    _recordCount = records.length;
    _setEntry(null);
    _invalidRecord = null;
    if (!records.containsKey(account)) return;
    final Map<String, dynamic> entry;
    try {
      entry = records[account] as Map<String, dynamic>;
      _validatedOrigin(entry);
    } on Object {
      // The rest of the device's records can still be used independently.
      _invalidRecord = jsonEncode(records[account]);
      return;
    }
    _checkUniqueKey(records, entry);
    _setEntry(entry);
  }

  static Map<String, dynamic> _records(String? raw) => raw == null
      ? <String, dynamic>{}
      : jsonDecode(raw) as Map<String, dynamic>;

  static Uri _validatedOrigin(Map<String, dynamic> entry) {
    final origin = connectorOrigin(entry['origin'] as String);
    if (origin == null ||
        !RegExp(r'^[A-Za-z0-9_-]{43}$').hasMatch(entry['key'] as String)) {
      throw const ConnectorException('コネクタの設定を読み込めませんでした。');
    }
    return origin;
  }

  void _checkUniqueKey(Map<String, dynamic> records, Map<String, dynamic> entry) {
    for (final other in records.entries) {
      if (other.key == account) continue;
      if (other.value case {'key': final String key} when key == entry['key']) {
        throw const ConnectorException(
          'この端末で共有の管理キーが重複しています。「この端末の共有を停止」から解除してください。',
        );
      }
    }
  }

  Future<Map<String, dynamic>> _matchingRecords({bool stopping = false}) async {
    final raw = await _storage.read(key: _storageKey);
    check();
    final next = _records(raw);
    if (next.containsKey(account) != (_entry != null || invalidRecord) ||
        jsonEncode(next[account]) != (_invalidRecord ?? jsonEncode(_entry))) {
      throw const ConnectorException('共有状況が変わりました。画面を開き直してください。');
    }
    if (!stopping && _entry != null) _checkUniqueKey(next, _entry!);
    return next;
  }

  Future<void> _replace(
    Map<String, dynamic>? entry, {
    _ShareSession? session,
  }) async {
    // Device-wide disconnect must still be able to revoke ambiguous keys.
    final stopping = entry == null || entry['revoking'] == true;
    final next = await _matchingRecords(stopping: stopping);
    if (entry == null) {
      next.remove(account);
    } else {
      if (!stopping && entry['key'] != _entry?['key']) {
        _checkUniqueKey(next, entry);
      }
      next[account] = entry;
    }
    await _storage.write(key: _storageKey, value: jsonEncode(next));
    _recordCount = next.length;
    _invalidRecord = null;
    _remember(null);
    _setEntry(entry);
    if (session != null) _remember(session);
  }

  void _checkSharingAllowed() {
    check();
    if (revocationPending || invalidRecord) {
      throw const ConnectorException('接続の解除を確認できていません。先に解除してください。');
    }
  }

  static void _checkCapacity(int status) {
    if (status == 413) {
      throw const ConnectorException(
        '共有先の受信上限を超えています。サーバーの設定を確認するか、共有内容を減らしてください。',
      );
    }
    if (status == 429) {
      throw const ConnectorException('アクセスが集中しています。1分ほど待って再試行してください。');
    }
    if (status == 507) {
      throw const ConnectorException('共有先の保存容量が不足しています。運営者にお問い合わせください。');
    }
  }

  Future<StarSyncHttpResponse> _call(
    String method, {
    List<int> body = const [],
    String path = '/share',
    void Function()? beforeSend,
  }) async {
    if (method == 'DELETE') {
      check();
    } else {
      _checkSharingAllowed();
    }
    final response = await _request(
      method,
      origin!.resolve(path),
      _entry!['key'] as String,
      body,
      () {
        check();
        beforeSend?.call();
      },
    );
    check();
    return response;
  }

  void _checkRecord(String? record) {
    _checkSharingAllowed();
    if (record != _recordId) {
      throw const ConnectorException('共有状況が変わりました。画面を開き直してください。');
    }
  }

  Future<StarSyncHttpResponse> _managementRequest(
    String record,
    String method,
    String path, {
    List<int> body = const [],
  }) async {
    _checkRecord(record);
    await _matchingRecords();
    _checkRecord(record);
    final result = await _call(
      method,
      path: path,
      body: body,
      beforeSend: () => _checkRecord(record),
    );
    await _matchingRecords();
    _checkRecord(record);
    return result;
  }

  void _checkPolicy(StarSyncHttpResponse response) {
    try {
      _checkPolicyResponse(response);
    } on ConnectorException {
      // Paused or unregistered is not the same as expired. Keep the owner
      // key, but require confirmation before issuing another credential.
      if (response.statusCode != 507) _remember(null);
      rethrow;
    }
  }

  /// Explicit, owner-only query. Never issue a code, fetch the snapshot, or
  /// discard the key on a network failure or a legacy server's 404.
  Future<void> checkStatus() => _operations.run(() async {
    _checkSharingAllowed();
    if (!needsStatusCheck) return;
    final record = _recordId;
    await _matchingRecords();
    if (_recordId != record || !needsStatusCheck) return;
    final response = await _call('GET', path: '/share/status');
    _checkPolicy(response);
    _checkCapacity(response.statusCode);
    const unknown = ConnectorException(
      '共有状況を確認できませんでした。通信環境と共有先の対応状況を確認してください。',
    );
    if (response.statusCode != 200) throw unknown;
    final Object? data;
    try {
      data = jsonDecode(utf8.decode(response.bytes));
    } on FormatException {
      throw unknown;
    }
    await _matchingRecords();
    if (_recordId != record || !needsStatusCheck) {
      throw const ConnectorException('共有状況が変わりました。画面を開き直してください。');
    }
    if (data case {'active': false, 'retained': true} when data.length == 2) {
      // The snapshot expired, but this key still owns the personal slot.
      // A subsequent PUT must reuse it and only DELETE releases the slot.
      await _replace({
        'origin': origin!.origin,
        'key': _entry!['key'],
        ..._googleFields,
        'retained': true,
      });
    } else if (data case {'active': false} when data.length == 1) {
      // An absent snapshot does not tell us whether an invitation was
      // consumed. Keep that key usable for a retry or explicit removal.
      final registration = _registration ?? _Registration.pending;
      if (registration != _Registration.none || googleLabel != null || needsGoogle) {
        await _saveRegistration(origin!, _entry!['key'], registration);
      } else {
        _remember((state: _ShareState.stopped, expires: null));
      }
    } else if (data case {'active': true, 'expires': final int end}
        when data.length == 2 &&
            end > DateTime.now().millisecondsSinceEpoch ~/ 1000 &&
            end <= 253402300799) {
      final session = (state: _ShareState.active, expires: end);
      if (response.headers.value('x-mbg-google') == 'required' &&
          googleLabel == null && !needsGoogle) {
        // A previously paired server may now require Google. Checking
        // status alone must never open a browser or start a login.
        await _replace({..._entry!, 'googleRequired': true}, session: session);
      } else {
        _remember(session);
      }
    } else {
      throw unknown;
    }
  });

  Future<ShareOutcome> share(
    Uri destination,
    GakujoAgenda agenda,
  ) async {
    // Freeze both the payload and its local summary on confirmation. The
    // storage queue and server discovery can each yield to later edits.
    _checkSharingAllowed();
    agenda.checkCurrent(account: account);
    final problem = agenda.sharingProblem;
    if (problem != null) throw ConnectorException(problem);
    final bytes = utf8.encode(jsonEncode(agenda));
    final scope = _selectedScope(agenda);
    return _operations.run(() => _upload(destination, agenda, bytes, scope));
  }

  Future<String> _keyFor(Uri destination) async {
    _checkSharingAllowed();
    if (connectorOrigin(destination.toString()) != destination ||
        (origin != null && origin != destination)) {
      throw const ConnectorException('接続先を変更するには、先に接続を解除してください。');
    }
    String? key = _entry?['key'] as String?;
    if (key == null) {
      // Detect a mistyped or unrelated server before sending the agenda or key.
      final discovery = await _request(
        'GET',
        destination.resolve('/.well-known/oauth-protected-resource/mcp'),
        '',
        const [],
        check,
      );
      _checkRecord(null);
      _checkCapacity(discovery.statusCode);
      final metadata = discovery.statusCode == 200
          ? _jsonObject(discovery)
          : null;
      if (metadata == null ||
          metadata['resource_name'] != 'More Better Gakujo' ||
          metadata['resource'] != destination.resolve('/mcp').toString()) {
        throw const ConnectorException(
          'More Better Gakujo の MCP サーバー URL を確認してください。',
        );
      }
      final random = Random.secure();
      key = base64Url
          .encode(List.generate(32, (_) => random.nextInt(256)))
          .replaceAll('=', '');
    }
    return key;
  }

  Future<void> _saveRegistration(
    Uri destination,
    String key,
    _Registration registration,
  ) => _replace({
    'origin': destination.origin,
    'key': key,
    'noShare': true,
    ..._googleFields,
    'registration': registration.name,
  });

  Future<void> _confirmRegistration() async {
    if (retainedPersonalSlot) {
      await _saveRegistration(origin!, _entry!['key'], _Registration.confirmed);
    } else if (!registrationConfirmed) {
      // A quota lookup neither proves nor invalidates a checked share.
      await _replace(
        {..._entry!, 'registration': _Registration.confirmed.name}
          ..remove('registered'),
        session: _session,
      );
    }
    check();
  }

  Future<JoinOutcome> join(Uri destination, String code) {
    final record = _recordId;
    return _operations.run(() async {
      _checkRecord(record);
      if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(code)) {
        throw const ConnectorInviteFormatException();
      }
      final key = await _keyFor(destination);
      _checkRecord(record);
      final previous = _entry;
      final previousSession = _session;
      final canRecover = _canRecoverRegistration;
      // Commit the attempt before sending, including for a key from an
      // unanswered PUT. Neither the code nor a fingerprint is persisted.
      if (record == null) {
        await _saveRegistration(destination, key, _Registration.pending);
      } else if (!registrationConfirmed && !registrationPending) {
        await _replace({
          ...previous!,
          'registration': _Registration.pending.name,
        });
      }
      final response = await _managementRequest(
        _recordId!,
        'POST',
        '/share/join',
        body: utf8.encode(jsonEncode({'code': code})),
      );
      final status = response.statusCode;
      if (status == 204) {
        // An administrator may have removed the old share before this join.
        // Even an unchanged local record needs fresh proof of activity.
        _remember(null);
        await _confirmRegistration();
        return JoinOutcome.accepted;
      }
      if (status == 409 && canRecover) {
        // The allowance identifies an existing membership for this key.
        // It cannot tell us which invitation the server consumed.
        final list = await _readConnections(_recordId!);
        if (list.quotaBytes != null) return JoinOutcome.recovered;
      }
      // Roll back only this attempt on refusal. A failed join must also
      // leave the previous successful upload and its session intact.
      const refusals = {400, 403, 404, 409, 429, 507};
      if (record != _recordId &&
          (refusals.contains(status) || previous?['lastShared'] != null)) {
        await _replace(previous, session: previousSession);
      }
      if (status == 507 && _jsonObject(response)?['error'] == 'quota') {
        throw const ConnectorException(
          '現在の共有内容を登録すると、招待先の保存容量を超えます。共有内容は変わらず、招待コードは未使用です。'
          '容量を増やせるか管理者に相談してください。',
        );
      }
      _checkCapacity(status);
      throw ConnectorException(switch (status) {
        400 => '招待コードが無効です。コードと有効期限を確認してください。',
        403 => _suspended,
        404 => 'このサーバーは招待コードによる登録に対応していません。',
        409 => '招待を使えない設定か、すでに別の登録があります。サーバーの管理者に確認してください。',
        _ => '端末の登録を確認できませんでした。同じサーバーで再試行してください。',
      });
    });
  }

  Future<ConnectorConnections> connections() {
    final record = _recordId;
    return _operations.run(() {
      if (record == null) throw _connectionsError;
      return _readConnections(record);
    });
  }

  Future<ConnectorConnections> _readConnections(String record) async {
    final response = await _managementRequest(record, 'GET', _connectionsPath);
    _checkCapacity(response.statusCode);
    if (response.statusCode == 404) {
      throw const ConnectorException('このサーバーでは接続先を確認できません。サーバーの対応状況を確認してください。');
    }
    final list = ConnectorConnections._parse(response, record, _entry!['key']);
    if (list.quotaBytes == null || !_canRecoverRegistration) return list;
    // Only a fully validated response with a member allowance proves that
    // this key was registered. Saving that change also changes the record ID.
    await _confirmRegistration();
    return list._forRecord(_recordId!);
  }

  Future<void> revokeConnection(ConnectorConnection connection) =>
      _operations.run(() async {
        final response = await _managementRequest(
          connection._record,
          'DELETE',
          '$_connectionsPath/${connection._id}',
        );
        _checkCapacity(response.statusCode);
        if (response.statusCode != 204) {
          throw const ConnectorException('この接続先の解除を確認できませんでした。');
        }
      });

  Future<ShareOutcome> _upload(
    Uri destination,
    GakujoAgenda agenda,
    List<int> bytes,
    Map<String, Object> scope,
  ) async {
    _lastUploadUnconfirmed = false;
    agenda.checkCurrent();
    final previous = _entry;
    final previousSession = _session;
    final wasExpired = expired;
    final firstShare = previous == null || registrationOnly;
    final record = _recordId;
    final key = await _keyFor(destination);
    _checkRecord(record);
    final google = await _googleForUpload(destination, key);
    _checkRecord(record);
    agenda.checkCurrent();
    // No lastShared means this PUT may have reached the server. Keep the
    // key, but never present the previous selection as confirmed on restart.
    final pending = {
      'origin': destination.origin,
      'key': key,
      'googleLabel': ?google,
      if (_registration case final registration?)
        'registration': registrationRequired
            ? _Registration.none.name
            : registration.name,
      ...scope,
    };
    await _replace(pending);
    // The page may also change while the HTTP connection is opening.
    // Only roll back a known pre-send cancellation, never an ambiguous PUT.
    var cancelled = false;
    final StarSyncHttpResponse response;
    _lastUploadUnconfirmed = true;
    try {
      response = await _call(
        'PUT',
        body: bytes,
        beforeSend: () {
          if (!agenda.isCurrent) {
            cancelled = true;
            agenda.checkCurrent();
          }
        },
      );
    } on Object {
      if (cancelled) {
        _lastUploadUnconfirmed = false;
        await _replace(previous, session: previousSession);
      }
      rethrow;
    }
    if (response.statusCode != 204) {
      const refusals = {400, 403, 409, 413, 415, 429, 507};
      if (refusals.contains(response.statusCode)) {
        _lastUploadUnconfirmed = false;
        if (previous?['noShare'] == true &&
            response.statusCode == 403 &&
            _jsonObject(response)?['error'] == _inviteRequired) {
          await _saveRegistration(destination, key, _Registration.required);
          throw const ConnectorException(registrationRequiredMessage);
        }
        await _replace(previous, session: previousSession);
      }
      if (response.statusCode == 403 && _jsonObject(response)?['error'] == 'google_required') {
        await _requireGoogle(destination, key);
      }
      _checkPolicy(response);
      _checkCapacity(response.statusCode);
      if (response.statusCode == 400 && agenda.extras.isNotEmpty) {
        throw const ConnectorException('共有できませんでした。サーバーが追加項目に対応しているか確認してください。');
      }
      throw const ConnectorException('共有できません。接続先と共有内容を確認してください。');
    }
    final reconnect = response.headers.value('x-mbg-reconnect');
    final expires = int.tryParse(response.headers.value('x-mbg-expires') ?? '');
    final sharedAt = japanWallClock(DateTime.now())
        .toIso8601String()
        .split('.')
        .first;
    await _replace(
      {...pending, 'lastShared': '$sharedAt+09:00', 'expires': ?expires},
      session: (state: _ShareState.active, expires: expires),
    );
    _lastUploadUnconfirmed = false;
    if (firstShare) return ShareOutcome.created;
    if (reconnect == 'required' ||
        previous['lastShared'] == null ||
        (reconnect == null && wasExpired)) {
      return ShareOutcome.reconnect;
    }
    return ShareOutcome.updated;
  }

  static Map<String, Object> _selectedScope(GakujoAgenda agenda) {
    final bodies = agenda.noticeContentCount > 0;
    final counts = agenda.hasNoticeCounts;
    return {
      'classes': agenda.classes != null,
      'assignments': agenda.assignments != null,
      if (bodies != counts) 'noticeScope': bodies ? 'body' : 'count',
      for (final extra in agenda.extras)
        if ((extra != AgendaExtra.documents || agenda.documentCount > 0) &&
            (extra != AgendaExtra.creditBalances ||
                agenda.hasCreditSelection) &&
            (extra != AgendaExtra.syllabusUrl ||
                agenda.registrations?.any(
                      (r) => r.containsKey('syllabusUrl'),
                    ) ==
                    true) &&
            (extra != AgendaExtra.syllabus ||
                agenda.registrations?.any(
                      (r) =>
                          r['syllabus'] is Map &&
                          (r['syllabus'] as Map).isNotEmpty,
                    ) ==
                    true) &&
            (extra != AgendaExtra.reportContent || agenda.contentCount > 0) &&
            (extra != AgendaExtra.messageContent || bodies || counts))
          extra.name: true,
    };
  }

  Future<StarSyncHttpResponse> _issue(String path) {
    final record = _recordId;
    void checkRecord() {
      _checkSharingAllowed();
      if (record != _recordId || !canPair) {
        throw const ConnectorException('共有状況を確認してから発行してください。');
      }
    }

    return _operations.run(() async {
      checkRecord();
      await _matchingRecords();
      checkRecord();
      final response = await _call('POST', path: path, beforeSend: checkRecord);
      await _matchingRecords();
      checkRecord();
      if (response.statusCode == 403 && _jsonObject(response)?['error'] == 'google_required') {
        await _requireGoogle(origin!, _entry!['key'] as String);
      }
      _checkPolicy(response);
      _checkCapacity(response.statusCode);
      if (response.statusCode == 404) {
        // Keep the owner key for a retry. The previous snapshot is no
        // longer available, even if the device expected a later deadline.
        try {
          await _replace({..._entry!, 'expires': 0});
        } on ConnectorException {
          rethrow;
        } on Object {
          _remember((state: _ShareState.missing, expires: null));
        }
        throw const ConnectorException('共有データがありません。もう一度共有してください。');
      }
      return response;
    });
  }

  Future<String> issueCode() async {
    if (googleLabel != null || needsGoogle) throw const ConnectorGoogleRequired();
    final result = await _issue('/share');
    if (result.statusCode == 200) {
      final code = jsonDecode(utf8.decode(result.bytes))['code'];
      if (code is String && RegExp(r'^[0-9a-f]{20}$').hasMatch(code)) {
        return code;
      }
    }
    throw const ConnectorException('ペアリングコードを発行できませんでした。');
  }

  Future<String> issueReadToken() async {
    final result = await _issue('/share/token');
    if (result.statusCode == 200) {
      final token = jsonDecode(utf8.decode(result.bytes))['token'];
      if (token is String && RegExp(r'^mbg_[0-9a-f]{64}$').hasMatch(token)) {
        return token;
      }
    }
    throw const ConnectorException('読み取り専用トークンを発行できませんでした。');
  }

  Future<void> revoke() => _operations.run(() {
    check();
    if (_storage is KeyringLockGateStorage) _storage.reopen();
    return _revoke();
  });

  Future<void> _revoke() async {
    check();
    if (cleanupRequired) return _clearStopped();
    final previous = _entry!;
    final previousSession = _session;
    final retry = revocationPending;
    if (previous['revoking'] != true) {
      try {
        await _replace({...previous, 'revoking': true});
      } on ConnectorException {
        // A stale dialog must not act on another generation.
        rethrow;
      } on Object {
        // A read-only store must not prevent deleting with a known key.
        _remember((state: _ShareState.revoking, expires: null));
      }
    }
    final response = await _call('DELETE');
    if (response.statusCode == 429) {
      // A rejected retry says nothing about the preceding DELETE.
      if (!retry) {
        if (_session?.state == _ShareState.revoking) {
          _remember(previousSession);
        } else {
          await _replace(previous, session: previousSession);
        }
      }
      _checkCapacity(429);
    }
    if (response.statusCode != 204) {
      throw const ConnectorException('解除を確認できません。もう一度お試しください。');
    }
    await _clearStopped();
  }

  Future<void> _clearStopped() async {
    try {
      await _replace(null);
    } on ConnectorException {
      rethrow;
    } on Object {
      _remember((state: _ShareState.stopped, expires: null));
      throw const _CleanupRequired();
    }
  }

  Future<void> forgetLocally() => _operations.run(() {
    if (!revocationPending && !invalidRecord) {
      throw const ConnectorException('先に接続の解除をお試しください。');
    }
    return _replace(null);
  });

  // The signed-out/reset path can only DELETE. It never exposes account
  // names, schedules or pairing credentials to the caller.
  static Future<DeviceDisconnectResult> revokeDeviceShares({
    required bool Function() current,
    StorageOperationQueue? operations,
    FlutterSecureStorage? storage,
    ConnectorRequest request = _send,
  }) => (operations ?? StorageOperationQueue()).run(() async {
    final store = storage ?? SecureStorageFactory.create();
    if (!current()) return DeviceDisconnectResult.unconfirmed;
    // This is an explicit stop/reset request, never a background read.
    if (store is KeyringLockGateStorage) store.reopen();
    final Map<String, dynamic> records;
    try {
      records = _records(await store.read(key: _storageKey));
    } on Object {
      return DeviceDisconnectResult.unconfirmed;
    }
    if (!current()) return DeviceDisconnectResult.unconfirmed;
    if (records.isEmpty) return DeviceDisconnectResult.noRecords;
    var confirmed = true;
    var cleanup = false;
    for (final item in records.entries) {
      if (!current()) return DeviceDisconnectResult.unconfirmed;
      try {
        final entry = item.value as Map<String, dynamic>;
        _validatedOrigin(entry);
        final connector = GakujoConnector(
          account: item.key,
          current: current,
          storage: store,
          request: request,
        ).._setEntry(entry);
        // Already inside the device-wide queue.
        await connector._revoke();
      } on _CleanupRequired {
        cleanup = true;
      } on Object {
        confirmed = false;
      }
    }
    if (!confirmed || !current()) return DeviceDisconnectResult.unconfirmed;
    return cleanup
        ? DeviceDisconnectResult.cleanupRequired
        : DeviceDisconnectResult.disconnected;
  });
}

class _CleanupRequired extends ConnectorException {
  const _CleanupRequired() : super('端末の記録を削除できませんでした。記録の削除を再試行してください。');
}
