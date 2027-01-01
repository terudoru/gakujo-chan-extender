import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/gakujo_academic_calendar.dart';
import 'package:morebettergakujo_flutter/src/gakujo_calendar_export.dart';
import 'package:morebettergakujo_flutter/src/gakujo_calendar_service.dart';
import 'package:morebettergakujo_flutter/src/gakujo_connector.dart';
import 'package:morebettergakujo_flutter/src/gakujo_connector_class_info.dart';

const _row = {
  'year': '2026',
  'courseCode': '260DA201',
  'title': '早期臨床実習IIB',
  'status': '許可',
};
List<Map<String, Object>> _slots({
  int semester = 1,
  int day = 1,
  int period = 2,
}) => [
  {
    'semester': semester,
    'meetings': [
      {'day': day, 'period': period},
    ],
  },
];
final _monday = DateTime(2026, 4, 13);
final _term = GakujoCalendarTermRange(start: _monday, end: _monday);

GakujoCalendarEvent _event({
  DateTime? date,
  String? title,
  String code = '',
  String teacher = '',
  int? period = 2,
}) {
  final start = date ?? _monday;
  return GakujoCalendarEvent(
    id: 'test',
    title: title ?? _row['title']!,
    start: start,
    end: start.add(const Duration(minutes: 90)),
    location: 'A101',
    teacher: teacher,
    period: period,
    courseCode: code,
    notes: '授業メモ',
  );
}

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;

  test('agenda fills a missing code and requested teacher', () async {
    final events = GakujoCalendarEventBuilder.buildEvents(
      courses: const [
        GakujoCalendarCourse(
          title: '早期　臨床実習 ⅡＢ ◆',
          weekday: DateTime.monday,
          period: 2,
          location: 'A101',
        ),
      ],
      rangeStart: _term.start,
      rangeEnd: _term.end,
    );
    final agenda = GakujoAgenda.capture(
      now: DateTime.utc(2026, 4, 12),
      account: 'test',
      events: await enrichConnectorClasses(
        events,
        _term,
        [_row],
        [_slots()],
        teachers: true,
      ),
      extras: {AgendaExtra.classDetails, AgendaExtra.teachers},
    );
    final item = agenda.classes!.single;
    expect(
      (item['courseCode'], item['teacher']?.isNotEmpty),
      (_row['courseCode'], true),
    );
    expect(item['room'], 'A101');
    expect(item['period'], '2');
    final codeOnly = await enrichConnectorClasses(
      events,
      _term,
      [_row],
      [_slots()],
      teachers: false,
    );
    expect(codeOnly.single.courseCode, _row['courseCode']);
    expect(codeOnly.single.teacher, isEmpty);
    expect(events.single.courseCode, isEmpty);
    expect(events.single.teacher, isEmpty);
  });

  test('agenda shows a cancellation for a uniquely matched uncoded class', () {
    const courses = [
      GakujoCalendarCourse(
        title: '早期　臨床実習 ⅡＢ ◆',
        weekday: DateTime.monday,
        period: 2,
        location: 'A101',
      ),
    ];
    final change = GakujoClassChange(
      kind: GakujoClassChangeKind.cancelled,
      date: _monday,
      period: 2,
      course: _row['title']!,
      courseCode: _row['courseCode']!,
    );
    final preview = <GakujoClassChange>[];
    final updated = GakujoCalendarExport.applyClassChanges(
      courses,
      [change],
      termRange: _term,
      onMatched: preview.add,
    );
    final agenda = GakujoAgenda.capture(
      now: DateTime.utc(2026, 4, 12),
      account: 'test',
      events: GakujoCalendarEventBuilder.buildEvents(
        courses: updated,
        rangeStart: _term.start,
        rangeEnd: _term.end,
      ),
      term: _term,
      classChanges: preview,
      extras: {AgendaExtra.calendar},
    );
    expect((agenda.classes!.length, agenda.changes!.length), (0, 1));
    expect(agenda.changes!.single['kind'], '休講');
    expect(agenda.changes!.single['courseCode'], _row['courseCode']);
  });

  group('term-specific registrations', () {
    Map<String, String> row(int digit) => {
      ..._row,
      'courseCode': '26${digit}DA201',
    };

    setUp(() {
      final json = jsonEncode({
        'year': '2026',
        'folds': {'Ａ': 'A'},
        'courses': {
          for (var digit = 0; digit <= 4; digit++)
            row(digit)['courseCode']!: [
              '08',
              _row['title'],
              false,
              {},
              '教員$digit',
            ],
        },
      });
      final data = ByteData.sublistView(
        Uint8List.fromList(gzip.encode(utf8.encode(json))),
      );
      messenger.setMockMessageHandler('flutter/assets', (_) async => data);
      addTearDown(
        () => messenger.setMockMessageHandler('flutter/assets', null),
      );
    });

    test('a lone term 2 registration cannot fill a term 1 class', () async {
      for (final teachers in [true, false]) {
        final result = await enrichConnectorClasses(
          [_event()],
          _term,
          [row(2)],
          [_slots()],
          teachers: teachers,
          termName: '第1ターム',
        );
        expect((result.single.courseCode, result.single.teacher), ('', ''));
      }
    });

    test('only the matching term can fill a class at each boundary', () async {
      const digits = [1, 2, 3, 4];
      for (final (digit, date) in [
        (1, DateTime(2026, 6, 8)),
        (2, DateTime(2026, 6, 10)),
        (3, DateTime(2026, 12, 1)),
        (4, DateTime(2026, 12, 3)),
      ]) {
        final term = GakujoAcademicCalendar.termForDate(date)!;
        final result = await enrichConnectorClasses(
          [for (final n in digits) _event(date: date, period: n)],
          GakujoCalendarTermRange(start: term.start, end: term.end),
          digits.map(row).toList(),
          [
            for (final n in digits)
              _slots(
                semester: digit <= 2 ? 1 : 2,
                day: date.weekday,
                period: n,
              ),
          ],
          teachers: true,
          termName: term.name,
        );
        expect(result.map((event) => (event.courseCode, event.teacher)), [
          for (final n in digits)
            n == digit ? (row(n)['courseCode'], '教員$n') : ('', ''),
        ], reason: term.name);
      }
    });

    test('zero and unknown digits do not rule out a unique slot', () async {
      final result = await enrichConnectorClasses(
        [_event(period: 1), _event()],
        _term,
        [row(0), row(9)],
        [
          [..._slots(period: 1), ..._slots(semester: 2, period: 1)],
          _slots(),
        ],
        teachers: true,
        termName: '第1ターム',
      );
      expect(result.first.courseCode, '260DA201');
      expect(result.first.teacher, '教員0');
      expect(result.last.courseCode, '269DA201');
    });

    test('free text and manual ranges do not select a term', () async {
      for (final name in [null, '通年', '第1ターム 第2ターム']) {
        final result = await enrichConnectorClasses(
          [_event()],
          GakujoCalendarTermRange(
            start: _monday,
            end: _monday,
            sourceText: '第1ターム',
          ),
          [row(2)],
          [_slots()],
          teachers: true,
          termName: name,
        );
        expect(result.single.courseCode, '262DA201');
        expect(result.single.teacher, '教員2');
      }
    });

    test('a term cannot break ties or override the semester or year', () async {
      final events = [
        _event(),
        _event(period: 3),
        _event(period: 4),
        _event(period: 5, code: '262DA201'),
      ];
      final result = await enrichConnectorClasses(
        events,
        _term,
        [
          row(1),
          row(2),
          row(1),
          {...row(1), 'year': '2025'},
        ],
        [_slots(), _slots(), _slots(semester: 2, period: 3), _slots(period: 4)],
        teachers: true,
        termName: '第1ターム',
      );
      expect(result, events);
    });
  });

  test('only one distinct code at the exact slot and title can win', () async {
    final rows = [
      _row,
      {..._row, 'courseCode': '260DA202', 'status': '不許可'},
      {..._row, 'courseCode': '260DA203'},
      {..._row, 'courseCode': '260DA204'},
      {..._row, 'courseCode': '260DA205'},
      {..._row, 'courseCode': '260DA206', 'title': '早期臨床実習II'},
      {..._row, 'courseCode': '250DA201', 'year': '2025'},
      _row,
    ];
    final slots = [
      _slots(),
      _slots(),
      _slots(semester: 2),
      _slots(day: 2),
      _slots(period: 1),
      _slots(),
      _slots(),
      _slots(),
    ];
    final event = _event();
    Future<GakujoCalendarEvent> match() async => (await enrichConnectorClasses(
      [event],
      _term,
      rows,
      slots,
      teachers: false,
    )).single;
    expect((await match()).courseCode, _row['courseCode']);
    rows.add({..._row, 'courseCode': '260DA207', 'title': '早期臨床 実習ⅡＢ◇'});
    slots.add(_slots());
    expect((await match()).courseCode, isEmpty);
  });

  test(
    'no fallback for a denied, missing, wrong-year or misplaced registration',
    () async {
      final event = _event();
      for (final row in [
        {..._row, 'status': '不許可'},
        {..._row, 'year': '2025'},
        Map.of(_row)..remove('year'),
        {..._row, 'courseCode': '250DA201'},
        {..._row, 'title': '早期臨床実習II'},
        {..._row, 'title': '早期臨床実習IIb'},
      ]) {
        final result = await enrichConnectorClasses([event], _term, [row], [
          _slots(),
        ], teachers: true);
        expect(result.single, same(event));
      }
      for (final slots in <List<List<Map<String, Object>>>>[
        [],
        [[]],
        [_slots(semester: 2)],
        [_slots(day: 2)],
        [_slots(period: 3)],
      ]) {
        final result = await enrichConnectorClasses(
          [event],
          _term,
          [_row],
          slots,
          teachers: true,
        );
        expect(result.single, same(event));
      }
    },
  );

  test('different courses sharing a period resolve by normalized title on both sides', () async {
    final result = await enrichConnectorClasses(
      [
        _event(title: 'ﾌﾟﾛｸﾞﾗﾐﾝｸﾞⅣ'),
        _event(title: '統計学II'),
        _event(title: '統計学I'),
      ],
      _term,
      [
        {..._row, 'title': '統計学 Ⅱ◆', 'courseCode': '260DA202'},
        {..._row, 'title': 'プログラミングＩＶ'},
      ],
      [_slots(), _slots()],
      teachers: false,
    );
    expect(result.map((event) => event.courseCode), [
      '260DA201',
      '260DA202',
      '',
    ]);
    expect(result.every((event) => event.teacher.isEmpty), isTrue);
  });

  test(
    'a same-name make-up in a second room makes that date ambiguous',
    () async {
      final next = DateTime(2026, 4, 20);
      final courses = GakujoCalendarExport.applyClassChanges(
        [
          GakujoCalendarCourse(
            title: _row['title']!,
            weekday: DateTime.monday,
            period: 2,
            location: 'A101',
          ),
        ],
        [
          GakujoClassChange(
            kind: GakujoClassChangeKind.makeUp,
            date: _monday,
            period: 2,
            course: _row['title']!,
            room: 'B101',
          ),
        ],
      );
      final events = GakujoCalendarEventBuilder.buildEvents(
        courses: courses,
        rangeStart: _monday,
        rangeEnd: next,
      );
      final result = await enrichConnectorClasses(
        events,
        GakujoCalendarTermRange(start: _monday, end: next),
        [_row],
        [_slots()],
        teachers: true,
      );
      expect(result.map((e) => e.courseCode), ['', '', _row['courseCode']]);
      expect(result.map((e) => e.teacher.isNotEmpty), [false, false, true]);
    },
  );

  test('explicit non-weekly meetings can match once changes are checked', () async {
    final range = GakujoCalendarTermRange(
      start: _monday,
      end: _monday,
      noClassDates: [_monday],
    );
    final result = await enrichConnectorClasses(
      [_event()], range, [_row], [_slots()], teachers: true, changes: const [],
    );
    expect(result.single.courseCode, _row['courseCode']);
    expect(result.single.teacher, isNotEmpty);
    for (final kind in GakujoClassChangeKind.values) {
      final changed = await enrichConnectorClasses(
        [_event()], _term, [_row], [_slots()], teachers: true,
        changes: [
          GakujoClassChange(kind: kind, date: _monday, period: 2,
              course: _row['title']!, courseCode: '260DA999'),
        ],
      );
      expect(changed.single.courseCode, isEmpty);
      expect(changed.single.teacher, isEmpty);
    }
  });

  test('second semester uses the swapped timetable and retains the year in January', () async {
    final swap = DateTime(2026, 10, 13);
    final term = GakujoCalendarTermRange(
      start: swap,
      end: DateTime(2027, 2, 12),
      classDaySwaps: [GakujoClassDaySwap(date: swap, weekday: DateTime.monday)],
      noClassDates: [DateTime(2027, 1, 11)],
    );
    final events = [
      _event(date: swap),
      _event(date: DateTime(2026, 10, 20)),
      _event(date: DateTime(2027, 1, 25)),
      _event(date: DateTime(2027, 1, 11)),
      _event(date: DateTime(2027, 2, 15)),
      _event(date: swap, period: null),
      _event(date: swap, title: '【補講】早期臨床実習IIB'),
    ];
    final result = await enrichConnectorClasses(
      events,
      term,
      [
        _row,
        {..._row, 'courseCode': '260DA202'},
        {..._row, 'courseCode': '260DA203'},
      ],
      [_slots(semester: 2), _slots(semester: 2, day: 2), _slots()],
      teachers: false,
    );
    expect(result.map((event) => event.courseCode), [
      '260DA201',
      '260DA202',
      '260DA201',
      '',
      '',
      '',
      '',
    ]);
    final tuesdayOnly = await enrichConnectorClasses(
      [events.first],
      term,
      [_row],
      [_slots(semester: 2, day: 2)],
      teachers: true,
    );
    expect(tuesdayOnly.single, same(events.first));
  });

  test(
    'a new academic year still gets its own code but no 2026 teacher',
    () async {
      final monday = DateTime(2027, 4, 12);
      final result = await enrichConnectorClasses(
        [_event(date: DateTime.utc(2027, 4, 11, 23, 45), period: 1)],
        GakujoCalendarTermRange(start: monday, end: monday),
        [
          _row,
          {..._row, 'year': '2027', 'courseCode': '270DA201'},
        ],
        [_slots(period: 1), _slots(period: 1)],
        teachers: true,
      );
      expect(result.single.courseCode, '270DA201');
      expect(result.single.teacher, isEmpty);
    },
  );

  test('existing codes match the catalog by year and full name, independently of registrations', () async {
    final code = _row['courseCode']!;
    final events = [
      _event(code: code, period: null),
      _event(code: code, title: '別科目'),
      _event(code: code, teacher: '教員A', period: 3),
      _event(code: '260DA202', period: 4),
      _event(teacher: '教員B'),
    ];
    final result = await enrichConnectorClasses(
      events,
      _term,
      [_row],
      [_slots()],
      teachers: true,
    );
    expect(result.first.teacher, isNotEmpty);
    expect(result.skip(1).map((event) => event.teacher), [
      '',
      '教員A',
      '',
      '教員B',
    ]);
    expect(result.map((event) => event.courseCode), [
      code,
      code,
      code,
      '260DA202',
      code,
    ]);
    expect(result.last.toJson(), events.last.toJson());
    expect(result.last.period, events.last.period);
    final nextYear = DateTime(2027, 4, 12);
    final other = await enrichConnectorClasses(
      [_event(date: nextYear, code: code)],
      GakujoCalendarTermRange(start: nextYear, end: nextYear),
      [],
      [],
      teachers: true,
    );
    expect(other.single.teacher, isEmpty);
  });

  test(
    'existing codes never require the asset without teacher opt-in',
    () async {
      var reads = 0;
      messenger.setMockMessageHandler('flutter/assets', (_) async {
        reads++;
        return null;
      });
      addTearDown(
        () => messenger.setMockMessageHandler('flutter/assets', null),
      );
      final result = await enrichConnectorClasses(
        [_event(code: _row['courseCode']!)],
        _term,
        [_row],
        [_slots()],
        teachers: false,
      );
      expect(result.single.courseCode, '260DA201');
      expect(result.every((event) => event.teacher.isEmpty), isTrue);
      expect(reads, 0);
    },
  );
}
