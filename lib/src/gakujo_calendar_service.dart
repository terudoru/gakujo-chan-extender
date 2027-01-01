import 'package:flutter/services.dart';

import 'gakujo_academic_calendar.dart';
import 'gakujo_calendar_export.dart';

int _tokyoDateBoundaryMillis(
  DateTime value, {
  int hour = 0,
  int minute = 0,
  int second = 0,
}) {
  return DateTime.utc(
    value.year,
    value.month,
    value.day,
    hour - 9,
    minute,
    second,
  ).millisecondsSinceEpoch;
}

DateTime _calendarDateAfterDays(DateTime value, int days) {
  return DateTime(value.year, value.month, value.day + days);
}

String _calendarEventNamespace(List<GakujoCalendarEvent> events) {
  String? namespace;
  for (final event in events) {
    final separator = event.id.indexOf('|');
    if (separator <= 0) {
      throw ArgumentError.value(
        event.id,
        'events',
        'カレンダー予定IDに同期範囲の識別子がありません',
      );
    }
    final candidate = event.id.substring(0, separator);
    if (namespace != null && namespace != candidate) {
      throw ArgumentError.value(
        events,
        'events',
        '異なる同期範囲のカレンダー予定を同時に追加できません',
      );
    }
    namespace = candidate;
  }
  return namespace!;
}

class GakujoCalendarSyncResult {
  const GakujoCalendarSyncResult({
    required this.added,
    required this.removed,
    required this.openedFallback,
  });

  final int added;
  final int removed;
  final bool openedFallback;

  factory GakujoCalendarSyncResult.fromJson(Map<dynamic, dynamic> json) {
    return GakujoCalendarSyncResult(
      added: int.tryParse(json['added']?.toString() ?? '') ?? 0,
      removed: int.tryParse(json['removed']?.toString() ?? '') ?? 0,
      openedFallback: json['openedFallback'] == true,
    );
  }
}

class GakujoCalendarDeleteResult {
  const GakujoCalendarDeleteResult({required this.removed});

  final int removed;

  factory GakujoCalendarDeleteResult.fromJson(Map<dynamic, dynamic> json) {
    return GakujoCalendarDeleteResult(
      removed: int.tryParse(json['removed']?.toString() ?? '') ?? 0,
    );
  }
}

class GakujoCalendarEvent {
  const GakujoCalendarEvent({
    required this.id,
    required this.title,
    required this.start,
    required this.end,
    this.location = '',
    this.teacher = '',
    this.courseCode = '',
    this.period,
    this.notes = '',
  });

  final String id;
  final String title;
  final DateTime start;
  final DateTime end;
  final String location;
  final String teacher;
  final String courseCode;
  final int? period;
  final String notes;

  Map<String, Object?> toJson() {
    return {
      'id': id,
      'title': title,
      'startMillis': _tokyoWallClockMillis(start),
      'endMillis': _tokyoWallClockMillis(end),
      'location': location,
      'teacher': teacher,
      'notes': notes,
    };
  }

  static int _tokyoWallClockMillis(DateTime value) {
    if (value.isUtc) {
      return value.millisecondsSinceEpoch;
    }
    return DateTime.utc(
      value.year,
      value.month,
      value.day,
      value.hour - 9,
      value.minute,
      value.second,
      value.millisecond,
      value.microsecond,
    ).millisecondsSinceEpoch;
  }
}

abstract class GakujoCalendarService {
  const GakujoCalendarService();

  bool get supportsDirectSync;

  Future<GakujoCalendarSyncResult> syncEvents({
    required List<GakujoCalendarEvent> events,
    required DateTime rangeStart,
    required DateTime rangeEnd,
    String? calendarTitle,
    String? uidNamespace,
  });

  Future<GakujoCalendarDeleteResult> deleteAddedEvents({
    required DateTime rangeStart,
    required DateTime rangeEnd,
    String? calendarTitle,
  });
}

class MethodChannelGakujoCalendarService extends GakujoCalendarService {
  const MethodChannelGakujoCalendarService();

  static const _channel = MethodChannel(
    'net.yoshida.morebettergakujo/calendar',
  );

  @override
  bool get supportsDirectSync => true;

  @override
  Future<GakujoCalendarSyncResult> syncEvents({
    required List<GakujoCalendarEvent> events,
    required DateTime rangeStart,
    required DateTime rangeEnd,
    String? calendarTitle,
    String? uidNamespace,
  }) async {
    if (uidNamespace != null &&
        (uidNamespace.trim().isEmpty ||
            uidNamespace != uidNamespace.trim() ||
            uidNamespace.contains(RegExp(r'[|\r\n]')))) {
      throw ArgumentError.value(uidNamespace, 'uidNamespace', '同期範囲の識別子が不正です');
    }
    if (events.isEmpty && uidNamespace == null) {
      throw ArgumentError.value(
        uidNamespace,
        'uidNamespace',
        '空の同期には同期範囲の識別子が必要です',
      );
    }
    final eventNamespace =
        events.isEmpty ? uidNamespace! : _calendarEventNamespace(events);
    if (uidNamespace != null && uidNamespace != eventNamespace) {
      throw ArgumentError.value(
        uidNamespace,
        'uidNamespace',
        '同期範囲の識別子がカレンダー予定と一致しません',
      );
    }
    final result = await _channel.invokeMapMethod<String, Object?>(
      'syncEvents',
      {
        'calendarTitle': calendarTitle ?? 'More Better Gakujo 授業',
        'uidNamespace': eventNamespace,
        'rangeStartMillis': _tokyoDateBoundaryMillis(rangeStart),
        'rangeEndMillis': _tokyoDateBoundaryMillis(
          _calendarDateAfterDays(rangeEnd, 1),
        ),
        'events': events.map((event) => event.toJson()).toList(),
      },
    );
    return GakujoCalendarSyncResult.fromJson(result ?? const {});
  }

  @override
  Future<GakujoCalendarDeleteResult> deleteAddedEvents({
    required DateTime rangeStart,
    required DateTime rangeEnd,
    String? calendarTitle,
  }) async {
    final result = await _channel.invokeMapMethod<String, Object?>(
      'deleteAddedEvents',
      {
        'calendarTitle': ?calendarTitle,
        'rangeStartMillis': _tokyoDateBoundaryMillis(rangeStart),
        'rangeEndMillis': _tokyoDateBoundaryMillis(
          _calendarDateAfterDays(rangeEnd, 1),
        ),
      },
    );
    return GakujoCalendarDeleteResult.fromJson(result ?? const {});
  }
}

class UnsupportedGakujoCalendarService extends GakujoCalendarService {
  const UnsupportedGakujoCalendarService();

  @override
  bool get supportsDirectSync => false;

  @override
  Future<GakujoCalendarSyncResult> syncEvents({
    required List<GakujoCalendarEvent> events,
    required DateTime rangeStart,
    required DateTime rangeEnd,
    String? calendarTitle,
    String? uidNamespace,
  }) {
    throw MissingPluginException(
      'この環境では端末のカレンダーと直接連携できません',
    );
  }

  @override
  Future<GakujoCalendarDeleteResult> deleteAddedEvents({
    required DateTime rangeStart,
    required DateTime rangeEnd,
    String? calendarTitle,
  }) {
    throw MissingPluginException(
      'この環境では端末のカレンダーと直接連携できません',
    );
  }
}

class GakujoCalendarEventBuilder {
  const GakujoCalendarEventBuilder._();

  static List<GakujoCalendarEvent> buildEvents({
    required List<GakujoCalendarCourse> courses,
    required DateTime rangeStart,
    required DateTime rangeEnd,
    List<DateTime> noClassDates = const [],
    List<GakujoClassDaySwap> classDaySwaps = const [],
    String uidNamespace = 'manual',
    String termLabel = '',
  }) {
    final firstDay = DateTime.utc(rangeStart.year, rangeStart.month, rangeStart.day);
    final lastDay = DateTime.utc(rangeEnd.year, rangeEnd.month, rangeEnd.day);
    if (lastDay.isBefore(firstDay) || lastDay.difference(firstDay).inDays > 740 || courses.length > 1000) {
      throw const FormatException('カレンダーの期間または授業数が大きすぎます');
    }
    final startDay = DateTime(rangeStart.year, rangeStart.month, rangeStart.day);
    final endDay = DateTime(rangeEnd.year, rangeEnd.month, rangeEnd.day);
    // Index the calendar once, only if there is a weekly class.
    late final datesByWeekday = () {
      final swaps = {
        for (final swap in GakujoCalendarExport.classDaySwapsInRange(
          classDaySwaps, rangeStart: startDay, rangeEnd: endDay,
        ))
          swap.date: swap.weekday,
      };
      final dates = <int, List<DateTime>>{};
      for (var day = startDay;
          !day.isAfter(endDay);
          day = _calendarDateAfterDays(day, 1)) {
        (dates[swaps[day] ?? day.weekday] ??= []).add(day);
      }
      return dates;
    }();
    final noClassKeys = noClassDates
        .map((date) => DateTime(date.year, date.month, date.day))
        .toSet();
    final events = <({GakujoCalendarEvent event, String courseCode})>[];
    for (final course in courses) {
      final courseCode = GakujoCalendarExport.courseCodeFromText(course.courseCode);
      final time = GakujoCalendarExport.periodTimes[course.period];
      if (time == null ||
          course.title.trim().isEmpty ||
          course.weekday < DateTime.monday ||
          course.weekday > DateTime.sunday) {
        continue;
      }
      final excludedKeys = {
        for (final date in course.excludedDates)
          DateTime(date.year, date.month, date.day),
      };

      late final title = GakujoCalendarExport.displayTitleForCourse(course);
      late final location = GakujoCalendarExport.displayLocationForCourse(course);
      late final notes = GakujoCalendarExport.descriptionForCourse(
        course: course,
        periodTime: time,
        termLabel: termLabel,
      );
      late final idPrefix = _eventIdPrefix(
        course, uidNamespace, courseCode, title, location,
      );
      void addEvent(DateTime date) {
        if (!excludedKeys.contains(date) &&
            !(course.recursWeekly && noClassKeys.contains(date))) {
          if (events.length >= 10000) throw const FormatException('カレンダーの予定数が大きすぎます');
          final start = DateTime(
            date.year,
            date.month,
            date.day,
            time.startHour,
            time.startMinute,
          );
          final end = DateTime(
            date.year,
            date.month,
            date.day,
            time.endHour,
            time.endMinute,
          );
          events.add((
            courseCode: courseCode,
            event: GakujoCalendarEvent(
              id: [
                idPrefix,
                start.year,
                start.month.toString().padLeft(2, '0'),
                start.day.toString().padLeft(2, '0'),
              ].join('|'),
              title: title,
              start: start,
              end: end,
              location: location,
              teacher: course.teacher.trim(),
              courseCode: courseCode,
              period: course.period,
              notes: notes,
            ),
          ));
        }
      }

      if (!course.recursWeekly) {
        final sourceDate = course.sourceDate;
        if (sourceDate != null) {
          final date = DateTime(
            sourceDate.year,
            sourceDate.month,
            sourceDate.day,
          );
          if (!date.isBefore(startDay) && !date.isAfter(endDay)) {
            addEvent(date);
          }
        }
        continue;
      }

      for (final date in datesByWeekday[course.weekday] ?? const <DateTime>[]) {
        if (GakujoCalendarExport.inWeeklySeries(course, date)) {
          addEvent(date);
        }
      }
    }
    // Gakujo also lists the meetings of a weekly class one by one; when the
    // weekly series is not cut on that date (no-class days not applied), the
    // same meeting would otherwise appear twice. Distinct course codes may
    // share a title and start, so retain that identity during deduplication.
    final knownCodes = <(DateTime, String, String), Set<String>>{};
    for (final (:event, :courseCode) in events) {
      if (courseCode.isNotEmpty) {
        (knownCodes[(event.start, event.title, event.location)] ??= <String>{})
            .add(courseCode);
      }
    }
    final seen = <(DateTime, String, String, String)>{};
    final unique = [
      for (final (:event, :courseCode) in events)
        // Missing optional metadata identifies a duplicate only when exactly
        // one known code matches the meeting, including its room. Keep an
        // ambiguous observation rather than choosing among distinct courses.
        if (!(courseCode.isEmpty &&
                knownCodes[(event.start, event.title, event.location)]?.length ==
                    1) &&
            seen.add((
              event.start,
              event.title,
              courseCode,
              courseCode.isEmpty ? event.location : '',
            )))
          event,
    ];
    unique.sort((a, b) => a.start.compareTo(b.start));
    return unique;
  }

  static String _eventIdPrefix(
    GakujoCalendarCourse course,
    String uidNamespace,
    String normalizedCourseCode,
    String title,
    String location,
  ) {
    String normalize(String value) {
      return value.replaceAll(RegExp(r'\s+'), ' ').trim();
    }

    final stableCourseIdentity = normalizedCourseCode.isNotEmpty
        ? normalizedCourseCode
        : normalize(title);
    return [
      uidNamespace,
      stableCourseIdentity,
      course.weekday,
      course.period,
      normalize(location),
    ].join('|');
  }
}
