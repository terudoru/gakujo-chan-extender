import 'dart:convert';
import 'dart:io';

import 'package:morebettergakujo_flutter/src/gakujo_academic_calendar.dart';
import 'package:morebettergakujo_flutter/src/gakujo_assignment.dart';
import 'package:morebettergakujo_flutter/src/gakujo_calendar_export.dart';
import 'package:test/test.dart';

void main() {
  test('coursesFromJson normalizes and sorts useful courses', () {
    final courses = GakujoCalendarExport.coursesFromJson('''
[
  {"title":"人工知能入門","weekday":3,"period":4,"location":"F-271"},
  {"title":"","weekday":3,"period":4},
  {"title":"日本国憲法","weekday":1,"period":1,"location":"E-260"},
  {"title":"日本国憲法","weekday":1,"period":1,"location":"E-260"}
]
''');

    expect(courses, hasLength(2));
    expect(courses.first.title, '日本国憲法');
    expect(courses.last.title, '人工知能入門');
  });

  test('coursesFromJson rejects normalized and malformed source dates', () {
    final courses = GakujoCalendarExport.coursesFromJson('''
[
  {"title":"存在しない日","weekday":1,"period":1,"sourceDate":"2026-02-30"},
  {"title":"存在しない月","weekday":2,"period":1,"sourceDate":"2026-13-01"},
  {"title":"余分な接尾辞","weekday":3,"period":1,"sourceDate":"2026-06-23garbage"},
  {"title":"うるう日","period":1,"sourceDate":"2028-02-29"}
]
''');

    expect(courses, hasLength(4));
    final byTitle = {for (final course in courses) course.title: course};
    expect(byTitle['存在しない日']?.sourceDate, isNull);
    expect(byTitle['存在しない月']?.sourceDate, isNull);
    expect(byTitle['余分な接尾辞']?.sourceDate, isNull);
    expect(byTitle['うるう日']?.sourceDate, DateTime(2028, 2, 29));
    expect(byTitle['うるう日']?.weekday, DateTime.tuesday);
  });

  test('coursesFromJson rejects calendar grid noise as courses', () {
    final courses = GakujoCalendarExport.coursesFromJson('''
[
  {"title":"1","weekday":1,"period":1},
  {"title":"2026/06/30","weekday":2,"period":1},
  {"title":"Tue","weekday":2,"period":1},
  {"title":"物理学基礎BⅠ","weekday":2,"period":1,"location":"F-271"}
]
''');

    expect(courses, hasLength(1));
    expect(courses.single.title, '物理学基礎BⅠ');
  });

  test('coursesFromJson rejects aggregated sidebar schedule summaries', () {
    final courses = GakujoCalendarExport.coursesFromJson('''
[
  {
    "title":"29 1限:日本国憲法@総合教育研究棟 E-260 2限:日本国憲法@総合教育研究棟 E-260 [小テスト][262G7070 日本国憲法]小テスト4【2026/06/29まで】",
    "weekday":1,
    "period":1,
    "courseCode":"262G7070"
  },
  {
    "title":"2 2限:コンピュータ基礎@未定 3限:協創経営概論@工学部 101 4限:協創経営概論@工学部 101 5限:人工知能入門@総合教育研究棟 E-260",
    "weekday":4,
    "period":1,
    "courseCode":"260T0505"
  },
  {
    "title":"日本国憲法",
    "weekday":1,
    "period":1,
    "location":"総合教育研究棟 E-260",
    "courseCode":"262G7070"
  }
]
''');

    expect(courses, hasLength(1));
    expect(courses.single.title, '日本国憲法');
  });

  test('filterCoursesForTerm keeps only courses inside selected term', () {
    final courses = GakujoCalendarExport.coursesFromJson('''
[
  {
    "title":"第1ターム科目",
    "weekday":1,
    "period":1,
    "sourceDate":"2026-05-11"
  },
  {
    "title":"第2ターム科目",
    "weekday":2,
    "period":2,
    "sourceDate":"2026-06-23"
  }
]
''');

    final filtered = GakujoCalendarExport.filterCoursesForTerm(
      courses: courses,
      termRange: GakujoCalendarTermRange(
        start: DateTime(2026, 6, 10),
        end: DateTime(2026, 8, 5),
      ),
      termName: '第2ターム',
    );

    expect(filtered, hasLength(1));
    expect(filtered.single.title, '第2ターム科目');
  });

  test('manual ranges use source dates even when courses have term codes', () {
    final courses = GakujoCalendarExport.coursesFromJson('''
[
  {
    "title":"範囲外の第1ターム科目",
    "weekday":1,
    "period":1,
    "courseCode":"261T0001",
    "sourceDate":"2026-05-11"
  },
  {
    "title":"範囲内の第2ターム科目",
    "weekday":2,
    "period":2,
    "courseCode":"262G5023",
    "sourceDate":"2026-07-07"
  }
]
''');

    final filtered = GakujoCalendarExport.filterCoursesForTerm(
      courses: courses,
      termRange: GakujoCalendarTermRange(
        start: DateTime(2026, 6, 10),
        end: DateTime(2026, 8, 5),
      ),
    );

    expect(filtered.map((course) => course.title), ['範囲内の第2ターム科目']);
  });

  test('manual ranges use source dates for ambiguous code-zero courses', () {
    final courses = GakujoCalendarExport.coursesFromJson('''
[
  {
    "title":"範囲外の通年扱い科目",
    "weekday":1,
    "period":1,
    "courseCode":"260T0001",
    "termHint":"第2ターム",
    "sourceDate":"2026-05-11"
  },
  {
    "title":"範囲内の通年扱い科目",
    "weekday":2,
    "period":2,
    "courseCode":"260G5023",
    "termHint":"第1ターム",
    "sourceDate":"2026-07-07"
  }
]
''');

    final filtered = GakujoCalendarExport.filterCoursesForTerm(
      courses: courses,
      termRange: GakujoCalendarTermRange(
        start: DateTime(2026, 6, 10),
        end: DateTime(2026, 8, 5),
      ),
    );

    expect(filtered.map((course) => course.title), ['範囲内の通年扱い科目']);
  });

  test('manual ranges keep weekly cells without an observed source date', () {
    final courses = GakujoCalendarExport.coursesFromJson('''
[
  {
    "title":"日付リンクのない通常授業",
    "weekday":3,
    "period":2,
    "courseCode":"261G5001",
    "termHint":"第1ターム"
  },
  {
    "title":"日付リンクのない通年授業",
    "weekday":5,
    "period":3,
    "courseCode":"260G5002",
    "termHint":"第4ターム"
  }
]
''');

    final filtered = GakujoCalendarExport.filterCoursesForTerm(
      courses: courses,
      termRange: GakujoCalendarTermRange(
        start: DateTime(2026, 6, 10),
        end: DateTime(2026, 8, 5),
      ),
    );

    expect(filtered.map((course) => course.title), [
      '日付リンクのない通常授業',
      '日付リンクのない通年授業',
    ]);
  });

  test('filterCoursesForTerm keeps courses that carry no term metadata', () {
    // A weekly-grid Friday cell can be extracted with no course code, source
    // date, or term hint. It must survive term filtering rather than being
    // dropped just because sibling courses do carry metadata.
    final courses = GakujoCalendarExport.coursesFromJson('''
[
  {
    "title":"月曜の授業",
    "weekday":1,
    "period":1,
    "sourceDate":"2026-06-23"
  },
  {
    "title":"金曜の授業",
    "weekday":5,
    "period":1
  }
]
''');

    final filtered = GakujoCalendarExport.filterCoursesForTerm(
      courses: courses,
      termRange: GakujoCalendarTermRange(
        start: DateTime(2026, 6, 10),
        end: DateTime(2026, 8, 5),
      ),
      termName: '第2ターム',
    );

    final titles = filtered.map((course) => course.title).toList();
    expect(titles, containsAll(<String>['月曜の授業', '金曜の授業']));
  });

  test('filterCoursesForTerm merges duplicate slots without term metadata', () {
    final courses = GakujoCalendarExport.coursesFromJson('''
[
  {
    "title":"情報数学",
    "weekday":1,
    "period":1,
    "location":""
  },
  {
    "title":"情報数学",
    "weekday":1,
    "period":1,
    "location":"A-101"
  }
]
''');

    final filtered = GakujoCalendarExport.filterCoursesForTerm(
      courses: courses,
      termRange: GakujoCalendarTermRange(
        start: DateTime(2026, 6, 10),
        end: DateTime(2026, 8, 5),
      ),
    );

    expect(filtered, hasLength(1));
    expect(filtered.single.location, 'A-101');
  });

  test('filterCoursesForTerm keeps undated same-title classes on another day',
      () {
    // A dated Monday occurrence does not prove that an undated Wednesday cell
    // with the same title is a make-up class. It can be a genuine twice-weekly
    // class, so both slots must survive unless stronger exception data exists.
    final courses = GakujoCalendarExport.coursesFromJson('''
[
  {"title":"日本国憲法","weekday":1,"period":1,"sourceDate":"2026-06-29"},
  {"title":"日本国憲法","weekday":3,"period":1},
  {"title":"物理学基礎BⅠ","weekday":5,"period":1}
]
''');

    final filtered = GakujoCalendarExport.filterCoursesForTerm(
      courses: courses,
      termRange: GakujoCalendarTermRange(
        start: DateTime(2026, 6, 10),
        end: DateTime(2026, 8, 5),
      ),
      termName: '第2ターム',
    );

    final byWeekday = {
      for (final course in filtered) course.weekday: course.title,
    };
    expect(byWeekday[DateTime.monday], '日本国憲法');
    expect(byWeekday[DateTime.wednesday], '日本国憲法');
    expect(byWeekday[DateTime.friday], '物理学基礎BⅠ');
  });

  test('coursesFromJson keeps explicit weekday when source date is different',
      () {
    final courses = GakujoCalendarExport.coursesFromJson('''
[
  {
    "title":"水曜欄の授業",
    "weekday":3,
    "period":2,
    "sourceDate":"2026-06-23"
  }
]
''');

    expect(courses.single.weekday, DateTime.wednesday);
  });

  test('filterCoursesForTerm uses course number term digit first', () {
    final courses = GakujoCalendarExport.coursesFromJson('''
[
  {
    "title":"第1ターム科目",
    "weekday":1,
    "period":1,
    "courseCode":"261T0001",
    "sourceDate":"2026-06-23"
  },
  {
    "title":"第2ターム科目",
    "weekday":2,
    "period":2,
    "courseCode":"262G5023"
  },
  {
    "title":"通年扱い未選択",
    "weekday":3,
    "period":3,
    "courseCode":"260G3010"
  },
  {
    "title":"通年扱い選択済み",
    "weekday":4,
    "period":4,
    "courseCode":"260G3011",
    "termHint":"第2ターム 第3ターム"
  }
]
''');

    final filtered = GakujoCalendarExport.filterCoursesForTerm(
      courses: courses,
      termRange: GakujoCalendarTermRange(
        start: DateTime(2026, 6, 10),
        end: DateTime(2026, 8, 5),
      ),
      termName: '第2ターム',
    );

    expect(
      filtered.map((course) => course.title),
      ['第2ターム科目', '通年扱い選択済み'],
    );
  });

  test('filterCoursesForTerm keeps the selected term timetable slots', () {
    final courses = GakujoCalendarExport.filterCoursesForTerm(
      courses: GakujoCalendarExport.coursesFromJson('''
[
  {"title":"エンジニアのためのデータサイエンス入門","weekday":1,"period":1,"courseCode":"261G3009"},
  {"title":"エンジニアのためのデータサイエンス入門","weekday":1,"period":2,"courseCode":"261G3009"},
  {"title":"総合技術科学演習","weekday":1,"period":3,"courseCode":"261T0002"},
  {"title":"総合技術科学演習","weekday":1,"period":4,"courseCode":"261T0002"},
  {"title":"アントレプレナーシップ","weekday":2,"period":3,"courseCode":"261T0504"},
  {"title":"基礎数理Ａ I","weekday":2,"period":4,"courseCode":"262G6013"},
  {"title":"半導体産業概論","weekday":2,"period":5,"courseCode":"262T0055"},
  {"title":"ドイツ語圏グローバル理解 3","weekday":3,"period":2,"courseCode":"261G1005"},
  {"title":"ロシア語圏グローバル理解 1","weekday":3,"period":2,"courseCode":"262G1020"},
  {"title":"エンジニアのためのデータサイエンス入門","weekday":3,"period":3,"courseCode":"261G4258"},
  {"title":"基礎数理Ａ I","weekday":3,"period":4,"courseCode":"261G4258"},
  {"title":"ウェアラブルデザイン","weekday":3,"period":5,"courseCode":"262G3213"},
  {"title":"コンピュータ基礎","weekday":4,"period":2,"courseCode":"260T0505","termHint":"第1ターム 第2ターム"},
  {"title":"協創経営概論","weekday":4,"period":3,"courseCode":"262T0502"},
  {"title":"協創経営概論","weekday":4,"period":4,"courseCode":"262T0502"},
  {"title":"人工知能入門","weekday":4,"period":5,"courseCode":"260G3010","termHint":"第1ターム 第2ターム"},
  {"title":"物理学基礎BⅠ","weekday":2,"period":1,"courseCode":"262G5023"},
  {"title":"物理学基礎BⅠ","weekday":5,"period":1,"courseCode":"262G5023"},
  {"title":"日本国憲法","weekday":1,"period":1,"courseCode":"262G7070"},
  {"title":"日本国憲法","weekday":1,"period":2,"courseCode":"262G7070"},
  {"title":"人間支援感性科学概論","weekday":1,"period":3,"courseCode":"262T0501"},
  {"title":"人間支援感性科学概論","weekday":1,"period":4,"courseCode":"262T0501"},
  {"title":"基礎数理Ａ I","weekday":5,"period":4,"courseCode":"262G6013"}
]
'''),
      termRange: GakujoCalendarTermRange(
        start: DateTime(2026, 6, 10),
        end: DateTime(2026, 8, 5),
      ),
      termName: '第2ターム',
    );

    expect(
      courses.map((course) => '${course.weekday}-${course.period}').toSet(),
      {
        '1-1',
        '1-2',
        '1-3',
        '1-4',
        '2-1',
        '2-4',
        '2-5',
        '3-2',
        '3-5',
        '4-2',
        '4-3',
        '4-4',
        '4-5',
        '5-1',
        '5-4',
      },
    );
    expect(courses.any((course) => course.weekday == DateTime.saturday), false);
    expect(courses.any((course) => course.weekday == DateTime.sunday), false);
    expect(
      courses.where((course) => course.title == '総合技術科学演習'),
      isEmpty,
    );
  });

  test('filterCoursesForTerm does not keep zero-term codes by date alone', () {
    final courses = GakujoCalendarExport.coursesFromJson('''
[
  {
    "title":"通年扱い未確認",
    "weekday":2,
    "period":1,
    "courseCode":"260G3010",
    "sourceDate":"2026-06-23"
  }
]
''');

    final filtered = GakujoCalendarExport.filterCoursesForTerm(
      courses: courses,
      termRange: GakujoCalendarTermRange(
        start: DateTime(2026, 6, 10),
        end: DateTime(2026, 8, 5),
      ),
      termName: '第2ターム',
    );

    expect(filtered, isEmpty);
  });

  test('filterCoursesForTerm merges same course with missing location', () {
    final courses = GakujoCalendarExport.coursesFromJson('''
[
  {
    "title":"ロシア語圏グローバル理解 1",
    "weekday":3,
    "period":1,
    "courseCode":"262G1020",
    "location":"",
    "termHint":"第2ターム"
  },
  {
    "title":"ロシア語圏グローバル理解 1",
    "weekday":3,
    "period":1,
    "courseCode":"262G1020",
    "location":"総合教育研究棟 F-271",
    "termHint":"第2ターム"
  }
]
''');

    final filtered = GakujoCalendarExport.filterCoursesForTerm(
      courses: courses,
      termRange: GakujoCalendarTermRange(
        start: DateTime(2026, 6, 10),
        end: DateTime(2026, 8, 5),
      ),
      termName: '第2ターム',
    );

    expect(filtered, hasLength(1));
    expect(filtered.single.location, '総合教育研究棟 F-271');
  });

  test('extractionFromJson reads courses and a term range from page text', () {
    final extraction = GakujoCalendarExport.extractionFromJson(
      '''
{
  "courses": [
    {"title":"日本国憲法","weekday":1,"period":1,"location":"E-260"}
  ],
  "termRangeText": "第2ターム 授業期間 2026年6月11日～2026年8月8日"
}
''',
      referenceDate: DateTime(2026, 6, 29),
    );

    expect(extraction.courses, hasLength(1));
    expect(extraction.termRange?.start, DateTime(2026, 6, 11));
    expect(extraction.termRange?.end, DateTime(2026, 8, 8));
  });

  test('coursesFromJson merges single same-slot official Google fields', () {
    final courses = GakujoCalendarExport.coursesFromJson('''
[
      {
        "title": "AI入門",
        "weekday": 3,
        "period": 4,
        "location": "",
        "courseCode": "262G5001"
      },
      {
        "title": "人工知能入門（Gコード）",
        "weekday": 3,
        "period": 4,
        "location": "工学部 101",
        "courseCode": "262G5001",
        "officialTitle": "人工知能入門（Gコード）",
    "officialLocation": "工学部 101",
    "officialDescription": "Googleスケジュール連携の説明"
  }
]
''');

    expect(courses, hasLength(1));
    expect(courses.single.title, 'AI入門');
    expect(
      GakujoCalendarExport.displayTitleForCourse(courses.single),
      '人工知能入門（Gコード）',
    );
    expect(
      GakujoCalendarExport.displayLocationForCourse(courses.single),
      '工学部 101',
    );
    expect(courses.single.officialDescription, 'Googleスケジュール連携の説明');
  });

  test('coursesFromJson does not merge unrelated singleton same-slot data', () {
    final courses = GakujoCalendarExport.coursesFromJson('''
[
  {
    "title": "線形代数",
    "weekday": 3,
    "period": 4
  },
  {
    "title": "英語",
    "weekday": 3,
    "period": 4,
    "officialTitle": "英語",
    "officialLocation": "B-201"
  }
]
''');

    expect(courses, hasLength(2));
    expect(
      courses.map(GakujoCalendarExport.displayTitleForCourse),
      unorderedEquals(['線形代数', '英語']),
    );
  });

  test('coursesFromJson does not merge different complete course codes', () {
    final courses = GakujoCalendarExport.coursesFromJson('''
[
  {
    "title": "人工知能入門",
    "weekday": 3,
    "period": 4,
    "courseCode": "262G5001"
  },
  {
    "title": "人工知能入門（公式）",
    "weekday": 3,
    "period": 4,
    "courseCode": "262G5002",
    "officialTitle": "人工知能入門"
  }
]
''');

    expect(courses, hasLength(2));
    expect(
      courses.map((course) => course.courseCode),
      unorderedEquals(['262G5001', '262G5002']),
    );
  });

  test(
      'coursesFromJson does not slot-merge no-code official data into coded course',
      () {
    final courses = GakujoCalendarExport.coursesFromJson('''
[
  {
    "title": "第2タームの授業",
    "weekday": 2,
    "period": 1,
    "courseCode": "262G5023"
  },
  {
    "title": "第1タームの別授業",
    "weekday": 2,
    "period": 1,
    "officialTitle": "第1タームの別授業",
    "officialLocation": "F-271",
    "sourceDate": "2026-05-12"
  }
]
''');

    expect(courses, hasLength(2));
    expect(
      courses.map(GakujoCalendarExport.displayTitleForCourse),
      unorderedEquals(['第2タームの授業', '第1タームの別授業']),
    );
  });

  test(
      'coursesFromJson does not merge term-unknown official data into coded course',
      () {
    final courses = GakujoCalendarExport.coursesFromJson('''
[
  {
    "title": "同名授業",
    "weekday": 2,
    "period": 1,
    "courseCode": "261T0001"
  },
  {
    "title": "同名授業",
    "weekday": 2,
    "period": 1,
    "officialTitle": "同名授業",
    "officialLocation": "F-271",
    "sourceDate": "2026-06-23"
  }
]
''');

    expect(courses, hasLength(2));
  });

  test('coursesFromJson does not merge official term text against course code',
      () {
    final courses = GakujoCalendarExport.coursesFromJson('''
[
  {
    "title": "同名授業",
    "weekday": 2,
    "period": 1,
    "courseCode": "262G5023"
  },
  {
    "title": "同名授業",
    "weekday": 2,
    "period": 1,
    "officialTitle": "同名授業",
    "officialLocation": "F-271",
    "termHint": "第1ターム"
  }
]
''');

    expect(courses, hasLength(2));
  });

  test('coursesFromJson keeps competing same-slot official courses separate',
      () {
    final courses = GakujoCalendarExport.coursesFromJson('''
[
  {
    "title": "集中講義A",
    "weekday": 5,
    "period": 3,
    "officialTitle": "集中講義A"
  },
  {
    "title": "集中講義B",
    "weekday": 5,
    "period": 3,
    "officialTitle": "集中講義B"
  }
]
''');

    expect(courses, hasLength(2));
    expect(
      courses.map(GakujoCalendarExport.displayTitleForCourse),
      ['集中講義A', '集中講義B'],
    );
  });

  test('termRangeFromText reads month-day ranges using the selected year', () {
    final range = GakujoCalendarExport.termRangeFromText(
      '第1ターム 授業期間 4月8日（水）～6月10日（水）',
      referenceDate: DateTime(2026, 4, 20),
    );

    expect(range?.start, DateTime(2026, 4, 8));
    expect(range?.end, DateTime(2026, 6, 10));
  });

  test('yearless term ranges use the academic year at midnight in Japan', () {
    for (final (moment, year) in [
      (DateTime.utc(2026, 3, 31, 14, 59), 2025),
      (DateTime.utc(2026, 3, 31, 15), 2026),
      (DateTime.utc(2026, 3, 31, 16), 2026),
    ]) {
      final range = GakujoCalendarExport.termRangeFromText(
        '第1ターム 4月8日～6月10日',
        referenceDate: japanWallClock(moment),
      );

      expect(range?.start, DateTime(year, 4, 8), reason: '$moment');
      expect(range?.end, DateTime(year, 6, 10), reason: '$moment');
    }
  });

  void expectEquivalentTermRanges(
    String fullWidth,
    String halfWidth, {
    required DateTime referenceDate,
  }) {
    final fullWidthRange = GakujoCalendarExport.termRangeFromText(
      fullWidth,
      referenceDate: referenceDate,
    );
    final halfWidthRange = GakujoCalendarExport.termRangeFromText(
      halfWidth,
      referenceDate: referenceDate,
    );

    expect(halfWidthRange, isNotNull, reason: halfWidth);
    expect(fullWidthRange, isNotNull, reason: fullWidth);
    expect(fullWidthRange?.start, halfWidthRange?.start, reason: fullWidth);
    expect(fullWidthRange?.end, halfWidthRange?.end, reason: fullWidth);
  }

  test('termRangeFromText normalizes full-width month-day digits', () {
    expectEquivalentTermRanges(
      '第1ターム 授業期間 ４月８日（水）～６月１０日（水）',
      '第1ターム 授業期間 4月8日（水）～6月10日（水）',
      referenceDate: DateTime(2026, 4, 20),
    );
  });

  test('termRangeFromText normalizes full-width full-date digits', () {
    expectEquivalentTermRanges(
      '第１ターム 授業期間 ２０２６年４月８日～２０２６年６月８日',
      '第1ターム 授業期間 2026年4月8日～2026年6月8日',
      referenceDate: DateTime(2026, 4, 20),
    );
  });

  test('termRangeFromText normalizes full-width date slashes', () {
    expectEquivalentTermRanges(
      '第1ターム 授業期間 2026／4／8～2026／6／8',
      '第1ターム 授業期間 2026/4/8～2026/6/8',
      referenceDate: DateTime(2026, 4, 20),
    );
  });

  test('termRangeFromText normalizes full-width date hyphens', () {
    expectEquivalentTermRanges(
      '第2ターム 授業期間 2026－06－11～2026－08－08',
      '第2ターム 授業期間 2026-06-11 - 2026-08-08',
      referenceDate: DateTime(2026, 6, 29),
    );
  });

  test('termRangeFromText accepts a full-width month-day hyphen', () {
    expectEquivalentTermRanges(
      '第1ターム 授業期間 ４月８日－６月１０日',
      '第1ターム 授業期間 4月8日-6月10日',
      referenceDate: DateTime(2026, 4, 20),
    );
  });

  test('termRangeFromText matches a half-width target to full-width text', () {
    final range = GakujoCalendarExport.termRangeFromText(
      '時間割 第１ターム 授業期間 ２０２６年４月８日～２０２６年６月８日 '
      '第２ターム 授業期間 ２０２６年６月１０日～２０２６年８月５日',
      referenceDate: DateTime(2026, 7, 1),
      targetTermName: '第1ターム',
    );

    expect(range?.start, DateTime(2026, 4, 8));
    expect(range?.end, DateTime(2026, 6, 8));
  });

  test('termRangeFromText reads hyphenated full-date ranges', () {
    final range = GakujoCalendarExport.termRangeFromText(
      '第2ターム 授業期間 2026-06-11 - 2026-08-08',
      referenceDate: DateTime(2026, 6, 29),
    );

    expect(range?.start, DateTime(2026, 6, 11));
    expect(range?.end, DateTime(2026, 8, 8));
  });

  test('termRangeFromText does not reinterpret an explicit-year range', () {
    final range = GakujoCalendarExport.termRangeFromText(
      '第1ターム 授業期間 2026年4月8日～6月8日',
      referenceDate: DateTime(2027, 2, 1),
    );

    expect(range?.start, DateTime(2026, 4, 8));
    expect(range?.end, DateTime(2026, 6, 8));
  });

  test('termRangeFromText handles fourth term month-day ranges in January', () {
    final range = GakujoCalendarExport.termRangeFromText(
      '第4ターム 授業期間 12月3日（木）～2月12日（金）',
      referenceDate: DateTime(2027, 1, 15),
    );

    expect(range?.start, DateTime(2026, 12, 3));
    expect(range?.end, DateTime(2027, 2, 12));
  });

  test('termRangeFromText uses an explicit academic year for winter', () {
    final range = GakujoCalendarExport.termRangeFromText(
      '2026年度 第4ターム 1月8日～3月20日',
      referenceDate: DateTime(2026, 11, 14),
    );

    expect(range?.start, DateTime(2027, 1, 8));
    expect(range?.end, DateTime(2027, 3, 20));
  });

  test('termRangeFromText accepts a spaced full-width academic year', () {
    final range = GakujoCalendarExport.termRangeFromText(
      '２０２６ 年度 第4ターム 1月8日～3月20日',
      referenceDate: DateTime(2027, 11, 14),
    );

    expect(range?.start, DateTime(2027, 1, 8));
    expect(range?.end, DateTime(2027, 3, 20));
  });

  test('termRangeFromText places winter after an autumn reference', () {
    final range = GakujoCalendarExport.termRangeFromText(
      '第4ターム 1月8日～3月20日',
      referenceDate: DateTime(2026, 11, 14),
    );

    expect(range?.start, DateTime(2027, 1, 8));
    expect(range?.end, DateTime(2027, 3, 20));
  });

  test('termRangeFromText keeps winter in the reference calendar year', () {
    final range = GakujoCalendarExport.termRangeFromText(
      '1月8日～3月20日',
      referenceDate: DateTime(2027, 2, 1),
    );

    expect(range?.start, DateTime(2027, 1, 8));
    expect(range?.end, DateTime(2027, 3, 20));
  });

  test('termRangeFromText places autumn before a winter reference', () {
    final range = GakujoCalendarExport.termRangeFromText(
      '10月1日～11月30日',
      referenceDate: DateTime(2027, 2, 1),
    );

    expect(range?.start, DateTime(2026, 10, 1));
    expect(range?.end, DateTime(2026, 11, 30));
  });

  test('termRangeFromText keeps spring in the reference calendar year', () {
    final range = GakujoCalendarExport.termRangeFromText(
      '4月8日～6月3日',
      referenceDate: DateTime(2026, 5, 1),
    );

    expect(range?.start, DateTime(2026, 4, 8));
    expect(range?.end, DateTime(2026, 6, 3));
  });

  test('termRangeFromText selects among multiple term ranges safely', () {
    const text = '時間割 第1ターム 授業期間 2026年4月8日～2026年6月8日 '
        '第2ターム 授業期間 2026年6月10日～2026年8月5日';

    final byReference = GakujoCalendarExport.termRangeFromText(
      text,
      referenceDate: DateTime(2026, 7, 1),
    );
    final byExplicitTarget = GakujoCalendarExport.termRangeFromText(
      text,
      referenceDate: DateTime(2026, 7, 1),
      targetTermName: '第1ターム',
    );
    final ambiguous = GakujoCalendarExport.termRangeFromText(
      text,
      referenceDate: DateTime(2026, 9, 1),
    );

    expect(byReference?.start, DateTime(2026, 6, 10));
    expect(byReference?.end, DateTime(2026, 8, 5));
    expect(byExplicitTarget?.start, DateTime(2026, 4, 8));
    expect(byExplicitTarget?.end, DateTime(2026, 6, 8));
    expect(ambiguous, isNull);
  });

  test('termRangeFromText rejects invalid and contradictory dates', () {
    expect(
      GakujoCalendarExport.termRangeFromText(
        '第1ターム 授業期間 2026-04-31～2026-06-08',
        referenceDate: DateTime(2026, 4, 20),
      ),
      isNull,
    );
    expect(
      GakujoCalendarExport.termRangeFromText(
        '第4ターム 授業期間 12月3日～2月29日',
        referenceDate: DateTime(2027, 1, 15),
      ),
      isNull,
    );
    expect(
      GakujoCalendarExport.termRangeFromText(
        '第2ターム 授業期間 2026-06-11～2025-08-08',
        referenceDate: DateTime(2026, 6, 29),
      ),
      isNull,
    );
  });

  test('buildIcs exports weekly recurring classes in Asia Tokyo time', () {
    final ics = GakujoCalendarExport.buildIcs(
      courses: const [
        GakujoCalendarCourse(
          title: '日本国憲法',
          weekday: DateTime.monday,
          period: 1,
          location: '総合教育研究棟 E-260',
          teacher: '山田 太郎',
        ),
      ],
      rangeStart: DateTime(2026, 6, 29),
      rangeEnd: DateTime(2026, 8, 8),
      termLabel: '2026年度 第2ターム',
      generatedAt: DateTime.utc(2026, 6, 29),
    );
    final unfolded = ics.replaceAll('\r\n ', '');

    expect(ics, contains('BEGIN:VCALENDAR'));
    expect(ics, contains('SUMMARY:日本国憲法'));
    expect(ics, contains('DTSTART;TZID=Asia/Tokyo:20260629T084500'));
    expect(ics, contains('DTEND;TZID=Asia/Tokyo:20260629T101500'));
    expect(ics, contains('RRULE:FREQ=WEEKLY;UNTIL=20260808T145959Z'));
    expect(ics, contains('LOCATION:総合教育研究棟 E-260'));
    expect(unfolded, contains(r'DESCRIPTION:月曜 1限\n08:45 - 10:15'));
    expect(unfolded, contains(r'教室: 総合教育研究棟 E-260'));
    expect(unfolded, contains(r'担当教員: 山田 太郎'));
    expect(unfolded, contains(r'ターム: 2026年度 第2ターム'));
  });

  test('buildIcs preserves civil weekdays across a daylight-saving change', () {
    final ics = GakujoCalendarExport.buildIcs(
      courses: const [
        GakujoCalendarCourse(
          title: '月曜講義',
          weekday: DateTime.monday,
          period: 1,
        ),
      ],
      rangeStart: DateTime(2026, 10, 30),
      rangeEnd: DateTime(2026, 11, 9),
      generatedAt: DateTime.utc(2026, 10, 1),
    );

    expect(ics, contains('DTSTART;TZID=Asia/Tokyo:20261102T084500'));
  });

  test('buildIcs writes a configured calendar name safely', () {
    final ics = GakujoCalendarExport.buildIcs(
      courses: const [
        GakujoCalendarCourse(
          title: '日本国憲法',
          weekday: DateTime.monday,
          period: 1,
        ),
      ],
      rangeStart: DateTime(2026, 6, 29),
      rangeEnd: DateTime(2026, 6, 29),
      calendarName: '大学, 第2ターム',
      generatedAt: DateTime.utc(2026, 6, 29),
    );

    expect(ics, contains(r'X-WR-CALNAME:大学\, 第2ターム'));
  });

  test('calendar names cannot inject properties with carriage returns', () {
    final ics = GakujoCalendarExport.buildIcs(
      courses: const [],
      rangeStart: DateTime(2026, 6, 29),
      rangeEnd: DateTime(2026, 6, 29),
      calendarName: 'Safe\rX-WR-CALNAME:Injected\r\nEND:VCALENDAR',
      generatedAt: DateTime.utc(2026, 6, 29),
    );
    expect(ics, contains(r'X-WR-CALNAME:Safe\nX-WR-CALNAME:Injected\nEND:VCALENDAR'));
    expect(ics.replaceAll('\r\n', ''), isNot(contains('\r')));
    expect(ics.split('\r\n').where((line) => line == 'END:VCALENDAR').length, 1);
  });

  test('buildIcs folds long lines without splitting surrogate pairs', () {
    // A long title with emoji scattered across UTF-8 fold boundaries: each
    // emoji is a UTF-16 surrogate pair that must never be split by folding.
    final emojiTitle = '基礎ゼミナール😀' * 8;
    final ics = GakujoCalendarExport.buildIcs(
      courses: [
        GakujoCalendarCourse(
          title: emojiTitle,
          weekday: DateTime.monday,
          period: 1,
        ),
      ],
      rangeStart: DateTime(2026, 6, 29),
      rangeEnd: DateTime(2026, 7, 6),
      termLabel: '2026年度 第2ターム',
      generatedAt: DateTime.utc(2026, 6, 29),
    );

    // The event must exist and the title must fold across multiple lines.
    expect(ics, contains('BEGIN:VEVENT'));
    expect(ics, contains('\r\n '));
    // No physical line may carry an unpaired UTF-16 surrogate, which would
    // corrupt the UTF-8 encoded .ics output.
    for (final line in ics.split('\r\n')) {
      expect(_hasUnpairedSurrogate(line), isFalse, reason: 'line: $line');
    }
    final unfolded = ics.replaceAll('\r\n ', '');
    expect(unfolded, contains('SUMMARY:$emojiTitle'));
  });

  test('buildIcs prefers official Google schedule display fields', () {
    final ics = GakujoCalendarExport.buildIcs(
      courses: const [
        GakujoCalendarCourse(
          title: '人工知能入門',
          weekday: DateTime.wednesday,
          period: 4,
          location: '',
          officialTitle: '人工知能入門（Gコード）',
          officialLocation: '工学部 101',
          officialDescription: '学務Google連携の説明\n担当: 山田 太郎',
        ),
      ],
      rangeStart: DateTime(2026, 6, 29),
      rangeEnd: DateTime(2026, 7, 31),
      termLabel: '2026年度 第2ターム',
      generatedAt: DateTime.utc(2026, 6, 29),
    );
    final unfolded = ics.replaceAll('\r\n ', '');

    expect(ics, contains('SUMMARY:人工知能入門（Gコード）'));
    expect(ics, contains('LOCATION:工学部 101'));
    expect(unfolded, contains(r'DESCRIPTION:学務Google連携の説明\n担当: 山田 太郎'));
    expect(unfolded, contains(r'ターム: 2026年度 第2ターム'));
  });

  test('buildIcs supports seventh period classes', () {
    final ics = GakujoCalendarExport.buildIcs(
      courses: const [
        GakujoCalendarCourse(
          title: '夜間講義',
          weekday: DateTime.friday,
          period: 7,
        ),
      ],
      rangeStart: DateTime(2026, 6, 29),
      rangeEnd: DateTime(2026, 7, 31),
      generatedAt: DateTime.utc(2026, 6, 29),
    );

    expect(ics, contains('DTSTART;TZID=Asia/Tokyo:20260703T194500'));
    expect(ics, contains('DTEND;TZID=Asia/Tokyo:20260703T211500'));
  });

  test('buildIcs defines every referenced Tokyo timezone identifier', () {
    final ics = GakujoCalendarExport.buildIcs(
      courses: const [
        GakujoCalendarCourse(
          title: '時間帯検証',
          weekday: DateTime.monday,
          period: 1,
        ),
      ],
      rangeStart: DateTime(2026, 6, 29),
      rangeEnd: DateTime(2026, 7, 31),
      generatedAt: DateTime.utc(2026, 6, 29),
    );

    expect(ics, contains('BEGIN:VTIMEZONE\r\nTZID:Asia/Tokyo'));
    expect(ics, contains('TZOFFSETFROM:+0900'));
    expect(ics, contains('TZOFFSETTO:+0900'));
    expect(ics, contains('DTSTART;TZID=Asia/Tokyo:'));
  });

  test('buildIcs excludes no-class days for each course weekday', () {
    final ics = GakujoCalendarExport.buildIcs(
      courses: const [
        GakujoCalendarCourse(
          title: '月曜講義',
          weekday: DateTime.monday,
          period: 2,
        ),
        GakujoCalendarCourse(
          title: '水曜講義',
          weekday: DateTime.wednesday,
          period: 3,
        ),
      ],
      rangeStart: DateTime(2026, 6, 10),
      rangeEnd: DateTime(2026, 8, 5),
      noClassDates: [
        DateTime(2026, 7, 20),
        DateTime(2026, 8, 5),
      ],
      generatedAt: DateTime.utc(2026, 6, 29),
    );

    expect(ics, contains('EXDATE;TZID=Asia/Tokyo:20260720T103000'));
    expect(ics, contains('EXDATE;TZID=Asia/Tokyo:20260805T130000'));
    expect(ics, isNot(contains('20260720T130000')));
    expect(ics, isNot(contains('20260805T103000')));
  });

  test('buildIcs keeps event UIDs stable across range date adjustments', () {
    final first = GakujoCalendarExport.buildIcs(
      courses: const [
        GakujoCalendarCourse(
          title: '日本国憲法',
          weekday: DateTime.monday,
          period: 1,
          location: '総合教育研究棟 E-260',
        ),
      ],
      rangeStart: DateTime(2026, 6, 11),
      rangeEnd: DateTime(2026, 8, 8),
      uidNamespace: 'niigata-2026-第2ターム',
      generatedAt: DateTime.utc(2026, 6, 29),
    );
    final updated = GakujoCalendarExport.buildIcs(
      courses: const [
        GakujoCalendarCourse(
          title: '日本国憲法',
          weekday: DateTime.monday,
          period: 1,
          location: '総合教育研究棟 E-260',
        ),
      ],
      rangeStart: DateTime(2026, 6, 12),
      rangeEnd: DateTime(2026, 8, 7),
      uidNamespace: 'niigata-2026-第2ターム',
      generatedAt: DateTime.utc(2026, 6, 30),
    );

    expect(_uidsFromIcs(updated), _uidsFromIcs(first));
    expect(first, contains('DTSTART;TZID=Asia/Tokyo:20260615T084500'));
    expect(updated, contains('DTSTART;TZID=Asia/Tokyo:20260615T084500'));
  });

  test('buildIcs separates UIDs between academic terms', () {
    final firstTerm = GakujoCalendarExport.buildIcs(
      courses: const [
        GakujoCalendarCourse(
          title: '日本国憲法',
          weekday: DateTime.monday,
          period: 1,
        ),
      ],
      rangeStart: DateTime(2026, 4, 8),
      rangeEnd: DateTime(2026, 6, 10),
      uidNamespace: 'niigata-2026-第1ターム',
      generatedAt: DateTime.utc(2026, 6, 29),
    );
    final secondTerm = GakujoCalendarExport.buildIcs(
      courses: const [
        GakujoCalendarCourse(
          title: '日本国憲法',
          weekday: DateTime.monday,
          period: 1,
        ),
      ],
      rangeStart: DateTime(2026, 6, 11),
      rangeEnd: DateTime(2026, 8, 8),
      uidNamespace: 'niigata-2026-第2ターム',
      generatedAt: DateTime.utc(2026, 6, 29),
    );

    expect(_uidsFromIcs(firstTerm), isNot(_uidsFromIcs(secondTerm)));
  });

  test('buildIcs separates colliding same-slot courses by course code', () {
    const uidNamespace = 'niigata-2026-第2ターム';
    final ics = GakujoCalendarExport.buildIcs(
      courses: const [
        GakujoCalendarCourse(
          title: '同名授業',
          weekday: DateTime.monday,
          period: 1,
          location: 'A-101',
          courseCode: '262G5001',
        ),
        GakujoCalendarCourse(
          title: '同名授業',
          weekday: DateTime.monday,
          period: 1,
          location: 'A-101',
          courseCode: '262G5002',
        ),
      ],
      rangeStart: DateTime(2026, 6, 15),
      rangeEnd: DateTime(2026, 6, 15),
      uidNamespace: uidNamespace,
      generatedAt: DateTime.utc(2026, 6, 1),
    );
    final releasedIdentity = [
      uidNamespace,
      '同名授業',
      DateTime.monday,
      1,
      'A-101',
    ].join('|');
    final releasedUid =
        '${base64Url.encode(utf8.encode(releasedIdentity)).replaceAll('=', '')}'
        '@morebettergakujo.local';

    expect(_uidsFromIcs(ics).toSet(), hasLength(2));
    expect(_uidsFromIcs(ics), contains(releasedUid));
  });

  test('buildIcs preserves the released title-based UID for coded courses', () {
    const uidNamespace = 'niigata-2026-第2ターム';
    const course = GakujoCalendarCourse(
      title: '日本国憲法',
      weekday: DateTime.monday,
      period: 1,
      location: '総合教育研究棟 E-260',
      courseCode: '262G5001',
    );
    final ics = GakujoCalendarExport.buildIcs(
      courses: const [course],
      rangeStart: DateTime(2026, 6, 15),
      rangeEnd: DateTime(2026, 6, 15),
      uidNamespace: uidNamespace,
      generatedAt: DateTime.utc(2026, 6, 1),
    );
    final releasedIdentity = [
      uidNamespace,
      course.title,
      course.weekday,
      course.period,
      course.location,
    ].join('|');
    final releasedUid =
        '${base64Url.encode(utf8.encode(releasedIdentity)).replaceAll('=', '')}'
        '@morebettergakujo.local';

    expect(_uidsFromIcs(ics), [releasedUid]);
  });

  test('buildIcs escapes iCalendar text fields', () {
    final ics = GakujoCalendarExport.buildIcs(
      courses: const [
        GakujoCalendarCourse(
          title: r'情報,リテラシー\演習',
          weekday: DateTime.tuesday,
          period: 2,
          location: 'A;101',
        ),
      ],
      rangeStart: DateTime(2026, 6, 29),
      rangeEnd: DateTime(2026, 7, 31),
      generatedAt: DateTime.utc(2026, 6, 29),
    );

    expect(ics, contains(r'SUMMARY:情報\,リテラシー\\演習'));
    expect(ics, contains(r'LOCATION:A\;101'));
  });

  test('extractionScript uses official links and strict page schedule lines',
      () {
    final script = GakujoCalendarExport.extractionScript();

    expect(script, contains('querySelectorAll'));
    expect(script, contains('function rawTextOf'));
    expect(script, contains('scanOfficialGoogleCalendarLinks'));
    expect(script, contains('scanScheduleTables'));
    expect(script, contains('columnWeekdayMapFromRow'));
    expect(script, contains('addTimetableGridCellCourse'));
    expect(script, contains('cleanTimetableCellText'));
    expect(script, contains('parseDailySummaryCell'));
    expect(script, contains('sourceDateFromNode'));
    expect(script, contains('parseScheduleTextWithWeekday'));
    expect(script, contains('function googleStartDate'));
    expect(script, contains('function sameSlotCourses'));
    expect(script, contains('function canMergePotentialSameTerm'));
    expect(script, contains('addedStructuredRows'));
    expect(script, contains('mergeOfficialEventIntoCourse'));
    expect(script, contains('officialTitle'));
    expect(script, contains('titleLooksUseful'));
    expect(script, contains('termRangeText'));
    expect(script, contains('JSON.stringify({'));
    expect(script, contains('host === "calendar.google.com"'));
    expect(script, isNot(contains('host.indexOf("google.")')));
    expect(script, isNot(contains('function scanUnsafeTable')));
    expect(script, isNot(contains('function splitCourse')));
    expect(script, isNot(contains('scanDailyScheduleLines')));
    expect(
      script,
      isNot(contains('if (courseCodeFromText(tableText))')),
    );
  });

  test('extractionScript keeps trusted no-code cells beside coded rows',
      () async {
    final result = await Process.run(
        'node',
        [
          'test/support/gakujo_calendar_export_calendar_extraction_harness.cts',
          GakujoCalendarExport.extractionScript(),
        ],
        stdoutEncoding: utf8,
        stderrEncoding: utf8);

    expect(
      result.exitCode,
      0,
      reason: 'Node calendar extraction failed: ${result.stderr}',
    );
    final payload = jsonDecode(result.stdout as String) as Map<String, dynamic>;
    final courses =
        (payload['courses'] as List<dynamic>).cast<Map<String, dynamic>>();
    expect(
      courses.map((course) => course['title']),
      unorderedEquals(['コンピュータ基礎', '物理学基礎BⅠ']),
    );
    expect(
      courses.singleWhere(
        (course) => course['title'] == 'コンピュータ基礎',
      )['courseCode'],
      isEmpty,
    );
  });

  test('scheduleMonthViewActivationScript switches week view to month view',
      () {
    final script = GakujoCalendarExport.scheduleMonthViewActivationScript();

    expect(script, contains('changecalunitmonth'));
    expect(script, contains('changecalunitweek'));
    expect(script, contains('月単位'));
    expect(script, contains('週単位'));
    expect(script, contains('JSON.stringify'));
  });

  test('coursesFromOfficialGoogleCalendarUrls parses Google template URLs', () {
    final url = Uri.https('calendar.google.com', '/calendar/render', {
      'action': 'TEMPLATE',
      'text': '物理学基礎BⅠ',
      'dates': '20260623T084500/20260623T101500',
      'location': '総合教育研究棟 F-271',
      'details': '学務の説明',
    }).toString();

    final courses =
        GakujoCalendarExport.coursesFromOfficialGoogleCalendarUrls([url]);

    expect(courses, hasLength(1));
    expect(courses.single.weekday, DateTime.tuesday);
    expect(courses.single.period, 1);
    expect(
      GakujoCalendarExport.displayTitleForCourse(courses.single),
      '物理学基礎BⅠ',
    );
    expect(
      GakujoCalendarExport.displayLocationForCourse(courses.single),
      '総合教育研究棟 F-271',
    );
    expect(courses.single.officialDescription, '学務の説明');
    expect(courses.single.sourceDate, DateTime(2026, 6, 23));
  });

  test('coursesFromOfficialGoogleCalendarUrls rejects lookalike hosts', () {
    const query =
        '?action=TEMPLATE&text=偽の授業&dates=20260623T084500/20260623T101500';
    final courses = GakujoCalendarExport.coursesFromOfficialGoogleCalendarUrls([
      'http://calendar.google.com/calendar/render$query',
      'https://notgoogle.com/calendar/render$query',
      'https://drive.google.com/calendar/render$query',
      'https://calendar.google.com:444/calendar/render$query',
      'https://calendar.google.com@evil.example/calendar/render$query',
    ]);

    expect(courses, isEmpty);
  });

  test('course code parser reads the third digit as term', () {
    expect(
        GakujoCalendarExport.courseCodeFromText('科目名 261T0001 情報'), '261T0001');
    expect(GakujoCalendarExport.termCodeFromCourseCode('262G5023'), 2);
    expect(GakujoCalendarExport.termCodeFromCourseCode('260G3010'), 0);
  });

  test('coursesFromOfficialGoogleCalendarUrls converts UTC dates to JST', () {
    final url = Uri.https('calendar.google.com', '/calendar/render', {
      'action': 'TEMPLATE',
      'text': '日本国憲法',
      'dates': '20260621T234500Z/20260622T011500Z',
    }).toString();

    final courses =
        GakujoCalendarExport.coursesFromOfficialGoogleCalendarUrls([url]);

    expect(courses, hasLength(1));
    expect(courses.single.weekday, DateTime.monday);
    expect(courses.single.period, 1);
  });

  test('coursesFromOfficialGoogleCalendarUrls rejects invalid start dates', () {
    String urlFor(String dates) {
      return Uri.https('calendar.google.com', '/calendar/render', {
        'action': 'TEMPLATE',
        'text': '検証講義',
        'dates': '$dates/20260623T101500',
      }).toString();
    }

    final courses = GakujoCalendarExport.coursesFromOfficialGoogleCalendarUrls([
      urlFor('20260230T084500'),
      urlFor('20261301T084500'),
      urlFor('20260623T246000'),
      urlFor('20260623T084500garbage'),
      urlFor('20260623T084500'),
    ]);

    expect(courses, hasLength(1));
    expect(courses.single.sourceDate, DateTime(2026, 6, 23));
  });

  test('coursesFromOfficialGoogleCalendarUrls extracts urls from html text',
      () {
    final url = Uri.https('calendar.google.com', '/calendar/render', {
      'action': 'TEMPLATE',
      'text': '物理学基礎BⅠ',
      'dates': '20260623T084500/20260623T101500',
      'location': '総合教育研究棟 F-271',
    }).toString();

    final courses = GakujoCalendarExport.coursesFromOfficialGoogleCalendarUrls([
      '<a href="${url.replaceAll('&', '&amp;')}">Google</a>',
    ]);

    expect(courses, hasLength(1));
    expect(courses.single.weekday, DateTime.tuesday);
    expect(courses.single.period, 1);
    expect(
      GakujoCalendarExport.displayTitleForCourse(courses.single),
      '物理学基礎BⅠ',
    );
  });

  test('official iCalendar decodes escaped text in one pass', () {
    final courses =
        GakujoCalendarExport.coursesFromOfficialScheduleExportText(r'''
BEGIN:VCALENDAR
BEGIN:VEVENT
SUMMARY:Programming \\new\, paths\; strings
DTSTART;TZID=Asia/Tokyo:20260622T084500
LOCATION:C:\\new
DESCRIPTION:literal \\n then newline\nnext line
END:VEVENT
END:VCALENDAR
''');
    expect(courses.single.officialTitle, r'Programming \new, paths; strings');
    expect(courses.single.officialLocation, r'C:\new');
    expect(courses.single.officialDescription,
        'literal \\n then newline\nnext line');
  });

  test('official iCalendar ignores alarm descriptions inside an event', () {
    final courses =
        GakujoCalendarExport.coursesFromOfficialScheduleExportText('''
BEGIN:VCALENDAR
BEGIN:VEVENT
BEGIN:VALARM
ACTION:DISPLAY
DESCRIPTION:Alarm only
END:VALARM
SUMMARY:Actual course
DTSTART;TZID=Asia/Tokyo:20260622T084500
DESCRIPTION:Actual description
END:VEVENT
END:VCALENDAR
''');
    expect(courses.single.officialDescription, 'Actual description');
  });

  test('official iCalendar accepts colon inside a quoted parameter', () {
    final courses =
        GakujoCalendarExport.coursesFromOfficialScheduleExportText('''
BEGIN:VCALENDAR
BEGIN:VEVENT
SUMMARY;ALTREP="cid:part1@example.com":Actual course
DTSTART;TZID=Asia/Tokyo:20260622T084500
END:VEVENT
END:VCALENDAR
''');
    expect(courses.single.officialTitle, 'Actual course');
  });

  test('coursesFromOfficialScheduleExportText parses iCalendar events', () {
    final courses = GakujoCalendarExport.coursesFromOfficialScheduleExportText(
      '''
BEGIN:VCALENDAR
BEGIN:VEVENT
SUMMARY:日本国憲法
DTSTART;TZID=Asia/Tokyo:20260622T084500
DTEND;TZID=Asia/Tokyo:20260622T101500
LOCATION:総合教育研究棟 E-260
DESCRIPTION:Google schedule details
END:VEVENT
BEGIN:VEVENT
SUMMARY:物理学基礎BⅠ
DTSTART;TZID=Asia/Tokyo:20260623T084500
DTEND;TZID=Asia/Tokyo:20260623T101500
LOCATION:総合教育研究棟 F-271
END:VEVENT
END:VCALENDAR
''',
    );

    expect(courses, hasLength(2));
    expect(courses.map((course) => course.weekday), [
      DateTime.monday,
      DateTime.tuesday,
    ]);
    expect(
      courses.map(GakujoCalendarExport.displayTitleForCourse),
      ['日本国憲法', '物理学基礎BⅠ'],
    );
  });

  test(
      'official iCalendar keeps standalone masters one-off in an RRULE feed',
      () {
    final courses = GakujoCalendarExport.coursesFromOfficialScheduleExportText(
      '''
BEGIN:VCALENDAR
BEGIN:VEVENT
UID:weekly@example.edu
SUMMARY:Weekly seminar
DTSTART;TZID=Asia/Tokyo:20260615T084500
DTEND;TZID=Asia/Tokyo:20260615T101500
RRULE:FREQ=WEEKLY;UNTIL=20260808T145959Z
END:VEVENT
BEGIN:VEVENT
UID:standalone@example.edu
SUMMARY:Intensive lecture
DTSTART;TZID=Asia/Tokyo:20260722T103000
DTEND;TZID=Asia/Tokyo:20260722T120000
END:VEVENT
END:VCALENDAR
''',
    );

    expect(courses, hasLength(2));
    final weekly = courses.singleWhere(
      (course) => course.officialTitle == 'Weekly seminar',
    );
    final standalone = courses.singleWhere(
      (course) => course.officialTitle == 'Intensive lecture',
    );
    expect(weekly.recursWeekly, isTrue);
    expect(standalone.recursWeekly, isFalse);
    expect(standalone.sourceDate, DateTime(2026, 7, 22));

    final ics = GakujoCalendarExport.buildIcs(
      courses: courses,
      rangeStart: DateTime(2026, 7, 13),
      rangeEnd: DateTime(2026, 7, 27),
      generatedAt: DateTime.utc(2026, 7, 1),
    );
    final eventBlocks = RegExp(
      r'BEGIN:VEVENT\r\n.*?END:VEVENT',
      dotAll: true,
    ).allMatches(ics).map((match) => match.group(0)!).toList();
    final weeklyBlock = eventBlocks.singleWhere(
      (block) => block.contains('SUMMARY:Weekly seminar'),
    );
    final standaloneBlock = eventBlocks.singleWhere(
      (block) => block.contains('SUMMARY:Intensive lecture'),
    );

    expect(eventBlocks, hasLength(2));
    expect(weeklyBlock, contains('RRULE:FREQ=WEEKLY'));
    expect(standaloneBlock, isNot(contains('RRULE:')));
  });

  test('one-off classes with different codes have stable distinct UIDs', () {
    final day = DateTime(2026, 7, 6);
    final first = GakujoCalendarCourse(
      title: 'Seminar', weekday: day.weekday, period: 1,
      courseCode: '262G5001', recursWeekly: false, sourceDate: day,
    );
    final second = first.copyWith(courseCode: '262G5002');
    List<String> ids(List<GakujoCalendarCourse> input) => _uidsFromIcs(
      GakujoCalendarExport.buildIcs(courses: input, rangeStart: day, rangeEnd: day),
    );
    final together = ids([first, second]);
    expect(together.toSet(), hasLength(2));
    expect(together.first, ids([first]).single);
    expect(ids([second, first]), together.reversed.toList());
  });

  test('same-title one-off survives when its course code differs', () {
    final date = DateTime(2026, 7, 6);
    const weekly = GakujoCalendarCourse(
      title: 'Weekly seminar',
      weekday: DateTime.monday,
      period: 1,
      courseCode: '262G5001',
    );
    final oneOff = weekly.copyWith(recursWeekly: false, sourceDate: date);

    String export(String code) => GakujoCalendarExport.buildIcs(
      courses: [
        weekly,
        oneOff.copyWith(courseCode: code),
      ],
      rangeStart: date,
      rangeEnd: date,
    );

    expect(_uidsFromIcs(export('262G5002')), hasLength(2));
    expect(_uidsFromIcs(export('262G5001')), hasLength(1));
    expect(_uidsFromIcs(export('')), hasLength(1));
  });

  test('official weekly COUNT stays within the series and export range', () {
    final courses = GakujoCalendarExport.coursesFromOfficialScheduleExportText(
      '''
BEGIN:VCALENDAR
BEGIN:VEVENT
UID:bounded@example.edu
SUMMARY:Weekly seminar
DTSTART;TZID=Asia/Tokyo:20261019T084500
DTEND;TZID=Asia/Tokyo:20261019T101500
RRULE:FREQ=WEEKLY;COUNT=3
END:VEVENT
END:VCALENDAR
''',
    );

    String export(DateTime start, DateTime end) =>
        GakujoCalendarExport.buildIcs(
          courses: GakujoCalendarExport.filterCoursesForTerm(
            courses: courses,
            termRange: GakujoCalendarTermRange(
              start: start,
              end: end,
              sourceText: '',
            ),
          ),
          rangeStart: start,
          rangeEnd: end,
        );

    final full = export(DateTime(2026, 10, 12), DateTime(2026, 11, 30));
    expect(full, contains('DTSTART;TZID=Asia/Tokyo:20261019T084500'));
    expect(full, contains('RRULE:FREQ=WEEKLY;UNTIL=20261102T145959Z'));

    final clipped = export(DateTime(2026, 10, 26), DateTime(2026, 10, 30));
    expect(clipped, contains('DTSTART;TZID=Asia/Tokyo:20261026T084500'));
    expect(clipped, contains('RRULE:FREQ=WEEKLY;UNTIL=20261030T145959Z'));

    final outside = export(DateTime(2026, 11, 3), DateTime(2026, 11, 30));
    expect(outside, isNot(contains('BEGIN:VEVENT')));
  });

  test('official biweekly COUNT keeps its cadence after clipping', () {
    final courses = GakujoCalendarExport.coursesFromOfficialScheduleExportText(
      '''
BEGIN:VCALENDAR
BEGIN:VEVENT
UID:biweekly@example.edu
SUMMARY:Biweekly seminar
DTSTART;TZID=Asia/Tokyo:20261012T084500
DTEND;TZID=Asia/Tokyo:20261012T101500
RRULE:FREQ=WEEKLY;INTERVAL=2;COUNT=3
END:VEVENT
END:VCALENDAR
''',
    );
    final course = GakujoCalendarCourse.fromJson(courses.single.toJson());
    String export(DateTime start) => GakujoCalendarExport.buildIcs(
      courses: [course],
      rangeStart: start,
      rangeEnd: DateTime(2026, 11, 30),
    );

    final full = export(DateTime(2026, 10, 1));
    expect(full, contains('DTSTART;TZID=Asia/Tokyo:20261012T084500'));
    expect(
      full,
      contains('RRULE:FREQ=WEEKLY;INTERVAL=2;UNTIL=20261109T145959Z'),
    );

    final clipped = export(DateTime(2026, 10, 19));
    expect(clipped, contains('DTSTART;TZID=Asia/Tokyo:20261026T084500'));
    expect(
      clipped,
      contains('RRULE:FREQ=WEEKLY;INTERVAL=2;UNTIL=20261109T145959Z'),
    );
  });

  test('no-class days suppress only inferred make-up meetings', () {
    final date = DateTime(2026, 7, 22);
    const weekly = GakujoCalendarCourse(
      title: 'Seminar',
      weekday: DateTime.monday,
      period: 1,
    );
    final ics = GakujoCalendarExport.buildIcs(
      courses: [
        weekly,
        weekly.copyWith(title: 'Exam', recursWeekly: false, sourceDate: date),
      ],
      rangeStart: DateTime(2026, 7, 13),
      rangeEnd: DateTime(2026, 7, 31),
      noClassDates: [date],
      classDaySwaps: [GakujoClassDaySwap(date: date, weekday: DateTime.monday)],
    );
    expect('DTSTART;TZID=Asia/Tokyo:20260722T084500'.allMatches(ics), hasLength(1));
    expect(ics, contains('SUMMARY:Exam'));
  });

  test('duplicate swap records produce only one make-up event', () {
    final swap = GakujoClassDaySwap(
      date: DateTime(2026, 7, 22),
      weekday: DateTime.monday,
    );
    final ics = GakujoCalendarExport.buildIcs(
      courses: const [
        GakujoCalendarCourse(title: 'Seminar', weekday: DateTime.monday, period: 1),
      ],
      rangeStart: DateTime(2026, 7, 13),
      rangeEnd: DateTime(2026, 7, 31),
      classDaySwaps: [swap, swap],
    );
    expect('DTSTART;TZID=Asia/Tokyo:20260722T084500'.allMatches(ics), hasLength(1));
  });

  test('official weekly COUNT includes the final swapped meeting', () {
    final courses = GakujoCalendarExport.coursesFromOfficialScheduleExportText(
      '''
BEGIN:VCALENDAR
BEGIN:VEVENT
SUMMARY:Seminar
DTSTART;TZID=Asia/Tokyo:20260713T084500
RRULE:FREQ=WEEKLY;COUNT=2
END:VEVENT
END:VCALENDAR
''',
    );
    final ics = GakujoCalendarExport.buildIcs(
      courses: courses,
      rangeStart: DateTime(2026, 7, 13),
      rangeEnd: DateTime(2026, 7, 31),
      noClassDates: [DateTime(2026, 7, 20)],
      classDaySwaps: [
        GakujoClassDaySwap(
          date: DateTime(2026, 7, 22),
          weekday: DateTime.monday,
        ),
        GakujoClassDaySwap(
          date: DateTime(2026, 7, 29),
          weekday: DateTime.monday,
        ),
      ],
    );

    expect(ics, contains('EXDATE;TZID=Asia/Tokyo:20260720T084500'));
    expect(ics, contains('DTSTART;TZID=Asia/Tokyo:20260722T084500'));
    expect(ics, isNot(contains('DTSTART;TZID=Asia/Tokyo:20260729T084500')));
  });

  test('different-title one-off survives when its course code matches', () {
    final date = DateTime(2026, 7, 6);
    const weekly = GakujoCalendarCourse(
      title: 'Seminar',
      weekday: DateTime.monday,
      period: 1,
      courseCode: '262G5001',
    );
    final ics = GakujoCalendarExport.buildIcs(
      courses: [
        weekly,
        weekly.copyWith(
          title: 'Seminar midterm',
          recursWeekly: false,
          sourceDate: date,
        ),
      ],
      rangeStart: date,
      rangeEnd: date,
    );

    expect(_uidsFromIcs(ics), hasLength(2));
    expect(ics, contains('SUMMARY:Seminar midterm'));
  });

  test('official weekly UTC UNTIL is inclusive in Tokyo time', () {
    String export(String rule) {
      final courses =
          GakujoCalendarExport.coursesFromOfficialScheduleExportText('''
BEGIN:VCALENDAR
BEGIN:VEVENT
SUMMARY:Weekly seminar
DTSTART;TZID=Asia/Tokyo:20261019T084500
RRULE:FREQ=WEEKLY$rule
END:VEVENT
END:VCALENDAR
''');
      return GakujoCalendarExport.buildIcs(
        courses: courses,
        rangeStart: DateTime(2026, 10, 12),
        rangeEnd: DateTime(2026, 11, 30),
      );
    }

    final inclusive = export(';UNTIL=20261101T234500Z');
    expect(inclusive, contains('DTSTART;TZID=Asia/Tokyo:20261019T084500'));
    expect(inclusive, contains('RRULE:FREQ=WEEKLY;UNTIL=20261102T145959Z'));

    final beforeOccurrence = export(';UNTIL=20261101T234459Z');
    expect(
      beforeOccurrence,
      contains('RRULE:FREQ=WEEKLY;UNTIL=20261101T145959Z'),
    );

    final unbounded = export('');
    expect(unbounded, contains('DTSTART;TZID=Asia/Tokyo:20261012T084500'));
    expect(unbounded, contains('RRULE:FREQ=WEEKLY;UNTIL=20261130T145959Z'));
  });

  test(
      'official iCalendar keeps EXDATE and a moved recurrence exception distinct',
      () {
    final courses = GakujoCalendarExport.coursesFromOfficialScheduleExportText(
      '''
BEGIN:VCALENDAR
BEGIN:VEVENT
UID:constitution@example.edu
RECURRENCE-ID;TZID=Asia/Tokyo:20260720T084500
DTSTART;TZID=Asia/Tokyo:20260722T084500
DTEND;TZID=Asia/Tokyo:20260722T101500
END:VEVENT
BEGIN:VEVENT
UID:constitution@example.edu
SUMMARY:日本国憲法
DTSTART;TZID=Asia/Tokyo:20260615T084500
DTEND;TZID=Asia/Tokyo:20260615T101500
RRULE:FREQ=WEEKLY;UNTIL=20260808T145959Z
EXDATE;TZID=Asia/Tokyo:20260720T084500
EXDATE;VALUE=DATE:20260803
LOCATION:総合教育研究棟 E-260
DESCRIPTION:振替授業を含む公式日程
END:VEVENT
END:VCALENDAR
''',
    );

    expect(courses, hasLength(2));
    final weekly = courses.singleWhere((course) => course.recursWeekly);
    final moved = courses.singleWhere((course) => !course.recursWeekly);
    expect(weekly.weekday, DateTime.monday);
    expect(weekly.excludedDates, [
      DateTime(2026, 7, 20),
      DateTime(2026, 8, 3),
    ]);
    expect(moved.weekday, DateTime.wednesday);
    expect(moved.sourceDate, DateTime(2026, 7, 22));
    expect(moved.excludedDates, isEmpty);
    expect(
      GakujoCalendarExport.displayTitleForCourse(moved),
      '日本国憲法',
    );
    expect(
      GakujoCalendarExport.displayLocationForCourse(moved),
      '総合教育研究棟 E-260',
    );
  });

  test('official iCalendar cancels an all-day recurrence by date', () {
    final courses =
        GakujoCalendarExport.coursesFromOfficialScheduleExportText('''
BEGIN:VCALENDAR
BEGIN:VEVENT
UID:constitution@example.edu
RECURRENCE-ID;VALUE=DATE:20261026
STATUS:CANCELLED
END:VEVENT
BEGIN:VEVENT
UID:constitution@example.edu
SUMMARY:1限：日本国憲法
DTSTART;VALUE=DATE:20261019
DTEND;VALUE=DATE:20261020
RRULE:FREQ=WEEKLY;COUNT=3
END:VEVENT
END:VCALENDAR
''');

    expect(courses, hasLength(1));
    expect(courses.single.recursWeekly, isTrue);
    expect(courses.single.sourceDate, DateTime(2026, 10, 19));
    expect(courses.single.excludedDates, [DateTime(2026, 10, 26)]);

    final ics = GakujoCalendarExport.buildIcs(
      courses: courses,
      rangeStart: DateTime(2026, 10, 19),
      rangeEnd: DateTime(2026, 11, 2),
      generatedAt: DateTime.utc(2026, 10, 18),
    );
    expect(RegExp('BEGIN:VEVENT').allMatches(ics), hasLength(1));
    expect(ics, contains('DTSTART;TZID=Asia/Tokyo:20261019T084500'));
    expect(ics, contains('RRULE:FREQ=WEEKLY'));
    expect(ics, contains('EXDATE;TZID=Asia/Tokyo:20261026T084500'));
  });

  test('buildIcs writes moved recurrence exceptions as one-off events', () {
    final courses = GakujoCalendarExport.coursesFromOfficialScheduleExportText(
      '''
BEGIN:VCALENDAR
BEGIN:VEVENT
UID:constitution@example.edu
SUMMARY:日本国憲法
DTSTART;TZID=Asia/Tokyo:20260615T084500
DTEND;TZID=Asia/Tokyo:20260615T101500
RRULE:FREQ=WEEKLY;UNTIL=20260808T145959Z
EXDATE;TZID=Asia/Tokyo:20260720T084500
LOCATION:総合教育研究棟 E-260
END:VEVENT
BEGIN:VEVENT
UID:constitution@example.edu
RECURRENCE-ID;TZID=Asia/Tokyo:20260720T084500
DTSTART;TZID=Asia/Tokyo:20260722T084500
DTEND;TZID=Asia/Tokyo:20260722T101500
END:VEVENT
END:VCALENDAR
''',
    );

    final ics = GakujoCalendarExport.buildIcs(
      courses: courses,
      rangeStart: DateTime(2026, 7, 13),
      rangeEnd: DateTime(2026, 7, 27),
      noClassDates: [DateTime(2026, 7, 22)],
      generatedAt: DateTime.utc(2026, 7, 1),
    );
    final eventBlocks = RegExp(
      r'BEGIN:VEVENT\r\n.*?END:VEVENT',
      dotAll: true,
    ).allMatches(ics).map((match) => match.group(0)!).toList();
    final weeklyBlock = eventBlocks.singleWhere(
      (block) => block.contains('DTSTART;TZID=Asia/Tokyo:20260713T084500'),
    );
    final movedBlock = eventBlocks.singleWhere(
      (block) => block.contains('DTSTART;TZID=Asia/Tokyo:20260722T084500'),
    );

    expect(eventBlocks, hasLength(2));
    expect(weeklyBlock, contains('RRULE:FREQ=WEEKLY'));
    expect(
      weeklyBlock,
      contains('EXDATE;TZID=Asia/Tokyo:20260720T084500'),
    );
    expect(movedBlock, isNot(contains('RRULE:')));
    expect(movedBlock, isNot(contains('EXDATE')));
  });

  test('coursesFromOfficialScheduleExportText rejects invalid start dates', () {
    final courses = GakujoCalendarExport.coursesFromOfficialScheduleExportText(
      '''
BEGIN:VCALENDAR
BEGIN:VEVENT
SUMMARY:存在しない日
DTSTART;TZID=Asia/Tokyo:20260230T084500
END:VEVENT
BEGIN:VEVENT
SUMMARY:存在しない月
DTSTART;TZID=Asia/Tokyo:20261301T084500
END:VEVENT
BEGIN:VEVENT
SUMMARY:存在しない時刻
DTSTART;TZID=Asia/Tokyo:20260623T246000
END:VEVENT
BEGIN:VEVENT
SUMMARY:余分な接尾辞
DTSTART;TZID=Asia/Tokyo:20260623T084500garbage
END:VEVENT
BEGIN:VEVENT
SUMMARY:有効な講義
DTSTART;TZID=Asia/Tokyo:20260623T084500
END:VEVENT
END:VCALENDAR
''',
    );

    expect(courses, hasLength(1));
    expect(courses.single.title, '有効な講義');
    expect(courses.single.sourceDate, DateTime(2026, 6, 23));
  });

  test('official Google schedule integration script detects campus action', () {
    final inspectScript =
        GakujoCalendarExport.officialGoogleScheduleIntegrationScript(
      activate: false,
    );
    final activateScript =
        GakujoCalendarExport.officialGoogleScheduleIntegrationScript(
      activate: true,
    );

    expect(inspectScript, contains('googleスケジュール連携'));
    expect(inspectScript, contains('"available"'));
    expect(inspectScript, contains('"clickable"'));
    expect(inspectScript, contains('querySelectorAll'));
    expect(activateScript, contains('parent.click()'));
    expect(activateScript, contains('status: "clicked"'));
  });

  test('official schedule export execution script targets export form', () {
    final script = GakujoCalendarExport.officialScheduleExportExecutionScript(
      activate: true,
      startDate: '2026/06/11',
      endDate: '2026/08/08',
    );

    expect(script, contains('scheduleexportform'));
    expect(script, contains('executeExport'));
    expect(script, contains('エクスポート実行'));
    expect(script, contains('2026/06/11'));
    expect(script, contains('button.click()'));
    expect(script, contains('missingCandidate'));
    expect(script, contains('continue;'));
  });

  test('official schedule export fetch script posts timetable category only',
      () {
    final script = GakujoCalendarExport.officialScheduleExportFetchScript(
      startDate: '2026/06/11',
      endDate: '2026/08/08',
    );

    expect(script, contains('XMLHttpRequest'));
    expect(script, contains('checkbox.name === "check2"'));
    expect(script, contains('executeExport'));
    expect(script, contains('2026/06/11'));
    expect(script, contains('responseText'));
  });

  test('schedule day visit scripts target month navigation and date links', () {
    final monthScript = GakujoCalendarExport.scheduleMonthNavigationScript(
      year: 2026,
      month: 6,
    );
    final dayScript = GakujoCalendarExport.scheduleDaySelectionScript(
      date: DateTime(2026, 6, 23),
    );

    expect(monthScript, contains('loadnextmonth'));
    expect(monthScript, contains('loadbeforemonth'));
    expect(monthScript, contains('label.indexOf("次") >= 0))'));
    expect(monthScript, contains('label.indexOf("前") >= 0))'));
    expect(monthScript, contains('"targetYear":2026'));
    expect(monthScript, contains('"targetMonth":6'));
    expect(dayScript, contains('2026/06/23'));
    expect(dayScript, contains('status: "clicked"'));
  });
}

List<String> _uidsFromIcs(String ics) {
  final unfolded = ics.replaceAll(RegExp(r'\r?\n[ \t]'), '');
  return RegExp(r'^UID:(.+)$', multiLine: true)
      .allMatches(unfolded)
      .map((match) => match.group(1)!.trim())
      .toList();
}

bool _hasUnpairedSurrogate(String value) {
  final units = value.codeUnits;
  for (var i = 0; i < units.length; i += 1) {
    final unit = units[i];
    if (unit >= 0xD800 && unit <= 0xDBFF) {
      final next = i + 1 < units.length ? units[i + 1] : 0;
      if (next < 0xDC00 || next > 0xDFFF) {
        return true;
      }
      i += 1;
    } else if (unit >= 0xDC00 && unit <= 0xDFFF) {
      return true;
    }
  }
  return false;
}
