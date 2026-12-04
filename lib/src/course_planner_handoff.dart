import 'dart:convert';
import 'dart:isolate';
import 'dart:math';

import 'course_planner_balance_pdf.dart';
import 'generated/course_planner_capture.g.dart';
import 'generated/course_planner_fetch.g.dart';
import 'web_view_service.dart';

String _attempt() {
  final random = Random.secure();
  return base64Url.encode(List<int>.generate(18, (_) => random.nextInt(256)));
}

// Android / WebView2 may return a quoted JSON string, whereas WebKit
// returns the JavaScript string itself.
String? _bridgeString(Object? result, {int limit = 2 * 1024 * 1024}) {
  if (result is! String || result.length > limit) return null;
  return result.startsWith('"') ? jsonDecode(result) as String? : result;
}

enum CoursePlannerImportKind {
  grades('成績'),
  registration('履修登録状況'),
  balances('区分別の既修得単位数'),
  profile('所属・学年（候補）');

  const CoursePlannerImportKind(this.label);
  final String label;
}

const _enrollmentColumns = ['入学区分', '入学年次', '適用便覧年度'];

/// Lives only while the student is choosing and reviewing this import.
class CoursePlannerSource {
  CoursePlannerSource(this.controller, this.stillCurrent);
  final GakujoWebViewController controller;
  final bool Function() stillCurrent;
  final String attempt = _attempt();

  Future<Object?> _read([CoursePlannerImportKind? kind, bool timetable = false]) async {
    if (!stillCurrent()) return null;
    final result = await controller.runJavaScriptReturningResult(
      coursePlannerCaptureJs({
        'attempt': attempt,
        if (kind != null) 'kind': kind.name,
        if (timetable) 'timetable': true,
      }),
    );
    if (!stillCurrent()) return null;
    final str = _bridgeString(result);
    if (str == null) return null;
    return jsonDecode(str);
  }

  Future<List<CoursePlannerImportKind>> choices({
    bool includeProfile = false,
  }) async {
    final names = await _read();
    if (names is! List) return [];
    return CoursePlannerImportKind.values
        .where(
          (k) =>
              names.contains(k.name) &&
              (includeProfile || k != CoursePlannerImportKind.profile),
        )
        .toList();
  }

  Future<Map<String, dynamic>?> capture(CoursePlannerImportKind kind) async =>
      _validateCoursePlannerPacket(await _read(kind), kind);

  Future<Object?> captureTimetable() async {
    if (!(await choices()).contains(CoursePlannerImportKind.registration)) return null;
    return _read(CoursePlannerImportKind.registration, true);
  }
}

/// The order in which handoff tokens are copied together.
const coursePlannerHandoffOrder = [
  CoursePlannerImportKind.profile,
  CoursePlannerImportKind.grades,
  CoursePlannerImportKind.balances,
  CoursePlannerImportKind.registration,
];

/// Reads the inquiry pages in the background of the logged-in portal.
///
/// The result lives only in memory for this one copy; it is empty when the
/// fetch fails or the caller's login or page changes meanwhile.
Future<List<(CoursePlannerImportKind, String)>> fetchCoursePlannerHandoffs(
  GakujoWebViewController controller,
  bool Function() stillCurrent,
) async => (await fetchCoursePlannerCapture(controller, stillCurrent)).$1;

const _emptyCoursePlannerCapture = (
  <(CoursePlannerImportKind, String)>[],
  <Object?>[],
  false,
);

Future<(List<(CoursePlannerImportKind, String)>, List<Object?>, bool)>
fetchCoursePlannerCapture(
  GakujoWebViewController controller,
  bool Function() stillCurrent,
) async {
  if (!stillCurrent()) return _emptyCoursePlannerCapture;
  final attempt = _attempt();
  final owner = jsonEncode(attempt);
  final time = Stopwatch()..start();
  Future<Object?> evaluate(String script) => controller
      .runJavaScriptReturningResult(script)
      .timeout(const Duration(seconds: 5));
  try {
    var result = await evaluate(coursePlannerFetchJs({'attempt': attempt}));
    while (stillCurrent() && (result == 'pending' || result == '"pending"')) {
      if (time.elapsed >= const Duration(seconds: 65)) {
        return _emptyCoursePlannerCapture;
      }
      await Future<void>.delayed(const Duration(milliseconds: 250));
      if (!stillCurrent()) return _emptyCoursePlannerCapture;
      result = await evaluate('window.__mbgPlannerFetch?.take($owner) ?? null');
    }
    if (!stillCurrent()) return _emptyCoursePlannerCapture;
    final capture = _parseCoursePlannerCapture(result);
    if (capture == null) return _emptyCoursePlannerCapture;
    if (capture['balancePdf'] case final String pdf) {
      final projected = await _captureBalancePdf(pdf);
      if (!stillCurrent()) return _emptyCoursePlannerCapture;
      if (projected == null) {
        capture['complete'] = false;
      } else {
        capture['packets'] = {
          if (capture['packets'] case final Map<String, dynamic> packets) ...packets,
          'balances': projected,
        };
      }
    }
    return _decodeCoursePlannerCapture(capture);
  } finally {
    try {
      await evaluate('window.__mbgPlannerFetch?.cancel($owner) ?? null');
    } on Object {
      // A replaced WebView already discarded its document-owned capture.
    }
  }
}

/// Adds any kinds offered by the displayed page that [fetched] lacks, keeping
/// [coursePlannerHandoffOrder].
///
/// Failures while reading the displayed page do not discard [fetched]. Returns
/// an empty list if [stillCurrent] becomes false.
Future<List<(CoursePlannerImportKind, String)>> supplementCoursePlannerHandoffs(
  GakujoWebViewController controller,
  bool Function() stillCurrent,
  List<(CoursePlannerImportKind, String)> fetched,
) async {
  if (!stillCurrent()) return const [];
  final byKind = <CoursePlannerImportKind, String>{
    for (final (kind, token) in fetched) kind: token,
  };
  if (byKind.length < coursePlannerHandoffOrder.length) {
    final source = CoursePlannerSource(controller, stillCurrent);
    var displayed = const <CoursePlannerImportKind>[];
    try {
      displayed = await source.choices(includeProfile: true);
    } on Object {
      // Displayed-page failures must not lose the fetched kinds.
    }
    if (!stillCurrent()) return const [];
    for (final kind in displayed) {
      if (byKind.containsKey(kind)) continue;
      try {
        final packet = await source.capture(kind);
        if (!stillCurrent()) return const [];
        final token = encodeCoursePlannerHandoff(packet, kind);
        if (token != null) byKind[kind] = token;
      } on Object {
        if (!stillCurrent()) return const [];
      }
    }
  }
  if (!stillCurrent()) return const [];
  return [
    for (final kind in coursePlannerHandoffOrder)
      if (byKind[kind] case final token?) (kind, token),
  ];
}

/// One MBGPLAN1 token per kind found, in [coursePlannerHandoffOrder].
List<(CoursePlannerImportKind, String)> decodeCoursePlannerFetch(
  Object? result,
) => _decodeCoursePlannerCapture(_parseCoursePlannerCapture(result)).$1;

Map<String, dynamic>? _parseCoursePlannerCapture(Object? result) {
  try {
    final text = _bridgeString(result, limit: 8 * 1024 * 1024);
    final data = text == null ? null : jsonDecode(text);
    return data is Map<String, dynamic> && data['v'] == 1 ? data : null;
  } on Object {
    return null;
  }
}

Future<Map<String, dynamic>?> _captureBalancePdf(String pdf) async {
  if (pdf.length > ((coursePlannerBalancePdfLimit + 2) ~/ 3) * 4) return null;
  try {
    return await Isolate.run(() => readCoursePlannerBalancePdf(base64Decode(pdf)));
  } on Object {
    // An unrecognized report must leave the other successful inquiries available.
    return null;
  }
}

(List<(CoursePlannerImportKind, String)>, List<Object?>, bool)
_decodeCoursePlannerCapture(Map<String, dynamic>? data) {
  if (data == null) return _emptyCoursePlannerCapture;
  final packets = data['packets'];
  final timetable = data['timetable'];
  return (
    [
      if (packets is Map<String, dynamic>)
        for (final kind in coursePlannerHandoffOrder)
          if (encodeCoursePlannerHandoff(packets[kind.name], kind) case final token?)
            (kind, token),
    ],
    timetable is List && timetable.length <= 60
        ? timetable.cast<Object?>()
        : const [],
    data['complete'] == true && timetable is List && timetable.length <= 60,
  );
}

/// The clipboard text for several handoff tokens.
String joinCoursePlannerHandoffs(
  List<(CoursePlannerImportKind, String)> handoffs,
) => handoffs.map((handoff) => handoff.$2).join('\n');

String? encodeCoursePlannerHandoff(
  Object? packet,
  CoursePlannerImportKind kind,
) {
  final validated = _validateCoursePlannerPacket(packet, kind);
  if (validated == null) return null;
  final payload = base64Url
      .encode(utf8.encode(jsonEncode(validated)))
      .replaceAll('=', '');
  const prefix = 'MBGPLAN1.';
  return prefix.length + payload.length <= 2 * 1024 * 1024
      ? prefix + payload
      : null;
}

Map<String, dynamic>? _validateCoursePlannerPacket(
  Object? packet,
  CoursePlannerImportKind kind,
) {
  if (packet is! Map<String, dynamic> ||
      packet['v'] != 1 ||
      packet['kind'] != kind.name ||
      !packet.keys.every(const {'v', 'kind', 'tables', 'year'}.contains)) {
    return null;
  }
  final year = packet['year'];
  if (year != null &&
      (year is! String || !RegExp(r'^(19|20)\d\d$').hasMatch(year))) {
    return null;
  }
  final tables = packet['tables'];
  if (tables is! List || tables.isEmpty || tables.length > 50) return null;
  if (kind == CoursePlannerImportKind.profile && tables.length != 1) {
    return null;
  }
  final (headings, columns) = switch (kind) {
    CoursePlannerImportKind.grades => (
      const {'単位修得状況照会'},
      const {
        '開講番号',
        '科目名',
        '単位数',
        '修得単位数',
        '評価',
        '合否',
        '年度',
        '開講所属',
        'クラス',
        '学期',
        '科目区分',
        '重複',
      },
    ),
    CoursePlannerImportKind.registration => (
      const {'履修登録・登録状況照会', '不許可となった科目'},
      const {'開講番号', '科目名', '単位数', '登録状況', '年度'},
    ),
    CoursePlannerImportKind.balances => (
      const {'履修科目確認表'},
      const {'科目区分', '既修得単位数', '既修得単位(昼間)', '既修得単位(夜間)'},
    ),
    CoursePlannerImportKind.profile => (
      const {'学生所属'}, const {'所属', '学年', ..._enrollmentColumns},
    ),
  };
  for (final table in tables) {
    if (table is! Map ||
        table.length != 2 ||
        !headings.contains(table['heading'])) {
      return null;
    }
    final rows = table['rows'];
    if (rows is! List || rows.length < 2 || rows.first is! List) return null;
    final headers = rows.first as List;
    if (headers.isEmpty ||
        !headers.every(columns.contains) ||
        headers.length != headers.toSet().length) {
      return null;
    }
    if (kind == CoursePlannerImportKind.balances) {
      final split = headers.contains('既修得単位(昼間)');
      if (split != headers.contains('既修得単位(夜間)') ||
          split && (headers.contains('既修得単位数') || !headers.contains('科目区分'))) {
        return null;
      }
    }
    for (final row in rows.skip(1)) {
      if (row is! List ||
          row.length != headers.length ||
          !row.every((value) => value is String && value.length <= 140)) {
        return null;
      }
    }
    if (kind == CoursePlannerImportKind.profile) {
      if (rows.length != 2 ||
          headers.length < 2 ||
          headers[0] != '所属' ||
          headers[1] != '学年') {
        return null;
      }
      final values = rows[1] as List;
      final affiliation = values[0] as String;
      final grade = values[1] as String;
      if (affiliation.trim().isEmpty ||
          _privateProfileText.hasMatch(affiliation) ||
          !const {'', '1', '2', '3', '4', '5', '6'}.contains(grade)) {
        return null;
      }
      var previous = -1;
      for (var index = 2; index < headers.length; index++) {
        final column = _enrollmentColumns.indexOf(headers[index] as String);
        if (column <= previous) return null;
        final value = values[index] as String;
        final valid = switch (column) {
          0 => const {'1年次入学', '編入', '転部', '再入学'}.contains(value),
          1 => RegExp(r'^[1-4]$').hasMatch(value),
          _ => RegExp(r'^(19|20)\d{2}$').hasMatch(value),
        };
        if (!valid) return null;
        previous = column;
      }
    }
  }
  return packet;
}

final _privateProfileText = RegExp(
  r'https?:|[@<>]|学籍番号|在籍番号|学生番号|氏名|メールアドレス|電話番号|\b\d{2}[A-Za-z]\d{4}[A-Za-z]\b|\d{7,}',
  caseSensitive: false,
);

/// Shared capture for automatic sharing and the manual copy fallback.
Future<List<(CoursePlannerImportKind, String)>> captureCoursePlannerHandoffs(
  GakujoWebViewController controller,
  bool Function() stillCurrent, {
  bool background = true,
  bool displayedFallback = true,
}) async {
  var fetched = const <(CoursePlannerImportKind, String)>[];
  if (background) {
    try {
      fetched = await fetchCoursePlannerHandoffs(controller, stillCurrent);
    } on Object {
      // The displayed page can still provide inquiry results.
    }
  }
  if (fetched.isEmpty && !displayedFallback) return const [];
  return supplementCoursePlannerHandoffs(controller, stillCurrent, fetched);
}

Map<String, dynamic>? _decodeCoursePlannerToken(
  String token,
  CoursePlannerImportKind kind,
) {
  if (!token.startsWith('MBGPLAN1.') ||
      token.length > 2 * 1024 * 1024 ||
      !RegExp(r'^MBGPLAN1\.[A-Za-z0-9_-]+$').hasMatch(token)) {
    return null;
  }
  try {
    final packet = jsonDecode(
      utf8.decode(base64Url.decode(base64Url.normalize(token.substring(9)))),
    );
    return encodeCoursePlannerHandoff(packet, kind) == token
        ? packet as Map<String, dynamic>
        : null;
  } on Object {
    return null;
  }
}

bool validCoursePlannerToken(String token, CoursePlannerImportKind kind) =>
    _decodeCoursePlannerToken(token, kind) != null;

bool hasCoursePlannerSplitBalances(String token) {
  final packet = _decodeCoursePlannerToken(token, CoursePlannerImportKind.balances);
  return packet != null &&
      (packet['tables'] as List).any((table) =>
        (table['rows'].first as List).contains('既修得単位(昼間)'));
}

/// Reuse enrollment facts from a verified inquiry for the same student and affiliation.
String reuseCoursePlannerEnrollmentFacts(String displayed, String? fetched) {
  if (fetched == null || fetched == displayed) return displayed;
  const kind = CoursePlannerImportKind.profile;
  final old = _decodeCoursePlannerToken(fetched, kind);
  final current = _decodeCoursePlannerToken(displayed, kind);
  if (current == null || old == null) return displayed;
  final newRows = current['tables'][0]['rows'] as List;
  final oldRows = old['tables'][0]['rows'] as List;
  if (newRows[1][0] != oldRows[1][0]) return displayed;
  final currentYear = current['year'] as String?, oldYear = old['year'] as String?;
  if (currentYear != null && oldYear != null && currentYear != oldYear) return displayed;
  Map<String, String> facts(List rows) => {
    for (var i = 2; i < (rows[0] as List).length; i++)
      rows[0][i] as String: rows[1][i] as String,
  };
  final known = facts(newRows), prior = facts(oldRows);
  for (final field in const ['入学区分', '入学年次']) {
    if (known[field] != null && prior[field] != null && known[field] != prior[field]) return displayed;
  }
  final merged = {...prior, ...known};
  if (merged['入学区分'] == '1年次入学' &&
      merged['入学年次'] != null && merged['入学年次'] != '1') {
    return displayed;
  }
  final year = currentYear ?? oldYear;
  if (year == currentYear && merged.length == known.length) return displayed;
  final columns = [
    for (final label in _enrollmentColumns)
      if (merged.containsKey(label)) label,
  ];
  return encodeCoursePlannerHandoff({
    'v': 1, 'kind': kind.name,
    'tables': [
      {'heading': '学生所属', 'rows': [
        ['所属', '学年', ...columns],
        [newRows[1][0], newRows[1][1], ...columns.map((label) => merged[label]!)],
      ]},
    ],
    'year': ?year,
  }, kind) ?? displayed;
}

typedef _RegistrationRow = ({
  String heading,
  List<String> headers,
  List<String> values,
  String? identity,
  bool confirmed,
});

final _registrationYear = RegExp(r'^((?:19|20)\d{2})(?:年度)?$');
final _registrationCode = RegExp(
  r'^(\d{3}[A-Z][A-Z0-9]{4,5})(?:\s*\(T[1-4](?:,[1-4])*\))?$',
  caseSensitive: false,
);

Iterable<_RegistrationRow> _registrationRows(Map<String, dynamic> packet) sync* {
  final scope = packet['year'] as String?;
  for (final table in packet['tables'] as List) {
    final heading = table['heading'] as String;
    final rows = table['rows'] as List;
    final original = (rows.first as List).cast<String>();
    final yearColumn = original.indexOf('年度');
    final codeColumn = original.indexOf('開講番号');
    final statusColumn = original.indexOf('登録状況');
    final headers = scope != null && yearColumn < 0
        ? ['年度', ...original]
        : original;
    final denied = heading == '不許可となった科目';
    for (final raw in rows.skip(1)) {
      final row = (raw as List).cast<String>();
      final printedYear = yearColumn < 0 ? '' : row[yearColumn].trim();
      final year = printedYear.isEmpty
          ? scope
          : _registrationYear.firstMatch(printedYear)?.group(1);
      // Combining packets removes the enclosing year. Keep inconsistent rows
      // from gaining a valid scope as a side effect.
      if (printedYear.isNotEmpty &&
          (year == null || (scope != null && year != scope))) {
        continue;
      }
      final code = codeColumn < 0
          ? null
          : _registrationCode
                .firstMatch(row[codeColumn].trim())
                ?.group(1)
                ?.toUpperCase();
      final identity =
          year != null && code != null && code.startsWith(year.substring(2))
          ? '$year/$code'
          : null;
      final status = statusColumn < 0 ? '' : row[statusColumn].trim();
      final confirmed = denied
          ? const {'', '不許可', '履修不許可'}.contains(status)
          : const {
              '許可', '許可済', '許可済み', '履修許可', '不許可', '履修不許可',
              '申請中', '申請済', '申請済み', '抽選待ち', '履修申請中', '許可待ち',
            }.contains(status);
      final values = [
        if (scope != null && yearColumn < 0) scope,
        for (final (index, value) in row.indexed)
          if (index == yearColumn && year != null) year else value,
      ];
      yield (
        heading: heading,
        headers: headers,
        values: values,
        identity: identity,
        confirmed: confirmed,
      );
    }
  }
}

/// Combine registration inquiries for one verified student. A valid newer
/// outcome replaces earlier evidence for that offering. Missing rows and
/// unreadable outcomes leave existing facts available to a fresh device.
String? mergeCoursePlannerRegistration(String newer, String older) {
  if (newer == older) return newer;
  const kind = CoursePlannerImportKind.registration;
  final current = _decodeCoursePlannerToken(newer, kind);
  final previous = _decodeCoursePlannerToken(older, kind);
  if (current == null || previous == null) return null;
  final incoming = _registrationRows(current).toList();
  final updated = <String>{
    for (final row in incoming)
      if (row.confirmed && row.identity != null) row.identity!,
  };
  final preserved = _registrationRows(previous)
      .where(
        (row) => row.confirmed &&
            row.identity != null &&
            !updated.contains(row.identity),
      )
      .toList();
  if (preserved.isEmpty) return newer;
  final preservedKeys = preserved.map((row) => row.identity).toSet();
  final groups = <String, ({String heading, List<List<String>> rows})>{};
  final seen = <String>{};
  for (final row in [...preserved, ...incoming]) {
    if (!row.confirmed && preservedKeys.contains(row.identity)) continue;
    final key = jsonEncode([row.heading, row.headers]);
    if (!seen.add(jsonEncode([key, row.values]))) continue;
    final group = groups.putIfAbsent(
      key,
      () => (heading: row.heading, rows: [row.headers]),
    );
    group.rows.add(row.values);
  }
  if (groups.values.fold(0, (count, group) => count + group.rows.length) > 12000) return null;
  return encodeCoursePlannerHandoff({
    'v': 1,
    'kind': kind.name,
    'tables': [
      for (final group in groups.values) {'heading': group.heading, 'rows': group.rows},
    ],
  }, kind);
}

typedef _GradeRow = ({
  Map<String, String> cells,
  String? year,
  String title,
  String? offering,
});

Iterable<_GradeRow?> _gradeRows(Map<String, dynamic> packet) sync* {
  final scope = packet['year'] as String?;
  for (final table in packet['tables'] as List) {
    final rows = table['rows'] as List;
    final headers = (rows.first as List).cast<String>();
    for (final raw in rows.skip(1)) {
      final values = (raw as List).cast<String>();
      final cells = {
        for (final (i, header) in headers.indexed) header: values[i],
      };
      if (values.every((value) => value.trim().isEmpty)) continue;
      final printed = cells['年度']?.trim() ?? '';
      final year = printed.isEmpty ? scope : _registrationYear.firstMatch(printed)?.group(1);
      if (printed.isNotEmpty && (year == null || scope != null && scope != year)) {
        yield null;
        continue;
      }
      if (year != null) cells['年度'] = year;
      final code = cells['開講番号']?.trim().toUpperCase() ?? '';
      final offering = year != null &&
              _registrationCode.firstMatch(code)?.group(1) == code &&
              code.startsWith(year.substring(2))
          ? '$year/$code'
          : null;
      yield (cells: cells, year: year, title: cells['科目名']?.trim() ?? '', offering: offering);
    }
  }
}

bool _sameGradeCells(_GradeRow a, _GradeRow b) =>
    a.cells.length == b.cells.length &&
    a.cells.entries.every((cell) => b.cells[cell.key] == cell.value);

bool _clearGradeResult(_GradeRow row) {
  final result = row.cells['合否']?.trim() ?? '';
  final evaluation = row.cells['評価']?.trim() ?? '';
  final grade = evaluation.isEmpty
      ? (result == '合' ? '合格' : result)
      : evaluation;
  final failed = const {'不可', '不合格'}.contains(grade);
  if (!failed && !RegExp(r'^(秀|優|良|可|合格|修得|S|A\+?|B\+?|C\+?|P)$', caseSensitive: false).hasMatch(grade)) {
    return false;
  }
  if (result.isNotEmpty && result != grade &&
      !(failed ? const {'不可', '不合格', '否'} : const {'合', '合格'}).contains(result)) {
    return false;
  }
  final units = RegExp(r'^\d{1,4}(?:\.\d{1,2})?(?:単位)?$');
  double? credits(String? value) {
    final printed = value?.trim() ?? '';
    return units.hasMatch(printed) ? double.tryParse(printed.replaceAll('単位', '')) : null;
  }
  final allocated = credits(row.cells['単位数'] ?? row.cells['修得単位数']);
  final earned = credits(row.cells['修得単位数']);
  final duplicate = row.cells['重複']?.trim() ?? '';
  return allocated != null && (failed || allocated > 0) &&
      (!row.cells.containsKey('修得単位数') || earned == (failed ? 0 : allocated)) &&
      const {'', 'なし', '-', '無'}.contains(duplicate);
}

/// Combine queries for one verified student. Retain missing and ambiguous
/// records, and replace a grade only on an exact, unique offering match.
({String token, bool pending})? mergeCoursePlannerGrades(
  String captured,
  String stored, {
  bool refreshExisting = true,
}) {
  if (captured == stored) return (token: stored, pending: false);
  const kind = CoursePlannerImportKind.grades;
  final current = _decodeCoursePlannerToken(captured, kind);
  final previous = _decodeCoursePlannerToken(stored, kind);
  if (current == null || previous == null) return null;
  final recent = _gradeRows(current).toList(), prior = _gradeRows(previous).toList();
  final incoming = recent.whereType<_GradeRow>().toList();
  final saved = prior.whereType<_GradeRow>().toList();
  var pending = incoming.length != recent.length || saved.length != prior.length;
  final byOffering = <String, List<_GradeRow>>{}, byTitle = <String, List<_GradeRow>>{};
  for (final row in saved) {
    if (row.offering case final offering?) {
      byOffering.putIfAbsent(offering, () => []).add(row);
    }
    if (row.title.isNotEmpty) byTitle.putIfAbsent(row.title, () => []).add(row);
  }
  final counts = <String, int>{};
  for (final row in incoming) {
    if (row.offering case final offering?) counts.update(offering, (count) => count + 1, ifAbsent: () => 1);
  }
  final replacements = <_GradeRow, _GradeRow>{};
  final additions = <_GradeRow>[];
  for (final row in incoming) {
    final peers = [
      ...byOffering[row.offering] ?? <_GradeRow>[],
      for (final old in byTitle[row.title] ?? <_GradeRow>[])
        if ((old.offering == null || row.offering == null) &&
            (old.year == null || row.year == null || old.year == row.year)) old,
    ];
    if (peers.isEmpty) {
      if (row.title.isNotEmpty || row.offering != null ||
          !saved.any((old) => _sameGradeCells(old, row))) {
        additions.add(row);
      }
    } else if (refreshExisting && !peers.any((old) => _sameGradeCells(old, row))) {
      final old = peers.length == 1 ? peers.single : null;
      final exact = old != null && row.offering != null && old.offering == row.offering &&
          counts[row.offering] == 1 && row.title.isNotEmpty && old.title == row.title &&
          const ['クラス', '学期', '開講所属'].every((key) =>
              (old.cells[key]?.trim() ?? '') == (row.cells[key]?.trim() ?? ''));
      if (exact && _clearGradeResult(row)) {
        replacements[old] = row;
      } else {
        pending = true;
      }
    }
  }
  if (additions.isEmpty && replacements.isEmpty) return (token: stored, pending: pending);
  final grouped = <String, List<List<String>>>{};
  for (final row in [...saved.map((old) => replacements[old] ?? old), ...additions]) {
    final headers = row.cells.keys.toList();
    grouped.putIfAbsent(jsonEncode(headers), () => [headers]).add(row.cells.values.toList());
  }
  if (grouped.values.fold(0, (count, table) => count + table.length) > 12000) return null;
  final token = encodeCoursePlannerHandoff({
    'v': 1,
    'kind': kind.name,
    'tables': [
      for (final rows in grouped.values) {'heading': '単位修得状況照会', 'rows': rows},
    ],
  }, kind);
  return token == null ? null : (token: token, pending: pending);
}
