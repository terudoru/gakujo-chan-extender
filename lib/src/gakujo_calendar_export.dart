import 'dart:convert';

import 'generated/calendar_registration_page_fetch.g.dart';
import 'generated/calendar_extraction.g.dart';
import 'generated/calendar_class_changes_fetch.g.dart';
import 'generated/calendar_official_google_schedule_integration.g.dart';
import 'generated/calendar_official_schedule_export_execution.g.dart';
import 'generated/calendar_official_schedule_export_fetch.g.dart';
import 'generated/calendar_schedule_month_navigation.g.dart';
import 'generated/calendar_schedule_day_selection.g.dart';
import 'generated/calendar_schedule_month_view_activation.g.dart';
import 'gakujo_academic_calendar.dart';
import 'gakujo_assignment.dart';
import 'gakujo_calendar_service.dart';
import 'gakujo_dated_activity.dart';
import 'gakujo_text_normalization.dart';

int _parseWeeklyInterval(String? value) {
  final interval = int.tryParse(value ?? '');
  return interval != null && interval > 1 ? interval : 1;
}

class GakujoCalendarCourse {
  const GakujoCalendarCourse({
    required this.title,
    required this.weekday,
    required this.period,
    this.location = '',
    this.teacher = '',
    this.officialTitle = '',
    this.officialLocation = '',
    this.officialDescription = '',
    this.sourceDate,
    this.recursWeekly = true,
    this.weeklyInterval = 1,
    this.weeklySeriesEnd,
    this.excludedDates = const [],
    this.termHint = '',
    this.courseCode = '',
  });

  final String title;
  final int weekday;
  final int period;
  final String location;
  final String teacher;
  final String officialTitle;
  final String officialLocation;
  final String officialDescription;
  final DateTime? sourceDate;
  final bool recursWeekly;
  final int weeklyInterval;
  // Inclusive Tokyo date, computed before clipping or applying exclusions.
  final DateTime? weeklySeriesEnd;
  final List<DateTime> excludedDates;
  final String termHint;
  final String courseCode;

  GakujoCalendarCourse copyWith({
    String? title,
    int? weekday,
    int? period,
    String? location,
    String? teacher,
    String? officialTitle,
    String? officialLocation,
    String? officialDescription,
    Object? sourceDate = _unchanged,
    bool? recursWeekly,
    int? weeklyInterval,
    DateTime? weeklySeriesEnd,
    List<DateTime>? excludedDates,
    String? termHint,
    String? courseCode,
  }) {
    return GakujoCalendarCourse(
      title: title ?? this.title,
      weekday: weekday ?? this.weekday,
      period: period ?? this.period,
      location: location ?? this.location,
      teacher: teacher ?? this.teacher,
      officialTitle: officialTitle ?? this.officialTitle,
      officialLocation: officialLocation ?? this.officialLocation,
      officialDescription: officialDescription ?? this.officialDescription,
      sourceDate:
          sourceDate == _unchanged ? this.sourceDate : sourceDate as DateTime?,
      recursWeekly: recursWeekly ?? this.recursWeekly,
      weeklyInterval: weeklyInterval ?? this.weeklyInterval,
      weeklySeriesEnd: weeklySeriesEnd ?? this.weeklySeriesEnd,
      excludedDates: excludedDates ?? this.excludedDates,
      termHint: termHint ?? this.termHint,
      courseCode: courseCode ?? this.courseCode,
    );
  }

  Map<String, Object?> toJson() {
    return {
      'title': title,
      'weekday': weekday,
      'period': period,
      'location': location,
      'teacher': teacher,
      'officialTitle': officialTitle,
      'officialLocation': officialLocation,
      'officialDescription': officialDescription,
      if (sourceDate != null) 'sourceDate': _dateOnly(sourceDate!),
      if (!recursWeekly) 'recursWeekly': false,
      if (weeklyInterval > 1) 'weeklyInterval': weeklyInterval,
      if (weeklySeriesEnd != null)
        'weeklySeriesEnd': _dateOnly(weeklySeriesEnd!),
      if (excludedDates.isNotEmpty)
        'excludedDates': excludedDates.map(_dateOnly).toList(),
      'termHint': termHint,
      'courseCode': courseCode,
    };
  }

  factory GakujoCalendarCourse.fromJson(Map<dynamic, dynamic> json) {
    final sourceDate = _parseDateOnly(json['sourceDate']?.toString());
    final excludedDates = _normalizedDateList(
      (json['excludedDates'] is Iterable<dynamic>)
          ? (json['excludedDates'] as Iterable<dynamic>)
              .map((value) => _parseDateOnly(value?.toString()))
              .whereType<DateTime>()
          : const <DateTime>[],
    );
    final explicitWeekday = int.tryParse(json['weekday']?.toString() ?? '');
    return GakujoCalendarCourse(
      title: json['title']?.toString() ?? '',
      weekday: explicitWeekday ?? sourceDate?.weekday ?? 0,
      period: int.tryParse(json['period']?.toString() ?? '') ?? 0,
      location: json['location']?.toString() ?? '',
      teacher: json['teacher']?.toString() ?? '',
      officialTitle: json['officialTitle']?.toString() ?? '',
      officialLocation: json['officialLocation']?.toString() ?? '',
      officialDescription: json['officialDescription']?.toString() ?? '',
      sourceDate: sourceDate,
      recursWeekly: json['recursWeekly'] != false,
      weeklyInterval: _parseWeeklyInterval(json['weeklyInterval']?.toString()),
      weeklySeriesEnd: DateTime.tryParse(
        json['weeklySeriesEnd']?.toString() ?? '',
      ),
      excludedDates: excludedDates,
      termHint: json['termHint']?.toString() ?? '',
      courseCode: _normalizeCourseCode(json['courseCode']?.toString() ?? ''),
    );
  }

  static String _dateOnly(DateTime value) {
    String twoDigits(int number) => number.toString().padLeft(2, '0');
    return '${value.year}-${twoDigits(value.month)}-${twoDigits(value.day)}';
  }

  static DateTime? _parseDateOnly(String? raw) {
    final match = RegExp(
      r'^\s*(20[0-9]{2})[-/]([0-9]{1,2})[-/]([0-9]{1,2})\s*$',
    ).firstMatch(raw ?? '');
    if (match == null) {
      return null;
    }
    final year = int.tryParse(match.group(1) ?? '');
    final month = int.tryParse(match.group(2) ?? '');
    final day = int.tryParse(match.group(3) ?? '');
    if (year == null || month == null || day == null) {
      return null;
    }
    return _validatedLocalDate(year, month, day);
  }

  static String _normalizeCourseCode(String value) {
    const fullWidth = '０１２３４５６７８９ＡＢＣＤＥＦＧＨＩＪＫＬＭＮＯＰＱＲＳＴＵＶＷＸＹＺ';
    const halfWidth = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ';
    final buffer = StringBuffer();
    for (final codeUnit in value.trim().toUpperCase().codeUnits) {
      final char = String.fromCharCode(codeUnit);
      final index = fullWidth.indexOf(char);
      buffer.write(index >= 0 ? halfWidth[index] : char);
    }
    return buffer.toString();
  }
}

const _unchanged = Object();

DateTime? _validatedLocalDate(int year, int month, int day) {
  if (!_hasExactDateTimeParts(year, month, day, 0, 0, 0)) {
    return null;
  }
  return DateTime(year, month, day);
}

List<DateTime> _normalizedDateList(Iterable<DateTime> values) {
  final byDate = <String, DateTime>{};
  for (final value in values) {
    final date = DateTime(value.year, value.month, value.day);
    byDate[GakujoCalendarCourse._dateOnly(date)] = date;
  }
  final dates = byDate.values.toList()..sort();
  return dates;
}

bool _hasExactDateTimeParts(
  int year,
  int month,
  int day,
  int hour,
  int minute,
  int second,
) {
  final value = DateTime.utc(year, month, day, hour, minute, second);
  return value.year == year &&
      value.month == month &&
      value.day == day &&
      value.hour == hour &&
      value.minute == minute &&
      value.second == second;
}

class GakujoPeriodTime {
  const GakujoPeriodTime({
    required this.startHour,
    required this.startMinute,
    required this.endHour,
    required this.endMinute,
  });

  final int startHour;
  final int startMinute;
  final int endHour;
  final int endMinute;
}

class GakujoCalendarTermRange {
  const GakujoCalendarTermRange({
    required this.start,
    required this.end,
    this.sourceText = '',
    this.noClassDates = const [],
    this.classDaySwaps = const [],
  });

  final DateTime start;
  final DateTime end;
  final String sourceText;
  final List<DateTime> noClassDates;
  final List<GakujoClassDaySwap> classDaySwaps;

  bool get isValid => !end.isBefore(start);
}

/// A change on Gakujo's 休講補講 page for one class meeting.
enum GakujoClassChangeKind { cancelled, makeUp, roomChange }

class GakujoClassChange {
  const GakujoClassChange({
    required this.kind,
    required this.date,
    required this.period,
    required this.course,
    this.courseCode = '',
    this.room = '',
  });

  final GakujoClassChangeKind kind;
  final DateTime date;
  final int period;
  final String course;
  final String courseCode;
  final String room;

  /// Reads a row the 休講補講 script sent. Its class tells the change:
  /// kyuko-kyuko (休講), kyuko-hoko (補講), kyuko-kyoshitsu (教室変更).
  static GakujoClassChange? fromJson(Map<dynamic, dynamic> json) {
    final classes =
        (json['kind']?.toString() ?? '').split(RegExp(r'\s+')).toSet();
    final kinds = [
      if (classes.contains('kyuko-kyuko')) GakujoClassChangeKind.cancelled,
      if (classes.contains('kyuko-hoko')) GakujoClassChangeKind.makeUp,
      if (classes.contains('kyuko-kyoshitsu')) GakujoClassChangeKind.roomChange,
    ];
    final date = GakujoCalendarCourse._parseDateOnly(json['date']?.toString());
    final period = int.tryParse(json['period']?.toString() ?? '');
    final course = json['course']?.toString().trim() ?? '';
    if (kinds.length != 1 ||
        date == null ||
        period == null ||
        !GakujoCalendarExport.periodTimes.containsKey(period) ||
        course.isEmpty) {
      return null;
    }
    return GakujoClassChange(
      kind: kinds.single,
      date: date,
      period: period,
      course: course,
      courseCode: json['code']?.toString().trim() ?? '',
      room: json['room']?.toString().trim() ?? '',
    );
  }
}

class GakujoCalendarExtraction {
  const GakujoCalendarExtraction({
    required this.courses,
    required this.termRange,
    this.locationCandidates = const [],
  });

  final List<GakujoCalendarCourse> courses;
  final GakujoCalendarTermRange? termRange;
  final List<GakujoCalendarCourse> locationCandidates;
}

class _IcalendarEvent {
  _IcalendarEvent(this.properties);

  final Map<String, List<String>> properties;

  String first(String name) {
    final values = properties[name.toUpperCase()];
    return values == null || values.isEmpty ? '' : values.first;
  }

  Iterable<String> all(String name) {
    return properties[name.toUpperCase()] ?? const <String>[];
  }
}

class GakujoCalendarExport {
  const GakujoCalendarExport._();

  static const Map<int, GakujoPeriodTime> periodTimes = {
    1: GakujoPeriodTime(
      startHour: 8,
      startMinute: 45,
      endHour: 10,
      endMinute: 15,
    ),
    2: GakujoPeriodTime(
      startHour: 10,
      startMinute: 30,
      endHour: 12,
      endMinute: 0,
    ),
    3: GakujoPeriodTime(
      startHour: 13,
      startMinute: 0,
      endHour: 14,
      endMinute: 30,
    ),
    4: GakujoPeriodTime(
      startHour: 14,
      startMinute: 45,
      endHour: 16,
      endMinute: 15,
    ),
    5: GakujoPeriodTime(
      startHour: 16,
      startMinute: 30,
      endHour: 18,
      endMinute: 0,
    ),
    6: GakujoPeriodTime(
      startHour: 18,
      startMinute: 10,
      endHour: 19,
      endMinute: 40,
    ),
    7: GakujoPeriodTime(
      startHour: 19,
      startMinute: 45,
      endHour: 21,
      endMinute: 15,
    ),
  };

  static String displayTitleForCourse(GakujoCalendarCourse course) {
    final official = _normalizedDisplayText(course.officialTitle);
    return official.isNotEmpty
        ? official
        : _normalizedDisplayText(course.title);
  }

  static String displayLocationForCourse(GakujoCalendarCourse course) {
    final official = _normalizedDisplayText(course.officialLocation);
    return official.isNotEmpty
        ? official
        : _normalizedDisplayText(course.location);
  }

  static String descriptionForCourse({
    required GakujoCalendarCourse course,
    required GakujoPeriodTime periodTime,
    String termLabel = '',
  }) {
    final term = _normalizedDisplayText(termLabel);
    final official = _normalizedMultilineText(course.officialDescription);
    if (official.isNotEmpty) {
      return [
        official,
        if (term.isNotEmpty) 'ターム: $term',
      ].join('\n');
    }

    final lines = <String>[
      '${_weekdayLabel(course.weekday)}曜 ${course.period}限',
      '${_clockLabel(periodTime.startHour, periodTime.startMinute)} - '
          '${_clockLabel(periodTime.endHour, periodTime.endMinute)}',
    ];
    final location = displayLocationForCourse(course);
    if (location.isNotEmpty) {
      lines.add('教室: $location');
    }
    final teacher = _normalizedDisplayText(course.teacher);
    if (teacher.isNotEmpty) {
      lines.add('担当教員: $teacher');
    }
    if (term.isNotEmpty) {
      lines.add('ターム: $term');
    }
    return lines.join('\n');
  }

  static List<GakujoCalendarCourse> coursesFromJson(String raw) {
    return extractionFromJson(raw).courses;
  }

  static List<GakujoCalendarCourse> coursesFromOfficialGoogleCalendarUrls(
    Iterable<String> urls,
  ) {
    final rawCourses = <Map<String, Object?>>[];
    for (final url in urls.expand(_googleCalendarUrlsFromText)) {
      final course = _courseFromOfficialGoogleCalendarUrl(url);
      if (course == null) {
        continue;
      }
      rawCourses.add(course.toJson());
    }
    return _coursesFromDecoded(rawCourses);
  }

  /// Courses backed by Gakujo's Google Calendar template links: every course
  /// the page scan enriched from such a link, plus the courses in [urls].
  static List<GakujoCalendarCourse> officialGoogleCourses({
    required List<GakujoCalendarCourse> pageCourses,
    Iterable<String> urls = const [],
  }) {
    return _coursesFromDecoded([
      for (final course in pageCourses)
        if (_hasOfficialCalendarData(course)) course.toJson(),
      for (final course in coursesFromOfficialGoogleCalendarUrls(urls))
        course.toJson(),
    ]);
  }

  static Iterable<String> _googleCalendarUrlsFromText(String raw) sync* {
    final normalized = raw
        .replaceAll('&amp;', '&')
        .replaceAll(r'\u0026', '&')
        .replaceAll('\\/', '/');
    final matches = RegExp(r'''https?:\/\/[^'"<>\s)]+''').allMatches(
      normalized,
    );
    var yielded = false;
    for (final match in matches) {
      final value = match.group(0);
      if (value == null) {
        continue;
      }
      yielded = true;
      yield value;
    }
    if (!yielded) {
      yield normalized;
    }
  }

  static List<GakujoCalendarCourse> filterCoursesForTerm({
    required List<GakujoCalendarCourse> courses,
    required GakujoCalendarTermRange termRange,
    String termName = '',
  }) {
    final coursesWithTermMetadata = courses.where(_hasTermMetadata).toList();
    if (coursesWithTermMetadata.isEmpty) {
      return _mergeCourseSlots(courses);
    }

    final normalizedTermName = _normalizeTermHint(termName);
    final selectedTermCode = termCodeFromTermName(termName);
    final matched = <GakujoCalendarCourse>[
      for (final course in courses)
        // Keep a course that carries no term metadata: without a course code,
        // source date, or term hint there is nothing to place it in a
        // different term, so excluding it would silently drop real classes
        // (e.g. weekly-grid Friday cells that expose no date link).
        if (!_hasTermMetadata(course) ||
            _courseMatchesTerm(
              course,
              termRange,
              normalizedTermName: normalizedTermName,
              selectedTermCode: selectedTermCode,
            ))
          course,
    ];
    if (matched.isEmpty) {
      return const [];
    }
    return _mergeCourseSlots(
      _coursesFromDecoded(matched.map((course) => course.toJson()).toList()),
    );
  }

  /// Places Gakujo's dated meetings on the official academic calendar before
  /// they are folded into weekly courses.
  ///
  /// - A meeting on a 授業振替日 is listed under that calendar date, so a
  ///   Monday class moved to Tuesday 10/13 arrives as a Tuesday meeting.
  ///   Read as a Tuesday course it adds a whole extra weekly series on the
  ///   wrong day; it belongs to the weekday whose timetable runs that date.
  /// - No regular class meets on a holiday or exam day, so a meeting listed
  ///   there (an exam or make-up class) must not become a weekly series at
  ///   that weekday and period; it stays a one-off.
  static List<GakujoCalendarCourse> applyClassDaySwaps(
    List<GakujoCalendarCourse> courses,
    Iterable<GakujoClassDaySwap> swaps, {
    Iterable<DateTime> noClassDates = const [],
  }) {
    final weekdayByDate = <DateTime, int>{
      for (final swap in swaps)
        if (swap.weekday != swap.date.weekday)
          _dateOnly(swap.date): swap.weekday,
    };
    final noClassDays = {
      for (final date in noClassDates) _dateOnly(date),
    }..removeAll(weekdayByDate.keys);
    if (weekdayByDate.isEmpty && noClassDays.isEmpty) {
      return courses;
    }
    return [
      for (final course in courses)
        if (course.recursWeekly &&
            course.sourceDate != null &&
            course.weeklySeriesEnd == null &&
            course.weeklyInterval == 1)
          _placeDatedMeeting(
            course,
            swapWeekday: weekdayByDate[_dateOnly(course.sourceDate!)],
            isNoClassDay: noClassDays.contains(_dateOnly(course.sourceDate!)),
          )
        else
          course,
    ];
  }

  /// Reads the timetable of Gakujo's 履修登録・登録状況照会 page, which lists
  /// every registered class of the semester with its classroom, including
  /// classes of a term whose month the schedule page is not showing.
  ///
  /// Each class is a `CallDetail(年度, 所属, 開講番号, 曜日, 時限)` link
  /// followed by "科目名&nbsp;教室&nbsp;単位". Classes listed only under
  /// 不許可となった科目 have no such link and are not read.
  static List<GakujoCalendarCourse> coursesFromRegistrationPage(String html) {
    final pattern = RegExp(
      r"CallDetail\('[0-9]{4}',\s*'[^']*',\s*'([^']+)',\s*'([1-7])',"
      r"\s*'([1-7])'\)[^>]*>[^<]*</a>\s*<br\s*/?>\s*([^<]*)",
    );
    String clean(String value) => value
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final courses = <GakujoCalendarCourse>[];
    for (final match in pattern.allMatches(html)) {
      final parts = match.group(4)!.split('&nbsp;').map(clean).toList();
      // ◆ marks a remote class; the schedule export omits it.
      final title = parts.first.replaceAll(RegExp(r'[◆◇]+$'), '').trim();
      if (title.isEmpty) {
        continue;
      }
      courses.add(
        GakujoCalendarCourse(
          title: title,
          weekday: int.parse(match.group(2)!),
          period: int.parse(match.group(3)!),
          // The last part is the credit count; an empty room is "　".
          location:
              parts.length >= 3 ? parts[1].replaceAll('　', ' ').trim() : '',
          courseCode: clean(match.group(1)!),
        ),
      );
    }
    return courses;
  }

  /// Reads every 休講・補講・教室変更 of the student's classes from
  /// [start] to [end], a week at a time, without leaving the current page.
  static String classChangesFetchScript({
    required DateTime start,
    required DateTime end,
  }) {
    String day(DateTime value) => '${value.year}'
        '${value.month.toString().padLeft(2, '0')}'
        '${value.day.toString().padLeft(2, '0')}';
    final startDay = day(start);
    final endDay = day(end);
    return gakujoCalendarClassChangesFetchJs({
      'startDay': startDay,
      'endDay': endDay,
    });
  }

  /// A failed fetch or an unreadable notice could leave a cancelled class
  /// on the calendar. Only a complete list (possibly empty) is usable.
  static List<GakujoClassChange> classChangesFromJson(String raw) {
    final decoded = jsonDecode(raw);
    final changes =
        decoded is Map && decoded['status'] == 'ok' ? decoded['changes'] : null;
    if (changes is! List) {
      throw const FormatException('Failed to read class changes');
    }
    final result = <GakujoClassChange>[];
    for (final row in changes) {
      final change = row is Map ? GakujoClassChange.fromJson(row) : null;
      if (change == null) {
        throw const FormatException('Invalid class change row');
      }
      result.add(change);
    }
    return result;
  }

  static bool matchesClassChange(
    GakujoCalendarCourse course,
    GakujoClassChange change,
  ) {
    final code = GakujoCalendarCourse._normalizeCourseCode(course.courseCode);
    final other = GakujoCalendarCourse._normalizeCourseCode(change.courseCode);
    if (code.isNotEmpty && other.isNotEmpty) return code == other;
    final key = gakujoCourseTitleKey(displayTitleForCourse(course));
    return key.isNotEmpty && key == gakujoCourseTitleKey(change.course);
  }

  /// Applies 休講・補講・教室変更 to courses: a cancelled meeting is
  /// left out, a make-up class is added once, and a room change moves that
  /// one meeting to the new room. [onMatched] reports the same decisions
  /// to the agenda, even when the last meeting is cancelled.
  static List<GakujoCalendarCourse> applyClassChanges(
    List<GakujoCalendarCourse> courses,
    Iterable<GakujoClassChange> changes, {
    GakujoCalendarTermRange? termRange,
    void Function(GakujoClassChange)? onMatched,
  }) {
    final excluded = <int, Set<DateTime>>{};
    final meetings = [...courses];
    final byPeriod = <int, List<int>>{};
    for (var i = 0; i < courses.length; i++) {
      (byPeriod[courses[i].period] ??= []).add(i);
    }
    final seen =
        <(GakujoClassChangeKind, DateTime, int, String, String, String)>{};
    final notices = <GakujoClassChange>[];
    final noticeCodes = <(DateTime, int, String), Set<String>>{};
    for (final change in changes) {
      final day = _dateOnly(change.date);
      final code = GakujoCalendarCourse._normalizeCourseCode(change.courseCode);
      final title = gakujoCourseTitleKey(change.course);
      if (seen.add((change.kind, day, change.period, code, title, change.room))) {
        notices.add(change);
        if (code.isNotEmpty) {
          (noticeCodes[(day, change.period, title)] ??= {}).add(code);
        }
      }
    }

    List<int> matchingMeetings(GakujoClassChange change) {
      final day = _dateOnly(change.date);
      final weekday = timetableWeekdayFor(
        day,
        termRange?.classDaySwaps ?? const [],
      );
      final exact = <int>[];
      final byTitle = <int>[];
      final title = gakujoCourseTitleKey(change.course);
      for (final i in byPeriod[change.period] ?? const <int>[]) {
        final course = meetings[i];
        if (course.recursWeekly) {
          if (!inWeeklySeries(course, day) ||
              (termRange != null &&
                  (course.weekday != weekday ||
                      termRange.noClassDates.contains(day)))) {
            continue;
          }
        } else if (course.sourceDate == null ||
            _dateOnly(course.sourceDate!) != day) {
          continue;
        }
        if (course.excludedDates.any((d) => _dateOnly(d) == day) ||
            (excluded[i]?.contains(day) ?? false)) {
          continue;
        }
        if (course.courseCode.trim().isNotEmpty &&
            change.courseCode.trim().isNotEmpty &&
            matchesClassChange(course, change)) {
          exact.add(i);
        } else if (title.isNotEmpty &&
            gakujoCourseTitleKey(displayTitleForCourse(course)) == title) {
          byTitle.add(i);
        }
      }
      if (exact.isNotEmpty) return exact;
      // Without a timetable retain legacy swap-day exclusions, but prefer
      // the actual weekday when several weekly courses share a title.
      if (termRange == null &&
          byTitle.any((i) =>
              meetings[i].recursWeekly && meetings[i].weekday == weekday)) {
        byTitle.removeWhere((i) =>
            meetings[i].recursWeekly && meetings[i].weekday != weekday);
      }
      final codes = noticeCodes[(day, change.period, title)];
      if (byTitle.isEmpty || (codes != null && codes.length > 1)) {
        return const [];
      }
      // A swap may be listed both as a weekly class and as a dated
      // meeting. Exclude both observations only for the same room and title.
      final first = meetings[byTitle.first];
      if (!matchesClassChange(first, change)) return const [];
      if (byTitle.length == 1) return byTitle;
      final last = meetings[byTitle.last];
      if (byTitle.length == 2 &&
          first.recursWeekly != last.recursWeekly &&
          first.courseCode == last.courseCode &&
          displayTitleForCourse(first) == displayTitleForCourse(last) &&
          displayLocationForCourse(first) == displayLocationForCourse(last)) {
        return byTitle;
      }
      return const [];
    }

    final matched = <GakujoClassChange>{};
    for (final change in notices) {
      if (change.kind == GakujoClassChangeKind.cancelled) continue;
      final matches = matchingMeetings(change);
      if (onMatched != null &&
          (matches.isNotEmpty ||
              courses.any((c) => matchesClassChange(c, change)))) {
        matched.add(change);
      }
      if (change.kind == GakujoClassChangeKind.roomChange) {
        for (final index in matches) {
          (excluded[index] ??= {}).add(_dateOnly(change.date));
        }
      }
      final base = matches.isEmpty ? null : meetings[matches.first];
      final room = change.room.isNotEmpty
          ? change.room
          : base == null
              ? ''
              : displayLocationForCourse(base);
      (byPeriod[change.period] ??= []).add(meetings.length);
      meetings.add(
        (base ??
                GakujoCalendarCourse(
                  title: change.course,
                  weekday: change.date.weekday,
                  period: change.period,
                ))
            .copyWith(
          courseCode: change.courseCode.isNotEmpty ? change.courseCode : null,
          weekday: change.date.weekday,
          period: change.period,
          location: room,
          officialLocation: room,
          sourceDate: change.date,
          recursWeekly: false,
          excludedDates: const [],
        ),
      );
    }
    // Resolve against the same snapshot after room changes. Cancelling
    // one class must not make an ambiguous second notice appear unique.
    final cancellations = {
      for (final change in notices)
        if (change.kind == GakujoClassChangeKind.cancelled)
          change: matchingMeetings(change),
    };
    for (final MapEntry(key: change, value: indices) in cancellations.entries) {
      if (indices.isEmpty) continue;
      matched.add(change);
      for (final index in indices) {
        (excluded[index] ??= {}).add(_dateOnly(change.date));
      }
    }
    if (onMatched != null) notices.where(matched.contains).forEach(onMatched);
    return [
      for (final (i, course) in meetings.indexed)
        if (i < courses.length || !excluded.containsKey(i))
          if (excluded[i] case final dates?)
            course.copyWith(excludedDates: [...course.excludedDates, ...dates])
          else
            course,
    ];
  }

  /// Fetches the 履修登録・登録状況照会 page of both semesters without leaving
  /// the current page. It opens on the current semester and links the other
  /// one as `_eventId=search&gakkiKbnCode=N`.
  static String registrationPageFetchScript() {
    return gakujoCalendarRegistrationPageFetchJs;
  }

  /// Gakujo's schedule export has no classrooms. Registration includes
  /// both semesters, so never infer the requested term from a manual range.
  static List<GakujoCalendarCourse> withPageLocations(
    List<GakujoCalendarCourse> courses,
    List<GakujoCalendarCourse> pageCourses, {
    String? termName,
    GakujoCalendarTermRange? termRange,
  }) {
    if (pageCourses.isEmpty) return courses;
    String title(GakujoCalendarCourse course) =>
        gakujoCourseTitleKey(displayTitleForCourse(course));
    String code(GakujoCalendarCourse course) =>
        GakujoCalendarCourse._normalizeCourseCode(course.courseCode);
    final term = termCodeFromTermName(termName ?? '');
    final official = term != null && termName == '第$termターム';
    final year = official && termRange != null
        ? GakujoAcademicCalendar.academicYearFor(termRange.start)
            .toString()
            .substring(2)
        : null;
    final byCodeSlot = <(String, int, int), List<GakujoCalendarCourse>>{};
    final byPeriod = <(String, int), List<GakujoCalendarCourse>>{};
    for (final course in pageCourses) {
      final courseCode = code(course);
      if (official) {
        final digit = termCodeFromCourseCode(courseCode);
        final hints = _selectedTermCodesFromHint(course.termHint);
        if ((digit != null && digit != 0 && digit != term) ||
            (hints.isNotEmpty && !hints.contains(term))) {
          continue;
        }
        if (termRange != null) {
          final date = course.sourceDate;
          if ((digit != null && year != null && !courseCode.startsWith(year)) ||
              (date != null &&
                  (date.isBefore(termRange.start) ||
                      date.isAfter(termRange.end)))) {
            continue;
          }
        }
      }
      if (courseCode.isNotEmpty && displayLocationForCourse(course).isNotEmpty) {
        final slot = (courseCode, course.weekday, course.period);
        (byCodeSlot[slot] ??= []).add(course);
      }
      final key = title(course);
      if (key.isNotEmpty) (byPeriod[(key, course.period)] ??= []).add(course);
    }

    String? uniqueRoom(Iterable<GakujoCalendarCourse> candidates) {
      final codes = <String>{};
      final rooms = <String>{};
      for (final candidate in candidates) {
        final courseCode = code(candidate);
        if (courseCode.isNotEmpty) codes.add(courseCode);
        final room = displayLocationForCourse(candidate);
        if (room.isNotEmpty) rooms.add(room);
      }
      return codes.length > 1 ? null : rooms.singleOrNull;
    }

    String? locationFor(GakujoCalendarCourse course) {
      final courseCode = code(course);
      final exact = byCodeSlot[(courseCode, course.weekday, course.period)];
      if (exact != null) return uniqueRoom(exact);
      final candidates = byPeriod[(title(course), course.period)];
      if (candidates == null) return null;
      final compatible = candidates.where((candidate) {
        final other = code(candidate);
        return courseCode.isEmpty || other.isEmpty || other == courseCode;
      });
      final sameDay = compatible.where((c) => c.weekday == course.weekday);
      // A different weekday can be a swap. Do not use it to break a tie.
      final hasRoom = sameDay.any((c) => displayLocationForCourse(c).isNotEmpty);
      return uniqueRoom(hasRoom ? sameDay : compatible);
    }

    return [
      for (final course in courses)
        if (displayLocationForCourse(course).isEmpty)
          switch (locationFor(course)) {
            final location? => course.copyWith(location: location),
            null => course,
          }
        else
          course,
    ];
  }

  static GakujoCalendarCourse _placeDatedMeeting(
    GakujoCalendarCourse course, {
    required int? swapWeekday,
    required bool isNoClassDay,
  }) {
    if (swapWeekday != null && swapWeekday != course.weekday) {
      return course.copyWith(weekday: swapWeekday);
    }
    if (isNoClassDay) {
      return course.copyWith(recursWeekly: false);
    }
    return course;
  }

  static int? termCodeFromTermName(String termName) {
    final normalized = _normalizeTermHint(termName);
    final match = RegExp(r'第([1-4])ターム').firstMatch(normalized);
    if (match == null) {
      return null;
    }
    return int.tryParse(match.group(1) ?? '');
  }

  static int? termCodeFromCourseCode(String courseCode) {
    final normalized = GakujoCalendarCourse._normalizeCourseCode(courseCode);
    final match = RegExp(r'\b([0-9]{2})([0-4])([A-Z][A-Z0-9]{3,})\b')
        .firstMatch(normalized);
    if (match == null) {
      return null;
    }
    return int.tryParse(match.group(2) ?? '');
  }

  static String courseCodeFromText(String value) {
    final normalized = GakujoCalendarCourse._normalizeCourseCode(value);
    final match = RegExp(
            r'(?:^|[^A-Z0-9])([0-9]{2}[0-4][A-Z][A-Z0-9]{3,})(?=$|[^A-Z0-9])')
        .firstMatch(normalized);
    return match?.group(1) ?? '';
  }

  static bool hasAmbiguousTermCode(GakujoCalendarCourse course) {
    return termCodeFromCourseCode(course.courseCode) == 0;
  }

  static String courseIdentityKey(GakujoCalendarCourse course) {
    return [
      course.courseCode.trim(),
      displayTitleForCourse(course).trim(),
      course.weekday,
      course.period,
      displayLocationForCourse(course).trim(),
      course.recursWeekly ? 'weekly' : 'once',
      if (!course.recursWeekly && course.sourceDate != null)
        GakujoCalendarCourse._dateOnly(course.sourceDate!),
    ].join('\u{1f}');
  }

  static List<GakujoCalendarCourse> coursesFromOfficialScheduleExportText(
    String raw,
  ) {
    var text = raw;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<dynamic, dynamic>) {
        text = decoded['text']?.toString() ?? '';
      }
    } on FormatException {
      // Treat raw as the exported text.
    }
    if (!text.contains('BEGIN:VCALENDAR') || !text.contains('BEGIN:VEVENT')) {
      return const [];
    }

    final events = _icalendarEvents(text);
    final hasExplicitRecurrenceMaster = events.any(
      (event) =>
          event.first('RECURRENCE-ID').trim().isEmpty &&
          event.first('STATUS').trim().toUpperCase() != 'CANCELLED' &&
          event.all('RRULE').isNotEmpty,
    );
    final mastersByUid = <String, _IcalendarEvent>{};
    for (final event in events) {
      if (event.first('RECURRENCE-ID').trim().isNotEmpty) {
        continue;
      }
      final uid = event.first('UID').trim();
      if (uid.isNotEmpty) {
        mastersByUid.putIfAbsent(uid, () => event);
      }
    }

    final excludedDatesByMaster = <_IcalendarEvent, List<DateTime>>{
      for (final event in events)
        if (event.first('RECURRENCE-ID').trim().isEmpty)
          event: _dateTimesFromIcalendarValues(event.all('EXDATE')).toList(),
    };
    for (final event in events) {
      final recurrenceId = event.first('RECURRENCE-ID').trim();
      if (recurrenceId.isEmpty) {
        continue;
      }
      final uid = event.first('UID').trim();
      final master = uid.isEmpty ? null : mastersByUid[uid];
      if (master != null) {
        final excludedDates = excludedDatesByMaster.putIfAbsent(
          master,
          () => <DateTime>[],
        );
        excludedDates.addAll(_dateTimesFromIcalendarValues([recurrenceId]));
      }
    }

    final datedCourses = <GakujoCalendarCourse>[];
    final explicitlyWeekly = <GakujoCalendarCourse>{};
    for (final event in events) {
      final recurrenceId = event.first('RECURRENCE-ID').trim();
      final isException = recurrenceId.isNotEmpty;
      final uid = event.first('UID').trim();
      final master = isException && uid.isNotEmpty ? mastersByUid[uid] : null;
      if (event.first('STATUS').trim().toUpperCase() == 'CANCELLED') {
        continue;
      }
      final course = _courseFromIcalendarEvent(
        event,
        inherited: master,
        recursWeekly: !isException &&
            (!hasExplicitRecurrenceMaster || event.all('RRULE').isNotEmpty),
        excludedDates:
            isException ? const [] : excludedDatesByMaster[event] ?? const [],
      );
      if (course != null) {
        datedCourses.add(course);
        if (!isException && _isWeeklyRule(event.first('RRULE'))) {
          explicitlyWeekly.add(course);
        }
      }
    }
    String slot(GakujoCalendarCourse course) => [
          course.courseCode.isEmpty
              ? displayTitleForCourse(course)
              : course.courseCode,
          course.weekday,
          course.period,
        ].join('|');
    final weeksBySlot = <String, Set<DateTime>>{};
    for (final course in datedCourses.where((course) => course.recursWeekly)) {
      final date = course.sourceDate!;
      weeksBySlot.putIfAbsent(slot(course), () => {}).add(
            DateTime.utc(date.year, date.month, date.day - date.weekday + 1),
          );
    }
    // A single dated meeting can be a make-up class, even on an ordinary day.
    // Infer a weekly series only from observations in different weeks.
    return _coursesFromDecoded([
      for (final course in datedCourses)
        course
            .copyWith(
              recursWeekly: course.recursWeekly &&
                  (explicitlyWeekly.contains(course) ||
                      (weeksBySlot[slot(course)]?.length ?? 0) >= 2),
            )
            .toJson(),
    ]);
  }

  static GakujoCalendarCourse? _courseFromIcalendarEvent(
    _IcalendarEvent event, {
    required bool recursWeekly,
    _IcalendarEvent? inherited,
    List<DateTime> excludedDates = const [],
  }) {
    String inheritedValue(String name) {
      final own = event.first(name);
      return own.trim().isNotEmpty ? own : inherited?.first(name) ?? '';
    }

    var title = _unescapeIcalendarText(inheritedValue('SUMMARY'));
    final location = _unescapeIcalendarText(inheritedValue('LOCATION'));
    final description = _unescapeIcalendarText(
      inheritedValue('DESCRIPTION'),
    );
    final rawStart = event.first('DTSTART').trim();
    var start = _dateTimeFromIcalendarValue(rawStart);
    var period = start == null ? 0 : _periodFromStartTime(start);
    // Gakujo's schedule export writes each class as an all-day event titled
    // "1限：科目名", so the period comes from the title instead of the time.
    final allDayMatch =
        RegExp(r'^([0-9]{4})([0-9]{2})([0-9]{2})$').firstMatch(rawStart);
    final periodTitleMatch =
        RegExp(r'^\s*([1-7])\s*限\s*[:：]\s*(.+)$').firstMatch(title);
    if (start == null && allDayMatch != null && periodTitleMatch != null) {
      start = _validatedLocalDate(
        int.parse(allDayMatch.group(1)!),
        int.parse(allDayMatch.group(2)!),
        int.parse(allDayMatch.group(3)!),
      );
      period = int.parse(periodTitleMatch.group(1)!);
      title = periodTitleMatch.group(2)!.trim();
    }
    if (start == null || period == 0) {
      return null;
    }
    final rule = event.first('RRULE');
    final interval = recursWeekly && _isWeeklyRule(rule)
        ? _parseWeeklyInterval(
            RegExp(r'(?:^|;)INTERVAL=([0-9]+)(?:;|$)')
                .firstMatch(rule.trim().toUpperCase())
                ?.group(1),
          )
        : 1;
    return GakujoCalendarCourse(
      title: title,
      weekday: start.weekday,
      period: period,
      location: location,
      officialTitle: title,
      officialLocation: location,
      officialDescription: description,
      sourceDate: DateTime(start.year, start.month, start.day),
      recursWeekly: recursWeekly,
      weeklyInterval: interval,
      weeklySeriesEnd: recursWeekly
          ? _weeklySeriesEnd(rule, start, interval)
          : null,
      excludedDates: _normalizedDateList(excludedDates),
      courseCode: courseCodeFromText('$title $location $description'),
    );
  }

  static bool _isWeeklyRule(String rule) =>
      rule.trim().toUpperCase().split(';').contains('FREQ=WEEKLY');

  static DateTime? _weeklySeriesEnd(String rule, DateTime start, int interval) {
    if (!_isWeeklyRule(rule)) {
      return null;
    }
    for (final part in rule.trim().toUpperCase().split(';')) {
      if (part.startsWith('COUNT=')) {
        final count = int.tryParse(part.substring('COUNT='.length));
        if (count != null && count > 0) {
          final date = DateTime.utc(start.year, start.month, start.day);
          final lastIcsDate = DateTime.utc(9999, 12, 31);
          final maxWeeks = lastIcsDate.difference(date).inDays ~/ 7;
          final weeks = count - 1;
          return weeks > maxWeeks ~/ interval
              ? _dateOnly(lastIcsDate)
              : DateTime(
                  start.year,
                  start.month,
                  start.day + weeks * interval * 7,
                );
        }
      }
      if (part.startsWith('UNTIL=')) {
        final value = part.substring('UNTIL='.length);
        final until = _dateTimeFromIcalendarValue(value);
        if (until == null) {
          return _dateTimesFromIcalendarValues([value]).firstOrNull;
        }
        final occurrence = until.copyWith(
          hour: start.hour,
          minute: start.minute,
          second: start.second,
        );
        return DateTime(
          until.year,
          until.month,
          until.day - (occurrence.isAfter(until) ? 1 : 0),
        );
      }
    }
    return null;
  }

  static GakujoCalendarExtraction extractionFromJson(
    String raw, {
    DateTime? referenceDate,
    String targetTermName = '',
  }) {
    final decoded = jsonDecode(raw);
    Object? rawCourses = decoded;
    String termRangeText = '';
    if (decoded is Map<dynamic, dynamic>) {
      rawCourses = decoded['courses'];
      termRangeText = [
        decoded['termRangeText']?.toString() ?? '',
        decoded['pageText']?.toString() ?? '',
      ].where((text) => text.trim().isNotEmpty).join('\n');
    }
    final courses = _coursesFromDecoded(rawCourses);
    return GakujoCalendarExtraction(
      courses: courses,
      termRange: termRangeFromText(
        termRangeText,
        referenceDate: referenceDate,
        targetTermName: targetTermName,
      ),
    );
  }

  static List<GakujoCalendarCourse> _coursesFromDecoded(Object? decoded) {
    if (decoded is! List<dynamic>) {
      return const [];
    }
    final seen = <String, int>{};
    final courses = <GakujoCalendarCourse>[];
    for (final item in decoded.whereType<Map<dynamic, dynamic>>()) {
      final course = GakujoCalendarCourse.fromJson(item);
      if (!_isUsefulCourse(course)) {
        continue;
      }
      final key = [
        course.title.trim(),
        course.weekday,
        course.period,
        course.location.trim(),
        course.sourceDate == null
            ? ''
            : GakujoCalendarCourse._dateOnly(course.sourceDate!),
        course.recursWeekly,
        course.termHint.trim(),
        course.courseCode.trim(),
      ].join('\u{1f}');
      final existingIndex = seen[key];
      if (existingIndex == null) {
        seen[key] = courses.length;
        courses.add(course);
      } else {
        courses[existingIndex] = _mergeCourse(courses[existingIndex], course);
      }
    }
    final mergedCourses = _mergeOfficialSameSlotCourses(courses);
    mergedCourses.sort((a, b) {
      final weekday = a.weekday.compareTo(b.weekday);
      if (weekday != 0) {
        return weekday;
      }
      final period = a.period.compareTo(b.period);
      if (period != 0) {
        return period;
      }
      return a.title.compareTo(b.title);
    });
    return mergedCourses;
  }

  static bool _hasTermMetadata(GakujoCalendarCourse course) {
    return course.courseCode.trim().isNotEmpty ||
        course.sourceDate != null ||
        course.termHint.trim().isNotEmpty;
  }

  static List<GakujoCalendarCourse> _mergeCourseSlots(
    List<GakujoCalendarCourse> courses,
  ) {
    final seen = <(String, String), int>{};
    final merged = <GakujoCalendarCourse>[];
    for (final course in courses) {
      final key = [
        course.title.trim(),
        course.weekday,
        course.period,
        course.courseCode.trim(),
        course.recursWeekly ? 'weekly' : 'once',
        if (!course.recursWeekly && course.sourceDate != null)
          GakujoCalendarCourse._dateOnly(course.sourceDate!),
      ].join('\u{1f}');
      // Preserve simultaneous, uncoded classes in distinct rooms until
      // notices can check uniqueness. A missing room can still be filled.
      var slot = (key, '');
      final first = seen[slot];
      if (first != null && course.courseCode.trim().isEmpty) {
        final previous = merged[first];
        final room = displayLocationForCourse(course);
        final priorRoom = displayLocationForCourse(previous);
        if (previous.sourceDate == course.sourceDate &&
            room.isNotEmpty &&
            priorRoom.isNotEmpty &&
            priorRoom != room) {
          slot = (key, room);
        }
      }
      final index = seen[slot];
      if (index == null) {
        seen[slot] = merged.length;
        merged.add(course);
      } else {
        merged[index] = _mergeCourse(merged[index], course);
      }
    }
    return merged;
  }

  static String _termHintFromText(String value) {
    final match = RegExp(r'第\s*([1-4１-４])\s*ターム').firstMatch(value);
    return match?.group(0)?.replaceAll(RegExp(r'\s+'), '') ?? '';
  }

  static String _termHintFromCourseCode(String courseCode) {
    final termCode = termCodeFromCourseCode(courseCode);
    if (termCode == null || termCode < 1 || termCode > 4) {
      return '';
    }
    return '第$termCodeターム';
  }

  static bool _courseMatchesTerm(
    GakujoCalendarCourse course,
    GakujoCalendarTermRange termRange, {
    required String normalizedTermName,
    required int? selectedTermCode,
  }) {
    final codeTerm = termCodeFromCourseCode(course.courseCode);
    if (codeTerm != null) {
      if (codeTerm >= 1 && codeTerm <= 4) {
        if (selectedTermCode != null) {
          return selectedTermCode == codeTerm;
        }
      }
      if (codeTerm == 0) {
        if (selectedTermCode != null) {
          return _selectedTermCodesFromHint(course.termHint).contains(
            selectedTermCode,
          );
        }
      }
    }
    final sourceDate = course.sourceDate;
    final seriesEnd = course.recursWeekly ? course.weeklySeriesEnd : null;
    if (sourceDate != null &&
        (seriesEnd != null ||
            (course.recursWeekly && course.weeklyInterval > 1))) {
      return (seriesEnd == null ||
              !_dateOnly(seriesEnd).isBefore(_dateOnly(termRange.start))) &&
          !_dateOnly(sourceDate).isAfter(_dateOnly(termRange.end));
    }
    if (sourceDate != null &&
        !_dateOnly(sourceDate).isBefore(_dateOnly(termRange.start)) &&
        !_dateOnly(sourceDate).isAfter(_dateOnly(termRange.end))) {
      return true;
    }
    if (normalizedTermName.isEmpty) {
      return sourceDate == null && course.recursWeekly;
    }
    final hint = _normalizeTermHint(course.termHint);
    return hint.isNotEmpty && hint.contains(normalizedTermName);
  }

  static Set<int> _selectedTermCodesFromHint(String value) {
    final normalized = _normalizeTermHint(value);
    final terms = <int>{};
    for (final match in RegExp(r'第([1-4])ターム').allMatches(normalized)) {
      final term = int.tryParse(match.group(1) ?? '');
      if (term != null) {
        terms.add(term);
      }
    }
    return terms;
  }

  static String _normalizeTermHint(String value) {
    return value
        .replaceAll('１', '1')
        .replaceAll('２', '2')
        .replaceAll('３', '3')
        .replaceAll('４', '4')
        .replaceAll(RegExp(r'\s+'), '')
        .toLowerCase();
  }

  static DateTime _dateOnly(DateTime value) {
    return DateTime(value.year, value.month, value.day);
  }

  static int _calendarDaysBetween(DateTime start, DateTime end) => DateTime.utc(
    end.year,
    end.month,
    end.day,
  ).difference(DateTime.utc(start.year, start.month, start.day)).inDays;

  static List<_IcalendarEvent> _icalendarEvents(String text) {
    final lines = _unfoldIcalendarLines(text);
    final events = <_IcalendarEvent>[];
    Map<String, List<String>>? current;
    var nestedDepth = 0;
    for (final line in lines) {
      if (current == null) {
        if (line == 'BEGIN:VEVENT') {
          current = <String, List<String>>{};
          nestedDepth = 0;
        }
        continue;
      }
      if (line.startsWith('BEGIN:')) {
        nestedDepth++;
        continue;
      }
      if (line.startsWith('END:') && nestedDepth > 0) {
        nestedDepth--;
        continue;
      }
      if (line == 'END:VEVENT') {
        events.add(_IcalendarEvent(current));
        current = null;
        continue;
      }
      if (nestedDepth > 0) {
        continue;
      }
      var separator = -1;
      var quoted = false;
      for (var index = 0; index < line.length; index++) {
        if (line[index] == '"') quoted = !quoted;
        if (line[index] == ':' && !quoted) {
          separator = index;
          break;
        }
      }
      if (separator <= 0) {
        continue;
      }
      final name = line.substring(0, separator).split(';').first.toUpperCase();
      final value = line.substring(separator + 1);
      current.putIfAbsent(name, () => <String>[]).add(value);
    }
    return events;
  }

  static List<String> _unfoldIcalendarLines(String text) {
    final normalized = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final lines = <String>[];
    for (final rawLine in normalized.split('\n')) {
      if ((rawLine.startsWith(' ') || rawLine.startsWith('\t')) &&
          lines.isNotEmpty) {
        lines[lines.length - 1] += rawLine.substring(1);
      } else {
        lines.add(rawLine);
      }
    }
    return lines;
  }

  static String _unescapeIcalendarText(String value) {
    return value.replaceAllMapped(RegExp(r'\\([\\nN,;])'), (match) {
      final escaped = match.group(1)!;
      return escaped == 'n' || escaped == 'N' ? '\n' : escaped;
    }).trim();
  }

  static DateTime? _dateTimeFromIcalendarValue(String value) {
    final match = RegExp(
      r'^([0-9]{4})([0-9]{2})([0-9]{2})T?([0-9]{2})([0-9]{2})([0-9]{2})?(Z)?$',
    ).firstMatch(value.trim());
    if (match == null) {
      return null;
    }
    final year = int.parse(match.group(1)!);
    final month = int.parse(match.group(2)!);
    final day = int.parse(match.group(3)!);
    final hour = int.parse(match.group(4)!);
    final minute = int.parse(match.group(5)!);
    final second = int.tryParse(match.group(6) ?? '') ?? 0;
    if (!_hasExactDateTimeParts(year, month, day, hour, minute, second)) {
      return null;
    }
    if (match.group(7) == 'Z') {
      return DateTime.utc(year, month, day, hour, minute, second)
          .add(const Duration(hours: 9));
    }
    return DateTime(year, month, day, hour, minute, second);
  }

  static Iterable<DateTime> _dateTimesFromIcalendarValues(
    Iterable<String> values,
  ) sync* {
    for (final lineValue in values) {
      for (final rawValue in lineValue.split(',')) {
        final value = rawValue.trim();
        final dateTime = _dateTimeFromIcalendarValue(value);
        if (dateTime != null) {
          yield dateTime;
          continue;
        }
        final dateMatch =
            RegExp(r'^(20[0-9]{2})([0-9]{2})([0-9]{2})$').firstMatch(value);
        if (dateMatch == null) {
          continue;
        }
        final date = _validatedLocalDate(
          int.parse(dateMatch.group(1)!),
          int.parse(dateMatch.group(2)!),
          int.parse(dateMatch.group(3)!),
        );
        if (date != null) {
          yield date;
        }
      }
    }
  }

  static int _periodFromStartTime(DateTime start) {
    for (final entry in periodTimes.entries) {
      final time = entry.value;
      if (time.startHour == start.hour && time.startMinute == start.minute) {
        return entry.key;
      }
    }
    return 0;
  }

  static GakujoCalendarCourse _mergeCourse(
    GakujoCalendarCourse existing,
    GakujoCalendarCourse incoming,
  ) {
    String choose(String current, String next) {
      return current.trim().isNotEmpty ? current : next;
    }

    final existingHasSeries =
        existing.weeklySeriesEnd != null || existing.weeklyInterval > 1;
    final incomingHasSeries =
        incoming.weeklySeriesEnd != null || incoming.weeklyInterval > 1;
    final series = existingHasSeries ? existing : incoming;
    return existing.copyWith(
      location: choose(existing.location, incoming.location),
      teacher: choose(existing.teacher, incoming.teacher),
      officialTitle: choose(existing.officialTitle, incoming.officialTitle),
      officialLocation: choose(
        existing.officialLocation,
        incoming.officialLocation,
      ),
      officialDescription: choose(
        existing.officialDescription,
        incoming.officialDescription,
      ),
      sourceDate: !existingHasSeries && incomingHasSeries
          ? incoming.sourceDate
          : existing.sourceDate ?? incoming.sourceDate,
      recursWeekly: existing.recursWeekly && incoming.recursWeekly,
      weeklyInterval: series.weeklyInterval,
      weeklySeriesEnd: series.weeklySeriesEnd,
      excludedDates: _normalizedDateList([
        ...existing.excludedDates,
        ...incoming.excludedDates,
      ]),
      termHint: choose(existing.termHint, incoming.termHint),
      courseCode: choose(existing.courseCode, incoming.courseCode),
    );
  }

  static List<GakujoCalendarCourse> _mergeOfficialSameSlotCourses(
    List<GakujoCalendarCourse> courses,
  ) {
    if (courses.length < 2) {
      return courses;
    }

    final merged = List<GakujoCalendarCourse>.of(courses);
    final removeIndexes = <int>{};
    for (var officialIndex = 0;
        officialIndex < merged.length;
        officialIndex++) {
      if (removeIndexes.contains(officialIndex)) {
        continue;
      }
      final officialCourse = merged[officialIndex];
      if (!_hasOfficialCalendarData(officialCourse)) {
        continue;
      }

      final sameSlotBaseIndexes = <int>[];
      for (var baseIndex = 0; baseIndex < merged.length; baseIndex++) {
        if (baseIndex == officialIndex || removeIndexes.contains(baseIndex)) {
          continue;
        }
        final baseCourse = merged[baseIndex];
        if (_hasOfficialCalendarData(baseCourse) ||
            baseCourse.weekday != officialCourse.weekday ||
            baseCourse.period != officialCourse.period ||
            !_canMergePotentialSameTerm(baseCourse, officialCourse)) {
          continue;
        }
        sameSlotBaseIndexes.add(baseIndex);
      }
      if (sameSlotBaseIndexes.isEmpty) {
        continue;
      }

      final officialTitle = displayTitleForCourse(officialCourse);
      final titleMatches = sameSlotBaseIndexes
          .where(
            (index) => _titleLooksSame(
              merged[index].title,
              officialTitle,
            ),
          )
          .toList();
      final int? targetIndex;
      if (titleMatches.length == 1) {
        targetIndex = titleMatches.single;
      } else if (sameSlotBaseIndexes.length == 1 &&
          _canMergeSingleSameSlotFallback(
            merged[sameSlotBaseIndexes.single],
            officialCourse,
          )) {
        targetIndex = sameSlotBaseIndexes.single;
      } else {
        targetIndex = null;
      }
      if (targetIndex == null) {
        continue;
      }

      merged[targetIndex] = _mergeCourse(merged[targetIndex], officialCourse);
      removeIndexes.add(officialIndex);
    }

    if (removeIndexes.isEmpty) {
      return merged;
    }
    return [
      for (var index = 0; index < merged.length; index++)
        if (!removeIndexes.contains(index)) merged[index],
    ];
  }

  static bool _hasOfficialCalendarData(GakujoCalendarCourse course) {
    return course.officialTitle.trim().isNotEmpty ||
        course.officialLocation.trim().isNotEmpty ||
        course.officialDescription.trim().isNotEmpty;
  }

  static bool _canMergePotentialSameTerm(
    GakujoCalendarCourse left,
    GakujoCalendarCourse right,
  ) {
    if (left.recursWeekly != right.recursWeekly) {
      return false;
    }
    if (!left.recursWeekly &&
        (left.sourceDate == null ||
            right.sourceDate == null ||
            !_dateOnly(left.sourceDate!).isAtSameMomentAs(
              _dateOnly(right.sourceDate!),
            ))) {
      return false;
    }
    final leftCourseCode = courseCodeFromText(left.courseCode);
    final rightCourseCode = courseCodeFromText(right.courseCode);
    if (leftCourseCode.isNotEmpty &&
        rightCourseCode.isNotEmpty &&
        leftCourseCode != rightCourseCode) {
      return false;
    }
    final leftCode = termCodeFromCourseCode(left.courseCode);
    final rightCode = termCodeFromCourseCode(right.courseCode);
    if (leftCode != null &&
        rightCode != null &&
        leftCode >= 1 &&
        rightCode >= 1 &&
        leftCode <= 4 &&
        rightCode <= 4 &&
        leftCode != rightCode) {
      return false;
    }
    final leftHintTerms = _selectedTermCodesFromHint(left.termHint);
    final rightHintTerms = _selectedTermCodesFromHint(right.termHint);
    if (leftCode != null &&
        leftCode >= 1 &&
        leftCode <= 4 &&
        rightHintTerms.isNotEmpty &&
        !rightHintTerms.contains(leftCode)) {
      return false;
    }
    if (leftCode != null &&
        leftCode >= 1 &&
        leftCode <= 4 &&
        rightCode == null &&
        rightHintTerms.isEmpty) {
      return false;
    }
    if (rightCode != null &&
        rightCode >= 1 &&
        rightCode <= 4 &&
        leftHintTerms.isNotEmpty &&
        !leftHintTerms.contains(rightCode)) {
      return false;
    }
    if (rightCode != null &&
        rightCode >= 1 &&
        rightCode <= 4 &&
        leftCode == null &&
        leftHintTerms.isEmpty) {
      return false;
    }
    final leftDate = left.sourceDate;
    final rightDate = right.sourceDate;
    if (leftDate != null &&
        rightDate != null &&
        !_dateOnly(leftDate).isAtSameMomentAs(_dateOnly(rightDate))) {
      return false;
    }
    return true;
  }

  static bool _canMergeSingleSameSlotFallback(
    GakujoCalendarCourse baseCourse,
    GakujoCalendarCourse officialCourse,
  ) {
    final baseCode = courseCodeFromText(baseCourse.courseCode);
    final officialCode = courseCodeFromText(officialCourse.courseCode);
    return baseCode.isNotEmpty && baseCode == officialCode;
  }

  static bool _titleLooksSame(String a, String b) {
    final left = _normalizedTitleForMatch(a);
    final right = _normalizedTitleForMatch(b);
    return left.isNotEmpty &&
        right.isNotEmpty &&
        (left == right || left.contains(right) || right.contains(left));
  }

  static String _normalizedTitleForMatch(String value) {
    return value.replaceAll(RegExp(r'\s+'), '').toLowerCase();
  }

  static GakujoCalendarCourse? _courseFromOfficialGoogleCalendarUrl(
    String rawUrl,
  ) {
    final normalized =
        rawUrl.replaceAll('&amp;', '&').replaceAll(r'\u0026', '&').trim();
    final uri = Uri.tryParse(normalized);
    if (uri == null) {
      return null;
    }

    final host = uri.host.toLowerCase();
    final path = uri.path.toLowerCase();
    if (uri.scheme.toLowerCase() != 'https' ||
        uri.userInfo.isNotEmpty ||
        (uri.hasPort && uri.port != 443) ||
        host != 'calendar.google.com' ||
        !path.contains('/calendar')) {
      return null;
    }

    String firstQueryValue(String name) {
      final values = uri.queryParametersAll[name] ?? const <String>[];
      for (final value in values) {
        final trimmed = value.trim();
        if (trimmed.isNotEmpty) {
          return trimmed;
        }
      }
      return '';
    }

    final title = firstQueryValue('text').isNotEmpty
        ? firstQueryValue('text')
        : firstQueryValue('title');
    final location = firstQueryValue('location');
    final details = firstQueryValue('details');
    final courseCode = courseCodeFromText('$title $location $details');
    final dates = firstQueryValue('dates');
    final start = _googleCalendarStartDate(dates.split('/').first);
    if (title.isEmpty || start == null) {
      return null;
    }
    final weekday = start.weekday;
    final period = _periodFromClock(start.hour, start.minute);
    if (period == 0) {
      return null;
    }

    return GakujoCalendarCourse(
      title: title,
      weekday: weekday,
      period: period,
      location: location,
      officialTitle: title,
      officialLocation: location,
      officialDescription: details,
      sourceDate: DateTime(start.year, start.month, start.day),
      termHint: _termHintFromCourseCode(courseCode).isNotEmpty
          ? _termHintFromCourseCode(courseCode)
          : _termHintFromText('$title $details'),
      courseCode: courseCode,
    );
  }

  static DateTime? _googleCalendarStartDate(String rawStart) {
    final match = RegExp(
      r'^(\d{4})(\d{2})(\d{2})(?:T?(\d{2})(\d{2})(\d{2})?)?(Z)?$',
    ).firstMatch(rawStart.trim());
    if (match == null) {
      return null;
    }
    final year = int.tryParse(match.group(1) ?? '');
    final month = int.tryParse(match.group(2) ?? '');
    final day = int.tryParse(match.group(3) ?? '');
    final hour = int.tryParse(match.group(4) ?? '0');
    final minute = int.tryParse(match.group(5) ?? '0');
    final second = int.tryParse(match.group(6) ?? '0');
    if (year == null ||
        month == null ||
        day == null ||
        hour == null ||
        minute == null ||
        second == null) {
      return null;
    }
    if (!_hasExactDateTimeParts(year, month, day, hour, minute, second)) {
      return null;
    }
    if (match.group(7) == 'Z') {
      return DateTime.utc(year, month, day, hour, minute, second).add(
        const Duration(hours: 9),
      );
    }
    return DateTime(year, month, day, hour, minute, second);
  }

  static int _periodFromClock(int hour, int minute) {
    final minutes = hour * 60 + minute;
    const starts = {
      525: 1,
      630: 2,
      780: 3,
      885: 4,
      990: 5,
      1090: 6,
      1185: 7,
    };
    return starts[minutes] ?? 0;
  }

  static GakujoCalendarTermRange? termRangeFromText(
    String text, {
    DateTime? referenceDate,
    String targetTermName = '',
  }) {
    final reference = referenceDate ?? japanWallClock(DateTime.now());
    final normalized = GakujoDatedActivity.normalizeDateText(text)
        .replaceAll('（', '(')
        .replaceAll('）', ')')
        .replaceAll('〜', '～')
        .replaceAll('~', '～')
        .replaceAll('―', '～')
        .replaceAll('から', '～');
    final allSegments = _termRangeSegments(normalized);
    final relevantLines =
        allSegments.where((line) => line.isNotEmpty).where((line) {
      return RegExp(r'(ターム|学期|授業期間|開講期間|履修期間|授業日程|期間)').hasMatch(line);
    }).toList();
    final candidates = relevantLines.isEmpty ? allSegments : relevantLines;
    final parsed = <(String, GakujoCalendarTermRange)>[];
    for (final line in candidates) {
      for (final range in _termRangesFromLine(line, reference)) {
        parsed.add((line, range));
      }
    }
    if (parsed.isEmpty) {
      return null;
    }

    final normalizedTarget = _normalizeTermHint(targetTermName);
    if (normalizedTarget.isNotEmpty) {
      final targetRanges = _uniqueTermRanges([
        for (final candidate in parsed)
          if (_normalizeTermHint(candidate.$1).contains(normalizedTarget))
            candidate.$2,
      ]);
      return targetRanges.length == 1 ? targetRanges.single : null;
    }

    final referenceDay = _dateOnly(reference);
    final containingRanges = _uniqueTermRanges([
      for (final candidate in parsed)
        if (!referenceDay.isBefore(_dateOnly(candidate.$2.start)) &&
            !referenceDay.isAfter(_dateOnly(candidate.$2.end)))
          candidate.$2,
    ]);
    if (containingRanges.length == 1) {
      return containingRanges.single;
    }
    if (containingRanges.length > 1) {
      return null;
    }

    final uniqueRanges = _uniqueTermRanges([
      for (final candidate in parsed) candidate.$2,
    ]);
    return uniqueRanges.length == 1 ? uniqueRanges.single : null;
  }

  static bool inWeeklySeries(GakujoCalendarCourse course, DateTime actualDate) {
    final seriesStart = course.sourceDate;
    final seriesEnd = course.weeklySeriesEnd;
    if (seriesEnd == null && course.weeklyInterval <= 1) return true;
    // A swap takes the place of the course's regular day in that week.
    final date = DateTime(
      actualDate.year,
      actualDate.month,
      actualDate.day + course.weekday - actualDate.weekday,
    );
    if (seriesEnd != null && date.isAfter(_dateOnly(seriesEnd))) {
      return false;
    }
    if (seriesStart == null) return true;
    if (date.isBefore(_dateOnly(seriesStart))) {
      return false;
    }
    if (course.weeklyInterval <= 1) return true;
    final days = _calendarDaysBetween(seriesStart, date);
    final weeks = (days + seriesStart.weekday - date.weekday) ~/ 7;
    return weeks % course.weeklyInterval == 0;
  }

  static String buildIcs({
    required List<GakujoCalendarCourse> courses,
    required DateTime rangeStart,
    required DateTime rangeEnd,
    List<DateTime> noClassDates = const [],
    List<GakujoClassDaySwap> classDaySwaps = const [],
    String uidNamespace = 'manual',
    String termLabel = '',
    String calendarName = 'More Better Gakujo 授業',
    DateTime? generatedAt,
    List<GakujoCalendarEvent> extraEvents = const [],
  }) {
    rangeStart = _dateOnly(rangeStart);
    rangeEnd = _dateOnly(rangeEnd);
    final stamp = _utcTimestamp(generatedAt?.toUtc() ?? DateTime.now().toUtc());
    final lines = <String>[
      'BEGIN:VCALENDAR',
      'VERSION:2.0',
      'PRODID:-//More Better Gakujo//Calendar Export//JA',
      'CALSCALE:GREGORIAN',
      'METHOD:PUBLISH',
      'X-WR-CALNAME:${_escape(
        calendarName.trim().isEmpty
            ? 'More Better Gakujo 授業'
            : calendarName.trim(),
      )}',
      'X-WR-TIMEZONE:Asia/Tokyo',
      'BEGIN:VTIMEZONE',
      'TZID:Asia/Tokyo',
      'X-LIC-LOCATION:Asia/Tokyo',
      'BEGIN:STANDARD',
      'TZOFFSETFROM:+0900',
      'TZOFFSETTO:+0900',
      'TZNAME:JST',
      'DTSTART:19700101T000000',
      'END:STANDARD',
      'END:VTIMEZONE',
    ];

    final usefulCourses =
        courses.where(_isUsefulCourse).toList(growable: false);
    final swapsInRange = classDaySwapsInRange(
      classDaySwaps,
      rangeStart: rangeStart,
      rangeEnd: rangeEnd,
    );
    final noClassDays = {for (final date in noClassDates) _dateOnly(date)};
    // A 授業振替日 holds another weekday's timetable, so each weekly course
    // gains a one-off occurrence there; its own instance on that date is
    // removed through EXDATE below.
    final exportCourses = [
      ...usefulCourses,
      for (final course in usefulCourses)
        if (course.recursWeekly)
          for (final swap in swapsInRange)
            if (swap.weekday == course.weekday &&
                swap.date.weekday != course.weekday &&
                !noClassDays.contains(swap.date) &&
                inWeeklySeries(course, swap.date))
              course.copyWith(recursWeekly: false, sourceDate: swap.date),
    ];
    final weeklyBySlot = <(int, int), List<GakujoCalendarCourse>>{};
    final excludedDays = [
      ...noClassDates,
      for (final swap in swapsInRange)
        if (swap.weekday != swap.date.weekday) swap.date,
    ];
    final legacyIdentityCounts = <String, int>{};
    final legacyIdentityAnchors = <String, String>{};
    for (final course in exportCourses) {
      if (course.recursWeekly) {
        (weeklyBySlot[(course.weekday, course.period)] ??= []).add(course);
      }
      final identity = _legacyEventUidIdentity(course, uidNamespace);
      legacyIdentityCounts[identity] =
          (legacyIdentityCounts[identity] ?? 0) + 1;
      final discriminator = _courseUidDiscriminator(course);
      final currentAnchor = legacyIdentityAnchors[identity];
      if (currentAnchor == null || discriminator.compareTo(currentAnchor) < 0) {
        legacyIdentityAnchors[identity] = discriminator;
      }
    }

    // Gakujo also lists the meetings of a weekly class one by one; skip such a
    // meeting when the weekly series already holds it (no-class days not
    // applied), so it is not exported twice.
    final listedOneOffs = Set<GakujoCalendarCourse>.identity()
      ..addAll(usefulCourses.where((course) => !course.recursWeekly));
    final swappedWeekdays = {
      for (final swap in swapsInRange) swap.date: swap.weekday,
    };
    bool weeklySeriesHolds(GakujoCalendarCourse meeting) {
      final date = _dateOnly(meeting.sourceDate!);
      if (noClassDays.contains(date)) {
        return false;
      }
      final weekday = swappedWeekdays[date] ?? date.weekday;
      final weekly = weeklyBySlot[(weekday, meeting.period)];
      if (weekly == null) return false;
      final title = displayTitleForCourse(meeting);
      final room = displayLocationForCourse(meeting);
      final code = courseCodeFromText(meeting.courseCode);
      final matches = <String>{};
      for (final course in weekly) {
        if (!inWeeklySeries(course, date) ||
            displayTitleForCourse(course) != title ||
            course.excludedDates.any((d) => _dateOnly(d) == date)) {
          continue;
        }
        final other = courseCodeFromText(course.courseCode);
        if (code.isNotEmpty && other == code) return true;
        if (displayLocationForCourse(course) != room) continue;
        if (other == code) return true;
        matches.add(other);
      }
      // A missing code cannot distinguish different classes sharing a room.
      return matches.length == 1 && (code.isEmpty || matches.contains(''));
    }

    for (final course in exportCourses) {
      final time = periodTimes[course.period];
      if (time == null) {
        continue;
      }
      if (listedOneOffs.contains(course) &&
          course.sourceDate != null &&
          weeklySeriesHolds(course)) {
        continue;
      }
      final DateTime firstDate;
      var lastDate = rangeEnd;
      if (course.recursWeekly) {
        final seriesEnd = course.weeklySeriesEnd;
        final seriesStart = seriesEnd != null || course.weeklyInterval > 1
            ? course.sourceDate
            : null;
        final start = seriesStart != null && seriesStart.isAfter(rangeStart)
            ? seriesStart
            : rangeStart;
        if (seriesEnd != null && seriesEnd.isBefore(lastDate)) {
          lastDate = seriesEnd;
        }
        final firstWeekday = _firstDateOnOrAfter(start, course.weekday);
        var weeksToSkip = 0;
        if (seriesStart != null && course.weeklyInterval > 1) {
          final weeks = _calendarDaysBetween(seriesStart, firstWeekday) ~/ 7;
          weeksToSkip = (-weeks) % course.weeklyInterval;
          if (weeksToSkip > _calendarDaysBetween(firstWeekday, lastDate) ~/ 7) {
            continue;
          }
        }
        firstDate = DateTime(
          firstWeekday.year,
          firstWeekday.month,
          firstWeekday.day + weeksToSkip * 7,
        );
      } else {
        final sourceDate = course.sourceDate;
        if (sourceDate == null) {
          continue;
        }
        firstDate = DateTime(
          sourceDate.year,
          sourceDate.month,
          sourceDate.day,
        );
      }
      if (firstDate.isAfter(lastDate)) {
        continue;
      }
      if (firstDate.isBefore(rangeStart)) {
        continue;
      }
      final start = DateTime(
        firstDate.year,
        firstDate.month,
        firstDate.day,
        time.startHour,
        time.startMinute,
      );
      final end = DateTime(
        firstDate.year,
        firstDate.month,
        firstDate.day,
        time.endHour,
        time.endMinute,
      );
      final legacyIdentity = _legacyEventUidIdentity(course, uidNamespace);
      final courseDiscriminator = _courseUidDiscriminator(course);
      final uid = _eventUid(
        course,
        uidNamespace,
        disambiguateCourseCode: (legacyIdentityCounts[legacyIdentity] ?? 0) > 1 &&
            legacyIdentityAnchors[legacyIdentity] != courseDiscriminator,
      );
      final exDates = _exDatesForCourse(
        course: course,
        periodTime: time,
        rangeStart:
            course.recursWeekly &&
                (course.weeklySeriesEnd != null || course.weeklyInterval > 1)
            ? firstDate
            : rangeStart,
        rangeEnd: lastDate,
        noClassDates: excludedDays,
      );
      if (!course.recursWeekly &&
          exDates.any(
            (date) => _dateOnly(date).isAtSameMomentAs(_dateOnly(firstDate)),
          )) {
        continue;
      }
      final until = _utcTimestamp(
        DateTime.utc(lastDate.year, lastDate.month, lastDate.day, 14, 59, 59),
      );
      final interval = course.weeklyInterval > 1
          ? ';INTERVAL=${course.weeklyInterval}'
          : '';
      lines.addAll([
        'BEGIN:VEVENT',
        'UID:$uid',
        'DTSTAMP:$stamp',
        'LAST-MODIFIED:$stamp',
        'SEQUENCE:0',
        'SUMMARY:${_escape(displayTitleForCourse(course))}',
        'DTSTART;TZID=Asia/Tokyo:${_localTimestamp(start)}',
        'DTEND;TZID=Asia/Tokyo:${_localTimestamp(end)}',
        if (course.recursWeekly) 'RRULE:FREQ=WEEKLY$interval;UNTIL=$until',
        if (course.recursWeekly && exDates.isNotEmpty)
          'EXDATE;TZID=Asia/Tokyo:${exDates.map(_localTimestamp).join(',')}',
        if (displayLocationForCourse(course).isNotEmpty)
          'LOCATION:${_escape(displayLocationForCourse(course))}',
        'DESCRIPTION:${_escape(
          descriptionForCourse(
            course: course,
            periodTime: time,
            termLabel: termLabel,
          ),
        )}',
        'END:VEVENT',
      ]);
    }

    for (final event in extraEvents) {
      // Absolute moments are written as Japan wall-clock time.
      DateTime tokyo(DateTime value) =>
          value.isUtc ? japanWallClock(value) : value;
      final uid = base64Url.encode(utf8.encode(event.id)).replaceAll('=', '');
      lines.addAll([
        'BEGIN:VEVENT',
        'UID:$uid@morebettergakujo.local',
        'DTSTAMP:$stamp',
        'LAST-MODIFIED:$stamp',
        'SEQUENCE:0',
        'SUMMARY:${_escape(event.title)}',
        'DTSTART;TZID=Asia/Tokyo:${_localTimestamp(tokyo(event.start))}',
        'DTEND;TZID=Asia/Tokyo:${_localTimestamp(tokyo(event.end))}',
        if (event.location.isNotEmpty) 'LOCATION:${_escape(event.location)}',
        if (event.notes.isNotEmpty) 'DESCRIPTION:${_escape(event.notes)}',
        'END:VEVENT',
      ]);
    }

    lines.add('END:VCALENDAR');
    return _foldLines(lines).join('\r\n');
  }

  static String extractionScript() {
    return gakujoCalendarExtractionJs;
  }

  static String officialGoogleScheduleIntegrationScript({
    required bool activate,
  }) {
    return gakujoCalendarOfficialGoogleScheduleIntegrationJs({
      'shouldActivate': activate,
    });
  }

  static String officialScheduleExportExecutionScript({
    required bool activate,
    String startDate = '',
    String endDate = '',
  }) {
    return gakujoCalendarOfficialScheduleExportExecutionJs({
      'shouldActivate': activate,
      'startDate': startDate,
      'endDate': endDate,
    });
  }

  static String officialScheduleExportFetchScript({
    String startDate = '',
    String endDate = '',
  }) {
    return gakujoCalendarOfficialScheduleExportFetchJs({
      'startDate': startDate,
      'endDate': endDate,
    });
  }

  static String scheduleMonthNavigationScript({
    required int year,
    required int month,
  }) {
    return gakujoCalendarScheduleMonthNavigationJs({
      'targetYear': year,
      'targetMonth': month,
    });
  }

  static String scheduleMonthViewActivationScript() {
    return gakujoCalendarScheduleMonthViewActivationJs;
  }

  static String scheduleDaySelectionScript({
    required DateTime date,
  }) {
    final targetDate =
        '${date.year.toString().padLeft(4, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/'
        '${date.day.toString().padLeft(2, '0')}';
    return gakujoCalendarScheduleDaySelectionJs({'targetDate': targetDate});
  }

  static bool _isUsefulCourse(GakujoCalendarCourse course) {
    return _looksLikeCourseTitle(displayTitleForCourse(course)) &&
        course.weekday >= 1 &&
        course.weekday <= 7 &&
        periodTimes.containsKey(course.period);
  }

  static bool _looksLikeCourseTitle(String value) {
    final title = _normalizedDisplayText(value);
    final compact = title.replaceAll(RegExp(r'\s+'), '');
    if (_looksLikeAggregatedScheduleText(title)) {
      return false;
    }
    if (compact.isEmpty ||
        RegExp(r'^[0-9]+$').hasMatch(compact) ||
        RegExp(r'^[0-9]{4}[/-][0-9]{1,2}[/-][0-9]{1,2}').hasMatch(compact) ||
        RegExp(r'^(mon|tue|wed|thu|fri|sat|sun)$', caseSensitive: false)
            .hasMatch(compact) ||
        RegExp(r'^[月火水木金土日]$').hasMatch(compact)) {
      return false;
    }
    if (RegExp(
      r'^(myスケジュール|リンク|新着情報|home)$',
      caseSensitive: false,
    ).hasMatch(compact)) {
      return false;
    }
    return RegExp(r'[A-Za-zＡ-Ｚａ-ｚ一-龯ぁ-んァ-ヶ]').hasMatch(compact);
  }

  static bool _looksLikeAggregatedScheduleText(String value) {
    final normalized = _normalizedDisplayText(value);
    final periodMarkerCount =
        RegExp(r'[1-7]\s*限\s*[:：]').allMatches(normalized).length;
    if (periodMarkerCount >= 2) {
      return true;
    }
    if (RegExp(r'^\d{1,2}\s+[1-7]\s*限\s*[:：]').hasMatch(normalized)) {
      return true;
    }
    if (RegExp(r'\[(?:小テスト|レポート|授業アンケート|アンケート)\]').hasMatch(
      normalized,
    )) {
      return true;
    }
    if (normalized.contains('【') && normalized.contains('まで】')) {
      return true;
    }
    return false;
  }

  static String _normalizedDisplayText(String value) {
    return value.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static String _normalizedMultilineText(String value) {
    return value
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .split('\n')
        .map((line) => line.replaceAll(RegExp(r'\s+'), ' ').trim())
        .where((line) => line.isNotEmpty)
        .join('\n');
  }

  static String _weekdayLabel(int weekday) {
    switch (weekday) {
      case DateTime.monday:
        return '月';
      case DateTime.tuesday:
        return '火';
      case DateTime.wednesday:
        return '水';
      case DateTime.thursday:
        return '木';
      case DateTime.friday:
        return '金';
      case DateTime.saturday:
        return '土';
      case DateTime.sunday:
        return '日';
      default:
        return '';
    }
  }

  static String _clockLabel(int hour, int minute) {
    return '${hour.toString().padLeft(2, '0')}:'
        '${minute.toString().padLeft(2, '0')}';
  }

  static List<String> _termRangeSegments(String text) {
    final segments = <String>[];
    for (final rawLine in text.split(RegExp(r'[\r\n]+'))) {
      final line = rawLine.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (line.isEmpty) {
        continue;
      }
      final termMarkers = RegExp(
        r'(?:第\s*[1-4１-４]\s*ターム|前期|後期)',
      ).allMatches(line).toList();
      if (termMarkers.length <= 1) {
        segments.add(line);
        continue;
      }
      for (var index = 0; index < termMarkers.length; index += 1) {
        final start = index == 0 ? 0 : termMarkers[index].start;
        final end = index + 1 < termMarkers.length
            ? termMarkers[index + 1].start
            : line.length;
        final segment = line.substring(start, end).trim();
        if (segment.isNotEmpty) {
          segments.add(segment);
        }
      }
    }
    return segments;
  }

  static List<GakujoCalendarTermRange> _uniqueTermRanges(
    Iterable<GakujoCalendarTermRange> ranges,
  ) {
    final unique = <String, GakujoCalendarTermRange>{};
    for (final range in ranges) {
      final key = [
        range.start.year,
        range.start.month,
        range.start.day,
        range.end.year,
        range.end.month,
        range.end.day,
      ].join('-');
      unique.putIfAbsent(key, () => range);
    }
    return unique.values.toList(growable: false);
  }

  static List<GakujoCalendarTermRange> _termRangesFromLine(
    String line,
    DateTime reference,
  ) {
    final fullDateRangePattern = RegExp(
      r'((?:20)?[0-9]{2})[年/-]([0-9]{1,2})[月/-]([0-9]{1,2})日?(?:\([^)]*\))?\s*[～ー-]\s*(?:(?:((?:20)?[0-9]{2})[年/-])?([0-9]{1,2})[月/-]([0-9]{1,2})日?)',
    );
    final ranges = <GakujoCalendarTermRange>[];
    final fullDateMatches = fullDateRangePattern.allMatches(line).toList();
    for (final fullDateRange in fullDateMatches) {
      final startYear = _normalizedYear(fullDateRange.group(1));
      final startMonth = int.tryParse(fullDateRange.group(2) ?? '');
      final startDay = int.tryParse(fullDateRange.group(3) ?? '');
      final explicitEndYear = _normalizedYear(fullDateRange.group(4));
      final endMonth = int.tryParse(fullDateRange.group(5) ?? '');
      final endDay = int.tryParse(fullDateRange.group(6) ?? '');
      if (startYear != null &&
          startMonth != null &&
          startDay != null &&
          endMonth != null &&
          endDay != null) {
        final start = _validatedLocalDate(startYear, startMonth, startDay);
        var endYear = explicitEndYear ?? startYear;
        if (explicitEndYear == null &&
            (endMonth < startMonth ||
                (endMonth == startMonth && endDay < startDay))) {
          endYear += 1;
        }
        final end = _validatedLocalDate(endYear, endMonth, endDay);
        if (start != null && end != null && !end.isBefore(start)) {
          ranges.add(_termRange(start, end, line));
        }
      }
    }

    final monthDayRangePattern = RegExp(
      r'([0-9]{1,2})月([0-9]{1,2})日?(?:\([^)]*\))?\s*[～ー-]\s*([0-9]{1,2})月([0-9]{1,2})日?',
    );
    for (final monthDayRange in monthDayRangePattern.allMatches(line)) {
      if (fullDateMatches.any(
        (fullDateRange) =>
            monthDayRange.start < fullDateRange.end &&
            fullDateRange.start < monthDayRange.end,
      )) {
        continue;
      }
      final startMonth = int.tryParse(monthDayRange.group(1) ?? '');
      final startDay = int.tryParse(monthDayRange.group(2) ?? '');
      final endMonth = int.tryParse(monthDayRange.group(3) ?? '');
      final endDay = int.tryParse(monthDayRange.group(4) ?? '');
      if (startMonth == null ||
          startDay == null ||
          endMonth == null ||
          endDay == null) {
        continue;
      }
      final academicYearMatch = RegExp(r'([0-9]{4})\s*年度').firstMatch(line);
      final academicYear = int.tryParse(academicYearMatch?.group(1) ?? '') ??
          (reference.month <= 3 ? reference.year - 1 : reference.year);
      final startYear = startMonth >= 4 ? academicYear : academicYear + 1;
      final start = _validatedLocalDate(startYear, startMonth, startDay);
      final crossesCalendarYear = endMonth < startMonth ||
          (endMonth == startMonth && endDay < startDay);
      final end = _validatedLocalDate(
        crossesCalendarYear ? startYear + 1 : startYear,
        endMonth,
        endDay,
      );
      if (start != null && end != null && !end.isBefore(start)) {
        ranges.add(_termRange(start, end, line));
      }
    }
    return _uniqueTermRanges(ranges);
  }

  static int? _normalizedYear(String? raw) {
    final year = int.tryParse(raw ?? '');
    if (year == null) {
      return null;
    }
    return year < 100 ? year + 2000 : year;
  }

  static GakujoCalendarTermRange _termRange(
    DateTime start,
    DateTime end,
    String sourceText,
  ) {
    final normalizedEnd =
        end.isBefore(start) ? DateTime(end.year + 1, end.month, end.day) : end;
    return GakujoCalendarTermRange(
      start: start,
      end: normalizedEnd,
      sourceText: sourceText.trim(),
      noClassDates: const [],
    );
  }

  static List<DateTime> _exDatesForCourse({
    required GakujoCalendarCourse course,
    required GakujoPeriodTime periodTime,
    required DateTime rangeStart,
    required DateTime rangeEnd,
    required List<DateTime> noClassDates,
  }) {
    final seen = <String>{};
    final dates = <DateTime>[];
    final globalNoClassDates =
        course.recursWeekly ? noClassDates : const <DateTime>[];
    for (final date in [...globalNoClassDates, ...course.excludedDates]) {
      final day = DateTime(date.year, date.month, date.day);
      if ((course.recursWeekly && day.weekday != course.weekday) ||
          day.isBefore(rangeStart) ||
          day.isAfter(rangeEnd)) {
        continue;
      }
      final dateTime = DateTime(
        day.year,
        day.month,
        day.day,
        periodTime.startHour,
        periodTime.startMinute,
      );
      if (seen.add(_localTimestamp(dateTime))) {
        dates.add(dateTime);
      }
    }
    dates.sort();
    return dates;
  }

  static List<GakujoClassDaySwap> classDaySwapsInRange(
    List<GakujoClassDaySwap> swaps, {
    required DateTime rangeStart,
    required DateTime rangeEnd,
  }) {
    final start = _dateOnly(rangeStart);
    final end = _dateOnly(rangeEnd);
    // As in timetableWeekdayFor, the first entry for a calendar day wins.
    final seen = <DateTime>{};
    final result = <GakujoClassDaySwap>[];
    for (final swap in swaps) {
      final date = _dateOnly(swap.date);
      if (date.isBefore(start) || date.isAfter(end) || !seen.add(date)) continue;
      result.add(GakujoClassDaySwap(date: date, weekday: swap.weekday));
    }
    return result;
  }

  /// Weekday whose timetable is held on [date], honouring 授業振替日.
  static int timetableWeekdayFor(
    DateTime date,
    List<GakujoClassDaySwap> classDaySwaps,
  ) {
    for (final swap in classDaySwaps) {
      if (swap.date.year == date.year &&
          swap.date.month == date.month &&
          swap.date.day == date.day) {
        return swap.weekday;
      }
    }
    return date.weekday;
  }

  static DateTime _firstDateOnOrAfter(DateTime start, int weekday) {
    final date = DateTime(start.year, start.month, start.day);
    final delta = (weekday - date.weekday) % DateTime.daysPerWeek;
    return DateTime(date.year, date.month, date.day + delta);
  }

  static String _eventUid(
    GakujoCalendarCourse course,
    String uidNamespace, {
    required bool disambiguateCourseCode,
  }) {
    final normalizedCourseCode = courseCodeFromText(course.courseCode);
    final stableCourseIdentity =
        disambiguateCourseCode && normalizedCourseCode.isNotEmpty
            ? normalizedCourseCode
            : _normalizedUidPart(displayTitleForCourse(course));
    final source = [
      uidNamespace,
      stableCourseIdentity,
      course.weekday,
      course.period,
      _normalizedUidPart(displayLocationForCourse(course)),
      if (!course.recursWeekly) 'once',
      if (!course.recursWeekly && course.sourceDate != null)
        GakujoCalendarCourse._dateOnly(course.sourceDate!),
    ].join('|');
    final encoded = base64Url.encode(utf8.encode(source)).replaceAll('=', '');
    return '$encoded@morebettergakujo.local';
  }

  static String _legacyEventUidIdentity(
    GakujoCalendarCourse course,
    String uidNamespace,
  ) {
    return [
      uidNamespace,
      _normalizedUidPart(displayTitleForCourse(course)),
      course.weekday,
      course.period,
      _normalizedUidPart(displayLocationForCourse(course)),
      if (!course.recursWeekly) 'once',
      if (!course.recursWeekly && course.sourceDate != null)
        GakujoCalendarCourse._dateOnly(course.sourceDate!),
    ].join('|');
  }

  static String _courseUidDiscriminator(GakujoCalendarCourse course) {
    return [
      courseCodeFromText(course.courseCode),
      _normalizedUidPart(course.teacher),
      _normalizedUidPart(course.officialDescription),
      if (course.sourceDate != null)
        GakujoCalendarCourse._dateOnly(course.sourceDate!),
    ].join('|');
  }

  static String _normalizedUidPart(String value) {
    return value.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static String _escape(String text) {
    return text
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .replaceAll(r'\', r'\\')
        .replaceAll('\n', r'\n')
        .replaceAll(';', r'\;')
        .replaceAll(',', r'\,');
  }

  static String _localTimestamp(DateTime value) {
    return '${_digits(value.year, 4)}${_digits(value.month, 2)}'
        '${_digits(value.day, 2)}T${_digits(value.hour, 2)}'
        '${_digits(value.minute, 2)}${_digits(value.second, 2)}';
  }

  static String _utcTimestamp(DateTime value) {
    return '${_localTimestamp(value.toUtc())}Z';
  }

  static String _digits(int value, int width) {
    return value.toString().padLeft(width, '0');
  }

  static List<String> _foldLines(List<String> lines) {
    // RFC 5545 folds at 75 octets, and a continuation line begins with a
    // single leading space that counts toward that budget. Fold on whole
    // runes (never in the middle of a UTF-16 surrogate pair) so astral-plane
    // characters such as emoji survive intact.
    const maxOctets = 75;
    final folded = <String>[];
    for (final line in lines) {
      if (utf8.encode(line).length <= maxOctets) {
        folded.add(line);
        continue;
      }
      var current = StringBuffer();
      var octets = 0;
      var continuation = false;
      for (final rune in line.runes) {
        final char = String.fromCharCode(rune);
        final charOctets = utf8.encode(char).length;
        final limit = continuation ? maxOctets - 1 : maxOctets;
        if (octets > 0 && octets + charOctets > limit) {
          folded.add(continuation ? ' $current' : current.toString());
          current = StringBuffer();
          octets = 0;
          continuation = true;
        }
        current.write(char);
        octets += charOctets;
      }
      folded.add(continuation ? ' $current' : current.toString());
    }
    return folded;
  }
}
