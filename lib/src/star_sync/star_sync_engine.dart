import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../gakujo_activity_store.dart';
import '../secure_storage_factory.dart';
import '../secure_storage_transaction.dart';
import 'star_sync_collections.dart';
import 'star_sync_config.dart';
import 'star_sync_crypto.dart';
import 'star_sync_document.dart';
import 'star_sync_google_auth.dart';
import 'star_sync_google_drive_transport.dart';
import 'star_sync_quota_meter.dart';
import 'star_sync_transport.dart';

const starSyncConfigKey = 'more_better_gakujo_star_sync_config';
const starSyncStateKey = 'more_better_gakujo_star_sync_state';
const _keyringPath = 'stars/keyring.json';
const _deviceDirectory = 'stars/devices';
const _backupDirectory = 'backups';
const _legacyAppearance = 'appearance';
const _collectionMaxBytes = 8 * 1024 * 1024;
const _clearCollectionsKey = '\u0000collection-snapshot';
const starSyncPendingDraftClearKey = 'more_better_gakujo_pending_draft_clear';
const _deferredDraftClearKey = '\u0000draft-clear-before';
const _starCommitRecoveryMessage =
    'スターの保存状態を確認できないため、同期を停止しました。同期を無効にしてから設定し直してください。';

class _CollectionTooLarge implements Exception {}
class _CollectionCommitUncertain implements Exception {}
class _AutomaticBackupCancelled implements Exception {}

String _collectionLabels(Iterable<String> names) =>
    names.map((name) => starSyncCollectionLabels[name] ?? name).join('・');

/// [opened] is the student opening the starred list: it runs at once like
/// [manual], but keeps to the cooldown and the automatic quota.
enum StarSyncTrigger { localChange, startup, resume, opened, manual }

enum StarSyncDriveSetup { created, needsLegacyReset }

class StarSyncAccountRequiredException implements Exception {
  const StarSyncAccountRequiredException();
}

class StarSyncActiveAccountRequiredException implements Exception {
  const StarSyncActiveAccountRequiredException();
}

class StarSyncAccountMismatchException implements Exception {
  const StarSyncAccountMismatchException();
}

class StarSyncSetupRaceException extends StateError {
  StarSyncSetupRaceException() : super('Keyring changed during reset');
}

typedef _StarMerge = ({
  List<GakujoStarredMessage> next,
  Map<String, StarSyncRecord> records,
  int clock,
  bool changed,
});

class _AccountChanged implements Exception {
  const _AccountChanged();
}

class StarSyncKeyringMismatchException implements Exception {
  const StarSyncKeyringMismatchException();
}

class StarSyncStatusSnapshot {
  const StarSyncStatusSnapshot({
    this.enabled = false,
    this.status = StarSyncStatus.disabled,
    this.lastSyncAt,
    this.lastError,
    this.syncing = false,
    this.cooldownUntil,
    this.googleQuotaUsed = 0,
    this.googleQuotaSoftLimited = false,
    this.googleQuotaHardLimited = false,
    this.activeAccountUnknown = false,
  });
  final bool enabled;
  final StarSyncStatus status;
  final DateTime? lastSyncAt;
  final String? lastError;
  final bool syncing;
  final DateTime? cooldownUntil;
  final int googleQuotaUsed;
  final bool googleQuotaSoftLimited;
  final bool googleQuotaHardLimited;
  final bool activeAccountUnknown;
}

class StarSyncResult {
  const StarSyncResult({
    this.localChanged = false,
    this.skippedFiles = 0,
    this.devices = 0,
  });
  final bool localChanged;
  final int skippedFiles;
  final int devices;
}

class StarSyncDeviceInfo {
  const StarSyncDeviceInfo({
    required this.deviceId,
    this.lastModified,
    required this.isThisDevice,
  });
  final String deviceId;
  final DateTime? lastModified;
  final bool isThisDevice;
}

class StarSyncBackupInfo {
  const StarSyncBackupInfo({
    required this.deviceId,
    this.lastModified,
    required this.isThisDevice,
  });
  final String deviceId;
  final DateTime? lastModified;
  final bool isThisDevice;
}

class StarSyncState {
  StarSyncState({
    required this.deviceId,
    required this.dataKey,
    required this.keyId,
    this.boundAccount,
    this.clock = 0,
    Map<String, StarSyncRecord>? records,
    Map<String, dynamic>? remoteCache,
    Map<String, dynamic>? collectionStates,
    Set<String>? disabledCollections,
    Map<String, DateTime>? retiredKeyIds,
    this.lastUploadedHash,
    this.lastSyncAt,
    this.lastBackupUploadAt,
    this.lastError,
    this.status = StarSyncStatus.ok,
    this.pendingBulkReplace = false,
    this.pendingBulkReplaceStarIds,
    this.pendingStarCommit = false,
    Map<String, String>? pendingLocalClear,
    this.keyringEtag,
    this.pendingLocalChange = false,
    this.localReviewRequired = false,
    this.identityGapOnly = false,
    this.cooldownUntil,
    this.serverFailures = 0,
    this.backgroundDate,
    this.backgroundCount = 0,
  }) : records = records ?? {},
       remoteCache = remoteCache ?? {},
       collectionStates = collectionStates ?? {},
       disabledCollections = disabledCollections ?? {},
       retiredKeyIds = retiredKeyIds ?? {},
       pendingLocalClear = pendingLocalClear ?? {};
  final String deviceId;
  String dataKey;
  String keyId;
  final String? boundAccount;
  int clock;
  Map<String, StarSyncRecord> records;
  Map<String, dynamic> remoteCache;
  Map<String, dynamic> collectionStates;
  Set<String> disabledCollections;
  Map<String, DateTime> retiredKeyIds;
  String? lastUploadedHash;
  DateTime? lastSyncAt;
  DateTime? lastBackupUploadAt;
  String? lastError;
  StarSyncStatus status;
  bool pendingBulkReplace;
  Set<String>? pendingBulkReplaceStarIds;
  bool pendingStarCommit;
  Map<String, String> pendingLocalClear;
  String? keyringEtag;
  bool pendingLocalChange;
  bool localReviewRequired;
  bool identityGapOnly;
  DateTime? cooldownUntil;
  int serverFailures;
  String? backgroundDate;
  int backgroundCount;

  Map<String, Object?> toJson() => {
    'deviceId': deviceId,
    'dataKey': dataKey,
    'keyId': keyId,
    'boundAccount': boundAccount,
    'clock': clock,
    'records': records.map((key, value) => MapEntry(key, value.toJson())),
    'remoteCache': remoteCache,
    'collectionStates': collectionStates,
    'disabledCollections': disabledCollections.toList(),
    'retiredKeyIds': retiredKeyIds.map(
      (key, value) => MapEntry(key, value.toIso8601String()),
    ),
    'lastUploadedHash': lastUploadedHash,
    'lastSyncAt': lastSyncAt?.toIso8601String(),
    'lastBackupUploadAt': lastBackupUploadAt?.toIso8601String(),
    'lastError': lastError,
    'status': status.name,
    'pendingBulkReplace': pendingBulkReplace,
    'pendingBulkReplaceStarIds': pendingBulkReplaceStarIds?.toList(),
    if (pendingStarCommit) 'pendingStarCommit': true,
    'pendingLocalClear': pendingLocalClear,
    'keyringEtag': keyringEtag,
    'pendingLocalChange': pendingLocalChange,
    'localReviewRequired': localReviewRequired,
    'identityGapOnly': identityGapOnly,
    'cooldownUntil': cooldownUntil?.toIso8601String(),
    'serverFailures': serverFailures,
    'backgroundDate': backgroundDate,
    'backgroundCount': backgroundCount,
  };

  factory StarSyncState.fromJson(Map<String, dynamic> json) {
    final records = <String, StarSyncRecord>{};
    (json['records'] as Map<String, dynamic>).forEach((key, value) {
      final record = StarSyncRecord.fromJson(value, id: key);
      if (record != null) records[key] = record;
    });
    return StarSyncState(
      deviceId: json['deviceId'] as String,
      dataKey: json['dataKey'] as String,
      keyId: json['keyId'] as String,
      boundAccount: json['boundAccount'] as String?,
      clock: json['clock'] as int,
      records: records,
      remoteCache: Map<String, dynamic>.from(json['remoteCache'] as Map),
      collectionStates: Map<String, dynamic>.from(
        json['collectionStates'] as Map? ?? {},
      )..remove(_legacyAppearance),
      disabledCollections: (json['disabledCollections'] as List? ?? [])
          .whereType<String>()
          .where((name) => name != _legacyAppearance)
          .toSet(),
      retiredKeyIds: {
        for (final entry in (json['retiredKeyIds'] as Map? ?? {}).entries)
          if (entry.key is String &&
              entry.value is String &&
              DateTime.tryParse(entry.value as String) != null)
            entry.key as String: DateTime.parse(entry.value as String),
      },
      lastUploadedHash: json['lastUploadedHash'] as String?,
      lastSyncAt: DateTime.tryParse(json['lastSyncAt'] as String? ?? ''),
      lastBackupUploadAt: DateTime.tryParse(
        json['lastBackupUploadAt'] as String? ?? '',
      ),
      lastError: json['lastError'] as String?,
      status: StarSyncStatus.values.byName(
        (json['status'] == 'needsPairingCode' || json['status'] == 'needsPassphrase')
            ? 'needsLegacyReset' : json['status'] as String,
      ),
      pendingBulkReplace: json['pendingBulkReplace'] as bool? ?? false,
      pendingBulkReplaceStarIds: (json['pendingBulkReplaceStarIds'] as List?)
          ?.whereType<String>()
          .toSet(),
      pendingStarCommit: json['pendingStarCommit'] == true,
      pendingLocalClear: {
        if (json['pendingLocalClear'] is Map)
          for (final entry in (json['pendingLocalClear'] as Map).entries)
            if (entry.key is String && entry.value is String)
              entry.key as String: entry.value as String,
      },
      keyringEtag: json['keyringEtag'] as String?,
      pendingLocalChange: json['pendingLocalChange'] as bool? ?? false,
      localReviewRequired:
          json['localReviewRequired'] as bool? ??
          (json['status'] == 'accountMismatch'),
      identityGapOnly: json['identityGapOnly'] as bool? ?? false,
      cooldownUntil: DateTime.tryParse(json['cooldownUntil'] as String? ?? ''),
      serverFailures: json['serverFailures'] as int? ?? 0,
      backgroundDate: json['backgroundDate'] as String?,
      backgroundCount: json['backgroundCount'] as int? ?? 0,
    );
  }
}

String? starSyncAccountHash(String? loginId) {
  final id = loginId?.trim();
  if (id == null || id.isEmpty) return null;
  return base64UrlEncode(
    sha256.convert(utf8.encode('mbg-star-account:$id')).bytes,
  );
}

class StarSyncEngine {
  StarSyncEngine({
    required this.activityStore,
    FlutterSecureStorage? secureStorage,
    StarSyncTransport Function(StarSyncConfig)? transportFactory,
    StarSyncTransport Function()? googleDriveTransport,
    this.setupGuard,
    DateTime Function()? now,
    Random? random,
    Future<void> Function(Duration)? delay,
    Timer Function(Duration, void Function())? timerFactory,
    StarSyncQuotaMeter? quotaMeter,
    this.loginId,
    this.accountHash,
    this.canSync,
    this.beforeSync,
    this.canUploadAutomaticBackup,
    this.onLocalStarsChanged,
    this.clearDraftsBefore,
    List<StarSyncCollection> collections = const [],
  }) : _collections = List.of(collections),
       _storage = secureStorage ?? SecureStorageFactory.create(),
       _transportFactory =
           transportFactory ??
           ((config) => _defaultTransport(config, googleDriveTransport)),
       _now = now ?? DateTime.now,
       _random = random ?? Random(),
       _delay = delay ?? Future<void>.delayed,
       _timerFactory = timerFactory ?? Timer.new,
       _quotaMeter =
           quotaMeter ??
           (secureStorage == null
               ? StarSyncQuotaMeter.shared
               : StarSyncQuotaMeter(storage: secureStorage, now: now)) {
    _quotaMeter.usage.addListener(_quotaChanged);
  }

  final GakujoActivityStore activityStore;
  final List<StarSyncCollection> _collections;

  bool collectionEnabled(String name) =>
      _collections.any((item) => item.name == name) &&
      !(_state?.disabledCollections.contains(name) ?? false);

  Future<void> setCollectionEnabled(String name, bool enabled) =>
      _queue.run(() async {
        final state = _state;
        if (state == null || !_collections.any((item) => item.name == name)) {
          throw StateError('Collection is unavailable');
        }
        if (enabled &&
            (state.collectionStates[name] as Map?)?['pendingLocalCommit'] == true) {
          throw StateError('保存を復元できなかったため、同期を再設定してください');
        }
        final previous = Set<String>.of(state.disabledCollections);
        if (enabled) {
          state.disabledCollections.remove(name);
        } else {
          state.disabledCollections.add(name);
        }
        try {
          await _saveState();
          _scheduleApplyRetry(state);
        } on Object {
          state.disabledCollections = previous;
          rethrow;
        }
      });

  void registerCollection(StarSyncCollection collection) {
    if (!RegExp(r'^[a-z0-9-]+$').hasMatch(collection.name) ||
        _collections.any((item) => item.name == collection.name)) {
      throw ArgumentError('Invalid or duplicate collection name');
    }
    _collections.add(collection);
  }

  final FlutterSecureStorage _storage;
  final StarSyncQuotaMeter _quotaMeter;
  final StarSyncTransport Function(StarSyncConfig) _transportFactory;
  final void Function() Function(StarSyncConfig)? setupGuard;
  final DateTime Function() _now;
  final Random _random;
  final Future<void> Function(Duration) _delay;
  final Timer Function(Duration, void Function()) _timerFactory;
  Completer<void>? _backgroundWake;
  final String? Function()? loginId;
  final String? Function()? accountHash;
  final bool Function()? canSync;

  /// Awaited before each sync run, so a run that a timer starts cannot use the
  /// Google account before the app has finished restoring it.
  final Future<void> Function()? beforeSync;
  // Independent of collection sync; read again after automatic-backup waits.
  final bool Function()? canUploadAutomaticBackup;
  final void Function()? onLocalStarsChanged;
  final Future<bool> Function(DateTime)? clearDraftsBefore;
  final StorageOperationQueue _queue = StorageOperationQueue();
  final StorageOperationQueue _setupQueue = StorageOperationQueue();
  final ValueNotifier<StarSyncStatusSnapshot> _status = ValueNotifier(
    const StarSyncStatusSnapshot(),
  );
  ValueListenable<StarSyncStatusSnapshot> get status => _status;
  StarSyncConfig? _config;
  StarSyncConfig? get config => _config;
  StarSyncState? _state;
  Future<StarSyncResult>? _running;
  bool _followUp = false;
  bool _unsentEdit = false;
  StarSyncTrigger _followUpTrigger = StarSyncTrigger.localChange;
  StarSyncTrigger? _wakeTrigger;
  Timer? _timer;
  Timer? _cooldownTimer;
  Timer? _applyRetryTimer;
  Timer? _quotaTimer;
  int _quotaRetryGeneration = 0;
  int _quotaRetryEstimate = 100;
  Future<List<int>> Function()? _pendingAutomaticBackup;
  bool _disposed = false;
  int _accountGeneration = 0;
  int _gapLocalChangeGeneration = 0;
  int get accountGeneration => _accountGeneration;

  static StarSyncTransport _defaultTransport(
    StarSyncConfig config,
    StarSyncTransport Function()? googleDriveTransport,
  ) => googleDriveTransport?.call() ??
      (throw StateError('Google Drive transport is not configured'));

  Future<T> runAccountChange<T>(Future<T> Function() change) =>
      _queue.runExclusive(() async {
        _accountGeneration++;
        final state = _config == null ? null : _state;
        final wasReviewRequired = state?.localReviewRequired ?? false;
        final wasIdentityGapOnly = state?.identityGapOnly ?? false;
        final gapLocalChangeGeneration = _gapLocalChangeGeneration;
        if (state != null) {
          state.localReviewRequired = true;
          if (!wasReviewRequired) state.identityGapOnly = false;
          try {
            await _saveState();
          } on Object {
            if (gapLocalChangeGeneration == _gapLocalChangeGeneration) {
              state.localReviewRequired = wasReviewRequired;
              state.identityGapOnly = wasIdentityGapOnly;
            }
            rethrow;
          }
        }
        try {
          return await change();
        } finally {
          if (state != null) {
            final current = _currentAccount();
            if (current != null && current == state.boundAccount) {
              if (!wasReviewRequired &&
                  gapLocalChangeGeneration == _gapLocalChangeGeneration) {
                state.localReviewRequired = false;
                state.identityGapOnly = false;
                try {
                  await _saveState();
                } on Object {
                  state.localReviewRequired = true;
                }
              } else if (state.identityGapOnly) {
                await _resolveIdentityGap(state);
              }
            } else {
              if (current != null ||
                  gapLocalChangeGeneration != _gapLocalChangeGeneration) {
                state.identityGapOnly = false;
              } else if (!wasReviewRequired) {
                state.identityGapOnly = true;
              }
              try {
                await _saveState();
              } on Object {
                state.identityGapOnly = false;
                try {
                  await _saveState();
                } on Object {
                  // Keep the in-memory review requirement if saving fails.
                }
              }
            }
          }
        }
      });

  bool isBoundAccountCurrent({
    required String expectedAccount,
    required int expectedGeneration,
  }) =>
      _accountGeneration == expectedGeneration &&
      _currentAccount() == expectedAccount &&
      _state?.boundAccount == expectedAccount &&
      _config != null;

  Future<T> runBoundToAccount<T>({
    required String expectedAccount,
    required int expectedGeneration,
    required Future<T> Function() action,
  }) => _queue.runExclusive(() async {
    if (!isBoundAccountCurrent(
      expectedAccount: expectedAccount,
      expectedGeneration: expectedGeneration,
    )) {
      throw const StarSyncAccountMismatchException();
    }
    return action();
  });

  Future<void> resetInMemory() => _queue.run(() async {
    pauseTimers();
    _config = null;
    _state = null;
    _publish();
  });

  Future<void> load() => _queue.run(() async {
    try {
      await _quotaMeter.currentUsage();
    } on Object catch (error) {
      debugPrint('Star sync quota record unavailable: ${error.runtimeType}');
    }
    final config = await _storage.read(key: starSyncConfigKey);
    final state = await _storage.read(key: starSyncStateKey);
    try {
      if (config == null && state == null) {
        return;
      }
      if (config == null) throw const FormatException();
      final configJson = jsonDecode(config) as Map<String, dynamic>;
      if (configJson['backend'] != 'googleDrive') {
        _config = null;
        _state = null;
        for (final key in [starSyncConfigKey, starSyncStateKey]) {
          try {
            await _storage.delete(key: key);
          } on Object catch (error) {
            debugPrint('Could not delete retired sync data: ${error.runtimeType}');
          }
        }
        _publish();
        return;
      }
      final parsedConfig = StarSyncConfig.fromJson(configJson);
      if (state == null) throw const FormatException();
      final stateJson = jsonDecode(state) as Map<String, dynamic>;
      final parsedState = StarSyncState.fromJson(stateJson);
      _config = parsedConfig;
      _state = parsedState;
      if (parsedState.pendingStarCommit) _publish();
      try {
        final legacy =
            (parsedState.collectionStates['report-drafts']
                as Map?)?['clearBefore'];
        if (legacy is String) {
          await _recordDraftClear(legacy);
          final drafts = Map<String, dynamic>.from(
            parsedState.collectionStates['report-drafts'] as Map,
          );
          drafts.remove('clearBefore');
          parsedState.collectionStates['report-drafts'] = drafts;
          await _saveState();
        }
        if (!await _accountMatches(parsedState)) return;
        await _finishPendingLocalClear();
      } on Object {
        return;
      }
      _scheduleCooldown(parsedState);
      _scheduleApplyRetry(parsedState);
      _publish();
    } catch (_) {
      _config = null;
      _state = null;
      await _storage.delete(key: starSyncConfigKey);
      await _storage.delete(key: starSyncStateKey);
      _status.value = const StarSyncStatusSnapshot(
        lastError: '同期設定を読み込めませんでした',
      );
    }
  });

  void _publish({bool syncing = false}) {
    final state = _state;
    final pendingStarCommit = state?.pendingStarCommit == true;
    _status.value = StarSyncStatusSnapshot(
      enabled: _config != null && state != null,
      activeAccountUnknown: accountHash != null && _currentAccount() == null,
      status: pendingStarCommit
          ? StarSyncStatus.error
          : state?.status ?? StarSyncStatus.disabled,
      lastSyncAt: state?.lastSyncAt,
      lastError: pendingStarCommit
          ? _starCommitRecoveryMessage
          : state?.lastError,
      syncing: syncing,
      cooldownUntil: state?.cooldownUntil,
      googleQuotaUsed: _quotaMeter.usage.value,
      googleQuotaSoftLimited:
          _quotaMeter.usage.value + 100 > starSyncGoogleSoftLimit,
      googleQuotaHardLimited:
          _quotaMeter.usage.value >= starSyncGoogleHardLimit,
    );
  }

  void _quotaChanged() {
    if (!_disposed) _publish(syncing: _status.value.syncing);
  }

  Future<bool> _allowsAutomaticQuota(int estimate) async {
    try {
      return await _quotaMeter.allowsAutomatic(estimate);
    } on Object catch (error, stackTrace) {
      developer.log(
        'Failed to check star sync automatic quota',
        name: 'MoreBetterGakujo',
        error: error,
        stackTrace: stackTrace,
      );
      return false;
    }
  }

  Future<void> _scheduleQuotaRetry([int estimate = 100]) async {
    _quotaTimer?.cancel();
    _quotaRetryEstimate = max(_quotaRetryEstimate, estimate);
    final generation = ++_quotaRetryGeneration;
    // Retry once enough of the rolling 24-hour usage has expired, spread by
    // up to 30 minutes so devices do not return together.
    var delay = const Duration(minutes: 15);
    try {
      final wait = await _quotaMeter.timeUntilAutomaticAllowed(
        _quotaRetryEstimate,
      );
      delay = wait + Duration(milliseconds: _random.nextInt(1800001));
    } on Object catch (error, stackTrace) {
      developer.log(
        'Failed to compute star sync quota retry time',
        name: 'MoreBetterGakujo',
        error: error,
        stackTrace: stackTrace,
      );
    }
    if (_disposed || generation != _quotaRetryGeneration) return;
    _quotaTimer = _timerFactory(delay, () {
      _quotaRetryEstimate = 100;
      if (_disposed) return;
      // A pending backup does not depend on the message-stars feature.
      final backup = _pendingAutomaticBackup;
      if (backup != null) {
        unawaited(
          uploadAutomaticBackupIfDue(backup).catchError((Object _) => false),
        );
      }
      if (canSync?.call() == false) return;
      unawaited(
        _startSync(StarSyncTrigger.localChange)
            .catchError((Object _) => const StarSyncResult()),
      );
    });
  }

  Future<void> _saveState() => _storage.write(
    key: starSyncStateKey,
    value: jsonEncode(_state!.toJson()),
  );

  Future<void> _finishPendingLocalClear() async {
    final state = _state!;
    if (state.pendingStarCommit || state.pendingLocalClear.isEmpty) return;
    final pending = Map<String, String>.of(state.pendingLocalClear);
    try {
      final deferredDraftClear = pending[_deferredDraftClearKey];
      if (deferredDraftClear != null) {
        await _recordDraftClear(deferredDraftClear);
        pending.remove(_deferredDraftClearKey);
        state.pendingLocalClear = Map.of(pending);
        await _saveState();
      }
      final encodedCollections = pending[_clearCollectionsKey];
      if (encodedCollections != null) {
        final snapshots = Map<String, dynamic>.from(
          jsonDecode(encodedCollections) as Map,
        );
        // An interrupted setup from an older version may still include a theme.
        snapshots.remove(_legacyAppearance);
        for (final entry in snapshots.entries.toList()) {
          final matches = _collections.where((item) => item.name == entry.key);
          if (matches.length != 1 || entry.value is! Map) {
            throw StateError('Collection clear is unavailable');
          }
          final collection = matches.single;
          final current = await collection.readLocal();
          if (current == null) {
            throw StateError('Collection clear is unavailable');
          }
          if (_currentAccount() != state.boundAccount) {
            throw const _AccountChanged();
          }
          final snapshot = Map<String, Object?>.from(entry.value as Map);
          if (!await collection.applyLocal(
            collection.clearSnapshot(current, snapshot),
            basedOn: current,
            stillCurrent: _writeGuard(state),
          )) {
            throw StateError('Collection changed during clear');
          }
          snapshots.remove(entry.key);
          pending[_clearCollectionsKey] = jsonEncode(snapshots);
          state.pendingLocalClear = Map.of(pending);
          await _saveState();
        }
      }
      final clearGuard = _writeGuard(state);
      await activityStore.transformStarredMessages<void>(
        (current) async => (
          next: current
              .where(
                (star) => pending[star.id] != star.starredAt.toIso8601String(),
              )
              .toList(),
          result: null,
        ),
        beforeWrite: () => _assertWriteCurrent(clearGuard),
      );
      state.pendingLocalClear = {};
      if (state.lastError == '端末内のスターを消去できませんでした') {
        state.status = StarSyncStatus.ok;
        state.lastError = null;
      }
      await _saveState();
      _publish();
    } on StarSyncAccountMismatchException {
      state.pendingLocalClear = pending;
      await _accountMatches(state);
      rethrow;
    } on Object {
      state.pendingLocalClear = pending;
      state.status = StarSyncStatus.error;
      state.lastError = '端末内のスターを消去できませんでした';
      try {
        await _saveState();
      } on Object {
        // The persisted pending snapshot remains set if saving fails.
      }
      _publish();
      rethrow;
    }
  }

  Future<void> _install(
    StarSyncConfig config,
    StarSyncState state, {
    required Map<String, String> pendingLocalClear,
    void Function()? checkCurrent,
  }) async {
    state.pendingLocalClear = Map.of(pendingLocalClear);
    final deferred = pendingLocalClear[_deferredDraftClearKey];
    checkCurrent?.call();
    try {
      await _storage.write(
        key: starSyncStateKey,
        value: jsonEncode(state.toJson()),
      );
      checkCurrent?.call();
      await _storage.write(
        key: starSyncConfigKey,
        value: jsonEncode(config.toJson()),
      );
      checkCurrent?.call();
      if (deferred != null) await _recordDraftClear(deferred);
      checkCurrent?.call();
    } on Object {
      for (final key in [starSyncStateKey, starSyncConfigKey]) {
        try {
          await _storage.delete(key: key);
        } on Object {
          // Cleanup is best effort; preserve the original write error.
        }
      }
      _publish();
      rethrow;
    }
    _config = config;
    _state = state;
    _publish();
    await _finishPendingLocalClear();
  }

  String? _currentAccount() => accountHash != null
      ? accountHash!()
      : starSyncAccountHash(loginId?.call());

  String requireAccount() =>
      _currentAccount() ?? (throw const StarSyncAccountRequiredException());

  Future<bool> _accountMatches(StarSyncState state) async {
    final current = _currentAccount();
    if (current != null && state.boundAccount == current) {
      if (state.localReviewRequired && state.identityGapOnly) {
        await _resolveIdentityGap(state);
        if (_currentAccount() != current) return _accountMatches(state);
      }
      return true;
    }
    state.status = StarSyncStatus.accountMismatch;
    if (current == null && !state.localReviewRequired) {
      state.identityGapOnly = true;
    } else if (current != null) {
      state.identityGapOnly = false;
    }
    state.localReviewRequired = true;
    await _saveState();
    _publish();
    return false;
  }

  Future<void> _resolveIdentityGap(StarSyncState state) async {
    try {
      // The regular loader masks storage read failures.
      final local = (await activityStore.loadStarredMessagesForBackup())
          .map((star) => star.id).toSet();
      final expected = applyStarSyncStateToLocal(
        state: state.records,
        local: const [],
      ).map((star) => star.id).toSet();
      if (!state.identityGapOnly || _currentAccount() != state.boundAccount) {
        return;
      }
      if (state.pendingLocalChange ||
          (local.length == expected.length && local.containsAll(expected))) {
        state.localReviewRequired = false;
        state.identityGapOnly = false;
        if (state.status == StarSyncStatus.accountMismatch ||
            state.status == StarSyncStatus.accountReturned) {
          state.status = StarSyncStatus.ok;
        }
      } else {
        state.identityGapOnly = false;
      }
      await _saveState();
      _publish();
    } on Object {
      state.localReviewRequired = true;
      state.identityGapOnly = false;
      try {
        await _saveState();
      } on Object {
        // Keep the in-memory review requirement if saving fails.
      }
      _publish();
    }
  }

  /// Call when an edit is made. One made while the bound account is not
  /// logged in needs the user's review before it can sync.
  void noteLocalChange() {
    final state = _state;
    if (_config == null ||
        state == null ||
        (_currentAccount() != null && _currentAccount() == state.boundAccount)) {
      return;
    }
    _gapLocalChangeGeneration++;
    state.localReviewRequired = true;
    state.identityGapOnly = false;
    unawaited(_queue.run(() async {
      if (identical(_state, state) && _config != null) await _saveState();
    }).catchError((Object _) {}));
  }

  Future<void> _requireBoundAccount() async {
    final state = _state;
    if (_config == null || state == null) throw StateError('Sync is disabled');
    if (!await _accountMatches(state)) {
      throw const StarSyncAccountMismatchException();
    }
  }

  void _requireNoPendingStarCommit() {
    if (_state?.pendingStarCommit == true) {
      throw StateError(_starCommitRecoveryMessage);
    }
  }

  bool Function() _writeGuard(StarSyncState state) {
    final generation = _accountGeneration;
    return () {
      final current = _currentAccount();
      return _accountGeneration == generation &&
          current != null && current == state.boundAccount;
    };
  }

  void _assertWriteCurrent(bool Function() stillCurrent) {
    if (!stillCurrent()) throw const StarSyncAccountMismatchException();
  }

  void _assertCurrentAccount(StarSyncState state) {
    if (_currentAccount() != state.boundAccount) {
      throw const StarSyncAccountMismatchException();
    }
  }

  Future<int> localStarCount() async =>
      (await activityStore.loadStarredMessages()).length;

  /// Read the retired key before an explicit reset removes remote data.
  Future<String?> _deleteRemoteData(
    StarSyncTransport transport,
    String account,
  ) async {
    String? retiredKeyId;
    try {
      final keyring = await transport.get(_keyringPath);
      if (keyring != null) {
        retiredKeyId = StarSyncKeyring.fromJson(
          jsonDecode(utf8.decode(keyring.bytes)),
        ).keyId;
      }
    } on Object {
      // An explicit reset must also recover from an unreadable keyring.
    }
    for (final entry in await transport.list(_deviceDirectory)) {
      if (_currentAccount() != account) {
        throw const StarSyncAccountMismatchException();
      }
      await transport.delete(entry.path);
    }
    for (final entry in await transport.list(_backupDirectory)) {
      if (_currentAccount() != account) {
        throw const StarSyncAccountMismatchException();
      }
      await transport.delete(entry.path);
    }
    for (final name in _collectionNames(forDeletion: true)) {
      for (final entry in await transport.list('sync/$name')) {
        if (_currentAccount() != account) {
          throw const StarSyncAccountMismatchException();
        }
        await transport.delete(entry.path);
      }
    }
    if (_currentAccount() != account) {
      throw const StarSyncAccountMismatchException();
    }
    await transport.delete(_keyringPath);
    return retiredKeyId;
  }

  String _setupAccount(String? expectedAccount, int? expectedGeneration) {
    final account = _currentAccount();
    if (accountHash != null) {
      final saved = starSyncAccountHash(loginId?.call());
      if (saved == null) throw const StarSyncAccountRequiredException();
      if (account != saved) {
        throw const StarSyncActiveAccountRequiredException();
      }
    }
    if ((expectedAccount != null && account != expectedAccount) ||
        (expectedGeneration != null &&
            accountGeneration != expectedGeneration)) {
      throw const StarSyncAccountMismatchException();
    }
    return account ?? (throw const StarSyncAccountRequiredException());
  }

  Future<Map<String, int?>> localCollectionCounts() async => {
    for (final collection in _collections)
      if (collectionEnabled(collection.name))
        collection.name:
            collection.name == 'report-drafts' &&
                (await _storage.read(key: starSyncPendingDraftClearKey) !=
                        null ||
                    (_state?.collectionStates['report-drafts']
                            as Map?)?['clearBefore'] !=
                        null)
            ? null
            : (await collection.readLocal())?.length,
  };

  Future<Map<String, String>> snapshotLocalStars() async {
    final choiceTime = _now().toUtc();
    final result = <String, String>{
      for (final star in await activityStore.loadStarredMessages())
        star.id: star.starredAt.toIso8601String(),
    };
    final snapshots = <String, Object?>{};
    for (final collection in _collections) {
      final local = await collection.readLocal();
      if (local != null) {
        snapshots[collection.name] = local;
      } else if (collection.name == 'report-drafts') {
        result[_deferredDraftClearKey] = choiceTime.toIso8601String();
      }
    }
    if (snapshots.isNotEmpty) {
      result[_clearCollectionsKey] = jsonEncode(snapshots);
    }
    return result;
  }

  Future<void> _recordDraftClear(String raw) async {
    final next = DateTime.parse(raw);
    final previous = await _storage.read(key: starSyncPendingDraftClearKey);
    if (previous == null || DateTime.parse(previous).isBefore(next)) {
      await _storage.write(key: starSyncPendingDraftClearKey, value: raw);
    }
  }

  Future<bool> prepareLocalDrafts() => _queue.run(() async {
    final state = _state;
    if (state != null && state.pendingLocalClear.isNotEmpty) return false;
    final legacy =
        (state?.collectionStates['report-drafts'] as Map?)?['clearBefore'];
    final pending = await _storage.read(key: starSyncPendingDraftClearKey);
    if (legacy == null && pending == null) return true;
    if (state != null && !await _accountMatches(state)) return false;
    return _prepareLocalDrafts(state);
  });

  Future<bool> _prepareLocalDrafts(StarSyncState? state) async {
    final stored = Map<String, dynamic>.from(
      state?.collectionStates['report-drafts'] as Map? ?? {},
    );
    final legacy = stored['clearBefore'];
    if (legacy is String) {
      await _recordDraftClear(legacy);
      stored.remove('clearBefore');
      state!.collectionStates['report-drafts'] = stored;
      await _saveState();
    }
    final raw = await _storage.read(key: starSyncPendingDraftClearKey);
    if (raw == null) return true;
    final time = DateTime.tryParse(raw);
    if (state != null) _assertCurrentAccount(state);
    if (time == null ||
        clearDraftsBefore == null ||
        !await clearDraftsBefore!(time)) {
      return false;
    }
    if (state != null && !await _accountMatches(state)) return false;
    await _storage.delete(key: starSyncPendingDraftClearKey);
    return true;
  }

  Future<void> _syncAfterSetup() async {
    try {
      await syncNow();
    } on Object {
      // The configuration is already saved and sync records its own error.
    }
  }

  Future<void> _installDriveKey(
    StarSyncConfig config,
    String keyId,
    List<int> keyBytes,
    String account, {
    required Map<String, String> pendingLocalClear,
    int? expectedGeneration,
    String? retiredKeyId,
    void Function()? checkCurrent,
  }) => _queue.run(() async {
    _requireNoPendingStarCommit();
    if (_currentAccount() != account ||
        (expectedGeneration != null &&
            accountGeneration != expectedGeneration)) {
      throw const StarSyncAccountMismatchException();
    }
    final random = Random.secure();
    final deviceId = base64UrlEncode(
      List<int>.generate(16, (_) => random.nextInt(256)),
    ).replaceAll('=', '');
    await _install(
      config,
      StarSyncState(
        deviceId: deviceId,
        dataKey: base64Encode(keyBytes),
        keyId: keyId,
        boundAccount: account,
        retiredKeyIds: {?retiredKeyId: _now()},
      ),
      pendingLocalClear: pendingLocalClear,
      checkCurrent: checkCurrent,
    );
  });

  Future<StarSyncDriveSetup> setUpWithDrive(
    StarSyncConfig config, {
    bool resetExisting = false,
    Map<String, String> clearLocalStars = const {},
    String? expectedAccount,
    int? expectedGeneration,
  }) async {
    final checkCurrent = setupGuard?.call(config);
    final result = await _setupQueue.run(
      () => _setUpWithDrive(
        config,
        resetExisting: resetExisting,
        clearLocalStars: clearLocalStars,
        expectedAccount: expectedAccount,
        expectedGeneration: expectedGeneration,
        checkCurrent: checkCurrent,
      ),
    );
    if (result == StarSyncDriveSetup.created) await _syncAfterSetup();
    return result;
  }

  Future<StarSyncDriveSetup> _setUpWithDrive(
    StarSyncConfig config, {
    required bool resetExisting,
    required Map<String, String> clearLocalStars,
    String? expectedAccount,
    int? expectedGeneration,
    void Function()? checkCurrent,
  }) async {
    _requireNoPendingStarCommit();
    checkCurrent?.call();
    final account = _setupAccount(expectedAccount, expectedGeneration);
    final transport = _transportFactory(config);
    try {
      _setupAccount(account, expectedGeneration);
      await transport.ensureDirectory(_deviceDirectory);
      _requireNoPendingStarCommit();
      final retiredKeyId = resetExisting
          ? await _deleteRemoteData(transport, account)
          : null;
      var remote = await transport.get(_keyringPath);
      // Device files with no key mean an interrupted reset or lost key. A new
      // key would strand them, so only an explicit re-creation may proceed.
      if (remote == null &&
          !resetExisting &&
          (await transport.list(_deviceDirectory)).isNotEmpty) {
        // Another device may be mid-setup; recreating would delete its data.
        // A new transport looks again rather than reusing a cached listing.
        checkCurrent?.call();
        final recheck = _transportFactory(config);
        try {
          remote = await recheck.get(_keyringPath);
        } finally {
          recheck.close();
        }
        if (remote == null) return StarSyncDriveSetup.needsLegacyReset;
      }
      if (remote == null) {
        final created = createStarSyncDriveKeyring();
        final drive = StarSyncKeyring.drive(
          keyId: created.keyring.keyId, dataKey: created.dataKey,
        );
        try {
          _setupAccount(account, expectedGeneration);
          await transport.put(
            _keyringPath, utf8.encode(jsonEncode(drive.toJson())),
            createOnly: true,
          );
        } on StarSyncTransportException catch (error) {
          if (error.kind != StarSyncTransportErrorKind.alreadyExists) rethrow;
          if (resetExisting) throw StarSyncSetupRaceException();
        }
        remote = await transport.get(_keyringPath);
        if (remote == null) throw StateError('Keyring missing');
        if (resetExisting &&
            StarSyncKeyring.fromJson(jsonDecode(utf8.decode(remote.bytes))).keyId != drive.keyId) {
          throw StarSyncSetupRaceException();
        }
      } else if (resetExisting) {
        throw StarSyncSetupRaceException();
      }
      final StarSyncKeyring stored;
      try {
        stored = StarSyncKeyring.fromJson(jsonDecode(utf8.decode(remote.bytes)));
      } on Object catch (error) {
        if (error is StarSyncTransportException) rethrow;
        return StarSyncDriveSetup.needsLegacyReset;
      }
      _setupAccount(account, expectedGeneration);
      if (stored.mode != 'drive') return StarSyncDriveSetup.needsLegacyReset;
      try {
        await _verifyDriveKey(transport, stored, (keyId: stored.keyId, dataKey: stored.dataKey));
      } on StarSyncKeyringMismatchException {
        return StarSyncDriveSetup.needsLegacyReset;
      }
      await _installDriveKey(
        config,
        stored.keyId,
        stored.dataKey,
        account,
        pendingLocalClear: clearLocalStars,
        expectedGeneration: expectedGeneration,
        retiredKeyId: retiredKeyId,
        checkCurrent: checkCurrent,
      );
    } finally {
      transport.close();
    }
    return StarSyncDriveSetup.created;
  }

  Future<void> _verifyDriveKey(
    StarSyncTransport transport,
    StarSyncKeyring keyring,
    ({String keyId, List<int> dataKey}) code,
  ) async {
    if (code.keyId != keyring.keyId) {
      throw const StarSyncKeyringMismatchException();
    }
    final entries = await transport.list(_deviceDirectory);
    Object? firstFetchError;
    StackTrace? firstFetchStackTrace;
    for (final entry in entries) {
      StarSyncRemoteObject? object;
      try {
        object = await transport.get(entry.path);
      } on Object catch (error, stackTrace) {
        firstFetchError ??= error;
        firstFetchStackTrace ??= stackTrace;
        continue;
      }
      if (object == null) continue;
      try {
        await decryptStarSyncFile(
          dataKey: starSyncKeyFromBytes(code.dataKey),
          keyId: code.keyId,
          bytes: object.bytes,
          expectedDeviceId: entry.path.split('/').last,
        );
        return;
      } on StarSyncDecryptException {
        continue;
      } on StarSyncFormatException {
        continue;
      }
    }
    if (firstFetchError != null) {
      Error.throwWithStackTrace(firstFetchError, firstFetchStackTrace!);
    }
    if (entries.isNotEmpty) throw const StarSyncKeyringMismatchException();
  }

  Future<void> resetRemoteWithDrive() async {
    await _queue.run(() async {
      final config = _config;
      final state = _state;
      if (config == null || state == null) throw StateError('Sync is disabled');
      _requireNoPendingStarCommit();
      await _requireBoundAccount();
      final transport = _transportFactory(config);
      try {
        final retiredKeyId = await _deleteRemoteData(
          transport,
          state.boundAccount ??
              (throw const StarSyncAccountMismatchException()),
        );
        if (retiredKeyId != null) state.retiredKeyIds[retiredKeyId] = _now();
        final created = createStarSyncDriveKeyring();
        final drive = StarSyncKeyring.drive(keyId: created.keyring.keyId, dataKey: created.dataKey);
        await _requireBoundAccount();
        _assertCurrentAccount(state);
        await transport.put(
          _keyringPath,
          utf8.encode(jsonEncode(drive.toJson())),
          createOnly: true,
        );
        final stored = await _readKeyring(transport);
        if (stored.keyId != created.keyring.keyId) {
          throw StarSyncSetupRaceException();
        }
        state
          ..dataKey = base64Encode(created.dataKey)
          ..keyId = created.keyring.keyId
          ..keyringEtag = null
          ..remoteCache = {}
          ..collectionStates = _invalidateCollectionCaches(
            state.collectionStates,
          )
          ..lastUploadedHash = null
          ..lastBackupUploadAt = null
          ..status = StarSyncStatus.ok;
        await _saveState();
      } finally {
        transport.close();
      }
    });
    await syncNow();
  }

  Future<void> resumeKeepingLocal() =>
      _resumeAfterAccountReturn(discardLocal: false);

  Future<void> resumeDiscardingLocal() =>
      _resumeAfterAccountReturn(discardLocal: true);

  Future<void> _resumeAfterAccountReturn({required bool discardLocal}) async {
    final resumed = await _queue.run(() async {
      _requireNoPendingStarCommit();
      final state = _state;
      if (_config == null || state == null || !state.localReviewRequired) {
        return false;
      }
      if (!await _accountMatches(state)) return false;
      if (!state.localReviewRequired) return true;
      if (discardLocal) {
        final writeGuard = _writeGuard(state);
        final changed = await activityStore.transformStarredMessages<bool>((
          current,
        ) async {
          if (_currentAccount() != state.boundAccount) {
            throw const _AccountChanged();
          }
          final next = applyStarSyncStateToLocal(
            state: state.records,
            local: const [],
          );
          return (
            next: next,
            result:
                jsonEncode(current.map((e) => e.toJson()).toList()) !=
                jsonEncode(next.map((e) => e.toJson()).toList()),
          );
        }, beforeWrite: () => _assertWriteCurrent(writeGuard));
        if (changed) onLocalStarsChanged?.call();
        state.pendingBulkReplace = false;
        state.pendingBulkReplaceStarIds = null;
        for (final collection in _collections) {
          final stored = Map<String, dynamic>.from(
            state.collectionStates[collection.name] as Map? ?? {},
          );
          stored['pendingDiscardLocal'] = true;
          stored['pendingApplyRetry'] = true;
          stored.remove('pendingBulkReplace');
          stored.remove('pendingBulkReplaceKeys');
          stored.remove('pendingBulkReplaceLocalKeys');
          state.collectionStates[collection.name] = stored;
        }
      }
      state.localReviewRequired = false;
      state.identityGapOnly = false;
      state.status = StarSyncStatus.ok;
      await _saveState();
      _publish();
      return true;
    });
    if (resumed) await syncNow();
  }

  Future<StarSyncResult> syncNow({
    StarSyncTrigger trigger = StarSyncTrigger.manual,
  }) {
    if (trigger == StarSyncTrigger.localChange) noteLocalChange();
    return _startSync(trigger);
  }

  /// Timers start here: an edit they send was already noted when it was made,
  /// and a logout since then must not turn it into an edit by someone else.
  Future<StarSyncResult> _startSync(StarSyncTrigger trigger) async {
    _unsentEdit = false;
    if (_running != null) {
      if ((trigger == StarSyncTrigger.localChange ||
              trigger == StarSyncTrigger.opened ||
              trigger == StarSyncTrigger.manual) &&
          _backgroundWake != null) {
        _wakeTrigger = trigger;
        _backgroundWake!.complete();
        _backgroundWake = null;
      } else if (trigger == StarSyncTrigger.localChange ||
          trigger == StarSyncTrigger.manual) {
        _followUp = true;
        if (trigger == StarSyncTrigger.manual ||
            _followUpTrigger != StarSyncTrigger.manual) {
          _followUpTrigger = trigger;
        }
      }
      return _running!;
    }
    final run = _runAndFollowUp(trigger);
    _running = run;
    try {
      return await run;
    } finally {
      _running = null;
    }
  }

  Future<StarSyncResult> _runAndFollowUp(StarSyncTrigger trigger) async {
    var result = const StarSyncResult();
    var changed = false;
    try {
      await beforeSync?.call();
    } on Object {
      // The sync reports the account state itself.
    }
    do {
      _followUp = false;
      try {
        result = await _triggerSync(trigger);
      } on Object {
        if (_followUp && _followUpTrigger == StarSyncTrigger.localChange) {
          await _queue.run(() async {
            if (_state != null) {
              _state!.pendingLocalChange = true;
              await _saveState();
              _scheduleCooldown(_state!);
            }
          });
        }
        rethrow;
      }
      changed = changed || result.localChanged;
      trigger = _followUpTrigger;
      _followUpTrigger = StarSyncTrigger.localChange;
    } while (_followUp);
    return StarSyncResult(
      localChanged: changed,
      skippedFiles: result.skippedFiles,
      devices: result.devices,
    );
  }

  Future<StarSyncResult> _triggerSync(StarSyncTrigger trigger) async {
    final config = _config;
    final state = _state;
    if (_disposed || config == null || state == null || state.pendingStarCommit) {
      return const StarSyncResult();
    }
    await _queue.run(() async {
      if (!_disposed &&
          identical(_config, config) &&
          identical(_state, state) &&
          await _accountMatches(state)) {
        await _finishPendingLocalClear();
      }
    });
    if ((trigger == StarSyncTrigger.startup ||
            trigger == StarSyncTrigger.resume) &&
        canSync?.call() == false) {
      return const StarSyncResult();
    }
    final now = _now();
    if (trigger == StarSyncTrigger.opened &&
        state.status == StarSyncStatus.ok &&
        !state.pendingLocalChange &&
        state.lastSyncAt != null &&
        now.difference(state.lastSyncAt!).abs() < const Duration(seconds: 30)) {
      return const StarSyncResult();
    }
    final background =
        trigger == StarSyncTrigger.startup || trigger == StarSyncTrigger.resume;
    final inCooldown =
        state.cooldownUntil != null && now.isBefore(state.cooldownUntil!);
    if (background &&
        !inCooldown &&
        !state.pendingLocalChange &&
        _currentAccount() != null &&
        _currentAccount() == state.boundAccount &&
        !state.localReviewRequired &&
        state.status != StarSyncStatus.accountMismatch) {
      final date = '${now.year}-${now.month}-${now.day}';
      final count = state.backgroundDate == date ? state.backgroundCount : 0;
      if ((state.lastSyncAt != null &&
              now.difference(state.lastSyncAt!) < const Duration(minutes: 2)) ||
          count >= 120) {
        return const StarSyncResult();
      }
      final wake = Completer<void>();
      _backgroundWake = wake;
      await Future.any([
        _delay(Duration(milliseconds: _random.nextInt(90001))),
        wake.future,
      ]);
      if (identical(_backgroundWake, wake)) _backgroundWake = null;
      final wakeTrigger = _wakeTrigger;
      if (wakeTrigger != null) {
        _wakeTrigger = null;
        trigger = wakeTrigger;
      }
    }
    return _queue.run(() async {
      if (_disposed ||
          !identical(_config, config) ||
          !identical(_state, state) ||
          state.pendingStarCommit) {
        return const StarSyncResult();
      }
      if (!await _accountMatches(state)) return const StarSyncResult();
      await _finishPendingLocalClear();
      if (trigger != StarSyncTrigger.manual && canSync?.call() == false) {
        if (trigger == StarSyncTrigger.localChange) {
          state.pendingLocalChange = true;
          await _saveState();
        }
        return const StarSyncResult();
      }
      if (trigger != StarSyncTrigger.manual &&
          !await _allowsAutomaticQuota(100)) {
        unawaited(_scheduleQuotaRetry());
        if (trigger == StarSyncTrigger.localChange) {
          state.pendingLocalChange = true;
          try {
            await _saveState();
          } on Object catch (error, stackTrace) {
            developer.log(
              'Failed to save pending star sync local change',
              name: 'MoreBetterGakujo',
              error: error,
              stackTrace: stackTrace,
            );
          }
        }
        _publish();
        return const StarSyncResult();
      }
      if (state.localReviewRequired) {
        state.status = StarSyncStatus.accountReturned;
        await _saveState();
        _publish();
        return const StarSyncResult();
      }
      final current = _now();
      if (trigger != StarSyncTrigger.manual &&
          state.cooldownUntil != null &&
          current.isBefore(state.cooldownUntil!)) {
        if (trigger == StarSyncTrigger.localChange) {
          state.pendingLocalChange = true;
          await _saveState();
        }
        // A restart before login leaves no timer for the pending change.
        _scheduleCooldown(state);
        return const StarSyncResult();
      }
      if (trigger == StarSyncTrigger.startup ||
          trigger == StarSyncTrigger.resume) {
        final date = '${current.year}-${current.month}-${current.day}';
        if (state.backgroundDate != date) {
          state.backgroundDate = date;
          state.backgroundCount = 0;
        }
        state.backgroundCount++;
      }
      if (trigger == StarSyncTrigger.localChange) {
        state.pendingLocalChange = true;
        await _saveState();
      }
      _cooldownTimer?.cancel();
      _applyRetryTimer?.cancel();
      return _sync(automatic: trigger != StarSyncTrigger.manual);
    });
  }

  void _scheduleCooldown(StarSyncState state) {
    _cooldownTimer?.cancel();
    final until = state.cooldownUntil;
    if (until == null || !state.pendingLocalChange) return;
    final remaining = until.difference(_now());
    final delay =
        (remaining.isNegative ? Duration.zero : remaining) +
        Duration(milliseconds: _random.nextInt(5001));
    _cooldownTimer = _timerFactory(delay, () {
      if (canSync?.call() == false) return;
      unawaited(
        _startSync(StarSyncTrigger.localChange)
            .catchError((Object _) => const StarSyncResult()),
      );
    });
  }

  void _scheduleApplyRetry(StarSyncState state) {
    _applyRetryTimer?.cancel();
    if (_disposed || _config == null || !identical(_state, state)) return;
    var failures = 0;
    for (final entry in state.collectionStates.entries) {
      if (state.disabledCollections.contains(entry.key) ||
          entry.value is! Map) {
        continue;
      }
      final collection = entry.value as Map;
      if (collection['pendingApplyRetry'] == true) {
        failures = max(failures, collection['applyRefusals'] as int? ?? 1);
      }
    }
    if (failures == 0) return;
    final seconds = min(600, 30 * (1 << min(failures - 1, 5)));
    _applyRetryTimer = _timerFactory(Duration(seconds: seconds), () {
      if (_disposed || !identical(_state, state) || _config == null) return;
      if (canSync?.call() == false) {
        _scheduleApplyRetry(state);
        return;
      }
      unawaited(
        _startSync(StarSyncTrigger.localChange)
            .catchError((Object _) => const StarSyncResult()),
      );
    });
  }

  void _refuseCollection(StarSyncState state, String name) {
    final stored = Map<String, dynamic>.from(
      state.collectionStates[name] as Map? ?? {},
    );
    stored['pendingApplyRetry'] = true;
    stored['applyRefusals'] = (stored['applyRefusals'] as int? ?? 0) + 1;
    state.collectionStates[name] = stored;
    state.pendingLocalChange = true;
  }

  Future<StarSyncResult> _sync({required bool automatic}) async {
    final config = _config;
    final state = _state;
    if (config == null || state == null) {
      return const StarSyncResult();
    }
    if (!await _accountMatches(state)) return const StarSyncResult();
    _publish(syncing: true);
    StarSyncTransport? opened;
    try {
      // Throws when Google is signed out, which the handlers below record.
      final transport = opened = _transportFactory(config);
      if (transport is StarSyncGoogleDriveTransport) {
        transport.automatic = automatic;
      }
      final keyEntries = await transport.list('stars');
      final matches = keyEntries.where((entry) => entry.path == _keyringPath);
      if (matches.isEmpty) throw StateError('missing keyring');
      final etag = matches.first.etag;
      if (etag == null || etag.isEmpty || etag != state.keyringEtag) {
        final keyObject = await transport.get(_keyringPath);
        if (keyObject == null) throw StateError('missing keyring');
        final keyring = StarSyncKeyring.fromJson(
          jsonDecode(utf8.decode(keyObject.bytes)),
        );
        // A device that still holds a pairing key can publish it for the others.
        final legacyHolder =
            keyring.mode == 'pairing' && keyring.keyId == state.keyId;
        if (keyring.mode != 'drive' && !legacyHolder) {
          state.status = StarSyncStatus.needsLegacyReset;
          state.keyringEtag = null;
          await _saveState();
          return const StarSyncResult();
        }
        if (!legacyHolder &&
            (keyring.keyId != state.keyId ||
                base64Encode(keyring.dataKey) != state.dataKey)) {
          await _verifyDriveKey(transport, keyring,
              (keyId: keyring.keyId, dataKey: keyring.dataKey));
          if (!await _accountMatches(state)) return const StarSyncResult();
          state
            ..dataKey = base64Encode(keyring.dataKey)
            ..keyId = keyring.keyId
            ..keyringEtag = null
            ..remoteCache = {}
            ..collectionStates = _invalidateCollectionCaches(state.collectionStates)
            ..lastUploadedHash = null
            ..status = StarSyncStatus.ok;
        }
        if (state.status == StarSyncStatus.needsLegacyReset) {
          state.status = StarSyncStatus.ok;
        }
        if (legacyHolder) {
          try {
            final latest = await _readKeyring(transport);
            if (latest.mode == 'pairing' && latest.keyId == state.keyId) {
              _assertCurrentAccount(state);
              final drive = StarSyncKeyring.drive(
                keyId: state.keyId, dataKey: base64Decode(state.dataKey),
              );
              await transport.put(_keyringPath, utf8.encode(jsonEncode(drive.toJson())));
            }
          } on Object {
            // Retry migration on the next sync.
          }
          state.keyringEtag = null;
        } else {
          state.keyringEtag = etag;
        }
      }
      state.retiredKeyIds.removeWhere(
        (_, retiredAt) =>
            _now().difference(retiredAt) > const Duration(days: 7),
      );
      await _saveState();
      final entries = await transport.list(_deviceDirectory);
      final caches = <String, dynamic>{};
      final documents = <StarSyncDocument>[];
      var skipped = 0;
      for (final entry in entries) {
        final deviceId = entry.path.split('/').last;
        if (deviceId == state.deviceId) {
          continue;
        }
        final previous = state.remoteCache[deviceId] as Map<String, dynamic>?;
        StarSyncDocument? document;
        final unchanged =
            state.retiredKeyIds.isEmpty &&
            previous != null &&
            ((entry.etag != null && entry.etag == previous['etag']) ||
                (entry.etag == null &&
                    entry.lastModified != null &&
                    entry.size != null &&
                    entry.lastModified!.toIso8601String() ==
                        previous['lastModified'] &&
                    entry.size == previous['size']));
        if (unchanged) {
          document = StarSyncDocument.fromJson(previous['document']);
        } else {
          try {
            final object = await transport.get(entry.path);
            if (object == null) {
              continue;
            }
            final fileKeyId = starSyncFileKeyId(object.bytes);
            if (fileKeyId != null && fileKeyId != state.keyId) {
              if (state.retiredKeyIds.containsKey(fileKeyId)) {
                final latest = await transport.get(entry.path);
                if (latest != null &&
                    starSyncFileKeyId(latest.bytes) == fileKeyId) {
                  if (!await _accountMatches(state)) {
                    return const StarSyncResult();
                  }
                  _assertCurrentAccount(state);
                  await transport.delete(entry.path);
                }
              }
              continue;
            }
            final plain = await decryptStarSyncFile(
              dataKey: starSyncKeyFromBytes(base64Decode(state.dataKey)),
              keyId: state.keyId,
              bytes: object.bytes,
              expectedDeviceId: deviceId,
            );
            final parsed = StarSyncDocument.fromBytes(plain);
            if (parsed.deviceId != deviceId) {
              throw const StarSyncFormatException();
            }
            document = parsed;
          } on StarSyncDecryptException {
            skipped++;
          } on StarSyncFormatException {
            skipped++;
          }
          if (document == null && previous != null) {
            document = StarSyncDocument.fromJson(previous['document']);
            caches[deviceId] = previous;
          }
        }
        if (document == null) {
          continue;
        }
        if (document.account != state.boundAccount) {
          caches.remove(deviceId);
          skipped++;
          continue;
        }
        documents.add(document);
        if (!caches.containsKey(deviceId)) {
          caches[deviceId] = {
            'etag': entry.etag,
            'lastModified': entry.lastModified?.toIso8601String(),
            'size': entry.size,
            'document': document.toJson(),
          };
        }
      }
      var clock = state.clock;
      if (!await _accountMatches(state)) return const StarSyncResult();
      for (final document in documents) {
        clock = max(clock, document.clock);
        for (final record in document.records.values) {
          clock = max(clock, record.clock);
        }
      }
      final now = _now().toUtc();
      final known = mergeStarSyncRecords([
        state.records,
        ...documents.map((e) => e.records),
      ], now: now);
      final writeGuard = _writeGuard(state);
      void checkCurrent() => _assertWriteCurrent(writeGuard);
      final remoteClock = clock;
      final changed = await _commitLocalStars(
        state,
        (current) {
          var clock = remoteClock;
          final reconciled = reconcileLocalStars(
            local: current,
            state: state.records,
            known: known,
            clock: clock,
            deviceId: state.deviceId,
            now: now,
            bulkReplace: state.pendingBulkReplace,
            bulkReplaceStarIds: state.pendingBulkReplaceStarIds,
          );
          var mergedRecords = mergeStarSyncRecords([
            reconciled.state,
            ...documents.map((e) => e.records),
          ], now: now);
          clock = reconciled.clock;
          final live =
              mergedRecords.values.where((record) => record.starred).toList()
                ..sort((a, b) {
                  final date = b.starredAt.compareTo(a.starredAt);
                  return date != 0 ? date : a.id.compareTo(b.id);
                });
          for (final record in live.skip(starSyncMaxStars)) {
            mergedRecords[record.id] = record.copyWith(
              starred: false,
              clock: ++clock,
              deviceId: state.deviceId,
              updatedAt: now,
            );
          }
          mergedRecords = mergeStarSyncRecords([mergedRecords], now: now);
          final next = applyStarSyncStateToLocal(
            state: mergedRecords,
            local: current,
          );
          for (final record in mergedRecords.values) {
            clock = max(clock, record.clock);
          }
          return (
            next: next,
            records: mergedRecords,
            clock: clock,
            changed:
                jsonEncode(current.map((e) => e.toJson()).toList()) !=
                jsonEncode(next.map((e) => e.toJson()).toList()),
          );
        },
        remoteCache: caches,
        checkCurrent: checkCurrent,
      );
      checkCurrent();
      if (changed) {
        try {
          onLocalStarsChanged?.call();
        } on Object catch (error, stackTrace) {
          developer.log(
            'Failed to refresh committed stars',
            name: 'MoreBetterGakujo',
            error: error,
            stackTrace: stackTrace,
          );
        }
      }
      final document = StarSyncDocument(
        deviceId: state.deviceId,
        writtenAt: now,
        clock: state.clock,
        records: state.records,
        account: state.boundAccount,
      );
      final semantic = document.toJson()..remove('writtenAt');
      final hash = sha256.convert(utf8.encode(jsonEncode(semantic))).toString();
      final ownPath = '$_deviceDirectory/${state.deviceId}';
      if (!await _accountMatches(state)) return const StarSyncResult();
      if (state.lastUploadedHash != hash ||
          !entries.any((entry) => entry.path == ownPath)) {
        final encrypted = await encryptStarSyncFile(
          dataKey: starSyncKeyFromBytes(base64Decode(state.dataKey)),
          keyId: state.keyId,
          deviceId: state.deviceId,
          plaintext: document.toBytes(),
        );
        if (!await _accountMatches(state)) return const StarSyncResult();
        _assertCurrentAccount(state);
        await transport.put(ownPath, encrypted);
        state.lastUploadedHash = hash;
      }
      final failedCollections = <String>[];
      var collectionsChanged = false;
      final oversizedCollections = <String>[];
      Object? collectionTransportFailure;
      for (final collection in _collections) {
        if (state.disabledCollections.contains(collection.name)) continue;
        try {
          final result = await _syncCollection(collection, transport, state);
          skipped += result.skipped;
          collectionsChanged = collectionsChanged || result.changed;
        } on StarSyncAccountMismatchException {
          rethrow;
        } on _AccountChanged {
          rethrow;
        } on StarSyncQuotaExceeded {
          rethrow;
        } on _CollectionCommitUncertain {
          failedCollections.add(collection.name);
        } on _CollectionTooLarge {
          oversizedCollections.add(collection.name);
          failedCollections.add(collection.name);
        } on StarSyncGoogleAuthException catch (error) {
          collectionTransportFailure ??= error;
          failedCollections.add(collection.name);
        } on StarSyncTransportException catch (error) {
          if (error.kind == StarSyncTransportErrorKind.auth ||
              error.kind == StarSyncTransportErrorKind.server ||
              error.kind == StarSyncTransportErrorKind.storageFull ||
              error.kind == StarSyncTransportErrorKind.driveDisabled) {
            collectionTransportFailure ??= error;
          }
          failedCollections.add(collection.name);
        } on Object {
          failedCollections.add(collection.name);
        }
      }
      if (!await _accountMatches(state)) return const StarSyncResult();
      if (collectionTransportFailure != null) throw collectionTransportFailure;
      final pendingRetries = state.collectionStates.entries.where(
        (entry) =>
            !state.disabledCollections.contains(entry.key) &&
            entry.value is Map &&
            (entry.value as Map)['pendingApplyRetry'] == true,
      );
      final refusedCollections = [
        for (final entry in pendingRetries)
          if (((entry.value as Map)['applyRefusals'] as int? ?? 0) >= 5)
            entry.key,
      ];
      final unsynced = {...failedCollections, ...refusedCollections};
      state.status = StarSyncStatus.ok;
      final uncertainCommit = state.collectionStates.values.any(
        (value) => value is Map && value['pendingLocalCommit'] == true,
      );
      state.lastError = uncertainCommit
          ? '保存の復元を確認できない項目の同期を停止しました。同期を再設定してください'
          : oversizedCollections.isNotEmpty
          ? '${_collectionLabels(oversizedCollections)}のデータが大きすぎて同期できませんでした'
          : unsynced.isNotEmpty
          ? '${_collectionLabels(unsynced)}を同期できませんでした'
          : skipped == 0
          ? null
          : '一部の端末のデータを読めませんでした（$skipped台）';
      state.lastSyncAt = _now().toUtc();
      state.pendingLocalChange =
          failedCollections.isNotEmpty || pendingRetries.isNotEmpty;
      state.serverFailures = 0;
      state.cooldownUntil = null;
      await _saveState();
      return StarSyncResult(
        localChanged: changed || collectionsChanged,
        skippedFiles: skipped,
        devices: entries.length,
      );
    } on StarSyncAccountMismatchException {
      await _accountMatches(state);
      return const StarSyncResult();
    } on _AccountChanged {
      await _accountMatches(state);
      return const StarSyncResult();
    } on StarSyncGoogleAuthException catch (error) {
      if (error.kind == StarSyncGoogleAuthErrorKind.notSignedIn ||
          error.kind == StarSyncGoogleAuthErrorKind.revoked) {
        state.status = StarSyncStatus.needsGoogleSignIn;
        state.lastError = 'Google へのログインが必要です';
        state.cooldownUntil = null;
        await _saveState();
        return const StarSyncResult();
      }
      state.status = StarSyncStatus.error;
      state.lastError = error.kind == StarSyncGoogleAuthErrorKind.storageUnavailable
          ? 'この端末の安全な保存領域を使えないため、Google に接続できません'
          : 'Google に接続できませんでした';
      await _saveState();
      rethrow;
    } on Object catch (error) {
      // Recovery state is already durable when the pair might be inconsistent.
      // Leave the persisted baseline as it was after the failing write.
      if (state.pendingStarCommit) rethrow;
      if (error is StarSyncTransportException &&
          error.kind == StarSyncTransportErrorKind.auth) {
        state.status = StarSyncStatus.needsGoogleSignIn;
        state.lastError = 'Google へのログインが必要です';
        state.cooldownUntil = null;
        await _saveState();
        return const StarSyncResult();
      }
      if (error is StarSyncTransportException &&
          (error.kind == StarSyncTransportErrorKind.server ||
              error.kind == StarSyncTransportErrorKind.storageFull ||
              error.kind == StarSyncTransportErrorKind.driveDisabled)) {
        if (error.kind == StarSyncTransportErrorKind.storageFull ||
            error.kind == StarSyncTransportErrorKind.driveDisabled) {
          state.pendingLocalChange = true;
        }
        state.serverFailures++;
        final minutes = min(60, 1 << min(state.serverFailures - 1, 6));
        state.cooldownUntil = _now().add(Duration(minutes: minutes));
      }
      if (error is StarSyncQuotaExceeded) {
        state.pendingLocalChange = true;
        unawaited(_scheduleQuotaRetry(error.units));
      }
      state.status = StarSyncStatus.error;
      state.lastError = _errorMessage(error);
      await _saveState();
      _scheduleCooldown(state);
      rethrow;
    } finally {
      opened?.close();
      _scheduleApplyRetry(state);
      _publish();
    }
  }

  Future<bool> _commitLocalStars(
    StarSyncState state,
    _StarMerge Function(List<GakujoStarredMessage> current) merge, {
    required Map<String, dynamic> remoteCache,
    required void Function() checkCurrent,
  }) {
    final local = activityStore.starredMessagesStorage;
    return local.queue.runExclusive(() async {
      checkCurrent();
      final previousRecords = state.records;
      final previousClock = state.clock;
      final previousCache = state.remoteCache;
      final previousBulkReplace = state.pendingBulkReplace;
      final previousStarIds = state.pendingBulkReplaceStarIds;

      void setBaseline(_StarMerge merged) => state
        ..records = merged.records
        ..clock = merged.clock
        ..remoteCache = remoteCache
        ..pendingBulkReplace = false
        ..pendingBulkReplaceStarIds = null;
      void restoreBaseline() => state
        ..records = previousRecords
        ..clock = previousClock
        ..remoteCache = previousCache
        ..pendingBulkReplace = previousBulkReplace
        ..pendingBulkReplaceStarIds = previousStarIds;

      final unchanged = merge(
        await activityStore.loadStarredMessagesForBackup(),
      );
      if (!unchanged.changed) {
        // Only the baseline changes, so there is no pair to keep together and
        // no marker that a killed app could leave behind.
        try {
          checkCurrent();
          setBaseline(unchanged);
          await _saveState();
          checkCurrent();
        } on Object {
          restoreBaseline();
          rethrow;
        }
        return false;
      }

      Future<void> clearMarker() async {
        state.pendingStarCommit = false;
        try {
          await _saveState();
        } on Object {
          state.pendingStarCommit = true;
          rethrow;
        }
      }

      state.pendingStarCommit = true;
      late bool changed;
      try {
        await _saveState();
        await runBackupStorageTransaction(
          [
            local,
            // The engine queue is held. Reenter the activity queue instead.
            BackupStorageParticipant(local.queue, _storage, const [
              starSyncStateKey,
            ]),
          ],
          () async {
            changed = await activityStore.transformStarredMessages<bool>((
              current,
            ) async {
              checkCurrent();
              final merged = merge(current);
              setBaseline(merged);
              return (next: merged.next, result: merged.changed);
            }, beforeWrite: checkCurrent);
            checkCurrent();
            await _saveState();
          },
          beforeOperation: checkCurrent,
          afterOperation: checkCurrent,
        );
      } on Object catch (error) {
        restoreBaseline();
        if (error is! BackupRollbackException) await clearMarker();
        rethrow;
      }

      // Once the pair commits, a completion failure leaves the new baseline.
      await clearMarker();
      return changed;
    });
  }

  Set<String> _collectionNames({bool forDeletion = false}) => {
    // Keep old Drive files reachable only for an explicit reset or deletion.
    if (forDeletion) _legacyAppearance,
    for (final collection in _collections)
      if (RegExp(r'^[a-z0-9-]+$').hasMatch(collection.name)) collection.name,
    for (final name in _state?.collectionStates.keys ?? <String>[])
      if (RegExp(r'^[a-z0-9-]+$').hasMatch(name)) name,
  };

  Map<String, dynamic> _invalidateCollectionCaches(
    Map<String, dynamic> states,
  ) => {
    for (final entry in states.entries)
      if (entry.value is Map)
        entry.key: {
          ...Map<String, dynamic>.from(entry.value as Map),
          'remoteCache': <String, dynamic>{},
          'lastUploadedHash': null,
        },
  };

  Future<bool> _commitCollection(
    StarSyncCollection collection,
    StarSyncState state,
    Map<String, Object?> live,
    Map<String, Object?> local,
    Map<String, dynamic> next,
  ) => collection.withLocalCommitLock(
    () => _commitCollectionLocked(collection, state, live, local, next),
  );

  Future<bool> _commitCollectionLocked(
    StarSyncCollection collection,
    StarSyncState state,
    Map<String, Object?> live,
    Map<String, Object?> local,
    Map<String, dynamic> next,
  ) async {
    final name = collection.name;
    final previous = state.collectionStates[name];
    final hadPrevious = state.collectionStates.containsKey(name);
    void restoreState() {
      if (hadPrevious) {
        state.collectionStates[name] = previous;
      } else {
        state.collectionStates.remove(name);
      }
    }
    final participant = collection.localCommitStorage;
    if (participant == null && collection.journalLocalApply) {
      return _commitJournaledCollection(collection, state, live, local, next);
    }
    if (participant == null) {
      if (!await collection.applyLocal(
        live, basedOn: local, stillCurrent: _writeGuard(state),
      )) {
        return false;
      }
      if (!await _accountMatches(state)) throw const _AccountChanged();
      state.collectionStates[name] = next;
      try {
        await _saveState();
      } on Object {
        restoreState();
        rethrow;
      }
      return true;
    }

    final guard = _writeGuard(state);
    final pending = <String, dynamic>{
      ...Map<String, dynamic>.from(previous as Map? ?? {}),
      'pendingLocalCommit': true,
    };
    // A leftover marker is deliberately fail-closed: snapshots alone cannot
    // distinguish an interrupted apply from a subsequent explicit user edit.
    state.collectionStates[name] = pending;
    try {
      await _saveState();
    } on Object {
      restoreState();
      rethrow;
    }
    var applied = false;
    var runnerCalled = false;
    var pairCommitted = false;
    final committed = <String, dynamic>{...next, 'pendingLocalCommit': true};
    try {
      applied = await collection.applyLocalWithCommit(
        live, basedOn: local, stillCurrent: guard,
        commit: (writeLocal) async {
          if (runnerCalled) throw StateError('Local commit ran twice');
          runnerCalled = true;
          var wrote = false;
          await runBackupStorageTransaction([
            participant,
            // The engine queue is held; reenter the local store queue instead.
            BackupStorageParticipant(
              participant.queue, _storage, const [starSyncStateKey],
            ),
          ], () async {
            wrote = await writeLocal();
            if (!wrote) return;
            _assertWriteCurrent(guard);
            // Even a state write that mutates then throws retains the marker.
            state.collectionStates[name] = committed;
            await _saveState();
          }, beforeOperation: () => _assertWriteCurrent(guard),
              afterOperation: () => _assertWriteCurrent(guard));
          pairCommitted = wrote;
          return wrote;
        },
      );
      if (applied != pairCommitted) {
        throw StateError('Apply result disagrees with committed local state');
      }
    } on BackupRollbackException {
      state.collectionStates[name] = pairCommitted ? committed : pending;
      state.disabledCollections.add(name);
      throw _CollectionCommitUncertain();
    } on Object {
      if (pairCommitted) {
        state.collectionStates[name] = committed;
        state.disabledCollections.add(name);
        throw _CollectionCommitUncertain();
      }
      restoreState();
      try {
        await _saveState();
      } on Object {
        state.collectionStates[name] = pending;
        state.disabledCollections.add(name);
        throw _CollectionCommitUncertain();
      }
      rethrow;
    }
    if (!applied) {
      restoreState();
      try {
        await _saveState();
      } on Object {
        state.collectionStates[name] = pending;
        state.disabledCollections.add(name);
        throw _CollectionCommitUncertain();
      }
      return false;
    }
    // The pair and final transaction guard have committed. A failed completion
    // save must never roll back the local value or restore the old baseline.
    state.collectionStates[name] = next;
    try {
      await _saveState();
    } on Object {
      state.collectionStates[name] = committed;
      state.disabledCollections.add(name);
      throw _CollectionCommitUncertain();
    }
    _assertWriteCurrent(guard);
    try {
      await collection.localCommitCompleted(live, basedOn: local);
    } on Object catch (error, stackTrace) {
      // A failed panel refresh must not discard a committed sync baseline.
      developer.log('Failed to refresh committed collection',
        name: 'MoreBetterGakujo', error: error, stackTrace: stackTrace);
    }
    return true;
  }

  Future<bool> _commitJournaledCollection(
    StarSyncCollection collection,
    StarSyncState state,
    Map<String, Object?> live,
    Map<String, Object?> local,
    Map<String, dynamic> next,
  ) async {
    final name = collection.name;
    final previous = state.collectionStates[name];
    final hadPrevious = state.collectionStates.containsKey(name);
    void restoreState() {
      if (hadPrevious) {
        state.collectionStates[name] = previous;
      } else {
        state.collectionStates.remove(name);
      }
    }
    final guard = _writeGuard(state);
    final pending = <String, dynamic>{
      ...Map<String, dynamic>.from(previous as Map? ?? {}),
      'pendingLocalCommit': true,
    };
    state.collectionStates[name] = pending;
    try {
      // Persist before a WebView operation can mutate independently of Dart.
      await _saveState();
    } on Object {
      restoreState();
      rethrow;
    }
    var applied = false;
    var marked = pending;
    try {
      _assertWriteCurrent(guard);
      applied = await collection.applyLocal(
        live, basedOn: local, stillCurrent: guard,
      );
      if (applied) {
        _assertWriteCurrent(guard);
        marked = <String, dynamic>{...next, 'pendingLocalCommit': true};
        state.collectionStates[name] = marked;
        await _saveState();
        _assertWriteCurrent(guard);
      }
    } on Object {
      // The bridge may have lost its acknowledgement after writing. Never
      // infer a new user edit from this uncertain local value on retry/restart.
      state.collectionStates[name] = marked;
      state.disabledCollections.add(name);
      throw _CollectionCommitUncertain();
    }
    // A false result proves no writes occurred (CAS/pre-invocation refusal).
    // A true result has a durable marked baseline. Neither case needs rollback.
    if (applied) {
      state.collectionStates[name] = next;
    } else {
      restoreState();
    }
    try {
      await _saveState();
    } on Object {
      state.collectionStates[name] = marked;
      state.disabledCollections.add(name);
      throw _CollectionCommitUncertain();
    }
    _assertWriteCurrent(guard);
    return applied;
  }

  Future<({bool changed, int skipped})> _syncCollection(
    StarSyncCollection collection,
    StarSyncTransport transport,
    StarSyncState state,
  ) async {
    final name = collection.name;
    if ((state.collectionStates[name] as Map?)?['pendingLocalCommit'] == true) {
      state.disabledCollections.add(name);
      throw _CollectionCommitUncertain();
    }
    if (name == 'report-drafts' && !await _prepareLocalDrafts(state)) {
      return (changed: false, skipped: 0);
    }
    if (!RegExp(r'^[a-z0-9-]+$').hasMatch(name) ||
        _collections.where((item) => item.name == name).length != 1) {
      throw ArgumentError('Invalid or duplicate collection name');
    }
    final stored = Map<String, dynamic>.from(
      state.collectionStates[name] as Map? ?? {},
    );
    var local = await collection.readLocal();
    if (!await _accountMatches(state)) throw const _AccountChanged();
    if (stored['pendingDiscardLocal'] == true) {
      if (local == null) {
        _refuseCollection(state, name);
        await _saveState();
        return (changed: false, skipped: 0);
      }
      final live = <String, Object?>{};
      for (final entry in (stored['records'] as Map? ?? {}).entries) {
        if (entry.key is! String) throw const StarSyncFormatException();
        final record = StarSyncCollectionRecord.fromJson(
          entry.value,
          entry.key as String,
        );
        if (!record.deleted) live[record.key] = record.value;
      }
      if (!await _accountMatches(state)) throw const _AccountChanged();
      _assertCurrentAccount(state);
      final next = Map<String, dynamic>.from(stored)
        ..remove('pendingDiscardLocal')
        ..remove('pendingApplyRetry')
        ..remove('applyRefusals');
      if (!await _commitCollection(
        collection, state, collection.restoreSnapshot(live), local, next,
      )) {
        _refuseCollection(state, name);
        await _saveState();
        return (changed: false, skipped: 0);
      }
      if (!await _accountMatches(state)) throw const _AccountChanged();
      stored
        ..clear()
        ..addAll(next);
      local = await collection.readLocal();
      if (!await _accountMatches(state)) throw const _AccountChanged();
    }
    if (local == null && name != 'report-drafts') {
      return (changed: false, skipped: 0);
    }
    final previousRecords = <String, StarSyncCollectionRecord>{};
    for (final entry in (stored['records'] as Map? ?? {}).entries) {
      if (entry.key is String) {
        previousRecords[entry.key as String] =
            StarSyncCollectionRecord.fromJson(entry.value, entry.key as String);
      }
    }
    var clock = stored['clock'] as int? ?? 0;
    final oldCache = Map<String, dynamic>.from(
      stored['remoteCache'] as Map? ?? {},
    );
    final cache = <String, dynamic>{};
    final documents = <StarSyncCollectionDocument>[];
    var skipped = 0;
    final directory = 'sync/$name';
    final entries = await transport.list(directory);
    for (final entry in entries) {
      final prefix = '$directory/';
      if (!entry.path.startsWith(prefix)) continue;
      final deviceId = entry.path.substring(prefix.length);
      if (deviceId.isEmpty ||
          deviceId.contains('/') ||
          deviceId == state.deviceId) {
        continue;
      }
      final previous = oldCache[deviceId] as Map?;
      final etag = entry.etag;
      StarSyncCollectionDocument? document;
      try {
        if (state.retiredKeyIds.isEmpty &&
            previous != null &&
            etag != null &&
            etag.isNotEmpty &&
            etag == previous['etag']) {
          document = StarSyncCollectionDocument.fromJson(previous['document']);
        } else {
          final object = await transport.get(
            entry.path,
            maxBytes: _collectionMaxBytes,
          );
          if (object == null) continue;
          final fileKeyId = starSyncFileKeyId(object.bytes);
          if (fileKeyId != null && fileKeyId != state.keyId) {
            if (state.retiredKeyIds.containsKey(fileKeyId)) {
              final latest = await transport.get(
                entry.path,
                maxBytes: _collectionMaxBytes,
              );
              if (latest != null &&
                  starSyncFileKeyId(latest.bytes) == fileKeyId) {
                if (!await _accountMatches(state)) {
                  throw const _AccountChanged();
                }
                _assertCurrentAccount(state);
                await transport.delete(entry.path);
              }
            }
            continue;
          }
          final plain = await decryptStarSyncFile(
            dataKey: starSyncKeyFromBytes(base64Decode(state.dataKey)),
            keyId: state.keyId,
            expectedDeviceId: deviceId,
            bytes: object.bytes,
          );
          document = StarSyncCollectionDocument.fromJson(
            jsonDecode(utf8.decode(plain)),
          );
        }
        if (document.collection != name ||
            document.deviceId != deviceId ||
            document.account != state.boundAccount) {
          throw const StarSyncFormatException();
        }
        documents.add(document);
        cache[deviceId] = {'etag': entry.etag, 'document': document.toJson()};
      } on StarSyncDecryptException {
        skipped++;
      } on StarSyncFormatException {
        skipped++;
      } on FormatException {
        skipped++;
      } on TypeError {
        skipped++;
      }
    }
    local = await collection.readLocal();
    if (!await _accountMatches(state)) throw const _AccountChanged();
    if (local == null) {
      final remoteMerged = mergeStarSyncCollectionRecords([
        previousRecords,
        ...documents.map((document) => document.records),
      ]);
      if (stored['pendingApplyRetry'] == true ||
          starSyncCanonicalJson(
                remoteMerged.map((key, value) => MapEntry(key, value.toJson())),
              ) !=
              starSyncCanonicalJson(
                previousRecords.map(
                  (key, value) => MapEntry(key, value.toJson()),
                ),
              )) {
        _refuseCollection(state, name);
      }
      return (changed: false, skipped: skipped);
    }
    for (final document in documents) {
      clock = max(clock, document.clock);
      for (final record in document.records.values) {
        clock = max(clock, record.clock);
      }
    }
    final reconciled = Map<String, StarSyncCollectionRecord>.from(
      previousRecords,
    );
    final remoteRecords = mergeStarSyncCollectionRecords(
      documents.map((document) => document.records),
    );
    final remoteKeys = {
      for (final document in documents) ...document.records.keys,
    };
    final preferRemote =
        collection.preferRemoteOnFirstSync && !stored.containsKey('records');
    final pendingKeys = stored['pendingBulkReplaceKeys'];
    final snapshot = stored['pendingBulkReplaceLocalKeys'];
    final keys = {
      ...previousRecords.keys,
      ...local.keys,
      if (snapshot is List) ...snapshot.whereType<String>(),
      if (snapshot == null && pendingKeys is List)
        ...pendingKeys.whereType<String>(),
    }.toList()..sort();
    for (final key in keys) {
      final old = previousRecords[key];
      if (local.containsKey(key)) {
        final value = local[key];
        final hash = starSyncValueHash(value);
        final bulkReplace =
            stored['pendingBulkReplace'] == true &&
            (pendingKeys == null ||
                (pendingKeys is List && pendingKeys.contains(key)));
        if (bulkReplace ||
            (old == null && !(preferRemote && remoteKeys.contains(key))) ||
            (old != null && old.deleted) ||
            (old != null && old.valueHash != hash)) {
          final remote = remoteRecords[key];
          if (!bulkReplace &&
              remote != null &&
              !remote.deleted &&
              remote.clock > (old?.clock ?? -1)) {
            final localEditedAt = collection.editedAt(value);
            final remoteEditedAt = collection.editedAt(remote.value);
            // Reconnecting must not promote an older offline draft over a
            // newer edit that this device has not observed yet.
            if (localEditedAt != null &&
                remoteEditedAt != null &&
                remoteEditedAt > localEditedAt) {
              continue;
            }
          }
          reconciled[key] = StarSyncCollectionRecord(
            key: key,
            value: value,
            deleted: false,
            clock: ++clock,
            deviceId: state.deviceId,
            valueHash: hash,
          );
        }
      } else if (!collection.growOnly &&
          ((stored['pendingBulkReplace'] == true &&
                  ((snapshot is List && snapshot.contains(key)) ||
                      (snapshot == null &&
                          pendingKeys is List &&
                          pendingKeys.contains(key)))) ||
              (stored['pendingBulkReplace'] != true &&
                  old != null &&
                  !old.deleted))) {
        reconciled[key] = StarSyncCollectionRecord(
          key: key,
          value: null,
          deleted: true,
          clock: ++clock,
          deviceId: state.deviceId,
          valueHash: starSyncValueHash(null),
        );
      }
    }
    final merged = mergeStarSyncCollectionRecords([
      reconciled,
      ...documents.map((document) => document.records),
    ]);
    final maxLive = collection.maxLive;
    final order = collection.order;
    if (maxLive != null && order != null) {
      final ordered = merged.values.where((record) => !record.deleted).toList()
        ..sort((a, b) {
          final comparison = order(b.value).compareTo(order(a.value));
          return comparison != 0 ? comparison : a.key.compareTo(b.key);
        });
      for (final record in ordered.skip(maxLive)) {
        merged[record.key] = StarSyncCollectionRecord(
          key: record.key,
          value: null,
          deleted: true,
          clock: ++clock,
          deviceId: state.deviceId,
          valueHash: starSyncValueHash(null),
        );
      }
    }
    final live = <String, Object?>{
      for (final record in merged.values)
        if (!record.deleted) record.key: record.value,
    };
    final document = StarSyncCollectionDocument(
      collection: name,
      deviceId: state.deviceId,
      account: state.boundAccount,
      clock: clock,
      records: merged,
    );
    final json = starSyncCanonicalJson(document.toJson());
    final hash = sha256.convert(utf8.encode(json)).toString();
    final path = '$directory/${state.deviceId}';
    List<int>? encrypted;
    if (hash != stored['lastUploadedHash'] ||
        !entries.any((entry) => entry.path == path)) {
      encrypted = await encryptStarSyncFile(
        dataKey: starSyncKeyFromBytes(base64Decode(state.dataKey)),
        keyId: state.keyId,
        deviceId: state.deviceId,
        plaintext: utf8.encode(json),
      );
      if (encrypted.length > _collectionMaxBytes) throw _CollectionTooLarge();
    }
    final changed = starSyncCanonicalJson(local) != starSyncCanonicalJson(live);
    if (!await _accountMatches(state)) throw const _AccountChanged();
    _assertCurrentAccount(state);
    final next = <String, dynamic>{
      'clock': clock,
      'records': merged.map((key, value) => MapEntry(key, value.toJson())),
      'remoteCache': cache,
      'lastUploadedHash': stored['lastUploadedHash'],
    };
    if (!await _commitCollection(collection, state, live, local, next)) {
      _refuseCollection(state, name);
      return (changed: false, skipped: skipped);
    }
    if (encrypted != null) {
      _assertCurrentAccount(state);
      await transport.ensureDirectory(directory);
      if (!await _accountMatches(state)) throw const _AccountChanged();
      _assertCurrentAccount(state);
      await transport.put(path, encrypted);
      next['lastUploadedHash'] = hash;
      await _saveState();
    }
    return (changed: changed, skipped: skipped);
  }

  bool _needsGoogleSignIn(Object error) => switch (error) {
    StarSyncGoogleAuthException(:final kind) =>
      kind == StarSyncGoogleAuthErrorKind.notSignedIn ||
          kind == StarSyncGoogleAuthErrorKind.revoked,
    StarSyncTransportException(:final kind) =>
      kind == StarSyncTransportErrorKind.auth,
    _ => false,
  };

  String _errorMessage(Object error) {
    if (error is StarSyncQuotaExceeded) return starSyncGoogleQuotaMessage;
    if (error is StateError && error.message == 'missing keyring') {
      return '同期データが見つかりません';
    }
    if (error is StarSyncTransportException) {
      return switch (error.kind) {
        StarSyncTransportErrorKind.auth => '認証に失敗しました',
        StarSyncTransportErrorKind.storageFull => 'Google ドライブの空き容量が足りません',
        StarSyncTransportErrorKind.driveDisabled => '組織の管理者が Google ドライブの利用を制限しています。別の Google アカウントをお試しください',
        StarSyncTransportErrorKind.tls => '証明書を確認できませんでした',
        StarSyncTransportErrorKind.server =>
          'サーバーエラー (HTTP ${error.statusCode})',
        _ => '接続できませんでした',
      };
    }
    return '同期できませんでした';
  }

  /// [noted] marks a change already reported through [noteLocalChange].
  void scheduleSync({
    Duration delay = const Duration(seconds: 5),
    StarSyncTrigger trigger = StarSyncTrigger.localChange,
    bool Function()? shouldSync,
    void Function(StarSyncResult)? onResult,
    bool noted = false,
  }) {
    if (trigger == StarSyncTrigger.localChange && !noted) noteLocalChange();
    if (_config == null) {
      return;
    }
    _timer?.cancel();
    if (trigger == StarSyncTrigger.localChange && _backgroundWake != null) {
      delay = Duration.zero;
    }
    if (trigger == StarSyncTrigger.localChange) {
      _unsentEdit = true;
      unawaited(
        _queue
            .run(() async {
              if (_state != null) {
                _state!.pendingLocalChange = true;
                await _saveState();
              }
            })
            .catchError((Object _) {}),
      );
    }
    _timer = _timerFactory(delay, () {
      if (canSync?.call() == false || (shouldSync != null && !shouldSync())) {
        return;
      }
      unawaited(
        _startSync(trigger)
            .then<void>((result) {
              onResult?.call(result);
            })
            .catchError((Object _) {}),
      );
    });
  }

  /// Sends an edit still waiting for its timer. A phone stops the timer when
  /// the app leaves the screen, which would keep the edit from other devices
  /// until the app is opened here again.
  Future<void> flushLocalChange() async {
    if (!_unsentEdit || _config == null || canSync?.call() == false) return;
    _timer?.cancel();
    try {
      await _startSync(StarSyncTrigger.localChange);
    } on Object {
      // The change stays pending, and the status holds the error.
    }
  }

  void pauseTimers() {
    _timer?.cancel();
    _cooldownTimer?.cancel();
    _applyRetryTimer?.cancel();
    _quotaTimer?.cancel();
    final wake = _backgroundWake;
    if (wake != null && !wake.isCompleted) wake.complete();
    _backgroundWake = null;
  }

  void dispose() {
    _disposed = true;
    _quotaMeter.usage.removeListener(_quotaChanged);
    pauseTimers();
  }

  /// [collections] limits the collection restore marker to the collections
  /// the restored data actually contains; null marks every collection.
  /// A null key set marks all present entries in that collection.
  Future<void> withBulkReplace(
    Future<void> Function() replace, {
    bool stars = true,
    Map<String, Set<String>?>? collections,
    Set<String>? starIdsAfterRestore,
    Map<String, Set<String>>? collectionKeysAfterRestore,
  }) => _queue.runExclusive(() async {
    final state = _state;
    final previous = state?.pendingBulkReplace;
    final previousStarIds = state?.pendingBulkReplaceStarIds;
    final previousCollections = state == null
        ? null
        : Map<String, dynamic>.from(state.collectionStates);
    await markBulkReplace(
      stars: stars,
      collections: collections,
      starIdsAfterRestore: starIdsAfterRestore,
      collectionKeysAfterRestore: collectionKeysAfterRestore,
    );
    try {
      await replace();
    } on Object {
      if (state != null && identical(_state, state)) {
        state.pendingBulkReplace = previous!;
        state.pendingBulkReplaceStarIds = previousStarIds;
        state.collectionStates = previousCollections!;
        await _saveState();
      }
      rethrow;
    }
    if (state != null && identical(_state, state)) {
      final restoredStars = stars && starIdsAfterRestore == null
          ? await activityStore.loadStarredMessages()
          : null;
      final snapshots = <String, List<String>?>{};
      for (final collection in _collections) {
        if ((collections == null || collections.containsKey(collection.name)) &&
            !(collectionKeysAfterRestore?.containsKey(collection.name) ??
                false)) {
          final local = await collection.readLocal();
          snapshots[collection.name] = local == null
              ? null
              : (local.keys.toList()..sort());
        }
      }
      if (restoredStars != null) {
        state.pendingBulkReplaceStarIds = {
          ...?state.pendingBulkReplaceStarIds,
          for (final star in restoredStars)
            if (star.isValid) star.id,
        };
      }
      final nextCollections = Map<String, dynamic>.from(state.collectionStates);
      for (final entry in snapshots.entries) {
        final current = Map<String, dynamic>.from(
          state.collectionStates[entry.key] as Map? ?? {},
        );
        final previousKeys = current['pendingBulkReplaceLocalKeys'];
        final snapshot = entry.value;
        if (snapshot != null) {
          // Union with an earlier unsynced restore, so a deletion made after
          // that restore is still recognised as a deletion.
          current['pendingBulkReplaceLocalKeys'] = {
            ...?(previousKeys as List?)?.cast<String>(),
            ...snapshot,
          }.toList()..sort();
        }
        nextCollections[entry.key] = current;
      }
      state.collectionStates = nextCollections;
      await _saveState();
    }
  });

  Future<void> markBulkReplace({
    bool stars = true,
    Map<String, Set<String>?>? collections,
    Set<String>? starIdsAfterRestore,
    Map<String, Set<String>>? collectionKeysAfterRestore,
  }) => _queue.run(() async {
    if (_state == null) {
      return;
    }
    final previous = _state!.pendingBulkReplace;
    final previousStarIds = _state!.pendingBulkReplaceStarIds;
    final previousCollections = _state!.collectionStates;
    if (stars) {
      _state!.pendingBulkReplace = true;
      if (!previous) _state!.pendingBulkReplaceStarIds = null;
      if (starIdsAfterRestore != null) {
        _state!.pendingBulkReplaceStarIds = {
          ...?_state!.pendingBulkReplaceStarIds,
          ...starIdsAfterRestore,
        };
      }
    }
    final nextCollections = Map<String, dynamic>.from(previousCollections);
    for (final name in _collectionNames()) {
      if (collections != null && !collections.containsKey(name)) continue;
      final current = Map<String, dynamic>.from(
        previousCollections[name] as Map? ?? {},
      );
      final pending = current['pendingBulkReplace'] == true;
      final previousKeys = current['pendingBulkReplaceKeys'];
      final restoredKeys = collections?[name];
      current['pendingBulkReplace'] = true;
      // An earlier unsynced restore keeps its snapshot so the next one
      // can union into it.
      if (!pending) current['pendingBulkReplaceLocalKeys'] = null;
      final snapshot = collectionKeysAfterRestore?[name];
      if (snapshot != null) {
        current['pendingBulkReplaceLocalKeys'] = {
          ...?(current['pendingBulkReplaceLocalKeys'] as List?)?.cast<String>(),
          ...snapshot,
        }.toList()..sort();
      }
      // null means "every key"; once any restore covered every key, the
      // union stays "every key" until the next sync.
      current['pendingBulkReplaceKeys'] =
          restoredKeys == null || (pending && previousKeys == null)
          ? null
          : ({
              ...?(previousKeys as List?)?.cast<String>(),
              ...restoredKeys,
            }.toList()..sort());
      nextCollections[name] = current;
    }
    _state!.collectionStates = nextCollections;
    try {
      await _saveState();
    } on Object {
      // The restore aborts; a stale marker would turn a later unstar into
      // a restore omission.
      _state!.pendingBulkReplace = previous;
      _state!.pendingBulkReplaceStarIds = previousStarIds;
      _state!.collectionStates = previousCollections;
      rethrow;
    }
  });

  Future<StarSyncKeyring> _readKeyring(StarSyncTransport transport) async {
    final object = await transport.get(_keyringPath);
    if (object == null) {
      throw StateError('missing keyring');
    }
    return StarSyncKeyring.fromJson(jsonDecode(utf8.decode(object.bytes)));
  }

  Future<List<StarSyncDeviceInfo>> listDevices() => _queue.run(() async {
    await _requireBoundAccount();
    final transport = _transportFactory(_config!);
    try {
      final entries = await transport.list(_deviceDirectory);
      final devices = <String, StarSyncDeviceInfo>{};
      void addEntry(StarSyncRemoteEntry entry, String directory) {
        final prefix = '$directory/';
        if (!entry.path.startsWith(prefix)) return;
        final id = entry.path.substring(prefix.length);
        if (id.isEmpty || id.contains('/')) return;
        final previous = devices[id]?.lastModified;
        final modified = entry.lastModified;
        devices[id] = StarSyncDeviceInfo(
          deviceId: id,
          lastModified:
              previous == null ||
                  (modified != null && modified.isAfter(previous))
              ? modified
              : previous,
          isThisDevice: id == _state!.deviceId,
        );
      }

      for (final entry in entries) {
        addEntry(entry, _deviceDirectory);
      }
      for (final name in _collectionNames()) {
        final directory = 'sync/$name';
        for (final entry in await transport.list(directory)) {
          addEntry(entry, directory);
        }
      }
      return devices.values.toList();
    } finally {
      transport.close();
    }
  });

  Future<void> _requireBackupAccount() async {
    await _requireBoundAccount();
    if (_state!.localReviewRequired) {
      throw StateError('Account review required');
    }
  }

  void _validateBackupDevice(String deviceId) {
    validateStarSyncPath(deviceId);
    if (deviceId.contains('/')) throw ArgumentError('Invalid device');
  }

  bool shouldUploadAutomaticBackup(DateTime now) {
    final state = _state;
    if (_disposed ||
        canUploadAutomaticBackup?.call() == false ||
        _config == null ||
        state == null ||
        state.pendingStarCommit ||
        state.localReviewRequired ||
        _currentAccount() != state.boundAccount ||
        _currentAccount() == null) {
      return false;
    }
    final last = state.lastBackupUploadAt;
    return last == null || now.difference(last) >= const Duration(hours: 24);
  }

  void _requireAutomaticBackupAllowed() {
    if (_disposed ||
        _state?.pendingStarCommit == true ||
        canUploadAutomaticBackup?.call() == false) {
      throw _AutomaticBackupCancelled();
    }
  }

  Future<bool> uploadAutomaticBackupIfDue(Future<List<int>> Function() build) =>
      _queue.runExclusive(() async {
        if (!shouldUploadAutomaticBackup(_now())) {
          _pendingAutomaticBackup = null;
          return false;
        }
        try {
          final quotaAllowed = await _allowsAutomaticQuota(100);
          _requireAutomaticBackupAllowed();
          if (!quotaAllowed) {
            _pendingAutomaticBackup = build;
            unawaited(_scheduleQuotaRetry());
            _publish();
            return false;
          }
          final bytes = await build();
          _requireAutomaticBackupAllowed();
          await uploadBackup(bytes, automatic: true);
          _pendingAutomaticBackup = null;
          return true;
        } on _AutomaticBackupCancelled {
          _pendingAutomaticBackup = null;
          return false;
        } on StarSyncQuotaExceeded catch (error) {
          _pendingAutomaticBackup = build;
          unawaited(_scheduleQuotaRetry(error.units));
          return false;
        }
      });

  /// [expectedAccount] and [expectedGeneration], captured before the caller
  /// read the data in [bytes], keep a snapshot from going to an account that
  /// was set up while it was being built.
  Future<void> uploadBackup(
    List<int> bytes, {
    bool automatic = false,
    String? expectedAccount,
    int? expectedGeneration,
  }) =>
      _queue.run(() async {
        if (automatic) _requireAutomaticBackupAllowed();
        if (expectedAccount != null &&
            !isBoundAccountCurrent(
              expectedAccount: expectedAccount,
              expectedGeneration: expectedGeneration ?? _accountGeneration,
            )) {
          throw const StarSyncAccountMismatchException();
        }
        await _requireBackupAccount();
        if (automatic) _requireAutomaticBackupAllowed();
        final state = _state!;
        final transport = _transportFactory(_config!);
        if (transport is StarSyncGoogleDriveTransport) {
          transport.automatic = automatic;
        }
        try {
          final keyring = await _readKeyring(transport);
          if (automatic) _requireAutomaticBackupAllowed();
          if (keyring.keyId != state.keyId) {
            throw StateError('Sync key has changed');
          }
          final createdAt = _now().toUtc();
          final encrypted = await encryptStarSyncFile(
            dataKey: starSyncKeyFromBytes(base64Decode(state.dataKey)),
            keyId: state.keyId,
            deviceId: state.deviceId,
            kind: 'backup',
            plaintext: utf8.encode(
              jsonEncode({
                'schema': 1,
                'account': state.boundAccount,
                'deviceId': state.deviceId,
                'createdAt': createdAt.toIso8601String(),
                'payload': base64Encode(bytes),
              }),
            ),
          );
          _assertCurrentAccount(state);
          await transport.ensureDirectory(_backupDirectory);
          await _requireBackupAccount();
          _assertCurrentAccount(state);
          if (automatic) _requireAutomaticBackupAllowed();
          if (automatic && transport is StarSyncGoogleDriveTransport) {
            await transport.put(
              '$_backupDirectory/${state.deviceId}',
              encrypted,
              beforeSend: _requireAutomaticBackupAllowed,
            );
          } else {
            await transport.put('$_backupDirectory/${state.deviceId}', encrypted);
          }
          state.lastBackupUploadAt = _now().toUtc();
          if (state.lastError == 'バックアップを保存できませんでした') {
            state.lastError = null;
          }
          await _saveState();
          _publish();
        } on _AutomaticBackupCancelled {
          rethrow;
        } on Object catch (error) {
          if (_needsGoogleSignIn(error) &&
              (state.status == StarSyncStatus.ok ||
                  state.status == StarSyncStatus.error)) {
            state.status = StarSyncStatus.needsGoogleSignIn;
            state.lastError = 'Google へのログインが必要です';
            state.cooldownUntil = null;
            await _saveState();
          } else {
            state.lastError ??= 'バックアップを保存できませんでした';
          }
          _publish();
          rethrow;
        } finally {
          transport.close();
        }
      });

  Future<List<StarSyncBackupInfo>> listBackups() => _queue.run(() async {
    await _requireBackupAccount();
    final transport = _transportFactory(_config!);
    try {
      final entries = await transport.list(_backupDirectory);
      final result = <StarSyncBackupInfo>[];
      for (final entry in entries) {
        const prefix = '$_backupDirectory/';
        if (!entry.path.startsWith(prefix)) continue;
        final id = entry.path.substring(prefix.length);
        try {
          _validateBackupDevice(id);
        } on ArgumentError {
          continue;
        }
        result.add(
          StarSyncBackupInfo(
            deviceId: id,
            lastModified: entry.lastModified,
            isThisDevice: id == _state!.deviceId,
          ),
        );
      }
      await _requireBackupAccount();
      return result;
    } finally {
      transport.close();
    }
  });

  Future<List<int>> downloadBackup(String deviceId) => _queue.run(() async {
    await _requireBackupAccount();
    _validateBackupDevice(deviceId);
    final state = _state!;
    final transport = _transportFactory(_config!);
    try {
      final remote = await transport.get(
        '$_backupDirectory/$deviceId',
        maxBytes: 32 * 1024 * 1024,
      );
      if (remote == null) throw StateError('Backup not found');
      List<int> plaintext;
      try {
        plaintext = await decryptStarSyncFile(
          dataKey: starSyncKeyFromBytes(base64Decode(state.dataKey)),
          keyId: state.keyId,
          expectedDeviceId: deviceId,
          kind: 'backup',
          bytes: remote.bytes,
        );
      } on StarSyncFormatException {
        throw const FormatException('Invalid backup kind, device, or key');
      } on StarSyncDecryptException {
        throw const FormatException('Cannot decrypt backup with this key');
      }
      final Object? data = jsonDecode(utf8.decode(plaintext));
      if (data is! Map ||
          data['schema'] != 1 ||
          data['deviceId'] != deviceId ||
          data['createdAt'] is! String ||
          DateTime.tryParse(data['createdAt'] as String) == null ||
          data['payload'] is! String) {
        throw const FormatException('Invalid backup contents');
      }
      if (data['account'] != state.boundAccount) {
        throw const FormatException('Backup account does not match');
      }
      await _requireBackupAccount();
      return base64Decode(data['payload'] as String);
    } finally {
      transport.close();
    }
  });

  Future<void> deleteBackup(String deviceId) => _queue.run(() async {
    await _requireBackupAccount();
    _validateBackupDevice(deviceId);
    final transport = _transportFactory(_config!);
    try {
      await _requireBackupAccount();
      _assertCurrentAccount(_state!);
      await transport.delete('$_backupDirectory/$deviceId');
    } finally {
      transport.close();
    }
  });

  Future<void> deleteDeviceFile(String deviceId) => _queue.run(() async {
    await _requireBoundAccount();
    validateStarSyncPath(deviceId);
    if (deviceId.contains('/') || deviceId == _state!.deviceId) {
      throw ArgumentError('Invalid device');
    }
    final transport = _transportFactory(_config!);
    try {
      await _requireBoundAccount();
      _assertCurrentAccount(_state!);
      await transport.delete('$_deviceDirectory/$deviceId');
      await _requireBoundAccount();
      _assertCurrentAccount(_state!);
      await transport.delete('$_backupDirectory/$deviceId');
      for (final name in _collectionNames(forDeletion: true)) {
        await _requireBoundAccount();
        _assertCurrentAccount(_state!);
        await transport.delete('sync/$name/$deviceId');
      }
    } finally {
      transport.close();
    }
  });

  Future<void> disable({bool deleteOwnRemoteFile = false}) =>
      _queue.run(() async {
        _timer?.cancel();
        _cooldownTimer?.cancel();
        _applyRetryTimer?.cancel();
        _quotaTimer?.cancel();
        _pendingAutomaticBackup = null;
        final wake = _backgroundWake;
        if (wake != null && !wake.isCompleted) wake.complete();
        _backgroundWake = null;
        if (deleteOwnRemoteFile && _config != null && _state != null) {
          final transport = _transportFactory(_config!);
          try {
            await _requireBoundAccount();
            _assertCurrentAccount(_state!);
            await transport.delete('$_deviceDirectory/${_state!.deviceId}');
            for (final name in _collectionNames(forDeletion: true)) {
              await _requireBoundAccount();
              _assertCurrentAccount(_state!);
              await transport.delete('sync/$name/${_state!.deviceId}');
            }
          } finally {
            transport.close();
          }
        }
        final state = _state;
        final legacy =
            (state?.collectionStates['report-drafts'] as Map?)?['clearBefore'];
        final pending = state?.pendingLocalClear[_deferredDraftClearKey];
        if (legacy is String) await _recordDraftClear(legacy);
        if (pending != null) await _recordDraftClear(pending);
        await _storage.delete(key: starSyncConfigKey);
        await _storage.delete(key: starSyncStateKey);
        _config = null;
        _state = null;
        _publish();
      });
}
