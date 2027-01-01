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

    test('title matching preserves case and qualifiers', () {
      final notice = change('kyuko-kyuko', '2026-10-20', '1', '演習IIB', '');
      final course = _weekly.first.copyWith(title: '演習 ⅡＢ ◆◇');
      expect(GakujoCalendarExport.matchesClassChange(course, notice), isTrue);
      for (final title in ['演習IIb', '演習II', '◆演習IIB', '演習IIB（英語）']) {
        expect(
          GakujoCalendarExport.matchesClassChange(
            course.copyWith(title: title),
            notice,
          ),
          isFalse,
        );
      }
      expect(
        GakujoCalendarExport.matchesClassChange(
          course.copyWith(title: 'ﾌﾟﾛｸﾞﾗﾐﾝｸﾞⅣ'),
          change('kyuko-kyuko', '2026-10-20', '1', 'プログラミングＩＶ', ''),
        ),
        isTrue,
      );
    });

    test('a cancellation needs one meeting and one course identity', () {
      final day = DateTime(2026, 10, 20);
      final course = _weekly.first.copyWith(title: '演習 ⅡＢ ◆');
      final other = course.copyWith(title: '演習IIB', location: 'B-200');
      GakujoClassChange cancel(String code) => GakujoClassChange(
            kind: GakujoClassChangeKind.cancelled,
            date: day,
            period: 1,
            course: '演習IIB',
            courseCode: code,
          );
      final coded = cancel('263G5023');
      final different = other.copyWith(courseCode: '263G5024');
      final preview = <GakujoClassChange>[];
      List<GakujoCalendarCourse> apply(
        List<GakujoCalendarCourse> courses,
        List<GakujoClassChange> changes,
      ) {
        preview.clear();
        return GakujoCalendarExport.applyClassChanges(
          courses,
          changes,
          termRange: _term,
          onMatched: preview.add,
        );
      }

      for (final input in [
        [different],
        [course, other],
        [other, course],
        [different, course],
        [course.copyWith(weekday: DateTime.monday)],
        [course.copyWith(period: 2)],
        [
          course.copyWith(
            recursWeekly: false,
            sourceDate: DateTime(2026, 10, 13),
          ),
        ],
      ]) {
        expect(apply(input, [coded]), input);
        expect(preview, isEmpty);
      }
      expect(apply([course], [coded, cancel('263G5024')]), [course]);
      expect(preview, isEmpty);
      final exact = other.copyWith(courseCode: ' ２６３ｇ５０２３ ');
      expect(apply([exact, different], [cancel('')]), [exact, different]);
      expect(preview, isEmpty);
      final updated = apply([course, exact, different], [coded]);
      expect(updated.map((c) => c.excludedDates), [[], [day], []]);
      expect(preview, [coded]);
      final notices = [coded, cancel('')];
      for (final changes in [notices, notices.reversed.toList()]) {
        final result = apply([course, exact], changes);
        expect(result.map((c) => c.excludedDates), [[], [day]]);
        expect(preview, [coded]);
      }
      final anotherDay = other.copyWith(weekday: DateTime.monday);
      final unique = apply([course, anotherDay], [coded]);
      expect(unique.map((c) => c.excludedDates), [[day], []]);
      expect(preview, [coded]);
    });

    test('term filtering keeps uncoded meetings in different rooms distinct', () {
      final day = DateTime(2026, 10, 20);
      final regular = _weekly.first.copyWith(title: '演習', sourceDate: day);
      final other = regular.copyWith(location: 'B-200');
      final courses = GakujoCalendarExport.filterCoursesForTerm(
        courses: [regular, other],
        termRange: _term,
        termName: '第3ターム',
      );
      final updated = GakujoCalendarExport.applyClassChanges(
        courses,
        [change('kyuko-kyuko', '2026-10-20', '1', '演習', '')],
        termRange: _term,
      );
      final events = GakujoCalendarEventBuilder.buildEvents(
        courses: updated,
        rangeStart: day,
        rangeEnd: day,
      );
      expect(
        events.map((event) => event.location),
        unorderedEquals(['計算機演習室', 'B-200']),
      );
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

    Future<String> fetchChanges([String? scenario]) async {
      final result = await Process.run(
        'node',
        [
          'test/support/gakujo_calendar_extras_changes_harness.cts',
          GakujoCalendarExport.classChangesFetchScript(
            start: DateTime(2026, 12, 28),
            end: DateTime(2027, 1, 10),
          ),
          ?scenario,
        ],
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      );
      expect(result.exitCode, 0, reason: '$scenario: ${result.stderr}');
      return result.stdout as String;
    }

    test('the page rows are read week by week', () async {
      final payload = jsonDecode(await fetchChanges()) as Map;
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

    test('alphanumeric registration codes identify all three changes', () async {
      final changes = GakujoCalendarExport.classChangesFromJson(
        await fetchChanges('alphanumeric'),
      );
      expect(
        changes.map((c) => (c.kind, c.courseCode, c.course)),
        [
          (GakujoClassChangeKind.cancelled, '260DA201', '演習'),
          (GakujoClassChangeKind.roomChange, '264T12AB3', '講義'),
          (GakujoClassChangeKind.makeUp, '260DA201', '演習'),
        ],
      );
      const seminar = GakujoCalendarCourse(
        title: '演習',
        weekday: DateTime.tuesday,
        period: 1,
        courseCode: '260DA201',
      );
      final events = GakujoCalendarEventBuilder.buildEvents(
        courses: GakujoCalendarExport.applyClassChanges([
          seminar,
          seminar.copyWith(courseCode: '260DA202'),
          _weekly.last.copyWith(title: '講義', courseCode: '264T12AB3'),
        ], changes),
        rangeStart: DateTime(2026, 12, 28),
        rangeEnd: DateTime(2027, 1, 10),
      );
      expect(
        events.where((e) => e.start.day == 29).single.courseCode,
        '260DA202',
      );
      expect(events.where((e) => e.start.day == 30).single.location, '新室');
      expect(events.where((e) => e.start.day == 6).single.location, 'B-200');
      final makeUp = events.where((e) => e.start.day == 9).single;
      expect(
        (makeUp.courseCode, makeUp.period, makeUp.location),
        ('260DA201', 3, '別室'),
      );
    });

    test('an unreadable row cannot silently turn into a partial success',
        () async {
      for (final code in ['260DA20', '260DA20123', '260Da201', 'x260DA201']) {
        final raw = await fetchChanges('invalid-$code');
        expect(
          () => GakujoCalendarExport.classChangesFromJson(raw),
          throwsFormatException,
          reason: code,
        );
      }
    });

    test('decoding rejects invalid rows even alongside a valid change', () {
      const valid = {
        'kind': 'kyuko-kyuko',
        'date': '2026-10-20',
        'period': '1',
        'code': '260DA201',
        'course': '演習',
      };
      for (final row in [
        null,
        {...valid, 'date': '2026-02-29'},
        {...valid, 'period': '8'},
        {...valid, 'kind': 'kyuko-hoko kyuko-kyuko'},
        {...valid, 'course': ''},
      ]) {
        final raw = jsonEncode({'status': 'ok', 'changes': [valid, row]});
        expect(
          () => GakujoCalendarExport.classChangesFromJson(raw),
          throwsFormatException,
          reason: '$row',
        );
      }
    });

    test('a failed week is rejected while successful empty weeks are accepted',
        () async {
      for (final scenario in ['httpError', 'htmlError', 'timeout', 'empty']) {
        final raw = await fetchChanges(scenario);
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
