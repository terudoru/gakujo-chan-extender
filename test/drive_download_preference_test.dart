import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/gakujo_download_service.dart';
import 'package:morebettergakujo_flutter/src/star_sync/drive_download_preference.dart';
import 'package:morebettergakujo_flutter/src/gakujo_activity_store.dart';
import 'package:morebettergakujo_flutter/src/star_sync/star_sync_engine.dart';

import 'support/memory_secure_storage.dart';

void main() {
  late Directory directory;
  late File legacy;
  late MemorySecureStorage storage;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('drive_preference_test');
    legacy = File('${directory.path}/drive_downloads_enabled');
    storage = MemorySecureStorage();
  });

  tearDown(() async => directory.delete(recursive: true));

  test('migrates the old toggle without trusting an unknown account', () async {
    await legacy.writeAsString('true');
    final preference = DriveDownloadPreference(storage: storage);
    await preference.load(legacy);
    expect(preference.enabled, isTrue);
    expect(preference.matches(starSyncAccountHash('student')), isFalse);
    expect(await legacy.exists(), isFalse);
    final reloaded = DriveDownloadPreference(storage: storage);
    await reloaded.load(legacy);
    expect(reloaded.enabled, isTrue);
    expect(reloaded.boundAccount, isNull);
  });

  test('binding survives restart and matches only the original login', () async {
    final preference = DriveDownloadPreference(storage: storage);
    final account = starSyncAccountHash(' student ');
    await preference.save(true, account, 'a@example.com');
    final reloaded = DriveDownloadPreference(storage: storage);
    await reloaded.load(legacy);
    expect(reloaded.matches(starSyncAccountHash('student'), 'a@example.com'), isTrue);
    expect(reloaded.matches(starSyncAccountHash('other'), 'a@example.com'), isFalse);
    expect(reloaded.matches(null, 'a@example.com'), isFalse);
    expect(reloaded.matches(account, 'b@example.com'), isFalse);
    expect(reloaded.boundGoogleEmail, 'a@example.com');
    expect(reloaded.matches(starSyncAccountHash('student'), 'a@example.com'), isTrue);
    await reloaded.save(false, null);
    expect(reloaded.matches(account), isFalse);
  });

  for (final raw in [null, '{"enabled":true,"boundAccount":"new","boundGoogleEmail":7}']) {
    test('reload forgets stale Drive bindings for ${raw == null ? 'absent' : 'invalid'} settings', () async {
      final preference = DriveDownloadPreference(storage: storage);
      await preference.save(true, 'old', 'a@example.com');
      await preference.saveFolder('folder', 'School', 'a@example.com');
      if (raw == null) {
        storage.values.remove(DriveDownloadPreference.key);
        await preference.load(legacy);
      } else {
        storage.values[DriveDownloadPreference.key] = raw;
        await expectLater(preference.load(legacy), throwsA(isA<TypeError>()));
      }
      expect(preference.enabled, isFalse);
      expect(preference.boundAccount, isNull);
      expect(preference.boundGoogleEmail, isNull);
      expect(preference.folderIdFor('a@example.com'), isNull);
      expect(storage.values[DriveDownloadPreference.key], raw);
    });
  }

  test('legacy migration cannot carry a previously selected folder', () async {
    final preference = DriveDownloadPreference(storage: storage);
    await preference.saveFolder('folder', 'School', 'a@example.com');
    storage.values.clear();
    await legacy.writeAsString('true');
    await preference.load(legacy);
    final reloaded = DriveDownloadPreference(storage: storage);
    await reloaded.load(legacy);
    expect(reloaded.folderId, isNull);
    expect(reloaded.matches('old', 'a@example.com'), isFalse);
  });

  test('download origin must match the current binding', () async {
    final preference = DriveDownloadPreference(storage: storage);
    await preference.save(true, 'A', 'a@example.com');
    expect(preference.matchesUpload(null, 'a@example.com', 'A', 'a@example.com'), isFalse);
    expect(preference.matchesUpload('A', 'a@example.com', null, 'a@example.com'), isFalse);
    expect(preference.matchesUpload('A', 'a@example.com', 'B', 'a@example.com'), isFalse);
    expect(preference.matchesUpload('A', 'a@example.com', 'A', 'b@example.com'), isFalse);
    expect(preference.matchesUpload('A', 'a@example.com', 'A', 'a@example.com'), isTrue);
  });

  test('clear removes stored notification times', () async {
    const key = 'more_better_gakujo_notified_deadline_times';
    await storage.write(key: key, value: '{"old":"2026-01-01T00:00:00Z"}');
    await GakujoActivityStore(secureStorage: storage).clearNotifiedDeadlineTimes();
    expect(storage.values, isNot(contains(key)));
  });

  test('clear removes the toggle and account binding', () async {
    final preference = DriveDownloadPreference(storage: storage);
    await preference.save(true, starSyncAccountHash('student'));
    await preference.clear();
    expect(storage.values, isNot(contains(DriveDownloadPreference.key)));
    expect(preference.enabled, isFalse);
    expect(preference.boundAccount, isNull);
  });

  test('folder persists across reload and toggle changes for its account', () async {
    final preference = DriveDownloadPreference(storage: storage);
    await preference.save(true, 'account', 'a@example.com');
    await preference.saveFolder('folder', 'School', 'a@example.com');
    await preference.save(false, null);
    await preference.save(true, 'account', 'a@example.com');
    final reloaded = DriveDownloadPreference(storage: storage);
    await reloaded.load(legacy);
    expect(reloaded.folderIdFor('a@example.com'), 'folder');
    expect(reloaded.folderNameFor('a@example.com'), 'School');
    expect(reloaded.folderIdFor('b@example.com'), isNull);
    expect(reloaded.folderNameFor(null), isNull);
    await reloaded.clear();
    expect(reloaded.folderIdFor('a@example.com'), isNull);
    expect(storage.values, isNot(contains(DriveDownloadPreference.key)));
  });

  test('old JSON loads and clearing a folder keeps the toggle', () async {
    await storage.write(
      key: DriveDownloadPreference.key,
      value: '{"enabled":true,"boundAccount":"account","boundGoogleEmail":"a@example.com"}',
    );
    final preference = DriveDownloadPreference(storage: storage);
    await preference.load(legacy);
    expect(preference.enabled, isTrue);
    expect(preference.folderIdFor('a@example.com'), isNull);
    await preference.saveFolder('folder', 'School', 'a@example.com');
    await preference.saveFolder(null, 'ignored', 'a@example.com');
    final reloaded = DriveDownloadPreference(storage: storage);
    await reloaded.load(legacy);
    expect(reloaded.enabled, isTrue);
    expect(reloaded.folderId, isNull);
    expect(reloaded.folderName, isNull);
    expect(reloaded.folderEmail, isNull);
  });

  test('a failed upload releases its snapshot and the next job runs', () async {
    final queue = DriveDownloadQueue();
    final events = <String>[];
    final resume = Completer<void>();
    final done = Completer<void>();
    queue.add((_) async {
      await resume.future;
      throw StateError('transfer interrupted');
    }, cleanUp: () async => events.add('first cleanup'));
    queue.add((_) async => events.add('second upload'), cleanUp: () async {
      events.add('second cleanup');
      done.complete();
    });
    resume.complete();
    await done.future.timeout(const Duration(seconds: 2));
    expect(events, ['first cleanup', 'second upload', 'second cleanup']);
  });

  test('cancellation drops waiting jobs and invalidates the active job', () async {
    final queue = DriveDownloadQueue();
    final started = Completer<void>();
    final resume = Completer<void>();
    final finished = Completer<void>();
    final calls = <String>[];
    queue.add((generation) async {
      calls.add('started');
      started.complete();
      await resume.future;
      if (queue.isCurrent(generation)) calls.add('request');
      finished.complete();
    });
    await started.future;
    queue.add((_) async => calls.add('queued'));
    queue.cancel();
    resume.complete();
    await finished.future;
    expect(calls, ['started']);
  });

  test('queued snapshots are immutable and cleaned on completion or cancel', () async {
    final queue = DriveDownloadQueue();
    final started = Completer<void>();
    final resume = Completer<void>();
    final completed = Completer<void>();
    queue.add((_) async {
      started.complete();
      await resume.future;
    });
    await started.future;
    final directory = await Directory.systemTemp.createTemp('mbg-drive-test-');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/notes.pdf');
    await file.writeAsBytes([1]);
    final first = await GakujoDownloadSnapshot.capture(file.openRead());
    await file.writeAsBytes([2]);
    List<int>? uploaded;
    queue.add((_) async {
      uploaded = await first.openRead().expand((bytes) => bytes).toList();
    }, cleanUp: () async {
      await first.dispose();
      completed.complete();
    });
    resume.complete();
    await completed.future;
    expect(uploaded, [1]);
    await expectLater(first.openRead().drain<void>(),
        throwsA(isA<FileSystemException>()));

    final blocked = Completer<void>();
    final blockedStarted = Completer<void>();
    queue.add((_) async {
      blockedStarted.complete();
      await blocked.future;
    });
    await blockedStarted.future;
    final second = await GakujoDownloadSnapshot.capture(file.openRead());
    final discarded = Completer<void>();
    var ran = false;
    queue.add((_) async { ran = true; }, cleanUp: () async {
      await second.dispose();
      discarded.complete();
    });
    queue.cancel();
    await discarded.future;
    expect(ran, isFalse);
    await expectLater(second.openRead().drain<void>(),
        throwsA(isA<FileSystemException>()));
    blocked.complete();
  });
}
