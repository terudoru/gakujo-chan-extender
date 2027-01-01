import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/services.dart';

import 'gakujo_text_normalization.dart';

const _year = '2026';
const _asset = 'assets/connector_syllabus_$_year.json.gz';
final _code = RegExp(r'^26\d[A-Z][A-Z0-9]{4,5}$');
final _department = RegExp(r'^[A-Z0-9]{2}$');
final _controls = RegExp(r'[\x00-\x1f\x7f-\x9f]');
final _percent = RegExp(r'^\d+(?:\.\d+)?%$');

bool _eligible(Map<String, String> row) {
  final status = row['status']?.trim();
  return row['year'] == _year &&
      _code.hasMatch(row['courseCode'] ?? '') &&
      (row['title']?.trim().isNotEmpty ?? false) &&
      status != null &&
      status.isNotEmpty &&
      status != '不許可';
}

/// Returns only the selected fields, in registration order. An unmatched row
/// has an empty summary and no URL. An unreadable bundle fails the whole read.
Future<List<Map<String, Object>>> readConnectorSyllabi(
  List<Map<String, String>> rows, {
  required bool summaries,
  required bool urls,
}) async {
  if ((!summaries && !urls) || !rows.any(_eligible)) {
    return [
      for (final _ in rows) {if (summaries) 'syllabus': <String, Object>{}},
    ];
  }

  return readConnectorCatalog(
    (catalog) => [
      for (final row in rows)
        _match(row, catalog, summaries: summaries, urls: urls),
    ],
  );
}

/// Run a projection in the decoding isolate. Only the result crosses back.
Future<T> readConnectorCatalog<T>(T Function(ConnectorCatalog) select) async {
  try {
    final data = await rootBundle.load(_asset);
    // Decode once per request off the UI thread. Retain neither the full
    // catalog nor registration data after returning the selected fields.
    return await Isolate.run(() {
      final bytes = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
      final index = jsonDecode(utf8.decode(gzip.decode(bytes))) as Map;
      final courses = index['courses'] as Map;
      final folds = index['folds'] as Map;
      if (index['year'] != _year || courses.isEmpty || folds.isEmpty) {
        throw const FormatException();
      }
      return select(ConnectorCatalog._(courses, folds));
    });
  } on Object {
    // Never include raw asset bytes or registration fields in the error.
    throw const FormatException('同梱のシラバスを読み取れませんでした。');
  }
}

Map<String, Object> _match(
  Map<String, String> row,
  ConnectorCatalog catalog, {
  required bool summaries,
  required bool urls,
}) {
  final result = <String, Object>{
    if (summaries) 'syllabus': <String, Object>{},
  };
  if (!_eligible(row)) return result;
  final code = row['courseCode']!;
  final course = catalog._course(code, row['title']!);
  if (course == null) return result;
  if (summaries) result['syllabus'] = _summary(course.summary);
  if (urls) {
    final department = course.department;
    final locale = course.english ? 'en_US' : 'ja_JP';
    result['syllabusUrl'] =
        'https://syllabus.niigata-u.ac.jp/syllabusHtml/$_year/$department/'
        '${department}_${code}_$locale.html';
  }
  return result;
}

class ConnectorCatalog {
  const ConnectorCatalog._(this._courses, this._folds);

  final Map _courses;
  final Map _folds;

  // Same compatibility decomposition as the generator, without case folding,
  // aliases, partial matches or a title-only fallback.
  String titleKey(String title) => gakujoCourseTitleKey(title, folds: _folds);

  String? classTeacher(String year, String code, String title) {
    if (year != _year || !_code.hasMatch(code)) return null;
    final course = _course(code, title);
    return course == null ? null : _text(course.teacher);
  }

  ({String department, bool english, Map summary, String teacher})? _course(
    String code,
    String title,
  ) {
    if (!_courses.containsKey(code)) return null;
    if (_courses[code] case [
      final String department,
      final String key,
      final bool english,
      final Map summary,
      final String teacher,
    ]) {
      if (!_department.hasMatch(department) || key.isEmpty) {
        throw const FormatException();
      }
      if (titleKey(title) != key) return null;
      return (
        department: department,
        english: english,
        summary: summary,
        teacher: teacher,
      );
    }
    throw const FormatException();
  }
}

String _text(Object? value) {
  if (value is! String ||
      value.trim().isEmpty ||
      value.length > 300 ||
      _controls.hasMatch(value)) {
    throw const FormatException();
  }
  return value;
}

Map<String, Object> _summary(Map summary) {
  const limits = {'keywords': 5, 'topics': 2, 'methods': 1, 'weights': 5};
  final result = <String, Object>{};
  for (final entry in summary.entries) {
    final key = entry.key as String;
    final values = entry.value as List;
    if (!limits.containsKey(key) || values.length > limits[key]!) {
      throw const FormatException();
    }
    if (key == 'weights') {
      result[key] = values.map((pair) {
        if (pair is! Map || pair.length != 2) throw const FormatException();
        final percent = _text(pair['percent']);
        if (!_percent.hasMatch(percent)) throw const FormatException();
        return {'label': _text(pair['label']), 'percent': percent};
      }).toList();
    } else {
      result[key] = values.map(_text).toList();
    }
  }
  return result;
}
