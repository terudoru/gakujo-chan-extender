import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/gakujo_activity_store.dart';
import 'package:morebettergakujo_flutter/src/gakujo_app_settings.dart';
import 'package:morebettergakujo_flutter/src/gakujo_backup_restore.dart';
import 'package:morebettergakujo_flutter/src/gakujo_download_history_store.dart';
import 'package:morebettergakujo_flutter/src/gakujo_web_app.dart'
    show applyGakujoSyncedSettings;
import 'package:morebettergakujo_flutter/src/secure_storage_transaction.dart';
import 'package:morebettergakujo_flutter/src/star_sync/star_sync_adapters.dart';
import 'package:morebettergakujo_flutter/src/star_sync/star_sync_collections.dart';
import 'package:morebettergakujo_flutter/src/star_sync/star_sync_config.dart';
import 'package:morebettergakujo_flutter/src/star_sync/star_sync_crypto.dart';
import 'package:morebettergakujo_flutter/src/star_sync/star_sync_engine.dart';
import 'package:morebettergakujo_flutter/src/star_sync/star_sync_google_auth.dart';
import 'package:morebettergakujo_flutter/src/star_sync/star_sync_quota_meter.dart';
import 'package:morebettergakujo_flutter/src/star_sync/star_sync_document.dart';
import 'package:morebettergakujo_flutter/src/star_sync/star_sync_transport.dart';

import 'support/memory_secure_storage.dart';
import 'support/star_sync_fakes.dart';

typedef _Storage = StarSyncFakeStorage;

class _Transport extends StarSyncFakeTransport {
  _Transport() : super(yieldForMissingHooks: true);
}

class _DelayedActivityStore extends GakujoActivityStore {
  _DelayedActivityStore(_Storage storage) : super(secureStorage: storage);

  Completer<void>? started;
  Completer<void>? release;
  bool delayStars = false;
  bool delayFavorites = false;

  Future<void> _wait() async {
    started!.complete();
    await release!.future;
  }

  @override
  Future<T> transformStarredMessages<T>(
    Future<({List<GakujoStarredMessage> next, T result})> Function(
      List<GakujoStarredMessage> current,
    )
    transform, {
    void Function()? beforeWrite,
  }) async {
    if (!delayStars) {
      return super.transformStarredMessages(
        transform,
        beforeWrite: beforeWrite,
      );
    }
    delayStars = false;
    return super.transformStarredMessages((current) async {
      final result = await transform(current);
      await _wait();
      return result;
    }, beforeWrite: beforeWrite);
  }

  @override
  Future<bool> compareAndReplaceFavorites(
    List<GakujoFavoritePage> entries, {
    required Map<String, Object?> basedOn,
    void Function()? beforeWrite,
  }) async {
    if (delayFavorites) {
      delayFavorites = false;
      await _wait();
    }
    return super.compareAndReplaceFavorites(
      entries,
      basedOn: basedOn,
      beforeWrite: beforeWrite,
    );
  }
}

class _GoogleAuth implements StarSyncGoogleAuth {
  @override
  String? currentEmail = 'a@example.com';
  @override
  int generation = 0;
  Completer<void>? tokenRelease;

  @override
  Future<String> accessToken({bool forceRefresh = false}) async {
    await tokenRelease?.future;
    return currentEmail!;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _AccountTransport implements StarSyncTransport {
  _AccountTransport(this.session, this.remotes);
  final StarSyncGoogleAuthSession session;
  final Map<String, _Transport> remotes;

  Future<_Transport> _remote() async => remotes[await session.accessToken()]!;
  @override
  Future<void> ensureDirectory(String path) async =>
      (await _remote()).ensureDirectory(path);
  @override
  Future<List<StarSyncRemoteEntry>> list(String directory) async =>
      (await _remote()).list(directory);
  @override
  Future<StarSyncRemoteObject?> get(
    String path, {
    int maxBytes = starSyncDefaultMaxBytes,
  }) async => (await _remote()).get(path, maxBytes: maxBytes);
  @override
  Future<void> put(
    String path,
    List<int> bytes, {
    bool createOnly = false,
  }) async => (await _remote()).put(path, bytes, createOnly: createOnly);
  @override
  Future<void> delete(String path) async => (await _remote()).delete(path);
  @override
  void close() {}
}

class _TestTimer implements Timer {
  _TestTimer(this.callback);
  final void Function() callback;
  bool active = true;
  @override
  bool get isActive => active;
  @override
  int get tick => active ? 0 : 1;
  @override
  void cancel() => active = false;
  void fire() {
    if (!active) return;
    active = false;
    callback();
  }
}

class _Collection extends StarSyncCollection {
  _Collection(this.name, {this.growOnly = false, this.maxLive, this.order});

  @override
  final String name;
  @override
  final bool growOnly;
  Map<String, Object?>? entries = {};
  bool fail = false;
  bool failApply = false;
  bool rejectApply = false;
  @override
  final int? maxLive;
  @override
  final Comparable Function(Object?)? order;

  @override
  Future<Map<String, Object?>?> readLocal() async {
    if (fail) throw StateError('unavailable');
    return entries == null ? null : Map.of(entries!);
  }

  @override
  Future<bool> applyLocal(
    Map<String, Object?> values, {
    required Map<String, Object?> basedOn,
    bool Function()? stillCurrent,
  }) async {
    if (rejectApply ||
        starSyncCanonicalJson(entries) != starSyncCanonicalJson(basedOn)) {
      return false;
    }
    if (failApply) throw StateError('write failed');
    if (stillCurrent != null && !stillCurrent()) {
      throw const StarSyncAccountMismatchException();
    }
    entries = Map.of(values);
    return true;
  }
}

class _SettingsSyncStorage extends _Storage {
  @override
  Future<Map<String, String>> readAll({
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => Map.of(values);
}

class _SettingsSyncDevice {
  _SettingsSyncDevice(this.remote, {_SettingsSyncStorage? persisted})
      : storage = persisted ?? _SettingsSyncStorage() {
    settingsStore = GakujoAppSettingsStore(secureStorage: storage);
    activity = GakujoActivityStore(secureStorage: storage);
    history = GakujoDownloadHistoryStore(secureStorage: storage);
    engine = StarSyncEngine(
      loginId: () => login,
      activityStore: activity,
      secureStorage: storage,
      transportFactory: (_) => remote,
      collections: [StarSyncSettingsCollection(
        read: () async => exportStarSyncPortableSettings(cache),
        apply: apply,
        localCommitStorage: settingsStore.backupStorage,
        commitLock: operations.runExclusive,
        applyWithCommit: apply,
      )],
    );
    addTearDown(engine.dispose);
  }

  final _Transport remote;
  final _SettingsSyncStorage storage;
  final operations = StorageOperationQueue();
  late final GakujoAppSettingsStore settingsStore;
  late final GakujoActivityStore activity;
  late final GakujoDownloadHistoryStore history;
  late final StarSyncEngine engine;
  GakujoAppSettings cache = const GakujoAppSettings();
  List<String> mirroredKeywords = [];
  String login = 'student';
  bool mounted = true;
  bool failMirror = false;
  bool failEffect = false;
  int mirrorCalls = 0;
  int effectCalls = 0;
  int backups = 0;

  Future<void> edit(String value) => operations.runExclusive(() async {
    await settingsStore.saveMessageExcludeKeywords([value]);
    cache = cache.copyWith(messageExcludeKeywords: [value]);
    mirroredKeywords = cache.messageExcludeKeywords;
  });

  Future<bool> apply(Map<String, Object?> entries, {
    required Map<String, Object?> basedOn,
    bool Function()? stillCurrent,
    StarSyncLocalCommit? commit,
  }) => applyGakujoSyncedSettings(
    operations: operations,
    currentSettings: () => cache,
    entries: entries, basedOn: basedOn,
    isMounted: () => mounted,
    stillCurrent: stillCurrent, commit: commit,
    restore: (backup, beforeWrite) => restoreGakujoBackup(
      backup: backup, settingsStore: settingsStore,
      historyStore: history, activityStore: activity,
      beforeWrite: beforeWrite,
      isAllowedUrl: (_) => false, isAllowedNavigationUrl: (_) => false,
    ),
    publish: (next, _) { cache = next; },
    mirror: (next) async {
      mirrorCalls++;
      if (failMirror) throw StateError('mirror unavailable');
      mirroredKeywords = next.messageExcludeKeywords;
    },
    effects: [
      (_, _) async {
        effectCalls++;
        if (failEffect) throw StateError('runtime effect failed');
      },
      (before, after) async {
        if (starSyncCanonicalJson(exportStarSyncPortableSettings(before)) !=
            starSyncCanonicalJson(exportStarSyncPortableSettings(after))) {
          backups++;
        }
      },
    ],
  );

  void failStateAfterKeywords() {
    storage.onWrite = (key) {
      if (key != 'more_better_gakujo_message_exclude_keywords') return;
      storage.onWrite = null;
      storage.failWriteKeyOnce = starSyncStateKey;
    };
  }
}

Future<({_SettingsSyncDevice source, _SettingsSyncDevice receiver})>
    _settingsSyncPair() async {
  final remote = _Transport();
  final source = _SettingsSyncDevice(remote);
  await source.edit('base');
  await source.engine.setUpWithDrive(const StarSyncConfig());
  final receiver = _SettingsSyncDevice(remote);
  await receiver.engine.setUpWithDrive(const StarSyncConfig());
  expect(receiver.cache.messageExcludeKeywords, ['base']);
  return (source: source, receiver: receiver);
}

class _FavoriteSyncDevice {
  _FavoriteSyncDevice(this.remote, {
    _Storage? persisted,
    Future<void> Function()? onChanged,
    String? Function()? loginId,
  })
      : storage = persisted ?? _Storage() {
    activity = GakujoActivityStore(secureStorage: storage);
    engine = StarSyncEngine(
      loginId: loginId ?? () => 'student',
      activityStore: activity,
      secureStorage: storage,
      transportFactory: (_) => remote,
      collections: [StarSyncFavoritesCollection(activity, onChanged: onChanged)],
    );
    addTearDown(engine.dispose);
  }

  static const url = 'https://example.invalid/course';
  static const favoritesKey = 'more_better_gakujo_favorites';
  final _Transport remote;
  final _Storage storage;
  late final GakujoActivityStore activity;
  late final StarSyncEngine engine;

  Future<void> add([String title = 'Course']) => activity.addFavorite(
    GakujoFavoritePage(
      title: title, url: url, addedAt: DateTime.utc(2026, 11, 18),
    ),
  );

  void failStateAfterFavoriteWrite() {
    storage.onWrite = (key) {
      if (key != favoritesKey) return;
      storage.onWrite = null;
      storage.failWriteKeyOnce = starSyncStateKey;
    };
  }
}

Future<({_FavoriteSyncDevice source, _FavoriteSyncDevice receiver})>
    _favoriteSyncPair() async {
  final remote = _Transport();
  final source = _FavoriteSyncDevice(remote);
  final receiver = _FavoriteSyncDevice(remote);
  await source.engine.setUpWithDrive(const StarSyncConfig());
  await receiver.engine.setUpWithDrive(const StarSyncConfig());
  await source.add();
  await source.engine.syncNow();
  return (source: source, receiver: receiver);
}

Future<void> _deleteSyncedFavorite(_FavoriteSyncDevice device) async {
  await device.activity.removeFavorite(_FavoriteSyncDevice.url);
  await device.engine.syncNow();
  expect(await device.activity.loadFavoritesForBackup(), isEmpty);
}

const _starredMessagesKey = 'more_better_gakujo_starred_messages';

Map<String, dynamic> _readSyncState(_Storage storage) =>
    jsonDecode(storage.values[starSyncStateKey]!) as Map<String, dynamic>;

Map<String, Object?> _starBaseline(_Storage storage) {
  final state = _readSyncState(storage);
  return {
    for (final key in const [
      'records',
      'clock',
      'remoteCache',
      'pendingBulkReplace',
      'pendingBulkReplaceStarIds',
    ])
      key: state[key],
  };
}

void _expectStarRollback(
  _Storage storage,
  String? previousStars,
  Map<String, Object?> previousBaseline,
) {
  expect(storage.values[_starredMessagesKey], previousStars);
  expect(_starBaseline(storage), previousBaseline);
  expect(_readSyncState(storage)['pendingStarCommit'], isNull);
}

GakujoStarredMessage _syncStar(String seqNo, int minute) =>
    GakujoStarredMessage(
      keijitype: '1',
      genrecd: '2',
      seqNo: seqNo,
      title: 'Star $seqNo',
      starredAt: DateTime.utc(2026, 11, 18, 0, minute),
    );

StarSyncEngine _newStarSyncEngine(
  _Transport remote,
  _Storage storage,
  GakujoActivityStore activity,
) => StarSyncEngine(
  loginId: () => 'student',
  activityStore: activity,
  secureStorage: storage,
  transportFactory: (_) => remote,
);

({
  StarSyncEngine a,
  StarSyncEngine b,
  GakujoActivityStore activityA,
  GakujoActivityStore activityB,
  _Storage storageB,
}) _newStarSyncPair(_Transport remote) {
  final storageA = _Storage();
  final storageB = _Storage();
  final activityA = GakujoActivityStore(secureStorage: storageA);
  final activityB = GakujoActivityStore(secureStorage: storageB);
  final a = _newStarSyncEngine(remote, storageA, activityA);
  final b = _newStarSyncEngine(remote, storageB, activityB);
  return (a: a, b: b, activityA: activityA, activityB: activityB, storageB: storageB);
}

class _StarSyncDevice {
  _StarSyncDevice(
    this.remote, {
    _Storage? persisted,
    this.loginId,
    this.now,
    this.collections = const [],
    void Function()? onChanged,
  }) : storage = persisted ?? _Storage() {
    activity = GakujoActivityStore(secureStorage: storage);
    engine = StarSyncEngine(
      loginId: loginId ?? () => 'student',
      now: now,
      activityStore: activity,
      secureStorage: storage,
      transportFactory: (_) => remote,
      collections: collections,
      onLocalStarsChanged: onChanged,
    );
    addTearDown(engine.dispose);
  }

  final _Transport remote;
  final _Storage storage;
  final String? Function()? loginId;
  final DateTime Function()? now;
  final List<StarSyncCollection> collections;
  late final GakujoActivityStore activity;
  late final StarSyncEngine engine;

  Map<String, dynamic> get state => _readSyncState(storage);
  String get devicePath => 'stars/devices/${state['deviceId']}';

  Future<void> starAndSync(GakujoStarredMessage star) async {
    await activity.upsertStarredMessage(star);
    await engine.syncNow();
  }

  Future<_StarSyncDevice> restart() async {
    engine.dispose();
    final reopened = _StarSyncDevice(
      remote,
      persisted: storage,
      loginId: loginId,
      now: now,
      collections: collections,
    );
    await reopened.engine.load();
    return reopened;
  }
}

Future<({_StarSyncDevice source, _StarSyncDevice receiver})> _starDeletionPair({
  String? Function()? receiverLogin,
  List<StarSyncCollection> receiverCollections = const [],
  void Function()? onChanged,
}) async {
  final remote = _Transport();
  final source = _StarSyncDevice(remote);
  final receiver = _StarSyncDevice(
    remote,
    loginId: receiverLogin,
    collections: receiverCollections,
    onChanged: onChanged,
  );
  await source.engine.setUpWithDrive(const StarSyncConfig());
  await receiver.engine.setUpWithDrive(const StarSyncConfig());
  final star = _syncStar('3', 0);
  await source.starAndSync(star);
  await receiver.engine.syncNow();
  expect((await receiver.activity.loadStarredMessages()).single.id, star.id);
  await source.activity.removeStarredMessage(star.id);
  await source.engine.syncNow();
  return (source: source, receiver: receiver);
}

enum _StarCommitWrite { marker, stars, baseline, completion }

void _failNextWrite(
  _Storage storage,
  String key, {
  required bool afterMutation,
}) {
  if (afterMutation) {
    storage.failWriteKeyAfterCommitOnce = key;
  } else {
    storage.failWriteKeyOnce = key;
  }
}

void main() {
  const config = StarSyncConfig();

  test('a sync waits for beforeSync before using the transport', () async {
    final storage = _Storage();
    final remote = _Transport();
    var transports = 0;
    Completer<void>? gate;
    final engine = StarSyncEngine(
      loginId: () => 'student',
      activityStore: GakujoActivityStore(secureStorage: storage),
      secureStorage: storage,
      transportFactory: (_) {
        transports++;
        return remote;
      },
      beforeSync: () => gate?.future ?? Future<void>.value(),
    );
    addTearDown(engine.dispose);
    await engine.setUpWithDrive(config);
    transports = 0;
    gate = Completer<void>();
    final sync = engine.syncNow(trigger: StarSyncTrigger.localChange);
    await pumpEventQueue();
    expect(transports, 0);
    gate.complete();
    await sync;
    expect(transports, greaterThan(0));
  });

  group('settings collection persistence', () {
    for (final restart in [false, true]) {
      for (final fail in [false, true]) {
        test('later remote edit survives baseline save '
            '(failure=$fail, restart=$restart)', () async {
          final (:source, :receiver) = await _settingsSyncPair();
          await source.edit('imported');
          await source.engine.syncNow();
          if (fail) receiver.failStateAfterKeywords();
          await receiver.engine.syncNow();
          expect(receiver.storage.failWriteKeyOnce, isNull);
          await source.edit('latest');
          await source.engine.syncNow();
          var receiving = receiver;
          if (restart) {
            receiver.engine.dispose();
            receiving = _SettingsSyncDevice(
              receiver.remote, persisted: receiver.storage,
            );
            receiving.cache = await receiving.settingsStore.load();
            await receiving.engine.load();
          }
          await receiving.engine.syncNow();
          await source.engine.syncNow();
          expect(receiving.cache.messageExcludeKeywords, ['latest']);
          expect(source.cache.messageExcludeKeywords, ['latest']);
          expect((await receiving.settingsStore.load()).messageExcludeKeywords,
              ['latest']);
          expect(receiving.mirroredKeywords, ['latest']);
        });
      }
      test('genuine local edit after failed save survives '
          '(restart=$restart)', () async {
        final (:source, :receiver) = await _settingsSyncPair();
        await source.edit('imported');
        await source.engine.syncNow();
        receiver.failStateAfterKeywords();
        await receiver.engine.syncNow();
        await source.edit('latest');
        await source.engine.syncNow();
        await receiver.edit('explicit-local');
        var receiving = receiver;
        if (restart) {
          receiver.engine.dispose();
          receiving = _SettingsSyncDevice(
            receiver.remote, persisted: receiver.storage,
          );
          receiving.cache = await receiving.settingsStore.load();
          await receiving.engine.load();
        }
        await receiving.engine.syncNow();
        await source.engine.syncNow();
        expect(receiving.cache.messageExcludeKeywords, ['explicit-local']);
        expect(source.cache.messageExcludeKeywords, ['explicit-local']);
      });
    }
  });

  group('settings commit boundaries', () {
    const keywordsKey = 'more_better_gakujo_message_exclude_keywords';
    for (final afterMutation in [false, true]) {
      test('failed baseline restores store, cache and mirror '
          '(afterMutation=$afterMutation)', () async {
        final (:source, :receiver) = await _settingsSyncPair();
        final beforeRaw = receiver.storage.values[keywordsKey];
        final mirrors = receiver.mirrorCalls;
        final effects = receiver.effectCalls;
        final backups = receiver.backups;
        await source.edit('imported');
        await source.engine.syncNow();
        receiver.storage.onWrite = (key) {
          if (key != keywordsKey) return;
          receiver.storage.onWrite = null;
          if (afterMutation) {
            receiver.storage.failWriteKeyAfterCommitOnce = starSyncStateKey;
          } else {
            receiver.storage.failWriteKeyOnce = starSyncStateKey;
          }
        };
        await receiver.engine.syncNow();
        expect(receiver.storage.values[keywordsKey], beforeRaw);
        expect(receiver.cache.messageExcludeKeywords, ['base']);
        expect(receiver.mirroredKeywords, ['base']);
        expect(receiver.mirrorCalls, mirrors);
        expect(receiver.effectCalls, effects);
        expect(receiver.backups, backups);
        final state = jsonDecode(receiver.storage.values[starSyncStateKey]!);
        expect(state['collectionStates']['settings']['records']
            ['messageExcludeKeywords']['value'], ['base']);
      });

      for (final completion in [false, true]) {
        test('continuing state outage preserves remote data '
            '(afterMutation=$afterMutation, completion=$completion)', () async {
          final (:source, :receiver) = await _settingsSyncPair();
          await source.edit('imported');
          await source.engine.syncNow();
          var wroteKeywords = false;
          var stateWrites = 0;
          final failureWrite = completion ? 2 : 1;
          receiver.storage.onWriteValue = (key, value) {
            if (key == keywordsKey) wroteKeywords = true;
            if (key != starSyncStateKey || !wroteKeywords) return;
            if (++stateWrites == failureWrite) {
              if (afterMutation) {
                receiver.storage.failWriteKeyAfterCommitOnce = starSyncStateKey;
              } else {
                receiver.storage.failWriteKeyOnce = starSyncStateKey;
              }
            } else if (stateWrites > failureWrite) {
              receiver.storage.failWriteKey = starSyncStateKey;
            }
          };
          await expectLater(receiver.engine.syncNow(), throwsStateError);
          final expected = completion ? ['imported'] : ['base'];
          expect(receiver.cache.messageExcludeKeywords, expected);
          expect((await receiver.settingsStore.load()).messageExcludeKeywords,
              expected);
          expect(receiver.mirroredKeywords, expected);
          receiver.engine.dispose();
          receiver.storage.onWriteValue = null;
          receiver.storage.failWriteKey = null;
          final restarted = _SettingsSyncDevice(
            receiver.remote, persisted: receiver.storage,
          );
          restarted.cache = await restarted.settingsStore.load();
          await restarted.engine.load();
          await restarted.engine.syncNow();
          await source.engine.syncNow();
          expect(source.cache.messageExcludeKeywords, ['imported']);
          if (!completion || !afterMutation) {
            expect(restarted.engine.collectionEnabled('settings'), false);
          }
        });
      }
    }

    test('real queued edit waits through rollback then survives restart', () async {
      final (:source, :receiver) = await _settingsSyncPair();
      await source.edit('imported');
      await source.engine.syncNow();
      final started = Completer<void>(), release = Completer<void>();
      receiver.failStateAfterKeywords();
      receiver.storage.beforeWrite = (key) async {
        if (key != starSyncStateKey ||
            receiver.storage.failWriteKeyOnce != starSyncStateKey) {
          return;
        }
        receiver.storage.beforeWrite = null;
        started.complete();
        await release.future;
      };
      final syncing = receiver.engine.syncNow();
      await started.future.timeout(const Duration(seconds: 5));
      var edited = false;
      final edit = receiver.edit('explicit-local').then((_) => edited = true);
      await Future<void>.delayed(Duration.zero);
      expect(edited, false);
      release.complete();
      await syncing.timeout(const Duration(seconds: 5));
      await edit.timeout(const Duration(seconds: 5));
      expect(receiver.cache.messageExcludeKeywords, ['explicit-local']);
      expect(receiver.mirroredKeywords, ['explicit-local']);
      receiver.engine.dispose();
      final restarted = _SettingsSyncDevice(
        receiver.remote, persisted: receiver.storage,
      );
      restarted.cache = await restarted.settingsStore.load();
      await restarted.engine.load();
      await restarted.engine.syncNow();
      await source.engine.syncNow();
      expect(source.cache.messageExcludeKeywords, ['explicit-local']);
    });

    test('account switch at final guard publishes nothing', () async {
      final (:source, :receiver) = await _settingsSyncPair();
      await source.edit('imported');
      await source.engine.syncNow();
      final effects = receiver.effectCalls;
      var wroteKeywords = false;
      receiver.storage.onWriteValue = (key, value) {
        if (key == keywordsKey) wroteKeywords = true;
        if (key == starSyncStateKey && wroteKeywords) {
          receiver.storage.onWriteValue = null;
          receiver.login = 'other-student';
        }
      };
      await receiver.engine.syncNow();
      expect(receiver.cache.messageExcludeKeywords, ['base']);
      expect((await receiver.settingsStore.load()).messageExcludeKeywords, ['base']);
      expect(receiver.mirroredKeywords, ['base']);
      expect(receiver.effectCalls, effects);
      expect(jsonDecode(receiver.storage.values[starSyncStateKey]!)
          ['localReviewRequired'], true);
    });

    test('disposal during persistence still publishes the committed model', () async {
      final (:source, :receiver) = await _settingsSyncPair();
      await source.edit('imported');
      await source.engine.syncNow();
      final effects = receiver.effectCalls;
      receiver.storage.onWrite = (key) {
        if (key != keywordsKey) return;
        receiver.storage.onWrite = null;
        receiver.mounted = false;
      };
      await receiver.engine.syncNow();
      expect(receiver.cache.messageExcludeKeywords, ['imported']);
      expect((await receiver.settingsStore.load()).messageExcludeKeywords,
          ['imported']);
      expect(receiver.mirroredKeywords, ['imported']);
      expect(receiver.effectCalls, effects);
      final state = jsonDecode(receiver.storage.values[starSyncStateKey]!);
      expect(state['collectionStates']['settings']['pendingLocalCommit'], isNull);
    });

    test('effect and mirror exceptions cannot restore an old baseline', () async {
      final (:source, :receiver) = await _settingsSyncPair();
      await source.edit('imported');
      await source.engine.syncNow();
      final backups = receiver.backups;
      receiver.failMirror = true;
      receiver.failEffect = true;
      await receiver.engine.syncNow();
      expect(receiver.cache.messageExcludeKeywords, ['imported']);
      expect((await receiver.settingsStore.load()).messageExcludeKeywords,
          ['imported']);
      expect(receiver.backups, backups + 1);
      final state = jsonDecode(receiver.storage.values[starSyncStateKey]!);
      expect(state['collectionStates']['settings']['records']
          ['messageExcludeKeywords']['value'], ['imported']);
      expect(state['collectionStates']['settings']['pendingLocalCommit'], isNull);
      receiver.failMirror = false;
      receiver.failEffect = false;
      await source.edit('latest');
      await source.engine.syncNow();
      await receiver.engine.syncNow();
      expect(receiver.cache.messageExcludeKeywords, ['latest']);
      final finalBackups = receiver.backups;
      await receiver.engine.syncNow();
      expect(receiver.backups, finalBackups);
    });
  });

  group('favorite collection persistence', () {
    for (final restart in [false, true]) {
      test('failed post-apply save honors later remote deletion '
          '(restart=$restart)', () async {
        final (:source, :receiver) = await _favoriteSyncPair();
        receiver.failStateAfterFavoriteWrite();
        await receiver.engine.syncNow();
        expect(receiver.storage.failWriteKeyOnce, isNull);
        expect(receiver.engine.status.value.lastError, contains('を同期できませんでした'));
        await _deleteSyncedFavorite(source);
        var receiving = receiver;
        if (restart) {
          receiver.engine.dispose();
          receiving = _FavoriteSyncDevice(
            receiver.remote, persisted: receiver.storage,
          );
          await receiving.engine.load();
        }
        await receiving.engine.syncNow();
        await source.engine.syncNow();
        expect(await receiving.activity.loadFavoritesForBackup(), isEmpty);
        expect(await source.activity.loadFavoritesForBackup(), isEmpty);
      });
    }

    test('successful import and restart honor later remote deletion', () async {
      final (:source, :receiver) = await _favoriteSyncPair();
      await receiver.engine.syncNow();
      expect((await receiver.activity.loadFavoritesForBackup()).single.title,
          'Course');
      receiver.engine.dispose();
      final restarted = _FavoriteSyncDevice(
        receiver.remote, persisted: receiver.storage,
      );
      await restarted.engine.load();
      await _deleteSyncedFavorite(source);
      await restarted.engine.syncNow();
      await source.engine.syncNow();
      expect(await restarted.activity.loadFavoritesForBackup(), isEmpty);
      expect(await source.activity.loadFavoritesForBackup(), isEmpty);
    });

    test('failed local write does not resurrect later remote deletion', () async {
      final (:source, :receiver) = await _favoriteSyncPair();
      receiver.storage.failWriteKeyOnce = _FavoriteSyncDevice.favoritesKey;
      await receiver.engine.syncNow();
      expect(receiver.engine.status.value.lastError, contains('を同期できませんでした'));
      expect(await receiver.activity.loadFavoritesForBackup(), isEmpty);
      await _deleteSyncedFavorite(source);
      await receiver.engine.syncNow();
      await source.engine.syncNow();
      expect(await receiver.activity.loadFavoritesForBackup(), isEmpty);
      expect(await source.activity.loadFavoritesForBackup(), isEmpty);
    });

    test('successful retry before remote deletion repairs the baseline', () async {
      final (:source, :receiver) = await _favoriteSyncPair();
      receiver.failStateAfterFavoriteWrite();
      await receiver.engine.syncNow();
      await receiver.engine.syncNow();
      expect((await receiver.activity.loadFavoritesForBackup()).single.title,
          'Course');
      await _deleteSyncedFavorite(source);
      await receiver.engine.syncNow();
      expect(await receiver.activity.loadFavoritesForBackup(), isEmpty);
    });

    test('explicit local edit after failed save survives restart', () async {
      final (:source, :receiver) = await _favoriteSyncPair();
      receiver.failStateAfterFavoriteWrite();
      await receiver.engine.syncNow();
      await receiver.add('Explicit local change');
      receiver.engine.dispose();
      final restarted = _FavoriteSyncDevice(
        receiver.remote, persisted: receiver.storage,
      );
      await restarted.engine.load();
      await _deleteSyncedFavorite(source);
      await restarted.engine.syncNow();
      await source.engine.syncNow();
      expect((await restarted.activity.loadFavoritesForBackup()).single.title,
          'Explicit local change');
      expect((await source.activity.loadFavoritesForBackup()).single.title,
          'Explicit local change');
    });

    for (final existing in [false, true]) {
      for (final stateWrite in [false, true]) {
        test('restores exact raw values after a committed write throws '
            '(existing=$existing, state=$stateWrite)', () async {
          final (:source, :receiver) = await _favoriteSyncPair();
          if (existing) {
            await receiver.activity.addFavorite(GakujoFavoritePage(
              title: 'Other local course',
              url: 'https://example.invalid/other',
              addedAt: DateTime.utc(2026, 11, 17),
            ));
          }
          final before = receiver.storage.values[_FavoriteSyncDevice.favoritesKey];
          final stateBefore = jsonDecode(receiver.storage.values[starSyncStateKey]!)
              ['collectionStates']['favorites'];
          if (stateWrite) {
            receiver.storage.onWrite = (key) {
              if (key != _FavoriteSyncDevice.favoritesKey) return;
              receiver.storage.onWrite = null;
              receiver.storage.failWriteKeyAfterCommitOnce = starSyncStateKey;
            };
          } else {
            receiver.storage.failWriteKeyAfterCommitOnce =
                _FavoriteSyncDevice.favoritesKey;
          }
          await receiver.engine.syncNow();
          expect(receiver.storage.failWriteKeyAfterCommitOnce, isNull);
          expect(receiver.storage.values[_FavoriteSyncDevice.favoritesKey], before);
          expect(jsonDecode(receiver.storage.values[starSyncStateKey]!)
              ['collectionStates']['favorites'], stateBefore);
          expect(receiver.engine.status.value.lastError, contains('を同期できませんでした'));
          await receiver.engine.syncNow();
          expect(await receiver.activity.loadFavoritesForBackup(),
              hasLength(existing ? 2 : 1));
          expect(await source.activity.loadFavoritesForBackup(), hasLength(1));
        });
      }
    }

    test('snapshot read failure applies nothing and can retry', () async {
      final (:source, :receiver) = await _favoriteSyncPair();
      var writes = 0;
      receiver.storage.onWriteValue = (key, value) {
        if (key == _FavoriteSyncDevice.favoritesKey) writes++;
        if (key == starSyncStateKey && value!.contains('pendingLocalCommit')) {
          receiver.storage.failReadKey = _FavoriteSyncDevice.favoritesKey;
        }
      };
      await receiver.engine.syncNow();
      expect(writes, 0);
      expect(receiver.storage.values[_FavoriteSyncDevice.favoritesKey], isNull);
      receiver.storage.onWriteValue = null;
      receiver.storage.failReadKey = null;
      await _deleteSyncedFavorite(source);
      await receiver.engine.syncNow();
      expect(await receiver.activity.loadFavoritesForBackup(), isEmpty);
    });

    test('failed pre-apply marker save writes no favorites', () async {
      final (:source, :receiver) = await _favoriteSyncPair();
      var writes = 0;
      receiver.storage.onWriteValue = (key, value) {
        if (key == _FavoriteSyncDevice.favoritesKey) writes++;
        if (key == starSyncStateKey && value!.contains('pendingLocalCommit')) {
          receiver.storage.failWriteKeyOnce = starSyncStateKey;
          receiver.storage.onWriteValue = null;
        }
      };
      await receiver.engine.syncNow();
      expect(writes, 0);
      expect(await receiver.activity.loadFavoritesForBackup(), isEmpty);
      await _deleteSyncedFavorite(source);
      await receiver.engine.syncNow();
      expect(await receiver.activity.loadFavoritesForBackup(), isEmpty);
    });

    test('refresh follows commit and cannot discard its baseline', () async {
      final (:source, :receiver) = await _favoriteSyncPair();
      receiver.engine.dispose();
      var refreshes = 0;
      final refreshedStates = <Map>[];
      final receiving = _FavoriteSyncDevice(
        receiver.remote, persisted: receiver.storage,
        onChanged: () async {
          refreshes++;
          final state = jsonDecode(receiver.storage.values[starSyncStateKey]!);
          refreshedStates.add(state['collectionStates']['favorites'] as Map);
          throw StateError('panel refresh failed');
        },
      );
      await receiving.engine.load();
      receiving.failStateAfterFavoriteWrite();
      await receiving.engine.syncNow();
      expect(refreshes, 0);
      await receiving.engine.syncNow();
      expect(refreshes, 1);
      expect(refreshedStates.single['pendingLocalCommit'], isNull);
      expect(refreshedStates.single['records'][_FavoriteSyncDevice.url]['deleted'],
          false);
      await receiving.engine.syncNow();
      expect(refreshes, 1);
      await _deleteSyncedFavorite(source);
      await receiving.engine.syncNow();
      expect(await receiving.activity.loadFavoritesForBackup(), isEmpty);
      await source.engine.syncNow();
      expect(await source.activity.loadFavoritesForBackup(), isEmpty);
    });

    test('later upload failure preserves committed baseline', () async {
      final (:source, :receiver) = await _favoriteSyncPair();
      final state = jsonDecode(receiver.storage.values[starSyncStateKey]!);
      receiver.remote.failPutPathOnce = 'sync/favorites/${state['deviceId']}';
      await receiver.engine.syncNow();
      expect(receiver.remote.failPutPathOnce, isNull);
      expect((await receiver.activity.loadFavoritesForBackup()).single.title,
          'Course');
      await _deleteSyncedFavorite(source);
      await receiver.engine.syncNow();
      await source.engine.syncNow();
      expect(await receiver.activity.loadFavoritesForBackup(), isEmpty);
      expect(await source.activity.loadFavoritesForBackup(), isEmpty);
    });

    test('user deletion queues behind rollback and survives restart', () async {
      final (:source, :receiver) = await _favoriteSyncPair();
      await receiver.engine.syncNow();
      await source.add('Remote update');
      await source.engine.syncNow();
      final started = Completer<void>();
      final release = Completer<void>();
      receiver.failStateAfterFavoriteWrite();
      receiver.storage.beforeWrite = (key) async {
        if (key == starSyncStateKey &&
            receiver.storage.failWriteKeyOnce == starSyncStateKey) {
          receiver.storage.beforeWrite = null;
          started.complete();
          await release.future;
        }
      };
      final sync = receiver.engine.syncNow();
      await started.future.timeout(const Duration(seconds: 5));
      var deleted = false;
      final deletion = receiver.activity.removeFavorite(_FavoriteSyncDevice.url)
          .then((_) => deleted = true);
      await Future<void>.delayed(Duration.zero);
      expect(deleted, false);
      release.complete();
      await sync.timeout(const Duration(seconds: 5));
      await deletion;
      receiver.engine.dispose();
      final restarted = _FavoriteSyncDevice(
        receiver.remote, persisted: receiver.storage,
      );
      await restarted.engine.load();
      await restarted.engine.syncNow();
      await source.engine.syncNow();
      expect(await restarted.activity.loadFavoritesForBackup(), isEmpty);
      expect(await source.activity.loadFavoritesForBackup(), isEmpty);
    });

    test('account change during baseline write rolls back before review', () async {
      final (:source, :receiver) = await _favoriteSyncPair();
      receiver.engine.dispose();
      var login = 'student';
      final receiving = _FavoriteSyncDevice(
        receiver.remote, persisted: receiver.storage, loginId: () => login,
      );
      await receiving.engine.load();
      var wroteFavorite = false;
      receiver.storage.onWriteValue = (key, value) {
        if (key == _FavoriteSyncDevice.favoritesKey) wroteFavorite = true;
        if (key == starSyncStateKey && wroteFavorite) {
          login = 'different-student';
          receiver.storage.onWriteValue = null;
        }
      };
      await receiving.engine.syncNow();
      expect(await receiving.activity.loadFavoritesForBackup(), isEmpty);
      final state = jsonDecode(receiver.storage.values[starSyncStateKey]!);
      expect(state['localReviewRequired'], true);
      expect(state['collectionStates']['favorites']['pendingLocalCommit'], isNull);
      expect((await source.activity.loadFavoritesForBackup()).single.title, 'Course');
    });

    for (final afterMutation in [false, true]) {
      test('state rollback outage never invents a deletion after restart '
          '(afterMutation=$afterMutation)', () async {
        final (:source, :receiver) = await _favoriteSyncPair();
        var wroteFavorite = false;
        var stateWrites = 0;
        receiver.storage.onWriteValue = (key, value) {
          if (key == _FavoriteSyncDevice.favoritesKey) wroteFavorite = true;
          if (key != starSyncStateKey || !wroteFavorite) return;
          if (++stateWrites == 1) {
            if (afterMutation) {
              receiver.storage.failWriteKeyAfterCommitOnce = starSyncStateKey;
            } else {
              receiver.storage.failWriteKeyOnce = starSyncStateKey;
            }
          } else {
            receiver.storage.failWriteKey = starSyncStateKey;
          }
        };
        await expectLater(receiver.engine.syncNow(), throwsStateError);
        expect(stateWrites, greaterThanOrEqualTo(3));
        expect(await receiver.activity.loadFavoritesForBackup(), isEmpty);
        receiver.engine.dispose();
        receiver.storage.onWriteValue = null;
        receiver.storage.failWriteKey = null;
        final restarted = _FavoriteSyncDevice(
          receiver.remote, persisted: receiver.storage,
        );
        await restarted.engine.load();
        await restarted.engine.syncNow();
        await source.engine.syncNow();
        expect((await source.activity.loadFavoritesForBackup()).map((p) => p.title),
            ['Course'], reason: 'A rolled-back import is not a user deletion');
        expect(restarted.engine.collectionEnabled('favorites'), false);
      });

      test('completion save outage preserves the committed pair '
          '(afterMutation=$afterMutation)', () async {
        final (:source, :receiver) = await _favoriteSyncPair();
        var wroteFavorite = false;
        var stateWrites = 0;
        receiver.storage.onWriteValue = (key, value) {
          if (key == _FavoriteSyncDevice.favoritesKey) wroteFavorite = true;
          if (key != starSyncStateKey || !wroteFavorite) return;
          if (++stateWrites == 2) {
            if (afterMutation) {
              receiver.storage.failWriteKeyAfterCommitOnce = starSyncStateKey;
            } else {
              receiver.storage.failWriteKeyOnce = starSyncStateKey;
            }
          } else if (stateWrites > 2) {
            receiver.storage.failWriteKey = starSyncStateKey;
          }
        };
        await expectLater(receiver.engine.syncNow(), throwsStateError);
        expect(stateWrites, greaterThanOrEqualTo(3));
        expect((await receiver.activity.loadFavoritesForBackup()).single.title,
            'Course');
        receiver.engine.dispose();
        receiver.storage.onWriteValue = null;
        receiver.storage.failWriteKey = null;
        final restarted = _FavoriteSyncDevice(
          receiver.remote, persisted: receiver.storage,
        );
        await restarted.engine.load();
        await restarted.engine.syncNow();
        await source.engine.syncNow();
        expect((await restarted.activity.loadFavoritesForBackup()).single.title,
            'Course');
        expect((await source.activity.loadFavoritesForBackup()).single.title,
            'Course');
      });
    }

    test('incomplete rollback quarantines favorites across restart', () async {
      final (:source, :receiver) = await _favoriteSyncPair();
      final state = jsonDecode(receiver.storage.values[starSyncStateKey]!);
      final path = 'sync/favorites/${state['deviceId']}';
      final uploadedBefore = List<int>.of(receiver.remote.files[path]!);
      receiver.failStateAfterFavoriteWrite();
      receiver.storage.failDeleteKey = _FavoriteSyncDevice.favoritesKey;
      await receiver.engine.syncNow();
      expect(receiver.engine.collectionEnabled('favorites'), false);
      expect(receiver.engine.status.value.lastError, contains('同期を停止'));
      await expectLater(receiver.engine.setCollectionEnabled('favorites', true),
          throwsStateError);
      receiver.storage.failDeleteKey = null;
      await _deleteSyncedFavorite(source);
      await receiver.engine.syncNow();
      receiver.engine.dispose();
      final restarted = _FavoriteSyncDevice(
        receiver.remote, persisted: receiver.storage,
      );
      await restarted.engine.load();
      await restarted.engine.syncNow();
      expect(restarted.engine.collectionEnabled('favorites'), false);
      expect(receiver.remote.files[path], uploadedBefore);
      await source.engine.syncNow();
      expect(await source.activity.loadFavoritesForBackup(), isEmpty);
    });
  });

  test(
    'serializes setup dialogs and never resets the newly signed-in account',
    () async {
      final auth = _GoogleAuth();
      final a = _Transport();
      final b = _Transport()..files['stars/devices/keep'] = [1, 2, 3];
      final started = a.getStarted = Completer<void>();
      final release = a.getRelease = Completer<void>();
      final storage = _Storage();
      var factories = 0;
      final engine = StarSyncEngine(
        activityStore: GakujoActivityStore(secureStorage: storage),
        secureStorage: storage,
        loginId: () => 'student',
        setupGuard: (config) => StarSyncGoogleAuthSession(
          auth,
          email: config.googleEmail,
        ).checkCurrent,
        transportFactory: (config) {
          factories++;
          return _AccountTransport(
            StarSyncGoogleAuthSession(auth, email: config.googleEmail),
            {'a@example.com': a, 'b@example.com': b},
          );
        },
      );
      addTearDown(engine.dispose);
      final oldSetup = expectLater(
        engine.setUpWithDrive(
          const StarSyncConfig(googleEmail: 'a@example.com'),
          resetExisting: true,
        ),
        throwsA(isA<StarSyncGoogleAuthException>()),
      );
      await started.future;
      auth.currentEmail = 'b@example.com';
      auth.generation++;
      final newSetup = engine.setUpWithDrive(
        const StarSyncConfig(googleEmail: 'b@example.com'),
      );
      await Future<void>.delayed(Duration.zero);
      expect(factories, 1);
      expect(b.lists, 0);
      release.complete();
      await oldSetup;
      expect(await newSetup, StarSyncDriveSetup.needsLegacyReset);
      expect(b.deletes, 0);
      expect(b.files['stars/devices/keep'], [1, 2, 3]);
      expect(storage.values[starSyncConfigKey], isNull);
    },
  );

  test('an account-bound token rejects switching during refresh and same-account reauthorization', () async {
    final auth = _GoogleAuth();
    final session = StarSyncGoogleAuthSession(auth, email: auth.currentEmail);
    auth.tokenRelease = Completer<void>();
    final pending = expectLater(
      session.accessToken(),
      throwsA(isA<StarSyncGoogleAuthException>()),
    );
    auth.currentEmail = 'b@example.com';
    auth.generation++;
    auth.tokenRelease!.complete();
    await pending;
    auth.currentEmail = 'a@example.com';
    expect(session.checkCurrent, throwsA(isA<StarSyncGoogleAuthException>()));
  });

  test('identity gap state round-trips and defaults to false', () {
    final state = StarSyncState(
      deviceId: 'device',
      dataKey: 'key',
      keyId: 'key',
      identityGapOnly: true,
    );
    final json = state.toJson();
    expect(StarSyncState.fromJson(json).identityGapOnly, isTrue);
    json.remove('identityGapOnly');
    expect(StarSyncState.fromJson(json).identityGapOnly, isFalse);
  });

  for (final scenario in ['account change', 'restart', 'sync while unknown']) {
    test('identity gap resolves for the same account: $scenario', () async {
      final remote = _Transport();
      final storage = _Storage();
      final activity = GakujoActivityStore(secureStorage: storage);
      String? account = 'A';
      StarSyncEngine make() => StarSyncEngine(
        activityStore: activity,
        secureStorage: storage,
        loginId: () => account,
        transportFactory: (_) => remote,
      );
      var engine = make();
      await engine.setUpWithDrive(config);
      await engine.syncNow();
      if (scenario == 'sync while unknown') {
        account = null;
        await engine.syncNow();
      } else {
        await engine.runAccountChange(() async => account = null);
      }
      expect(
        StarSyncState.fromJson(jsonDecode(storage.values[starSyncStateKey]!))
            .identityGapOnly,
        isTrue,
      );
      if (scenario == 'restart') {
        engine.dispose();
        engine = make();
        await engine.load();
      }
      if (scenario == 'sync while unknown') {
        account = 'A';
      } else {
        await engine.runAccountChange(() async => account = 'A');
      }
      final lists = remote.lists;
      await engine.syncNow();
      expect(remote.lists, greaterThan(lists));
      expect(engine.status.value.status, isNot(StarSyncStatus.accountReturned));
      final state = StarSyncState.fromJson(
        jsonDecode(storage.values[starSyncStateKey]!),
      );
      expect(state.localReviewRequired, isFalse);
      expect(state.identityGapOnly, isFalse);
      await activity.upsertStarredMessage(GakujoStarredMessage(
        keijitype: '1',
        genrecd: '2',
        seqNo: '3',
        title: 'star',
        starredAt: DateTime.utc(2026),
      ));
      final puts = remote.puts;
      await engine.syncNow();
      expect(remote.puts, greaterThan(puts));
      engine.dispose();
    });
  }

  for (final scenario in ['notified', 'direct', 'scheduled']) {
    test('star added during identity gap requires review: $scenario', () async {
      final remote = _Transport();
      final storage = _Storage();
      final activity = GakujoActivityStore(secureStorage: storage);
      String? account = 'A';
      final engine = StarSyncEngine(
        activityStore: activity,
        secureStorage: storage,
        loginId: () => account,
        transportFactory: (_) => remote,
      );
      await engine.setUpWithDrive(config);
      await engine.syncNow();
      await engine.runAccountChange(() async => account = null);
      if (scenario != 'scheduled') {
        await activity.upsertStarredMessage(GakujoStarredMessage(
          keijitype: '1',
          genrecd: '2',
          seqNo: '3',
          title: 'star',
          starredAt: DateTime.utc(2026),
        ));
      }
      if (scenario == 'notified') {
        await engine.syncNow(trigger: StarSyncTrigger.localChange);
      } else if (scenario == 'scheduled') {
        engine.scheduleSync();
      }
      await engine.runAccountChange(() async => account = 'A');
      final lists = remote.lists;
      await engine.syncNow();
      expect(engine.status.value.status, StarSyncStatus.accountReturned);
      expect(remote.lists, lists);
      expect(
        StarSyncState.fromJson(jsonDecode(storage.values[starSyncStateKey]!))
            .localReviewRequired,
        isTrue,
      );
      engine.dispose();
    });
  }

  test('confirmed different account during identity gap requires review', () async {
    final remote = _Transport();
    final storage = _Storage();
    String? account = 'A';
    final engine = StarSyncEngine(
      activityStore: GakujoActivityStore(secureStorage: storage),
      secureStorage: storage,
      loginId: () => account,
      transportFactory: (_) => remote,
    );
    await engine.setUpWithDrive(config);
    await engine.runAccountChange(() async => account = null);
    await engine.runAccountChange(() async => account = 'B');
    await engine.runAccountChange(() async => account = null);
    await engine.runAccountChange(() async => account = 'A');
    await engine.syncNow();
    expect(engine.status.value.status, StarSyncStatus.accountReturned);
    expect(
      StarSyncState.fromJson(jsonDecode(storage.values[starSyncStateKey]!))
          .identityGapOnly,
      isFalse,
    );
    engine.dispose();
  });

  test('failed transition save keeps a different account conservative', () async {
    final remote = _Transport();
    final storage = _Storage();
    String? account = 'A';
    StarSyncEngine make() => StarSyncEngine(
      activityStore: GakujoActivityStore(secureStorage: storage),
      secureStorage: storage,
      loginId: () => account,
      transportFactory: (_) => remote,
    );
    var engine = make();
    await engine.setUpWithDrive(config);
    await engine.runAccountChange(() async => account = null);
    await engine.runAccountChange(() async {
      account = 'B';
      storage.failWriteKeyOnce = starSyncStateKey;
    });
    engine.dispose();
    account = 'A';
    engine = make();
    await engine.load();
    await engine.syncNow();
    expect(engine.status.value.status, StarSyncStatus.accountReturned);
    engine.dispose();
  });

  test('a failed star read during identity return requires review', () async {
    final remote = _Transport();
    final storage = _Storage();
    String? account = 'A';
    final engine = StarSyncEngine(
      activityStore: GakujoActivityStore(secureStorage: storage),
      secureStorage: storage,
      loginId: () => account,
      transportFactory: (_) => remote,
    );
    await engine.setUpWithDrive(config);
    await engine.runAccountChange(() async => account = null);
    storage.onStarRead = () => throw StateError('star read failed');
    await engine.runAccountChange(() async => account = 'A');
    storage.onStarRead = null;
    await engine.syncNow();
    expect(engine.status.value.status, StarSyncStatus.accountReturned);
    engine.dispose();
  });

  test('local change during a running sync invalidates identity gap', () async {
    final remote = _Transport();
    final storage = _Storage();
    String? account = 'A';
    final engine = StarSyncEngine(
      activityStore: GakujoActivityStore(secureStorage: storage),
      secureStorage: storage,
      loginId: () => account,
      transportFactory: (_) => remote,
    );
    await engine.setUpWithDrive(config);
    remote.listStarted = Completer<void>();
    remote.listRelease = Completer<void>();
    final started = remote.listStarted!;
    final release = remote.listRelease!;
    final running = engine.syncNow();
    await started.future;
    account = null;
    final local = engine.syncNow(trigger: StarSyncTrigger.localChange);
    release.complete();
    await running;
    await local;
    account = 'A';
    await engine.syncNow();
    expect(engine.status.value.status, StarSyncStatus.accountReturned);
    engine.dispose();
  });

  test('local change during account transition requires review', () async {
    final remote = _Transport();
    final storage = _Storage();
    String? account = 'A';
    final engine = StarSyncEngine(
      activityStore: GakujoActivityStore(secureStorage: storage),
      secureStorage: storage,
      loginId: () => account,
      transportFactory: (_) => remote,
    );
    await engine.setUpWithDrive(config);
    final started = Completer<void>();
    final release = Completer<void>();
    final change = engine.runAccountChange(() async {
      account = null;
      started.complete();
      await release.future;
    });
    await started.future;
    engine.scheduleSync();
    release.complete();
    await change;
    await engine.runAccountChange(() async => account = 'A');
    await engine.syncNow();
    expect(engine.status.value.status, StarSyncStatus.accountReturned);
    engine.dispose();
  });

  test('pending change before identity gap is uploaded after return', () async {
    final remote = _Transport();
    final storage = _Storage();
    final activity = GakujoActivityStore(secureStorage: storage);
    String? account = 'A';
    var allowed = true;
    final engine = StarSyncEngine(
      activityStore: activity,
      secureStorage: storage,
      loginId: () => account,
      canSync: () => allowed,
      transportFactory: (_) => remote,
    );
    await engine.setUpWithDrive(config);
    await engine.syncNow();
    await activity.upsertStarredMessage(GakujoStarredMessage(
      keijitype: '1',
      genrecd: '2',
      seqNo: '3',
      title: 'star',
      starredAt: DateTime.utc(2026),
    ));
    allowed = false;
    await engine.syncNow(trigger: StarSyncTrigger.localChange);
    expect(
      StarSyncState.fromJson(jsonDecode(storage.values[starSyncStateKey]!))
          .pendingLocalChange,
      isTrue,
    );
    await engine.runAccountChange(() async => account = null);
    await engine.runAccountChange(() async => account = 'A');
    allowed = true;
    final puts = remote.puts;
    await engine.syncNow();
    final state = StarSyncState.fromJson(
      jsonDecode(storage.values[starSyncStateKey]!),
    );
    expect(state.localReviewRequired, isFalse);
    expect(state.pendingLocalChange, isFalse);
    expect(state.records.containsKey('1|2|3'), isTrue);
    expect(remote.puts, greaterThan(puts));
    engine.dispose();
  });

  test('local change during gap invalidates an earlier pending change', () async {
    final remote = _Transport();
    final storage = _Storage();
    String? account = 'A';
    var allowed = false;
    final engine = StarSyncEngine(
      activityStore: GakujoActivityStore(secureStorage: storage),
      secureStorage: storage,
      loginId: () => account,
      canSync: () => allowed,
      transportFactory: (_) => remote,
    );
    await engine.setUpWithDrive(config);
    await engine.syncNow(trigger: StarSyncTrigger.localChange);
    await engine.runAccountChange(() async => account = null);
    await engine.syncNow(trigger: StarSyncTrigger.localChange);
    await engine.runAccountChange(() async => account = 'A');
    allowed = true;
    await engine.syncNow();
    expect(engine.status.value.status, StarSyncStatus.accountReturned);
    expect(
      StarSyncState.fromJson(jsonDecode(storage.values[starSyncStateKey]!))
          .localReviewRequired,
      isTrue,
    );
    engine.dispose();
  });

  for (final path in ['stars', 'favorites']) {
    test('account change while $path apply waits prevents the write', () async {
      final remote = _Transport();
      final sourceStorage = _Storage();
      final targetStorage = _Storage();
      final sourceActivity = GakujoActivityStore(secureStorage: sourceStorage);
      final targetActivity = _DelayedActivityStore(targetStorage);
      var account = 'student';
      StarSyncEngine make(
        _Storage storage,
        GakujoActivityStore activity,
        String Function() login,
      ) => StarSyncEngine(
        loginId: login,
        activityStore: activity,
        secureStorage: storage,
        transportFactory: (_) => remote,
        collections: [StarSyncFavoritesCollection(activity)],
      );
      final source = make(sourceStorage, sourceActivity, () => 'student');
      final target = make(targetStorage, targetActivity, () => account);
      await source.setUpWithDrive(config);
      await target.setUpWithDrive(config);
      if (path == 'stars') {
        await sourceActivity.upsertStarredMessage(
          GakujoStarredMessage(
            keijitype: '1',
            genrecd: '2',
            seqNo: '3',
            title: 'remote',
            starredAt: DateTime.utc(2026),
          ),
        );
      } else {
        await sourceActivity.addFavorite(
          GakujoFavoritePage(
            title: 'remote',
            url: 'https://example.com/page',
            addedAt: DateTime.utc(2026),
          ),
        );
      }
      await source.syncNow();
      targetActivity.started = Completer<void>();
      targetActivity.release = Completer<void>();
      targetActivity.delayStars = path == 'stars';
      targetActivity.delayFavorites = path == 'favorites';
      final syncing = target.syncNow();
      await targetActivity.started!.future;
      account = 'other';
      targetActivity.release!.complete();
      await syncing;
      expect(target.status.value.status, StarSyncStatus.accountMismatch);
      expect(await targetActivity.loadStarredMessages(), isEmpty);
      expect(await targetActivity.loadFavoritesForBackup(), isEmpty);
      source.dispose();
      target.dispose();
    });
  }

  test('failed installation removes both keys and keeps local stars', () async {
    for (final mode in [
      'drive',
      'drive reset',
      'join',
    ]) {
      for (final failedKey in [starSyncStateKey, starSyncConfigKey]) {
        final remote = _Transport();
        if (mode == 'join') {
          final firstStorage = _Storage();
          final first = StarSyncEngine(
            loginId: () => 'student',
            activityStore: GakujoActivityStore(secureStorage: firstStorage),
            secureStorage: firstStorage,
            transportFactory: (_) => remote,
          );
          await first.setUpWithDrive(config);
          first.dispose();
        }
        final storage = _Storage();
        final activity = GakujoActivityStore(secureStorage: storage);
        await activity.upsertStarredMessage(
          GakujoStarredMessage(
            keijitype: '1',
            genrecd: '2',
            seqNo: '3',
            title: 'kept',
            starredAt: DateTime.utc(2026),
          ),
        );
        final stars = storage.values['more_better_gakujo_starred_messages'];
        final engine = StarSyncEngine(
          loginId: () => 'student',
          activityStore: activity,
          secureStorage: storage,
          transportFactory: (_) => remote,
        );
        storage.failWriteKeyOnce = failedKey;
        final Future<void> setup;
        switch (mode) {
          case 'drive':
          case 'drive reset':
            setup = engine
                .setUpWithDrive(
                  config,
                  resetExisting: mode == 'drive reset',
                  clearLocalStars: await engine.snapshotLocalStars(),
                )
                .then((_) {});
          default:
            setup = engine.setUpWithDrive(
              config, clearLocalStars: await engine.snapshotLocalStars(),
            ).then((_) {});
        }
        await expectLater(setup, throwsStateError);
        expect(engine.status.value.enabled, isFalse);
        expect(engine.config, isNull);
        expect(storage.values.containsKey(starSyncStateKey), isFalse);
        expect(storage.values.containsKey(starSyncConfigKey), isFalse);
        expect(storage.values['more_better_gakujo_starred_messages'], stars);
        expect((await activity.loadStarredMessages()).single.title, 'kept');
        engine.dispose();
      }
    }
  });

  test('setup clears only the stars captured at the choice', () async {
    for (final mode in ['drive', 'join']) {
      final remote = _Transport();
      if (mode == 'join') {
        final firstStorage = _Storage();
        final first = StarSyncEngine(
          loginId: () => 'student',
          activityStore: GakujoActivityStore(secureStorage: firstStorage),
          secureStorage: firstStorage,
          transportFactory: (_) => remote,
        );
        await first.setUpWithDrive(config);
        first.dispose();
      }
      final storage = _Storage();
      final activity = GakujoActivityStore(secureStorage: storage);
      final engine = StarSyncEngine(
        loginId: () => 'student',
        activityStore: activity,
        secureStorage: storage,
        transportFactory: (_) => remote,
      );
      GakujoStarredMessage star(String id) => GakujoStarredMessage(
        keijitype: '1',
        genrecd: '2',
        seqNo: id,
        title: id,
        starredAt: DateTime.utc(2026),
      );
      await activity.upsertStarredMessage(star('3'));
      final snapshot = await engine.snapshotLocalStars();
      expect(snapshot, {'1|2|3': DateTime.utc(2026).toIso8601String()});
      await activity.upsertStarredMessage(star('4'));
      switch (mode) {
        case 'drive':
          await engine.setUpWithDrive(config, clearLocalStars: snapshot);
        case 'join':
          await engine.setUpWithDrive(config, clearLocalStars: snapshot);
      }
      expect((await activity.loadStarredMessages()).map((star) => star.seqNo), [
        '4',
      ]);
      engine.dispose();
    }
  });

  test(
    'replayed clear preserves a star re-added after state save fails',
    () async {
      final remote = _Transport();
      final storage = _Storage();
      final activity = GakujoActivityStore(secureStorage: storage);
      final engine = StarSyncEngine(
        loginId: () => 'student',
        activityStore: activity,
        secureStorage: storage,
        transportFactory: (_) => remote,
      );
      GakujoStarredMessage star(DateTime time) => GakujoStarredMessage(
        keijitype: '1',
        genrecd: '2',
        seqNo: '3',
        title: 'star',
        starredAt: time,
      );
      await activity.upsertStarredMessage(star(DateTime.utc(2026)));
      final snapshot = await engine.snapshotLocalStars();
      storage.failStateAfterStarWrite = true;
      await expectLater(
        engine.setUpWithDrive(config, clearLocalStars: snapshot),
        throwsStateError,
      );
      expect(await activity.loadStarredMessages(), isEmpty);
      expect(
        StarSyncState.fromJson(jsonDecode(storage.values[starSyncStateKey]!))
            .pendingLocalClear,
        snapshot,
      );
      await activity.upsertStarredMessage(star(DateTime.utc(2026, 1, 2)));
      await engine.syncNow();
      expect(
        (await activity.loadStarredMessages()).single.starredAt,
        DateTime.utc(2026, 1, 2),
      );
      expect(
        StarSyncState.fromJson(jsonDecode(storage.values[starSyncStateKey]!))
            .pendingLocalClear,
        isEmpty,
      );
      engine.dispose();
    },
  );

  test('unreleased legacy clear fields are ignored', () async {
    final state = StarSyncState(
      deviceId: 'device',
      dataKey: 'key',
      keyId: 'key',
    ).toJson();
    state['pendingLocalClear'] = true;
    state['pendingLocalClearIds'] = ['1|2|3'];
    expect(StarSyncState.fromJson(state).pendingLocalClear, isEmpty);
  });

  test('failed setup clear is completed before the next upload', () async {
    final remote = _Transport();
    final storage = _Storage();
    final activity = GakujoActivityStore(secureStorage: storage);
    final engine = StarSyncEngine(
      loginId: () => 'student',
      activityStore: activity,
      secureStorage: storage,
      transportFactory: (_) => remote,
    );
    await activity.upsertStarredMessage(
      GakujoStarredMessage(
        keijitype: '1',
        genrecd: '2',
        seqNo: '3',
        title: 'old',
        starredAt: DateTime.utc(2026),
      ),
    );
    storage.failStarWriteOnce = true;
    await expectLater(
      engine.setUpWithDrive(config,
        clearLocalStars: await engine.snapshotLocalStars(),
      ),
      throwsStateError,
    );
    expect(engine.status.value.status, StarSyncStatus.error);
    expect(engine.status.value.lastError, '端末内のスターを消去できませんでした');
    var state = StarSyncState.fromJson(
      jsonDecode(storage.values[starSyncStateKey]!),
    );
    expect(state.pendingLocalClear, {
      '1|2|3': DateTime.utc(2026).toIso8601String(),
    });
    expect((await activity.loadStarredMessages()).single.title, 'old');
    await activity.upsertStarredMessage(
      GakujoStarredMessage(
        keijitype: '1',
        genrecd: '2',
        seqNo: '4',
        title: 'new',
        starredAt: DateTime.utc(2026),
      ),
    );
    await engine.syncNow();
    state = StarSyncState.fromJson(
      jsonDecode(storage.values[starSyncStateKey]!),
    );
    expect(state.pendingLocalClear, isEmpty);
    expect((await activity.loadStarredMessages()).single.title, 'new');
    final bytes = remote.files['stars/devices/${state.deviceId}']!;
    final plain = await decryptStarSyncFile(
      dataKey: starSyncKeyFromBytes(base64Decode(state.dataKey)),
      keyId: state.keyId,
      bytes: bytes,
      expectedDeviceId: state.deviceId,
    );
    expect(StarSyncDocument.fromBytes(plain).records.keys, ['1|2|4']);
    engine.dispose();
  });

  test(
    'load and sync retry a persisted local clear before transport',
    () async {
      final remote = _Transport();
      final storage = _Storage();
      final activity = GakujoActivityStore(secureStorage: storage);
      var factories = 0;
      StarSyncEngine makeEngine() => StarSyncEngine(
        loginId: () => 'student',
        activityStore: activity,
        secureStorage: storage,
        transportFactory: (_) {
          factories++;
          return remote;
        },
      );
      final first = makeEngine();
      await first.setUpWithDrive(config);
      first.dispose();
      await activity.upsertStarredMessage(
        GakujoStarredMessage(
          keijitype: '1',
          genrecd: '2',
          seqNo: '3',
          title: 'old',
          starredAt: DateTime.utc(2026),
        ),
      );
      final json =
          jsonDecode(storage.values[starSyncStateKey]!) as Map<String, dynamic>;
      json['pendingLocalClear'] = await first.snapshotLocalStars();
      storage.values[starSyncStateKey] = jsonEncode(json);
      final engine = makeEngine();
      final beforeFactories = factories;
      final beforeLists = remote.lists;
      final beforePuts = remote.puts;
      final beforeGets = Map<String, int>.of(remote.gets);
      storage.failStarWriteOnce = true;
      await engine.load();
      expect(engine.status.value.status, StarSyncStatus.error);
      expect(engine.status.value.lastError, '端末内のスターを消去できませんでした');
      expect(factories, beforeFactories);
      expect(
        jsonDecode(storage.values[starSyncStateKey]!)['pendingLocalClear'],
        {'1|2|3': DateTime.utc(2026).toIso8601String()},
      );
      storage.failStarWriteOnce = true;
      await expectLater(engine.syncNow(), throwsStateError);
      expect(factories, beforeFactories);
      expect(remote.lists, beforeLists);
      expect(remote.puts, beforePuts);
      expect(remote.gets, beforeGets);
      expect(
        jsonDecode(storage.values[starSyncStateKey]!)['pendingLocalClear'],
        {'1|2|3': DateTime.utc(2026).toIso8601String()},
      );
      expect((await activity.loadStarredMessages()).single.title, 'old');
      await engine.load();
      expect(await activity.loadStarredMessages(), isEmpty);
      expect(
        jsonDecode(storage.values[starSyncStateKey]!)['pendingLocalClear'],
        isEmpty,
      );
      await engine.syncNow();
      expect(await activity.loadStarredMessages(), isEmpty);
      engine.dispose();
    },
  );

  test(
    'account hash callback gates transport on the active identity',
    () async {
      final remote = _Transport();
      final storage = _Storage();
      String? active = starSyncAccountHash('A');
      final engine = StarSyncEngine(
        loginId: () => 'A',
        accountHash: () => active,
        activityStore: GakujoActivityStore(secureStorage: storage),
        secureStorage: storage,
        transportFactory: (_) => remote,
      );
      active = null;
      await expectLater(
        engine.setUpWithDrive(config),
        throwsA(isA<StarSyncActiveAccountRequiredException>()),
      );
      active = starSyncAccountHash('B');
      await expectLater(
        engine.setUpWithDrive(config),
        throwsA(isA<StarSyncActiveAccountRequiredException>()),
      );
      expect(remote.lists, 0);
      expect(remote.puts, 0);
      expect(remote.gets, isEmpty);
      active = starSyncAccountHash('A');
      await engine.setUpWithDrive(config);
      final lists = remote.lists;
      final puts = remote.puts;
      final gets = Map<String, int>.of(remote.gets);
      active = null;
      await engine.syncNow();
      expect(engine.status.value.status, StarSyncStatus.accountMismatch);
      expect(engine.status.value.activeAccountUnknown, isTrue);
      expect(remote.lists, lists);
      expect(remote.puts, puts);
      expect(remote.gets, gets);
      active = starSyncAccountHash('B');
      await engine.syncNow();
      expect(engine.status.value.status, StarSyncStatus.accountMismatch);
      expect(engine.status.value.activeAccountUnknown, isFalse);
      expect(remote.lists, lists);
      expect(remote.puts, puts);
      expect(remote.gets, gets);
      active = starSyncAccountHash('A');
      await engine.syncNow();
      await engine.resumeKeepingLocal();
      await engine.syncNow();
      expect(remote.lists, greaterThan(lists));
      engine.dispose();
    },
  );

  test('pending clear waits for the bound account', () async {
    final remote = _Transport();
    final storage = _Storage();
    final activity = GakujoActivityStore(secureStorage: storage);
    var account = 'A';
    final engine = StarSyncEngine(
      loginId: () => account,
      activityStore: activity,
      secureStorage: storage,
      transportFactory: (_) => remote,
    );
    await activity.upsertStarredMessage(
      GakujoStarredMessage(
        keijitype: '1',
        genrecd: '2',
        seqNo: '3',
        title: 'old',
        starredAt: DateTime.utc(2026),
      ),
    );
    storage.failStarWriteOnce = true;
    await expectLater(
      engine.setUpWithDrive(config,
        clearLocalStars: await engine.snapshotLocalStars(),
      ),
      throwsStateError,
    );
    await engine.runAccountChange(() async => account = 'B');
    final lists = remote.lists;
    final puts = remote.puts;
    final gets = Map<String, int>.of(remote.gets);
    await engine.syncNow();
    expect((await activity.loadStarredMessages()).single.title, 'old');
    expect(remote.lists, lists);
    expect(remote.puts, puts);
    expect(remote.gets, gets);
    await engine.load();
    expect((await activity.loadStarredMessages()).single.title, 'old');
    expect(remote.lists, lists);
    expect(remote.puts, puts);
    expect(remote.gets, gets);
    engine.dispose();
  });

  test(
    'setup generation rejects an account that changed and returned',
    () async {
      for (final drive in [false, true]) {
        final storage = _Storage();
        final remote = _Transport();
        var account = 'A';
        final engine = StarSyncEngine(
          loginId: () => account,
          activityStore: GakujoActivityStore(secureStorage: storage),
          secureStorage: storage,
          transportFactory: (_) => remote,
        );
        final expectedAccount = engine.requireAccount();
        final generation = engine.accountGeneration;
        final started = Completer<void>();
        final release = Completer<void>();
        remote.getStarted = started;
        remote.getRelease = release;
        final Future<void> setup = drive
            ? engine
                  .setUpWithDrive(
                    config,
                    expectedAccount: expectedAccount,
                    expectedGeneration: generation,
                  )
                  .then((_) {})
            : engine.setUpWithDrive(config,
                expectedAccount: expectedAccount,
                expectedGeneration: generation,
              ).then((_) {});
        await started.future;
        await engine.runAccountChange(() async => account = 'B');
        await engine.runAccountChange(() async => account = 'A');
        release.complete();
        await expectLater(
          setup,
          throwsA(isA<StarSyncAccountMismatchException>()),
        );
        expect(engine.accountGeneration, generation + 2);
        expect(engine.status.value.enabled, isFalse);
        expect(storage.values.containsKey(starSyncStateKey), isFalse);
        expect(remote.puts, 0);
        expect(remote.files, isEmpty);
        engine.dispose();
      }
    },
  );

  test('installation rejects a returned account generation', () async {
    final storage = _Storage();
    final remote = _Transport();
    final firstStorage = _Storage();
    final first = StarSyncEngine(
      loginId: () => 'A',
      activityStore: GakujoActivityStore(secureStorage: firstStorage),
      secureStorage: firstStorage,
      transportFactory: (_) => remote,
    );
    await first.setUpWithDrive(config);
    first.dispose();
    var account = 'A';
    final engine = StarSyncEngine(
      loginId: () => account,
      activityStore: GakujoActivityStore(secureStorage: storage),
      secureStorage: storage,
      transportFactory: (_) => remote,
    );
    final expectedAccount = engine.requireAccount();
    final generation = engine.accountGeneration;
    final started = Completer<void>();
    final release = Completer<void>();
    remote.getStarted = started;
    remote.getRelease = release;
    final puts = remote.puts;
    final setup = engine.setUpWithDrive(config,
      expectedAccount: expectedAccount,
      expectedGeneration: generation,
    ).then((_) {});
    await started.future;
    await engine.runAccountChange(() async => account = 'B');
    await engine.runAccountChange(() async => account = 'A');
    release.complete();
    await expectLater(setup, throwsA(isA<StarSyncAccountMismatchException>()));
    expect(remote.puts, puts);
    expect(storage.values.containsKey(starSyncStateKey), isFalse);
    engine.dispose();
  });

  test(
    'bound action blocks account changes and rejects stale generations',
    () async {
      final storage = _Storage();
      var account = 'student';
      final engine = StarSyncEngine(
        loginId: () => account,
        activityStore: GakujoActivityStore(secureStorage: storage),
        secureStorage: storage,
        transportFactory: (_) => _Transport(),
      );
      await engine.setUpWithDrive(config);
      final generation = engine.accountGeneration;
      final boundAccount = engine.requireAccount();
      final started = Completer<void>();
      final release = Completer<void>();
      final action = engine.runBoundToAccount(
        expectedAccount: boundAccount,
        expectedGeneration: generation,
        action: () async {
          started.complete();
          await release.future;
          return 42;
        },
      );
      await started.future;
      var changed = false;
      final change = engine.runAccountChange(() async {
        account = 'other';
        changed = true;
      });
      await Future<void>.delayed(Duration.zero);
      expect(changed, isFalse);
      release.complete();
      expect(await action, 42);
      await change;
      var restored = false;
      await expectLater(
        engine.runBoundToAccount(
          expectedAccount: boundAccount,
          expectedGeneration: generation,
          action: () async {
            restored = true;
          },
        ),
        throwsA(isA<StarSyncAccountMismatchException>()),
      );
      expect(restored, isFalse);
      engine.dispose();
    },
  );

  test('bound account check fails as soon as the identity drops', () async {
    final storage = _Storage();
    String? account = 'student';
    final engine = StarSyncEngine(
      loginId: () => account,
      activityStore: GakujoActivityStore(secureStorage: storage),
      secureStorage: storage,
      transportFactory: (_) => _Transport(),
    );
    await engine.setUpWithDrive(config);
    final generation = engine.accountGeneration;
    final boundAccount = engine.requireAccount();
    bool current() => engine.isBoundAccountCurrent(
      expectedAccount: boundAccount,
      expectedGeneration: generation,
    );
    expect(current(), isTrue);
    account = null;
    expect(current(), isFalse);
    account = 'student';
    expect(current(), isTrue);
    await engine.runAccountChange(() async {});
    expect(current(), isFalse);
    engine.dispose();
  });

  test('synchronous invalidation stops a sync blocked in list', () async {
    final remote = _Transport();
    final storage = _Storage();
    String? active = starSyncAccountHash('student');
    final engine = StarSyncEngine(
      loginId: () => 'student',
      accountHash: () => active,
      activityStore: GakujoActivityStore(secureStorage: storage),
      secureStorage: storage,
      transportFactory: (_) => remote,
    );
    await engine.setUpWithDrive(config);
    remote.listStarted = Completer<void>();
    remote.listRelease = Completer<void>();
    final started = remote.listStarted!;
    final release = remote.listRelease!;
    final puts = remote.puts;
    final deletes = remote.deletes;
    final syncing = engine.syncNow();
    await started.future;
    active = null;
    final change = engine.runAccountChange(() async {});
    release.complete();
    await syncing;
    await change;
    expect(remote.puts, puts);
    expect(remote.deletes, deletes);
    engine.dispose();
  });

  test('account change waits for the complete sync', () async {
    final remote = _Transport();
    final storage = _Storage();
    var account = 'student';
    final engine = StarSyncEngine(
      loginId: () => account,
      activityStore: GakujoActivityStore(secureStorage: storage),
      secureStorage: storage,
      transportFactory: (_) => remote,
    );
    await engine.setUpWithDrive(config);
    remote.listStarted = Completer<void>();
    remote.listRelease = Completer<void>();
    final started = remote.listStarted!;
    final release = remote.listRelease!;
    final syncing = engine.syncNow();
    await started.future;
    var changed = false;
    final change = engine.runAccountChange(() async {
      account = 'other';
      changed = true;
    });
    await Future<void>.delayed(Duration.zero);
    expect(changed, isFalse);
    release.complete();
    await syncing;
    await change;
    final puts = remote.puts;
    await engine.syncNow();
    expect(remote.puts, puts);
    expect(engine.status.value.status, StarSyncStatus.accountMismatch);
  });

  test('failed account change still records the transition', () async {
    final storage = _Storage();
    var account = 'A';
    final engine = StarSyncEngine(
      loginId: () => account,
      activityStore: GakujoActivityStore(secureStorage: storage),
      secureStorage: storage,
      transportFactory: (_) => _Transport(),
    );
    await engine.setUpWithDrive(config);
    await expectLater(
      engine.runAccountChange(() async {
        account = 'B';
        throw StateError('change failed');
      }),
      throwsStateError,
    );
    expect(
      (jsonDecode(storage.values[starSyncStateKey]!)
          as Map)['localReviewRequired'],
      isTrue,
    );
    engine.dispose();
  });

  test('account changes persist the review flag before changing', () async {
    final storage = _Storage();
    final remote = _Transport();
    final engine = StarSyncEngine(
      loginId: () => 'A',
      activityStore: GakujoActivityStore(secureStorage: storage),
      secureStorage: storage,
      transportFactory: (_) => remote,
    );
    await engine.setUpWithDrive(config);
    var called = false;
    storage.failWriteKeyOnce = starSyncStateKey;
    await expectLater(
      engine.runAccountChange(() async => called = true),
      throwsStateError,
    );
    expect(called, isFalse);
    await engine.runAccountChange(() async {
      called = true;
    });
    expect(called, isTrue);
    expect(
      (jsonDecode(storage.values[starSyncStateKey]!)
          as Map)['localReviewRequired'],
      isFalse,
    );
    await engine.runAccountChange(() async {
      storage.failWriteKeyOnce = starSyncStateKey;
    });
    expect(
      (jsonDecode(storage.values[starSyncStateKey]!)
          as Map)['localReviewRequired'],
      isTrue,
    );
    await engine.syncNow();
    expect(engine.status.value.status, StarSyncStatus.accountReturned);
    engine.dispose();
  });

  test('setup rejects an account changed during sign-in', () async {
    for (final mode in ['drive', 'join']) {
      final storage = _Storage();
      final remote = _Transport();
      var account = 'A';
      final activity = GakujoActivityStore(secureStorage: storage);
      final engine = StarSyncEngine(
        loginId: () => account,
        activityStore: activity,
        secureStorage: storage,
        transportFactory: (_) => remote,
      );
      await activity.upsertStarredMessage(
        GakujoStarredMessage(
          keijitype: '1',
          genrecd: '2',
          seqNo: '3',
          title: 'kept',
          starredAt: DateTime.utc(2026),
        ),
      );
      final expectedAccount = engine.requireAccount();
      account = 'B';
      final Future<void> setup;
      switch (mode) {
        case 'drive':
          setup = engine
              .setUpWithDrive(
                config,
                clearLocalStars: await engine.snapshotLocalStars(),
                expectedAccount: expectedAccount,
              )
              .then((_) {});
        default:
          setup = engine.setUpWithDrive(
            config, clearLocalStars: await engine.snapshotLocalStars(),
            expectedAccount: expectedAccount,
          ).then((_) {});
      }
      await expectLater(
        setup,
        throwsA(isA<StarSyncAccountMismatchException>()),
      );
      expect(engine.status.value.enabled, isFalse);
      expect(storage.values.containsKey(starSyncStateKey), isFalse);
      expect((await activity.loadStarredMessages()).single.title, 'kept');
      expect(remote.files, isEmpty);
      engine.dispose();
    }
  });

  test('setup rechecks account before clearing or installing', () async {
    for (final drive in [false, true]) {
      final remote = _Transport();
      final storage = _Storage();
      final activity = GakujoActivityStore(secureStorage: storage);
      var account = 'student';
      final engine = StarSyncEngine(
        loginId: () => account,
        activityStore: activity,
        secureStorage: storage,
        transportFactory: (_) => remote,
      );
      await activity.upsertStarredMessage(
        GakujoStarredMessage(
          keijitype: '1',
          genrecd: '2',
          seqNo: '3',
          title: 'kept',
          starredAt: DateTime.utc(2026),
        ),
      );
      remote.listStarted = Completer<void>();
      remote.listRelease = Completer<void>();
      final started = remote.listStarted!;
      final release = remote.listRelease!;
      final setup = drive
          ? engine.setUpWithDrive(
              config,
              resetExisting: true,
              clearLocalStars: await engine.snapshotLocalStars(),
            )
          : engine.setUpWithDrive(config,
              resetExisting: true,
              clearLocalStars: await engine.snapshotLocalStars(),
            );
      await started.future;
      await engine.runAccountChange(() async {
        account = 'other';
      });
      release.complete();
      await expectLater(
        setup,
        throwsA(isA<StarSyncAccountMismatchException>()),
      );
      expect((await activity.loadStarredMessages()).single.title, 'kept');
      expect(engine.status.value.enabled, isFalse);
      expect(storage.values.containsKey(starSyncStateKey), isFalse);
    }
  });

  test('drive join rechecks the account before installation', () async {
    final remote = _Transport();
    final first = _Storage();
    final second = _Storage();
    final a = StarSyncEngine(
      loginId: () => 'student',
      activityStore: GakujoActivityStore(secureStorage: first),
      secureStorage: first,
      transportFactory: (_) => remote,
    );
    await a.setUpWithDrive(config);
    var account = 'student';
    final activity = GakujoActivityStore(secureStorage: second);
    await activity.upsertStarredMessage(
      GakujoStarredMessage(
        keijitype: '1',
        genrecd: '2',
        seqNo: '3',
        title: 'kept',
        starredAt: DateTime.utc(2026),
      ),
    );
    final b = StarSyncEngine(
      loginId: () => account,
      activityStore: activity,
      secureStorage: second,
      transportFactory: (_) => remote,
    );
    remote.listStarted = Completer<void>();
    remote.listRelease = Completer<void>();
    final started = remote.listStarted!;
    final release = remote.listRelease!;
    final joining = b.setUpWithDrive(
      config, clearLocalStars: await b.snapshotLocalStars(),
    );
    await started.future;
    await b.runAccountChange(() async {
      account = 'other';
    });
    release.complete();
    await expectLater(
      joining,
      throwsA(isA<StarSyncAccountMismatchException>()),
    );
    expect((await activity.loadStarredMessages()).single.title, 'kept');
    expect(b.status.value.enabled, isFalse);
  });

  test('reset in memory cancels timers without writing storage', () async {
    final remote = _Transport();
    final storage = _Storage();
    _TestTimer? timer;
    final engine = StarSyncEngine(
      loginId: () => 'student',
      activityStore: GakujoActivityStore(secureStorage: storage),
      secureStorage: storage,
      transportFactory: (_) => remote,
      timerFactory: (_, callback) => timer = _TestTimer(callback),
    );
    await engine.setUpWithDrive(config);
    engine.scheduleSync();
    await engine.resetInMemory();
    expect(timer!.isActive, isFalse);
    expect(engine.status.value.enabled, isFalse);
    expect(storage.values.containsKey(starSyncConfigKey), isTrue);
  });

  test(
    'feature gate prevents cooldown retry and preserves pending change',
    () async {
      final remote = _Transport();
      final storage = _Storage();
      var allowed = true;
      var now = DateTime.utc(2026);
      _TestTimer? timer;
      final engine = StarSyncEngine(
        loginId: () => 'student',
        canSync: () => allowed,
        activityStore: GakujoActivityStore(secureStorage: storage),
        secureStorage: storage,
        transportFactory: (_) => remote,
        now: () => now,
        timerFactory: (_, callback) => timer = _TestTimer(callback),
      );
      await engine.setUpWithDrive(config);
      remote.serverFailures = 1;
      await expectLater(
        engine.syncNow(trigger: StarSyncTrigger.localChange),
        throwsA(isA<StarSyncTransportException>()),
      );
      final lists = remote.lists;
      allowed = false;
      now = now.add(const Duration(minutes: 3));
      timer!.fire();
      await Future<void>.delayed(Duration.zero);
      expect(remote.lists, lists);
      final state = StarSyncState.fromJson(
        jsonDecode(storage.values[starSyncStateKey]!),
      );
      expect(state.pendingLocalChange, isTrue);
    },
  );

  test('cap eviction stays deleted when an old device returns', () async {
    final remote = _Transport();
    final first = _Storage();
    final second = _Storage();
    StarSyncEngine make(_Storage storage) => StarSyncEngine(
      loginId: () => 'student',
      activityStore: GakujoActivityStore(secureStorage: storage),
      secureStorage: storage,
      transportFactory: (_) => remote,
    );
    GakujoStarredMessage star(int id) => GakujoStarredMessage(
      keijitype: '1',
      genrecd: '2',
      seqNo: '$id',
      title: 'star',
      starredAt: DateTime.utc(2026).add(Duration(seconds: id)),
    );
    final a = make(first);
    final b = make(second);
    await a.setUpWithDrive(config);
    await a.activityStore.upsertStarredMessage(star(0));
    await a.syncNow();
    await b.setUpWithDrive(config);
    await b.activityStore.replaceStarredMessages(
      List.generate(300, (i) => star(i + 1)),
    );
    await b.syncNow();
    final state = StarSyncState.fromJson(
      jsonDecode(second.values[starSyncStateKey]!),
    );
    expect(state.records['1|2|0']!.starred, isFalse);
    expect(state.records['1|2|0']!.title, isEmpty);
    await b.activityStore.removeStarredMessage('1|2|300');
    await b.syncNow();
    expect(
      (await b.activityStore.loadStarredMessages()).any((s) => s.id == '1|2|0'),
      isFalse,
    );
  });

  test('all setup paths require an account before any work', () async {
    for (final id in <String?>[null, '', '   ']) {
      final storage = _Storage();
      var transports = 0;
      final engine = StarSyncEngine(
        activityStore: GakujoActivityStore(secureStorage: storage),
        secureStorage: storage,
        loginId: () => id,
        transportFactory: (_) {
          transports++;
          return _Transport();
        },
      );
      await expectLater(
        engine.setUpWithDrive(config),
        throwsA(isA<StarSyncAccountRequiredException>()),
      );
      expect(storage.values, isEmpty);
      expect(transports, 0);
    }
  });

  test(
    'account changes stop all sync work until the account returns',
    () async {
      final remote = _Transport();
      final storage = _Storage();
      final activity = GakujoActivityStore(secureStorage: storage);
      String? id = 'student';
      var transports = 0;
      final engine = StarSyncEngine(
        activityStore: activity,
        secureStorage: storage,
        loginId: () => id,
        transportFactory: (_) {
          transports++;
          return remote;
        },
      );
      await engine.setUpWithDrive(config);
      await activity.upsertStarredMessage(
        GakujoStarredMessage(
          keijitype: '1',
          genrecd: '2',
          seqNo: '3',
          title: 'Local',
          starredAt: DateTime.utc(2026),
        ),
      );
      final before = jsonEncode(
        (await activity.loadStarredMessages()).map((e) => e.toJson()).toList(),
      );
      final calls = transports;
      final puts = remote.puts;
      for (final changedId in <String?>['other', null, '']) {
        id = changedId;
        await engine.syncNow();
        expect(engine.status.value.status, StarSyncStatus.accountMismatch);
        expect(transports, calls);
        expect(remote.puts, puts);
        expect(
          jsonEncode(
            (await activity.loadStarredMessages())
                .map((e) => e.toJson())
                .toList(),
          ),
          before,
        );
        await expectLater(
          engine.resetRemoteWithDrive(),
          throwsA(isA<StarSyncAccountMismatchException>()),
        );
      }
      expect(transports, calls);
      id = 'student';
      await engine.syncNow();
      expect(engine.status.value.status, StarSyncStatus.accountReturned);
      expect(transports, calls);
      expect(remote.puts, puts);
      await engine.resumeKeepingLocal();
      expect(engine.status.value.status, StarSyncStatus.ok);
      expect(transports, greaterThan(calls));
      expect(remote.puts, greaterThan(puts));
    },
  );

  test('account round trip without sync requires review', () async {
    final remote = _Transport();
    final storage = _Storage();
    var account = 'A';
    final engine = StarSyncEngine(
      activityStore: GakujoActivityStore(secureStorage: storage),
      secureStorage: storage,
      loginId: () => account,
      transportFactory: (_) => remote,
    );
    await engine.setUpWithDrive(config);
    final puts = remote.puts;
    final deletes = remote.deletes;
    await engine.runAccountChange(() async {
      account = 'B';
    });
    await engine.runAccountChange(() async {
      account = 'A';
    });
    await engine.syncNow();
    expect(engine.status.value.status, StarSyncStatus.accountReturned);
    expect(remote.puts, puts);
    expect(remote.deletes, deletes);
    engine.dispose();
  });

  test('setup clear snapshots collections and preserves later edits', () async {
    final remote = _Transport();
    final storage = _Storage();
    final favorites = _Collection('favorites')..entries = {'old': 'favorite'};
    final drafts = _Collection('report-drafts')..entries = {'old': 'draft'};
    final settings = _Collection('settings')..entries = {'A': 'settings'};
    final deadlines = _Collection('notified-deadlines', growOnly: true)
      ..entries = {'old': 'deadline'};
    final engine = StarSyncEngine(
      activityStore: GakujoActivityStore(secureStorage: storage),
      secureStorage: storage,
      loginId: () => 'A',
      transportFactory: (_) => remote,
      collections: [favorites, settings, drafts, deadlines],
    );
    final snapshot = await engine.snapshotLocalStars();
    favorites.entries!['new'] = 'later';
    await engine.setUpWithDrive(config, clearLocalStars: snapshot);
    expect(favorites.entries, {'new': 'later'});
    expect(settings.entries, isEmpty);
    expect(drafts.entries, isEmpty);
    expect(deadlines.entries, isEmpty);
    final state = jsonDecode(storage.values[starSyncStateKey]!) as Map;
    for (final name in [
      'favorites',
      'settings',
      'report-drafts',
      'notified-deadlines',
    ]) {
      final records = state['collectionStates'][name]['records'] as Map;
      expect(records.containsKey('old'), isFalse);
    }
    engine.dispose();
  });

  test('upgrade skips a theme clear and still clears favorites', () async {
    final remote = _Transport();
    final storage = _Storage();
    final favorites = _Collection('favorites');
    final appearance = _Collection('appearance')..entries = {'kawaii': true};
    StarSyncEngine make({required bool legacy}) => StarSyncEngine(
      activityStore: GakujoActivityStore(secureStorage: storage),
      secureStorage: storage,
      loginId: () => 'A',
      transportFactory: (_) => remote,
      collections: [if (legacy) appearance, favorites],
    );
    final old = make(legacy: true);
    await old.setUpWithDrive(config);
    favorites.entries = {'old': 'favorite'};
    final state = jsonDecode(storage.values[starSyncStateKey]!) as Map;
    state['pendingLocalClear'] = await old.snapshotLocalStars();
    state['collectionStates']['appearance']['pendingApplyRetry'] = true;
    state['collectionStates']['appearance']['applyRefusals'] = 5;
    storage.values[starSyncStateKey] = jsonEncode(state);
    final path = 'sync/appearance/${state['deviceId']}';
    final uploaded = remote.files[path]!;
    remote.files['sync/appearance/peer'] = [1];
    old.dispose();

    final engine = make(legacy: false);
    addTearDown(engine.dispose);
    await engine.load();
    expect(favorites.entries, isEmpty);
    await engine.syncNow();
    expect(engine.status.value.lastError, isNull);
    final saved = jsonDecode(storage.values[starSyncStateKey]!) as Map;
    expect(saved['pendingLocalClear'], isEmpty);
    expect(saved['collectionStates'], isNot(contains('appearance')));
    expect(saved['pendingLocalChange'], isFalse);
    expect(engine.collectionEnabled('appearance'), isFalse);
    expect(engine.collectionEnabled('favorites'), isTrue);
    expect(remote.files[path], same(uploaded));
    expect(remote.gets, isNot(contains('sync/appearance/peer')));
    expect(remote.files['sync/appearance/peer'], [1]);
  });

  test('setup snapshot includes disabled collections', () async {
    final remote = _Transport();
    final storage = _Storage();
    final favorites = _Collection('favorites')..entries = {'old': 'favorite'};
    final engine = StarSyncEngine(
      activityStore: GakujoActivityStore(secureStorage: storage),
      secureStorage: storage,
      loginId: () => 'A',
      transportFactory: (_) => remote,
      collections: [favorites],
    );
    await engine.setUpWithDrive(config);
    await engine.setCollectionEnabled('favorites', false);
    final snapshot = await engine.snapshotLocalStars();
    final encoded = snapshot.values.singleWhere(
      (value) => value.contains('favorites'),
    );
    expect(jsonDecode(encoded)['favorites'], {'old': 'favorite'});
    remote.files.removeWhere((key, _) => key.startsWith('sync/'));
    await engine.setUpWithDrive(config, clearLocalStars: snapshot);
    expect(favorites.entries, isEmpty);
    engine.dispose();
  });

  test(
    'unreadable drafts remain pending until all drafts are cleared',
    () async {
      final remote = _Transport();
      final storage = _Storage();
      final drafts = _Collection('report-drafts')..entries = null;
      final cutoff = DateTime.utc(2026, 1, 1);
      var readable = false;
      var clears = 0;
      StarSyncEngine makeEngine() => StarSyncEngine(
        activityStore: GakujoActivityStore(secureStorage: storage),
        secureStorage: storage,
        loginId: () => 'A',
        transportFactory: (_) => remote,
        now: () => cutoff,
        collections: [drafts],
        clearDraftsBefore: (time) async {
          expect(time, cutoff);
          clears++;
          if (!readable) return false;
          drafts.entries!.removeWhere(
            (_, value) => (value as int) <= time.millisecondsSinceEpoch,
          );
          return true;
        },
      );
      var engine = makeEngine();
      final snapshot = await engine.snapshotLocalStars();
      await engine.setUpWithDrive(config, clearLocalStars: snapshot);
      expect(await engine.prepareLocalDrafts(), isFalse);
      expect(
        remote.files.keys.where((key) => key.startsWith('sync/report-drafts/')),
        isEmpty,
      );
      await engine.disable();
      engine.dispose();
      engine = makeEngine();
      await engine.load();
      expect(await engine.prepareLocalDrafts(), isFalse);
      drafts.entries = {
        'old': cutoff.millisecondsSinceEpoch,
        'new': cutoff.millisecondsSinceEpoch + 1,
      };
      readable = true;
      expect(await engine.prepareLocalDrafts(), isTrue);
      expect(drafts.entries, {'new': cutoff.millisecondsSinceEpoch + 1});
      expect(storage.values[starSyncPendingDraftClearKey], isNull);
      final afterClear = clears;
      expect(await engine.prepareLocalDrafts(), isTrue);
      expect(clears, afterClear);
      engine.dispose();
    },
  );

  test('discard restores collections and defers unavailable drafts', () async {
    final remote = _Transport();
    final storage = _Storage();
    final favorites = _Collection('favorites')..entries = {'A': 'favorite'};
    final drafts = _Collection('report-drafts')..entries = {'A': 'draft'};
    final settings = _Collection('settings')..entries = {'A': 'settings'};
    final deadlines = _Collection('notified-deadlines', growOnly: true)
      ..entries = {'A': 'deadline'};
    var account = 'A';
    final engine = StarSyncEngine(
      activityStore: GakujoActivityStore(secureStorage: storage),
      secureStorage: storage,
      loginId: () => account,
      transportFactory: (_) => remote,
      collections: [favorites, settings, drafts, deadlines],
    );
    await engine.setUpWithDrive(config);
    await engine.runAccountChange(() async {
      account = 'B';
    });
    favorites.entries = {'B': 'favorite'};
    settings.entries = {'B': 'settings'};
    deadlines.entries = {'B': 'deadline'};
    drafts.entries = null;
    await engine.runAccountChange(() async {
      account = 'A';
    });
    await engine.resumeDiscardingLocal();
    expect(favorites.entries, {'A': 'favorite'});
    expect(settings.entries, {'A': 'settings'});
    expect(deadlines.entries, {'A': 'deadline'});
    var state = jsonDecode(storage.values[starSyncStateKey]!) as Map;
    expect(
      state['collectionStates']['report-drafts']['pendingDiscardLocal'],
      true,
    );
    drafts.entries = {'B': 'draft'};
    await engine.syncNow();
    expect(drafts.entries, {'A': 'draft'});
    state = jsonDecode(storage.values[starSyncStateKey]!) as Map;
    expect(
      state['collectionStates']['report-drafts']['records'].containsKey('B'),
      false,
    );
    engine.dispose();
  });

  test('discarding local stars removes another account details', () async {
    final remote = _Transport();
    final storage = _Storage();
    final activity = GakujoActivityStore(secureStorage: storage);
    var account = 'A';
    final engine = StarSyncEngine(
      activityStore: activity,
      secureStorage: storage,
      loginId: () => account,
      transportFactory: (_) => remote,
    );
    GakujoStarredMessage star(String title, String body) =>
        GakujoStarredMessage(
          keijitype: '1',
          genrecd: '2',
          seqNo: '3',
          title: title,
          body: body,
          starredAt: DateTime.utc(2026),
        );
    await engine.setUpWithDrive(config);
    await activity.upsertStarredMessage(star('A title', 'A body'));
    await engine.syncNow();
    await engine.runAccountChange(() async {
      account = 'B';
    });
    await activity.replaceStarredMessages([star('B title', 'B body')]);
    await engine.runAccountChange(() async {
      account = 'A';
    });
    await engine.syncNow();
    await engine.resumeDiscardingLocal();
    final restored = (await activity.loadStarredMessages()).single;
    expect(restored.title, 'A title');
    expect(restored.body, isEmpty);
    engine.dispose();
  });

  test('discard drops details even for the same id and title', () async {
    final remote = _Transport();
    final storage = _Storage();
    final activity = GakujoActivityStore(secureStorage: storage);
    var account = 'A';
    final engine = StarSyncEngine(
      activityStore: activity,
      secureStorage: storage,
      loginId: () => account,
      transportFactory: (_) => remote,
    );
    GakujoStarredMessage star(String id, String title, String body) =>
        GakujoStarredMessage(
          keijitype: '1',
          genrecd: '2',
          seqNo: id,
          title: title,
          body: body,
          sender: 'sender',
          genre: 'genre',
          period: 'period',
          postedAt: 'posted',
          starredAt: DateTime.utc(2026),
        );
    await engine.setUpWithDrive(config);
    await activity.replaceStarredMessages([
      star('1', 'same', 'original'),
      star('2', 'original', 'original'),
    ]);
    await engine.syncNow();
    await engine.runAccountChange(() async => account = 'B');
    await activity.replaceStarredMessages([
      star('1', 'same', 'cached'),
      star('2', 'different', 'other'),
    ]);
    await engine.runAccountChange(() async => account = 'A');
    await engine.resumeDiscardingLocal();
    final stars = {
      for (final item in await activity.loadStarredMessages()) item.seqNo: item,
    };
    expect(stars['1']!.body, isEmpty);
    expect(stars['1']!.sender, isEmpty);
    expect(stars['1']!.genre, isEmpty);
    expect(stars['1']!.period, isEmpty);
    expect(stars['1']!.postedAt, isEmpty);
    expect(stars['2']!.title, 'original');
    expect(stars['2']!.body, isEmpty);
    expect(stars['2']!.sender, isEmpty);
    expect(stars['2']!.genre, isEmpty);
    expect(stars['2']!.period, isEmpty);
    expect(stars['2']!.postedAt, isEmpty);
    engine.dispose();
  });

  for (final discard in [true, false]) {
    test('account return requires a choice (discard: $discard)', () async {
      final remote = _Transport();
      final storage = _Storage();
      final activity = GakujoActivityStore(secureStorage: storage);
      var account = 'A';
      StarSyncEngine make() => StarSyncEngine(
        activityStore: activity,
        secureStorage: storage,
        loginId: () => account,
        transportFactory: (_) => remote,
      );
      GakujoStarredMessage star(String id) => GakujoStarredMessage(
        keijitype: '1',
        genrecd: '2',
        seqNo: id,
        title: id,
        starredAt: DateTime.utc(2026),
      );
      var engine = make();
      await engine.setUpWithDrive(config);
      await activity.upsertStarredMessage(star('1'));
      await engine.syncNow();
      account = 'B';
      await engine.syncNow();
      expect(engine.status.value.status, StarSyncStatus.accountMismatch);
      expect(
        (jsonDecode(storage.values[starSyncStateKey]!)
            as Map)['localReviewRequired'],
        isTrue,
      );
      await activity.replaceStarredMessages([star('2')]);
      final puts = remote.puts;
      engine.dispose();
      engine = make();
      await engine.load();
      account = 'A';
      await engine.syncNow();
      expect(engine.status.value.status, StarSyncStatus.accountReturned);
      expect(remote.puts, puts);
      if (discard) {
        await engine.resumeDiscardingLocal();
      } else {
        await engine.resumeKeepingLocal();
      }
      final ids = (await activity.loadStarredMessages())
          .map((e) => e.seqNo)
          .toSet();
      expect(ids, discard ? {'1'} : {'2'});
      expect(remote.puts, discard ? puts : greaterThan(puts));
      final state = jsonDecode(storage.values[starSyncStateKey]!) as Map;
      expect(state['localReviewRequired'], isFalse);
      expect((state['records'] as Map).containsKey('1|2|2'), !discard);
      engine.dispose();
    });
  }

  test('old state without a bound account stops before transport', () async {
    final remote = _Transport();
    final storage = _Storage();
    var transports = 0;
    StarSyncEngine make() => StarSyncEngine(
      activityStore: GakujoActivityStore(secureStorage: storage),
      secureStorage: storage,
      loginId: () => 'student',
      transportFactory: (_) {
        transports++;
        return remote;
      },
    );
    await make().setUpWithDrive(config);
    final state =
        jsonDecode(storage.values[starSyncStateKey]!) as Map<String, dynamic>;
    state.remove('boundAccount');
    storage.values[starSyncStateKey] = jsonEncode(state);
    final engine = make();
    await engine.load();
    final calls = transports;
    await engine.syncNow();
    expect(engine.status.value.status, StarSyncStatus.accountMismatch);
    expect(transports, calls);
  });

  test('a document without an account is skipped', () async {
    final remote = _Transport();
    final storage = _Storage();
    final activity = GakujoActivityStore(secureStorage: storage);
    final engine = StarSyncEngine(
      activityStore: activity,
      secureStorage: storage,
      loginId: () => 'student',
      transportFactory: (_) => remote,
    );
    await engine.setUpWithDrive(config);
    final state =
        jsonDecode(storage.values[starSyncStateKey]!) as Map<String, dynamic>;
    final document = StarSyncDocument(
      deviceId: 'other',
      writtenAt: DateTime.utc(2026),
      clock: 0,
      records: {},
    );
    remote.files['stars/devices/other'] = await encryptStarSyncFile(
      dataKey: starSyncKeyFromBytes(base64Decode(state['dataKey'] as String)),
      keyId: state['keyId'] as String,
      deviceId: 'other',
      plaintext: document.toBytes(),
    );
    expect((await engine.syncNow()).skippedFiles, 1);
    expect(engine.status.value.status, StarSyncStatus.ok);
    expect(engine.status.value.lastError, '一部の端末のデータを読めませんでした（1台）');
    expect(await activity.loadStarredMessages(), isEmpty);
  });

  test('idle sync skips downloads and upload until keyring changes', () async {
    final remote = _Transport();
    final storage = _Storage();
    final engine = StarSyncEngine(
      loginId: () => 'student',
      activityStore: GakujoActivityStore(secureStorage: storage),
      secureStorage: storage,
      transportFactory: (_) => remote,
    );
    await engine.setUpWithDrive(config);
    final gets = Map<String, int>.from(remote.gets);
    final puts = remote.puts;
    await engine.syncNow();
    expect(remote.gets, gets);
    expect(remote.puts, puts);
    remote.files['stars/keyring.json'] = [
      ...remote.files['stars/keyring.json']!,
      32,
    ];
    await engine.syncNow();
    expect(remote.gets['stars/keyring.json'], gets['stars/keyring.json']! + 1);
  });

  test(
    'soft quota defers local changes until the rolling window frees up',
    () async {
      final remote = _Transport();
      final storage = _Storage();
      var now = DateTime(2026, 11, 1, 23, 59);
      final meter = StarSyncQuotaMeter(storage: storage, now: () => now);
      _TestTimer? timer;
      Duration? wait;
      final engine = StarSyncEngine(
        loginId: () => 'student',
        activityStore: GakujoActivityStore(secureStorage: storage),
        secureStorage: storage,
        transportFactory: (_) => remote,
        quotaMeter: meter,
        now: () => now,
        random: Random(1),
        timerFactory: (duration, callback) {
          wait = duration;
          return timer = _TestTimer(callback);
        },
      );
      await engine.setUpWithDrive(
        const StarSyncConfig(),
      );
      await meter.charge(starSyncGoogleSoftLimit - 50);
      final lists = remote.lists;
      await engine.syncNow(trigger: StarSyncTrigger.localChange);
      expect(remote.lists, lists);
      expect(engine.status.value.googleQuotaSoftLimited, isTrue);
      // The retry delay is computed asynchronously from the meter.
      await pumpEventQueue();
      // The usage charged in the 23:00 hour leaves the rolling 24-hour window
      // at 00:00 two days later, plus up to 30 minutes of spread.
      expect(wait!.inMinutes, inInclusiveRange(24 * 60, 24 * 60 + 31));
      expect(
        jsonDecode(storage.values[starSyncStateKey]!)['pendingLocalChange'],
        isTrue,
      );
      now = DateTime(2026, 11, 3, 0, 31);
      timer!.fire();
      await engine.syncNow(trigger: StarSyncTrigger.localChange);
      expect(remote.lists, greaterThan(lists));
      expect(engine.status.value.googleQuotaSoftLimited, isFalse);
      engine.dispose();
    },
  );

  for (final operation in ['read', 'write']) {
    test('quota $operation failure keeps local changes retrying', () async {
      final remote = _Transport();
      final storage = _Storage();
      final quotaStorage = _Storage();
      final timers = <_TestTimer>[];
      final waits = <Duration>[];
      final engine = StarSyncEngine(
        loginId: () => 'student',
        activityStore: GakujoActivityStore(secureStorage: storage),
        secureStorage: storage,
        transportFactory: (_) => remote,
        quotaMeter: StarSyncQuotaMeter(storage: quotaStorage),
        timerFactory: (duration, callback) {
          waits.add(duration);
          final timer = _TestTimer(callback);
          timers.add(timer);
          return timer;
        },
      );
      addTearDown(engine.dispose);
      await engine.setUpWithDrive(const StarSyncConfig());
      if (operation == 'read') {
        quotaStorage.failReadKey = starSyncGoogleQuotaKey;
      } else {
        quotaStorage.failWriteKey = starSyncGoogleQuotaKey;
      }
      final lists = remote.lists;

      await engine.syncNow(trigger: StarSyncTrigger.localChange);
      await pumpEventQueue();

      expect(remote.lists, lists);
      expect(
        jsonDecode(storage.values[starSyncStateKey]!)['pendingLocalChange'],
        isTrue,
      );
      expect(waits, [const Duration(minutes: 15)]);
      expect(timers.single.isActive, isTrue);

      timers.single.fire();
      await pumpEventQueue();

      expect(remote.lists, lists);
      expect(
        jsonDecode(storage.values[starSyncStateKey]!)['pendingLocalChange'],
        isTrue,
      );
      expect(waits, List.filled(2, const Duration(minutes: 15)));
      expect(timers.last.isActive, isTrue);

      quotaStorage.failReadKey = null;
      quotaStorage.failWriteKey = null;
      timers.last.fire();
      await pumpEventQueue(times: 100);

      expect(remote.lists, greaterThan(lists));
      expect(
        jsonDecode(storage.values[starSyncStateKey]!)['pendingLocalChange'],
        isFalse,
      );
    });

    test('quota $operation failure keeps automatic backups retrying', () async {
      final remote = _Transport();
      final storage = _Storage();
      final quotaStorage = _Storage();
      final timers = <_TestTimer>[];
      final waits = <Duration>[];
      final engine = StarSyncEngine(
        loginId: () => 'student',
        activityStore: GakujoActivityStore(secureStorage: storage),
        secureStorage: storage,
        transportFactory: (_) => remote,
        quotaMeter: StarSyncQuotaMeter(storage: quotaStorage),
        canSync: () => false,
        timerFactory: (duration, callback) {
          waits.add(duration);
          final timer = _TestTimer(callback);
          timers.add(timer);
          return timer;
        },
      );
      addTearDown(engine.dispose);
      await engine.setUpWithDrive(const StarSyncConfig());
      if (operation == 'read') {
        quotaStorage.failReadKey = starSyncGoogleQuotaKey;
      } else {
        quotaStorage.failWriteKey = starSyncGoogleQuotaKey;
      }
      final puts = remote.puts;
      var builds = 0;

      expect(
        await engine.uploadAutomaticBackupIfDue(() async {
          builds++;
          return [1, 2, 3];
        }),
        isFalse,
      );
      await pumpEventQueue();

      expect(builds, 0);
      expect(remote.puts, puts);
      expect(waits, [const Duration(minutes: 15)]);
      expect(timers.single.isActive, isTrue);

      timers.single.fire();
      await pumpEventQueue();

      expect(builds, 0);
      expect(remote.puts, puts);
      expect(waits, List.filled(2, const Duration(minutes: 15)));
      expect(timers.last.isActive, isTrue);

      quotaStorage.failReadKey = null;
      quotaStorage.failWriteKey = null;
      timers.last.fire();
      await pumpEventQueue(times: 100);

      expect(builds, 1);
      expect(await engine.listBackups(), hasLength(1));
      expect(engine.shouldUploadAutomaticBackup(DateTime.now()), isFalse);
    });

    test('quota $operation failure does not block manual sync', () async {
      final remote = _Transport();
      final storage = _Storage();
      final quotaStorage = _Storage();
      final timers = <_TestTimer>[];
      final engine = StarSyncEngine(
        loginId: () => 'student',
        activityStore: GakujoActivityStore(secureStorage: storage),
        secureStorage: storage,
        transportFactory: (_) => remote,
        quotaMeter: StarSyncQuotaMeter(storage: quotaStorage),
        timerFactory: (_, callback) {
          final timer = _TestTimer(callback);
          timers.add(timer);
          return timer;
        },
      );
      addTearDown(engine.dispose);
      await engine.setUpWithDrive(const StarSyncConfig());
      if (operation == 'read') {
        quotaStorage.failReadKey = starSyncGoogleQuotaKey;
      } else {
        quotaStorage.failWriteKey = starSyncGoogleQuotaKey;
      }
      final lists = remote.lists;

      await engine.syncNow(trigger: StarSyncTrigger.manual);
      await pumpEventQueue();

      expect(remote.lists, greaterThan(lists));
      expect(engine.status.value.status, StarSyncStatus.ok);
      expect(timers, isEmpty);
      expect(
        jsonDecode(storage.values[starSyncStateKey]!)['pendingLocalChange'],
        isFalse,
      );
    });
  }

  test('quota read and state save failures keep a retry timer armed', () async {
    final remote = _Transport();
    final storage = _Storage();
    final timers = <_TestTimer>[];
    final waits = <Duration>[];
    final engine = StarSyncEngine(
      loginId: () => 'student',
      activityStore: GakujoActivityStore(secureStorage: storage),
      secureStorage: storage,
      transportFactory: (_) => remote,
      timerFactory: (duration, callback) {
        waits.add(duration);
        final timer = _TestTimer(callback);
        timers.add(timer);
        return timer;
      },
    );
    addTearDown(engine.dispose);
    await engine.setUpWithDrive(const StarSyncConfig());
    storage.failReadKey = starSyncGoogleQuotaKey;
    storage.failWriteKey = starSyncStateKey;
    var stateSaveAttempts = 0;
    storage.onWrite = (key) {
      if (key == starSyncStateKey) stateSaveAttempts++;
    };
    var publications = 0;
    engine.status.addListener(() => publications++);
    final lists = remote.lists;

    expect(
      await engine.syncNow(trigger: StarSyncTrigger.localChange),
      isA<StarSyncResult>(),
    );
    await pumpEventQueue();

    expect(stateSaveAttempts, 1);
    expect(publications, 1);
    expect(remote.lists, lists);
    expect(waits, [const Duration(minutes: 15)]);
    expect(timers.single.isActive, isTrue);

    timers.single.fire();
    await pumpEventQueue();

    expect(stateSaveAttempts, 2);
    expect(publications, 2);
    expect(remote.lists, lists);
    expect(waits, List.filled(2, const Duration(minutes: 15)));
    expect(timers.last.isActive, isTrue);

    storage.failReadKey = null;
    storage.failWriteKey = null;
    timers.last.fire();
    await pumpEventQueue(times: 100);

    expect(remote.lists, greaterThan(lists));
    expect(
      jsonDecode(storage.values[starSyncStateKey]!)['pendingLocalChange'],
      isFalse,
    );
  });

  test('quota retry storage failure arms a fallback timer', () async {
    final remote = _Transport();
    final storage = _Storage();
    var now = DateTime.utc(2026, 1, 1, 12);
    final meter = StarSyncQuotaMeter(storage: storage, now: () => now);
    _TestTimer? timer;
    Duration? wait;
    final engine = StarSyncEngine(
      loginId: () => 'student',
      activityStore: GakujoActivityStore(secureStorage: storage),
      secureStorage: storage,
      transportFactory: (_) => remote,
      quotaMeter: meter,
      now: () => now,
      timerFactory: (duration, callback) {
        wait = duration;
        return timer = _TestTimer(callback);
      },
    );
    addTearDown(engine.dispose);
    await engine.setUpWithDrive(const StarSyncConfig());
    await meter.charge(starSyncGoogleSoftLimit - 50);
    await engine.syncNow(trigger: StarSyncTrigger.localChange);
    await pumpEventQueue();
    final previousTimer = timer!;
    storage.onWrite = (key) {
      if (key == starSyncStateKey) {
        storage.onWrite = null;
        storage.failWriteKeyOnce = starSyncGoogleQuotaKey;
      }
    };

    await engine.syncNow(trigger: StarSyncTrigger.localChange);
    await pumpEventQueue();

    expect(storage.failWriteKeyOnce, isNull);
    expect(previousTimer.isActive, isFalse);
    expect(timer, isNot(same(previousTimer)));
    expect(timer!.isActive, isTrue);
    expect(wait, const Duration(minutes: 15));
    expect(
      jsonDecode(storage.values[starSyncStateKey]!)['pendingLocalChange'],
      isTrue,
    );
    final lists = remote.lists;
    now = now.add(const Duration(hours: 25));
    timer!.fire();
    await pumpEventQueue(times: 100);
    expect(remote.lists, greaterThan(lists));
    expect(
      jsonDecode(storage.values[starSyncStateKey]!)['pendingLocalChange'],
      isFalse,
    );
  });

  for (final boundary in ['quota', 'build', 'keyring', 'directory', 'disposal']) {
    for (final disable in boundary == 'disposal' ? [true] : [false, true]) {
      test('automatic backup policy after $boundary wait: cancel=$disable', () async {
        final remote = _Transport();
        final storage = _Storage();
        final quotaStorage = _Storage();
        var allowed = true;
        final engine = StarSyncEngine(
          loginId: () => 'student',
          activityStore: GakujoActivityStore(secureStorage: storage),
          secureStorage: storage,
          transportFactory: (_) => remote,
          quotaMeter: StarSyncQuotaMeter(storage: quotaStorage),
          canSync: () => false,
          canUploadAutomaticBackup: () => allowed,
        );
        addTearDown(engine.dispose);
        await engine.setUpWithDrive(const StarSyncConfig());
        final entered = Completer<void>();
        final release = Completer<void>();
        Future<void> wait() async {
          entered.complete();
          await release.future;
        }
        if (boundary == 'quota') {
          quotaStorage.beforeWrite = (key) async {
            if (key == starSyncGoogleQuotaKey) {
              quotaStorage.beforeWrite = null;
              await wait();
            }
          };
        } else if (boundary == 'keyring') {
          remote.getStarted = entered;
          remote.getRelease = release;
        } else if (boundary == 'directory' || boundary == 'disposal') {
          remote.beforeEnsureDirectory = (path) async {
            if (path == 'backups') await wait();
          };
        }
        var builds = 0;
        final uploading = engine.uploadAutomaticBackupIfDue(() async {
          builds++;
          if (boundary == 'build') await wait();
          return [1, 2, 3];
        });
        await entered.future;
        if (boundary == 'disposal') {
          engine.dispose();
        } else {
          allowed = !disable;
        }
        release.complete();
        expect(await uploading, !disable);
        expect(remote.files.keys.where((path) => path.startsWith('backups/')),
            hasLength(disable ? 0 : 1));
        expect(builds, disable && boundary == 'quota' ? 0 : 1);
        final saved = jsonDecode(storage.values[starSyncStateKey]!) as Map;
        expect(saved['lastBackupUploadAt'], disable ? isNull : isNotNull);
        expect(saved['lastError'], isNull);
      });
    }
  }

  for (final policy in ['off', 'unchanged', 're-enabled']) {
    test('automatic backup retry respects current policy: $policy', () async {
      final remote = _Transport();
      final storage = _Storage();
      var now = DateTime.utc(2026, 1, 1, 12);
      var allowed = true;
      final meter = StarSyncQuotaMeter(storage: _Storage(), now: () => now);
      _TestTimer? timer;
      final engine = StarSyncEngine(
        loginId: () => 'student',
        activityStore: GakujoActivityStore(secureStorage: storage),
        secureStorage: storage,
        transportFactory: (_) => remote,
        quotaMeter: meter,
        canSync: () => false,
        canUploadAutomaticBackup: () => allowed,
        now: () => now,
        timerFactory: (duration, callback) => timer = _TestTimer(callback),
      );
      addTearDown(engine.dispose);
      await engine.setUpWithDrive(const StarSyncConfig());
      await meter.charge(starSyncGoogleSoftLimit - 50);
      var builds = 0;
      expect(await engine.uploadAutomaticBackupIfDue(() async {
        builds++;
        return [1, 2, 3];
      }), isFalse);
      await pumpEventQueue();
      expect(builds, 0);
      if (policy != 'unchanged') allowed = false;
      if (policy == 're-enabled') allowed = true;
      now = now.add(const Duration(hours: 25));
      timer!.fire();
      await pumpEventQueue(times: 100);
      expect(builds, policy == 'off' ? 0 : 1);
      expect(await engine.listBackups(), hasLength(policy == 'off' ? 0 : 1));
      expect(engine.status.value.lastError, isNull);
    });
  }

  test('queued automatic backup checks policy when its turn starts', () async {
    final storage = _Storage();
    final remote = _Transport();
    var allowed = true;
    final engine = StarSyncEngine(
      loginId: () => 'student',
      activityStore: GakujoActivityStore(secureStorage: storage),
      secureStorage: storage,
      transportFactory: (_) => remote,
      canUploadAutomaticBackup: () => allowed,
    );
    addTearDown(engine.dispose);
    await engine.setUpWithDrive(const StarSyncConfig());
    final entered = Completer<void>();
    final release = Completer<void>();
    final change = engine.runAccountChange(() async {
      entered.complete();
      await release.future;
    });
    await entered.future;
    var builds = 0;
    final uploading = engine.uploadAutomaticBackupIfDue(() async {
      builds++;
      return [1];
    });
    allowed = false;
    release.complete();
    await change;
    expect(await uploading, isFalse);
    expect(builds, 0);
    expect(await engine.listBackups(), isEmpty);
    await engine.uploadBackup([9]);
    expect(await engine.listBackups(), hasLength(1));
  });

  test('automatic backup already submitted completes after policy turns off', () async {
    final storage = _Storage();
    final remote = _Transport();
    var allowed = true;
    final engine = StarSyncEngine(
      loginId: () => 'student',
      activityStore: GakujoActivityStore(secureStorage: storage),
      secureStorage: storage,
      transportFactory: (_) => remote,
      canUploadAutomaticBackup: () => allowed,
    );
    addTearDown(engine.dispose);
    await engine.setUpWithDrive(const StarSyncConfig());
    final entered = Completer<void>();
    final release = Completer<void>();
    remote.afterPut = (path) async {
      if (path.startsWith('backups/')) {
        entered.complete();
        await release.future;
      }
    };
    final uploading = engine.uploadAutomaticBackupIfDue(() async => [1, 2, 3]);
    await entered.future;
    allowed = false;
    release.complete();
    expect(await uploading, isTrue);
    expect(await engine.listBackups(), hasLength(1));
    expect(jsonDecode(storage.values[starSyncStateKey]!)['lastBackupUploadAt'],
        isNotNull);
  });

  test('quota timer retries a blocked automatic backup', () async {
    final remote = _Transport();
    final storage = _Storage();
    var now = DateTime.utc(2026, 1, 1, 12);
    final meter = StarSyncQuotaMeter(
      storage: MemorySecureStorage(),
      now: () => now,
    );
    _TestTimer? timer;
    final engine = StarSyncEngine(
      loginId: () => 'student',
      activityStore: GakujoActivityStore(secureStorage: storage),
      secureStorage: storage,
      transportFactory: (_) => remote,
      quotaMeter: meter,
      now: () => now,
      timerFactory: (duration, callback) => timer = _TestTimer(callback),
    );
    await engine.setUpWithDrive(
      const StarSyncConfig(),
    );
    await meter.charge(starSyncGoogleSoftLimit - 50);
    var builds = 0;
    expect(
      await engine.uploadAutomaticBackupIfDue(() async {
        builds++;
        return [1, 2, 3];
      }),
      isFalse,
    );
    await pumpEventQueue();
    expect(builds, 0);
    now = now.add(const Duration(hours: 25));
    timer!.fire();
    await pumpEventQueue(times: 100);
    expect(builds, 1);
    expect(await engine.listBackups(), hasLength(1));
    engine.dispose();
  });

  test('resume is throttled, daily cap does not block manual sync', () async {
    final remote = _Transport();
    final storage = _Storage();
    var now = DateTime(2026, 11, 1, 12);
    final delays = <Duration>[];
    StarSyncEngine make() => StarSyncEngine(
      loginId: () => 'student',
      activityStore: GakujoActivityStore(secureStorage: storage),
      secureStorage: storage,
      transportFactory: (_) => remote,
      now: () => now,
      random: Random(4),
      delay: (duration) async => delays.add(duration),
    );
    var engine = make();
    await engine.setUpWithDrive(config);
    var lists = remote.lists;
    await engine.syncNow(trigger: StarSyncTrigger.resume);
    expect(remote.lists, lists);
    now = now.add(const Duration(minutes: 2));
    await engine.syncNow(trigger: StarSyncTrigger.resume);
    expect(remote.lists, lists + 2);
    expect(delays.single.inMilliseconds, inInclusiveRange(0, 90000));
    final saved =
        jsonDecode(storage.values[starSyncStateKey]!) as Map<String, dynamic>;
    saved['backgroundDate'] = '2026-11-1';
    saved['backgroundCount'] = 120;
    storage.values[starSyncStateKey] = jsonEncode(saved);
    engine = make();
    await engine.load();
    now = now.add(const Duration(minutes: 2));
    lists = remote.lists;
    await engine.syncNow(trigger: StarSyncTrigger.startup);
    expect(remote.lists, lists);
    await engine.syncNow(trigger: StarSyncTrigger.manual);
    expect(remote.lists, lists + 2);
  });

  test(
    'server cooldown doubles, preserves local work and resets on success',
    () async {
      final remote = _Transport();
      final storage = _Storage();
      var now = DateTime(2026, 11, 1, 12);
      final engine = StarSyncEngine(
        loginId: () => 'student',
        activityStore: GakujoActivityStore(secureStorage: storage),
        secureStorage: storage,
        transportFactory: (_) => remote,
        now: () => now,
        delay: (_) async {},
      );
      await engine.setUpWithDrive(config);
      remote.serverFailures = 2;
      await expectLater(
        engine.syncNow(),
        throwsA(isA<StarSyncTransportException>()),
      );
      expect(
        engine.status.value.cooldownUntil,
        now.add(const Duration(minutes: 1)),
      );
      await engine.syncNow(trigger: StarSyncTrigger.localChange);
      var saved =
          jsonDecode(storage.values[starSyncStateKey]!) as Map<String, dynamic>;
      expect(saved['pendingLocalChange'], isTrue);
      await expectLater(
        engine.syncNow(),
        throwsA(isA<StarSyncTransportException>()),
      );
      expect(
        engine.status.value.cooldownUntil,
        now.add(const Duration(minutes: 2)),
      );
      now = now.add(const Duration(minutes: 2));
      await engine.syncNow(trigger: StarSyncTrigger.resume);
      saved =
          jsonDecode(storage.values[starSyncStateKey]!) as Map<String, dynamic>;
      expect(saved['pendingLocalChange'], isFalse);
      expect(saved['serverFailures'], 0);
      expect(engine.status.value.cooldownUntil, isNull);
    },
  );

  for (final wake in [StarSyncTrigger.localChange, StarSyncTrigger.manual]) {
    test('${wake.name} wakes a delayed startup sync', () async {
      final remote = _Transport();
      final storage = _Storage();
      var now = DateTime(2026, 11, 1, 12);
      final waiting = Completer<void>();
      final entered = Completer<Duration>();
      final engine = StarSyncEngine(
        loginId: () => 'student',
        activityStore: GakujoActivityStore(secureStorage: storage),
        secureStorage: storage,
        transportFactory: (_) => remote,
        now: () => now,
        random: Random(3),
        delay: (duration) {
          entered.complete(duration);
          return waiting.future;
        },
      );
      await engine.setUpWithDrive(config);
      now = now.add(const Duration(minutes: 2));
      final startup = engine.syncNow(trigger: StarSyncTrigger.startup);
      expect((await entered.future).inMilliseconds, inInclusiveRange(0, 90000));
      final woken = engine.syncNow(trigger: wake);
      await Future.wait([startup, woken]);
      expect(engine.status.value.lastSyncAt, now.toUtc());
    });
  }

  test('two devices share stars and propagate deletion', () async {
    final (:a, :b, :activityA, :activityB, storageB: _) =
        _newStarSyncPair(_Transport());
    await a.setUpWithDrive(config);
    await activityA.upsertStarredMessage(
      GakujoStarredMessage(
        keijitype: '1',
        genrecd: '2',
        seqNo: '3',
        title: 'Title',
        starredAt: DateTime.utc(2026),
      ),
    );
    await a.syncNow();
    await b.setUpWithDrive(config);
    expect((await activityB.loadStarredMessages()).single.title, 'Title');
    await activityA.removeStarredMessage('1|2|3');
    await a.syncNow();
    await b.syncNow();
    expect(await activityB.loadStarredMessages(), isEmpty);
  });

  test('failed state save does not resurrect a remote deletion', () async {
    final (:a, :b, :activityA, :activityB, :storageB) =
        _newStarSyncPair(_Transport());
    final star = GakujoStarredMessage(
      keijitype: '1',
      genrecd: '2',
      seqNo: '3',
      title: 'A',
      starredAt: DateTime.utc(2026),
    );
    await a.setUpWithDrive(config);
    await b.setUpWithDrive(config);
    await activityA.upsertStarredMessage(star);
    await a.syncNow();
    final previousStars = storageB.values[_starredMessagesKey];
    final previousBaseline = _starBaseline(storageB);
    storageB.failStateAfterStarWrite = true;
    await expectLater(b.syncNow(), throwsStateError);
    _expectStarRollback(storageB, previousStars, previousBaseline);
    final state = jsonDecode(storageB.values[starSyncStateKey]!) as Map;
    expect((state['records'] as Map).containsKey(star.id), isFalse);
    await activityA.removeStarredMessage(star.id);
    await a.syncNow();
    await b.load();
    await b.syncNow();
    expect(await activityB.loadStarredMessages(), isEmpty);
    await a.syncNow();
    expect(await activityA.loadStarredMessages(), isEmpty);
    final saved = jsonDecode(storageB.values[starSyncStateKey]!) as Map;
    expect((saved['records'] as Map)[star.id]['starred'], isFalse);
  });

  test('edits after a failed state save survive and sync', () async {
    final (:a, :b, :activityA, :activityB, :storageB) =
        _newStarSyncPair(_Transport());
    await a.setUpWithDrive(config);
    await activityA.upsertStarredMessage(
      GakujoStarredMessage(
        keijitype: '1',
        genrecd: '2',
        seqNo: '3',
        title: 'A',
        starredAt: DateTime.utc(2026),
      ),
    );
    await a.syncNow();
    await b.setUpWithDrive(config);
    await activityA.upsertStarredMessage(
      GakujoStarredMessage(
        keijitype: '1',
        genrecd: '2',
        seqNo: '5',
        title: 'X',
        starredAt: DateTime.utc(2026, 1, 2),
      ),
    );
    await a.syncNow();
    final previousStars = storageB.values[_starredMessagesKey];
    final previousBaseline = _starBaseline(storageB);
    storageB.failStateAfterStarWrite = true;
    await expectLater(b.syncNow(), throwsStateError);
    _expectStarRollback(storageB, previousStars, previousBaseline);
    await activityB.removeStarredMessage('1|2|3');
    await activityB.upsertStarredMessage(
      GakujoStarredMessage(
        keijitype: '1',
        genrecd: '2',
        seqNo: '4',
        title: 'B',
        starredAt: DateTime.utc(2026, 1, 3),
      ),
    );
    await b.load();
    await b.syncNow();
    expect((await activityB.loadStarredMessages()).map((e) => e.title), [
      'B',
      'X',
    ]);
    await a.syncNow();
    expect((await activityA.loadStarredMessages()).map((e) => e.title), [
      'B',
      'X',
    ]);
  });

  test('a re-star after a failed state save is a new edit', () async {
    final (:a, :b, :activityA, :activityB, :storageB) =
        _newStarSyncPair(_Transport());
    final star = GakujoStarredMessage(
      keijitype: '1',
      genrecd: '2',
      seqNo: '3',
      title: 'A',
      starredAt: DateTime.utc(2026),
    );
    await a.setUpWithDrive(config);
    await b.setUpWithDrive(config);
    await activityA.upsertStarredMessage(star);
    await a.syncNow();
    final previousStars = storageB.values[_starredMessagesKey];
    final previousBaseline = _starBaseline(storageB);
    storageB.failStateAfterStarWrite = true;
    await expectLater(b.syncNow(), throwsStateError);
    _expectStarRollback(storageB, previousStars, previousBaseline);
    final state = jsonDecode(storageB.values[starSyncStateKey]!) as Map;
    expect((state['records'] as Map).containsKey(star.id), isFalse);
    await activityA.removeStarredMessage(star.id);
    await a.syncNow();
    final later = DateTime.utc(2026, 1, 2);
    await activityB.removeStarredMessage(star.id);
    await activityB.upsertStarredMessage(
      GakujoStarredMessage(
        keijitype: '1',
        genrecd: '2',
        seqNo: '3',
        title: 'Re-starred',
        starredAt: later,
      ),
    );
    await b.load();
    await b.syncNow();
    await a.syncNow();
    final restored = (await activityA.loadStarredMessages()).single;
    expect(restored.starredAt, later);
    expect(restored.id, star.id);
  });

  group('remote re-star after an imported deletion', () {
    for (final failBaseline in [false, true]) {
      for (final restart in [false, true]) {
        final recovery = restart ? 'after restart' : 'on retry';
        final baseline = failBaseline ? 'failed' : 'successful';
        test('survives $recovery with a $baseline baseline save', () async {
          final remote = _Transport();
          final (
            :a,
            b: initialB,
            :activityA,
            activityB: initialActivityB,
            :storageB,
          ) = _newStarSyncPair(remote);
          var b = initialB;
          var activityB = initialActivityB;
          addTearDown(a.dispose);
          addTearDown(() => b.dispose());
          await a.setUpWithDrive(config);
          await b.setUpWithDrive(config);

          final original = GakujoStarredMessage(
            keijitype: '1',
            genrecd: '2',
            seqNo: '3',
            title: 'Original',
            starredAt: DateTime.utc(2026, 11, 18),
          );
          await activityA.upsertStarredMessage(original);
          await a.syncNow();
          await b.syncNow();
          expect(
            (await activityB.loadStarredMessages()).single.id,
            original.id,
          );

          await activityA.removeStarredMessage(original.id);
          await a.syncNow();
          if (failBaseline) {
            final previousStars = storageB.values[_starredMessagesKey];
            final previousBaseline = _starBaseline(storageB);
            storageB.failStateAfterStarWrite = true;
            await expectLater(b.syncNow(), throwsStateError);
            expect(storageB.failStateAfterStarWrite, isFalse);
            expect(storageB.failWriteKeyOnce, isNull);
            _expectStarRollback(storageB, previousStars, previousBaseline);
          } else {
            await b.syncNow();
            expect(await activityB.loadStarredMessages(), isEmpty);
          }

          final starredAt = DateTime.utc(2026, 11, 18, 0, 1);
          final reStarred = GakujoStarredMessage(
            keijitype: original.keijitype,
            genrecd: original.genrecd,
            seqNo: original.seqNo,
            title: 'Remote re-star',
            starredAt: starredAt,
          );
          await activityA.upsertStarredMessage(reStarred);
          await a.syncNow();
          expect(
            (await activityA.loadStarredMessages()).single.starredAt,
            starredAt,
          );

          if (restart) {
            b.dispose();
            activityB = GakujoActivityStore(secureStorage: storageB);
            b = _newStarSyncEngine(remote, storageB, activityB);
            await b.load();
          }
          await b.syncNow();
          await a.syncNow();

          final sourceStars = await activityA.loadStarredMessages();
          final receiverStars = await activityB.loadStarredMessages();
          expect(
            {
              'source': sourceStars.map((star) => (star.id, star.starredAt)),
              'receiver': receiverStars.map(
                (star) => (star.id, star.starredAt),
              ),
            },
            {
              'source': [(original.id, starredAt)],
              'receiver': [(original.id, starredAt)],
            },
          );
        });
      }
    }
  });

  group('core star pair commit', () {
    for (final phase in _StarCommitWrite.values) {
      for (final afterMutation in [false, true]) {
        final timing = afterMutation ? 'after' : 'before';
        test('${phase.name} write failure $timing mutation', () async {
          final (:source, :receiver) = await _starDeletionPair();
          final storage = receiver.storage;
          final previousStars = storage.values[_starredMessagesKey];
          final previousBaseline = _starBaseline(storage);
          final uploaded = List<int>.of(
            receiver.remote.files[receiver.devicePath]!,
          );
          var starWrites = 0;
          var failed = false;
          storage.onWriteValue = (key, value) {
            if (key == _starredMessagesKey) starWrites++;
            final stateWrite = key == starSyncStateKey;
            final marked =
                stateWrite && jsonDecode(value!)['pendingStarCommit'] == true;
            final reached = switch (phase) {
              _StarCommitWrite.marker => marked && starWrites == 0,
              _StarCommitWrite.stars => key == _starredMessagesKey,
              _StarCommitWrite.baseline => marked && starWrites == 1,
              _StarCommitWrite.completion =>
                stateWrite && !marked && starWrites == 1,
            };
            if (!failed && reached) {
              failed = true;
              _failNextWrite(storage, key, afterMutation: afterMutation);
            }
          };

          await expectLater(receiver.engine.syncNow(), throwsStateError);
          storage.onWriteValue = null;
          expect(failed, isTrue);
          expect(receiver.remote.files[receiver.devicePath], uploaded);
          if (phase == _StarCommitWrite.completion) {
            expect(starWrites, 1);
            expect(await receiver.activity.loadStarredMessages(), isEmpty);
            expect(receiver.state['records'], source.state['records']);
            expect(receiver.state['clock'], source.state['clock']);
            expect(
              receiver.state['pendingStarCommit'],
              afterMutation ? isNull : isTrue,
            );
            expect(receiver.engine.status.value.status, StarSyncStatus.error);
            await receiver.engine.syncNow();
            expect(receiver.remote.files[receiver.devicePath], uploaded);
          } else {
            if (phase == _StarCommitWrite.marker) expect(starWrites, 0);
            _expectStarRollback(storage, previousStars, previousBaseline);
          }

          final reStar = _syncStar('3', 1);
          await source.starAndSync(reStar);
          final retry = afterMutation || phase == _StarCommitWrite.completion
              ? await receiver.restart()
              : receiver;
          await retry.engine.syncNow();
          await source.engine.syncNow();
          final sourceStar =
              (await source.activity.loadStarredMessages()).single;
          expect(sourceStar.id, reStar.id);
          expect(sourceStar.starredAt, reStar.starredAt);
          final receiverStars = await retry.activity.loadStarredMessages();
          if (phase == _StarCommitWrite.completion && !afterMutation) {
            expect(receiverStars, isEmpty);
            expect(retry.engine.status.value.lastError, contains('設定し直して'));
            expect(retry.remote.files[retry.devicePath], uploaded);
          } else {
            expect(receiverStars.single.id, reStar.id);
            expect(receiverStars.single.starredAt, reStar.starredAt);
          }
        });
      }
    }

    for (final failedRollbackKey in [starSyncStateKey, _starredMessagesKey]) {
      final store = failedRollbackKey == starSyncStateKey
          ? 'baseline'
          : 'stars';
      for (final afterMutation in [false, true]) {
        final timing = afterMutation ? 'after' : 'before';
        test(
          '$store rollback outage after baseline failure $timing mutation',
          () async {
            final (:source, :receiver) = await _starDeletionPair();
            final storage = receiver.storage;
            final stateBefore = _starBaseline(storage);
            final rawBefore = storage.values[_starredMessagesKey];
            var starWrites = 0;
            var stateWritesAfterApply = 0;
            storage.onWriteValue = (key, value) {
              if (key == _starredMessagesKey &&
                  ++starWrites > 1 &&
                  key == failedRollbackKey) {
                storage.failWriteKey = key;
              }
              if (key != starSyncStateKey || starWrites == 0) return;
              if (++stateWritesAfterApply == 1) {
                expect(jsonDecode(value!)['pendingStarCommit'], isTrue);
                _failNextWrite(storage, key, afterMutation: afterMutation);
              } else if (key == failedRollbackKey) {
                storage.failWriteKey = key;
              }
            };
            final uploaded = List<int>.of(
              receiver.remote.files[receiver.devicePath]!,
            );

            await expectLater(
              receiver.engine.syncNow(),
              throwsA(isA<BackupRollbackException>()),
            );
            expect(storage.failWriteKey, failedRollbackKey);
            expect(receiver.state['pendingStarCommit'], isTrue);
            expect(receiver.engine.status.value.status, StarSyncStatus.error);
            if (failedRollbackKey == _starredMessagesKey) {
              expect(await receiver.activity.loadStarredMessages(), isEmpty);
              expect(_starBaseline(storage), stateBefore);
            } else {
              expect(storage.values[_starredMessagesKey], rawBefore);
              expect(
                receiver.state['records'][_syncStar('3', 0).id]['starred'],
                !afterMutation,
              );
            }

            storage.onWriteValue = null;
            final restarted = await receiver.restart();
            expect(restarted.engine.status.value.status, StarSyncStatus.error);
            expect(restarted.engine.status.value.lastError, contains('設定し直して'));
            final reStar = _syncStar('3', 1);
            await source.starAndSync(reStar);
            await restarted.engine.syncNow(trigger: StarSyncTrigger.startup);
            storage.failWriteKey = null;
            await restarted.engine.syncNow();
            await source.engine.syncNow();
            expect(restarted.remote.files[restarted.devicePath], uploaded);
            expect(restarted.state['pendingStarCommit'], isTrue);
            expect(
              (await source.activity.loadStarredMessages()).single.starredAt,
              reStar.starredAt,
            );
          },
        );
      }
    }

    test('failed marker cleanup quarantines the rolled back pair', () async {
      final (:source, :receiver) = await _starDeletionPair();
      final storage = receiver.storage;
      final rawBefore = storage.values[_starredMessagesKey];
      final baselineBefore = _starBaseline(storage);
      storage.failStateAfterStarWrite = true;
      var stateWritesAfterApply = 0;
      storage.onWriteValue = (key, value) {
        if (key == starSyncStateKey && !storage.failStateAfterStarWrite) {
          if (++stateWritesAfterApply == 3) {
            expect(jsonDecode(value!)['pendingStarCommit'], isNull);
            storage.failWriteKeyOnce = key;
          }
        }
      };

      await expectLater(receiver.engine.syncNow(), throwsStateError);
      storage.onWriteValue = null;
      expect(stateWritesAfterApply, 3);
      expect(storage.values[_starredMessagesKey], rawBefore);
      expect(_starBaseline(storage), baselineBefore);
      expect(receiver.state['pendingStarCommit'], isTrue);
      final restarted = await receiver.restart();
      final previousUpload = List<int>.of(
        receiver.remote.files[receiver.devicePath]!,
      );
      await source.starAndSync(_syncStar('3', 1));
      await restarted.engine.syncNow();
      expect(restarted.remote.files[restarted.devicePath], previousUpload);
      expect(restarted.engine.status.value.status, StarSyncStatus.error);
    });

    test('queued unstar remains a genuine deletion after rollback', () async {
      final (:source, :receiver) = await _starDeletionPair();
      final storage = receiver.storage;
      final started = Completer<void>();
      final release = Completer<void>();
      addTearDown(() {
        if (!release.isCompleted) release.complete();
      });
      storage.failStateAfterStarWrite = true;
      storage.beforeWrite = (key) async {
        if (key == starSyncStateKey && storage.failWriteKeyOnce == key) {
          storage.beforeWrite = null;
          started.complete();
          await release.future;
        }
      };

      final syncing = expectLater(receiver.engine.syncNow(), throwsStateError);
      await started.future.timeout(const Duration(seconds: 5));
      expect(storage.values[_starredMessagesKey], '[]');
      var edited = false;
      final id = _syncStar('3', 0).id;
      final edit = receiver.activity.removeStarredMessage(id).then((_) {
        edited = true;
      });
      await Future<void>.delayed(Duration.zero);
      expect(edited, isFalse);
      release.complete();
      await syncing;
      await edit;
      expect(receiver.state['records'][id]['starred'], isTrue);
      expect(await receiver.activity.loadStarredMessages(), isEmpty);

      await source.starAndSync(_syncStar('3', 1));
      final restarted = await receiver.restart();
      await restarted.engine.syncNow();
      await source.engine.syncNow();
      expect(await restarted.activity.loadStarredMessages(), isEmpty);
      expect(await source.activity.loadStarredMessages(), isEmpty);
      expect(restarted.state['records'][id]['starred'], isFalse);
    });

    for (final changeGeneration in [false, true]) {
      final change = changeGeneration ? 'same-account generation' : 'account';
      test(
        '$change change during baseline write rolls back before upload',
        () async {
          var login = 'student';
          final (:source, :receiver) = await _starDeletionPair(
            receiverLogin: () => login,
          );
          final storage = receiver.storage;
          final rawBefore = storage.values[_starredMessagesKey];
          final baselineBefore = _starBaseline(storage);
          final uploaded = List<int>.of(
            source.remote.files[receiver.devicePath]!,
          );
          final generation = receiver.engine.accountGeneration;
          var changed = false;
          storage.beforeWrite = (key) async {
            if (key != starSyncStateKey ||
                storage.values[_starredMessagesKey] != '[]') {
              return;
            }
            storage.beforeWrite = null;
            expect(receiver.state['pendingStarCommit'], isTrue);
            changed = true;
            if (changeGeneration) {
              await receiver.engine.runAccountChange(() async {});
            } else {
              login = 'other-student';
            }
          };

          if (changeGeneration) {
            await receiver.engine.runBoundToAccount(
              expectedAccount: receiver.engine.requireAccount(),
              expectedGeneration: generation,
              action: receiver.engine.syncNow,
            );
            expect(receiver.engine.accountGeneration, generation + 1);
          } else {
            await receiver.engine.syncNow();
            expect(
              receiver.engine.status.value.status,
              StarSyncStatus.accountMismatch,
            );
            expect(receiver.state['localReviewRequired'], isTrue);
          }
          expect(changed, isTrue);
          _expectStarRollback(storage, rawBefore, baselineBefore);
          expect(source.remote.files[receiver.devicePath], uploaded);
        },
      );
    }

    test('a refresh error leaves the committed pair syncable', () async {
      var throwOnRefresh = false;
      var refreshes = 0;
      final (:source, :receiver) = await _starDeletionPair(
        onChanged: () {
          if (throwOnRefresh) {
            refreshes++;
            throw StateError('refresh failed');
          }
        },
      );
      throwOnRefresh = true;

      expect((await receiver.engine.syncNow()).localChanged, isTrue);
      expect(refreshes, 1);
      expect(receiver.state['pendingStarCommit'], isNull);
      expect(receiver.state['records'], source.state['records']);
      expect(await receiver.activity.loadStarredMessages(), isEmpty);
      expect(receiver.engine.status.value.status, StarSyncStatus.ok);
      final reStar = _syncStar('3', 1);
      await source.starAndSync(reStar);
      await receiver.engine.syncNow();
      expect(
        (await receiver.activity.loadStarredMessages()).single.starredAt,
        reStar.starredAt,
      );
    });

    for (final clear in [false, true]) {
      final choice = clear ? 'clear' : 'include';
      test(
        'quarantine survives account and restore actions until setup with $choice',
        () async {
          String? login = 'student';
          final collection = _Collection('extras')..entries = {'item': 'value'};
          final (:source, :receiver) = await _starDeletionPair(
            receiverLogin: () => login,
            receiverCollections: [collection],
          );
          final storage = receiver.storage;
          final deviceId = receiver.state['deviceId'];
          final collectionState = receiver.state['collectionStates'];
          const localKey = 'unrelated-local-key';
          storage.values[localKey] = 'original bytes';
          expect(receiver.activity.starredMessagesStorage.keys, [
            _starredMessagesKey,
          ]);
          var starWrites = 0;
          storage.failStateAfterStarWrite = true;
          storage.onWrite = (key) {
            if (key == _starredMessagesKey && ++starWrites == 2) {
              storage.failWriteKey = key;
            }
          };
          await expectLater(
            receiver.engine.syncNow(),
            throwsA(isA<BackupRollbackException>()),
          );
          storage.onWrite = null;
          storage.failWriteKey = null;

          final local = _syncStar('4', 2);
          await receiver.activity.upsertStarredMessage(local);
          final rawLocal = storage.values[_starredMessagesKey];
          // Simulate a previously saved clear request so restart exercises both guards.
          final clearRequest = {local.id: local.starredAt.toIso8601String()};
          storage.values[starSyncStateKey] = jsonEncode(
            receiver.state..['pendingLocalClear'] = clearRequest,
          );
          final restarted = await receiver.restart();
          expect(storage.values[_starredMessagesKey], rawLocal);
          expect(restarted.engine.status.value.enabled, isTrue);
          expect(restarted.engine.status.value.status, StarSyncStatus.error);
          expect(
            restarted.engine.status.value.lastError,
            contains('同期を無効にしてから設定し直して'),
          );
          expect(restarted.state['pendingLocalClear'], clearRequest);

          final remote = source.remote;
          final priorUploads = remote.puts;
          final priorDeletes = remote.deletes;
          final priorLists = remote.lists;
          await restarted.engine.runAccountChange(() async => login = null);
          await restarted.engine.runAccountChange(
            () async => login = 'student',
          );
          await expectLater(
            restarted.engine.resumeKeepingLocal(),
            throwsStateError,
          );
          await expectLater(
            restarted.engine.resumeDiscardingLocal(),
            throwsStateError,
          );
          await expectLater(
            restarted.engine.resetRemoteWithDrive(),
            throwsStateError,
          );
          await expectLater(
            restarted.engine.setUpWithDrive(config),
            throwsStateError,
          );
          await restarted.engine.withBulkReplace(
            () => restarted.activity.replaceStarredMessages([local]),
            collections: const {},
            starIdsAfterRestore: {local.id},
          );
          for (final trigger in StarSyncTrigger.values) {
            await restarted.engine.syncNow(trigger: trigger);
          }
          expect(remote.puts, priorUploads);
          expect(remote.deletes, priorDeletes);
          expect(remote.lists, priorLists);
          expect(restarted.state['pendingStarCommit'], isTrue);
          expect(restarted.state['pendingLocalClear'], clearRequest);
          expect(restarted.state['pendingBulkReplaceStarIds'], [local.id]);
          expect(restarted.state['collectionStates'], collectionState);
          expect(storage.values[localKey], 'original bytes');
          expect(storage.values[_starredMessagesKey], rawLocal);

          await restarted.engine.disable();
          expect(storage.values[starSyncConfigKey], isNull);
          expect(storage.values[starSyncStateKey], isNull);
          expect(storage.values[_starredMessagesKey], rawLocal);
          final clearLocal = clear
              ? await restarted.engine.snapshotLocalStars()
              : <String, String>{};
          expect(
            await restarted.engine.setUpWithDrive(
              config,
              clearLocalStars: clearLocal,
            ),
            StarSyncDriveSetup.created,
          );
          expect(restarted.state['deviceId'], isNot(deviceId));
          expect(restarted.state['pendingStarCommit'], isNull);
          expect(restarted.engine.status.value.status, StarSyncStatus.ok);
          final localStars = await restarted.activity.loadStarredMessages();
          expect(
            localStars.map((star) => star.id),
            clear ? isEmpty : [local.id],
          );
          await source.engine.syncNow();
          expect(
            (await source.activity.loadStarredMessages()).map(
              (star) => star.id,
            ),
            clear ? isEmpty : [local.id],
          );
        },
      );
    }

    test(
      'quarantine keeps the existing backup and permits manual backup',
      () async {
        var now = DateTime.utc(2026, 11, 18);
        final device = _StarSyncDevice(_Transport(), now: () => now);
        await device.engine.setUpWithDrive(config);
        await device.engine.uploadBackup([1]);
        final deviceId = device.state['deviceId'] as String;
        final path = 'backups/$deviceId';
        final restoreBytes = List<int>.of(device.remote.files[path]!);
        now = now.add(const Duration(hours: 25));
        expect(device.engine.shouldUploadAutomaticBackup(now), isTrue);
        device.storage.values[starSyncStateKey] = jsonEncode(
          device.state..['pendingStarCommit'] = true,
        );
        final restarted = await device.restart();
        final uploadsBefore = restarted.remote.puts;
        var builds = 0;

        expect(restarted.engine.shouldUploadAutomaticBackup(now), isFalse);
        expect(
          await restarted.engine.uploadAutomaticBackupIfDue(() async {
            builds++;
            return [2];
          }),
          isFalse,
        );
        await expectLater(
          restarted.engine.uploadBackup([3], automatic: true),
          throwsA(isA<Exception>()),
        );
        expect(builds, 0);
        expect(restarted.remote.puts, uploadsBefore);
        expect(restarted.remote.files[path], restoreBytes);
        expect(
          (await restarted.engine.listBackups()).single.deviceId,
          deviceId,
        );
        expect(await restarted.engine.downloadBackup(deviceId), [1]);
        await restarted.engine.uploadBackup([4]);
        expect(await restarted.engine.downloadBackup(deviceId), [4]);
        expect(restarted.state['pendingStarCommit'], isTrue);
      },
    );

    test('automatic backup rechecks quarantine after building', () async {
      final remote = _Transport();
      final device = _StarSyncDevice(remote);
      await device.engine.setUpWithDrive(config);
      final uploadedBefore = remote.puts;
      var started = false;
      expect(
        await device.engine.uploadAutomaticBackupIfDue(() async {
          started = true;
          device.storage.values[starSyncStateKey] = jsonEncode(
            device.state..['pendingStarCommit'] = true,
          );
          await device.engine.load();
          return [1];
        }),
        isFalse,
      );
      expect(started, isTrue);
      expect(remote.puts, uploadedBefore);
      expect(await device.engine.listBackups(), isEmpty);
    });

    test(
      'deferred automatic backup respects quarantine after quota clears',
      () async {
        final remote = _Transport();
        final storage = _Storage();
        var now = DateTime.utc(2026, 11, 18);
        final meter = StarSyncQuotaMeter(
          storage: MemorySecureStorage(),
          now: () => now,
        );
        _TestTimer? timer;
        final engine = StarSyncEngine(
          loginId: () => 'student',
          activityStore: GakujoActivityStore(secureStorage: storage),
          secureStorage: storage,
          transportFactory: (_) => remote,
          now: () => now,
          quotaMeter: meter,
          timerFactory: (_, callback) => timer = _TestTimer(callback),
        );
        addTearDown(engine.dispose);
        await engine.setUpWithDrive(config);
        await engine.uploadBackup([1]);
        final path = 'backups/${_readSyncState(storage)['deviceId']}';
        final restoreBytes = List<int>.of(remote.files[path]!);
        final uploadedBefore = remote.puts;
        now = now.add(const Duration(hours: 25));
        await meter.charge(starSyncGoogleSoftLimit - 50);
        var builds = 0;
        expect(
          await engine.uploadAutomaticBackupIfDue(() async {
            builds++;
            return [2];
          }),
          isFalse,
        );
        await pumpEventQueue();
        expect(timer, isNotNull);
        storage.values[starSyncStateKey] = jsonEncode(
          _readSyncState(storage)..['pendingStarCommit'] = true,
        );
        await engine.load();
        now = now.add(const Duration(hours: 25));
        timer!.fire();
        await pumpEventQueue();

        expect(builds, 0);
        expect(remote.puts, uploadedBefore);
        expect(remote.files[path], restoreBytes);
      },
    );
  });

  test('legacy sync status loads and is saved under the new name', () {
    for (final status in ['needsPairingCode', 'needsPassphrase']) {
      final state = StarSyncState(deviceId: 'd', dataKey: 'key', keyId: 'id');
      final json = state.toJson()..['status'] = status;
      final loaded = StarSyncState.fromJson(json);
      expect(loaded.status, StarSyncStatus.needsLegacyReset);
      expect(loaded.toJson()['status'], 'needsLegacyReset');
    }
  });

  test('legacy pendingApply is ignored when loading state', () {
    final state = StarSyncState(deviceId: 'd', dataKey: 'key', keyId: 'id');
    final json = state.toJson()..['pendingApply'] = true;
    final loaded = StarSyncState.fromJson(json);
    expect(loaded.toJson().containsKey('pendingApply'), isFalse);
  });

  test('local change callback runs once even when upload fails', () async {
    final remote = _Transport();
    final storageA = _Storage();
    final storageB = _Storage();
    final activityA = GakujoActivityStore(secureStorage: storageA);
    final activityB = GakujoActivityStore(secureStorage: storageB);
    var callbacks = 0;
    final a = StarSyncEngine(
      loginId: () => 'student',
      activityStore: activityA,
      secureStorage: storageA,
      transportFactory: (_) => remote,
    );
    final b = StarSyncEngine(
      loginId: () => 'student',
      activityStore: activityB,
      secureStorage: storageB,
      transportFactory: (_) => remote,
      onLocalStarsChanged: () => callbacks++,
    );
    await a.setUpWithDrive(config);
    await b.setUpWithDrive(config);
    await activityA.upsertStarredMessage(
      GakujoStarredMessage(
        keijitype: '1',
        genrecd: '2',
        seqNo: '3',
        title: 'Title',
        starredAt: DateTime.utc(2026),
      ),
    );
    await a.syncNow();
    remote.failDevicePutOnce = true;
    await expectLater(b.syncNow(), throwsStateError);
    expect((await activityB.loadStarredMessages()).single.title, 'Title');
    expect(callbacks, 1);
  });

  test('retired stored configurations are deleted without touching stars', () async {
    for (final backend in ['webDav', 's3']) {
      final storage = _Storage();
      final activity = GakujoActivityStore(secureStorage: storage);
      await activity.upsertStarredMessage(GakujoStarredMessage(
        keijitype: '1', genrecd: '2', seqNo: '3', title: 'kept',
        starredAt: DateTime.utc(2026),
      ));
      final stars = storage.values['more_better_gakujo_starred_messages'];
      storage.values[starSyncConfigKey] = jsonEncode({
        'backend': backend, backend: {'password': 'sensitive'},
      });
      storage.values[starSyncStateKey] = '{"dataKey":"sensitive"}';
      final engine = StarSyncEngine(activityStore: activity, secureStorage: storage);
      await engine.load();
      expect(engine.status.value.status, StarSyncStatus.disabled);
      expect(engine.config, isNull);
      expect(storage.values.containsKey(starSyncConfigKey), isFalse);
      expect(storage.values.containsKey(starSyncStateKey), isFalse);
      expect(storage.values['more_better_gakujo_starred_messages'], stars);
      expect((await activity.loadStarredMessages()).single.title, 'kept');
      engine.dispose();
    }
  });

  test('retired configuration deletion failure keeps sync disabled', () async {
    for (final failedKey in [starSyncConfigKey, starSyncStateKey]) {
      final storage = _Storage();
      storage.values[starSyncConfigKey] = '{"backend":"s3"}';
      storage.values[starSyncStateKey] = '{"dataKey":"sensitive"}';
      storage.failDeleteKey = failedKey;
      final engine = StarSyncEngine(
        activityStore: GakujoActivityStore(secureStorage: storage),
        secureStorage: storage,
      );
      await engine.load();
      expect(engine.status.value.status, StarSyncStatus.disabled);
      expect(engine.config, isNull);
      expect(storage.values.containsKey(
        failedKey == starSyncConfigKey ? starSyncStateKey : starSyncConfigKey,
      ), isFalse);
      engine.dispose();
    }
  });

  test('corrupt stored state is removed and reported', () async {
    final storage = _Storage();
    storage.values[starSyncConfigKey] = jsonEncode(config.toJson());
    storage.values[starSyncStateKey] = '{broken';
    final engine = StarSyncEngine(
      loginId: () => 'student',
      activityStore: GakujoActivityStore(secureStorage: storage),
      secureStorage: storage,
      transportFactory: (_) => _Transport(),
    );
    await engine.load();
    // The Google quota record lives in its own key and is kept on purpose.
    expect(storage.values.containsKey(starSyncConfigKey), isFalse);
    expect(storage.values.containsKey(starSyncStateKey), isFalse);
    expect(engine.status.value.enabled, isFalse);
    expect(engine.status.value.lastError, '同期設定を読み込めませんでした');
  });

  test('unchanged documents are cached and are not uploaded again', () async {
    final remote = _Transport();
    final first = _Storage();
    final second = _Storage();
    StarSyncEngine make(_Storage storage) => StarSyncEngine(
      loginId: () => 'student',
      activityStore: GakujoActivityStore(secureStorage: storage),
      secureStorage: storage,
      transportFactory: (_) => remote,
    );
    final a = make(first);
    final b = make(second);
    await a.setUpWithDrive(config);
    await b.setUpWithDrive(config);
    final deviceA =
        (jsonDecode(first.values[starSyncStateKey]!) as Map)['deviceId'];
    final path = 'stars/devices/$deviceA';
    final gets = remote.gets[path];
    final puts = remote.puts;
    await b.syncNow();
    expect(remote.gets[path], gets);
    expect(remote.puts, puts);
  });

  test(
    'disable deletes the local state without propagating an empty list',
    () async {
      final remote = _Transport();
      final first = _Storage();
      final second = _Storage();
      final activity = GakujoActivityStore(secureStorage: first);
      final a = StarSyncEngine(
        loginId: () => 'student',
        activityStore: activity,
        secureStorage: first,
        transportFactory: (_) => remote,
      );
      final b = StarSyncEngine(
        loginId: () => 'student',
        activityStore: GakujoActivityStore(secureStorage: second),
        secureStorage: second,
        transportFactory: (_) => remote,
      );
      await a.setUpWithDrive(config);
      await activity.upsertStarredMessage(
        GakujoStarredMessage(
          keijitype: '1',
          genrecd: '2',
          seqNo: '3',
          title: 'Title',
          starredAt: DateTime.utc(2026),
        ),
      );
      await a.syncNow();
      await b.setUpWithDrive(config);
      await a.disable();
      await activity.replaceStarredMessages(const []);
      await b.syncNow();
      expect(
        (await GakujoActivityStore(
          secureStorage: second,
        ).loadStarredMessages()).single.title,
        'Title',
      );
      expect(first.values.containsKey(starSyncConfigKey), isFalse);
      expect(first.values.containsKey(starSyncStateKey), isFalse);
    },
  );

  test('reset lets the other device automatically adopt the new key', () async {
    final remote = _Transport();
    StarSyncEngine make() {
      final storage = _Storage();
      return StarSyncEngine(
        loginId: () => 'student',
        activityStore: GakujoActivityStore(secureStorage: storage),
        secureStorage: storage,
        transportFactory: (_) => remote,
      );
    }

    final a = make();
    final b = make();
    await a.setUpWithDrive(config);
    await b.setUpWithDrive(config);
    final otherFiles = remote.files.keys
        .where((path) => path.startsWith('stars/devices/'))
        .toSet();
    await a.resetRemoteWithDrive();
    // B's file is erased; only A's own file is uploaded again under the new key.
    expect(otherFiles.where(remote.files.containsKey), hasLength(1));
    await b.syncNow();
    expect(b.status.value.status, StarSyncStatus.ok);
  });

  for (final resetMode in ['drive', 'setupDrive']) {
    test(
      'reset $resetMode sweeps only retired key files for seven days',
      () async {
        final remote = _Transport();
        final storage = _Storage();
        var now = DateTime.utc(2026);
        final engine = StarSyncEngine(
          loginId: () => 'student',
          activityStore: GakujoActivityStore(secureStorage: storage),
          secureStorage: storage,
          transportFactory: (_) => remote,
          now: () => now,
        );
        await engine.setUpWithDrive(config);
        final oldState = StarSyncState.fromJson(
          jsonDecode(storage.values[starSyncStateKey]!),
        );
        switch (resetMode) {
          case 'drive':
            await engine.resetRemoteWithDrive();
          case 'setupDrive':
            await engine.setUpWithDrive(config, resetExisting: true);
        }
        final state = StarSyncState.fromJson(
          jsonDecode(storage.values[starSyncStateKey]!),
        );
        expect(state.retiredKeyIds.keys, contains(oldState.keyId));
        final unrelated = createStarSyncDriveKeyring();
        Future<List<int>> file(String id, String keyId, List<int> key) =>
            encryptStarSyncFile(
              dataKey: starSyncKeyFromBytes(key),
              keyId: keyId,
              deviceId: id,
              plaintext: [],
            );
        const stalePath = 'stars/devices/stale';
        const otherPath = 'stars/devices/unrelated';
        remote.files[stalePath] = await file(
          'stale',
          oldState.keyId,
          base64Decode(oldState.dataKey),
        );
        remote.files[otherPath] = await file(
          'unrelated',
          unrelated.keyring.keyId,
          unrelated.dataKey,
        );
        await engine.syncNow();
        expect(remote.files.containsKey(stalePath), isFalse);
        expect(remote.files.containsKey(otherPath), isTrue);
        now = now.add(const Duration(days: 8));
        remote.files[stalePath] = await file(
          'stale',
          oldState.keyId,
          base64Decode(oldState.dataKey),
        );
        await engine.syncNow();
        expect(remote.files.containsKey(stalePath), isTrue);
        final expired = StarSyncState.fromJson(
          jsonDecode(storage.values[starSyncStateKey]!),
        );
        expect(expired.retiredKeyIds, isEmpty);
        engine.dispose();
      },
    );
  }

  for (final mode in ['drive', 'setupDrive']) {
    test('reset $mode recovers from a malformed keyring', () async {
      final remote = _Transport();
      final storage = _Storage();
      final engine = StarSyncEngine(
        loginId: () => 'student',
        activityStore: GakujoActivityStore(secureStorage: storage),
        secureStorage: storage,
        transportFactory: (_) => remote,
      );
      await engine.setUpWithDrive(config);
      remote.files['stars/keyring.json'] = utf8.encode('{broken');
      switch (mode) {
        case 'drive':
          await engine.resetRemoteWithDrive();
        case 'setupDrive':
          await engine.setUpWithDrive(config, resetExisting: true);
      }
      final keyring = StarSyncKeyring.fromJson(
        jsonDecode(utf8.decode(remote.files['stars/keyring.json']!)),
      );
      final state = StarSyncState.fromJson(
        jsonDecode(storage.values[starSyncStateKey]!),
      );
      expect(state.keyId, keyring.keyId);
      expect(state.retiredKeyIds, isEmpty);
      engine.dispose();
    });
  }

  test('retired key sweep rechecks a file before deletion', () async {
    final remote = _Transport();
    final storage = _Storage();
    final engine = StarSyncEngine(
      loginId: () => 'student',
      activityStore: GakujoActivityStore(secureStorage: storage),
      secureStorage: storage,
      transportFactory: (_) => remote,
    );
    await engine.setUpWithDrive(config);
    final old = StarSyncState.fromJson(
      jsonDecode(storage.values[starSyncStateKey]!),
    );
    await engine.resetRemoteWithDrive();
    final current = StarSyncState.fromJson(
      jsonDecode(storage.values[starSyncStateKey]!),
    );
    const path = 'stars/devices/rejoined';
    Future<List<int>> file(StarSyncState state) => encryptStarSyncFile(
      dataKey: starSyncKeyFromBytes(base64Decode(state.dataKey)),
      keyId: state.keyId,
      deviceId: 'rejoined',
      plaintext: [],
    );
    remote.files[path] = await file(old);
    final rejoined = await file(current);
    remote.onGet = (name, count) {
      if (name == path && count == 2) remote.files[path] = rejoined;
    };
    await engine.syncNow();
    expect(remote.files[path], rejoined);
    expect(remote.gets[path], 2);
    engine.dispose();
  });

  test('different-key files are kept without a partial sync warning', () async {
    final remote = _Transport();
    final storage = _Storage();
    final engine = StarSyncEngine(
      loginId: () => 'student',
      activityStore: GakujoActivityStore(secureStorage: storage),
      secureStorage: storage,
      transportFactory: (_) => remote,
    );
    await engine.setUpWithDrive(config);
    final state = jsonDecode(storage.values[starSyncStateKey]!) as Map;
    final old = createStarSyncDriveKeyring();
    const path = 'stars/devices/old';
    remote.files[path] = await encryptStarSyncFile(
      dataKey: starSyncKeyFromBytes(old.dataKey),
      keyId: old.keyring.keyId,
      deviceId: 'old',
      plaintext: [],
    );
    final ownPath = 'stars/devices/${state['deviceId']}';
    final oldOwnFile = await encryptStarSyncFile(
      dataKey: starSyncKeyFromBytes(old.dataKey),
      keyId: old.keyring.keyId,
      deviceId: state['deviceId'] as String,
      plaintext: [],
    );
    remote.files[ownPath] = oldOwnFile;
    final currentKeyring = remote.files['stars/keyring.json']!;
    remote.files['stars/keyring.json'] = utf8.encode(
      jsonEncode({'schema': 1, 'keyId': old.keyring.keyId, 'mode': 'pairing'}),
    );
    await engine.syncNow();
    expect(engine.status.value.status, StarSyncStatus.needsLegacyReset);
    expect(remote.files.containsKey(path), isTrue);
    remote.files['stars/keyring.json'] = currentKeyring;
    expect((await engine.syncNow()).skippedFiles, 0);
    expect(remote.files.containsKey(path), isTrue);
    expect(engine.status.value.lastError, isNull);
    expect(remote.deletes, 0);
    expect(remote.files[ownPath], oldOwnFile);
  });

  test('partial sync keeps unreadable files and clears its warning', () async {
    final remote = _Transport();
    final storage = _Storage();
    final engine = StarSyncEngine(
      loginId: () => 'student',
      activityStore: GakujoActivityStore(secureStorage: storage),
      secureStorage: storage,
      transportFactory: (_) => remote,
    );
    await engine.setUpWithDrive(config);
    final state = jsonDecode(storage.values[starSyncStateKey]!) as Map;
    final corrupted = await encryptStarSyncFile(
      dataKey: starSyncKeyFromBytes(base64Decode(state['dataKey'] as String)),
      keyId: state['keyId'] as String,
      deviceId: 'bad-auth',
      plaintext: [1],
    );
    corrupted[corrupted.length - 1] ^= 1;
    remote.files['stars/devices/bad-auth'] = corrupted;
    remote.files['stars/devices/malformed'] = [1, 2, 3];
    expect((await engine.syncNow()).skippedFiles, 2);
    expect(engine.status.value.status, StarSyncStatus.ok);
    expect(engine.status.value.lastError, '一部の端末のデータを読めませんでした（2台）');
    expect(remote.files.containsKey('stars/devices/bad-auth'), isTrue);
    expect(remote.files.containsKey('stars/devices/malformed'), isTrue);
    remote.files.remove('stars/devices/bad-auth');
    remote.files.remove('stars/devices/malformed');
    expect((await engine.syncNow()).skippedFiles, 0);
    expect(engine.status.value.lastError, isNull);
  });

  test('setup remains enabled when its first upload fails', () async {
    final remote = _Transport()..failDevicePutOnce = true;
    final storage = _Storage();
    final engine = StarSyncEngine(
      loginId: () => 'student',
      activityStore: GakujoActivityStore(secureStorage: storage),
      secureStorage: storage,
      transportFactory: (_) => remote,
    );
    await engine.setUpWithDrive(config);
    expect(engine.status.value.enabled, isTrue);
    expect(engine.status.value.status, StarSyncStatus.error);
    expect(engine.status.value.lastError, isNotNull);
    expect(storage.values[starSyncStateKey], isNotNull);
  });

  for (final cached in [false, true]) {
    test('mismatched plaintext device ID is skipped, cached=$cached', () async {
      final remote = _Transport();
      final storage = _Storage();
      final activity = GakujoActivityStore(secureStorage: storage);
      final engine = StarSyncEngine(
        loginId: () => 'student',
        activityStore: activity,
        secureStorage: storage,
        transportFactory: (_) => remote,
      );
      addTearDown(engine.dispose);
      final now = DateTime.now().toUtc();
      const id = '1|2|3';
      await activity.upsertStarredMessage(
        GakujoStarredMessage(
          keijitype: '1',
          genrecd: '2',
          seqNo: '3',
          title: 'Starred',
          body: '',
          starredAt: now,
        ),
      );
      await engine.setUpWithDrive(config);
      final state = StarSyncState.fromJson(_readSyncState(storage));
      const path = 'stars/devices/peer';

      Future<void> writeDocument(
        String deviceId,
        int clock,
        Map<String, StarSyncRecord> records,
      ) async {
        remote.files[path] = await encryptStarSyncFile(
          dataKey: starSyncKeyFromBytes(base64Decode(state.dataKey)),
          keyId: state.keyId,
          deviceId: 'peer',
          plaintext: StarSyncDocument(
            deviceId: deviceId,
            writtenAt: now,
            clock: clock,
            records: records,
            account: state.boundAccount,
          ).toBytes(),
        );
      }

      if (cached) {
        await writeDocument('peer', 0, {});
        expect((await engine.syncNow()).skippedFiles, 0);
      }
      final previous = StarSyncState.fromJson(_readSyncState(storage))
          .remoteCache['peer'];
      expect(previous, cached ? isNotNull : isNull);
      final clock = state.clock + 100;
      await writeDocument('different-peer', clock, {
        id: StarSyncRecord(
          id: id,
          title: '',
          starred: false,
          starredAt: now,
          clock: clock,
          deviceId: 'different-peer',
          updatedAt: now,
        ),
      });

      expect((await engine.syncNow()).skippedFiles, 1);
      expect(await activity.loadStarredMessages(), hasLength(1));
      expect(
        StarSyncState.fromJson(_readSyncState(storage)).remoteCache['peer'],
        previous,
      );
    });
  }

  test('corrupt remote files are skipped', () async {
    final remote = _Transport();
    final storage = _Storage();
    final engine = StarSyncEngine(
      loginId: () => 'student',
      activityStore: GakujoActivityStore(secureStorage: storage),
      secureStorage: storage,
      transportFactory: (_) => remote,
    );
    await engine.setUpWithDrive(config);
    remote.files['stars/devices/other'] = [1, 2, 3];
    expect((await engine.syncNow()).skippedFiles, 1);
  });

  test('different nonempty accounts are skipped', () async {
    final remote = _Transport();
    final first = _Storage();
    final second = _Storage();
    final a = StarSyncEngine(
      activityStore: GakujoActivityStore(secureStorage: first),
      secureStorage: first,
      transportFactory: (_) => remote,
      loginId: () => 'first',
    );
    final b = StarSyncEngine(
      activityStore: GakujoActivityStore(secureStorage: second),
      secureStorage: second,
      transportFactory: (_) => remote,
      loginId: () => 'second',
    );
    await a.setUpWithDrive(config);
    await b.setUpWithDrive(config);
    expect((await b.syncNow()).skippedFiles, 1);
  });

  test('a star toggled during network listing is retained', () async {
    final remote = _Transport();
    final storage = _Storage();
    final activity = GakujoActivityStore(secureStorage: storage);
    final engine = StarSyncEngine(
      loginId: () => 'student',
      activityStore: activity,
      secureStorage: storage,
      transportFactory: (_) => remote,
    );
    await engine.setUpWithDrive(config);
    final started = Completer<void>();
    final release = Completer<void>();
    remote.listStarted = started;
    remote.listRelease = release;
    final syncing = engine.syncNow();
    await started.future;
    await activity.toggleStarredMessage(
      GakujoStarredMessage(
        keijitype: '1',
        genrecd: '2',
        seqNo: '3',
        title: 'Title',
        starredAt: DateTime.utc(2026),
      ),
    );
    release.complete();
    await syncing;
    expect((await activity.loadStarredMessages()).single.title, 'Title');
  });

  test('a keyring creation race adopts the winning keyring', () async {
    final remote = _Transport();
    StarSyncEngine make() {
      final storage = _Storage();
      return StarSyncEngine(
        loginId: () => 'student',
        activityStore: GakujoActivityStore(secureStorage: storage),
        secureStorage: storage,
        transportFactory: (_) => remote,
      );
    }

    await make().setUpWithDrive(config);
    remote.simulateKeyringRace = true;
    final b = make();
    await b.setUpWithDrive(config);
    expect(b.status.value.status, StarSyncStatus.ok);
    expect((await b.listDevices()).length, 2);
  });

  test('bulk replacement preserves remote stars', () async {
    final remote = _Transport();
    final first = _Storage();
    final second = _Storage();
    final activityA = GakujoActivityStore(secureStorage: first);
    final activityB = GakujoActivityStore(secureStorage: second);
    final a = StarSyncEngine(
      loginId: () => 'student',
      activityStore: activityA,
      secureStorage: first,
      transportFactory: (_) => remote,
    );
    final b = StarSyncEngine(
      loginId: () => 'student',
      activityStore: activityB,
      secureStorage: second,
      transportFactory: (_) => remote,
    );
    await a.setUpWithDrive(config);
    await activityA.upsertStarredMessage(
      GakujoStarredMessage(
        keijitype: '1',
        genrecd: '2',
        seqNo: '3',
        title: 'Title',
        starredAt: DateTime.utc(2026),
      ),
    );
    await a.syncNow();
    await b.setUpWithDrive(config);
    await b.markBulkReplace();
    await activityB.replaceStarredMessages(const []);
    await b.syncNow();
    expect((await activityB.loadStarredMessages()).single.title, 'Title');
  });

  test('bulk restore revives a synced deletion on both devices', () async {
    final remote = _Transport();
    final first = _Storage();
    final second = _Storage();
    final activityA = GakujoActivityStore(secureStorage: first);
    final activityB = GakujoActivityStore(secureStorage: second);
    final a = StarSyncEngine(
      loginId: () => 'student',
      activityStore: activityA,
      secureStorage: first,
      transportFactory: (_) => remote,
    );
    final b = StarSyncEngine(
      loginId: () => 'student',
      activityStore: activityB,
      secureStorage: second,
      transportFactory: (_) => remote,
    );
    final star = GakujoStarredMessage(
      keijitype: '1',
      genrecd: '2',
      seqNo: '3',
      title: 'Backup title',
      starredAt: DateTime.utc(2026),
    );
    await a.setUpWithDrive(config);
    await activityA.upsertStarredMessage(star);
    await a.syncNow();
    await b.setUpWithDrive(config);
    await activityA.removeStarredMessage(star.id);
    await a.syncNow();
    await b.syncNow();
    expect(await activityA.loadStarredMessages(), isEmpty);
    expect(await activityB.loadStarredMessages(), isEmpty);

    await activityB.replaceStarredMessages([star]);
    await b.syncNow();
    expect(await activityB.loadStarredMessages(), isEmpty);

    await b.withBulkReplace(() => activityB.replaceStarredMessages([star]));
    await b.syncNow();
    await a.syncNow();
    await b.syncNow();
    for (final activity in [activityA, activityB]) {
      final restored = (await activity.loadStarredMessages()).single;
      expect(restored.id, star.id);
      expect(restored.starredAt, star.starredAt);
      expect(restored.title, star.title);
    }
  });

  test('concurrent changes converge after two rounds', () async {
    final remote = _Transport();
    final first = _Storage();
    final second = _Storage();
    final activityA = GakujoActivityStore(secureStorage: first);
    final activityB = GakujoActivityStore(secureStorage: second);
    final a = StarSyncEngine(
      loginId: () => 'student',
      activityStore: activityA,
      secureStorage: first,
      transportFactory: (_) => remote,
    );
    final b = StarSyncEngine(
      loginId: () => 'student',
      activityStore: activityB,
      secureStorage: second,
      transportFactory: (_) => remote,
    );
    GakujoStarredMessage star(String id) => GakujoStarredMessage(
      keijitype: '1',
      genrecd: '2',
      seqNo: id,
      title: id,
      starredAt: DateTime.utc(2026),
    );
    await a.setUpWithDrive(config);
    await activityA.upsertStarredMessage(star('3'));
    await a.syncNow();
    await b.setUpWithDrive(config);
    await activityA.removeStarredMessage('1|2|3');
    await activityB.upsertStarredMessage(star('4'));
    await a.syncNow();
    await b.syncNow();
    await a.syncNow();
    await b.syncNow();
    final idsA = (await activityA.loadStarredMessages())
        .map((e) => e.id)
        .toSet();
    final idsB = (await activityB.loadStarredMessages())
        .map((e) => e.id)
        .toSet();
    expect(idsA, {'1|2|4'});
    expect(idsB, idsA);
  });

  test('disable deletes this device and its legacy theme once when requested', () async {
    final remote = _Transport();
    final storage = _Storage();
    final engine = StarSyncEngine(
      loginId: () => 'student',
      activityStore: GakujoActivityStore(secureStorage: storage),
      secureStorage: storage,
      transportFactory: (_) => remote,
    );
    await engine.setUpWithDrive(config);
    final id = jsonDecode(storage.values[starSyncStateKey]!)['deviceId'];
    remote.files['sync/appearance/$id'] = [1];
    remote.files['sync/appearance/other'] = [2];
    await engine.disable(deleteOwnRemoteFile: true);
    expect(remote.deletes, 2);
    expect(remote.files, isNot(contains('stars/devices/$id')));
    expect(remote.files, isNot(contains('sync/appearance/$id')));
    expect(remote.files['sync/appearance/other'], [2]);
  });
  test(
    'disabled setup reset removes old device files and clears local stars',
    () async {
      final remote = _Transport();
      final storage = _Storage();
      final activity = GakujoActivityStore(secureStorage: storage);
      final engine = StarSyncEngine(
        loginId: () => 'student',
        activityStore: activity,
        secureStorage: storage,
        transportFactory: (_) => remote,
      );
      await engine.setUpWithDrive(config);
      final oldKeyring = List<int>.of(remote.files['stars/keyring.json']!);
      final oldDevices = remote.files.keys
          .where((p) => p.startsWith('stars/devices/'))
          .toList();
      await engine.disable();
      await activity.upsertStarredMessage(
        GakujoStarredMessage(
          keijitype: '1',
          genrecd: '2',
          seqNo: '3',
          title: 'old',
          starredAt: DateTime.utc(2026),
        ),
      );
      expect(await engine.localStarCount(), 1);
      await engine.setUpWithDrive(config,
        resetExisting: true,
        clearLocalStars: await engine.snapshotLocalStars(),
      );
      expect(await engine.localStarCount(), 0);
      expect(remote.files['stars/keyring.json'], isNot(oldKeyring));
      expect(oldDevices.where(remote.files.containsKey), isEmpty);
      final state = StarSyncState.fromJson(
        jsonDecode(storage.values[starSyncStateKey]!),
      );
      expect(state.records, isEmpty);
    },
  );

  test('drive setup surfaces the first device fetch failure', () async {
    final remote = _Transport();
    final keyring = createStarSyncDriveKeyring().keyring;
    remote.files['stars/keyring.json'] = utf8.encode(
      jsonEncode(keyring.toJson()),
    );
    remote.files['stars/devices/first'] = [0];
    remote.files['stars/devices/second'] = [0];
    const firstError = StarSyncTransportException(
      StarSyncTransportErrorKind.network,
      'first device download failed',
    );
    const secondError = StarSyncTransportException(
      StarSyncTransportErrorKind.network,
      'second device download failed',
    );
    remote.onGet = (path, _) {
      if (path == 'stars/devices/first') throw firstError;
      if (path == 'stars/devices/second') throw secondError;
    };
    final storage = _Storage();
    final engine = StarSyncEngine(
      loginId: () => 'student',
      activityStore: GakujoActivityStore(secureStorage: storage),
      secureStorage: storage,
      transportFactory: (_) => remote,
    );
    addTearDown(engine.dispose);
    await expectLater(
      engine.setUpWithDrive(config),
      throwsA(same(firstError)),
    );
    expect(remote.gets['stars/devices/first'], 1);
    expect(remote.gets['stars/devices/second'], 1);
    expect(engine.status.value.enabled, isFalse);
    expect(remote.puts, 0);
    expect(remote.deletes, 0);
  });

  test('setup uses keyring overwritten after a successful create', () async {
    final remote = _Transport();
    final first = _Storage();
    final a = StarSyncEngine(
      loginId: () => 'student',
      activityStore: GakujoActivityStore(secureStorage: first),
      secureStorage: first,
      transportFactory: (_) => remote,
    );
    await a.setUpWithDrive(config);
    final keyring = List<int>.of(remote.files['stars/keyring.json']!);
    remote.files.clear();
    remote.overwriteKeyring = keyring;
    final second = _Storage();
    final b = StarSyncEngine(
      loginId: () => 'student',
      activityStore: GakujoActivityStore(secureStorage: second),
      secureStorage: second,
      transportFactory: (_) => remote,
    );
    await b.setUpWithDrive(config);
    expect(
      StarSyncState.fromJson(jsonDecode(second.values[starSyncStateKey]!)).dataKey,
      StarSyncState.fromJson(jsonDecode(first.values[starSyncStateKey]!)).dataKey,
    );
  });

  test('disable does not wait for background jitter', () async {
    final remote = _Transport();
    final storage = _Storage();
    final delayStarted = Completer<void>();
    final release = Completer<void>();
    final engine = StarSyncEngine(
      loginId: () => 'student',
      activityStore: GakujoActivityStore(secureStorage: storage),
      secureStorage: storage,
      transportFactory: (_) => remote,
      now: () => DateTime.utc(2026).add(const Duration(minutes: 3)),
      delay: (_) {
        delayStarted.complete();
        return release.future;
      },
    );
    await engine.setUpWithDrive(config);
    final state = StarSyncState.fromJson(
      jsonDecode(storage.values[starSyncStateKey]!),
    );
    state.lastSyncAt = DateTime.utc(2026);
    storage.values[starSyncStateKey] = jsonEncode(state.toJson());
    await engine.load();
    final background = engine.syncNow(trigger: StarSyncTrigger.resume);
    await delayStarted.future;
    await engine.disable().timeout(const Duration(seconds: 1));
    release.complete();
    await background;
    expect(engine.status.value.enabled, isFalse);
  });

  test('failed restore preserves the previous bulk flag', () async {
    final remote = _Transport();
    final storage = _Storage();
    final engine = StarSyncEngine(
      loginId: () => 'student',
      activityStore: GakujoActivityStore(secureStorage: storage),
      secureStorage: storage,
      transportFactory: (_) => remote,
    );
    await engine.setUpWithDrive(config);
    for (final previous in [false, true]) {
      if (previous) await engine.markBulkReplace();
      await expectLater(
        engine.withBulkReplace(() async => throw StateError('failed')),
        throwsStateError,
      );
      final state = StarSyncState.fromJson(
        jsonDecode(storage.values[starSyncStateKey]!),
      );
      expect(state.pendingBulkReplace, previous);
    }
  });

  test('precomputed snapshots are durable before restore and roll back', () async {
    final remote = _Transport();
    final storage = _Storage();
    final favorites = _Collection('favorites');
    final engine = StarSyncEngine(
      loginId: () => 'student',
      activityStore: GakujoActivityStore(secureStorage: storage),
      secureStorage: storage,
      transportFactory: (_) => remote,
      collections: [favorites],
    );
    await engine.setUpWithDrive(config);
    await engine.markBulkReplace(
      starIdsAfterRestore: {'old-star'},
      collections: const {'favorites': null},
      collectionKeysAfterRestore: const {
        'favorites': {'old-favorite'},
      },
    );
    final before = jsonDecode(storage.values[starSyncStateKey]!);
    await expectLater(
      engine.withBulkReplace(
        () async {
          final state = jsonDecode(storage.values[starSyncStateKey]!);
          expect(
            state['pendingBulkReplaceStarIds'],
            containsAll(['old-star', 'new-star']),
          );
          expect(
            state['collectionStates']['favorites']['pendingBulkReplaceLocalKeys'],
            containsAll(['old-favorite', 'new-favorite']),
          );
          favorites.entries = {'new-favorite': 'written'};
          throw StateError('failed');
        },
        starIdsAfterRestore: {'new-star'},
        collections: const {'favorites': null},
        collectionKeysAfterRestore: const {
          'favorites': {'new-favorite'},
        },
      ),
      throwsStateError,
    );
    final after = jsonDecode(storage.values[starSyncStateKey]!);
    expect(
      after['pendingBulkReplaceStarIds'],
      before['pendingBulkReplaceStarIds'],
    );
    expect(after['collectionStates'], before['collectionStates']);
    engine.dispose();
  });

  test(
    'restart after marker persistence preserves restored favorite deletion',
    () async {
      final remote = _Transport();
      final storage = _Storage();
      final favorites = _Collection('favorites');
      StarSyncEngine make() => StarSyncEngine(
        loginId: () => 'student',
        activityStore: GakujoActivityStore(secureStorage: storage),
        secureStorage: storage,
        transportFactory: (_) => remote,
        collections: [favorites],
      );
      final engine = make();
      await engine.setUpWithDrive(config);
      favorites.entries = {'deleted': 'value', 'omitted': 'keep'};
      await engine.syncNow();
      await engine.markBulkReplace(
        stars: false,
        collections: const {'favorites': null},
        collectionKeysAfterRestore: const {
          'favorites': {'deleted'},
        },
      );
      favorites.entries = {};
      engine.dispose();
      final restarted = make();
      await restarted.load();
      await restarted.syncNow();
      final state = jsonDecode(storage.values[starSyncStateKey]!);
      final records = state['collectionStates']['favorites']['records'];
      expect(records['deleted']['deleted'], isTrue);
      expect(records['omitted']['deleted'], isFalse);
      expect(favorites.entries, {'omitted': 'keep'});
      restarted.dispose();
    },
  );

  test('legacy marker deletes only explicitly restored keys', () async {
    final remote = _Transport();
    final storage = _Storage();
    final settings = _Collection('settings');
    final engine = StarSyncEngine(
      loginId: () => 'student',
      activityStore: GakujoActivityStore(secureStorage: storage),
      secureStorage: storage,
      transportFactory: (_) => remote,
      collections: [settings],
    );
    await engine.setUpWithDrive(config);
    settings.entries = {'restored': 1, 'omitted': 2};
    await engine.syncNow();
    await engine.markBulkReplace(
      stars: false,
      collections: const {
        'settings': {'restored'},
      },
    );
    settings.entries = {};
    await engine.syncNow();
    final state = jsonDecode(storage.values[starSyncStateKey]!);
    final records = state['collectionStates']['settings']['records'];
    expect(records['restored']['deleted'], isTrue);
    expect(records['omitted']['deleted'], isFalse);
    engine.dispose();
  });

  test('large drafts download and oversized upload preserves remote', () async {
    final remote = _Transport();
    final draftsA = _Collection('drafts');
    final draftsB = _Collection('drafts');
    StarSyncEngine make(_Collection drafts) {
      final storage = _Storage();
      return StarSyncEngine(
        loginId: () => 'student',
        activityStore: GakujoActivityStore(secureStorage: storage),
        secureStorage: storage,
        transportFactory: (_) => remote,
        collections: [drafts],
      );
    }

    final a = make(draftsA);
    final b = make(draftsB);
    await a.setUpWithDrive(config);
    draftsA.entries = {'draft': List.filled(3 * 1024 * 1024, 'x').join()};
    await a.syncNow();
    final path = remote.files.keys.singleWhere(
      (key) => key.startsWith('sync/drafts/'),
    );
    final before = List<int>.of(remote.files[path]!);
    expect(before.length, greaterThan(starSyncDefaultMaxBytes));
    await b.setUpWithDrive(config);
    expect(draftsB.entries!['draft'], draftsA.entries!['draft']);
    draftsA.entries = {'draft': List.filled(9 * 1024 * 1024, 'x').join()};
    await a.syncNow();
    expect(remote.files[path], before);
    expect(a.status.value.lastError, 'draftsのデータが大きすぎて同期できませんでした');
    a.dispose();
    b.dispose();
  });

  test('a missing Google login ends the sync and asks to sign in', () async {
    final remote = _Transport();
    final storage = _Storage();
    var signedIn = true;
    final engine = StarSyncEngine(
      loginId: () => 'student',
      activityStore: GakujoActivityStore(secureStorage: storage),
      secureStorage: storage,
      transportFactory: (_) => signedIn
          ? remote
          : throw const StarSyncGoogleAuthException(
              StarSyncGoogleAuthErrorKind.notSignedIn,
            ),
    );
    addTearDown(engine.dispose);
    await engine.setUpWithDrive(config);
    signedIn = false;
    await engine.syncNow(trigger: StarSyncTrigger.localChange);
    expect(engine.status.value.syncing, isFalse);
    expect(engine.status.value.status, StarSyncStatus.needsGoogleSignIn);

    signedIn = true;
    await engine.syncNow();
    expect(engine.status.value.status, StarSyncStatus.ok);
  });

  for (final source in ['cooldown', 'scheduled']) {
    test('a $source timer during a logout does not require review', () async {
      final remote = _Transport();
      final storage = _Storage();
      final activity = GakujoActivityStore(secureStorage: storage);
      var now = DateTime.utc(2026);
      String? account = 'student';
      _TestTimer? timer;
      final engine = StarSyncEngine(
        loginId: () => account,
        activityStore: activity,
        secureStorage: storage,
        transportFactory: (_) => remote,
        now: () => now,
        timerFactory: (_, callback) => timer = _TestTimer(callback),
      );
      addTearDown(engine.dispose);
      await engine.setUpWithDrive(config);
      await activity.upsertStarredMessage(_syncStar('3', 0));
      timer = null;
      if (source == 'cooldown') {
        remote.serverFailures = 1;
        await expectLater(
          engine.syncNow(trigger: StarSyncTrigger.localChange),
          throwsA(isA<StarSyncTransportException>()),
        );
      } else {
        engine.scheduleSync();
      }
      await engine.runAccountChange(() async => account = null);
      now = now.add(const Duration(minutes: 2));
      timer!.fire();
      await pumpEventQueue();
      await engine.runAccountChange(() async => account = 'student');
      await engine.syncNow();

      expect(engine.status.value.status, StarSyncStatus.ok);
      expect(_readSyncState(storage)['records'], contains('1|2|3'));
    });
  }

  test('a resume during a cooldown rearms the retry after a restart', () async {
    final remote = _Transport();
    final storage = _Storage();
    final activity = GakujoActivityStore(secureStorage: storage);
    var now = DateTime.utc(2026);
    String? account = 'student';
    _TestTimer? timer;
    StarSyncEngine open() {
      final engine = StarSyncEngine(
        loginId: () => account,
        activityStore: activity,
        secureStorage: storage,
        transportFactory: (_) => remote,
        now: () => now,
        timerFactory: (_, callback) => timer = _TestTimer(callback),
      );
      addTearDown(engine.dispose);
      return engine;
    }

    final first = open();
    await first.setUpWithDrive(config);
    await activity.upsertStarredMessage(_syncStar('3', 0));
    remote.serverFailures = 1;
    await expectLater(
      first.syncNow(trigger: StarSyncTrigger.localChange),
      throwsA(isA<StarSyncTransportException>()),
    );
    first.dispose();
    timer = null;

    account = null;
    final restarted = open();
    await restarted.load();
    await restarted.runAccountChange(() async => account = 'student');
    await restarted.syncNow(trigger: StarSyncTrigger.resume);
    expect(timer, isNotNull);
    now = now.add(const Duration(minutes: 2));
    timer!.fire();
    await pumpEventQueue();
    expect(_readSyncState(storage)['records'], contains('1|2|3'));
  });

  test('an edit is sent when the app leaves the screen', () async {
    final remote = _Transport();
    final phone = _StarSyncDevice(remote);
    final pc = _StarSyncDevice(remote);
    await phone.engine.setUpWithDrive(config);
    await pc.engine.setUpWithDrive(config);
    await phone.engine.flushLocalChange();
    final lists = remote.lists;
    await phone.activity.upsertStarredMessage(_syncStar('3', 0));
    phone.engine.scheduleSync();
    await phone.engine.flushLocalChange();
    expect(remote.lists, greaterThan(lists));
    await pc.engine.syncNow();
    expect((await pc.activity.loadStarredMessages()).single.id, '1|2|3');

    final sent = remote.lists;
    await phone.engine.flushLocalChange();
    expect(remote.lists, sent);
  });

  test('opening the list fetches at once but not twice in a row', () async {
    final remote = _Transport();
    final storage = _Storage();
    final activity = GakujoActivityStore(secureStorage: storage);
    var now = DateTime.utc(2026);
    final waiting = Completer<void>();
    final phone = _StarSyncDevice(remote);
    final engine = StarSyncEngine(
      loginId: () => 'student',
      activityStore: activity,
      secureStorage: storage,
      transportFactory: (_) => remote,
      now: () => now,
      delay: (_) {
        waiting.complete();
        return Completer<void>().future;
      },
    );
    addTearDown(engine.dispose);
    await engine.setUpWithDrive(config);
    await phone.engine.setUpWithDrive(config);
    await phone.starAndSync(_syncStar('3', 0));

    // Within the two minutes that skip a resume.
    now = now.add(const Duration(seconds: 60));
    await engine.syncNow(trigger: StarSyncTrigger.resume);
    expect(await activity.loadStarredMessages(), isEmpty);
    await engine.syncNow(trigger: StarSyncTrigger.opened);
    expect((await activity.loadStarredMessages()).single.id, '1|2|3');
    final lists = remote.lists;
    now = now.add(const Duration(seconds: 10));
    await engine.syncNow(trigger: StarSyncTrigger.opened);
    expect(remote.lists, lists);

    // Ends the random wait of a resume that is already under way.
    await phone.starAndSync(_syncStar('4', 1));
    now = now.add(const Duration(minutes: 3));
    final resumed = engine.syncNow(trigger: StarSyncTrigger.resume);
    await waiting.future;
    await engine.syncNow(trigger: StarSyncTrigger.opened);
    await resumed;
    expect(await activity.loadStarredMessages(), hasLength(2));
  });

  test('a sync that leaves the star list alone writes no commit marker', () async {
    final remote = _Transport();
    final device = _StarSyncDevice(remote);
    await device.engine.setUpWithDrive(config);
    var marked = 0;
    device.storage.onWriteValue = (key, value) {
      if (key == starSyncStateKey &&
          jsonDecode(value!)['pendingStarCommit'] == true) {
        marked++;
      }
    };
    await device.starAndSync(_syncStar('3', 0));
    await device.engine.syncNow();
    expect(marked, 0);
    expect(device.state['records'], contains('1|2|3'));
  });

  test('cooldown timer sends pending local change', () async {
    final remote = _Transport();
    final storage = _Storage();
    var now = DateTime.utc(2026);
    _TestTimer? timer;
    final engine = StarSyncEngine(
      loginId: () => 'student',
      activityStore: GakujoActivityStore(secureStorage: storage),
      secureStorage: storage,
      transportFactory: (_) => remote,
      now: () => now,
      timerFactory: (_, callback) => timer = _TestTimer(callback),
    );
    await engine.setUpWithDrive(config);
    await engine.activityStore.upsertStarredMessage(
      GakujoStarredMessage(
        keijitype: '1',
        genrecd: '2',
        seqNo: '3',
        title: 'pending',
        starredAt: DateTime.utc(2026),
      ),
    );
    remote.serverFailures = 1;
    await expectLater(
      engine.syncNow(trigger: StarSyncTrigger.localChange),
      throwsA(isA<StarSyncTransportException>()),
    );
    expect(timer, isNotNull);
    final sent = Completer<void>();
    remote.devicePut = sent;
    now = now.add(const Duration(minutes: 2));
    timer!.fire();
    await sent.future.timeout(const Duration(seconds: 2));
    expect(remote.puts, greaterThan(1));
    engine.dispose();
  });

  test(
    'account change inside local transform aborts without star writes',
    () async {
      final remote = _Transport();
      final storage = _Storage();
      var account = 'student';
      final engine = StarSyncEngine(
        loginId: () => account,
        activityStore: GakujoActivityStore(secureStorage: storage),
        secureStorage: storage,
        transportFactory: (_) => remote,
      );
      await engine.setUpWithDrive(config);
      final puts = remote.puts;
      final before = storage.values['more_better_gakujo_starred_messages'];
      storage.onStarRead = () {
        account = 'another';
      };
      await engine.syncNow();
      expect(engine.status.value.status, StarSyncStatus.accountMismatch);
      expect(storage.values['more_better_gakujo_starred_messages'], before);
      expect(remote.puts, puts);
    },
  );

  test(
    'Drive transport auth failure requests sign in without cooldown',
    () async {
      final remote = _Transport();
      final storage = _Storage();
      final engine = StarSyncEngine(
        loginId: () => 'student',
        activityStore: GakujoActivityStore(secureStorage: storage),
        secureStorage: storage,
        transportFactory: (_) => remote,
      );
      await engine.setUpWithDrive(
        const StarSyncConfig(),
      );
      remote.authFailure = true;
      await engine.syncNow();
      expect(engine.status.value.status, StarSyncStatus.needsGoogleSignIn);
      expect(engine.status.value.lastError, 'Google へのログインが必要です');
      expect(engine.status.value.cooldownUntil, isNull);
    },
  );

  test('Drive storage full retries without a local change', () async {
    final remote = _Transport();
    final storage = _Storage();
    var now = DateTime.utc(2026);
    _TestTimer? timer;
    final engine = StarSyncEngine(
      loginId: () => 'student',
      activityStore: GakujoActivityStore(secureStorage: storage),
      secureStorage: storage,
      transportFactory: (_) => remote,
      now: () => now,
      timerFactory: (_, callback) => timer = _TestTimer(callback),
    );
    await engine.setUpWithDrive(
      const StarSyncConfig(),
    );
    expect(jsonDecode(storage.values[starSyncStateKey]!)['pendingLocalChange'], isFalse);
    timer = null;
    remote.driveFailure = StarSyncTransportErrorKind.storageFull;
    await expectLater(
      engine.syncNow(),
      throwsA(isA<StarSyncTransportException>()),
    );
    expect(timer, isNotNull);
    expect(timer!.isActive, isTrue);
    expect(jsonDecode(storage.values[starSyncStateKey]!)['pendingLocalChange'], isTrue);
    remote.driveFailure = null;
    now = now.add(const Duration(minutes: 2));
    final recovered = Completer<void>();
    engine.status.addListener(() {
      if (engine.status.value.status == StarSyncStatus.ok && !recovered.isCompleted) {
        recovered.complete();
      }
    });
    timer!.fire();
    await recovered.future.timeout(const Duration(seconds: 2));
    expect(engine.status.value.status, StarSyncStatus.ok);
    expect(engine.status.value.lastError, isNull);
    engine.dispose();
  });

  test('Drive storage full sets an error and cooldown', () async {
    final remote = _Transport();
    final storage = _Storage();
    final engine = StarSyncEngine(
      loginId: () => 'student',
      activityStore: GakujoActivityStore(secureStorage: storage),
      secureStorage: storage,
      transportFactory: (_) => remote,
    );
    await engine.setUpWithDrive(
      const StarSyncConfig(),
    );
    remote.driveFailure = StarSyncTransportErrorKind.storageFull;
    await expectLater(
      engine.syncNow(),
      throwsA(isA<StarSyncTransportException>()),
    );
    expect(engine.status.value.status, StarSyncStatus.error);
    expect(engine.status.value.cooldownUntil, isNotNull);
    engine.dispose();
  });

  test('revoked Google credentials request sign in without cooldown', () async {
    final remote = _Transport();
    final storage = _Storage();
    final engine = StarSyncEngine(
      loginId: () => 'student',
      activityStore: GakujoActivityStore(secureStorage: storage),
      secureStorage: storage,
      transportFactory: (_) => remote,
    );
    await engine.setUpWithDrive(config);
    remote.revoked = true;
    await engine.syncNow();
    expect(engine.status.value.status, StarSyncStatus.needsGoogleSignIn);
    expect(engine.status.value.lastError, 'Google へのログインが必要です');
    expect(engine.status.value.cooldownUntil, isNull);
  });
  test(
    'collections sync edits, tombstones, pruning and unavailable data',
    () async {
      final remote = _Transport();
      final localA = _Collection('drafts');
      final localB = _Collection('drafts');
      final growA = _Collection('seen', growOnly: true);
      final growB = _Collection('seen', growOnly: true);
      StarSyncEngine make(_Collection drafts, _Collection seen) {
        final storage = _Storage();
        return StarSyncEngine(
          loginId: () => 'student',
          activityStore: GakujoActivityStore(secureStorage: storage),
          secureStorage: storage,
          transportFactory: (_) => remote,
          collections: [drafts, seen],
        );
      }

      final a = make(localA, growA);
      final b = make(localB, growB);
      await a.setUpWithDrive(config);
      localA.entries!['one'] = {'b': 2, 'a': 1};
      growA.entries!['seen'] = true;
      await a.syncNow();
      await b.setUpWithDrive(config);
      expect(localB.entries, {
        'one': {'a': 1, 'b': 2},
      });
      expect(growB.entries, {'seen': true});
      localA.entries = null;
      growA.entries!.clear();
      await a.syncNow();
      await b.syncNow();
      expect(localB.entries!.containsKey('one'), isTrue);
      expect(growB.entries!.containsKey('seen'), isTrue);
      localA.entries = {};
      await a.syncNow();
      await b.syncNow();
      expect(localB.entries, isEmpty);
    },
  );

  test(
    'bulk restore treats present entries as edits and retains omissions',
    () async {
      final remote = _Transport();
      final storage = _Storage();
      final collection = _Collection('drafts');
      final engine = StarSyncEngine(
        loginId: () => 'student',
        activityStore: GakujoActivityStore(secureStorage: storage),
        secureStorage: storage,
        transportFactory: (_) => remote,
        collections: [collection],
      );
      await engine.setUpWithDrive(config);
      collection.entries = {'present': 'same', 'omitted': 'keep'};
      await engine.syncNow();
      Map state() =>
          (jsonDecode(storage.values[starSyncStateKey]!)
                  as Map)['collectionStates']['drafts']
              as Map;
      final oldClock = state()['records']['present']['clock'] as int;
      await engine.withBulkReplace(() async {
        collection.entries = {'present': 'same'};
      });
      await engine.syncNow();
      expect(state()['records']['present']['clock'], greaterThan(oldClock));
      expect(state()['records']['omitted']['deleted'], isFalse);
      expect(collection.entries, {'present': 'same', 'omitted': 'keep'});
      expect(state()['pendingBulkReplace'], isNull);
      engine.dispose();
    },
  );

  test('deletions after restore sync while omissions survive', () async {
    final remote = _Transport();
    final storageA = _Storage();
    final storageB = _Storage();
    final activityA = GakujoActivityStore(secureStorage: storageA);
    final activityB = GakujoActivityStore(secureStorage: storageB);
    final favoritesA = _Collection('favorites');
    final favoritesB = _Collection('favorites');
    StarSyncEngine make(
      _Storage storage,
      GakujoActivityStore activity,
      _Collection favorites,
    ) => StarSyncEngine(
      loginId: () => 'student',
      activityStore: activity,
      secureStorage: storage,
      transportFactory: (_) => remote,
      collections: [favorites],
    );

    GakujoStarredMessage star(String seqNo) => GakujoStarredMessage(
      keijitype: '1',
      genrecd: '2',
      seqNo: seqNo,
      title: seqNo,
      starredAt: DateTime.utc(2026),
    );
    final a = make(storageA, activityA, favoritesA);
    final b = make(storageB, activityB, favoritesB);
    await a.setUpWithDrive(config);
    favoritesA.entries = {'deleted': 'delete', 'omitted': 'keep'};
    await activityA.replaceStarredMessages([star('1'), star('2')]);
    await a.syncNow();
    await b.setUpWithDrive(config);
    await b.withBulkReplace(() async {
      favoritesB.entries = {'deleted': 'delete', 'new': 'new'};
      await activityB.replaceStarredMessages([star('1'), star('3')]);
    }, collections: const {'favorites': null});
    favoritesB.entries!.remove('deleted');
    favoritesB.entries!.remove('new');
    await activityB.removeStarredMessage(star('1').id);
    await activityB.removeStarredMessage(star('3').id);
    await b.withBulkReplace(() async {}, stars: false, collections: const {});
    await b.withBulkReplace(() async {
      favoritesB.entries = {'later': 'later'};
      await activityB.replaceStarredMessages([star('4')]);
    }, collections: const {'favorites': null});
    b.dispose();
    final restarted = make(storageB, activityB, favoritesB);
    await restarted.load();
    await restarted.syncNow();
    await a.syncNow();
    await restarted.syncNow();
    for (final favorites in [favoritesA, favoritesB]) {
      expect(favorites.entries, {'omitted': 'keep', 'later': 'later'});
    }
    for (final activity in [activityA, activityB]) {
      expect(
        (await activity.loadStarredMessages()).map((star) => star.id).toSet(),
        {star('2').id, star('4').id},
      );
    }
    a.dispose();
    restarted.dispose();
  });

  test('bulk restore marks only the collections it restored', () async {
    final remote = _Transport();
    final storage = _Storage();
    final favorites = _Collection('favorites');
    final drafts = _Collection('drafts');
    final engine = StarSyncEngine(
      loginId: () => 'student',
      activityStore: GakujoActivityStore(secureStorage: storage),
      secureStorage: storage,
      transportFactory: (_) => remote,
      collections: [favorites, drafts],
    );
    await engine.setUpWithDrive(config);
    favorites.entries = {'f': 'one'};
    drafts.entries = {'d': 'old'};
    await engine.syncNow();
    Map state(String name) =>
        (jsonDecode(storage.values[starSyncStateKey]!)
                as Map)['collectionStates'][name]
            as Map;
    final favoriteClock = state('favorites')['records']['f']['clock'] as int;
    final draftClock = state('drafts')['records']['d']['clock'] as int;
    await engine.withBulkReplace(
      () async {},
      collections: const {'favorites': null},
    );
    await engine.syncNow();
    // The restored collection's entries become new edits; drafts, which a
    // backup does not contain, keep their clock so newer edits elsewhere win.
    expect(
      state('favorites')['records']['f']['clock'],
      greaterThan(favoriteClock),
    );
    expect(state('drafts')['records']['d']['clock'], draftClock);
    engine.dispose();
  });

  test('settings-only restore marks only the restored setting key', () async {
    final remote = _Transport();
    final storage = _Storage();
    final favorites = _Collection('favorites');
    final settings = _Collection('settings');
    final engine = StarSyncEngine(
      loginId: () => 'student',
      activityStore: GakujoActivityStore(secureStorage: storage),
      secureStorage: storage,
      transportFactory: (_) => remote,
      collections: [favorites, settings],
    );
    await engine.setUpWithDrive(config);
    favorites.entries = {'f': 'favorite'};
    settings.entries = {'notificationTopics': 'topics', 'other': 'setting'};
    await engine.syncNow();
    Map state(String name) =>
        (jsonDecode(storage.values[starSyncStateKey]!)
                as Map)['collectionStates'][name]
            as Map;
    final favoriteClock = state('favorites')['records']['f']['clock'];
    final topicsClock = state(
      'settings',
    )['records']['notificationTopics']['clock'];
    final otherClock = state('settings')['records']['other']['clock'];
    await engine.withBulkReplace(
      () async {},
      collections: const {
        'settings': {'notificationTopics'},
      },
    );
    expect(state('settings')['pendingBulkReplaceKeys'], ['notificationTopics']);
    await engine.syncNow();
    expect(state('favorites')['records']['f']['clock'], favoriteClock);
    expect(
      state('settings')['records']['notificationTopics']['clock'],
      greaterThan(topicsClock),
    );
    expect(state('settings')['records']['other']['clock'], otherClock);
    engine.dispose();
  });

  test('settings-only restore preserves an unsynced star deletion', () async {
    final remote = _Transport();
    final storageA = _Storage();
    final storageB = _Storage();
    final activityA = GakujoActivityStore(secureStorage: storageA);
    final activityB = GakujoActivityStore(secureStorage: storageB);
    StarSyncEngine make(_Storage storage, GakujoActivityStore activity) =>
        StarSyncEngine(
          loginId: () => 'student',
          activityStore: activity,
          secureStorage: storage,
          transportFactory: (_) => remote,
          collections: [_Collection('settings')],
        );
    final a = make(storageA, activityA);
    final b = make(storageB, activityB);
    final star = GakujoStarredMessage(
      keijitype: '1',
      genrecd: '2',
      seqNo: '3',
      title: 'Star',
      starredAt: DateTime.utc(2026),
    );
    await a.setUpWithDrive(config);
    await activityA.upsertStarredMessage(star);
    await a.syncNow();
    await b.setUpWithDrive(config);
    await activityB.removeStarredMessage(star.id);
    await b.withBulkReplace(
      () async {},
      stars: false,
      collections: const {'settings': null},
    );
    await b.syncNow();
    await a.syncNow();
    expect(await activityA.loadStarredMessages(), isEmpty);
    expect(await activityB.loadStarredMessages(), isEmpty);
    a.dispose();
    b.dispose();
  });

  test(
    'pending restore key sets accumulate and omissions are retained',
    () async {
      final remote = _Transport();
      final storage = _Storage();
      final settings = _Collection('settings');
      final engine = StarSyncEngine(
        loginId: () => 'student',
        activityStore: GakujoActivityStore(secureStorage: storage),
        secureStorage: storage,
        transportFactory: (_) => remote,
        collections: [settings],
      );
      await engine.setUpWithDrive(config);
      settings.entries = {'a': 1, 'b': 2, 'omitted': 3};
      await engine.syncNow();
      Map state() =>
          (jsonDecode(storage.values[starSyncStateKey]!)
                  as Map)['collectionStates']['settings']
              as Map;
      final aClock = state()['records']['a']['clock'];
      final bClock = state()['records']['b']['clock'];
      await engine.markBulkReplace(
        collections: const {
          'settings': {'a'},
        },
      );
      await engine.markBulkReplace(
        collections: const {
          'settings': {'b'},
        },
      );
      expect(state()['pendingBulkReplaceKeys'], ['a', 'b']);
      settings.entries = {'a': 1, 'b': 2};
      await engine.syncNow();
      expect(state()['records']['a']['clock'], greaterThan(aClock));
      expect(state()['records']['b']['clock'], greaterThan(bClock));
      expect(state()['records']['omitted']['deleted'], isFalse);
      engine.dispose();
    },
  );

  test(
    'rejected collection apply saves nothing and retries without warning',
    () async {
      final remote = _Transport();
      final storage = _Storage();
      final collection = _Collection('drafts');
      final engine = StarSyncEngine(
        loginId: () => 'student',
        activityStore: GakujoActivityStore(secureStorage: storage),
        secureStorage: storage,
        transportFactory: (_) => remote,
        collections: [collection],
      );
      await engine.setUpWithDrive(config);
      final before = jsonDecode(
        storage.values[starSyncStateKey]!,
      )['collectionStates']['drafts'];
      final files = Map<String, List<int>>.from(remote.files);
      collection.entries = {'edit': 'value'};
      collection.rejectApply = true;
      await engine.syncNow();
      final refused =
          jsonDecode(
                storage.values[starSyncStateKey]!,
              )['collectionStates']['drafts']
              as Map;
      expect(refused['records'], before['records']);
      expect(refused['pendingApplyRetry'], isTrue);
      expect(refused['applyRefusals'], 1);
      expect(engine.status.value.lastError, isNull);
      for (final path in files.keys.where(
        (p) => p.startsWith('sync/drafts/'),
      )) {
        expect(remote.files[path], files[path]);
      }
      collection.rejectApply = false;
      await engine.syncNow();
      expect(
        jsonDecode(
          storage.values[starSyncStateKey]!,
        )['collectionStates']['drafts']['records'],
        contains('edit'),
      );
      engine.dispose();
    },
  );

  test('refused applies back off, warn on the fifth, and reset', () async {
    final remote = _Transport();
    final storage = _Storage();
    final collection = _Collection('drafts');
    final timers = <_TestTimer>[];
    final delays = <Duration>[];
    var allowed = true;
    final engine = StarSyncEngine(
      loginId: () => 'student',
      canSync: () => allowed,
      activityStore: GakujoActivityStore(secureStorage: storage),
      secureStorage: storage,
      transportFactory: (_) => remote,
      collections: [collection],
      timerFactory: (delay, callback) {
        delays.add(delay);
        final timer = _TestTimer(callback);
        timers.add(timer);
        return timer;
      },
    );
    await engine.setUpWithDrive(config);
    collection.rejectApply = true;
    for (var i = 0; i < 7; i++) {
      await engine.syncNow();
      expect(
        delays.last,
        Duration(seconds: [30, 60, 120, 240, 480, 600, 600][i]),
      );
      expect(engine.status.value.lastError == null, i < 4);
      final state = jsonDecode(storage.values[starSyncStateKey]!) as Map;
      expect(state['pendingLocalChange'], isTrue);
      expect(state['collectionStates']['drafts']['applyRefusals'], i + 1);
    }
    allowed = false;
    final lists = remote.lists;
    timers.last.fire();
    expect(remote.lists, lists);
    expect(delays.last, const Duration(minutes: 10));
    allowed = true;
    collection.rejectApply = false;
    await engine.syncNow();
    expect(timers.last.isActive, isFalse);
    final state = jsonDecode(storage.values[starSyncStateKey]!) as Map;
    expect(state['pendingLocalChange'], isFalse);
    expect(
      state['collectionStates']['drafts'].containsKey('pendingApplyRetry'),
      isFalse,
    );
    expect(engine.status.value.lastError, isNull);
    collection.rejectApply = true;
    await engine.syncNow();
    expect(delays.last, const Duration(seconds: 30));
    engine.dispose();
    expect(timers.last.isActive, isFalse);
  });

  test('unavailable drafts with remote changes are retried', () async {
    final remote = _Transport();
    final firstData = _Collection('report-drafts');
    final secondData = _Collection('report-drafts');
    final timers = <_TestTimer>[];
    StarSyncEngine make(_Collection data, {bool timed = false}) {
      final storage = _Storage();
      return StarSyncEngine(
        loginId: () => 'student',
        activityStore: GakujoActivityStore(secureStorage: storage),
        secureStorage: storage,
        transportFactory: (_) => remote,
        collections: [data],
        timerFactory: timed
            ? (delay, callback) {
                expect(delay, const Duration(seconds: 30));
                final timer = _TestTimer(callback);
                timers.add(timer);
                return timer;
              }
            : null,
      );
    }

    final first = make(firstData);
    final second = make(secondData, timed: true);
    await first.setUpWithDrive(config);
    await second.setUpWithDrive(config);
    firstData.entries = {'draft': 'remote'};
    await first.syncNow();
    secondData.entries = null;
    await second.syncNow();
    expect(timers, hasLength(1));
    expect(second.status.value.lastError, isNull);
    secondData.entries = {};
    final done = Completer<void>();
    var started = false;
    void listener() {
      if (second.status.value.syncing) started = true;
      if (started && !second.status.value.syncing && !done.isCompleted) {
        done.complete();
      }
    }

    second.status.addListener(listener);
    timers.single.fire();
    await done.future.timeout(const Duration(seconds: 5));
    second.status.removeListener(listener);
    expect(secondData.entries, {'draft': 'remote'});
    first.dispose();
    second.dispose();
  });

  test(
    'collection cap tombstones oldest entries with deterministic ties',
    () async {
      final remote = _Transport();
      final storage = _Storage();
      final collection = _Collection(
        'favorites',
        maxLive: 2,
        order: (value) => value as int,
      );
      final engine = StarSyncEngine(
        loginId: () => 'student',
        activityStore: GakujoActivityStore(secureStorage: storage),
        secureStorage: storage,
        transportFactory: (_) => remote,
        collections: [collection],
      );
      await engine.setUpWithDrive(config);
      collection.entries = {'a': 3, 'b': 3, 'c': 3, 'old': 1};
      await engine.syncNow();
      expect(collection.entries, {'a': 3, 'b': 3});
      final records = jsonDecode(
        storage.values[starSyncStateKey]!,
      )['collectionStates']['favorites']['records'];
      expect(records['c']['deleted'], isTrue);
      expect(records['old']['deleted'], isTrue);
      expect(records['c']['clock'], lessThan(records['old']['clock']));
      engine.dispose();
    },
  );

  test(
    'new device adopts remote settings and adds its own favorites',
    () async {
      final remote = _Transport();
      var settingsA = <String, Object?>{
        'messageExcludeKeywords': ['custom'],
      };
      var settingsB = <String, Object?>{
        'messageExcludeKeywords': <String>[],
        'notificationTopics': ['local-only'],
      };
      final favoritesA = _Collection('favorites')
        ..entries = {'a': 'A', 'shared': 'A'};
      final favoritesB = _Collection('favorites')
        ..entries = {'b': 'B', 'shared': 'B'};
      StarSyncEngine make(StarSyncCollection settings, _Collection favorites) {
        final storage = _Storage();
        return StarSyncEngine(
          loginId: () => 'student',
          activityStore: GakujoActivityStore(secureStorage: storage),
          secureStorage: storage,
          transportFactory: (_) => remote,
          collections: [settings, favorites],
        );
      }

      final a = make(
        StarSyncSettingsCollection(
          read: () async => Map.of(settingsA),
          apply: (values, {required basedOn, stillCurrent}) async {
            settingsA = Map.of(values);
            return true;
          },
        ),
        favoritesA,
      );
      final b = make(
        StarSyncSettingsCollection(
          read: () async => Map.of(settingsB),
          apply: (values, {required basedOn, stillCurrent}) async {
            settingsB = Map.of(values);
            return true;
          },
        ),
        favoritesB,
      );
      await a.setUpWithDrive(config);
      await b.setUpWithDrive(config);
      expect(settingsB['messageExcludeKeywords'], ['custom']);
      expect(settingsB['notificationTopics'], ['local-only']);
      expect(favoritesB.entries, {'a': 'A', 'b': 'B', 'shared': 'B'});
      await a.syncNow();
      expect(settingsA, settingsB);
      expect(favoritesA.entries, {'a': 'A', 'b': 'B', 'shared': 'B'});
      settingsB['messageExcludeKeywords'] = ['later'];
      await b.syncNow();
      await a.syncNow();
      expect(settingsA['messageExcludeKeywords'], ['later']);
      a.dispose();
      b.dispose();
    },
  );

  test('first settings sync retains explicitly restored edits', () async {
    final remote = _Transport();
    var valuesA = <String, Object?>{
      'messageExcludeKeywords': ['remote'],
    };
    var valuesB = <String, Object?>{
      'messageExcludeKeywords': ['restored'],
    };
    StarSyncSettingsCollection settings(
      Map<String, Object?> Function() read,
      void Function(Map<String, Object?>) write,
    ) => StarSyncSettingsCollection(
      read: () async => Map.of(read()),
      apply: (values, {required basedOn, stillCurrent}) async {
        write(Map.of(values));
        return true;
      },
    );
    StarSyncEngine make() {
      final storage = _Storage();
      return StarSyncEngine(
        loginId: () => 'student',
        activityStore: GakujoActivityStore(secureStorage: storage),
        secureStorage: storage,
        transportFactory: (_) => remote,
      );
    }

    final a = make();
    a.registerCollection(settings(() => valuesA, (value) => valuesA = value));
    await a.setUpWithDrive(config);
    final b = make();
    await b.setUpWithDrive(config);
    b.registerCollection(settings(() => valuesB, (value) => valuesB = value));
    await b.withBulkReplace(
      () async {},
      stars: false,
      collections: const {
        'settings': {'messageExcludeKeywords'},
      },
    );
    await b.syncNow();
    await a.syncNow();
    expect(valuesA['messageExcludeKeywords'], ['restored']);
    expect(valuesB['messageExcludeKeywords'], ['restored']);
    a.dispose();
    b.dispose();
  });

  test('failed collection apply does not create remote tombstones', () async {
    final remote = _Transport();
    final aData = _Collection('drafts');
    final bData = _Collection('drafts');
    StarSyncEngine make(_Collection collection) {
      final storage = _Storage();
      return StarSyncEngine(
        loginId: () => 'student',
        activityStore: GakujoActivityStore(secureStorage: storage),
        secureStorage: storage,
        transportFactory: (_) => remote,
        collections: [collection],
      );
    }

    final a = make(aData);
    final b = make(bData);
    await a.setUpWithDrive(config);
    await b.setUpWithDrive(config);
    aData.entries!['draft'] = 'remote';
    await a.syncNow();
    final before = Map<String, List<int>>.from(remote.files);
    bData.failApply = true;
    await b.syncNow();
    expect(b.status.value.lastError, contains('を同期できませんでした'));
    for (final path in before.keys.where((p) => p.startsWith('sync/drafts/'))) {
      expect(remote.files[path], before[path]);
    }
    bData.failApply = false;
    await b.syncNow();
    await a.syncNow();
    expect(aData.entries, {'draft': 'remote'});
    expect(bData.entries, {'draft': 'remote'});
    a.dispose();
    b.dispose();
  });

  group('report draft edit conflicts', () {
    const key = 'mbg-report-draft:v2:report';
    const early = 1794874800000;
    const late = early + 60 * 60 * 1000;

    Map<String, Object?> draft(String text, int? savedAt) => {
      'savedAt': ?savedAt,
      'title': 'Report',
      'url': 'https://gakujo.iess.niigata-u.ac.jp/report',
      'fields': [
        {'key': 'answer', 'value': text, 'kind': 'text'},
      ],
    };

    ({StarSyncEngine engine, _Collection data, _Storage storage}) make(
      _Transport remote, {
      bool timestamps = true,
    }) {
      final storage = _Storage();
      final data = _Collection(timestamps ? 'report-drafts' : 'notes');
      final engine = StarSyncEngine(
        loginId: () => 'student',
        activityStore: GakujoActivityStore(secureStorage: storage),
        secureStorage: storage,
        transportFactory: (_) => remote,
        collections: [
          if (timestamps)
            StarSyncReportDraftsCollection(
              read: data.readLocal,
              apply: data.applyLocal,
            )
          else
            data,
        ],
      );
      addTearDown(engine.dispose);
      return (engine: engine, data: data, storage: storage);
    }

    Map collectionState(_Storage storage, [String name = 'report-drafts']) =>
        jsonDecode(storage.values[starSyncStateKey]!)['collectionStates'][name];

    for (final scenario in [
      (
        name: 'older offline edit',
        local: early,
        remote: late,
        localWins: false,
      ),
      (name: 'newer offline edit', local: late, remote: early, localWins: true),
      (name: 'equal savedAt', local: late, remote: late, localWins: true),
      (
        name: 'missing local savedAt',
        local: null,
        remote: late,
        localWins: true,
      ),
      (
        name: 'missing remote savedAt',
        local: early,
        remote: null,
        localWins: true,
      ),
      (
        name: 'missing both savedAt',
        local: null,
        remote: null,
        localWins: true,
      ),
    ]) {
      test(
        '${scenario.name} converges without re-uploading stale text',
        () async {
          final remote = _Transport();
          final a = make(remote);
          final b = make(remote);
          await a.engine.setUpWithDrive(config);
          a.data.entries = {key: draft('initial', early - 1)};
          await a.engine.syncNow();
          await b.engine.setUpWithDrive(config);
          b.data.entries = {key: draft('offline B', scenario.local)};
          a.data.entries = {key: draft('synced A', scenario.remote)};
          await a.engine.syncNow();
          final remoteRecord = collectionState(a.storage)['records'][key];
          final localRecord = collectionState(b.storage)['records'][key];
          expect(remoteRecord['clock'], greaterThan(localRecord['clock']));

          await b.engine.syncNow();
          final expected = {
            key: scenario.localWins
                ? draft('offline B', scenario.local)
                : draft('synced A', scenario.remote),
          };
          expect(b.data.entries, expected);
          if (scenario.localWins) {
            expect(
              collectionState(b.storage)['records'][key]['clock'],
              greaterThan(remoteRecord['clock']),
            );
          } else {
            expect(collectionState(b.storage)['records'][key], remoteRecord);
          }
          final deviceId = jsonDecode(
            b.storage.values[starSyncStateKey]!,
          )['deviceId'];
          final path = 'sync/report-drafts/$deviceId';
          final uploaded = List<int>.of(remote.files[path]!);
          await a.engine.syncNow();
          await b.engine.syncNow();
          await a.engine.syncNow();
          expect(a.data.entries, expected);
          expect(b.data.entries, expected);
          expect(remote.files[path], uploaded);
          expect(
            collectionState(a.storage)['records'],
            collectionState(b.storage)['records'],
          );
        },
      );
    }

    test(
      'first sync applies a newer remote draft over an older local one',
      () async {
        final remote = _Transport();
        final a = make(remote);
        final b = make(remote);
        await a.engine.setUpWithDrive(config);
        a.data.entries = {key: draft('synced A', late)};
        await a.engine.syncNow();
        b.data.entries = {key: draft('offline B', early)};
        await b.engine.setUpWithDrive(config);
        await a.engine.syncNow();
        expect(b.data.entries, a.data.entries);
        expect(b.data.entries, {key: draft('synced A', late)});
      },
    );

    test(
      'an observed remote timestamp does not veto a later local edit',
      () async {
        final remote = _Transport();
        final a = make(remote);
        final b = make(remote);
        await a.engine.setUpWithDrive(config);
        a.data.entries = {key: draft('synced A', late)};
        await a.engine.syncNow();
        await b.engine.setUpWithDrive(config);
        b.data.entries = {key: draft('later local edit', early)};
        await b.engine.syncNow();
        await a.engine.syncNow();
        expect(a.data.entries, {key: draft('later local edit', early)});
        expect(b.data.entries, a.data.entries);
      },
    );

    test('bulk restore keeps its priority over a newer remote draft', () async {
      final remote = _Transport();
      final a = make(remote);
      final b = make(remote);
      await a.engine.setUpWithDrive(config);
      await b.engine.setUpWithDrive(config);
      a.data.entries = {key: draft('synced A', late)};
      await a.engine.syncNow();
      await b.engine.withBulkReplace(
        () async => b.data.entries = {key: draft('restored B', early)},
        stars: false,
        collections: const {'report-drafts': null},
      );
      await b.engine.syncNow();
      await a.engine.syncNow();
      expect(a.data.entries, {key: draft('restored B', early)});
      expect(b.data.entries, a.data.entries);
    });

    test('a concurrent local edit rejects apply and is retried', () async {
      final remote = _Transport();
      final a = make(remote);
      final b = make(remote);
      await a.engine.setUpWithDrive(config);
      a.data.entries = {key: draft('initial', early - 1)};
      await a.engine.syncNow();
      await b.engine.setUpWithDrive(config);
      final before = collectionState(b.storage)['records'];
      final deviceId = jsonDecode(
        b.storage.values[starSyncStateKey]!,
      )['deviceId'];
      final path = 'sync/report-drafts/$deviceId';
      final uploaded = List<int>.of(remote.files[path]!);
      b.data.entries = {key: draft('offline B', early)};
      a.data.entries = {key: draft('synced A', late)};
      await a.engine.syncNow();
      b.data.rejectApply = true;
      await b.engine.syncNow();
      expect(b.data.entries, {key: draft('offline B', early)});
      expect(collectionState(b.storage)['records'], before);
      expect(collectionState(b.storage)['pendingApplyRetry'], isTrue);
      expect(remote.files[path], uploaded);

      b.data.rejectApply = false;
      b.data.entries = {key: draft('concurrent B', late + 1)};
      await b.engine.syncNow();
      await a.engine.syncNow();
      expect(a.data.entries, {key: draft('concurrent B', late + 1)});
      expect(b.data.entries, a.data.entries);
      expect(collectionState(b.storage)['pendingApplyRetry'], isNull);
    });

    test('only the remote clock winner can suppress a local edit', () async {
      final remote = _Transport();
      final a = make(remote);
      final b = make(remote);
      final c = make(remote);
      await a.engine.setUpWithDrive(config);
      a.data.entries = {key: draft('initial', early - 1)};
      await a.engine.syncNow();
      await b.engine.setUpWithDrive(config);
      a.data.entries = {key: draft('superseded A', late + 1)};
      await a.engine.syncNow();
      await c.engine.setUpWithDrive(config);
      c.data.entries = {key: draft('clock winner C', early)};
      await c.engine.syncNow();
      expect(
        collectionState(c.storage)['records'][key]['clock'],
        greaterThan(collectionState(a.storage)['records'][key]['clock']),
      );
      b.data.entries = {key: draft('offline B', late)};
      await b.engine.syncNow();
      await a.engine.syncNow();
      await c.engine.syncNow();
      expect(a.data.entries, {key: draft('offline B', late)});
      expect(b.data.entries, a.data.entries);
      expect(c.data.entries, a.data.entries);
    });

    for (final deletion in ['local', 'remote']) {
      test('$deletion deletion keeps the clock rule', () async {
        final remote = _Transport();
        final a = make(remote);
        final b = make(remote);
        await a.engine.setUpWithDrive(config);
        a.data.entries = {key: draft('initial', early - 1)};
        await a.engine.syncNow();
        await b.engine.setUpWithDrive(config);
        a.data.entries = deletion == 'remote'
            ? {}
            : {key: draft('synced A', late)};
        b.data.entries = deletion == 'local'
            ? {}
            : {key: draft('offline B', early)};
        await a.engine.syncNow();
        await b.engine.syncNow();
        await a.engine.syncNow();
        expect(
          a.data.entries,
          deletion == 'local' ? isEmpty : {key: draft('offline B', early)},
        );
        expect(b.data.entries, a.data.entries);
      });
    }

    test('collections without edit timestamps keep the clock rule', () async {
      final remote = _Transport();
      final a = make(remote, timestamps: false);
      final b = make(remote, timestamps: false);
      await a.engine.setUpWithDrive(config);
      a.data.entries = {key: draft('initial', early - 1)};
      await a.engine.syncNow();
      await b.engine.setUpWithDrive(config);
      b.data.entries = {key: draft('offline B', early)};
      a.data.entries = {key: draft('synced A', late)};
      await a.engine.syncNow();
      await b.engine.syncNow();
      await a.engine.syncNow();
      expect(a.data.entries, {key: draft('offline B', early)});
      expect(b.data.entries, a.data.entries);
      expect(
        collectionState(a.storage, 'notes')['records'],
        collectionState(b.storage, 'notes')['records'],
      );
    });
  });

  test('concurrent collection edits converge and cache remote files', () async {
    final remote = _Transport();
    final ca = _Collection('drafts');
    final cb = _Collection('drafts');
    StarSyncEngine make(_Collection collection) {
      final storage = _Storage();
      return StarSyncEngine(
        loginId: () => 'student',
        activityStore: GakujoActivityStore(secureStorage: storage),
        secureStorage: storage,
        transportFactory: (_) => remote,
        collections: [collection],
      );
    }

    final a = make(ca);
    final b = make(cb);
    await a.setUpWithDrive(config);
    await b.setUpWithDrive(config);
    ca.entries!['key'] = 'A';
    cb.entries!['key'] = 'B';
    await a.syncNow();
    await b.syncNow();
    await a.syncNow();
    await b.syncNow();
    expect(ca.entries, cb.entries);
    final gets = Map<String, int>.of(remote.gets);
    await b.syncNow();
    for (final path in gets.keys.where(
      (path) => path.startsWith('sync/drafts/'),
    )) {
      expect(remote.gets[path], gets[path]);
    }
  });

  test(
    'collection failure leaves star sync and other collections working',
    () async {
      final remote = _Transport();
      final storage = _Storage();
      final broken = _Collection('broken')..fail = true;
      final good = _Collection('good')..entries!['key'] = true;
      final activity = GakujoActivityStore(secureStorage: storage);
      final engine = StarSyncEngine(
        loginId: () => 'student',
        activityStore: activity,
        secureStorage: storage,
        transportFactory: (_) => remote,
        collections: [broken, good],
      );
      await engine.setUpWithDrive(config);
      await activity.upsertStarredMessage(
        GakujoStarredMessage(
          keijitype: '1',
          genrecd: '2',
          seqNo: '3',
          title: 'star',
          starredAt: DateTime.utc(2026),
        ),
      );
      await engine.syncNow();
      expect(engine.status.value.lastError, isNotNull);
      expect(
        remote.files.keys.any((path) => path.startsWith('sync/good/')),
        isTrue,
      );
      expect((await activity.loadStarredMessages()).single.title, 'star');
    },
  );

  test('reset removes registered collection files', () async {
    final remote = _Transport();
    final storage = _Storage();
    final collection = _Collection('drafts');
    final engine = StarSyncEngine(
      loginId: () => 'student',
      activityStore: GakujoActivityStore(secureStorage: storage),
      secureStorage: storage,
      transportFactory: (_) => remote,
      collections: [collection],
    );
    await engine.setUpWithDrive(config);
    remote.files['sync/drafts/old-device'] = [1];
    remote.files['sync/appearance/old-device'] = [2];
    remote.files['mbg-gakujo-handoff.v1.json'] = [7, 8, 9];
    await engine.resetRemoteWithDrive();
    expect(remote.files.containsKey('sync/drafts/old-device'), isFalse);
    expect(remote.files.containsKey('sync/appearance/old-device'), isFalse);
    expect(remote.files['mbg-gakujo-handoff.v1.json'], [7, 8, 9]);
  });

  test('collection documents from another account are skipped', () async {
    final remote = _Transport();
    final ca = _Collection('drafts')..entries!['secret'] = 'value';
    final cb = _Collection('drafts');
    StarSyncEngine make(String account, _Collection collection) {
      final storage = _Storage();
      return StarSyncEngine(
        loginId: () => account,
        activityStore: GakujoActivityStore(secureStorage: storage),
        secureStorage: storage,
        transportFactory: (_) => remote,
        collections: [collection],
      );
    }

    await make('first', ca).setUpWithDrive(config);
    final b = make('second', cb);
    await b.setUpWithDrive(config);
    expect((await b.syncNow()).skippedFiles, 2);
    expect(cb.entries, isEmpty);
  });
}
