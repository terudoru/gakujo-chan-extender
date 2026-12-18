import 'dart:convert';
import 'dart:developer' as developer;

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'gakujo_activity_classifier.dart';
import 'gakujo_assignment.dart';
import 'gakujo_dated_activity.dart';
import 'gakujo_external_url.dart';
import 'secure_storage_factory.dart';
import 'secure_storage_transaction.dart';
import 'stored_json.dart';

class GakujoDeadlineEntry {
  const GakujoDeadlineEntry({
    required this.title,
    required this.url,
    required this.dueText,
    required this.detectedAt,
    this.kind = 'deadline',
    this.source = '',
    this.course = '',
    this.courseCode = '',
    this.assignment = '',
    this.messageText = '',
    this.notificationAccount,
  });

  final String title;
  final String url;
  final String dueText;
  final DateTime detectedAt;
  final String kind;

  /// Category of the page the deadline was read from, such as 連絡通知.
  /// Older entries have none.
  final String source;

  /// Course and bare assignment title, when the page names them, so the
  /// same assignment found on two pages is told about once.
  final String course;
  final String courseCode;
  final String assignment;

  /// Full message row/body, before the dated preview drops non-date text.
  final String messageText;
  final String? notificationAccount;

  String get assignmentKind =>
      RegExp(r'^(\S*(?:レポート|小テスト|アンケート))\s').firstMatch(title)?.group(1) ?? '';

  bool get isDeadline => kind == 'deadline';

  /// Gakujo puts a per-visit `_flowExecutionKey` in its links; leaving it
  /// in made the same deadline look new, and notify again, on every visit.
  String get key => '$kind|${stableGakujoUrl(url)}|$title|$dueText';

  /// Collection identity keeps equally named courses separate. [key] remains
  /// unchanged because existing notification history may contain that value.
  String get storageKey => jsonEncode([key, courseCode.trim()]);

  Map<String, Object?> toJson() {
    return {
      'title': title,
      'url': url,
      'dueText': dueText,
      'detectedAt': detectedAt.toIso8601String(),
      'kind': kind,
      if (source.isNotEmpty) 'source': source,
      if (course.isNotEmpty) 'course': course,
      if (courseCode.isNotEmpty) 'courseCode': courseCode,
      if (assignment.isNotEmpty) 'assignment': assignment,
      if (messageText.isNotEmpty) 'messageText': messageText,
      if (notificationAccount != null) 'notificationAccount': notificationAccount,
    };
  }

  factory GakujoDeadlineEntry.fromJson(Map<dynamic, dynamic> json) {
    return GakujoDeadlineEntry(
      title: json['title']?.toString() ?? '',
      url: json['url']?.toString() ?? '',
      dueText: json['dueText']?.toString() ?? '',
      detectedAt: DateTime.tryParse(json['detectedAt']?.toString() ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
      kind: json['kind']?.toString() ?? 'deadline',
      source: json['source']?.toString() ?? '',
      course: json['course']?.toString() ?? '',
      courseCode: json['courseCode']?.toString() ?? '',
      assignment: json['assignment']?.toString() ?? '',
      messageText: json['messageText']?.toString() ?? '',
      notificationAccount: switch (json['notificationAccount']) {
        final String account => account,
        _ => null,
      },
    );
  }
}

/// [url] without Gakujo's per-visit `_flowExecutionKey` parameter.
String stableGakujoUrl(String url) {
  return url
      .replaceAll(RegExp(r'_flowExecutionKey=[^&#]*&?'), '')
      .replaceAll(RegExp(r'[?&]$'), '');
}

/// One deadline per assignment of the レポート・小テスト list, closing time in
/// Japan time, tied to the assignment so it is notified once.
List<GakujoDeadlineEntry> deadlineEntriesForAssignments(
  Iterable<GakujoAssignment> assignments, {
  required String url,
  required DateTime detectedAt,
}) {
  String two(int value) => value.toString().padLeft(2, '0');
  return [
    for (final assignment in assignments)
      if (assignment.dueInJapan case final due)
        GakujoDeadlineEntry(
          title: GakujoDatedActivity.compactText(
            '${assignment.kind} ${assignment.course} ${assignment.title}',
            maxLength: 80,
          ),
          url: url,
          dueText: '${due.year}/${two(due.month)}/${two(due.day)} '
              '${two(due.hour)}:${two(due.minute)}まで',
          detectedAt: detectedAt,
          source: 'レポート・小テスト',
          course: assignment.course,
          courseCode: assignment.courseCode,
          assignment: assignment.title,
          notificationAccount: assignment.notificationAccount,
        ),
  ];
}

/// Coursework dates extracted from the schedule page, before storage.
List<GakujoDeadlineEntry> deadlineEntriesForSchedule(
  String text, {
  required String url,
  required DateTime detectedAt,
  String? notificationAccount,
}) {
  final entries = <GakujoDeadlineEntry>[];
  final seen = <String>{};
  for (final item in GakujoDatedActivity.scheduleCourseworkItems(text)) {
    final dueText = GakujoDatedActivity.datedTextPreview(item.dueText);
    if (GakujoDatedActivity.isNoiseText(dueText) ||
        !GakujoDatedActivity.containsDate(dueText)) {
      continue;
    }
    final entry = GakujoDeadlineEntry(
      title: GakujoDatedActivity.compactText(item.title, maxLength: 80),
      url: url,
      dueText: dueText,
      detectedAt: detectedAt,
      source: 'スケジュール',
      course: item.course,
      courseCode: item.courseCode,
      assignment: item.name,
      notificationAccount: notificationAccount,
    );
    if (seen.add(entry.storageKey)) entries.add(entry);
  }
  return _reconcileDeadlineEntries(entries).toList();
}

Iterable<GakujoDeadlineEntry> _reconcileDeadlineEntries(
  List<GakujoDeadlineEntry> entries,
) sync* {
  (String, String, String) observationKey(GakujoDeadlineEntry entry) =>
      (entry.key, entry.course.trim(), entry.assignment.trim());
  final knownCodes = <(String, String, String), Set<String>>{};
  for (final entry in entries) {
    if (entry.courseCode.trim().isNotEmpty &&
        entry.course.trim().isNotEmpty &&
        entry.assignment.trim().isNotEmpty) {
      (knownCodes[observationKey(entry)] ??= <String>{})
          .add(entry.courseCode.trim());
    }
  }
  for (final entry in entries) {
    // Prefer known metadata only for a uniquely matching coursework record.
    // An unknown observation remains when distinct known courses could fit.
    if (entry.courseCode.trim().isEmpty &&
        knownCodes[observationKey(entry)]?.length == 1) {
      continue;
    }
    yield entry;
  }
}

/// A link that still opens later. One carrying a per-visit
/// `_flowExecutionKey` expires, so a tapped notification would land on
/// 「ページの有効期限ぎれ」; such a link is replaced by the portal tab of its
/// page [category], or the portal main page when the category is unknown.
String durableGakujoLink(String url, String category) {
  if (!url.contains('_flowExecutionKey=')) {
    return url;
  }
  final tab = switch (category) {
    'レポート・小テスト' => 'en',
    'スケジュール' => 'sch',
    '連絡通知' => 'kj',
    '成績' => 'si',
    _ => null,
  };
  return 'https://gakujo.iess.niigata-u.ac.jp/campusweb/'
      'campusportal.do?page=main${tab == null ? '' : '&tabId=$tab'}';
}

/// A link that opens a 連絡通知 again later. The list row's link only works
/// with the flow key of that visit, so point at the 連絡通知 flow instead and
/// keep the message's number.
String gakujoMessageLinkFor(String url) {
  final uri = Uri.tryParse(url);
  final seqNo = uri?.queryParameters['seqNo'];
  if (uri == null || seqNo == null || seqNo.isEmpty) {
    return url;
  }
  return uri.replace(
    queryParameters: {
      '_flowId': 'KJW0001100-flow',
      for (final name in const ['keijitype', 'genrecd'])
        name: ?uri.queryParameters[name],
      'seqNo': seqNo,
    },
  ).toString();
}

/// One notification identity for a message found in a list or detail page.
String? gakujoMessageNotificationKey(String url) {
  final seqNo = Uri.tryParse(url)?.queryParameters['seqNo'];
  if (seqNo == null || seqNo.isEmpty) {
    return null;
  }
  return stripGakujoMessageNotificationSession(
    'message|${gakujoMessageLinkFor(url)}',
  );
}

/// Projects older message identities without rewriting stored keys.
String? gakujoLegacyMessageNotificationKey(String key) {
  final normalized = stripGakujoMessageNotificationSession(key);
  if (normalized != key) return normalized;
  final match = RegExp(r'^(?:deadline|notice|schedule)\|([^|]*)\|')
      .firstMatch(key);
  return match == null ? null : gakujoMessageNotificationKey(match.group(1)!);
}

class GakujoCachedReportList {
  const GakujoCachedReportList({
    required this.title,
    required this.url,
    required this.capturedAt,
    required this.items,
  });

  final String title;
  final String url;
  final DateTime capturedAt;
  final List<String> items;

  Map<String, Object?> toJson() {
    return {
      'title': title,
      'url': url,
      'capturedAt': capturedAt.toIso8601String(),
      'items': items,
    };
  }

  factory GakujoCachedReportList.fromJson(Map<dynamic, dynamic> json) {
    final rawItems = json['items'];
    return GakujoCachedReportList(
      title: json['title']?.toString() ?? '',
      url: json['url']?.toString() ?? '',
      capturedAt: DateTime.tryParse(json['capturedAt']?.toString() ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
      items: rawItems is List<dynamic>
          ? rawItems.map((item) => item.toString()).toList()
          : const [],
    );
  }
}

class GakujoFavoritePage {
  const GakujoFavoritePage({
    required this.title,
    required this.url,
    required this.addedAt,
  });

  final String title;
  final String url;
  final DateTime addedAt;

  String get durableUrl => durableGakujoLink(
        gakujoMessageLinkFor(url),
        GakujoActivityClassifier.categoryFor(url: url, title: title, text: ''),
      );

  Map<String, Object?> toJson() {
    return {
      'title': title,
      'url': durableUrl,
      'addedAt': addedAt.toIso8601String(),
    };
  }

  factory GakujoFavoritePage.fromJson(Map<dynamic, dynamic> json) {
    return GakujoFavoritePage(
      title: json['title']?.toString() ?? '',
      url: json['url']?.toString() ?? '',
      addedAt: DateTime.tryParse(json['addedAt']?.toString() ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
    );
  }
}

class GakujoStarredMessage {
  GakujoStarredMessage({
    required this.keijitype,
    required this.genrecd,
    required this.seqNo,
    required this.title,
    this.genre = '',
    this.sender = '',
    this.period = '',
    this.postedAt = '',
    String body = '',
    required this.starredAt,
  }) : body = body.length > 4000 ? body.substring(0, 4000) : body;

  final String keijitype;
  final String genrecd;
  final String seqNo;
  final String title;
  final String genre;
  final String sender;
  final String period;
  final String postedAt;
  final String body;
  final DateTime starredAt;

  String get id => '$keijitype|$genrecd|$seqNo';

  bool get isValid => [keijitype, genrecd, seqNo]
      .every((value) => RegExp(r'^[0-9]+$').hasMatch(value));

  Map<String, Object?> toJson() => {
        'keijitype': keijitype,
        'genrecd': genrecd,
        'seqNo': seqNo,
        'title': title,
        'genre': genre,
        'sender': sender,
        'period': period,
        'postedAt': postedAt,
        'body': body,
        'starredAt': starredAt.toIso8601String(),
      };

  factory GakujoStarredMessage.fromJson(Map<dynamic, dynamic> json) {
    return GakujoStarredMessage(
      keijitype: json['keijitype']?.toString() ?? '',
      genrecd: json['genrecd']?.toString() ?? '',
      seqNo: json['seqNo']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      genre: json['genre']?.toString() ?? '',
      sender: json['sender']?.toString() ?? '',
      period: json['period']?.toString() ?? '',
      postedAt: json['postedAt']?.toString() ?? '',
      body: json['body']?.toString() ?? '',
      starredAt: DateTime.tryParse(json['starredAt']?.toString() ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
    );
  }
}

class _StorageReadResult<T> {
  const _StorageReadResult.success(this.value, {this.raw}) : isSuccessful = true;

  const _StorageReadResult.failure(this.value)
      : raw = null,
        isSuccessful = false;

  final String? raw;

  final T value;
  final bool isSuccessful;
}

class GakujoActivityStore {
  GakujoActivityStore({
    FlutterSecureStorage? secureStorage,
  }) : _secureStorage = secureStorage ?? SecureStorageFactory.create();

  static const _snapshotsKey = 'more_better_gakujo_activity_snapshots';
  static const _deadlinesKey = 'more_better_gakujo_deadlines';
  static const _notifiedDeadlineKeysKey =
      'more_better_gakujo_notified_deadline_keys';
  static const _favoritesKey = 'more_better_gakujo_favorites';
  static const _starredMessagesKey = 'more_better_gakujo_starred_messages';
  static const _changesKey = 'more_better_gakujo_activity_changes';
  static const _reportListsKey = 'more_better_gakujo_cached_report_lists';
  static const _assignmentsKey = 'more_better_gakujo_assignments';
  static const _wholeAssignmentListKey =
      'more_better_gakujo_whole_assignment_list';
  static const _maxAssignments = 200;
  static const _assignmentRetention = Duration(days: 30);
  // 連絡通知 alone can hold hundreds of dated rows, so they get their own
  // share instead of pushing coursework deadlines out.
  static const _maxDeadlines = 80;
  static const _maxMessageDeadlines = 80;
  static const _maxNotifiedDeadlineKeys = 1000;
  static const _maxFavorites = 30;
  static const _maxStarredMessages = 300;
  static const _maxReportLists = 20;
  static const _deadlineGracePeriod = Duration(days: 7);
  static const _undatedDeadlineRetention = Duration(days: 90);
  static const _reportListRetention = Duration(days: 60);

  final FlutterSecureStorage _secureStorage;
  final _operations = StorageOperationQueue();

  BackupStorageParticipant get favoritesStorage => BackupStorageParticipant(
        _operations, _secureStorage, const [_favoritesKey],
      );

  BackupStorageParticipant get starredMessagesStorage => BackupStorageParticipant(
        _operations, _secureStorage, const [_starredMessagesKey],
      );

  BackupStorageParticipant get backupStorage => BackupStorageParticipant(
        _operations,
        _secureStorage,
        const [
          _deadlinesKey,
          _notifiedDeadlineKeysKey,
          _favoritesKey,
          _starredMessagesKey,
          _reportListsKey,
        ],
      );

  Future<_StorageReadResult<String?>> _readRawValue(String key) async {
    try {
      return _StorageReadResult.success(
        await _secureStorage.read(key: key),
      );
    } on Object {
      // Cached activity data is best-effort. If secure storage is briefly
      // unavailable (e.g. a cold keychain read times out), degrade to no
      // cached data rather than throwing out of a background scan.
      return const _StorageReadResult.failure(null);
    }
  }

  Future<List<GakujoDeadlineEntry>> loadDeadlines() {
    return _enqueue(() async => (await _readDeadlines()).value);
  }

  Future<List<GakujoDeadlineEntry>> loadDeadlinesForBackup() {
    return _enqueue(
      () => _readForBackup(_deadlinesKey, _readDeadlines),
    );
  }

  Future<_StorageReadResult<List<GakujoDeadlineEntry>>> _readDeadlines() {
    return _readList(
      key: _deadlinesKey,
      fromJson: GakujoDeadlineEntry.fromJson,
      retain: (entry) => _isUsefulDeadline(entry) && _isActiveDeadline(entry),
      compare: (a, b) => b.detectedAt.compareTo(a.detectedAt),
      limit: _maxDeadlines + _maxMessageDeadlines,
    );
  }

  /// The newest deadlines within each share, newest first.
  static List<GakujoDeadlineEntry> _capDeadlines(
    Iterable<GakujoDeadlineEntry> newestFirst,
  ) {
    final messages = <GakujoDeadlineEntry>[];
    final others = <GakujoDeadlineEntry>[];
    for (final entry in newestFirst) {
      final share = entry.source == '連絡通知' ? messages : others;
      final limit =
          entry.source == '連絡通知' ? _maxMessageDeadlines : _maxDeadlines;
      if (share.length < limit) {
        share.add(entry);
      }
    }
    return [...others, ...messages]
      ..sort((a, b) => b.detectedAt.compareTo(a.detectedAt));
  }

  Future<Set<String>> loadNotifiedDeadlineKeys() {
    return _enqueue(() async => (await _readNotifiedDeadlineKeys()).value);
  }

  Future<Set<String>> loadNotifiedDeadlineKeysForNotifications() {
    return _enqueue(() async {
      final result = await _readNotifiedDeadlineKeys();
      if (!result.isSuccessful) {
        throw StateError(
          'Failed to read $_notifiedDeadlineKeysKey for notifications',
        );
      }
      return result.value;
    });
  }

  Future<Set<String>> loadNotifiedDeadlineKeysForBackup() {
    return _enqueue(
      () => _readForBackup(_notifiedDeadlineKeysKey, _readNotifiedDeadlineKeys),
    );
  }

  Future<_StorageReadResult<Set<String>>> _readNotifiedDeadlineKeys() async {
    final rawRead = await _readRawValue(_notifiedDeadlineKeysKey);
    if (!rawRead.isSuccessful) {
      return const _StorageReadResult.failure(<String>{});
    }
    final raw = rawRead.value;
    if (raw == null || raw.trim().isEmpty) {
      return _StorageReadResult.success(<String>{}, raw: raw);
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List<dynamic>) {
        return _StorageReadResult.success(<String>{}, raw: raw);
      }
      return _StorageReadResult.success(
        decoded
            .whereType<String>()
            .map((key) => key.trim())
            .where((key) => key.isNotEmpty)
            .map((key) => key.replaceFirstMapped(
                  RegExp(r'^(deadline|notice|schedule)\|([^|]*)\|'),
                  (match) => '${match[1]}|${stableGakujoUrl(match[2]!)}|',
                ))
            .toSet(),
        raw: raw,
      );
    } on Object {
      return _StorageReadResult.success(<String>{}, raw: raw);
    }
  }

  Future<void> addNotifiedDeadlineKeys(Iterable<String> deadlineKeys) {
    final keys = deadlineKeys
        .map((key) => key.trim())
        .where((key) => key.isNotEmpty)
        .toSet();
    return _enqueue(() => _addNotifiedDeadlineKeys(keys));
  }

  Future<void> mergeNotifiedDeadlineKeys(Iterable<String> keys) {
    final remote = keys
        .map((key) => key.trim())
        .where((key) => key.isNotEmpty)
        .toSet();
    return _enqueue(() async {
      final local = await _readNotifiedDeadlineKeys();
      if (!local.isSuccessful) return;
      await _writeNotifiedDeadlineKeys([
        ...remote.where((key) => !local.value.contains(key)),
        ...local.value,
      ]);
    });
  }

  Future<void> replaceNotifiedDeadlineKeys(Iterable<String> deadlineKeys) {
    final keys = deadlineKeys
        .map((key) => key.trim())
        .where((key) => key.isNotEmpty)
        .toSet()
        .toList();
    return _enqueue(() => _writeNotifiedDeadlineKeys(keys));
  }

  Future<void> _addNotifiedDeadlineKeys(Set<String> deadlineKeys) async {
    if (deadlineKeys.isEmpty) {
      return;
    }
    final notifiedRead = await _readNotifiedDeadlineKeys();
    if (!notifiedRead.isSuccessful) {
      return;
    }
    await _writeNotifiedDeadlineKeys([
      ...notifiedRead.value.where((key) => !deadlineKeys.contains(key)),
      ...deadlineKeys,
    ]);
  }

  /// Keeps the newest keys, oldest first. They are not tied to the stored
  /// deadlines: a deadline pushed out of storage and found again on the next
  /// visit must still count as notified, or it is notified once more.
  String _encodeNotifiedDeadlineKeys(List<String> oldestFirst) {
    final kept = oldestFirst.length > _maxNotifiedDeadlineKeys
        ? oldestFirst.sublist(oldestFirst.length - _maxNotifiedDeadlineKeys)
        : oldestFirst;
    return jsonEncode(kept);
  }

  Future<void> _writeNotifiedDeadlineKeys(List<String> oldestFirst) {
    return _secureStorage.write(
      key: _notifiedDeadlineKeysKey,
      value: _encodeNotifiedDeadlineKeys(oldestFirst),
    );
  }

  Future<Map<String, DateTime>> loadNotifiedDeadlineKeysWithTimes() {
    return _enqueue(_readNotifiedDeadlineKeysWithTimes);
  }

  Future<Map<String, DateTime>> _readNotifiedDeadlineKeysWithTimes() async {
    final keys = await _readNotifiedDeadlineKeys();
    if (!keys.isSuccessful) throw StateError('Failed to read notified keys');
    const timeKey = 'more_better_gakujo_notified_deadline_times';
    final raw = await _readRawValue(timeKey);
    if (!raw.isSuccessful) throw StateError('Failed to read notified times');
    final stored = raw.value == null ? <String, dynamic>{} : jsonDecode(raw.value!);
    if (stored is! Map) throw StateError('Invalid notified times');
    final now = DateTime.now().toUtc();
    var index = 0;
    final result = <String, DateTime>{};
    for (final key in keys.value) {
      final value = stored[key];
      final time = value is String ? DateTime.tryParse(value) : null;
      result[key] = time?.toUtc() ?? now.subtract(
        Duration(microseconds: keys.value.length - index),
      );
      index++;
    }
    final encoded = jsonEncode({
      for (final entry in result.entries)
        entry.key: entry.value.toIso8601String(),
    });
    if (raw.value != encoded) await _secureStorage.write(key: timeKey, value: encoded);
    return result;
  }

  Future<void> mergeNotifiedDeadlineKeysWithTimes(Map<String, DateTime> incoming) {
    return _enqueue(() async {
      final local = await _readNotifiedDeadlineKeysWithTimes();
      for (final entry in incoming.entries) {
        final old = local[entry.key];
        if (old == null || entry.value.isBefore(old)) local[entry.key] = entry.value;
      }
      await _writeNotifiedDeadlineKeysWithTimes(local);
    });
  }

  Future<bool> compareAndReplaceNotifiedDeadlineKeysWithTimes(
    Map<String, DateTime> entries, {
    required Map<String, Object?> basedOn,
    void Function()? beforeWrite,
  }) {
    return _enqueue(() async {
      final local = await _readNotifiedDeadlineKeysWithTimes();
      final current = {for (final e in local.entries) e.key: e.value.toUtc().toIso8601String()};
      if (canonicalJson(current) != canonicalJson(basedOn)) return false;
      if (canonicalJson(current) != canonicalJson({
        for (final e in entries.entries) e.key: e.value.toUtc().toIso8601String(),
      })) {
        await _writeNotifiedDeadlineKeysWithTimes(entries, beforeWrite: beforeWrite);
      }
      return true;
    });
  }

  Future<void> _writeNotifiedDeadlineKeysWithTimes(
    Map<String, DateTime> entries, {
    void Function()? beforeWrite,
  }) async {
    final ordered = entries.entries.toList()
      ..sort((a, b) {
        final time = a.value.compareTo(b.value);
        return time != 0 ? time : b.key.compareTo(a.key);
      });
    final kept = ordered.skip(ordered.length > _maxNotifiedDeadlineKeys
        ? ordered.length - _maxNotifiedDeadlineKeys : 0).toList();
    const timeKey = 'more_better_gakujo_notified_deadline_times';
    final previous = await _secureStorage.read(key: timeKey);
    beforeWrite?.call();
    await _secureStorage.write(
      key: timeKey,
      value: jsonEncode({
        for (final e in kept) e.key: e.value.toUtc().toIso8601String(),
      }),
    );
    try {
      beforeWrite?.call();
      await _writeNotifiedDeadlineKeys(kept.map((e) => e.key).toList());
    } on Object {
      if (previous == null) {
        await _secureStorage.delete(key: timeKey);
      } else {
        await _secureStorage.write(key: timeKey, value: previous);
      }
      rethrow;
    }
  }

  Future<bool> compareAndReplaceFavorites(
    List<GakujoFavoritePage> entries, {
    required Map<String, Object?> basedOn,
    void Function()? beforeWrite,
  }) {
    return _enqueue(() async {
      final local = await _readFavorites();
      if (!local.isSuccessful) throw StateError('Failed to read favorites');
      final current = {
        for (final page in local.value)
          page.durableUrl: {'title': page.title, 'addedAt': page.addedAt.toIso8601String()},
      };
      if (canonicalJson(current) != canonicalJson(basedOn)) return false;
      final next = {
        for (final page in entries)
          page.durableUrl: {'title': page.title, 'addedAt': page.addedAt.toIso8601String()},
      };
      if (canonicalJson(current) != canonicalJson(next)) {
        beforeWrite?.call();
        await _replaceFavorites(entries);
      }
      return true;
    });
  }

  Future<List<GakujoFavoritePage>> loadFavorites() {
    return _enqueue(() async => (await _readFavorites()).value);
  }

  Future<List<GakujoStarredMessage>> loadStarredMessages() {
    return _enqueue(() async => (await _readStarredMessages()).value);
  }

  Future<List<GakujoStarredMessage>> loadStarredMessagesForBackup() {
    return _enqueue(
      () => _readForBackup(_starredMessagesKey, _readStarredMessages),
    );
  }

  Future<_StorageReadResult<List<GakujoStarredMessage>>>
      _readStarredMessages() {
    return _readList(
      key: _starredMessagesKey,
      fromJson: GakujoStarredMessage.fromJson,
      retain: (entry) => entry.isValid,
      compare: (a, b) => b.starredAt.compareTo(a.starredAt),
      limit: _maxStarredMessages,
    );
  }

  /// Returns whether the message is starred after this atomic toggle.
  Future<bool> toggleStarredMessage(GakujoStarredMessage message) {
    return _enqueue(() async {
      if (!message.isValid) {
        throw ArgumentError('Invalid message identity');
      }
      final entries = await _readForBackup(
        _starredMessagesKey,
        _readStarredMessages,
      );
      final exists = entries.any((entry) => entry.id == message.id);
      await _replaceStarredMessages([
        if (!exists) message,
        ...entries.where((entry) => entry.id != message.id),
      ]);
      return !exists;
    });
  }

  Future<void> upsertStarredMessage(GakujoStarredMessage message) {
    return _enqueue(() async {
      if (!message.isValid) return;
      final entries = await _readForBackup(
        _starredMessagesKey,
        _readStarredMessages,
      );
      await _replaceStarredMessages([
        message,
        ...entries.where((entry) => entry.id != message.id),
      ]);
    });
  }

  /// A detail visit enriches an existing star without moving it to the top
  /// or recreating one that the student has just removed.
  Future<void> refreshStarredMessage(GakujoStarredMessage detail) {
    return _enqueue(() async {
      final entries = await _readForBackup(
        _starredMessagesKey,
        _readStarredMessages,
      );
      if (!entries.any((entry) => entry.id == detail.id)) return;
      await _replaceStarredMessages([
        for (final entry in entries)
          if (entry.id == detail.id)
            GakujoStarredMessage(
              keijitype: entry.keijitype,
              genrecd: entry.genrecd,
              seqNo: entry.seqNo,
              title: detail.title,
              genre: detail.genre.isEmpty ? entry.genre : detail.genre,
              sender: detail.sender,
              period: detail.period,
              postedAt:
                  detail.postedAt.isEmpty ? entry.postedAt : detail.postedAt,
              body: detail.body,
              starredAt: entry.starredAt,
            )
          else
            entry,
      ]);
    });
  }

  Future<void> removeStarredMessage(String id) {
    return _enqueue(() async {
      final entries = await _readForBackup(
        _starredMessagesKey,
        _readStarredMessages,
      );
      await _replaceStarredMessages(
        entries.where((entry) => entry.id != id).toList(),
      );
    });
  }

  Future<void> replaceStarredMessages(List<GakujoStarredMessage> entries) {
    return _enqueue(() => _replaceStarredMessages(entries));
  }

  /// Keeps a star toggled during the network phase.
  Future<T> transformStarredMessages<T>(
    Future<({List<GakujoStarredMessage> next, T result})> Function(
      List<GakujoStarredMessage> current,
    ) transform, {
    void Function()? beforeWrite,
  }) {
    return _enqueue(() async {
      final current = await _readForBackup(_starredMessagesKey, _readStarredMessages);
      final transformed = await transform(current);
      if (jsonEncode(current.map((e) => e.toJson()).toList()) !=
          jsonEncode(transformed.next.map((e) => e.toJson()).toList())) {
        beforeWrite?.call();
        await _replaceStarredMessages(transformed.next);
      }
      return transformed.result;
    });
  }

  Future<void> _replaceStarredMessages(List<GakujoStarredMessage> entries) {
    final byId = <String, GakujoStarredMessage>{};
    final sorted = entries.where((entry) => entry.isValid).toList()
      ..sort((a, b) => b.starredAt.compareTo(a.starredAt));
    for (final entry in sorted) {
      byId.putIfAbsent(entry.id, () => entry);
    }
    return _writeList(
        _starredMessagesKey, byId.values.take(_maxStarredMessages));
  }

  Future<List<GakujoFavoritePage>> loadFavoritesForBackup() {
    return _enqueue(
      () => _readForBackup(_favoritesKey, _readFavorites),
    );
  }

  Future<_StorageReadResult<List<GakujoFavoritePage>>> _readFavorites() {
    return _readList(
      key: _favoritesKey,
      fromJson: GakujoFavoritePage.fromJson,
      retain: _isUsefulFavorite,
      compare: (a, b) => b.addedAt.compareTo(a.addedAt),
      limit: _maxFavorites,
    );
  }

  Future<List<GakujoCachedReportList>> loadReportLists() {
    return _enqueue(() async => (await _readReportLists()).value);
  }

  Future<List<GakujoCachedReportList>> loadReportListsForBackup() {
    return _enqueue(
      () => _readForBackup(_reportListsKey, _readReportLists),
    );
  }

  Future<_StorageReadResult<List<GakujoCachedReportList>>> _readReportLists() {
    return _readList(
      key: _reportListsKey,
      fromJson: GakujoCachedReportList.fromJson,
      retain: (reportList) =>
          _isUsefulReportList(reportList) && _isRecentReportList(reportList),
      compare: (a, b) => b.capturedAt.compareTo(a.capturedAt),
      limit: _maxReportLists,
    );
  }

  Future<void> deleteRetiredData() => _enqueue(() => _deleteRetiredData());

  Future<void> _deleteRetiredData({bool bestEffort = false}) async {
    Object? firstError;
    StackTrace? firstStackTrace;
    for (final key in [_snapshotsKey, _changesKey]) {
      try {
        await _secureStorage.delete(key: key);
      } on Object catch (error, stackTrace) {
        firstError ??= error;
        firstStackTrace ??= stackTrace;
        developer.log('Failed to delete retired activity data',
            name: 'MoreBetterGakujo', error: error, stackTrace: stackTrace);
      }
    }
    if (!bestEffort && firstError != null) {
      Error.throwWithStackTrace(firstError, firstStackTrace!);
    }
  }

  Future<void> compact() {
    return _enqueue(_compact);
  }

  Future<void> _compact() async {
    await _deleteRetiredData(bestEffort: true);
    await _compactList(_deadlinesKey, _readDeadlines);
    await _compactNotifiedDeadlineKeys();
    await _compactList(_favoritesKey, _readFavorites);
    await _compactList(_starredMessagesKey, _readStarredMessages);
    await _compactList(_reportListsKey, _readReportLists);
    await _compactList(_assignmentsKey, _readAssignments);
  }

  Future<void> _compactNotifiedDeadlineKeys() async {
    final notifiedRead = await _readNotifiedDeadlineKeys();
    if (!notifiedRead.isSuccessful || notifiedRead.raw == null) return;
    final encoded = _encodeNotifiedDeadlineKeys(notifiedRead.value.toList());
    if (encoded != notifiedRead.raw) {
      await _secureStorage.write(key: _notifiedDeadlineKeysKey, value: encoded);
    }
  }

  Future<List<GakujoDeadlineEntry>> mergeDeadlines(
    List<GakujoDeadlineEntry> nextEntries, {
    List<String>? unreadMessageUrls,
  }) {
    return _enqueue(() => _mergeDeadlines(nextEntries, unreadMessageUrls));
  }

  static String? _messageSeqNo(String url) {
    final seqNo = Uri.tryParse(url)?.queryParameters['seqNo']?.trim();
    return seqNo == null || seqNo.isEmpty ? null : seqNo;
  }

  Future<List<GakujoDeadlineEntry>> _mergeDeadlines(
    List<GakujoDeadlineEntry> nextEntries,
    List<String>? unreadMessageUrls,
  ) async {
    final deadlineRead = await _readDeadlines();
    if (!deadlineRead.isSuccessful) {
      return const [];
    }
    // Null means the unread fetch was skipped or failed. A fetch at the
    // 60-row cap cannot prove that an absent cached message has been read,
    // and an empty one may be an error page parsed as an empty list.
    final unread = unreadMessageUrls != null &&
            unreadMessageUrls.isNotEmpty &&
            unreadMessageUrls.length < 60
        ? {
            for (final url in unreadMessageUrls)
              ?_messageSeqNo(url),
          }
        : null;
    final entries = <String, GakujoDeadlineEntry>{
      for (final entry in deadlineRead.value)
        if (_isUsefulDeadline(entry)) entry.storageKey: entry,
    };
    if (unread != null && unread.isNotEmpty) {
      // A message read on the web keeps its dates but is not announced later.
      // Only entries that name their message can be proven read.
      final notifiedRead = await _readNotifiedDeadlineKeys();
      if (notifiedRead.isSuccessful) {
        final alreadyNotified = {
          ...notifiedRead.value,
          for (final key in notifiedRead.value)
            ?gakujoLegacyMessageNotificationKey(key),
        };
        await _addNotifiedDeadlineKeys({
          for (final entry in entries.values)
            if (entry.source == '連絡通知' && !alreadyNotified.contains(entry.key))
              if (_messageSeqNo(entry.url) case final seqNo?)
                if (!unread.contains(seqNo))
                  if (gakujoMessageNotificationKey(entry.url) case final key?)
                    if (!alreadyNotified.contains(key)) key,
        });
      }
    }
    final merged = <String, GakujoDeadlineEntry>{
      for (final entry in _reconcileDeadlineEntries([
        ...entries.values,
        ...nextEntries.where(_isUsefulDeadline).where(_isActiveDeadline),
      ]))
        entry.storageKey: entry,
    };
    final newEntries = [
      for (final entry in merged.values)
        if (!entries.containsKey(entry.storageKey)) entry,
    ];
    final sorted = merged.values.toList()
      ..sort((a, b) => b.detectedAt.compareTo(a.detectedAt));
    final capped = _capDeadlines(sorted);
    if (jsonEncode(capped.map((entry) => entry.toJson()).toList()) !=
        jsonEncode(deadlineRead.value.map((entry) => entry.toJson()).toList())) {
      await _writeList(_deadlinesKey, capped);
    }
    return newEntries;
  }

  /// Uses the same retention rules as the replacement writers, before import.
  bool retainsBackupEntry(Object entry) => switch (entry) {
        final GakujoDeadlineEntry value =>
          _isUsefulDeadline(value) && _isActiveDeadline(value),
        final GakujoFavoritePage value => _isUsefulFavorite(value),
        final GakujoStarredMessage value => value.isValid,
        final GakujoCachedReportList value =>
          _isUsefulReportList(value) && _isRecentReportList(value),
        _ => false,
      };

  Future<void> replaceDeadlines(List<GakujoDeadlineEntry> entries) {
    return _enqueue(() => _replaceDeadlines(entries));
  }

  Future<void> _replaceDeadlines(List<GakujoDeadlineEntry> entries) {
    final compacted = entries
        .where(_isUsefulDeadline)
        .where(_isActiveDeadline)
        .toList()
      ..sort((a, b) => b.detectedAt.compareTo(a.detectedAt));
    return _writeList(
      _deadlinesKey,
      _capDeadlines(compacted),
    );
  }

  Future<void> clearDeadlines() {
    return _enqueue(
      () => _secureStorage.delete(key: _deadlinesKey),
    );
  }

  Future<void> clearNotifiedDeadlineTimes() {
    return _enqueue(
      () => _secureStorage.delete(key: 'more_better_gakujo_notified_deadline_times'),
    );
  }

  /// Assignments from the レポート・小テスト list, newest closing time first.
  Future<List<GakujoAssignment>> loadAssignments() {
    return _enqueue(() async => (await _readAssignments()).value);
  }

  /// Null means the store could not be read, rather than a confirmed empty list.
  Future<List<GakujoAssignment>?> loadAssignmentsIfAvailable() {
    return _enqueue(() async {
      final result = await _readAssignments();
      return result.isSuccessful ? result.value : null;
    });
  }

  Future<bool> assignmentsAreWholeList() {
    return _enqueue(() async =>
        (await _readRawValue(_wholeAssignmentListKey)).value == 'true');
  }

  Future<_StorageReadResult<List<GakujoAssignment>>> _readAssignments() {
    return _readList(
      key: _assignmentsKey,
      fromJson: (json) => GakujoAssignment.fromJson(json) ?? _droppedAssignment,
      retain: (assignment) =>
          !identical(assignment, _droppedAssignment) &&
          assignment.dueAt.isAfter(
            DateTime.now().subtract(_assignmentRetention),
          ),
      compare: (a, b) => b.dueAt.compareTo(a.dueAt),
      limit: _maxAssignments,
    );
  }

  /// Replaces stored assignments with the ones just read from the list. The
  /// list may be paged, so assignments not on this page are kept, unless
  /// [isWholeList]: then one still open but no longer listed was withdrawn
  /// and is dropped, so it is not reminded of.
  Future<void> mergeAssignments(
    Iterable<GakujoAssignment> assignments, {
    bool isWholeList = false,
    DateTime? wholeListCapturedAt,
  }) {
    final next = assignments.toList();
    // An empty whole list still drops the assignments no longer open.
    if (next.isEmpty && !isWholeList) {
      return Future<void>.value();
    }
    return _enqueue(() async {
      final read = await _readAssignments();
      if (!read.isSuccessful) {
        return;
      }
      final now = DateTime.now();
      // A page opened while a background request was running may already
      // have supplied fresher submission statuses or newly added rows.
      bool observedLater(GakujoAssignment stored, DateTime incoming) =>
          !stored.capturedAt.isAfter(now) && stored.capturedAt.isAfter(incoming);
      final complete = isWholeList &&
          (wholeListCapturedAt == null ||
              !read.value.any((a) => observedLater(a, wholeListCapturedAt)));
      final byId = <String, GakujoAssignment>{};
      for (final assignment in next) {
        final id = assignment.id;
        final previous = byId[id];
        if (previous == null || !observedLater(previous, assignment.capturedAt)) {
          byId[id] = assignment;
        }
      }
      for (final assignment in read.value) {
        final id = assignment.id;
        final incoming = byId[id];
        if (incoming == null
            ? !complete || !assignment.dueAt.isAfter(now)
            : observedLater(assignment, incoming.capturedAt)) {
          byId[id] = assignment;
        }
      }
      final sorted = byId.values.toList()
        ..sort((a, b) => b.dueAt.compareTo(a.dueAt));
      if (complete) {
        final deadlines = await _readDeadlines();
        if (!deadlines.isSuccessful) {
          return;
        }
        late final previous = GakujoAssignmentIndex(read.value);
        late final current = GakujoAssignmentIndex(sorted);
        GakujoAssignment? match(
          GakujoDeadlineEntry entry,
          GakujoAssignmentIndex index,
        ) =>
            findAssignment(
              index.forTitle(entry.assignment),
              title: entry.assignment,
              course: entry.course,
              courseCode: entry.courseCode,
              kind: entry.assignmentKind,
            );
        // Only a whole list proves a removal. Unrelated schedule entries
        // and messages must survive, even if they name no assignment.
        bool keepDeadline(GakujoDeadlineEntry entry) {
          final tiedToList = entry.source == 'レポート・小テスト' ||
              (entry.source == 'スケジュール' && match(entry, previous) != null);
          return !tiedToList || match(entry, current) != null;
        }

        await _writeChangedList(
          _deadlinesKey, deadlines.value.where(keepDeadline), deadlines.raw,
        );
      }
      final retained = sorted.reversed
          .where((assignment) => assignment.dueAt.isAfter(now))
          .followedBy(
            sorted.where((assignment) => !assignment.dueAt.isAfter(now)),
          );
      await _writeChangedList(_assignmentsKey, retained.take(_maxAssignments), read.raw);
      await _secureStorage.write(
        key: _wholeAssignmentListKey,
        // A capped cache cannot prove that an unmatched entry was withdrawn.
        value: (complete && sorted.length <= _maxAssignments).toString(),
      );
    });
  }

  Future<void> addFavorite(GakujoFavoritePage page) {
    return _enqueue(() => _addFavorite(page));
  }

  Future<void> _addFavorite(GakujoFavoritePage page) async {
    if (!_isUsefulFavorite(page)) {
      return;
    }
    final favoriteRead = await _readFavorites();
    if (!favoriteRead.isSuccessful) {
      throw StateError('Failed to read favorites');
    }
    await _saveRecentPage(
      _favoritesKey, favoriteRead, page, _maxFavorites,
      urlOf: (favorite) => favorite.durableUrl,
      dateOf: (favorite) => favorite.addedAt,
    );
  }

  Future<void> replaceFavorites(List<GakujoFavoritePage> favorites) {
    return _enqueue(() => _replaceFavorites(favorites));
  }

  Future<void> _replaceFavorites(List<GakujoFavoritePage> favorites) {
    final compacted = favorites.where(_isUsefulFavorite).toList()
      ..sort((a, b) => b.addedAt.compareTo(a.addedAt));
    return _writeList(
      _favoritesKey,
      compacted.take(_maxFavorites),
    );
  }

  Future<void> removeFavorite(String url) {
    return _enqueue(() => _removeFavorite(url));
  }

  Future<void> _removeFavorite(String url) async {
    final favoriteRead = await _readFavorites();
    if (!favoriteRead.isSuccessful) {
      throw StateError('Failed to read favorites');
    }
    final favorites = favoriteRead.value;
    await _writeList(
      _favoritesKey,
      favorites.where((favorite) => favorite.url != url).toList(),
    );
  }

  Future<void> saveReportList(GakujoCachedReportList reportList) {
    return _enqueue(() => _saveReportList(reportList));
  }

  Future<void> _saveReportList(GakujoCachedReportList reportList) async {
    if (!_isUsefulReportList(reportList) || !_isRecentReportList(reportList)) {
      return;
    }
    final reportListRead = await _readReportLists();
    if (!reportListRead.isSuccessful) {
      return;
    }
    await _saveRecentPage(
      _reportListsKey, reportListRead, reportList, _maxReportLists,
      urlOf: (entry) => entry.url,
      dateOf: (entry) => entry.capturedAt,
    );
  }

  Future<void> _saveRecentPage<T extends Object>(
    String key,
    _StorageReadResult<List<T>> read,
    T page,
    int limit, {
    required String Function(T) urlOf,
    required DateTime Function(T) dateOf,
  }) async {
    // Reads are newest first. A delayed observation must not replace a newer
    // copy or push a more recent page out of a full list.
    final date = dateOf(page);
    if (read.value.length >= limit && date.isBefore(dateOf(read.value.last))) {
      return;
    }
    final url = urlOf(page);
    final pages = <T>[];
    for (final entry in read.value) {
      if (urlOf(entry) != url) {
        pages.add(entry);
      } else if (dateOf(entry).isAfter(date)) {
        return;
      }
    }
    final index = pages.indexWhere((entry) => !dateOf(entry).isAfter(date));
    pages.insert(index < 0 ? pages.length : index, page);
    await _writeChangedList(key, pages.take(limit), read.raw);
  }

  Future<void> replaceReportLists(List<GakujoCachedReportList> reportLists) {
    return _enqueue(() => _replaceReportLists(reportLists));
  }

  Future<void> _replaceReportLists(
    List<GakujoCachedReportList> reportLists,
  ) {
    final compacted = reportLists
        .where(_isUsefulReportList)
        .where(_isRecentReportList)
        .toList()
      ..sort((a, b) => b.capturedAt.compareTo(a.capturedAt));
    return _writeList(
      _reportListsKey,
      compacted.take(_maxReportLists),
    );
  }

  Future<void> clearReportLists() {
    return _enqueue(() async {
      await _secureStorage.delete(key: _reportListsKey);
      // Assignments are read from the same list.
      await _secureStorage.delete(key: _assignmentsKey);
      await _secureStorage.delete(key: _wholeAssignmentListKey);
    });
  }

  bool _isUsefulDeadline(GakujoDeadlineEntry entry) {
    const supportedKinds = {'deadline', 'notice', 'schedule'};
    final title = entry.title.trim();
    return entry.source != '成績' &&
        title != '☆' &&
        title != '★' &&
        entry.url.trim().isNotEmpty &&
        entry.dueText.trim().isNotEmpty &&
        supportedKinds.contains(entry.kind) &&
        !GakujoDatedActivity.isScheduleCalendarRow(entry.dueText);
  }

  bool _isUsefulFavorite(GakujoFavoritePage page) {
    return page.url.trim().isNotEmpty && page.title.trim().isNotEmpty;
  }

  bool _isUsefulReportList(GakujoCachedReportList reportList) {
    return reportList.url.trim().isNotEmpty &&
        reportList.title.trim().isNotEmpty &&
        reportList.items.any((item) => item.trim().isNotEmpty);
  }

  /// Whether the date in [entry] has already passed. Deadlines are kept for
  /// a while afterwards, but telling about one then is no help.
  bool isDeadlinePassed(GakujoDeadlineEntry entry, {DateTime? now}) {
    final current = now ?? DateTime.now();
    final dueAt = _deadlineDueAt(entry.dueText, detectedAt: entry.detectedAt);
    return dueAt != null && !dueAt.isAfter(current);
  }

  bool _isActiveDeadline(GakujoDeadlineEntry entry) {
    final now = DateTime.now();
    final detectedAt = entry.detectedAt.toLocal();
    final hasTrustworthyDetection =
        detectedAt.millisecondsSinceEpoch != 0 && !detectedAt.isAfter(now);
    final anchor = hasTrustworthyDetection ? detectedAt : now;
    final dueAt = _deadlineDueAt(entry.dueText, detectedAt: anchor);
    if (dueAt == null) {
      return entry.detectedAt.isAfter(now.subtract(_undatedDeadlineRetention));
    }
    return dueAt.add(_deadlineGracePeriod).isAfter(now);
  }

  bool _isRecentReportList(GakujoCachedReportList reportList) {
    return reportList.capturedAt
        .isAfter(DateTime.now().subtract(_reportListRetention));
  }

  DateTime? _deadlineDueAt(String text, {required DateTime detectedAt}) {
    DateTime? deadlineDateTime(
      int year,
      int month,
      int day,
      int hour,
      int minute,
    ) {
      if (hour == 24) {
        if (minute != 0) {
          return null;
        }
        return _strictDateTime(year, month, day, 0, 0)
            ?.add(const Duration(days: 1));
      }
      return _strictDateTime(year, month, day, hour, minute);
    }

    final normalizedWithSeparators = GakujoDatedActivity.normalizeDateText(text)
        .replaceAllMapped(RegExp(r'令和([0-9]{1,2})年'), (match) {
          final reiwaYear = int.tryParse(match.group(1) ?? '');
          if (reiwaYear == null) {
            return match.group(0) ?? '';
          }
          return '${2018 + reiwaYear}年';
        })
        .replaceAll(RegExp(r'[（(][月火水木金土日][）)]'), ' ')
        .replaceAll('年', '/')
        .replaceAll('月', '/')
        .replaceAll('日', ' ')
        .replaceAllMapped(
          RegExp(r'(午前|午後)\s*(1[0-2]|0?[1-9])(?=:|時)'),
          (match) =>
              '${int.parse(match.group(2)!) % 12 + (match.group(1) == '午後' ? 12 : 0)}',
        )
        .replaceAllMapped(
          RegExp(r'([0-9]{1,2})時(?:([0-9]{1,2})分)?'),
          (match) =>
              '${match.group(1)}:${(match.group(2) ?? '00').padLeft(2, '0')}',
        )
        .replaceAllMapped(
          RegExp(r'(?<![0-9])([0-9]{4})-([0-9]{1,2})-([0-9]{1,2})(?![0-9])'),
          (match) => '${match.group(1)}/${match.group(2)}/${match.group(3)}',
        );
    // Keep offsets identical while preserving separators for closing times.
    final normalized = normalizedWithSeparators.replaceAll(
      RegExp(r'[～〜-]'),
      ' ',
    );

    DateTime withClosingTime(
      DateTime opening,
      int year,
      int month,
      int day,
      int matchEnd,
    ) {
      final closingTime = RegExp(
        r'^\s*(?:[～〜~-]|から)\s*([0-9]{1,2}):([0-9]{2})(?![0-9])',
      ).firstMatch(normalizedWithSeparators.substring(matchEnd));
      if (closingTime == null) {
        return opening;
      }
      final closing = deadlineDateTime(
        year,
        month,
        day,
        int.parse(closingTime.group(1)!),
        int.parse(closingTime.group(2)!),
      );
      return closing != null && closing.isAfter(opening) ? closing : opening;
    }

    final fullDate = RegExp(
      r'((?:20)?[0-9]{2})[/.]([0-9]{1,2})[/.]([0-9]{1,2})(?![0-9]|\.[0-9])(?:\s*([0-9]{1,2}):([0-9]{2}))?',
    );
    final monthAndDayPattern = RegExp(
      r'(^|[^0-9.])([0-9]{1,2})[/.]([0-9]{1,2})(?![0-9]|\.[0-9])(?:\s*([0-9]{1,2}):([0-9]{2}))?',
    );
    final fullDateMatches = fullDate.allMatches(normalized).toList();
    if (fullDateMatches.isNotEmpty) {
      final fullDate = fullDateMatches.last;
      final rawYear = int.tryParse(fullDate.group(1) ?? '');
      final month = int.tryParse(fullDate.group(2) ?? '');
      final day = int.tryParse(fullDate.group(3) ?? '');
      if (rawYear != null && month != null && day != null) {
        final year = rawYear < 100 ? rawYear + 2000 : rawYear;
        final hour = int.tryParse(fullDate.group(4) ?? '') ?? 23;
        final minute = int.tryParse(fullDate.group(5) ?? '') ?? 59;
        final fullDateDueAt = deadlineDateTime(
          year,
          month,
          day,
          hour,
          minute,
        );
        if (fullDateDueAt != null) {
          final trailingMonthAndDayMatches =
              monthAndDayPattern.allMatches(normalized, fullDate.end).toList();
          if (trailingMonthAndDayMatches.isNotEmpty) {
            final trailingMonthAndDay = trailingMonthAndDayMatches.last;
            final trailingMonth = int.tryParse(
              trailingMonthAndDay.group(2) ?? '',
            );
            final trailingDay = int.tryParse(
              trailingMonthAndDay.group(3) ?? '',
            );
            if (trailingMonth != null && trailingDay != null) {
              final trailingHour =
                  int.tryParse(trailingMonthAndDay.group(4) ?? '') ?? 23;
              final trailingMinute =
                  int.tryParse(trailingMonthAndDay.group(5) ?? '') ?? 59;
              final sameYearDueAt = deadlineDateTime(
                year,
                trailingMonth,
                trailingDay,
                trailingHour,
                trailingMinute,
              );
              if (sameYearDueAt != null) {
                if (sameYearDueAt.isBefore(fullDateDueAt)) {
                  return deadlineDateTime(
                        year + 1,
                        trailingMonth,
                        trailingDay,
                        trailingHour,
                        trailingMinute,
                      ) ??
                      fullDateDueAt;
                }
                return sameYearDueAt;
              }
            }
          } else {
            return withClosingTime(
              fullDateDueAt,
              year,
              month,
              day,
              fullDate.end,
            );
          }
          return fullDateDueAt;
        }
      }
    }

    final monthAndDayMatches =
        monthAndDayPattern.allMatches(normalized).toList();
    if (monthAndDayMatches.isEmpty) {
      return null;
    }
    final monthAndDay = monthAndDayMatches.last;
    final month = int.tryParse(monthAndDay.group(2) ?? '');
    final day = int.tryParse(monthAndDay.group(3) ?? '');
    if (month == null || day == null) {
      return null;
    }
    final hour = int.tryParse(monthAndDay.group(4) ?? '') ?? 23;
    final minute = int.tryParse(monthAndDay.group(5) ?? '') ?? 59;
    final detectedYear = japanWallClock(detectedAt).year;
    DateTime? dueAt;
    var dueYear = detectedYear;
    for (final year in [detectedYear - 1, detectedYear, detectedYear + 1]) {
      final candidate = deadlineDateTime(year, month, day, hour, minute);
      if (candidate != null &&
          (dueAt == null ||
              candidate.difference(detectedAt).abs() <
                  dueAt.difference(detectedAt).abs())) {
        dueAt = candidate;
        dueYear = year;
      }
    }
    return dueAt == null
        ? null
        : withClosingTime(dueAt, dueYear, month, day, monthAndDay.end);
  }

  DateTime? _strictDateTime(
    int year,
    int month,
    int day,
    int hour,
    int minute,
  ) {
    final parsed = DateTime.utc(year, month, day, hour, minute);
    if (parsed.year != year ||
        parsed.month != month ||
        parsed.day != day ||
        parsed.hour != hour ||
        parsed.minute != minute) {
      return null;
    }
    // Gakujo's date text is always Japan time, regardless of the device zone.
    return parsed.subtract(const Duration(hours: 9));
  }

  Future<_StorageReadResult<List<T>>> _readList<T extends Object>({
    required String key,
    required T Function(Map<dynamic, dynamic>) fromJson,
    required bool Function(T) retain,
    required int Function(T, T) compare,
    required int limit,
  }) async {
    final rawRead = await _readRawValue(key);
    if (!rawRead.isSuccessful) {
      return _StorageReadResult.failure(<T>[]);
    }
    final values =
        decodeStoredJsonList(rawRead.value, fromJson).where(retain).toList()
      ..sort(compare);
    return _StorageReadResult.success(
      values.take(limit).toList(),
      raw: rawRead.value,
    );
  }

  Future<T> _readForBackup<T>(
    String key,
    Future<_StorageReadResult<T>> Function() read,
  ) async {
    final result = await read();
    if (!result.isSuccessful) {
      throw StateError('Failed to read $key for backup');
    }
    return result.value;
  }

  Future<void> _compactList<T extends Object>(
    String key,
    Future<_StorageReadResult<List<T>>> Function() read,
  ) async {
    final result = await read();
    if (!result.isSuccessful || result.raw == null) return;
    await _writeChangedList(key, result.value, result.raw);
  }

  Future<void> _writeChangedList(
    String key,
    Iterable<Object> values,
    String? previous,
  ) async {
    final encoded = jsonEncode(values is List ? values : values.toList());
    if (encoded != (previous ?? '[]')) {
      await _secureStorage.write(key: key, value: encoded);
    }
  }

  Future<void> _writeList(String key, Iterable<Object> values) {
    return _secureStorage.write(key: key, value: jsonEncode(values.toList()));
  }

  Future<T> _enqueue<T>(Future<T> Function() operation) {
    return _operations.run(operation);
  }
}

final _droppedAssignment = GakujoAssignment(
  kind: '',
  title: '',
  status: '',
  course: '',
  dueAt: DateTime.fromMillisecondsSinceEpoch(0),
  capturedAt: DateTime.fromMillisecondsSinceEpoch(0),
);
