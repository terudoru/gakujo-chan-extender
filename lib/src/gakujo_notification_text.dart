/// The title holds only the kind: phones cut it to one line, which used to hide
/// the assignment. The body has one item per line, with the assignment first
/// because a collapsed Android notification shows only the first line.
({String title, String body}) reminderNotificationText({
  required String kind,
  required String remaining,
  required String assignment,
  required String course,
  required String dueText,
}) {
  final label = kind.trim();
  return (
    title: '${label.isEmpty ? '課題' : label}（あと$remaining）',
    body: _lines([assignment, course, dueText]),
  );
}

String lateReminderTitle(String title, Duration remaining) {
  final label = switch (remaining.inMinutes) {
    >= Duration.minutesPerDay => '${remaining.inDays}日',
    >= Duration.minutesPerHour => '${remaining.inHours}時間',
    < 1 => '1分',
    _ => '${remaining.inMinutes}分',
  };
  return title.replaceFirst(RegExp(r'（あと[^）]+）$'), '（あと$label）');
}

({String title, String body}) deadlineNotificationText({
  required String title,
  required String source,
  required String assignment,
  required String assignmentKind,
  required String course,
  required String dueText,
}) {
  final sourceLabel = source.trim();
  final label = sourceLabel.isEmpty ? '提出期限' : sourceLabel;
  if (assignment.trim().isNotEmpty) {
    final kind = assignmentKind.trim();
    return (
      title: kind.isEmpty ? label : kind,
      body: _lines([assignment, course, dueText]),
    );
  }

  var detail = dueText;
  if (title.isNotEmpty && dueText.contains(title)) {
    final remaining = dueText
        .replaceFirst(title, '')
        .replaceAll(RegExp(r'[\s　]+'), ' ')
        .trim();
    if (remaining.isNotEmpty) detail = remaining;
  }
  return (title: label, body: _lines([title, detail]));
}

String _lines(List<String> items) =>
    items.map((item) => item.trim()).where((item) => item.isNotEmpty).join('\n');

final _legacyReminder = RegExp(r'^【(あと[^】]+)】(\S+) (.+)$');
final _legacyAssignment = RegExp(r'^(\S*(?:レポート|小テスト|アンケート))\s+(.+)$');
final _legacyDue = RegExp(r'^\d{4}[/年][^\n]*まで$');

/// Splits a saved notification, including those worded by older versions.
({String? kind, String headline, String detail}) notificationHistoryDisplay(
  String title,
  String body,
) {
  final lineBreak = body.lastIndexOf('\n');
  if (lineBreak != -1) {
    return (
      kind: title,
      headline: body.substring(0, lineBreak),
      detail: body.substring(lineBreak + 1),
    );
  }
  final reminder = _legacyReminder.firstMatch(title);
  if (reminder != null) {
    // A course name can itself contain a full-width space.
    final gap = body.lastIndexOf('　');
    return (
      kind: '${reminder[2]}（${reminder[1]}）',
      headline: _lines([reminder[3]!, if (gap > 0) body.substring(0, gap)]),
      detail: body.substring(gap + 1),
    );
  }
  final assignment = _legacyAssignment.firstMatch(title);
  if (assignment != null && _legacyDue.hasMatch(body)) {
    return (kind: assignment[1], headline: assignment[2]!, detail: body);
  }
  return (kind: null, headline: title, detail: body);
}
