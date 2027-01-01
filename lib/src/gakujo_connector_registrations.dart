import 'dart:convert';
import 'dart:math';

import 'generated/connector_registrations.g.dart';
import 'web_view_service.dart';

/// Reads the registration inquiry for the displayed academic year. A partial
/// result is usable for review. An unreadable inquiry is never an empty list.
Future<({List<Map<String, String>> rows, bool complete})>
readConnectorRegistrations(
  GakujoWebViewController controller,
  bool Function() current,
) => _read(controller, current, _registrations);

/// Each list in `semesters` corresponds to the row at the same index.
/// A known semester can have no weekly meetings. Denials never occupy slots.
Future<
  ({
    List<Map<String, String>> rows,
    bool complete,
    List<List<Map<String, Object>>> semesters,
  })
>
readConnectorRegistrationSchedule(
  GakujoWebViewController controller,
  bool Function() current,
) => _read(controller, current, (data) {
  final result = _registrations(data);
  final lists = data['semesters'];
  if (lists is! List || lists.length != result.rows.length) {
    throw const FormatException();
  }
  var complete = result.complete;
  final semesters = <List<Map<String, Object>>>[];
  for (final (i, row) in result.rows.indexed) {
    final terms = lists[i];
    if (terms is! List || terms.length > 2) throw const FormatException();
    final denied = row['status'] == '不許可';
    final seen = <int>{};
    final entries = <Map<String, Object>>[];
    for (final term in terms) {
      if (term is! Map) throw const FormatException();
      final semester = term['semester'];
      if (semester is! int ||
          semester < 1 ||
          semester > 2 ||
          !seen.add(semester)) {
        throw const FormatException();
      }
      final slots = _meetings(term['meetings']);
      if (slots.isEmpty && !denied) complete = false;
      entries.add({
        'semester': semester,
        'meetings': denied ? <Map<String, int>>[] : slots,
      });
    }
    if (entries.isEmpty && !denied) complete = false;
    semesters.add(entries);
  }
  return (rows: result.rows, complete: complete, semesters: semesters);
}, schedule: true);

List<Map<String, int>> _meetings(Object? value) {
  if (value is! List || value.length > 49) throw const FormatException();
  final seen = <(int, int)>{};
  final slots = <Map<String, int>>[];
  for (final item in value) {
    if (item is! Map) throw const FormatException();
    final day = item['day'];
    final period = item['period'];
    if (day is! int ||
        day < 1 ||
        day > 7 ||
        period is! int ||
        period < 1 ||
        period > 7) {
      throw const FormatException();
    }
    if (seen.add((day, period))) slots.add({'day': day, 'period': period});
  }
  return slots;
}

Future<T> _read<T>(
  GakujoWebViewController controller,
  bool Function() current,
  T Function(Map<String, dynamic>) decode, {
  bool schedule = false,
}) async {
  final random = Random.secure();
  final attempt = base64Url.encode(
    List.generate(18, (_) => random.nextInt(256)),
  );
  final owner = jsonEncode(attempt);
  final timer = Stopwatch()..start();
  void check() {
    if (!current() || timer.elapsed >= const Duration(seconds: 20)) {
      throw Exception('Registration inquiry interrupted');
    }
  }

  Future<Object?> evaluate(String script) => controller
      .runJavaScriptReturningResult(script)
      .timeout(const Duration(seconds: 3));

  check();
  try {
    var script = gakujoConnectorRegistrationsJs({
      'attempt': attempt,
      if (schedule) 'schedule': true,
    });
    while (true) {
      final value = await evaluate(script);
      check();
      if (value is! String || value.length > 512 * 1024) {
        throw const FormatException();
      }
      // Android and WebView2 can quote the entire JavaScript string.
      final result = value.startsWith('"') ? jsonDecode(value) : value;
      if (result != 'pending') {
        return decode(jsonDecode(result as String) as Map<String, dynamic>);
      }
      await Future<void>.delayed(const Duration(milliseconds: 150));
      check();
      script = 'window.__mbgConnectorRegistrations?.take($owner) ?? null';
    }
  } on Object {
    try {
      // Successful reads consume the result. This also aborts a pending GET
      // without affecting a newer capture on the same page.
      await evaluate(
        'window.__mbgConnectorRegistrations?.cancel($owner) ?? null',
      );
    } on Object {
      // The document can already have been replaced.
    }
    // WebView and JSON exceptions may quote page data.
    throw Exception('Registration inquiry failed');
  }
}

final _code = RegExp(r'^\d{3}[A-Z][A-Z0-9]{4,5}$');
final _year = RegExp(r'^(19|20)\d{2}$');
final _credits = RegExp(r'^\d{1,3}(?:\.\d{1,2})?$');
final _privateText = RegExp(
  r'[\x00-\x1f\x7f@<>]|https?:|//|(?:^|\s)/|[?&]\w+=|gakujo\.|campusweb|\.do\b|_flow|_eventId|javascript:|mailto:|'
  r'学籍番号|在籍番号|学生番号|氏名|メールアドレス|電話番号|担当教員|教員名|担当者|アカウント|'
  r'\b\d{2}[a-z]\d{4}[a-z]\b|\d{7,}',
  caseSensitive: false,
);

({List<Map<String, String>> rows, bool complete}) _registrations(Object? data) {
  if (data is! Map || data['complete'] is! bool || data['rows'] is! List) {
    throw const FormatException();
  }
  final items = data['rows'] as List;
  if (items.length > 500) throw const FormatException();
  final rows = <Map<String, String>>[];
  for (final item in items) {
    if (item is! Map) throw const FormatException();
    final code = item['courseCode'];
    final title = item['title'];
    final credits = item['credits'];
    final year = item['year'];
    if (code is! String ||
        !_code.hasMatch(code) ||
        title is! String ||
        title.trim().isEmpty ||
        title.length > 140 ||
        _privateText.hasMatch(title) ||
        (credits != null &&
            (credits is! String || !_credits.hasMatch(credits))) ||
        (year != null && (year is! String || !_year.hasMatch(year)))) {
      throw const FormatException();
    }
    rows.add({
      'courseCode': code,
      'title': title.trim(),
      'status': switch (item['status']) {
        '許可' || '許可済' || '履修許可' => '許可',
        '申請中' => '申請中',
        '不許可' => '不許可',
        _ => '要確認',
      },
      if (credits is String) 'credits': credits,
      if (year is String) 'year': year,
    });
  }
  return (rows: rows, complete: data['complete'] as bool);
}
