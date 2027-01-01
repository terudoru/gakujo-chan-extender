part of 'gakujo_connector.dart';

typedef AgendaRows = ({List<Map<String, String>> rows, bool complete});

const _registrationOptions = {
  AgendaExtra.registrationSchedule,
  AgendaExtra.syllabus,
  AgendaExtra.syllabusUrl,
};

const _days = ['', '月', '火', '水', '木', '金', '土', '日'];
String _date(DateTime date) => date.toIso8601String().substring(0, 10);

/// The four terms of one academic year. Never substitute another year's dates.
class AgendaYear {
  AgendaYear._(this.year, this.source, this._terms);
  final int year;
  final String source;
  final List<GakujoAcademicTerm> _terms;

  static Future<AgendaYear> load(
    int year,
    Future<List<GakujoAcademicTerm>> Function(int year) fetch,
    bool Function() current,
  ) async {
    void check() {
      if (!current()) {
        throw const ConnectorException('学情の画面が変わりました。内容を再取得してください。');
      }
    }

    check();
    List<GakujoAcademicTerm> published;
    try {
      published = await fetch(year);
    } on Object {
      published = const [];
    }
    check();
    for (final (source, candidates) in [
      ('published', published),
      ('bundled', GakujoAcademicCalendar.officialTerms),
    ]) {
      final terms = candidates.where((t) => t.academicYear == year).toList()
        ..sort((a, b) => a.start.compareTo(b.start));
      if (terms.length != 4) continue;
      final normalized = <GakujoAcademicTerm>[];
      for (final (i, term) in terms.indexed) {
        if (term.name != '第${i + 1}ターム' ||
            GakujoAcademicCalendar.academicYearFor(term.start) != year ||
            GakujoAcademicCalendar.academicYearFor(term.end) != year ||
            term.start.isAfter(term.end) ||
            (i > 0 && !terms[i - 1].end.isBefore(term.start))) {
          break;
        }
        final merged = GakujoAcademicCalendar.mergeWithBuiltInDetails(term);
        if (merged.classDaySwaps.any((s) => s.weekday < 1 || s.weekday > 7)) {
          break;
        }
        normalized.add(
          GakujoAcademicTerm(
            academicYear: year,
            name: term.name,
            start: term.start,
            end: term.end,
            sourceUrl: '',
            classDaySwaps: merged.classDaySwaps,
            noClassDates: merged.noClassDates,
          ),
        );
      }
      if (normalized.length == 4) return AgendaYear._(year, source, normalized);
    }
    throw ConnectorException('$year年度の4タームを確認できませんでした。年間学年暦を外してお試しください。');
  }

  Map<String, Object> toJson() => {
    'year': year,
    'source': source,
    'terms': [
      for (final t in _terms)
        {
          'name': t.name,
          'start': _date(t.start),
          'end': _date(t.end),
          'noClassDates': t.noClassDates.map(_date).toList(),
          'swaps': [
            for (final s in t.classDaySwaps)
              {'date': _date(s.date), 'weekday': s.weekday},
          ],
        },
    ],
  };
  Iterable<String> get labels sync* {
    yield '$year年度 年間学年暦（${source == 'published' ? '大学公表分' : 'アプリ同梱分'}）';
    for (final t in _terms) {
      yield '${t.name}　${_date(t.start)}〜${_date(t.end)}';
      if (t.noClassDates.isNotEmpty) {
        yield '通常授業のない日（個別の予定は別途確認）　${t.noClassDates.map(_date).join('、')}';
      }
      for (final s in t.classDaySwaps) {
        yield '授業振替日　${_date(s.date)}は${_days[s.weekday]}曜の授業';
      }
    }
  }
}

AgendaRows _creditRows(AgendaRows? input) {
  const failure = ConnectorException('区分別の修得単位数を確認できませんでした。項目を外してお試しください。');
  if (input == null) throw failure;
  final rows = <Map<String, String>>[];
  for (final row in input.rows) {
    final category = row['category']?.trim() ?? '';
    final earned = row['earned'] ?? '';
    if (category.isEmpty ||
        category.runes.length > 140 ||
        RegExp(r'[\x00-\x1f\x7f]').hasMatch(category) ||
        !RegExp(r'^\d{1,3}(?:\.\d{1,2})?$').hasMatch(earned)) {
      throw failure;
    }
    rows.add({'category': category, 'earned': earned});
  }
  return (rows: rows, complete: input.complete);
}

const _badRegistration = ConnectorException(
  '履修の時間割またはシラバスを確認できませんでした。項目を外してお試しください。',
);

List<Map<String, Object>> _registrationRows(
  List<Map<String, String>> rows,
  Set<AgendaExtra> extras,
  List<List<Map<String, Object>>>? semesters,
  List<Map<String, Object>>? syllabi,
  String Function(String) field,
) {
  final schedule = extras.contains(AgendaExtra.registrationSchedule);
  final summaries = extras.contains(AgendaExtra.syllabus);
  final urls = extras.contains(AgendaExtra.syllabusUrl);
  if ((schedule && semesters?.length != rows.length) ||
      ((summaries || urls) && syllabi?.length != rows.length)) {
    throw _badRegistration;
  }
  return [
    for (final (i, row) in rows.indexed)
      {
        for (final key in const [
          'courseCode',
          'title',
          'status',
          'year',
          'credits',
        ])
          if (row[key] case final value?) key: field(value),
        if (schedule)
          'semesters': _semesters(
            semesters![i],
            denied: row['status'] == '不許可',
          ),
        if ((summaries || urls) &&
            row['status'] != '不許可' &&
            row['year'] == '2026') ...{
          if (summaries) 'syllabus': _summary(syllabi![i]['syllabus']),
          if (urls)
            if (syllabi![i]['syllabusUrl'] case final String url)
              'syllabusUrl': _officialLink(url, row['courseCode']),
        },
      },
  ];
}

List<Map<String, Object>> _semesters(
  List<Map<String, Object>> entries, {
  required bool denied,
}) {
  final seen = <int>{};
  return entries.map((entry) {
    final semester = entry['semester'];
    final meetings = entry['meetings'];
    if (semester is! int ||
        semester < 1 ||
        semester > 2 ||
        !seen.add(semester) ||
        meetings is! List) {
      throw _badRegistration;
    }
    final slots = <(int, int)>{};
    for (final m in meetings) {
      if (m case {'day': final int d, 'period': final int p}
          when d >= 1 && d <= 7 && p >= 1 && p <= 7) {
        slots.add((d, p));
      } else {
        throw _badRegistration;
      }
    }
    return <String, Object>{
      'semester': semester,
      'meetings': [
        if (!denied)
          for (final (d, p) in slots) {'day': d, 'period': p},
      ],
    };
  }).toList();
}

String _officialLink(String url, String? code) {
  final match = RegExp(
    r'^https://syllabus\.niigata-u\.ac\.jp/syllabusHtml/2026/([0-9A-Z]{2})/\1_([A-Z0-9]+)_(?:ja_JP|en_US)\.html$',
  ).firstMatch(url);
  if (match == null || match[2] != code) throw _badRegistration;
  return url;
}

Map<String, Object> _summary(Object? source) {
  if (source == null) return {};
  if (source is! Map) throw _badRegistration;
  String text(Object? v) {
    if (v is! String ||
        v.trim().isEmpty ||
        v.runes.length > 300 ||
        RegExp(r'[\x00-\x1f\x7f]').hasMatch(v)) {
      throw _badRegistration;
    }
    return v;
  }

  final result = <String, Object>{};
  for (final (key, max) in [
    ('topics', 2),
    ('methods', 1),
    ('keywords', 5),
    ('weights', 5),
  ]) {
    final values = source[key];
    if (values == null) continue;
    if (values is! List || values.length > max) throw _badRegistration;
    if (values.isEmpty) continue;
    if (key != 'weights') {
      result[key] = values.map(text).toList();
      continue;
    }
    final weights = <Map<String, String>>[];
    for (final item in values) {
      if (item is! Map) throw _badRegistration;
      final value = text(item['percent']);
      if (!RegExp(r'^\d{1,3}(?:\.\d+)?%$').hasMatch(value) ||
          double.parse(value.substring(0, value.length - 1)) > 100) {
        throw _badRegistration;
      }
      weights.add({'label': text(item['label']), 'percent': value});
    }
    result[key] = weights;
  }
  return result;
}

Iterable<String> _registrationLabels(
  Map<String, Object> row,
  Set<AgendaExtra> extras,
) sync* {
  if (row['semesters'] case final List<Map<String, Object>> semesters) {
    if (semesters.isEmpty) yield row['status'] == '不許可' ? '学期不明' : '学期・時限不明';
    for (final entry in semesters) {
      if (row['status'] == '不許可') {
        yield '第${entry['semester']}学期（不許可）';
        continue;
      }
      final slots = entry['meetings'] as List<Map<String, int>>;
      yield '第${entry['semester']}学期　${slots.isEmpty ? '時限不明' : slots.map((s) => '${_days[s['day']!]}曜${s['period']}限').join('、')}';
    }
  }
  if (row['status'] == '不許可') return;
  if (extras.contains(AgendaExtra.syllabus)) {
    final s = row['syllabus'] as Map<String, Object>?;
    if (s == null || s.isEmpty) yield 'シラバス要点　未収録';
    if (s?['keywords'] case final List<String> list) {
      yield 'キーワード　${list.join('、')}';
    }
    if (s?['topics'] case final List<String> list) {
      yield '授業計画の例　${list.join('／')}';
    }
    if (s?['weights'] case final List<Map<String, String>> list) {
      yield '評価配点　${list.map((w) => "${w['label']} ${w['percent']}").join('、')}';
    }
    if (s?['methods'] case final List<String> list) {
      yield '評価方法　${list.join('、')}';
    }
  }
  if (extras.contains(AgendaExtra.syllabusUrl)) {
    yield '公式シラバス　${row['syllabusUrl'] ?? '未収録'}';
  }
}
