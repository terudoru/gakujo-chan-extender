import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/gakujo_academic_calendar.dart';
import 'package:morebettergakujo_flutter/src/gakujo_calendar_export.dart';
import 'package:morebettergakujo_flutter/src/gakujo_calendar_service.dart';

class _CountingSwap extends GakujoClassDaySwap {
  _CountingSwap() : super(date: DateTime(2026, 6, 16), weekday: DateTime.monday);
  int reads = 0;

  @override
  DateTime get date {
    reads++;
    return super.date;
  }
}

class _CountedCourse extends GakujoCalendarCourse {
  _CountedCourse() : super(title: '演習', weekday: DateTime.monday, period: 2);
  int reads = 0;

  @override
  String get officialDescription {
    reads++;
    return '演習の説明';
  }
}

void main() {
  const channel = MethodChannel('net.yoshida.morebettergakujo/calendar');

  TestWidgetsFlutterBinding.ensureInitialized();

  test('buildEvents retains distinct parsed course codes in either order', () {
    final range = GakujoCalendarTermRange(
      start: DateTime(2026, 6, 15), end: DateTime(2026, 6, 15),
    );
    final courses = GakujoCalendarExport.filterCoursesForTerm(
      courses: _officialCourses(
        codes: ['262G5001', '262G5002'], dates: ['20260615', '20260622'],
      ),
      termRange: range, termName: '第2ターム',
    );
    List<GakujoCalendarEvent> build(List<GakujoCalendarCourse> input) =>
        GakujoCalendarEventBuilder.buildEvents(
          courses: input, rangeStart: range.start, rangeEnd: range.end,
          uidNamespace: 'niigata-2026-第2ターム',
        );
    expect(courses.map((course) => course.courseCode),
        unorderedEquals(['262G5001', '262G5002']));
    final originalIds = [for (final course in courses) build([course]).single.id];
    expect(originalIds.toSet(), hasLength(2));
    expect(originalIds, unorderedEquals([
      'niigata-2026-第2ターム|262G5001|1|1|A-101|2026|06|15',
      'niigata-2026-第2ターム|262G5002|1|1|A-101|2026|06|15',
    ]));
    for (final input in [courses, courses.reversed.toList()]) {
      expect(build(input).map((event) => event.id), unorderedEquals(originalIds));
    }
    final ics = GakujoCalendarExport.buildIcs(
      courses: courses, rangeStart: range.start, rangeEnd: range.end,
      uidNamespace: 'niigata-2026-第2ターム',
    );
    expect(RegExp('BEGIN:VEVENT').allMatches(ics), hasLength(2));
  });

  for (final code in ['262G5001', '']) {
    test('buildEvents deduplicates repeated observations with code "$code"', () {
      final course = _officialCourses(
        codes: ['262G5001'], dates: ['20260615', '20260622'],
      ).firstWhere((course) => course.recursWeekly).copyWith(courseCode: code);
      final events = GakujoCalendarEventBuilder.buildEvents(
        courses: [
          course,
          course.copyWith(
            courseCode: code.isEmpty ? '' : '２６２ｇ５００１',
            recursWeekly: false, sourceDate: DateTime(2026, 6, 15),
          ),
        ],
        rangeStart: DateTime(2026, 6, 15), rangeEnd: DateTime(2026, 6, 15),
      );
      expect(events, hasLength(1));
    });
  }

  test('buildEvents deduplicates parsed swap-day weekly and one-off meetings', () {
    final range = GakujoCalendarTermRange(
      start: DateTime(2026, 10, 13), end: DateTime(2026, 10, 13),
      classDaySwaps: [
        GakujoClassDaySwap(date: DateTime(2026, 10, 13), weekday: DateTime.monday),
      ],
    );
    final courses = GakujoCalendarExport.filterCoursesForTerm(
      courses: GakujoCalendarExport.applyClassDaySwaps(
        _officialCourses(
          codes: ['263T0506'], dates: ['20261005', '20261013', '20261019'],
        ), range.classDaySwaps,
      ),
      termRange: range, termName: '第3ターム',
    );
    List<GakujoCalendarEvent> build(List<GakujoCalendarCourse> input) =>
        GakujoCalendarEventBuilder.buildEvents(
          courses: input, rangeStart: range.start, rangeEnd: range.end,
          classDaySwaps: range.classDaySwaps,
        );
    expect(courses, hasLength(2));
    expect(courses.map((course) => course.weekday).toSet(),
        {DateTime.monday, DateTime.tuesday});
    expect({for (final course in courses) build([course]).single.id},
        hasLength(2));
    expect(build(courses), hasLength(1));
  });

  for (final codes in [
    ['263T0506'],
    ['263T0506', '263T0507'],
  ]) {
    test('buildEvents resolves missing metadata only for a unique code $codes', () {
      final range = GakujoCalendarTermRange(
        start: DateTime(2026, 10, 13), end: DateTime(2026, 10, 13),
        classDaySwaps: [
          GakujoClassDaySwap(date: DateTime(2026, 10, 13), weekday: DateTime.monday),
        ],
      );
      final courses = GakujoCalendarExport.filterCoursesForTerm(
        courses: GakujoCalendarExport.applyClassDaySwaps(
          _officialCourses(
            codes: codes, dates: ['20261005', '20261013', '20261019'],
            omitCodeOnDate: '20261013',
          ), range.classDaySwaps,
        ),
        termRange: range, termName: '第3ターム',
      );
      expect(courses.where((course) => course.courseCode.isNotEmpty),
          hasLength(codes.length));
      expect(courses.where((course) => course.courseCode.isEmpty), hasLength(1));
      final knownIds = {
        for (final course in courses.where((course) => course.courseCode.isNotEmpty))
          GakujoCalendarEventBuilder.buildEvents(
            courses: [course], rangeStart: range.start, rangeEnd: range.end,
            classDaySwaps: range.classDaySwaps,
          ).single.id,
      };
      for (final input in [courses, courses.reversed.toList()]) {
        final events = GakujoCalendarEventBuilder.buildEvents(
          courses: input, rangeStart: range.start, rangeEnd: range.end,
          classDaySwaps: range.classDaySwaps,
        );
        expect(events, hasLength(codes.length == 1 ? 1 : 3));
        expect(events.map((event) => event.id), containsAll(knownIds));
        if (codes.length == 1) {
          expect(events.single.id, knownIds.single);
        }
      }
    });
  }

  test('buildEvents retains a missing-code meeting in a different room', () {
    final course = _officialCourses(
      codes: ['262G5001'], dates: ['20260615', '20260622'],
    ).firstWhere((course) => course.recursWeekly);
    final events = GakujoCalendarEventBuilder.buildEvents(
      courses: [
        course,
        course.copyWith(
          courseCode: '', location: 'B-202', officialLocation: 'B-202',
          recursWeekly: false,
          sourceDate: DateTime(2026, 6, 15),
        ),
      ],
      rangeStart: DateTime(2026, 6, 15), rangeEnd: DateTime(2026, 6, 15),
    );
    expect(events, hasLength(2));
    expect(events.map((event) => event.location), unorderedEquals(['A-101', 'B-202']));
  });

  test('weekly event descriptions are prepared once per course', () {
    final course = _CountedCourse();
    final events = GakujoCalendarEventBuilder.buildEvents(
      courses: [course], rangeStart: DateTime(2026, 6, 1), rangeEnd: DateTime(2026, 6, 30),
    );
    expect(events, hasLength(5));
    expect(events.every((event) => event.notes == '演習の説明'), isTrue);
    expect(course.reads, 1);
  });

  test('same-title meetings without a code remain distinct by room', () {
    final day = DateTime(2026, 6, 15);
    final first = _officialCourses(
      codes: ['262G5001'], dates: ['20260615', '20260622'],
    ).firstWhere((course) => course.recursWeekly).copyWith(courseCode: '');
    final other = first.copyWith(
      location: 'B-202', officialLocation: 'B-202',
      recursWeekly: false, sourceDate: day,
    );
    for (final courses in [[first, other], [other, first]]) {
      final events = GakujoCalendarEventBuilder.buildEvents(
        courses: courses, rangeStart: day, rangeEnd: day,
      );
      expect(events.map((e) => e.location), unorderedEquals(['A-101', 'B-202']));
      expect(events.map((e) => e.id).toSet(), hasLength(2));
    }
  });

  test('ICS only merges uncoded meetings with a unique match in the same room', () {
    final day = DateTime(2026, 6, 15);
    final course = _officialCourses(
      codes: ['262G5001'], dates: ['20260615', '20260622'],
    ).firstWhere((course) => course.recursWeekly);
    final listed = course.copyWith(courseCode: '', recursWeekly: false, sourceDate: day);
    int count(List<GakujoCalendarCourse> input) => RegExp('BEGIN:VEVENT').allMatches(
      GakujoCalendarExport.buildIcs(courses: input, rangeStart: day, rangeEnd: day),
    ).length;
    expect(count([course, listed]), 1);
    expect(count([course, listed.copyWith(location: 'B-202', officialLocation: 'B-202')]), 2);
    expect(count([course, course.copyWith(courseCode: '262G5002'), listed]), 3);
  });

  test('event builder rejects invalid or excessively long ranges', () {
    for (final range in [
      (DateTime(2026, 1, 2), DateTime(2026, 1, 1)),
      (DateTime(2026), DateTime(2030)),
    ]) {
      expect(
        () => GakujoCalendarEventBuilder.buildEvents(
          courses: const [], rangeStart: range.$1, rangeEnd: range.$2,
        ),
        throwsFormatException,
      );
    }
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('deleteAddedEvents asks native side to remove marked events in range',
      () async {
    MethodCall? capturedCall;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      capturedCall = call;
      return {'removed': '7'};
    });

    final result =
        await const MethodChannelGakujoCalendarService().deleteAddedEvents(
      rangeStart: DateTime(2026, 6, 11, 13),
      rangeEnd: DateTime(2026, 8, 5, 1),
      calendarTitle: 'More Better Gakujo 検証',
    );

    expect(result.removed, 7);
    expect(capturedCall?.method, 'deleteAddedEvents');
    expect(
      (capturedCall?.arguments as Map<dynamic, dynamic>)['calendarTitle'],
      'More Better Gakujo 検証',
    );
    expect(
      (capturedCall?.arguments as Map<dynamic, dynamic>)['rangeStartMillis'],
      DateTime.utc(2026, 6, 10, 15).millisecondsSinceEpoch,
    );
    expect(
      (capturedCall?.arguments as Map<dynamic, dynamic>)['rangeEndMillis'],
      DateTime.utc(2026, 8, 5, 15).millisecondsSinceEpoch,
    );
  });

  test('syncEvents can target a validation calendar title', () async {
    MethodCall? capturedCall;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      capturedCall = call;
      return {'added': 1, 'removed': 0, 'openedFallback': false};
    });

    final result = await const MethodChannelGakujoCalendarService().syncEvents(
      events: [
        GakujoCalendarEvent(
          id: 'calendar-validation|validation-1',
          title: '検証予定',
          start: DateTime(2026, 6, 11, 8, 45),
          end: DateTime(2026, 6, 11, 10, 15),
          location: '検証教室 A',
          teacher: 'More Better Gakujo',
          notes: '木曜 1限\n08:45 - 10:15\n教室: 検証教室 A',
        ),
      ],
      rangeStart: DateTime(2026, 6, 11),
      rangeEnd: DateTime(2026, 6, 11),
      calendarTitle: 'More Better Gakujo 検証',
    );

    expect(result.added, 1);
    expect(capturedCall?.method, 'syncEvents');
    expect(
      (capturedCall?.arguments as Map<dynamic, dynamic>)['calendarTitle'],
      'More Better Gakujo 検証',
    );
    expect(
      (capturedCall?.arguments as Map<dynamic, dynamic>)['uidNamespace'],
      'calendar-validation',
    );
    final payload =
        (capturedCall?.arguments as Map<dynamic, dynamic>)['events'] as List;
    final eventJson = payload.single as Map<dynamic, dynamic>;
    expect(eventJson['title'], '検証予定');
    expect(
      eventJson['startMillis'],
      DateTime.utc(2026, 6, 10, 23, 45).millisecondsSinceEpoch,
    );
    expect(
      eventJson['endMillis'],
      DateTime.utc(2026, 6, 11, 1, 15).millisecondsSinceEpoch,
    );
    expect(eventJson['location'], '検証教室 A');
    expect(eventJson['teacher'], 'More Better Gakujo');
    expect(eventJson['notes'], contains('木曜 1限'));
    expect(eventJson['notes'], contains('08:45 - 10:15'));
    expect(
      (capturedCall?.arguments as Map<dynamic, dynamic>)['rangeStartMillis'],
      DateTime.utc(2026, 6, 10, 15).millisecondsSinceEpoch,
    );
    expect(
      (capturedCall?.arguments as Map<dynamic, dynamic>)['rangeEndMillis'],
      DateTime.utc(2026, 6, 11, 15).millisecondsSinceEpoch,
    );
  });

  test('syncEvents rejects an empty replacement without a namespace', () async {
    var nativeCalls = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      nativeCalls += 1;
      return {'added': 0, 'removed': 1, 'openedFallback': false};
    });

    await expectLater(
      const MethodChannelGakujoCalendarService().syncEvents(
        events: const [],
        rangeStart: DateTime(2026, 6, 11),
        rangeEnd: DateTime(2026, 8, 5),
      ),
      throwsA(isA<ArgumentError>()),
    );
    expect(nativeCalls, 0);
  });

  test('syncEvents sends a cancelled last meeting as an empty JST replacement',
      () async {
    MethodCall? capturedCall;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      capturedCall = call;
      return {'added': 0, 'removed': 1, 'openedFallback': false};
    });
    final courses = GakujoCalendarExport.applyClassChanges(
      [
        GakujoCalendarCourse(
          title: 'A',
          weekday: DateTime.friday,
          period: 3,
          sourceDate: DateTime(2026, 10, 23),
          recursWeekly: false,
        ),
      ],
      [
        GakujoClassChange.fromJson({
          'kind': 'kyuko-kyuko',
          'date': '2026-10-23',
          'period': '3',
          'course': 'A',
        })!,
      ],
    );
    final events = GakujoCalendarEventBuilder.buildEvents(
      courses: courses,
      rangeStart: DateTime(2026, 10, 23),
      rangeEnd: DateTime(2026, 10, 23),
      uidNamespace: 'term-3',
    );
    expect(events, isEmpty);

    final result = await const MethodChannelGakujoCalendarService().syncEvents(
      events: events,
      rangeStart: DateTime(2026, 10, 23),
      rangeEnd: DateTime(2026, 10, 23),
      uidNamespace: 'term-3',
    );

    expect(result.added, 0);
    expect(result.removed, 1);
    expect(capturedCall?.method, 'syncEvents');
    final args = capturedCall!.arguments as Map;
    expect(args['uidNamespace'], 'term-3');
    expect(args['events'], isEmpty);
    expect(args['rangeStartMillis'],
        DateTime.utc(2026, 10, 22, 15).millisecondsSinceEpoch);
    expect(args['rangeEndMillis'],
        DateTime.utc(2026, 10, 23, 15).millisecondsSinceEpoch);
  });

  test('syncEvents rejects invalid explicit namespaces before calling native',
      () async {
    var nativeCalls = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      nativeCalls += 1;
      return {'added': 0, 'removed': 0};
    });
    for (final namespace in ['', ' ', 'term-3|course', 'term-3\n']) {
      await expectLater(
        const MethodChannelGakujoCalendarService().syncEvents(
          events: const [],
          rangeStart: DateTime(2026, 10, 23),
          rangeEnd: DateTime(2026, 10, 23),
          uidNamespace: namespace,
        ),
        throwsA(isA<ArgumentError>()),
      );
    }
    await expectLater(
      const MethodChannelGakujoCalendarService().syncEvents(
        events: [
          GakujoCalendarEvent(
            id: 'term-3|course',
            title: 'A',
            start: DateTime(2026, 10, 23, 13),
            end: DateTime(2026, 10, 23, 14, 30),
          ),
        ],
        rangeStart: DateTime(2026, 10, 23),
        rangeEnd: DateTime(2026, 10, 23),
        uidNamespace: 'term-4',
      ),
      throwsA(isA<ArgumentError>()),
    );
    expect(nativeCalls, 0);
  });

  test('syncEvents rejects mixed namespaces before calling native', () async {
    var nativeCalls = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      nativeCalls += 1;
      return {'added': 2, 'removed': 0, 'openedFallback': false};
    });
    GakujoCalendarEvent event(String id) => GakujoCalendarEvent(
          id: id,
          title: '検証予定',
          start: DateTime(2026, 6, 11, 8, 45),
          end: DateTime(2026, 6, 11, 10, 15),
        );

    await expectLater(
      const MethodChannelGakujoCalendarService().syncEvents(
        events: [event('term-1|one'), event('term-2|two')],
        rangeStart: DateTime(2026, 6, 11),
        rangeEnd: DateTime(2026, 8, 5),
      ),
      throwsA(isA<ArgumentError>()),
    );
    expect(nativeCalls, 0);
  });

  test('buildEvents expands classes into concrete event instances', () {
    final events = GakujoCalendarEventBuilder.buildEvents(
      courses: const [
        GakujoCalendarCourse(
          title: '日本国憲法',
          weekday: DateTime.monday,
          period: 1,
          location: 'E-260',
          teacher: '山田 太郎',
        ),
      ],
      rangeStart: DateTime(2026, 6, 11),
      rangeEnd: DateTime(2026, 6, 30),
      uidNamespace: 'niigata-2026-第2ターム',
      termLabel: '2026年度 第2ターム',
    );

    expect(events, hasLength(3));
    expect(events.first.title, '日本国憲法');
    expect(events.first.start, DateTime(2026, 6, 15, 8, 45));
    expect(events.first.end, DateTime(2026, 6, 15, 10, 15));
    expect(events.first.location, 'E-260');
    expect(events.first.teacher, '山田 太郎');
    expect(events.first.notes, contains('月曜 1限'));
    expect(events.first.notes, contains('08:45 - 10:15'));
    expect(events.first.notes, contains('教室: E-260'));
    expect(events.first.notes, contains('担当教員: 山田 太郎'));
    expect(events.first.notes, contains('ターム: 2026年度 第2ターム'));
  });

  test('buildEvents serializes lesson times as Asia/Tokyo wall clock', () {
    final events = GakujoCalendarEventBuilder.buildEvents(
      courses: const [
        GakujoCalendarCourse(
          title: '日本国憲法',
          weekday: DateTime.monday,
          period: 1,
        ),
      ],
      rangeStart: DateTime(2026, 6, 15),
      rangeEnd: DateTime(2026, 6, 15),
    );

    expect(events.single.start, DateTime(2026, 6, 15, 8, 45));
    expect(events.single.end, DateTime(2026, 6, 15, 10, 15));
    expect(
      events.single.toJson()['startMillis'],
      DateTime.utc(2026, 6, 14, 23, 45).millisecondsSinceEpoch,
    );
  });

  test('buildEvents prefers official Google schedule display fields', () {
    final events = GakujoCalendarEventBuilder.buildEvents(
      courses: const [
        GakujoCalendarCourse(
          title: '人工知能入門',
          weekday: DateTime.wednesday,
          period: 4,
          officialTitle: '人工知能入門（Gコード）',
          officialLocation: '工学部 101',
          officialDescription: '学務Google連携の説明',
        ),
      ],
      rangeStart: DateTime(2026, 6, 29),
      rangeEnd: DateTime(2026, 7, 3),
      uidNamespace: 'niigata-2026-第2ターム',
      termLabel: '2026年度 第2ターム',
    );

    expect(events, hasLength(1));
    expect(events.single.title, '人工知能入門（Gコード）');
    expect(events.single.id, contains('人工知能入門（Gコード）'));
    expect(events.single.location, '工学部 101');
    expect(events.single.id, contains('工学部 101'));
    expect(events.single.notes, contains('学務Google連携の説明'));
    expect(events.single.notes, contains('ターム: 2026年度 第2ターム'));
  });

  test('buildEvents excludes no-class days', () {
    final events = GakujoCalendarEventBuilder.buildEvents(
      courses: const [
        GakujoCalendarCourse(
          title: '月曜講義',
          weekday: DateTime.monday,
          period: 2,
        ),
      ],
      rangeStart: DateTime(2026, 6, 11),
      rangeEnd: DateTime(2026, 6, 30),
      noClassDates: [DateTime(2026, 6, 22)],
      uidNamespace: 'niigata-2026-第2ターム',
    );

    expect(
      events.map((event) => event.start),
      [
        DateTime(2026, 6, 15, 10, 30),
        DateTime(2026, 6, 29, 10, 30),
      ],
    );
  });

  test('buildEvents expands source-date observations as weekly courses', () {
    final events = GakujoCalendarEventBuilder.buildEvents(
      courses: [
        GakujoCalendarCourse(
          title: '物理学基礎BⅠ',
          weekday: DateTime.wednesday,
          period: 1,
          location: '総合教育研究棟 F-271',
          sourceDate: DateTime(2026, 6, 17),
        ),
      ],
      rangeStart: DateTime(2026, 6, 11),
      rangeEnd: DateTime(2026, 7, 10),
      uidNamespace: 'niigata-2026-第2ターム',
    );

    expect(
      events.map((event) => event.start),
      [
        DateTime(2026, 6, 17, 8, 45),
        DateTime(2026, 6, 24, 8, 45),
        DateTime(2026, 7, 1, 8, 45),
        DateTime(2026, 7, 8, 8, 45),
      ],
    );
  });

  test('device calendar honors biweekly COUNT, clipping and swap weeks', () {
    final parsed = GakujoCalendarExport.coursesFromOfficialScheduleExportText('''
BEGIN:VCALENDAR
BEGIN:VEVENT
UID:seminar@example.invalid
SUMMARY:隔週ゼミ
DTSTART;TZID=Asia/Tokyo:20261012T084500
DTEND;TZID=Asia/Tokyo:20261012T101500
RRULE:FREQ=WEEKLY;INTERVAL=2;COUNT=3
END:VEVENT
END:VCALENDAR
''');
    List<DateTime> starts(DateTime start) => GakujoCalendarEventBuilder.buildEvents(
      courses: parsed,
      rangeStart: start,
      rangeEnd: DateTime(2026, 11, 30),
      classDaySwaps: [
        for (final day in [19, 26])
          GakujoClassDaySwap(date: DateTime(2026, 10, day), weekday: DateTime.friday),
        for (final day in [20, 27])
          GakujoClassDaySwap(date: DateTime(2026, 10, day), weekday: DateTime.monday),
      ],
    ).map((event) => event.start).toList();
    final dates = [
      DateTime(2026, 10, 12, 8, 45),
      DateTime(2026, 10, 27, 8, 45),
      DateTime(2026, 11, 9, 8, 45),
    ];
    expect(starts(DateTime(2026, 10, 1)), dates);
    expect(starts(DateTime(2026, 10, 19)), dates.skip(1));
  });

  test('a calendar range includes all of its first and last civil days', () {
    final events = GakujoCalendarEventBuilder.buildEvents(
      courses: [
        GakujoCalendarCourse(
          title: '補講', weekday: DateTime.monday, period: 1,
          recursWeekly: false, sourceDate: DateTime(2026, 6, 15),
        ),
        const GakujoCalendarCourse(title: '講義', weekday: DateTime.monday, period: 2),
      ],
      rangeStart: DateTime(2026, 6, 15, 12),
      rangeEnd: DateTime(2026, 6, 15, 12),
    );
    expect(events.map((e) => e.title), ['補講', '講義']);
  });

  test('ICS starts on the first civil day even when a time was supplied', () {
    final ics = GakujoCalendarExport.buildIcs(
      courses: const [
        GakujoCalendarCourse(title: '講義', weekday: DateTime.monday, period: 1),
      ],
      rangeStart: DateTime(2026, 6, 15, 12),
      rangeEnd: DateTime(2026, 6, 15, 12),
    );
    expect(ics, contains('DTSTART;TZID=Asia/Tokyo:20260615T084500'));
  });

  test('weekly classes share the same swap calendar', () {
    final swap = _CountingSwap();
    final events = GakujoCalendarEventBuilder.buildEvents(
      courses: [
        for (var i = 0; i < 20; i++)
          GakujoCalendarCourse(title: '講義$i', weekday: DateTime.monday, period: 1),
      ],
      rangeStart: DateTime(2026, 6, 15),
      rangeEnd: DateTime(2026, 6, 21),
      classDaySwaps: [swap],
    );
    expect(events, hasLength(40));
    expect(swap.reads, 1);
  });

  test('buildEvents excludes an EXDATE and adds its moved exception once', () {
    final parsed =
        GakujoCalendarExport.coursesFromOfficialScheduleExportText('''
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
''');
    final filtered = GakujoCalendarExport.filterCoursesForTerm(
      courses: parsed,
      termRange: GakujoCalendarTermRange(
        start: DateTime(2026, 6, 11),
        end: DateTime(2026, 8, 8),
      ),
    );

    final events = GakujoCalendarEventBuilder.buildEvents(
      courses: filtered,
      rangeStart: DateTime(2026, 7, 13),
      rangeEnd: DateTime(2026, 7, 27),
      noClassDates: [DateTime(2026, 7, 22)],
      uidNamespace: 'niigata-2026-第2ターム',
    );

    expect(events.map((event) => event.start), [
      DateTime(2026, 7, 13, 8, 45),
      DateTime(2026, 7, 22, 8, 45),
      DateTime(2026, 7, 27, 8, 45),
    ]);
    expect(
      events.where((event) => event.start.weekday == DateTime.wednesday),
      hasLength(1),
    );
  });

  test('buildEvents preserves civil weekdays across a daylight-saving change',
      () {
    final events = GakujoCalendarEventBuilder.buildEvents(
      courses: const [
        GakujoCalendarCourse(
          title: '月曜講義',
          weekday: DateTime.monday,
          period: 1,
        ),
      ],
      rangeStart: DateTime(2026, 10, 26),
      rangeEnd: DateTime(2026, 11, 9),
    );

    expect(
      events.map((event) => event.start),
      [
        DateTime(2026, 10, 26, 8, 45),
        DateTime(2026, 11, 2, 8, 45),
        DateTime(2026, 11, 9, 8, 45),
      ],
    );
    expect(events.every((event) => event.start.weekday == DateTime.monday),
        isTrue);
  });

  test('buildEvents ignores malformed weekdays and periods', () {
    final events = GakujoCalendarEventBuilder.buildEvents(
      courses: const [
        GakujoCalendarCourse(
          title: '曜日なし',
          weekday: 0,
          period: 1,
        ),
        GakujoCalendarCourse(
          title: '時限なし',
          weekday: DateTime.monday,
          period: 99,
        ),
        GakujoCalendarCourse(
          title: '有効な講義',
          weekday: DateTime.monday,
          period: 1,
        ),
      ],
      rangeStart: DateTime(2026, 6, 11),
      rangeEnd: DateTime(2026, 6, 20),
      uidNamespace: 'niigata-2026-第2ターム',
    );

    expect(events, hasLength(1));
    expect(events.single.title, '有効な講義');
  });

  test('buildEvents gives stable IDs for the same class instance', () {
    List<GakujoCalendarEvent> build() {
      return GakujoCalendarEventBuilder.buildEvents(
        courses: const [
          GakujoCalendarCourse(
            title: ' 情報 リテラシー ',
            weekday: DateTime.tuesday,
            period: 3,
            location: ' A-101 ',
          ),
        ],
        rangeStart: DateTime(2026, 6, 11),
        rangeEnd: DateTime(2026, 6, 20),
        uidNamespace: 'niigata-2026-第2ターム',
      );
    }

    expect(build().single.id, build().single.id);
  });

  test('buildEvents separates same-slot courses by normalized course code', () {
    String idFor(String courseCode) {
      return GakujoCalendarEventBuilder.buildEvents(
        courses: [
          GakujoCalendarCourse(
            title: '同名授業',
            weekday: DateTime.monday,
            period: 1,
            location: 'A-101',
            courseCode: courseCode,
          ),
        ],
        rangeStart: DateTime(2026, 6, 15),
        rangeEnd: DateTime(2026, 6, 15),
        uidNamespace: 'niigata-2026-第2ターム',
      ).single.id;
    }

    expect(idFor('262G5001'), isNot(idFor('262G5002')));
    expect(idFor('２６２ｇ５００１'), idFor('262G5001'));
  });

  test('buildEvents uses the Tokyo wall date in event IDs', () {
    final events = GakujoCalendarEventBuilder.buildEvents(
      courses: const [
        GakujoCalendarCourse(
          title: '夜間講義',
          weekday: DateTime.monday,
          period: 7,
        ),
      ],
      rangeStart: DateTime(2026, 6, 15),
      rangeEnd: DateTime(2026, 6, 15),
      uidNamespace: 'niigata-2026-第2ターム',
    );

    expect(events.single.id, endsWith('|2026|06|15'));
  });
}

List<GakujoCalendarCourse> _officialCourses({
  required List<String> codes,
  required List<String> dates,
  String? omitCodeOnDate,
}) => GakujoCalendarExport.coursesFromOfficialScheduleExportText([
  'BEGIN:VCALENDAR',
  for (final code in codes)
    for (final date in dates) ...[
      'BEGIN:VEVENT',
      'UID:$code-$date@example.invalid',
      'SUMMARY:同名授業',
      'DTSTART;TZID=Asia/Tokyo:${date}T084500',
      'DTEND;TZID=Asia/Tokyo:${date}T101500',
      'LOCATION:A-101',
      if (date != omitCodeOnDate) 'DESCRIPTION:開講番号 $code',
      'END:VEVENT',
    ],
  'END:VCALENDAR',
].join('\r\n'));
