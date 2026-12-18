import 'package:morebettergakujo_flutter/src/gakujo_activity_store.dart';
import 'package:morebettergakujo_flutter/src/gakujo_assignment.dart';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:test/test.dart';

import 'support/delayed_memory_secure_storage.dart';

class _CountedAssignment extends GakujoAssignment {
  _CountedAssignment(int number, DateTime now)
      : super(
          kind: 'レポート',
          title: '課題 $number',
          status: '未提出',
          course: '講義',
          dueAt: now.add(const Duration(days: 1)),
          capturedAt: now,
        );

  int identityReads = 0;

  @override
  String get notificationId {
    identityReads++;
    return super.notificationId;
  }
}

void main() {
  test('loadDeadlines anchors year-less due dates to their capture time',
      () async {
    const deadlinesKey = 'more_better_gakujo_deadlines';
    final now = DateTime.now();
    final tomorrow = now.add(const Duration(days: 1));
    final futureDue = tomorrow.month == DateTime.february && tomorrow.day == 29
        ? tomorrow.add(const Duration(days: 1))
        : tomorrow;
    final explicitFutureDue = now.add(const Duration(days: 365));
    final rangeStart = DateTime(now.year, now.month);
    final rangeEnd = now.add(const Duration(days: 10));
    final oldDetection = now.subtract(const Duration(days: 365));
    final futureDetection = now.add(const Duration(days: 365));
    final rangeDetection = now.subtract(const Duration(days: 120));
    final expiredYearLessDue = now.subtract(const Duration(days: 8));
    String twoDigits(int value) => value.toString().padLeft(2, '0');
    String monthDay(DateTime value) =>
        '${twoDigits(value.month)}/${twoDigits(value.day)}';
    String fullDate(DateTime value) => '${value.year}/${monthDay(value)}';

    FlutterSecureStorage.setMockInitialValues({
      deadlinesKey: jsonEncode([
        {
          'title': 'Stale captured year-less deadline',
          'url': 'https://gakujo.example/report-stale-capture',
          'dueText': '${monthDay(futureDue)} 23:59',
          'detectedAt': oldDetection.toIso8601String(),
          'kind': 'deadline',
        },
        {
          'title': 'Fresh year-less deadline',
          'url': 'https://gakujo.example/report-fresh-capture',
          'dueText': '${monthDay(futureDue)} 23:59',
          'detectedAt': now.toIso8601String(),
          'kind': 'deadline',
        },
        {
          'title': 'Explicit-year future deadline',
          'url': 'https://gakujo.example/report-explicit-future',
          'dueText': '${fullDate(explicitFutureDue)} 23:59',
          'detectedAt': oldDetection.toIso8601String(),
          'kind': 'deadline',
        },
        {
          'title': 'Year-less range',
          'url': 'https://gakujo.example/report-year-less-range',
          'dueText': '${monthDay(rangeStart)}～${monthDay(rangeEnd)} 17:00',
          'detectedAt': rangeDetection.toIso8601String(),
          'kind': 'deadline',
        },
        {
          'title': 'Legacy missing capture time',
          'url': 'https://gakujo.example/report-legacy-capture',
          'dueText': '${monthDay(futureDue)} 23:59',
          'kind': 'deadline',
        },
        if (expiredYearLessDue.year == now.year)
          {
            'title': 'Future capture timestamp',
            'url': 'https://gakujo.example/report-future-capture',
            'dueText': '${monthDay(expiredYearLessDue)} 00:00',
            'detectedAt': futureDetection.toIso8601String(),
            'kind': 'deadline',
          },
      ]),
    });

    final deadlines = await GakujoActivityStore().loadDeadlines();

    expect(
      deadlines.map((entry) => entry.title),
      unorderedEquals([
        'Fresh year-less deadline',
        'Explicit-year future deadline',
        'Year-less range',
        'Legacy missing capture time',
      ]),
    );
  });

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  test('whole-list reconciliation only checks identities of matching titles', () async {
    final store = GakujoActivityStore();
    final now = DateTime.now().toUtc();
    final rows = List.generate(40, (i) => _CountedAssignment(i, now));
    await store.mergeDeadlines(deadlineEntriesForAssignments(
      rows, url: 'https://gakujo.example/report', detectedAt: now,
    ));
    for (final row in rows) {
      row.identityReads = 0;
    }
    await store.mergeAssignments(rows, isWholeList: true);
    expect(await store.loadDeadlines(), hasLength(rows.length));
    expect(rows.fold<int>(0, (sum, row) => sum + row.identityReads),
        lessThanOrEqualTo(rows.length * 4));
  });

  test('a delayed list cannot undo a newer submission', () async {
    final store = GakujoActivityStore();
    final now = DateTime.now().toUtc();
    GakujoAssignment row(String status, int minutes) => GakujoAssignment(
      kind: '小テスト',
      title: '第1回',
      status: status,
      course: '講義',
      dueAt: now.add(const Duration(days: 1)),
      capturedAt: now.subtract(Duration(minutes: minutes)),
    );
    await store.mergeAssignments([row('提出済', 1)]);
    await store.mergeAssignments([row('未提出', 2)], isWholeList: true);
    expect((await store.loadAssignments()).single.isSubmitted, isTrue);
    await store.mergeAssignments([row('未提出', 0)]);
    expect((await store.loadAssignments()).single.isSubmitted, isFalse);
  });

  test('a slow empty refresh cannot remove a more recent assignment', () async {
    final store = GakujoActivityStore();
    final now = DateTime.now().toUtc();
    final row = _CountedAssignment(1, now);
    await store.mergeAssignments([row]);
    await store.mergeAssignments(
      const [],
      isWholeList: true,
      wholeListCapturedAt: now.subtract(const Duration(minutes: 1)),
    );
    expect((await store.loadAssignments()).single.id, row.id);
    expect(await store.assignmentsAreWholeList(), isFalse);
    await store.mergeAssignments(const [], isWholeList: true, wholeListCapturedAt: now);
    expect(await store.loadAssignments(), isEmpty);
  });

  test('a device clock correction allows fresh assignment updates', () async {
    final store = GakujoActivityStore();
    final now = DateTime.now().toUtc();
    final future = _CountedAssignment(1, now.add(const Duration(days: 10)));
    await store.mergeAssignments([future]);
    final current = _CountedAssignment(1, now);
    await store.mergeAssignments([current], isWholeList: true, wholeListCapturedAt: now);
    expect((await store.loadAssignments()).single.dueAt, current.dueAt);
  });

  test('assignment cache keeps the nearest 200 future deadlines', () async {
    final now = DateTime.now().toUtc();
    final assignments = List.generate(
      201,
      (index) => GakujoAssignment(
        kind: 'レポート',
        title: '課題 $index',
        status: '未提出',
        course: '講義',
        dueAt: now.add(Duration(days: index + 1)),
        capturedAt: now,
      ),
    );
    final store = GakujoActivityStore();
    await store.mergeAssignments(assignments);

    final cached = await GakujoActivityStore().loadAssignments();
    expect(cached, hasLength(200));
    expect(cached.map((item) => item.id), contains(assignments.first.id));
    expect(cached.map((item) => item.id), isNot(contains(assignments.last.id)));
    await store.mergeAssignments(assignments, isWholeList: true);
    expect(await store.assignmentsAreWholeList(), isFalse);
    await store.mergeAssignments(assignments.take(200), isWholeList: true);
    expect(await store.assignmentsAreWholeList(), isTrue);
  });

  test(
    'assignment cache fills spare capacity with the latest past deadline',
    () async {
      final now = DateTime.now().toUtc();
      GakujoAssignment assignmentDueIn(int days) => GakujoAssignment(
        kind: 'レポート',
        title: '課題 $days',
        status: '未提出',
        course: '講義',
        dueAt: now.add(Duration(days: days)),
        capturedAt: now,
      );
      final future = List.generate(199, (index) => assignmentDueIn(index + 1));
      final recent = assignmentDueIn(-1);
      final older = assignmentDueIn(-2);
      final store = GakujoActivityStore();
      await store.mergeAssignments([older, ...future, recent]);

      final cached = await store.loadAssignments();
      expect(
        cached.map((item) => item.id),
        unorderedEquals([...future, recent].map((item) => item.id)),
      );
    },
  );

  test('queued deadline union retains concurrently added keys', () async {
    final store = GakujoActivityStore();
    await store.addNotifiedDeadlineKeys(['old']);
    await Future.wait([
      store.addNotifiedDeadlineKeys(['concurrent']),
      store.mergeNotifiedDeadlineKeys(['remote']),
    ]);
    expect(await store.loadNotifiedDeadlineKeys(), {'old', 'concurrent', 'remote'});
  });

  test('deadline entry key is stable', () {
    final entry = GakujoDeadlineEntry(
      title: '課題',
      url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/campusportal.do',
      dueText: '提出期限 2099/07/01 17:00',
      detectedAt: DateTime.utc(2026, 6, 26),
    );

    expect(entry.key, contains('提出期限 2099/07/01 17:00'));
    expect(GakujoDeadlineEntry.fromJson(entry.toJson()).key, entry.key);
  });

  test('dated activity entries preserve notice and schedule kinds', () {
    final notice = GakujoDeadlineEntry(
      title: '奨学金説明会',
      url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/keiji',
      dueText: '奨学金説明会を2099/07/01に開催します',
      detectedAt: DateTime.utc(2026, 6, 26),
      kind: 'schedule',
    );
    final restored = GakujoDeadlineEntry.fromJson(notice.toJson());

    expect(restored.kind, 'schedule');
    expect(restored.isDeadline, isFalse);
    expect(restored.key, contains('schedule'));
  });

  test('cached report lists round-trip through json', () {
    final capturedAt = DateTime.utc(2026, 6, 26, 14);
    final reportList = GakujoCachedReportList(
      title: 'レポート',
      url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/report',
      capturedAt: capturedAt,
      items: const ['課題A 提出期限 2099/07/01'],
    );

    final restored = GakujoCachedReportList.fromJson(reportList.toJson());

    expect(restored.title, 'レポート');
    expect(restored.url, reportList.url);
    expect(restored.capturedAt, capturedAt);
    expect(restored.items, ['課題A 提出期限 2099/07/01']);
  });

  test('favorite page round-trips through json', () {
    final addedAt = DateTime.utc(2026, 6, 26, 11);
    final favorite = GakujoFavoritePage(
      title: '成績',
      url:
          'https://gakujo.iess.niigata-u.ac.jp/campusweb/campusportal.do?page=main&tabId=si',
      addedAt: addedAt,
    );

    final restored = GakujoFavoritePage.fromJson(favorite.toJson());

    expect(restored.title, '成績');
    expect(restored.url, favorite.url);
    expect(restored.addedAt, addedAt);
  });

  test('favorites persist durable links across flow visits',
      () async {
    const base = 'https://gakujo.iess.niigata-u.ac.jp/campusweb/';
    const pages = [
      (
        category: 'レポート・小テスト',
        url: '${base}campussquare.do?_flowExecutionKey=e1s1',
        durable: '${base}campusportal.do?page=main&tabId=en',
      ),
      (
        category: '連絡通知',
        url: '${base}campussquare.do?_flowExecutionKey=e1s1&seqNo=42',
        durable: '${base}campussquare.do?_flowId=KJW0001100-flow&seqNo=42',
      ),
      (
        category: '連絡通知',
        url: '${base}campussquare.do?_flowExecutionKey=e1s1&seqNo=43',
        durable: '${base}campussquare.do?_flowId=KJW0001100-flow&seqNo=43',
      ),
    ];
    final now = DateTime.now();
    FlutterSecureStorage.setMockInitialValues({
      'more_better_gakujo_favorites': jsonEncode([
        for (final page in pages)
          {
            'title': page.category,
            'url': page.url,
            'addedAt': now.toIso8601String(),
          },
      ]),
    });
    final store = GakujoActivityStore();
    expect((await store.loadFavorites()).map((page) => page.url),
        unorderedEquals(pages.map((page) => page.url)));

    for (final page in pages) {
      await store.addFavorite(GakujoFavoritePage(
        title: page.category,
        url: page.url.replaceFirst('e1s1', 'e2s1'),
        addedAt: now,
      ));
    }

    final reloaded = GakujoActivityStore();
    expect((await reloaded.loadFavorites()).map((page) => page.url),
        unorderedEquals(pages.map((page) => page.durable)));
  });

  test(
    'removeFavorite reports a failed read and preserves stored favorites',
    () async {
      const favoritesKey = 'more_better_gakujo_favorites';
      const url =
          'https://gakujo.iess.niigata-u.ac.jp/campusweb/campusportal.do';
      final existingRaw = jsonEncode([
        GakujoFavoritePage(
          title: '学情',
          url: url,
          addedAt: DateTime.utc(2026, 11, 1),
        ).toJson(),
      ]);
      final storage = _FailingReadSecureStorage(
        initialValues: {favoritesKey: existingRaw},
        failingReadKeys: {favoritesKey},
      );
      final store = GakujoActivityStore(secureStorage: storage);

      await expectLater(
        store.removeFavorite(url),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            'Failed to read favorites',
          ),
        ),
      );
      expect(storage.writeKeys, isEmpty);
      expect(storage.values[favoritesKey], existingRaw);

      storage.failingReadKeys.clear();
      await store.removeFavorite(url);
      expect(await store.loadFavorites(), isEmpty);
    },
  );

  test('compact and explicit cleanup delete both retired keys', () async {
    const snapshots = 'more_better_gakujo_activity_snapshots';
    const changes = 'more_better_gakujo_activity_changes';
    for (final compact in [true, false]) {
      final storage = _FailingReadSecureStorage(
        initialValues: {snapshots: 'old', changes: 'old'},
        failingReadKeys: const {},
      );
      final store = GakujoActivityStore(secureStorage: storage);
      if (compact) {
        await store.compact();
      } else {
        await store.deleteRetiredData();
      }
      expect(storage.values.containsKey(snapshots), isFalse);
      expect(storage.values.containsKey(changes), isFalse);
    }
  });

  test('retired cleanup preserves deadlines', () async {
    final store = GakujoActivityStore();
    await store.mergeDeadlines([
      GakujoDeadlineEntry(
        title: 'Report',
        url: 'https://example.test/report',
        dueText: '2099/07/01',
        detectedAt: DateTime.now(),
      ),
    ]);
    await store.deleteRetiredData();
    expect(await store.loadDeadlines(), hasLength(1));
  });

  test('failed retired deletion does not prevent compaction', () async {
    const snapshots = 'more_better_gakujo_activity_snapshots';
    const changes = 'more_better_gakujo_activity_changes';
    final storage = _FailingReadSecureStorage(
      initialValues: {snapshots: 'old', changes: 'old'},
      failingReadKeys: const {},
      failingDeleteKeys: const {snapshots},
    );
    await GakujoActivityStore(secureStorage: storage).compact();
    expect(storage.values[snapshots], 'old');
    expect(storage.values.containsKey(changes), isFalse);
  });

  test('explicit retired cleanup reports failure after trying both keys', () async {
    const snapshots = 'more_better_gakujo_activity_snapshots';
    const changes = 'more_better_gakujo_activity_changes';
    final storage = _FailingReadSecureStorage(
      initialValues: {snapshots: 'old', changes: 'old'},
      failingReadKeys: const {},
      failingDeleteKeys: const {snapshots},
    );
    await expectLater(
      GakujoActivityStore(secureStorage: storage).deleteRetiredData(),
      throwsStateError,
    );
    expect(storage.values.containsKey(changes), isFalse);
  });

  test('startup only rewrites activity keys that actually change', () async {
    const favorites = 'more_better_gakujo_favorites';
    const notified = 'more_better_gakujo_notified_deadline_keys';
    final storage = _FailingReadSecureStorage(
      initialValues: {
        favorites: '[]',
        notified: '["key","key"," other "]',
      },
      failingReadKeys: const {},
    );
    final store = GakujoActivityStore(secureStorage: storage);
    await store.compact();
    expect(storage.writeKeys, [notified]);
    expect(storage.values[notified], '["key","other"]');
    storage.writeKeys.clear();
    await store.compact();
    expect(storage.writeKeys, isEmpty);
  });

  test('compact skips failed reads and compacts successful keys', () async {
    const snapshotsKey = 'more_better_gakujo_activity_snapshots';
    const deadlinesKey = 'more_better_gakujo_deadlines';
    final deadlineRaw = jsonEncode([
      {
        'title': '既存課題',
        'url': 'https://gakujo.iess.niigata-u.ac.jp/campusweb/report',
        'dueText': '提出期限 2099/07/01 17:00',
        'detectedAt': DateTime.now().toIso8601String(),
        'kind': 'deadline',
      },
    ]);
    final storage = _FailingReadSecureStorage(
      initialValues: {
        snapshotsKey: jsonEncode([
          {
            'category': 'その他',
            'title': '期限切れ',
            'url': 'https://gakujo.iess.niigata-u.ac.jp/campusweb/old',
            'contentHash': 'old',
            'updatedAt': DateTime.now()
                .subtract(const Duration(days: 220))
                .toIso8601String(),
            'hasUpdate': false,
          },
          {
            'category': 'その他',
            'title': '保持対象',
            'url': 'https://gakujo.iess.niigata-u.ac.jp/campusweb/recent',
            'contentHash': 'recent',
            'updatedAt': DateTime.now()
                .subtract(const Duration(days: 1))
                .toIso8601String(),
            'hasUpdate': false,
          },
        ]),
        deadlinesKey: deadlineRaw,
      },
      failingReadKeys: const {deadlinesKey},
    );

    await GakujoActivityStore(secureStorage: storage).compact();

    expect(storage.values.containsKey(snapshotsKey), isFalse);
    expect(storage.writeKeys, isNot(contains(deadlinesKey)));
    expect(storage.values[deadlinesKey], deadlineRaw);
  });

  test('mergeDeadlines does not overwrite data after a failed read', () async {
    const deadlinesKey = 'more_better_gakujo_deadlines';
    final existingRaw = jsonEncode([
      {
        'title': '既存課題',
        'url': 'https://gakujo.iess.niigata-u.ac.jp/campusweb/existing',
        'dueText': '提出期限 2099/07/01 17:00',
        'detectedAt': DateTime.now().toIso8601String(),
        'kind': 'deadline',
      },
    ]);
    final storage = _FailingReadSecureStorage(
      initialValues: {deadlinesKey: existingRaw},
      failingReadKeys: const {deadlinesKey},
    );
    final store = GakujoActivityStore(secureStorage: storage);

    final added = await store.mergeDeadlines([
      GakujoDeadlineEntry(
        title: '新規課題',
        url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/new',
        dueText: '提出期限 2099/07/02 17:00',
        detectedAt: DateTime.now(),
      ),
    ]);

    expect(added, isEmpty);
    expect(storage.writeKeys, isNot(contains(deadlinesKey)));
    expect(storage.values[deadlinesKey], existingRaw);
  });

  test('addNotifiedDeadlineKeys does not overwrite data after a failed read',
      () async {
    const notifiedKeysKey = 'more_better_gakujo_notified_deadline_keys';
    final existingRaw = jsonEncode(['existing-deadline-key']);
    final storage = _FailingReadSecureStorage(
      initialValues: {notifiedKeysKey: existingRaw},
      failingReadKeys: const {notifiedKeysKey},
    );
    final store = GakujoActivityStore(secureStorage: storage);

    expect(await store.loadNotifiedDeadlineKeys(), isEmpty);
    await store.addNotifiedDeadlineKeys(['new-deadline-key']);

    expect(storage.writeKeys, isNot(contains(notifiedKeysKey)));
    expect(storage.values[notifiedKeysKey], existingRaw);
  });

  group('isDeadlinePassed uses Japan time', () {
    final store = GakujoActivityStore();

    GakujoDeadlineEntry deadline(String dueText) => GakujoDeadlineEntry(
          title: '課題',
          url: 'https://gakujo.example/report',
          dueText: dueText,
          detectedAt: DateTime.utc(2026, 10, 22),
        );

    for (final dueText in [
      '2026/10/30 23:59まで',
      '提出期間 2026/10/01 10:00～2026/10/30 23:59',
      '令和8年10月30日（金）23：59まで',
      '2026年10月30日（金）23：59まで',
      '10月30日23時59分まで',
    ]) {
      test('expires at 14:59 UTC: $dueText', () {
        final entry = deadline(dueText);

        expect(
          store.isDeadlinePassed(entry,
              now: DateTime.utc(2026, 10, 30, 14, 58)),
          isFalse,
        );
        expect(
          store.isDeadlinePassed(entry,
              now: DateTime.utc(2026, 10, 30, 14, 59)),
          isTrue,
        );
      });
    }

    for (final due in {
      '提出期間 11/1-11/20': DateTime.utc(2026, 11, 20, 14, 59),
      '提出期間 11/1 - 11/20': DateTime.utc(2026, 11, 20, 14, 59),
      '2026-11-20 17:00': DateTime.utc(2026, 11, 20, 8),
      '2026-1-2 17:00': DateTime.utc(2026, 1, 2, 8),
      '2026/11/20 09:00～17:00': DateTime.utc(2026, 11, 20, 8),
      '2026/11/20 09:00〜17:00': DateTime.utc(2026, 11, 20, 8),
      '2026/11/20 09:00 - 17:00': DateTime.utc(2026, 11, 20, 8),
      '2026/11/20 09:00から17:00': DateTime.utc(2026, 11, 20, 8),
      '2026/11/20 09:00~17:00': DateTime.utc(2026, 11, 20, 8),
      '11/20 09:00～17:00': DateTime.utc(2026, 11, 20, 8),
      '11/20 09:00〜17:00': DateTime.utc(2026, 11, 20, 8),
      '11/20 09:00~17:00': DateTime.utc(2026, 11, 20, 8),
      '11/20 09:00 - 17:00': DateTime.utc(2026, 11, 20, 8),
      '11/20 09:00から17:00': DateTime.utc(2026, 11, 20, 8),
      '11/20 午前9:00から午後5:00': DateTime.utc(2026, 11, 20, 8),
      '2026/11/20 午前9時～午後5時': DateTime.utc(2026, 11, 20, 8),
      '11/20 09:00': DateTime.utc(2026, 11, 20),
      '11/20 09:00 12:00開始': DateTime.utc(2026, 11, 20),
      '2026/11/20 09:00 12:00開始': DateTime.utc(2026, 11, 20),
      '11/20 17:00～09:00': DateTime.utc(2026, 11, 20, 8),
      '11/20 09:00～24:30': DateTime.utc(2026, 11, 20),
      '11/20 09:00 10-12限': DateTime.utc(2026, 11, 20),
      '11/20 10-12限': DateTime.utc(2026, 11, 20, 14, 59),
      '2026/11/20 10-12限': DateTime.utc(2026, 11, 20, 14, 59),
      '2026/11/20 17:00～09:00': DateTime.utc(2026, 11, 20, 8),
      '2026/11/20 09:00 説明会17:00': DateTime.utc(2026, 11, 20),
      '2026/11/20 09:00～24:30': DateTime.utc(2026, 11, 20),
      '2026/11/20 午後5:00まで': DateTime.utc(2026, 11, 20, 8),
      '2026/11/20 午後5時まで': DateTime.utc(2026, 11, 20, 8),
      '2026/11/20 午後5時30分まで': DateTime.utc(2026, 11, 20, 8, 30),
      '2026/11/20 午前5:00まで': DateTime.utc(2026, 11, 19, 20),
      '2026/11/20 午前5時30分まで': DateTime.utc(2026, 11, 19, 20, 30),
      '2026/11/20 午後12:00まで': DateTime.utc(2026, 11, 20, 3),
      '2026/11/20 午前12時まで': DateTime.utc(2026, 11, 19, 15),
    }.entries) {
      test('parses deadline in Japan time: ${due.key}', () {
        final entry = GakujoDeadlineEntry(
          title: '課題',
          url: 'https://gakujo.example/report',
          dueText: due.key,
          detectedAt: DateTime.utc(2026, 11, 1),
        );

        expect(
          store.isDeadlinePassed(entry,
              now: due.value.subtract(const Duration(minutes: 1))),
          isFalse,
        );
        expect(store.isDeadlinePassed(entry, now: due.value), isTrue);
      });
    }

    test('a date without a time expires at 23:59 Japan time', () {
      final entry = deadline('2026/10/30まで');

      expect(
        store.isDeadlinePassed(entry, now: DateTime.utc(2026, 10, 30, 14, 58)),
        isFalse,
      );
      expect(
        store.isDeadlinePassed(entry, now: DateTime.utc(2026, 10, 30, 14, 59)),
        isTrue,
      );
    });

    for (final dueText in [
      '2026/10/30 24:00まで',
      '10/30 24:00まで',
    ]) {
      test('24:00 expires at the next Japan midnight: $dueText', () {
        final entry = deadline(dueText);

        expect(
          store.isDeadlinePassed(entry,
              now: DateTime.utc(2026, 10, 30, 14, 59)),
          isFalse,
        );
        expect(
          store.isDeadlinePassed(entry, now: DateTime.utc(2026, 10, 30, 15)),
          isTrue,
        );
      });
    }

    for (final dueText in [
      '2026/12/31 24:00まで',
      '提出期間 2026/12/31 10:00～01/01 00:00',
    ]) {
      test('preserves the year rollover: $dueText', () {
        final entry = deadline(dueText);

        expect(
          store.isDeadlinePassed(entry,
              now: DateTime.utc(2026, 12, 31, 14, 59)),
          isFalse,
        );
        expect(
          store.isDeadlinePassed(entry, now: DateTime.utc(2026, 12, 31, 15)),
          isTrue,
        );
      });
    }

    test('a yearless deadline stays expired across Japan New Year', () {
      final entry = deadline('12/31 23:59まで');

      expect(
        store.isDeadlinePassed(entry, now: DateTime.utc(2026, 12, 31, 14, 59)),
        isTrue,
      );
      // Japan is already in 2027 while UTC is still in 2026.
      expect(
        store.isDeadlinePassed(entry, now: DateTime.utc(2026, 12, 31, 15)),
        isTrue,
      );
      expect(
        store.isDeadlinePassed(entry, now: DateTime.utc(2027, 10, 1)),
        isTrue,
      );
    });

    test('chooses the year closest to detection for a future January date', () {
      final entry = deadline('01/01 00:00まで');

      expect(
        store.isDeadlinePassed(entry, now: DateTime.utc(2026, 12, 31, 14, 59)),
        isFalse,
      );
      expect(
        store.isDeadlinePassed(entry, now: DateTime.utc(2026, 12, 31, 15)),
        isTrue,
      );
    });

    test('detection just after Japan New Year anchors December to last year',
        () {
      final entry = GakujoDeadlineEntry(
        title: '課題',
        url: 'https://gakujo.example/report',
        dueText: '12/31 23:59まで',
        detectedAt: DateTime.utc(2026, 12, 31, 15, 1),
      );
      expect(
        store.isDeadlinePassed(entry, now: DateTime.utc(2026, 12, 31, 15, 2)),
        isTrue,
      );
    });
  });

  test('loadDeadlines does not revive an old yearless deadline', () async {
    final store = GakujoActivityStore();
    final detectedAt = DateTime.now().subtract(const Duration(days: 200));
    final date = japanWallClock(detectedAt);
    await store.replaceDeadlines([
      GakujoDeadlineEntry(
        title: '期限切れ課題',
        url: 'https://gakujo.example/report',
        dueText: '${date.month}/${date.day} 23:59まで',
        detectedAt: detectedAt,
      ),
    ]);

    expect(await store.loadDeadlines(), isEmpty);
  });

  test('loadDeadlines drops expired due dates after the grace period',
      () async {
    final store = GakujoActivityStore();

    await store.replaceDeadlines([
      GakujoDeadlineEntry(
        title: '期限切れ課題',
        url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/old-report',
        dueText: '提出期限 2000/01/01 17:00',
        detectedAt: DateTime.utc(2000, 1, 1),
      ),
      GakujoDeadlineEntry(
        title: '今後の課題',
        url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/new-report',
        dueText: '提出期限 2099/01/01 17:00',
        detectedAt: DateTime.now(),
      ),
    ]);

    final deadlines = await store.loadDeadlines();
    expect(deadlines, hasLength(1));
    expect(deadlines.single.title, '今後の課題');
  });

  test('loadDeadlines uses the end of a submission period as the due date',
      () async {
    final store = GakujoActivityStore();

    await store.replaceDeadlines([
      GakujoDeadlineEntry(
        title: '提出期間つき課題',
        url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/report',
        dueText: '提出期間 2000/01/01 00:00～2099/01/01 17:00',
        detectedAt: DateTime.now(),
      ),
      GakujoDeadlineEntry(
        title: '和暦表記ではない年月日課題',
        url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/report2',
        dueText: '提出期間 2000年01月01日 00:00～2099年01月02日 17:00',
        detectedAt: DateTime.now(),
      ),
      GakujoDeadlineEntry(
        title: '全角数字の案内',
        url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/message1',
        dueText: '履修登録期間は２０９９年０７月０１日（火）２３：５９までです。',
        detectedAt: DateTime.now(),
      ),
      GakujoDeadlineEntry(
        title: '元号表記の予定',
        url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/message2',
        dueText: '令和81年7月29日（水）13：00より開催します。',
        detectedAt: DateTime.now(),
        kind: 'schedule',
      ),
    ]);

    final deadlines = await store.loadDeadlines();
    expect(deadlines.map((entry) => entry.title), contains('提出期間つき課題'));
    expect(deadlines.map((entry) => entry.title), contains('和暦表記ではない年月日課題'));
    expect(deadlines.map((entry) => entry.title), contains('全角数字の案内'));
    expect(deadlines.map((entry) => entry.title), contains('元号表記の予定'));
  });

  test('loadDeadlines keeps year-less ranges until their end date', () async {
    final store = GakujoActivityStore();
    final now = DateTime.now();
    final japanNow = japanWallClock(now);
    final rangeStart = DateTime.utc(japanNow.year, japanNow.month);
    final rangeEnd = japanNow.add(const Duration(days: 10));
    final staleDetection = now.subtract(const Duration(days: 120));
    String twoDigits(int value) => value.toString().padLeft(2, '0');
    String monthDay(DateTime value) =>
        '${twoDigits(value.month)}/${twoDigits(value.day)}';
    String japaneseMonthDay(DateTime value) =>
        '${twoDigits(value.month)}月${twoDigits(value.day)}日';
    String fullDate(DateTime value) => '${value.year}/${monthDay(value)}';

    await store.replaceDeadlines([
      GakujoDeadlineEntry(
        title: '年月なし和文範囲',
        url: 'https://gakujo.example/report-japanese-range',
        dueText:
            '${japaneseMonthDay(rangeStart)}～${japaneseMonthDay(rangeEnd)}',
        detectedAt: staleDetection,
      ),
      GakujoDeadlineEntry(
        title: '年月なしスラッシュ範囲',
        url: 'https://gakujo.example/report-slash-range',
        dueText: '${monthDay(rangeStart)}～${monthDay(rangeEnd)}',
        detectedAt: staleDetection,
      ),
      GakujoDeadlineEntry(
        title: '年月なし波ダッシュ範囲',
        url: 'https://gakujo.example/report-wave-dash-range',
        dueText: '${monthDay(rangeStart)}〜${monthDay(rangeEnd)} 17:00',
        detectedAt: staleDetection,
      ),
      GakujoDeadlineEntry(
        title: '年つき範囲',
        url: 'https://gakujo.example/report-full-year-range',
        dueText: '${fullDate(DateTime.utc(japanNow.year - 1))} 10:00～'
            '${fullDate(rangeEnd)} 17:00',
        detectedAt: staleDetection,
      ),
    ]);

    final deadlines = await store.loadDeadlines();
    expect(
      deadlines.map((entry) => entry.title),
      unorderedEquals([
        '年月なし和文範囲',
        '年月なしスラッシュ範囲',
        '年月なし波ダッシュ範囲',
        '年つき範囲',
      ]),
    );
  });

  test(
    'loadDeadlines uses a year-less end after a full-year range start',
    () async {
      final store = GakujoActivityStore();
      final now = DateTime.now();
      final japanNow = japanWallClock(now);
      final rangeStart = japanNow.subtract(const Duration(days: 20));
      final rangeEnd = japanNow.add(const Duration(days: 10));
      final staleDetection = now.subtract(const Duration(days: 120));
      String twoDigits(int value) => value.toString().padLeft(2, '0');
      String slashDate(DateTime value) =>
          '${value.year}/${twoDigits(value.month)}/${twoDigits(value.day)}';
      String japaneseMonthDay(DateTime value) => '${value.month}月${value.day}日';

      await store.replaceDeadlines([
        GakujoDeadlineEntry(
          title: '西暦開始の和文範囲',
          url: 'https://gakujo.example/report-gregorian-year-start',
          dueText: '${rangeStart.year}年${japaneseMonthDay(rangeStart)}～'
              '${japaneseMonthDay(rangeEnd)}',
          detectedAt: staleDetection,
        ),
        GakujoDeadlineEntry(
          title: '西暦開始の時刻つき範囲',
          url: 'https://gakujo.example/report-timed-year-start',
          dueText: '${slashDate(rangeStart)} 10:00～'
              '${twoDigits(rangeEnd.month)}/${twoDigits(rangeEnd.day)} 17:00',
          detectedAt: staleDetection,
        ),
        GakujoDeadlineEntry(
          title: '令和開始の和文範囲',
          url: 'https://gakujo.example/report-reiwa-year-start',
          dueText:
              '令和${rangeStart.year - 2018}年${japaneseMonthDay(rangeStart)}～'
              '${japaneseMonthDay(rangeEnd)}',
          detectedAt: staleDetection,
        ),
        GakujoDeadlineEntry(
          title: '過去の単一日',
          url: 'https://gakujo.example/report-single-past-date',
          dueText: '${slashDate(rangeStart)} 10:00',
          detectedAt: staleDetection,
        ),
      ]);

      final deadlines = await store.loadDeadlines();
      expect(
        deadlines.map((entry) => entry.title),
        unorderedEquals([
          '西暦開始の和文範囲',
          '西暦開始の時刻つき範囲',
          '令和開始の和文範囲',
        ]),
      );
    },
  );

  test('loadDeadlines parses 24:00 and dot-separated due dates', () async {
    final store = GakujoActivityStore();
    final now = DateTime.now();
    final japanNow = japanWallClock(now);
    final futureDue = japanNow.add(const Duration(days: 30));
    final pastDue = japanNow.subtract(const Duration(days: 30));
    final staleDetection = now.subtract(const Duration(days: 120));
    String twoDigits(int value) => value.toString().padLeft(2, '0');
    String slashDate(DateTime value) =>
        '${value.year}/${twoDigits(value.month)}/${twoDigits(value.day)}';
    String dotDate(DateTime value) =>
        '${value.year}.${twoDigits(value.month)}.${twoDigits(value.day)}';
    String dotMonthDay(DateTime value) =>
        '${twoDigits(value.month)}.${twoDigits(value.day)}';

    await store.replaceDeadlines([
      GakujoDeadlineEntry(
        title: 'Future 24:00 deadline',
        url: 'https://gakujo.example/report-future-24-00',
        dueText: '${slashDate(futureDue)} 24:00',
        detectedAt: staleDetection,
      ),
      GakujoDeadlineEntry(
        title: 'Past 24:00 deadline',
        url: 'https://gakujo.example/report-past-24-00',
        dueText: '${slashDate(pastDue)} 24:00',
        detectedAt: now,
      ),
      GakujoDeadlineEntry(
        title: 'Future dot-separated deadline',
        url: 'https://gakujo.example/report-future-dot-date',
        dueText: '${dotDate(futureDue)} 17:00',
        detectedAt: staleDetection,
      ),
      GakujoDeadlineEntry(
        title: 'Past dot-separated deadline',
        url: 'https://gakujo.example/report-past-dot-date',
        dueText: '${dotDate(pastDue)} 17:00',
        detectedAt: now,
      ),
      GakujoDeadlineEntry(
        title: 'Future year-less dot-separated deadline',
        url: 'https://gakujo.example/report-future-dot-month-day',
        dueText: '${dotMonthDay(futureDue)} 17:00',
        detectedAt: staleDetection,
      ),
      GakujoDeadlineEntry(
        title: 'Invalid 24:30 deadline',
        url: 'https://gakujo.example/report-invalid-24-30',
        dueText: '${slashDate(futureDue)} 24:30',
        detectedAt: now,
      ),
    ]);

    final deadlines = await store.loadDeadlines();
    expect(
      deadlines.map((entry) => entry.title),
      unorderedEquals([
        'Future 24:00 deadline',
        'Future dot-separated deadline',
        'Future year-less dot-separated deadline',
        'Invalid 24:30 deadline',
      ]),
    );
  });

  test('loadDeadlines accepts sentence punctuation after full dates', () async {
    final store = GakujoActivityStore();
    final staleDetection = DateTime.now().subtract(const Duration(days: 120));

    await store.replaceDeadlines([
      GakujoDeadlineEntry(
        title: 'Bare date',
        url: 'https://example.test/bare',
        dueText: 'Due 2099/07/01',
        detectedAt: staleDetection,
      ),
      GakujoDeadlineEntry(
        title: 'Sentence date',
        url: 'https://example.test/sentence',
        dueText: 'Due 2099/07/01.',
        detectedAt: staleDetection,
      ),
      GakujoDeadlineEntry(
        title: 'Japanese sentence date',
        url: 'https://example.test/japanese-sentence',
        dueText: 'Due 2099/07/01。',
        detectedAt: staleDetection,
      ),
      GakujoDeadlineEntry(
        title: 'Dot sentence date',
        url: 'https://example.test/dot-sentence',
        dueText: 'Due 2099.07.01.',
        detectedAt: staleDetection,
      ),
      GakujoDeadlineEntry(
        title: 'Version-like number',
        url: 'https://example.test/version',
        dueText: 'v2099.07.01.5',
        detectedAt: staleDetection,
      ),
    ]);

    final deadlines = await store.loadDeadlines();
    expect(
      deadlines.map((entry) => entry.title),
      unorderedEquals([
        'Bare date',
        'Sentence date',
        'Japanese sentence date',
        'Dot sentence date',
      ]),
    );
  });

  test('loadDeadlines drops stale undated entries', () async {
    final store = GakujoActivityStore();

    await store.replaceDeadlines([
      GakujoDeadlineEntry(
        title: '古い未解析期限',
        url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/old',
        dueText: '提出期限 調整中',
        detectedAt: DateTime.now().subtract(const Duration(days: 120)),
      ),
      GakujoDeadlineEntry(
        title: '最近の未解析期限',
        url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/recent',
        dueText: '提出期限 調整中',
        detectedAt: DateTime.now().subtract(const Duration(days: 10)),
      ),
    ]);

    final deadlines = await store.loadDeadlines();
    expect(deadlines, hasLength(1));
    expect(deadlines.single.title, '最近の未解析期限');
  });

  test('loadDeadlines treats impossible dates and times as undated', () async {
    final store = GakujoActivityStore();
    final staleDetection = DateTime.now().subtract(const Duration(days: 120));

    await store.replaceDeadlines([
      GakujoDeadlineEntry(
        title: '存在しない日付',
        url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/report-invalid-day',
        dueText: '提出期限 2099/02/31 17:00',
        detectedAt: staleDetection,
      ),
      GakujoDeadlineEntry(
        title: '存在しない時刻',
        url:
            'https://gakujo.iess.niigata-u.ac.jp/campusweb/report-invalid-time',
        dueText: '提出期限 2099/07/01 25:99',
        detectedAt: staleDetection,
      ),
      for (final dueText in [
        '2099/02/30 17:00',
        '2099/02/30 24:00',
        '2099/07/01 25:00',
        '2099/07/01 24:30',
        '2099/07/01 23:60',
      ])
        GakujoDeadlineEntry(
          title: '存在しない日時 $dueText',
          url: 'https://gakujo.example/report-invalid',
          dueText: dueText,
          detectedAt: staleDetection,
        ),
      GakujoDeadlineEntry(
        title: '年なしの存在しない日付',
        url:
            'https://gakujo.iess.niigata-u.ac.jp/campusweb/report-invalid-short',
        dueText: '提出期限 02/31 17:00',
        detectedAt: staleDetection,
      ),
    ]);

    expect(await store.loadDeadlines(), isEmpty);
  });

  test('report lists drop stale entries', () async {
    final store = GakujoActivityStore();

    await store.replaceReportLists([
      GakujoCachedReportList(
        title: '古いレポート',
        url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/old-report-list',
        capturedAt: DateTime.now().subtract(const Duration(days: 90)),
        items: const ['課題A'],
      ),
      GakujoCachedReportList(
        title: '最近のレポート',
        url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/recent-report-list',
        capturedAt: DateTime.now().subtract(const Duration(days: 10)),
        items: const ['課題B'],
      ),
    ]);

    final reportLists = await store.loadReportLists();
    expect(reportLists, hasLength(1));
    expect(reportLists.single.title, '最近のレポート');
  });

  test('replace methods keep newest imported activity entries', () async {
    final store = GakujoActivityStore();
    final base = DateTime.now().subtract(const Duration(days: 1));

    await store.replaceDeadlines([
      for (var i = 0; i < 85; i += 1)
        GakujoDeadlineEntry(
          title: '課題$i',
          url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/report-$i',
          dueText: '提出期限 2099/07/01',
          detectedAt: base.add(Duration(minutes: i)),
        ),
    ]);
    await store.replaceFavorites([
      for (var i = 0; i < 35; i += 1)
        GakujoFavoritePage(
          title: 'ページ$i',
          url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/page-$i',
          addedAt: base.add(Duration(minutes: i)),
        ),
    ]);
    await store.replaceReportLists([
      for (var i = 0; i < 25; i += 1)
        GakujoCachedReportList(
          title: 'レポート$i',
          url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/report-list-$i',
          capturedAt: base.add(Duration(minutes: i)),
          items: const ['課題A'],
        ),
    ]);

    final deadlines = await store.loadDeadlines();
    final favorites = await store.loadFavorites();
    final reportLists = await store.loadReportLists();
    expect(deadlines, hasLength(80));
    expect(deadlines.first.title, '課題84');
    expect(deadlines.last.title, '課題5');
    expect(favorites, hasLength(30));
    expect(favorites.first.title, 'ページ34');
    expect(favorites.last.title, 'ページ5');
    expect(reportLists, hasLength(20));
    expect(reportLists.first.title, 'レポート24');
    expect(reportLists.last.title, 'レポート5');
  });

  test('replace methods drop unusable imported activity entries', () async {
    final store = GakujoActivityStore();

    await store.replaceDeadlines([
      GakujoDeadlineEntry(
        title: '課題',
        url: '',
        dueText: '提出期限 2099/07/01',
        detectedAt: DateTime.utc(2026, 6, 26),
      ),
      GakujoDeadlineEntry(
        title: '課題',
        url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/report',
        dueText: '',
        detectedAt: DateTime.utc(2026, 6, 26),
      ),
      GakujoDeadlineEntry(
        title: '課題',
        url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/report',
        dueText: '提出期限 2099/07/01',
        detectedAt: DateTime.utc(2026, 6, 26),
      ),
    ]);
    await store.replaceFavorites([
      GakujoFavoritePage(
        title: '',
        url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/report',
        addedAt: DateTime.utc(2026, 6, 26),
      ),
    ]);
    await store.replaceReportLists([
      GakujoCachedReportList(
        title: 'レポート',
        url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/report',
        capturedAt: DateTime.utc(2026, 6, 26),
        items: const ['   '],
      ),
    ]);

    expect(await store.loadDeadlines(), hasLength(1));
    expect(await store.loadFavorites(), isEmpty);
    expect(await store.loadReportLists(), isEmpty);
  });

  test('load methods drop unusable legacy activity entries', () async {
    const storage = FlutterSecureStorage();
    await storage.write(
      key: 'more_better_gakujo_deadlines',
      value: jsonEncode([
        {
          'title': '課題',
          'url': '',
          'dueText': '提出期限 2099/07/01',
          'detectedAt': '2099-06-26T00:00:00.000Z',
        },
        {
          'title': '課題',
          'url': 'https://gakujo.iess.niigata-u.ac.jp/campusweb/report',
          'dueText': '提出期限 2099/07/01',
          'detectedAt': '2099-06-26T00:00:00.000Z',
        },
      ]),
    );
    await storage.write(
      key: 'more_better_gakujo_favorites',
      value: jsonEncode([
        {
          'title': '',
          'url': 'https://gakujo.iess.niigata-u.ac.jp/campusweb/report',
          'addedAt': '2099-06-26T00:00:00.000Z',
        },
      ]),
    );
    await storage.write(
      key: 'more_better_gakujo_cached_report_lists',
      value: jsonEncode([
        {
          'title': 'レポート',
          'url': 'https://gakujo.iess.niigata-u.ac.jp/campusweb/report',
          'capturedAt': '2099-06-26T00:00:00.000Z',
          'items': ['   '],
        },
      ]),
    );

    final store = GakujoActivityStore();
    expect(await store.loadDeadlines(), hasLength(1));
    expect(await store.loadFavorites(), isEmpty);
    expect(await store.loadReportLists(), isEmpty);
  });

  test('mergeDeadlines rejects entries from grades pages', () async {
    final store = GakujoActivityStore();
    final deadline = GakujoDeadlineEntry(
      title: '課題',
      url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/report',
      dueText: '提出期限 2099/07/01',
      detectedAt: DateTime.now(),
      source: 'レポート・小テスト',
    );

    final added = await store.mergeDeadlines([
      GakujoDeadlineEntry(
        title: '単位修得状況照会',
        url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/grades',
        dueText: '成績確定日 2099/07/01',
        detectedAt: DateTime.now(),
        kind: 'notice',
        source: '成績',
      ),
      deadline,
    ]);
    final deadlines = await store.loadDeadlines();

    expect(added.map((entry) => entry.key), [deadline.key]);
    expect(deadlines.map((entry) => entry.key), [deadline.key]);
  });

  test('loadDeadlines drops persisted entries from grades pages', () async {
    const storage = FlutterSecureStorage();
    await storage.write(
      key: 'more_better_gakujo_deadlines',
      value: jsonEncode([
        {
          'title': '単位修得状況照会',
          'url': 'https://gakujo.iess.niigata-u.ac.jp/campusweb/grades',
          'dueText': '成績確定日 2099/07/01',
          'detectedAt': '2099-06-26T00:00:00.000Z',
          'kind': 'notice',
          'source': '成績',
        },
        {
          'title': '課題',
          'url': 'https://gakujo.iess.niigata-u.ac.jp/campusweb/report',
          'dueText': '提出期限 2099/07/01',
          'detectedAt': '2099-06-26T00:00:00.000Z',
          'kind': 'deadline',
          'source': 'レポート・小テスト',
        },
      ]),
    );

    final store = GakujoActivityStore();
    final deadlines = await store.loadDeadlines();

    expect(deadlines, hasLength(1));
    expect(deadlines.single.title, '課題');
    expect(deadlines.single.source, 'レポート・小テスト');
  });

  test('loadDeadlines drops persisted star-only titles', () async {
    const storage = FlutterSecureStorage();
    await storage.write(
      key: 'more_better_gakujo_deadlines',
      value: jsonEncode([
        for (final title in ['☆', '★', ' \t☆\n ', ' \t★\n ', '☆ 授業のお知らせ ★'])
          GakujoDeadlineEntry(
            title: title,
            url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/keiji',
            dueText: '連絡通知期間 2099/07/01',
            detectedAt: DateTime.now(),
            kind: 'notice',
            source: '連絡通知',
          ).toJson(),
      ]),
    );

    final store = GakujoActivityStore();
    final deadlines = await store.loadDeadlines();

    expect(deadlines.map((entry) => entry.title), ['☆ 授業のお知らせ ★']);
  });

  test('mergeDeadlines rejects star-only titles', () async {
    final store = GakujoActivityStore();
    final added = await store.mergeDeadlines([
      for (final title in ['☆', '★', ' \t☆\n ', ' \t★\n ', '授業のお知らせ'])
        GakujoDeadlineEntry(
          title: title,
          url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/keiji',
          dueText: '連絡通知期間 2099/07/01',
          detectedAt: DateTime.now(),
          kind: 'notice',
          source: '連絡通知',
        ),
    ]);

    expect(added.map((entry) => entry.title), ['授業のお知らせ']);
    expect(
        (await store.loadDeadlines()).map((entry) => entry.title), ['授業のお知らせ']);
  });

  test('mergeDeadlines does not write an unchanged list', () async {
    const deadlinesKey = 'more_better_gakujo_deadlines';
    final entry = GakujoDeadlineEntry(
      title: 'Report',
      url: 'https://gakujo.example/report',
      dueText: '2099/07/01 17:00',
      detectedAt: DateTime.now(),
    );
    final existingRaw = jsonEncode([entry.toJson()]);
    final storage = _FailingReadSecureStorage(
      initialValues: {deadlinesKey: existingRaw},
      failingReadKeys: const {},
    );
    final store = GakujoActivityStore(secureStorage: storage);

    expect(await store.mergeDeadlines([entry]), isEmpty);
    expect(storage.writeKeys, isEmpty);
    expect(storage.values[deadlinesKey], existingRaw);

    expect(await store.mergeDeadlines([]), isEmpty);
    expect(storage.writeKeys, isEmpty);
    expect(storage.values[deadlinesKey], existingRaw);
  });

  test('mergeDeadlines updates duplicate keys and returns only new entries',
      () async {
    final store = GakujoActivityStore();
    final base = DateTime.now().subtract(const Duration(days: 1));
    const duplicateUrl =
        'https://gakujo.iess.niigata-u.ac.jp/campusweb/duplicate-report';
    const newUrl = 'https://gakujo.iess.niigata-u.ac.jp/campusweb/new-report';

    await store.replaceDeadlines([
      GakujoDeadlineEntry(
        title: '重複課題',
        url: duplicateUrl,
        dueText: '提出期限 2099/07/01 17:00',
        detectedAt: base,
      ),
    ]);
    final replacement = GakujoDeadlineEntry(
      title: '重複課題',
      url: duplicateUrl,
      dueText: '提出期限 2099/07/01 17:00',
      detectedAt: base.add(const Duration(hours: 2)),
    );
    final newEntry = GakujoDeadlineEntry(
      title: '新規課題',
      url: newUrl,
      dueText: '提出期限 2099/07/02 17:00',
      detectedAt: base.add(const Duration(hours: 1)),
    );

    final added = await store.mergeDeadlines([replacement, newEntry]);
    final deadlines = await store.loadDeadlines();

    expect(added, hasLength(1));
    expect(added.single.key, newEntry.key);
    expect(deadlines, hasLength(2));
    expect(
        deadlines.where((entry) => entry.key == replacement.key), hasLength(1));
    expect(
      deadlines.singleWhere((entry) => entry.key == replacement.key).detectedAt,
      replacement.detectedAt,
    );
  });

  test('mergeDeadlines keeps only the 80 newest entries', () async {
    final store = GakujoActivityStore();
    final base = DateTime.now().subtract(const Duration(days: 2));

    await store.replaceDeadlines([
      for (var i = 0; i < 80; i += 1)
        GakujoDeadlineEntry(
          title: '既存課題$i',
          url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/report-$i',
          dueText: '提出期限 2099/07/01 17:00',
          detectedAt: base.add(Duration(minutes: i)),
        ),
    ]);
    final newest = GakujoDeadlineEntry(
      title: '最新課題',
      url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/latest-report',
      dueText: '提出期限 2099/07/02 17:00',
      detectedAt: base.add(const Duration(days: 1)),
    );

    final added = await store.mergeDeadlines([newest]);
    final deadlines = await store.loadDeadlines();

    expect(added, hasLength(1));
    expect(deadlines, hasLength(80));
    expect(deadlines.first.key, newest.key);
    expect(deadlines.map((entry) => entry.title), isNot(contains('既存課題0')));
  });

  for (final kind in ['favorites', 'reports']) {
    test('late $kind cannot displace or overwrite newer pages', () async {
      final storage = _FailingReadSecureStorage(initialValues: {}, failingReadKeys: {});
      final store = GakujoActivityStore(secureStorage: storage);
      final base = DateTime.now().subtract(const Duration(days: 1));
      final limit = kind == 'favorites' ? 30 : 20;
      Future<void> save(int page, int revision) {
        final url = 'https://example.org/page/$page';
        final time = base.add(Duration(minutes: revision));
        final title = 'page $page revision $revision';
        if (kind == 'favorites') {
          return store.addFavorite(GakujoFavoritePage(
            title: title, url: url, addedAt: time,
          ));
        }
        return store.saveReportList(GakujoCachedReportList(
          title: title, url: url, capturedAt: time, items: [title],
        ));
      }

      Future<List<String>> titles() async => kind == 'favorites'
          ? (await store.loadFavorites()).map((page) => page.title).toList()
          : (await store.loadReportLists()).map((page) => page.title).toList();
      for (var i = 1; i <= limit; i++) {
        await save(i, i);
      }
      final latest = await titles();
      expect(latest, hasLength(limit));
      storage.writeKeys.clear();
      await save(limit, 0);
      expect(await titles(), latest);
      await save(0, 0);
      expect(await titles(), latest);
      await save(limit, limit);
      expect(await titles(), latest);
      expect(storage.writeKeys, isEmpty);
      await save(1, limit + 1);
      expect((await titles()).first, 'page 1 revision ${limit + 1}');
      expect(storage.writeKeys, hasLength(1));
    });
  }

  test('whole assignment refresh leaves unchanged deadlines alone', () async {
    final storage = _FailingReadSecureStorage(initialValues: {}, failingReadKeys: {});
    final store = GakujoActivityStore(secureStorage: storage);
    final now = DateTime.now();
    final assignments = [
      GakujoAssignment(
        kind: 'レポート', title: '課題', course: '数学', status: '未提出',
        capturedAt: now, dueAt: now.add(const Duration(days: 3)),
      ),
    ];
    await store.mergeAssignments(assignments, isWholeList: true);
    expect(storage.values.containsKey('more_better_gakujo_deadlines'), isFalse);
    storage.writeKeys.clear();
    await store.mergeAssignments(assignments, isWholeList: true);
    expect(storage.writeKeys, ['more_better_gakujo_whole_assignment_list']);
  });

  test('favorites can be added, updated by URL, and removed', () async {
    final store = GakujoActivityStore();
    final base = DateTime.now().subtract(const Duration(days: 1));
    const firstUrl = 'https://gakujo.iess.niigata-u.ac.jp/campusweb/favorite-1';
    const secondUrl =
        'https://gakujo.iess.niigata-u.ac.jp/campusweb/favorite-2';

    await store.addFavorite(
      GakujoFavoritePage(
        title: '最初の名前',
        url: firstUrl,
        addedAt: base,
      ),
    );
    await store.addFavorite(
      GakujoFavoritePage(
        title: '更新後の名前',
        url: firstUrl,
        addedAt: base.add(const Duration(hours: 2)),
      ),
    );
    await store.addFavorite(
      GakujoFavoritePage(
        title: '別ページ',
        url: secondUrl,
        addedAt: base.add(const Duration(hours: 1)),
      ),
    );
    await store.addFavorite(
      GakujoFavoritePage(
        title: '',
        url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/invalid',
        addedAt: base.add(const Duration(hours: 3)),
      ),
    );

    final favorites = await store.loadFavorites();
    expect(favorites, hasLength(2));
    expect(favorites.first.title, '更新後の名前');
    expect(
        favorites.where((favorite) => favorite.url == firstUrl), hasLength(1));

    await store.removeFavorite(firstUrl);

    final remaining = await store.loadFavorites();
    expect(remaining, hasLength(1));
    expect(remaining.single.url, secondUrl);
  });

  test('replaceFavorites replaces existing data with 30 newest valid pages',
      () async {
    final store = GakujoActivityStore();
    final base = DateTime.now().subtract(const Duration(days: 1));

    await store.addFavorite(
      GakujoFavoritePage(
        title: '置換前ページ',
        url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/before-replace',
        addedAt: base,
      ),
    );
    await store.replaceFavorites([
      GakujoFavoritePage(
        title: '',
        url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/invalid',
        addedAt: base.add(const Duration(hours: 1)),
      ),
      for (var i = 0; i < 31; i += 1)
        GakujoFavoritePage(
          title: '置換ページ$i',
          url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/replacement-$i',
          addedAt: base.add(Duration(minutes: i)),
        ),
    ]);

    final favorites = await store.loadFavorites();
    expect(favorites, hasLength(30));
    expect(favorites.first.title, '置換ページ30');
    expect(favorites.last.title, '置換ページ1');
    expect(
        favorites.map((favorite) => favorite.title), isNot(contains('置換前ページ')));
    expect(favorites.map((favorite) => favorite.title), isNot(contains('')));
  });

  test('saveReportList overwrites the same page and keeps other pages',
      () async {
    final store = GakujoActivityStore();
    final base = DateTime.now().subtract(const Duration(days: 1));
    const firstUrl =
        'https://gakujo.iess.niigata-u.ac.jp/campusweb/report-list-1';
    const secondUrl =
        'https://gakujo.iess.niigata-u.ac.jp/campusweb/report-list-2';

    await store.saveReportList(
      GakujoCachedReportList(
        title: 'レポート一覧（更新前）',
        url: firstUrl,
        capturedAt: base,
        items: const ['課題A'],
      ),
    );
    await store.saveReportList(
      GakujoCachedReportList(
        title: '別のレポート一覧',
        url: secondUrl,
        capturedAt: base.add(const Duration(hours: 1)),
        items: const ['課題B'],
      ),
    );
    await store.saveReportList(
      GakujoCachedReportList(
        title: 'レポート一覧（更新後）',
        url: firstUrl,
        capturedAt: base.add(const Duration(hours: 2)),
        items: const ['課題C'],
      ),
    );

    final reportLists = await store.loadReportLists();
    expect(reportLists, hasLength(2));
    expect(reportLists.where((entry) => entry.url == firstUrl), hasLength(1));
    final overwritten =
        reportLists.singleWhere((entry) => entry.url == firstUrl);
    expect(overwritten.title, 'レポート一覧（更新後）');
    expect(overwritten.items, ['課題C']);
    expect(reportLists.map((entry) => entry.url), contains(secondUrl));
  });

  test('saveReportList keeps only the 20 newest pages', () async {
    final store = GakujoActivityStore();
    final base = DateTime.now().subtract(const Duration(days: 2));

    await store.replaceReportLists([
      for (var i = 0; i < 20; i += 1)
        GakujoCachedReportList(
          title: '既存一覧$i',
          url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/report-list-$i',
          capturedAt: base.add(Duration(minutes: i)),
          items: const ['課題'],
        ),
    ]);
    final newest = GakujoCachedReportList(
      title: '最新一覧',
      url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/latest-report-list',
      capturedAt: base.add(const Duration(days: 1)),
      items: const ['最新課題'],
    );

    await store.saveReportList(newest);

    final reportLists = await store.loadReportLists();
    expect(reportLists, hasLength(20));
    expect(reportLists.first.url, newest.url);
    expect(reportLists.map((entry) => entry.title), isNot(contains('既存一覧0')));
  });

  test('concurrent favorite additions keep both pages', () async {
    final storage = DelayedMemorySecureStorage(
      readDelay: const Duration(milliseconds: 20),
    );
    final store = GakujoActivityStore(secureStorage: storage);
    final addedAt = DateTime.now();

    await Future.wait([
      store.addFavorite(
        GakujoFavoritePage(
          title: 'ページA',
          url: 'https://gakujo.iess.niigata-u.ac.jp/page-a',
          addedAt: addedAt,
        ),
      ),
      store.addFavorite(
        GakujoFavoritePage(
          title: 'ページB',
          url: 'https://gakujo.iess.niigata-u.ac.jp/page-b',
          addedAt: addedAt.add(const Duration(milliseconds: 1)),
        ),
      ),
    ]);

    final favorites = await store.loadFavorites();
    expect(favorites.map((favorite) => favorite.title), {'ページA', 'ページB'});
  });
}

class _FailingReadSecureStorage extends FlutterSecureStorage {
  _FailingReadSecureStorage({
    required Map<String, String> initialValues,
    required this.failingReadKeys,
    this.failingDeleteKeys = const {},
  }) : values = Map<String, String>.from(initialValues);

  final Map<String, String> values;
  final Set<String> failingReadKeys;
  final Set<String> failingDeleteKeys;
  final List<String> writeKeys = [];

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (failingReadKeys.contains(key)) {
      throw StateError('read failed for $key');
    }
    return values[key];
  }

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    writeKeys.add(key);
    if (value == null) {
      values.remove(key);
    } else {
      values[key] = value;
    }
  }
  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (failingDeleteKeys.contains(key)) throw StateError('delete failed');
    values.remove(key);
  }

}
