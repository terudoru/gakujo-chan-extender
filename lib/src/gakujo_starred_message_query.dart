import 'gakujo_activity_store.dart';
import 'gakujo_dated_activity.dart';

enum GakujoStarredMessageSort {
  starredNewest,
  postedNewest,
  postedOldest,
  title,
}

final _postingDate = RegExp(
  r'(\d{4})[年/.-](\d{1,2})[月/.-](\d{1,2})日?'
  r'(?:(?: *[（(][月火水木金土日][）)] *|[ T]+)(\d{1,2}):(\d{2})(?::(\d{2}))?)?',
);

/// Filters saved fields locally; unknown posting dates always sort last.
List<GakujoStarredMessage> queryStarredMessages(
  Iterable<GakujoStarredMessage> entries,
  String query,
  GakujoStarredMessageSort sort,
) {
  final terms = query
      .toLowerCase()
      .trim()
      .split(RegExp(r'\s+'))
      .where((term) => term.isNotEmpty)
      .toList();
  final result = terms.isEmpty
      ? entries.toList()
      : entries.where((entry) {
          final title = entry.title.toLowerCase();
          String? details, body;
          return terms.every((term) {
            if (title.contains(term)) return true;
            details ??= [
              entry.genre,
              entry.sender,
              entry.period,
              entry.postedAt,
            ].join('\n').toLowerCase();
            return details!.contains(term) ||
                entry.body.contains(term) ||
                (body ??= entry.body.toLowerCase()).contains(term);
          });
        }).toList();

  DateTime? posted(GakujoStarredMessage entry) {
    final match = _postingDate.firstMatch(
      GakujoDatedActivity.normalizeDateText(entry.postedAt)
          .replaceAll(RegExp(r'[\s\u0085]+'), ' '),
    );
    if (match == null) return null;
    final year = int.parse(match[1]!);
    final month = int.parse(match[2]!);
    final day = int.parse(match[3]!);
    final hour = int.tryParse(match[4] ?? '') ?? 0;
    final minute = int.tryParse(match[5] ?? '') ?? 0;
    final second = int.tryParse(match[6] ?? '') ?? 0;
    final date = DateTime.utc(year, month, day, hour, minute, second);
    return date.year == year &&
            date.month == month &&
            date.day == day &&
            date.hour == hour &&
            date.minute == minute &&
            date.second == second
        ? date
        : null;
  }

  final dates = <GakujoStarredMessage, DateTime?>{};
  if (sort == GakujoStarredMessageSort.postedNewest ||
      sort == GakujoStarredMessageSort.postedOldest) {
    for (final entry in result) {
      dates[entry] = posted(entry);
    }
  }
  result.sort((a, b) {
    var order = 0;
    switch (sort) {
      case GakujoStarredMessageSort.starredNewest:
        order = b.starredAt.compareTo(a.starredAt);
      case GakujoStarredMessageSort.title:
        order = a.title.toLowerCase().compareTo(b.title.toLowerCase());
      case GakujoStarredMessageSort.postedNewest:
      case GakujoStarredMessageSort.postedOldest:
        final first = dates[a], second = dates[b];
        if (first == null || second == null) {
          order = first == second ? 0 : (first == null ? 1 : -1);
        } else {
          order = sort == GakujoStarredMessageSort.postedNewest
              ? second.compareTo(first)
              : first.compareTo(second);
        }
    }
    return order != 0 ? order : a.id.compareTo(b.id);
  });
  return result;
}
