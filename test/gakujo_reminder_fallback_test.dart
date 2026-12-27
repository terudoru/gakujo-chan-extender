import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/gakujo_activity_store.dart';
import 'package:morebettergakujo_flutter/src/gakujo_app_settings.dart';
import 'package:morebettergakujo_flutter/src/gakujo_assignment.dart';
import 'package:morebettergakujo_flutter/src/gakujo_backup_export.dart';
import 'package:morebettergakujo_flutter/src/gakujo_backup_import.dart';
import 'package:morebettergakujo_flutter/src/gakujo_backup_restore.dart';
import 'package:morebettergakujo_flutter/src/gakujo_download_history_store.dart';
import 'package:morebettergakujo_flutter/src/gakujo_notification_service.dart';
import 'package:morebettergakujo_flutter/src/gakujo_notification_text.dart';

const _channel = MethodChannel('net.yoshida.morebettergakujo/notifications');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final calls = <MethodCall>[];

  void answer({
    required bool booksAhead,
    bool permissionGranted = true,
    bool notifyResult = true,
  }) {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (call) async {
      calls.add(call);
      if (call.method == 'scheduleReminders' && !booksAhead) {
        // What Windows answers: the runner does not implement it.
        throw MissingPluginException();
      }
      if (call.method == 'requestPermission') {
        return permissionGranted;
      }
      if (call.method == 'notifyDeadline') {
        return notifyResult;
      }
      return true;
    });
  }

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
  });

  GakujoReminder reminder(int id, Duration fromNow, {DateTime? now}) =>
      GakujoReminder(
        id: id,
        title: '【あと1時間】レポート $id',
        body: '科目　10/28 16:31まで',
        url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/x',
        at: (now ?? DateTime.now()).add(fromNow),
      );

  testWidgets('where the OS cannot book ahead, the open app reminds',
      (tester) async {
    answer(booksAhead: false);
    final clock = tester.binding.clock;
    final service = GakujoNotificationService(now: clock.now);

    expect(
      await service.scheduleReminders([
        reminder(1, const Duration(milliseconds: 100), now: clock.now()),
        reminder(2, const Duration(hours: 1), now: clock.now()),
      ]),
      isFalse,
    );
    await tester.pump(const Duration(milliseconds: 200));

    final shown = calls.where((call) => call.method == 'notifyDeadline');
    expect(shown.map((call) => (call.arguments as Map)['title']), [
      '【あと1時間】レポート 1',
    ]);

    // Booking again replaces the waiting reminder instead of adding to it.
    await service.scheduleReminders(const []);
    await tester.pump(const Duration(hours: 2));
    expect(
        calls.where((call) => call.method == 'notifyDeadline'), hasLength(1));
  });

  testWidgets('fallback re-arms when the wall clock moves backward', (
    tester,
  ) async {
    answer(booksAhead: false);
    var now = DateTime(2099, 10, 28, 12);
    final service = GakujoNotificationService(now: () => now);
    final at = now.add(const Duration(seconds: 10));
    final shown = <int>[];
    await service.scheduleReminders([
      GakujoReminder(id: 1, title: 'Report', body: '', url: '', at: at),
    ], onInAppReminder: (reminder) async => shown.add(reminder.id));
    try {
      now = now.subtract(const Duration(seconds: 5));
      await tester.pump(const Duration(seconds: 10));
      expect(shown, isEmpty);

      now = at.subtract(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 14));
      expect(shown, isEmpty);

      now = at;
      await tester.pump(const Duration(seconds: 1));
      expect(shown, [1]);
    } finally {
      await service.scheduleReminders(const []);
    }
  });

  testWidgets('a reminder whose timer runs late still comes on the clock',
      (tester) async {
    answer(booksAhead: false);
    var now = DateTime(2099, 10, 28, 12);
    final service = GakujoNotificationService(now: () => now);

    GakujoReminder at(int id, DateTime time) => GakujoReminder(
          id: id,
          title: 'レポート $id',
          body: '',
          url: '',
          at: time,
        );
    await service.scheduleReminders([
      at(1, DateTime(2099, 10, 28, 14)),
      at(2, DateTime(2099, 10, 28, 20)),
    ]);
    // The computer sleeps three hours; its timers do not count them.
    now = now.add(const Duration(hours: 3));
    await tester.pump(const Duration(minutes: 1));

    final shown = calls.where((call) => call.method == 'notifyDeadline');
    expect(shown.map((call) => (call.arguments as Map)['title']), [
      'レポート 1',
    ]);
    // The late timer does not remind again.
    await tester.pump(const Duration(hours: 2));
    expect(
        calls.where((call) => call.method == 'notifyDeadline'), hasLength(1));
    await service.scheduleReminders(const []);
  });

  testWidgets(
      'after sleep only the most urgent reminder of an assignment shows',
      (tester) async {
    answer(booksAhead: false);
    var now = DateTime(2099, 10, 28, 12);
    final service = GakujoNotificationService(now: () => now);

    GakujoReminder at(int id, String title, DateTime time) => GakujoReminder(
          id: id,
          title: title,
          body: '',
          url: '',
          at: time,
          assignmentId: 'レポート|263T0506|レポート２',
        );
    await service.scheduleReminders([
      at(1, '【あと1日】レポート２', DateTime(2099, 10, 29, 8, 45)),
      at(2, '【あと1時間】レポート２', DateTime(2099, 10, 30, 7, 45)),
    ]);
    // The computer sleeps until both offsets have passed.
    now = DateTime(2099, 10, 30, 8, 15);
    await tester.pump(const Duration(minutes: 1));

    final shown = calls.where((call) => call.method == 'notifyDeadline');
    expect(shown.map((call) => (call.arguments as Map)['title']),
        ['【あと1時間】レポート２']);
    await service.scheduleReminders(const []);
  });

  testWidgets('where the OS books ahead, the app does not remind as well',
      (tester) async {
    answer(booksAhead: true);
    final service = GakujoNotificationService();

    expect(
      await service.scheduleReminders([
        reminder(1, const Duration(milliseconds: 100)),
      ]),
      isTrue,
    );
    await tester.pump(const Duration(milliseconds: 200));

    expect(calls.map((call) => call.method), ['scheduleReminders']);
    expect(
      ((calls.single.arguments as Map)['reminders'] as List).single,
      containsPair('title', '【あと1時間】レポート 1'),
    );
    expect(((calls.single.arguments as Map)['reminders'] as List).single,
        isNot(contains('dueAtMillis')));
  });

  testWidgets('a refused permission is not asked again in the session',
      (tester) async {
    var asked = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (call) async {
      if (call.method == 'requestPermission') {
        asked += 1;
        return false;
      }
      return true;
    });
    final service = GakujoNotificationService();

    expect(await service.requestPermission(), isFalse);
    expect(await service.requestPermission(), isFalse);
    expect(asked, 1);
  });

  group('permission changes on resume', () {
    final now = DateTime.utc(2099, 10, 28, 12);
    const topics = {GakujoNotificationTopic.coursework};
    const preferences = GakujoNotificationPreferences(
      reminderOffsets: {GakujoReminderOffset.oneHour},
    );

    Future<GakujoDeadlineNotificationCoordinator> coordinator(
      GakujoNotificationService service,
    ) async {
      final store = GakujoActivityStore();
      await store.mergeAssignments([
        GakujoAssignment(
          kind: 'レポート',
          title: '課題',
          status: '未提出',
          course: '科目',
          dueAt: now.add(const Duration(hours: 3)),
          capturedAt: now,
        ),
      ]);
      await store.mergeDeadlines([
        GakujoDeadlineEntry(
          title: '課題',
          url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/report',
          dueText: '提出期限 2099/10/28 17:00',
          detectedAt: now,
        ),
      ]);
      return GakujoDeadlineNotificationCoordinator(
        activityStore: store,
        notificationService: service,
        now: () => now,
      );
    }

    for (final initiallyGranted in <bool?>[false, null]) {
      test('resume rebooks cached reminders after $initiallyGranted to granted',
          () async {
        final service = GakujoNotificationService(now: () => now);
        final notifications = await coordinator(service);
        answer(booksAhead: true, permissionGranted: false);
        if (initiallyGranted == false) {
          expect(await service.requestPermission(), isFalse);
        }
        answer(booksAhead: true);

        Future<void> resume() => notifications.onAppResumed(
              notificationsEnabled: true,
              topics: topics,
              preferences: preferences,
            );
        await resume();

        final booking = calls.singleWhere(
          (call) => call.method == 'scheduleReminders',
        );
        final reminders = (booking.arguments as Map)['reminders'] as List;
        expect(reminders, hasLength(1));
        expect(reminders.single['atMillis'],
            now.add(const Duration(hours: 2)).millisecondsSinceEpoch);
        expect(reminders.single['dueAtMillis'],
            now.add(const Duration(hours: 3)).millisecondsSinceEpoch);
        expect(
            calls.where((call) => call.method == 'requestPermission'), isEmpty);

        calls.clear();
        await resume();
        expect(calls.map((call) => call.method), ['checkPermission']);
      });
    }

    // An unknown state (null) falls back to the platform's silent request;
    // see 'platforms that cannot report permission still book on refresh'.
    for (final granted in <bool?>[false]) {
      test('resume and its refresh do not prompt when permission is $granted',
          () async {
        final service = GakujoNotificationService(now: () => now);
        final notifications = await coordinator(service);
        calls.clear();
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(_channel, (call) async {
          calls.add(call);
          expect(call.method, 'checkPermission');
          return granted;
        });

        await notifications.onAppResumed(
          notificationsEnabled: true,
          topics: topics,
          preferences: preferences,
        );
        await notifications.notifyPendingDeadlines(
          notificationsEnabled: true,
          allowPermissionRequest: false,
        );
        await notifications.syncReminders(
          notificationsEnabled: true,
          topics: topics,
          preferences: preferences,
          allowPermissionRequest: false,
        );
        // Steps with nothing to deliver return before checking; none prompts.
        expect(calls, isNotEmpty);
        expect(
            calls.map((call) => call.method), everyElement('checkPermission'));
      });
    }

    test('platforms that cannot report permission still book on refresh',
        () async {
      final service = GakujoNotificationService(now: () => now);
      final notifications = await coordinator(service);
      calls.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_channel, (call) async {
        calls.add(call);
        // Older runners do not implement checkPermission.
        if (call.method == 'checkPermission') throw MissingPluginException();
        return true;
      });
      await notifications.syncReminders(
        notificationsEnabled: true,
        topics: topics,
        preferences: preferences,
        allowPermissionRequest: false,
      );
      expect(calls.map((call) => call.method), contains('scheduleReminders'));
    });

    test('an Android check before the first prompt does not block the prompt',
        () async {
      final service = GakujoNotificationService(now: () => now);
      calls.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_channel, (call) async {
        calls.add(call);
        // Android 13+ reports "not enabled" until the student is asked.
        return call.method == 'checkPermission' ? false : true;
      });
      expect(await service.checkPermission(), isFalse);
      expect(await service.requestPermission(), isTrue);
      expect(calls.map((call) => call.method), contains('requestPermission'));
    });

    test('resume respects the app notification switch', () async {
      final service = GakujoNotificationService(now: () => now);
      final notifications = await coordinator(service);
      answer(booksAhead: true);
      await notifications.onAppResumed(
        notificationsEnabled: false,
        topics: topics,
        preferences: preferences,
      );
      expect(calls.map((call) => call.method), ['checkPermission']);
    });
  });

  group('catch-up reminders', () {
    late DateTime now;
    final services = <GakujoNotificationService>[];

    setUp(() {
      now = DateTime.utc(2099, 10, 28, 14, 30);
      answer(booksAhead: false);
    });

    tearDown(() async {
      for (final service in services) {
        await service.scheduleReminders(const []);
      }
      services.clear();
    });

    GakujoAssignment assignment({
      String title = '課題',
      String kind = 'レポート',
      String status = '未提出',
      String? notificationAccount,
      Duration dueIn = const Duration(minutes: 30),
    }) =>
        GakujoAssignment(
          kind: kind,
          title: title,
          status: status,
          course: '科目',
          dueAt: now.add(dueIn),
          capturedAt: now,
          notificationAccount: notificationAccount,
          url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/report',
        );

    GakujoDeadlineNotificationCoordinator coordinator(
      GakujoActivityStore store,
    ) {
      final service = GakujoNotificationService(now: () => now);
      services.add(service);
      return GakujoDeadlineNotificationCoordinator(
        activityStore: store,
        notificationService: service,
        now: () => now,
      );
    }

    Future<void> sync(
      GakujoDeadlineNotificationCoordinator coordinator, {
      bool enabled = true,
      Set<GakujoNotificationTopic> topics = const {
        GakujoNotificationTopic.coursework,
        GakujoNotificationTopic.survey,
      },
      GakujoNotificationPreferences preferences =
          const GakujoNotificationPreferences(),
    }) =>
        coordinator.syncReminders(
          notificationsEnabled: enabled,
          topics: topics,
          preferences: preferences,
        );

    Iterable<MethodCall> shown() =>
        calls.where((call) => call.method == 'notifyDeadline');

    (String, String) shownTitleAndAssignment(MethodCall call) {
      final arguments = call.arguments as Map;
      return (
        arguments['title'] as String,
        (arguments['body'] as String).split('\n').first,
      );
    }

    GakujoReminder onTimeReminder(GakujoAssignment assignment) => planReminders(
          assignments: [assignment],
          topics: {GakujoNotificationTopic.coursework},
          preferences: const GakujoNotificationPreferences(
            reminderOffsets: {GakujoReminderOffset.oneHour},
          ),
          now: assignment.dueAt.subtract(const Duration(hours: 2)),
        ).single;

    group('desktop reminder accounts', () {
      // Real timers: the history queue is static, so it cannot be awaited
      // across the fake clocks of several testWidgets.
      setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.windows);
      tearDown(() => debugDefaultTargetPlatformOverride = null);

      const preferences = GakujoNotificationPreferences(
        reminderOffsets: {GakujoReminderOffset.oneHour},
      );
      String? account;
      late GakujoNotificationService service;
      late GakujoDeadlineNotificationCoordinator notifications;

      Future<void> book() async {
        account = 'a';
        service = GakujoNotificationService(
          now: () => now,
          activeAccount: () => account,
        );
        final store = GakujoActivityStore();
        await store.mergeAssignments([
          assignment(
            notificationAccount: 'a',
            dueIn: const Duration(hours: 1, milliseconds: 50),
          ),
        ]);
        notifications = GakujoDeadlineNotificationCoordinator(
          activityStore: store,
          notificationService: service,
          now: () => now,
        );
        await sync(notifications, preferences: preferences);
        expect(shown(), isEmpty);
      }

      Future<void> fire() async {
        now = now.add(const Duration(seconds: 2));
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }

      for (final resync in [false, true]) {
        test('session expiry preserves the booking (resync: $resync)',
            () async {
          await book();
          account = null;
          if (resync) await sync(notifications, preferences: preferences);
          await fire();
          expect(shown(), hasLength(1));
          expect(await service.loadHistory('a'), isEmpty);
          account = 'a';
          expect((await service.loadHistory('a')).single.title, 'レポート（あと1時間）');
        });
      }

      test('a different active account blocks the timer', () async {
        await book();
        account = 'b';
        await fire();
        expect(shown(), isEmpty);
      });

      test('clearing history forgets the owner and cancels the timer',
          () async {
        await book();
        account = null;
        await service.clearHistory();
        expect(service.isForReminderAccount('a'), isFalse);
        account = 'a';
        await fire();
        expect(shown(), isEmpty);
      });

      test('a pending sync cannot restore cleared desktop bookings', () async {
        await book();
        final bookingStarted = Completer<void>();
        final finishBooking = Completer<void>();
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(_channel, (call) async {
          calls.add(call);
          if (call.method == 'scheduleReminders') {
            if ((call.arguments as Map)['reminders'].isNotEmpty) {
              bookingStarted.complete();
              await finishBooking.future;
            }
            throw MissingPluginException();
          }
          return true;
        });
        final pendingSync = sync(notifications, preferences: preferences);
        await bookingStarted.future;
        account = null;
        await service.clearHistory();
        finishBooking.complete();
        await pendingSync;
        account = 'a';
        await fire();
        expect(shown(), isEmpty);
      });

      test('logout cancels bookings until the next login sync', () async {
        await book();
        account = null;
        service.suspendInAppRemindersOnLogout();
        expect(service.isForReminderAccount('a'), isFalse);
        expect(service.isForReminderAccount(null), isFalse);
        await sync(notifications, preferences: preferences);
        expect((calls.last.arguments as Map)['reminders'], isEmpty);

        account = 'a';
        await fire();
        expect(shown(), isEmpty);
        await sync(notifications, preferences: preferences);
        expect(shown(), hasLength(1));
      });
    });

    for (final booksAhead in [true, false]) {
      testWidgets('unreadable assignments preserve bookings (OS: $booksAhead)',
          (tester) async {
        answer(booksAhead: booksAhead);
        final storage = _AssignmentReadFailureStorage();
        final store = GakujoActivityStore(secureStorage: storage);
        await store.mergeAssignments([
          assignment(dueIn: const Duration(hours: 1, seconds: 1)),
        ], isWholeList: true);
        final first = coordinator(store);
        const preferences = GakujoNotificationPreferences(
          reminderOffsets: {GakujoReminderOffset.oneHour},
        );
        await sync(first, preferences: preferences);
        final booking = calls.singleWhere(
          (call) => call.method == 'scheduleReminders',
        );
        expect((booking.arguments as Map)['reminders'], hasLength(1));

        storage.failAssignmentReads = true;
        calls.clear();
        await sync(first, preferences: preferences);
        expect(storage.failedReads, 1);
        expect(calls, isEmpty);
        if (!booksAhead) {
          now = now.add(const Duration(seconds: 2));
          await tester.pump(const Duration(seconds: 2));
          expect(shown(), hasLength(1));
        }

        final failedReads = storage.failedReads;
        calls.clear();
        await sync(first, enabled: false, preferences: preferences);
        expect(storage.failedReads, failedReads);
        expect(calls.map((call) => call.method), ['scheduleReminders']);
        expect((calls.single.arguments as Map)['reminders'], isEmpty);

        // Turning every offset off cancels bookings without reading them.
        calls.clear();
        await sync(
          first,
          preferences: const GakujoNotificationPreferences(reminderOffsets: {}),
        );
        expect(storage.failedReads, failedReads);
        expect(calls.map((call) => call.method), ['scheduleReminders']);
        expect((calls.single.arguments as Map)['reminders'], isEmpty);

        storage.failAssignmentReads = false;
        await store.mergeAssignments([], isWholeList: true);
        calls.clear();
        await sync(first, preferences: preferences);
        expect(calls.map((call) => call.method), ['scheduleReminders']);
        expect((calls.single.arguments as Map)['reminders'], isEmpty);
      });
    }

    test('late titles floor the remaining time and only replace a suffix', () {
      const title = '課題（あと3日）';
      expect(lateReminderTitle(title, const Duration(hours: 47)), '課題（あと1日）');
      expect(lateReminderTitle(title, const Duration(minutes: 179)), '課題（あと2時間）');
      expect(lateReminderTitle(title, const Duration(seconds: 179)), '課題（あと2分）');
      expect(lateReminderTitle(title, const Duration(seconds: 1)), '課題（あと1分）');
      expect(lateReminderTitle('$title A', const Duration(hours: 2)), '$title A');
    });

    test('the title changes starting five minutes after the trigger', () async {
      final store = GakujoActivityStore();
      await store.mergeAssignments([
        assignment(title: 'before', dueIn: const Duration(minutes: 55, seconds: 1)),
        assignment(title: 'at', dueIn: const Duration(minutes: 55)),
      ]);
      await sync(coordinator(store));
      expect(shown().map(shownTitleAndAssignment), unorderedEquals([
        ('レポート（あと1時間）', 'before'),
        ('レポート（あと55分）', 'at'),
      ]));
    });

    test('a late reminder is shown once across syncs and a restart', () async {
      final store = GakujoActivityStore();
      final open = assignment();
      final expected = onTimeReminder(open);
      await store.mergeAssignments([open]);
      final first = coordinator(store);

      await Future.wait([sync(first), sync(first)]);

      expect(shown().single.arguments, {
        'title': 'レポート（あと30分）',
        'body': '課題\n科目\n10/29 00:00まで',
        'url': open.url,
      });
      expect((shown().single.arguments as Map)['title'],
          lateReminderTitle(expected.title, open.dueAt.difference(now)));
      expect((shown().single.arguments as Map)['body'], expected.body);
      expect(await store.loadNotifiedDeadlineKeys(), {
        'reminder|${expected.assignmentId}|${expected.at.millisecondsSinceEpoch}',
      });

      // A new coordinator, service and store read the persisted key.
      final restartedStore = GakujoActivityStore();
      await sync(coordinator(restartedStore));

      expect(shown(), hasLength(1));
      expect(await restartedStore.loadNotifiedDeadlineKeys(), {
        'reminder|${expected.assignmentId}|${expected.at.millisecondsSinceEpoch}',
      });
    });

    test(
        'delivery history survives a same-title kind appearing or disappearing',
        () async {
      for (final history in [
        'new',
        'legacy',
        'collision',
        'bareLegacy',
        'bareCollision',
      ]) {
        FlutterSecureStorage.setMockInitialValues({});
        calls.clear();
        final store = GakujoActivityStore();
        final open = assignment();
        // A submitted quiz still changes the report's OS booking id.
        final quiz = assignment(kind: '小テスト', status: '提出済');
        final original = onTimeReminder(open);
        final colliding = <GakujoReminder>[];
        planReminders(
          assignments: [open, quiz],
          topics: {GakujoNotificationTopic.coursework},
          preferences: const GakujoNotificationPreferences(
            reminderOffsets: {GakujoReminderOffset.oneHour},
          ),
          now: now,
          lateReminders: colliding,
        );
        expect(colliding.single.id, isNot(original.id));
        if (history != 'new') {
          final id = history.toLowerCase().contains('collision')
              ? colliding.single.id
              : original.id;
          await store.addNotifiedDeadlineKeys([
            history.startsWith('bare')
                ? 'reminder|$id'
                : 'reminder|$id|${original.at.millisecondsSinceEpoch}',
          ]);
        }
        for (final assignments in [
          [open],
          [open, quiz],
          [open],
        ]) {
          await store.mergeAssignments(assignments, isWholeList: true);
          await sync(coordinator(GakujoActivityStore()));
          expect(shown(), hasLength(history == 'new' ? 1 : 0), reason: history);
        }
        if (history == 'new') {
          expect(await store.loadNotifiedDeadlineKeys(), {
            'reminder|${open.id}|${original.at.millisecondsSinceEpoch}',
          });
        }
      }
    });

    test('a pre-upgrade reminder key prevents catch-up replay', () async {
      final store = GakujoActivityStore();
      final open = assignment();
      // The pre-upgrade hash of 科目|課題|one_hour.
      const oldId = 127832593;
      await store.mergeAssignments([open]);
      await store.addNotifiedDeadlineKeys(['reminder|$oldId']);

      await sync(coordinator(store));

      expect(onTimeReminder(open).id, oldId);
      expect(shown(), isEmpty);
      expect(await store.loadNotifiedDeadlineKeys(), {
        'reminder|$oldId',
        'reminder|$oldId|legacySeen|${now.millisecondsSinceEpoch}',
      });
    });

    test('an extended deadline can deliver the same reminder id at a new time',
        () async {
      final store = GakujoActivityStore();
      final original = assignment();
      final firstReminder = onTimeReminder(original);
      await store.mergeAssignments([original]);
      await sync(coordinator(store));
      expect(shown(), hasLength(1));

      now = now.add(const Duration(days: 1));
      final extended = assignment();
      final secondReminder = onTimeReminder(extended);
      expect(secondReminder.id, firstReminder.id);
      expect(secondReminder.at, isNot(firstReminder.at));
      final restartedStore = GakujoActivityStore();
      await restartedStore.mergeAssignments([extended]);
      final restarted = coordinator(restartedStore);
      await sync(restarted);
      await sync(restarted);

      expect(shown(), hasLength(2));
      expect(await restartedStore.loadNotifiedDeadlineKeys(), {
        'reminder|${firstReminder.assignmentId}|${firstReminder.at.millisecondsSinceEpoch}',
        'reminder|${secondReminder.assignmentId}|${secondReminder.at.millisecondsSinceEpoch}',
      });
    });

    test('legacy suppression ends at the original first-seen trigger window',
        () async {
      // Only the one-hour reminder: a three-hour deadline already passed the
      // one-day reminder, which would show as an unrelated catch-up.
      const oneHourOnly = GakujoNotificationPreferences(
        reminderOffsets: {GakujoReminderOffset.oneHour},
      );
      final store = GakujoActivityStore();
      final firstSeen = now;
      final original = assignment(dueIn: const Duration(hours: 3));
      final id = onTimeReminder(original).id;
      await store.mergeAssignments([original]);
      await store.addNotifiedDeadlineKeys(['reminder|$id']);
      await sync(coordinator(store), preferences: oneHourOnly);
      expect(shown(), isEmpty);

      // A restart two hours later must not renew the migration window.
      now = firstSeen.add(const Duration(hours: 2));
      final atBoundary = assignment(dueIn: const Duration(hours: 1));
      final restartedStore = GakujoActivityStore();
      await restartedStore.mergeAssignments([atBoundary]);
      await sync(coordinator(restartedStore), preferences: oneHourOnly);
      expect(shown(), isEmpty);

      now = now.add(const Duration(milliseconds: 1));
      final beyondBoundary = assignment(dueIn: const Duration(hours: 1));
      await restartedStore.mergeAssignments([beyondBoundary]);
      final restarted = coordinator(restartedStore);
      await sync(restarted, preferences: oneHourOnly);
      await sync(restarted, preferences: oneHourOnly);
      expect(shown(), hasLength(1));
      expect(await restartedStore.loadNotifiedDeadlineKeys(), {
        'reminder|$id',
        'reminder|$id|legacySeen|${firstSeen.millisecondsSinceEpoch}',
        'reminder|${beyondBoundary.id}|${onTimeReminder(beyondBoundary).at.millisecondsSinceEpoch}',
      });
    });

    testWidgets('a reminder delayed past closing is skipped and marked done',
        (tester) async {
      final store = GakujoActivityStore();
      final open = assignment(dueIn: const Duration(hours: 1, seconds: 1));
      final expected = onTimeReminder(open);
      await store.mergeAssignments([open]);
      final first = coordinator(store);
      await sync(
        first,
        preferences: const GakujoNotificationPreferences(
          reminderOffsets: {GakujoReminderOffset.oneHour},
        ),
      );

      // Sleep takes the wall clock past closing before either timer runs.
      now = open.dueAt;
      await tester.pump(const Duration(minutes: 1));

      expect(shown(), isEmpty);
      expect(await store.loadNotifiedDeadlineKeys(), {
        'reminder|${expected.assignmentId}|${expected.at.millisecondsSinceEpoch}',
      });
      // Moving the clock back into the catch-up window must not replay it.
      now = open.dueAt.subtract(const Duration(minutes: 30));
      await sync(first);
      expect(shown(), isEmpty);
    });

    test('backup round trip does not repeat a Windows catch-up reminder',
        () async {
      final source = GakujoActivityStore();
      final open = assignment();
      final expected = onTimeReminder(open);
      final key =
          'reminder|${expected.assignmentId}|${expected.at.millisecondsSinceEpoch}';
      await source.mergeAssignments([open]);
      await sync(coordinator(source));
      expect(shown(), hasLength(1));
      expect(await source.loadNotifiedDeadlineKeys(), {key});

      final payload = await readGakujoBackupPayload(
        currentSettings: () => const GakujoAppSettings(),
        settingsStore: GakujoAppSettingsStore(),
        historyStore: GakujoDownloadHistoryStore(),
        activityStore: source,
      );
      FlutterSecureStorage.setMockInitialValues({});
      final target = GakujoActivityStore();
      await restoreGakujoBackup(
        backup: parseGakujoBackup(jsonEncode(payload)),
        settingsStore: GakujoAppSettingsStore(),
        historyStore: GakujoDownloadHistoryStore(),
        activityStore: target,
        isAllowedUrl: (_) => true,
        isAllowedNavigationUrl: (_) => true,
      );
      expect(await target.loadNotifiedDeadlineKeys(), {key});
      // Assignments are rediscovered by the next scan, rather than backed up.
      await target.mergeAssignments([open]);
      final restoredCoordinator = coordinator(target);
      await sync(restoredCoordinator);
      await sync(restoredCoordinator);
      expect(shown(), hasLength(1));
    });

    test('deadlines at or before now do not get catch-up reminders', () async {
      final store = GakujoActivityStore();
      await store.mergeAssignments([
        assignment(title: '終了済み', dueIn: const Duration(minutes: -1)),
        assignment(title: '今締切', dueIn: Duration.zero),
      ]);

      await sync(coordinator(store));

      expect(shown(), isEmpty);
      expect(await store.loadNotifiedDeadlineKeys(), isEmpty);
    });

    String triggerKey(GakujoAssignment assignment, GakujoReminderOffset offset) {
      final at = assignment.dueAt.subtract(offset.before);
      return 'reminder|${assignment.id}|${at.millisecondsSinceEpoch}';
    }

    test('only the latest elapsed chosen offset per assignment is shown',
        () async {
      final store = GakujoActivityStore();
      final soon = assignment(title: 'まもなく');
      final later = assignment(title: '2時間後', dueIn: const Duration(hours: 2));
      await store.mergeAssignments([soon, later]);
      final first = coordinator(store);
      const preferences = GakujoNotificationPreferences(
        reminderOffsets: {...GakujoReminderOffset.values},
      );

      await sync(first, preferences: preferences);
      await sync(first, preferences: preferences);

      expect(
        shown().map(shownTitleAndAssignment),
        unorderedEquals([
          ('レポート（あと30分）', 'まもなく'),
          ('レポート（あと2時間）', '2時間後'),
        ]),
      );
      expect(await store.loadNotifiedDeadlineKeys(), {
        triggerKey(soon, GakujoReminderOffset.oneHour),
        triggerKey(later, GakujoReminderOffset.threeHours),
      });
    });

    test('an elapsed offset exactly at now is eligible', () async {
      final store = GakujoActivityStore();
      await store.mergeAssignments([
        assignment(dueIn: const Duration(hours: 1)),
      ]);

      await sync(coordinator(store));

      expect(
        shownTitleAndAssignment(shown().single),
        ('レポート（あと1時間）', '課題'),
      );
    });

    test('unchosen offsets are excluded from catch-up reminders', () async {
      final store = GakujoActivityStore();
      final open = assignment();
      await store.mergeAssignments([open]);

      await sync(
        coordinator(store),
        preferences: const GakujoNotificationPreferences(
          reminderOffsets: {GakujoReminderOffset.oneDay},
        ),
      );

      expect(
        shownTitleAndAssignment(shown().single),
        ('レポート（あと30分）', '課題'),
      );
      expect(await store.loadNotifiedDeadlineKeys(), {
        triggerKey(open, GakujoReminderOffset.oneDay),
      });
    });

    for (final dueIn in [
      const Duration(minutes: 30),
      const Duration(hours: 2),
    ]) {
      test('OS bookings skip catch-up reminders with deadline in $dueIn',
          () async {
        answer(booksAhead: true);
        final store = GakujoActivityStore();
        await store.mergeAssignments([assignment(dueIn: dueIn)]);

        await sync(coordinator(store));

        expect(shown(), isEmpty);
        expect(await store.loadNotifiedDeadlineKeys(), isEmpty);
        if (dueIn < const Duration(hours: 1)) {
          expect(calls.map((call) => call.method), ['scheduleReminders']);
        }
      });
    }

    test('late reminders respect topics and submitted status',
        () async {
      final store = GakujoActivityStore();
      await store.mergeAssignments([
        assignment(title: '未提出'),
        assignment(title: '提出済み', status: '提出済'),
        assignment(title: '授業評価', kind: 'アンケート'),
      ]);
      final first = coordinator(store);

      await sync(first, topics: {});
      expect(shown(), isEmpty);

      await sync(first, topics: {GakujoNotificationTopic.survey});
      expect(
        shown().map(shownTitleAndAssignment),
        [('アンケート（あと30分）', '授業評価')],
      );
      await sync(first, topics: {GakujoNotificationTopic.coursework});
      expect(shown(), hasLength(2));
      expect(
        shownTitleAndAssignment(shown().last),
        ('レポート（あと30分）', '未提出'),
      );
      await sync(
        first,
        preferences: const GakujoNotificationPreferences(skipSubmitted: false),
      );
      expect(shown(), hasLength(3));
      expect(
        shownTitleAndAssignment(shown().last),
        ('レポート（あと30分）', '提出済み'),
      );
    });

    test('disabled notifications or offsets do not show late reminders',
        () async {
      final store = GakujoActivityStore();
      await store.mergeAssignments([assignment()]);
      final first = coordinator(store);

      await sync(first, enabled: false);
      await sync(
        first,
        preferences: const GakujoNotificationPreferences(reminderOffsets: {}),
      );

      expect(shown(), isEmpty);
      expect(await store.loadNotifiedDeadlineKeys(), isEmpty);
      expect(
        calls.where((call) => call.method == 'requestPermission'),
        isEmpty,
      );
    });

    test('late reminders require permission and stay eligible after refusal',
        () async {
      answer(booksAhead: false, permissionGranted: false);
      final store = GakujoActivityStore();
      await store.mergeAssignments([assignment()]);
      final first = coordinator(store);

      await sync(first);
      expect(shown(), isEmpty);
      expect(await store.loadNotifiedDeadlineKeys(), isEmpty);

      answer(booksAhead: false);
      services.single.forgetRefusal();
      await sync(first);
      expect(shown(), hasLength(1));
    });

    test('an unsuccessful late notification can be retried', () async {
      answer(booksAhead: false, notifyResult: false);
      final store = GakujoActivityStore();
      await store.mergeAssignments([assignment()]);
      final first = coordinator(store);

      await sync(first);
      expect(shown(), hasLength(1));
      expect(await store.loadNotifiedDeadlineKeys(), isEmpty);

      answer(booksAhead: false);
      await sync(first);
      expect(shown(), hasLength(1));
      expect(await store.loadNotifiedDeadlineKeys(), hasLength(1));
    });

    testWidgets(
        'armed timers recheck submitted, withdrawn and changed deadlines',
        (tester) async {
      final store = GakujoActivityStore();
      const dueIn = Duration(hours: 1, seconds: 1);
      final submitted = assignment(title: 'submitted', dueIn: dueIn);
      final withdrawn = assignment(title: 'withdrawn', dueIn: dueIn);
      final extended = assignment(title: 'extended', dueIn: dueIn);
      final unchanged = assignment(title: 'unchanged', dueIn: dueIn);
      await store.mergeAssignments([submitted, withdrawn, extended, unchanged],
          isWholeList: true);
      await sync(
        coordinator(store),
        preferences: const GakujoNotificationPreferences(
          reminderOffsets: {GakujoReminderOffset.oneHour},
        ),
      );
      expect(shown(), isEmpty);

      // Update the store without rebooking: the already armed timers must check.
      await store.mergeAssignments([
        assignment(title: submitted.title, status: '提出済', dueIn: dueIn),
        assignment(title: extended.title, dueIn: const Duration(hours: 2)),
        unchanged,
      ], isWholeList: true);
      now = now.add(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));

      expect(shown().map(shownTitleAndAssignment),
          [('レポート（あと1時間）', 'unchanged')]);
      expect(await store.loadNotifiedDeadlineKeys(), {
        'reminder|${unchanged.id}|${onTimeReminder(unchanged).at.millisecondsSinceEpoch}',
      });
    });

    testWidgets('armed reminders fail open only when the assignment read fails',
        (tester) async {
      for (final failRead in [true, false]) {
        final storage = _AssignmentReadFailureStorage();
        final store = GakujoActivityStore(secureStorage: storage);
        final open = assignment(
          title: failRead ? 'read failed' : 'empty list',
          dueIn: const Duration(hours: 1, seconds: 1),
        );
        await store.mergeAssignments([open], isWholeList: true);
        await sync(
          coordinator(store),
          preferences: const GakujoNotificationPreferences(
            reminderOffsets: {GakujoReminderOffset.oneHour},
          ),
        );
        if (failRead) {
          storage.failAssignmentReads = true;
        } else {
          await store.mergeAssignments([], isWholeList: true);
        }

        now = now.add(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 2));

        expect(shown().map(shownTitleAndAssignment),
            [('レポート（あと1時間）', 'read failed')]);
        expect(storage.failedReads, failRead ? 1 : 0);
      }
    });

    testWidgets('an on-time in-app reminder is not shown again as late',
        (tester) async {
      final store = GakujoActivityStore();
      final open = assignment(dueIn: const Duration(hours: 1, seconds: 1));
      final expected = onTimeReminder(open);
      await store.mergeAssignments([open]);
      final first = coordinator(store);

      await sync(
        first,
        preferences: const GakujoNotificationPreferences(
          reminderOffsets: {GakujoReminderOffset.oneHour},
        ),
      );
      expect(shown(), isEmpty);

      now = now.add(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));

      // The timer must show and persist it before any catch-up sync runs.
      expect(shown(), hasLength(1));
      expect(await store.loadNotifiedDeadlineKeys(), {
        'reminder|${expected.assignmentId}|${expected.at.millisecondsSinceEpoch}',
      });

      await sync(first);
      await sync(coordinator(GakujoActivityStore()));
      expect(shown(), hasLength(1));
    });
  });
}

class _AssignmentReadFailureStorage extends FlutterSecureStorage {
  bool failAssignmentReads = false;
  int failedReads = 0;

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
    if (failAssignmentReads && key == 'more_better_gakujo_assignments') {
      failedReads += 1;
      throw StateError('assignment read failed');
    }
    return super.read(key: key);
  }
}
