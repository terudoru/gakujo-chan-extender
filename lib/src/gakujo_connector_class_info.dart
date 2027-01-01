import 'gakujo_academic_calendar.dart';
import 'gakujo_assignment.dart' show japanWallClock;
import 'gakujo_calendar_export.dart';
import 'gakujo_calendar_service.dart';
import 'gakujo_connector_syllabus.dart';

DateTime _day(DateTime date) => DateTime(date.year, date.month, date.day);

typedef _Slot = (int semester, int day, int period, String title);

Map<_Slot, Set<String>> _registrations(
  ConnectorCatalog catalog,
  String year,
  List<Map<String, String>> rows,
  List<List<Map<String, Object>>> semesters,
) {
  final slots = <_Slot, Set<String>>{};
  if (rows.length != semesters.length) return slots;
  for (final (i, row) in rows.indexed) {
    if (row['year'] != year || row['status'] == '不許可') continue;
    final code = row['courseCode'] ?? '';
    final title = catalog.titleKey(row['title'] ?? '');
    if (!code.startsWith(year.substring(2)) || title.isEmpty) continue;
    for (final entry in semesters[i]) {
      final semester = entry['semester'];
      final meetings = entry['meetings'];
      if (semester is! int || meetings is! List) continue;
      for (final slot in meetings) {
        if (slot case {'day': final int day, 'period': final int period}) {
          (slots[(semester, day, period, title)] ??= {}).add(code);
        }
      }
    }
  }
  return slots;
}

/// Match a unique timetable slot. Explicit dates outside normal teaching
/// days are eligible only after checking the individual change notices.
Future<List<GakujoCalendarEvent>> enrichConnectorClasses(
  List<GakujoCalendarEvent> events,
  GakujoCalendarTermRange term,
  List<Map<String, String>> rows,
  List<List<Map<String, Object>>> semesters, {
  required bool teachers,
  String? termName,
  List<GakujoClassChange>? changes,
}) async {
  final hasSlots = rows.isNotEmpty && rows.length == semesters.length;
  if (!events.any(
    (event) => event.courseCode.trim().isEmpty
        ? hasSlots && event.period != null
        : teachers && event.teacher.trim().isEmpty,
  )) {
    return events;
  }

  final replacements = await readConnectorCatalog((catalog) {
    final start = _day(term.start);
    final end = _day(term.end);
    final year = GakujoAcademicCalendar.academicYearFor(start).toString();
    final selectedTerm = GakujoCalendarExport.termCodeFromTermName(
      termName ?? '',
    );
    final isOfficialTerm =
        selectedTerm != null && termName == '第$selectedTermターム';
    final slots = _registrations(catalog, year, rows, semesters);
    final noClass = term.noClassDates.map(_day).toSet();
    final changed = {
      for (final change in changes ?? const <GakujoClassChange>[])
        (_day(change.date), change.period, catalog.titleKey(change.course)),
    };
    final meetings = <(DateTime, int, String), List<int>>{};
    final updates = <int, GakujoCalendarEvent>{};

    void fill(int i, String code) {
      // Check after uniqueness. A zero or unknown digit does not identify
      // a single term, and a manual range can mention several terms.
      if (isOfficialTerm) {
        final codeTerm = GakujoCalendarExport.termCodeFromCourseCode(code);
        if (codeTerm != null && codeTerm != 0 && codeTerm != selectedTerm) {
          return;
        }
      }
      final event = events[i];
      final teacher = teachers && event.teacher.trim().isEmpty
          ? catalog.classTeacher(year, code, event.title) ?? event.teacher
          : event.teacher;
      if (code == event.courseCode && teacher == event.teacher) return;
      updates[i] = GakujoCalendarEvent(
        id: event.id,
        title: event.title,
        start: event.start,
        end: event.end,
        location: event.location,
        period: event.period,
        notes: event.notes,
        courseCode: code,
        teacher: teacher,
      );
    }

    for (final (i, event) in events.indexed) {
      final date = _day(
        event.start.isUtc ? japanWallClock(event.start) : event.start,
      );
      if (date.isBefore(start) ||
          date.isAfter(end) ||
          GakujoAcademicCalendar.academicYearFor(date).toString() != year) {
        continue;
      }
      if (event.courseCode.trim().isNotEmpty) fill(i, event.courseCode);
      final period = event.period;
      if (slots.isEmpty || period == null) continue;
      final key = (date, period, catalog.titleKey(event.title));
      if (changed.contains(key) ||
          (changes == null && noClass.contains(date))) {
        continue;
      }
      (meetings[key] ??= []).add(i);
    }

    // A same-name make-up class may share a period with a regular class.
    // Require uniqueness on both sides, scoped to that date and title.
    for (final entry in meetings.entries) {
      final i = entry.value.singleOrNull;
      if (i == null || events[i].courseCode.trim().isNotEmpty) continue;
      final (date, period, title) = entry.key;
      final semester = date.month >= 4 && date.month < 10 ? 1 : 2;
      final day = GakujoCalendarExport.timetableWeekdayFor(
        date,
        term.classDaySwaps,
      );
      final code = slots[(semester, day, period, title)]?.singleOrNull;
      if (code != null) fill(i, code);
    }
    return updates;
  });

  return [for (final (i, event) in events.indexed) replacements[i] ?? event];
}
