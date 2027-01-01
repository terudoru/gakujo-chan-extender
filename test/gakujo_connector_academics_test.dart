import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/gakujo_academic_calendar.dart';
import 'package:morebettergakujo_flutter/src/gakujo_calendar_export.dart';
import 'package:morebettergakujo_flutter/src/gakujo_connector.dart';

void main() {
  final now = DateTime.utc(2027, 2);
  const reg = AgendaExtra.registrations;
  const times = AgendaExtra.registrationSchedule;
  const summary = AgendaExtra.syllabus;
  const link = AgendaExtra.syllabusUrl;
  const earned = AgendaExtra.creditBalances;
  const calendar = AgendaExtra.annualCalendar;
  const sampleUrl =
      'https://syllabus.niigata-u.ac.jp/syllabusHtml/2026/08/08_260DA201_en_US.html';
  const basic = {
    'title': '授業甲',
    'year': '2026',
    'courseCode': '260DA201',
    'status': '許可',
  };
  final slots = [
    {
      'semester': 1,
      'meetings': [
        {'day': 1, 'period': 1, 'other': 'PRIVATE'},
        {'day': 1, 'period': 1},
      ],
    },
    {
      'semester': 2,
      'meetings': [
        {'day': 7, 'period': 7},
      ],
    },
  ];
  const facts = {
    'keywords': ['熱力学'],
    'topics': ['圧力と温度'],
    'weights': [
      {'percent': '29.5%', 'label': '課題', 'teacher': 'PRIVATE'},
      {'percent': '70.5%', 'label': '試験'},
    ],
    'extra': 'PRIVATE',
  };
  const balance = {
    'category': '教養（昼間）',
    'earned': '0',
    'name': 'PRIVATE',
    'grade': 'PRIVATE',
  };
  GakujoAgenda capture(
    Set<AgendaExtra> extras, {
    AgendaYear? year,
    int n = 1,
    String url = sampleUrl,
    Map<String, String> row = basic,
    Map<String, Object> info = facts,
    bool complete = true,
  }) => GakujoAgenda.capture(
    now: now,
    account: 'PRIVATE',
    extras: extras,
    annualCalendar: year,
    registrationList: (
      rows: List.filled(n, {...row, 'student': 'PRIVATE'}),
      complete: complete,
    ),
    creditList: (rows: List.filled(n, balance), complete: complete),
    semesters: List.filled(n, slots),
    syllabi: List.filled(n, {
      'syllabus': info,
      'syllabusUrl': url,
      'other': 'PRIVATE',
    }),
  );
  test(
    'optional semester, syllabus and link projections preserve legacy keys',
    () {
      final old = capture({reg});
      expect(
        old.toJson().keys,
        unorderedEquals([
          'classes',
          'assignments',
          'capturedAt',
          'registrations',
          'registrationsComplete',
        ]),
      );
      expect(old.registrations, [basic]);
      for (final option in [times, summary, link]) {
        final data = capture({reg, option});
        final row = data.registrations!.single;
        expect(row.containsKey('semesters'), option == times);
        expect(row.containsKey('syllabus'), option == summary);
        expect(row.containsKey('syllabusUrl'), option == link);
        expect(
          () => capture({option, earned}),
          throwsA(isA<ConnectorException>()),
        );
      }
    },
  );
  test(
    'one preview covers all academic selections and strips private columns',
    () async {
      final year = await AgendaYear.load(
        2026,
        (_) async => GakujoAcademicCalendar.officialTerms,
        () => true,
      );
      final data = capture(
        {reg, times, summary, link, earned, calendar},
        year: year,
        complete: false,
      );
      expect(data.sharingProblem, isNull);
      expect(data.toJson()['creditBalancesComplete'], false);
      expect(data.toJson()['registrationsComplete'], false);
      expect(data.toJson()['creditBalances'], [
        {'category': '教養（昼間）', 'earned': '0'},
      ]);
      for (final text in [
        '第1学期　月曜1限',
        '第2学期　日曜7限',
        '熱力学',
        '圧力と温度',
        '課題 29.5%',
        '試験 70.5%',
        sampleUrl,
        '教養（昼間）　0単位',
        '一部のみ',
        '第4ターム',
        '2026-04-27は水曜の授業',
        '2026-06-08',
      ]) {
        expect(data.preview, contains(text));
      }
      expect(data.preview, isNot(contains('PRIVATE')));
      expect(jsonEncode(data.toJson()), isNot(contains('PRIVATE')));
      final semesters = data.registrations!.single['semesters'] as List;
      expect(semesters.first['meetings'], [
        {'day': 1, 'period': 1},
      ]);
    },
  );
  test('unmatched and rejected courses never get a misleading syllabus', () {
    for (final row in [
      {...basic, 'year': '2027'},
      {...basic, 'status': '不許可'},
    ]) {
      final data = capture({reg, summary, link}, row: row);
      expect(data.registrations, [row]);
      expect(data.preview, isNot(contains(sampleUrl)));
    }
    expect(
      () => capture({reg, link}, url: '$sampleUrl?hidden'),
      throwsA(isA<ConnectorException>()),
    );
    expect(
      () => capture({
        reg,
        link,
      }, url: sampleUrl.replaceFirst('260DA201', '260DA202')),
      throwsA(isA<ConnectorException>()),
    );
    expect(capture({reg, summary}, info: {}).preview, contains('未収録'));
    expect(
      () => GakujoAgenda.capture(
        now: now,
        account: 'a',
        extras: {reg, times},
        registrationList: (rows: [basic], complete: true),
        semesters: [],
      ),
      throwsA(isA<ConnectorException>()),
    );
  });
  test('a denied course never occupies a time slot or supplies a syllabus', () {
    final data = capture(
      {reg, times, summary, link},
      row: {...basic, 'status': '不許可'},
    );
    expect(data.preview, contains('第2学期（不許可）'));
    expect(data.preview, isNot(contains('曜1限')));
    expect(data.registrations!.single['semesters'], [
      {'semester': 1, 'meetings': []},
      {'semester': 2, 'meetings': []},
    ]);
  });

  test('credits alone distinguish missing, partial, excluded and empty', () {
    final empty = capture({earned}, n: 0);
    expect(empty.sharingProblem, isNull);
    expect(empty.documentsOnly, isFalse);
    expect(empty.toJson()['creditBalances'], isEmpty);
    expect(empty.toJson()['creditBalancesComplete'], true);
    for (final bad in [
      null,
      {'category': 'x', 'earned': '*'},
      {'category': '', 'earned': '1'},
      {'category': 'a' * 141, 'earned': '0'},
    ]) {
      expect(
        () => GakujoAgenda.capture(
          now: now,
          account: 'a',
          extras: {earned},
          creditList: bad == null ? null : (rows: [bad], complete: true),
        ),
        throwsA(isA<ConnectorException>()),
      );
    }
    final data = capture({earned}, n: 201);
    expect(data.sharingProblem, contains('200件'));
    data.includeCredit(0, false);
    expect(data.sharingProblem, isNull);
    expect(data.creditBalances, hasLength(200));
    expect(data.toJson()['creditBalancesComplete'], false);
    data.includeCredit(0, true);
    expect(data.toJson()['creditBalancesComplete'], true);
  });
  test(
    'large academic data is preserved and row and field limits still apply',
    () {
      expect(capture({reg, times}, n: 201).sharingProblem, contains('200件'));
      final data = capture(
        {reg, summary},
        n: 200,
        info: {'keywords': List.filled(5, '語' * 300)},
      );
      expect(data.snapshotBytes, greaterThan(256 * 1024));
      expect(data.sharingProblem, isNull);
      expect(data.registrations, hasLength(200));
      expect(
        () => capture(
          {reg, summary},
          info: {
            'topics': ['a' * 301],
          },
        ),
        throwsA(isA<ConnectorException>()),
      );
    },
  );
  test(
    'annual calendar alone preserves past dates and crosses January',
    () async {
      expect(GakujoAcademicCalendar.academicYearFor(now), 2026);
      final year = await AgendaYear.load(
        2026,
        (_) async => GakujoAcademicCalendar.officialTerms.reversed.toList(),
        () => true,
      );
      final data = capture({calendar}, year: year);
      expect(data.sharingProblem, isNull);
      expect(data.documentsOnly, isFalse);
      expect(
        data.toJson().keys,
        unorderedEquals([
          'classes',
          'assignments',
          'capturedAt',
          'annualCalendar',
        ]),
      );
      final value = data.toJson()['annualCalendar'] as Map;
      expect(value['source'], 'published');
      expect(value['terms'], hasLength(4));
      expect(value['terms'][0]['noClassDates'], contains('2026-04-29'));
      expect(value['terms'][3]['end'], startsWith('2027-'));
      expect(jsonEncode(value), isNot(contains('https://')));
    },
  );
  test(
    'incomplete calendar falls back only for the requested bundled year',
    () async {
      final first = GakujoAcademicCalendar.officialTerms.first;
      final partial = await AgendaYear.load(
        2026,
        (_) async => [first],
        () => true,
      );
      expect(partial.source, 'bundled');
      final missing = await AgendaYear.load(
        2027,
        (_) async => throw Exception(),
        () => true,
      );
      expect(missing.source, 'bundled');
      expect(missing.year, 2027);
      await expectLater(
        AgendaYear.load(2099, (_) async => [first], () => true),
        throwsA(isA<ConnectorException>()),
      );
      expect(() => capture({calendar}), throwsA(isA<ConnectorException>()));
    },
  );
  test(
    'published exceptions override bundled dates in either direction',
    () async {
      final terms = GakujoAcademicCalendar.officialTerms
          .where((t) => t.academicYear == 2026)
          .toList();
      terms[0] = GakujoAcademicTerm(
        academicYear: 2026,
        name: '第1ターム',
        start: DateTime(2026, 4, 8),
        end: DateTime(2026, 6, 4),
        sourceUrl: 'PRIVATE',
        noClassDates: [DateTime(2026, 4, 27)],
        classDaySwaps: [
          GakujoClassDaySwap(date: DateTime(2026, 4, 29), weekday: 2),
        ],
      );
      final year = await AgendaYear.load(2026, (_) async => terms, () => true);
      final term = (year.toJson()['terms'] as List).first;
      expect(term['noClassDates'], contains('2026-04-27'));
      expect(term['noClassDates'], isNot(contains('2026-04-29')));
      expect(term['noClassDates'], isNot(contains('2026-06-08')));
      expect(term['swaps'].first, {'date': '2026-04-29', 'weekday': 2});
      expect(jsonEncode(term), isNot(contains('PRIVATE')));

      final merged = GakujoAcademicCalendar.mergeWithBuiltInDetails(terms.first);
      final agenda = GakujoAgenda.capture(
        now: DateTime.utc(2026, 4, 20),
        account: 'test',
        extras: const {AgendaExtra.calendar, AgendaExtra.annualCalendar},
        annualCalendar: year,
        term: GakujoCalendarTermRange(
          start: merged.start,
          end: merged.end,
          noClassDates: merged.noClassDates,
          classDaySwaps: merged.classDaySwaps,
        ),
        events: const [],
        classChanges: const [],
      );
      expect(
        agenda.academicDates!.where(
          (row) => row['date']!.startsWith('2026-04'),
        ),
        [
          {'date': '2026-04-27', 'title': '授業なし'},
          {'date': '2026-04-29', 'title': '火曜の授業に振替'},
        ],
      );
    },
  );
  test('changed login or page cancels even during fallback', () async {
    var current = true;
    await expectLater(
      AgendaYear.load(2026, (_) async {
        current = false;
        throw Exception();
      }, () => current),
      throwsA(isA<ConnectorException>()),
    );
  });
}
