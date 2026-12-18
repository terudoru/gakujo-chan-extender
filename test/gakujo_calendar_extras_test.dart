import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/gakujo_app_settings.dart';
import 'package:morebettergakujo_flutter/src/gakujo_calendar_export.dart';
import 'package:morebettergakujo_flutter/src/gakujo_calendar_service.dart';

final _term = GakujoCalendarTermRange(
  start: DateTime(2026, 10, 2),
  end: DateTime(2026, 12, 1),
);

const _weekly = [
  GakujoCalendarCourse(
    title: 'プログラミング基礎Ⅰ',
    weekday: DateTime.tuesday,
    period: 1,
    location: '計算機演習室',
  ),
  GakujoCalendarCourse(
    title: '知的財産概論',
    weekday: DateTime.wednesday,
    period: 2,
    location: 'B-200',
  ),
];

List<String> _meetings(List<GakujoCalendarCourse> courses) => [
      for (final event in GakujoCalendarEventBuilder.buildEvents(
        courses: courses,
        rangeStart: _term.start,
        rangeEnd: _term.end,
        uidNamespace: 'test',
      ))
        '${event.start.month}/${event.start.day} ${event.start.hour}:'
            '${event.start.minute.toString().padLeft(2, '0')} '
            '${event.title} @ ${event.location}',
    ];

void main() {
  group('休講・補講・教室変更', () {
    GakujoClassChange change(String kind, String date, String period,
            String course, String room) =>
        GakujoClassChange.fromJson({
          'kind': kind,
          'date': date,
          'period': period,
          'course': course,
          'room': room,
        })!;

    test('ignores invalid dates and reads decorated class change rows', () {
      GakujoClassChange? parse(String date, String kind) =>
          GakujoClassChange.fromJson({
            'kind': kind,
            'date': date,
            'period': '1',
            'course': '英語',
          });

      expect(parse('2026-02-29', 'kyuko-kyuko'), isNull);
      expect(parse('2026-13-01', 'kyuko-hoko'), isNull);
      expect(parse('2028-02-29', 'odd kyuko-kyuko selected')?.date,
          DateTime(2028, 2, 29));
      expect(parse('2026-10-20', 'kyuko-kyuko kyuko-hoko'), isNull);
      expect(parse('2026-10-20', 'not-kyuko-kyuko'), isNull);
    });

    test('duplicate notices add one make-up class and one exclusion', () {
      final courses = GakujoCalendarExport.applyClassChanges(_weekly, [
        for (var i = 0; i < 2; i++) ...[
          change('kyuko-kyuko', '2026-10-20', '1', 'プログラミング基礎Ⅰ', ''),
          change('kyuko-hoko', '2026-10-24', '3', 'プログラミング基礎Ⅰ', 'A-101'),
        ],
        change('kyuko-hoko', '2026-10-24', '4', 'プログラミング基礎Ⅰ', 'A-101'),
      ]);
      final ics = GakujoCalendarExport.buildIcs(
        courses: courses,
        rangeStart: _term.start,
        rangeEnd: _term.end,
      );
      expect(RegExp('DTSTART;TZID=Asia/Tokyo:20261024T130000').allMatches(ics),
          hasLength(1));
      expect(courses.first.excludedDates, [DateTime(2026, 10, 20)]);
      expect(_meetings(courses).where((m) => m.startsWith('10/24 ')),
          hasLength(2));
    });

    test('a cancelled class is left out and a make-up class added', () {
      final courses = GakujoCalendarExport.applyClassChanges(_weekly, [
        change('kyuko-kyuko', '2026-10-20', '1', 'プログラミング基礎Ⅰ', ''),
        change('kyuko-hoko', '2026-10-24', '3', 'プログラミング基礎Ⅰ', 'A-101'),
      ]);
      final meetings = _meetings(courses);

      expect(meetings, isNot(contains(startsWith('10/20 8:45'))));
      expect(meetings, contains('10/27 8:45 プログラミング基礎Ⅰ @ 計算機演習室'));
      expect(meetings, contains('10/24 13:00 プログラミング基礎Ⅰ @ A-101'));
    });

    test('a room change moves only that meeting', () {
      final meetings = _meetings(
        GakujoCalendarExport.applyClassChanges(_weekly, [
          change('kyuko-kyoshitsu', '2026-10-21', '2', '知的財産概論', 'E-260'),
        ]),
      );

      expect(
        meetings.where((m) => m.startsWith('10/21 10:30')),
        ['10/21 10:30 知的財産概論 @ E-260'],
      );
      expect(meetings, contains('10/28 10:30 知的財産概論 @ B-200'));
    });

    for (final cancellationFirst in [true, false]) {
      test(
          'a cancellation suppresses a room change '
          '(${cancellationFirst ? 'cancellation first' : 'room change first'})',
          () {
        final cancellation =
            change('kyuko-kyuko', '2026-10-20', '1', 'プログラミング基礎Ⅰ', '');
        final roomChange =
            change('kyuko-kyoshitsu', '2026-10-20', '1', 'プログラミング基礎Ⅰ', 'E-260');
        final meetings = _meetings(
          GakujoCalendarExport.applyClassChanges(_weekly, [
            if (cancellationFirst) cancellation,
            roomChange,
            if (!cancellationFirst) cancellation,
            change('kyuko-hoko', '2026-10-24', '1', 'プログラミング基礎Ⅰ', 'A-101'),
          ]),
        );

        expect(meetings, isNot(contains(startsWith('10/20 8:45'))));
        expect(meetings, contains('10/27 8:45 プログラミング基礎Ⅰ @ 計算機演習室'));
        expect(meetings, contains('10/24 8:45 プログラミング基礎Ⅰ @ A-101'));
      });
    }

    test('a one-off cancellation matches only its date, course and period', () {
      GakujoCalendarCourse meeting(int day, String title, int period) =>
          GakujoCalendarCourse(
            title: title,
            weekday: DateTime.friday,
            period: period,
            sourceDate: DateTime(2026, 10, day),
            recursWeekly: false,
          );
      final courses = GakujoCalendarExport.applyClassChanges(
        [
          meeting(23, 'A', 3),
          meeting(30, 'A', 3),
          meeting(23, 'A', 4),
          meeting(23, 'B', 3),
        ],
        [change('kyuko-kyuko', '2026-10-23', '3', 'A', '')],
      );
      final events = GakujoCalendarEventBuilder.buildEvents(
        courses: courses,
        rangeStart: _term.start,
        rangeEnd: _term.end,
      );
      expect(
        events.map(
          (event) => '${event.title}:${event.start.day}:${event.start.hour}',
        ),
        ['B:23:13', 'A:23:14', 'A:30:13'],
      );
      final ics = GakujoCalendarExport.buildIcs(
        courses: courses,
        rangeStart: _term.start,
        rangeEnd: _term.end,
      );
      final blocks = ics.split('BEGIN:VEVENT').skip(1).toList();
      expect(blocks, hasLength(3));
      expect(
        blocks.where((block) => block.contains('SUMMARY:A\r\n')).any(
              (block) =>
                  block.contains('DTSTART;TZID=Asia/Tokyo:20261023T130000'),
            ),
        isFalse,
      );
    });

    test('the page rows are read week by week', () async {
      final result = await Process.run(
        'node',
        [
          'test/support/gakujo_calendar_extras_changes_harness.cts',
          GakujoCalendarExport.classChangesFetchScript(
            start: DateTime(2026, 12, 28),
            end: DateTime(2027, 1, 10),
          ),
        ],
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      );
      expect(result.exitCode, 0, reason: '${result.stderr}');
      final payload = jsonDecode(result.stdout as String) as Map;
      expect(payload['requests'], [
        '_flowId=KHW0001100-flow',
        'k1 20261228',
        'k2 20270104',
      ]);
      final changes = [
        for (final raw in payload['changes'] as List)
          GakujoClassChange.fromJson(raw as Map),
      ];
      expect(
        [
          for (final c in changes)
            '${c!.kind.name} ${c.date.year}/${c.date.month}/${c.date.day} '
                '${c.period} ${c.courseCode} ${c.course} ${c.room}',
        ],
        [
          'cancelled 2026/12/29 1 263T0506 プログラミング基礎Ⅰ 計算機演習室',
          'makeUp 2027/1/9 3 263T0506 プログラミング基礎Ⅰ A-101',
        ],
      );
    });

    test('a failed week is rejected while successful empty weeks are accepted',
        () async {
      for (final scenario in ['httpError', 'htmlError', 'timeout', 'empty']) {
        final result = await Process.run(
          'node',
          [
            'test/support/gakujo_calendar_extras_changes_harness.cts',
            GakujoCalendarExport.classChangesFetchScript(
              start: DateTime(2026, 12, 28),
              end: DateTime(2027, 1, 10),
            ),
            scenario,
          ],
          stdoutEncoding: utf8,
          stderrEncoding: utf8,
        );
        expect(result.exitCode, 0, reason: '$scenario: ${result.stderr}');
        final raw = result.stdout as String;
        final payload = jsonDecode(raw) as Map;
        expect(
          payload['requests'],
          [
            '_flowId=KHW0001100-flow',
            'k1 20261228',
            'k2 20270104',
          ],
          reason: scenario,
        );
        if (scenario == 'empty') {
          expect(GakujoCalendarExport.classChangesFromJson(raw), isEmpty);
        } else {
          expect(
            () => GakujoCalendarExport.classChangesFromJson(raw),
            throwsFormatException,
            reason: scenario,
          );
        }
      }
    });
  });

  test('legacy deadline options are ignored without losing calendar settings',
      () {
    final expected = const GakujoCalendarImportSettings(
      method: GakujoCalendarImportMethod.deviceCalendar,
      termSource: GakujoCalendarTermSource.pageOrManual,
      termTarget: GakujoCalendarTermTarget.third,
      includeNoClassDates: false,
      calendarTitle: '授業',
      applyClassChanges: false,
    ).toJson();
    for (final includeDeadlines in [true, false]) {
      final legacy = {
        ...expected,
        'includeAssignmentDeadlines': includeDeadlines,
      };
      for (final raw in [legacy, jsonEncode(legacy)]) {
        final restored = GakujoCalendarImportSettings.fromJson(raw);
        expect(restored.toJson(), expected);
      }
    }
  });

  test('the calendar options are saved with the import settings', () {
    final restored = GakujoCalendarImportSettings.fromJson(
      const GakujoCalendarImportSettings(
        applyClassChanges: false,
      ).toJson(),
    );
    expect(restored.applyClassChanges, isFalse);
    expect(
      GakujoCalendarImportSettings.fromJson(const {}).applyClassChanges,
      isTrue,
    );
  });
}

/// Gakujo's 休講補講 flow: the entry page, then one page per week with rows
/// classed kyuko-kyuko (休講), kyuko-hoko (補講), kyuko-kaiko (no change).
