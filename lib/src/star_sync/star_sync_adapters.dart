import 'dart:convert';

import '../gakujo_activity_store.dart';
import '../gakujo_app_settings.dart';
import '../gakujo_backup_import.dart';
import '../gakujo_local_prefs_store.dart';
import '../secure_storage_transaction.dart';
import 'star_sync_collections.dart';
import 'star_sync_document.dart';
import 'star_sync_engine.dart' show StarSyncAccountMismatchException;

void _checkAccount(bool Function()? stillCurrent) {
  if (stillCurrent != null && !stillCurrent()) {
    throw const StarSyncAccountMismatchException();
  }
}

// Credentials,
// 2FA secrets, download paths and save mode, and page mode are not portable.
const starSyncPortableSettingKeys = <String>[
  'disabledFeatureFlags',
  'calendarImportSettings',
  'messageExcludeKeywords',
  'notificationTopics',
  'messageNotification',
  'notificationPreferences',
];

Map<String, Object?> exportStarSyncPortableSettings(
  GakujoAppSettings settings,
) => {
  'disabledFeatureFlags':
      settings.disabledFeatureFlags
          .map((flag) => flag.storageValue)
          .toList()
        ..sort(),
  'calendarImportSettings': settings.calendarImportSettings.toJson(),
  'messageExcludeKeywords': settings.messageExcludeKeywords,
  'notificationTopics': encodeNotificationTopics(settings.notificationTopics),
  'messageNotification': settings.messageNotification.toJson(),
  'notificationPreferences': settings.notificationPreferences.toJson(),
};

GakujoBackupImport importStarSyncPortableSettings(
  GakujoAppSettings current,
  Map<String, Object?> incoming,
) {
  final before = exportStarSyncPortableSettings(current);
  final changed = <String, Object?>{
    for (final key in starSyncPortableSettingKeys)
      if (incoming.containsKey(key) &&
          starSyncCanonicalJson(incoming[key]) !=
              starSyncCanonicalJson(before[key]))
        key: incoming[key],
  };
  final parsed = parseGakujoBackup(
    jsonEncode({'version': 2, ...changed}),
    currentReminderOffsets: current.notificationPreferences.reminderOffsets,
  );
  return GakujoBackupImport(
    version: 2,
    disabledFeatureFlags: parsed.disabledFeatureFlags,
    calendarImportSettings: parsed.calendarImportSettings,
    messageExcludeKeywords: parsed.messageExcludeKeywords,
    notificationTopics: parsed.notificationTopics,
    messageNotification: changed.containsKey('messageNotification')
        ? parsed.messageNotification
        : null,
    notificationPreferences: parsed.notificationPreferences,
  );
}

class StarSyncFavoritesCollection extends StarSyncCollection {
  StarSyncFavoritesCollection(this.store, {this.onChanged});

  final GakujoActivityStore store;
  final Future<void> Function()? onChanged;

  @override
  BackupStorageParticipant get localCommitStorage => store.favoritesStorage;

  @override
  String get name => 'favorites';
  @override
  bool get growOnly => false;
  @override
  int? get maxLive => 30;
  @override
  Comparable Function(Object?)? get order =>
      (value) =>
          DateTime.tryParse((value as Map)['addedAt']?.toString() ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

  @override
  Future<Map<String, Object?>> readLocal() async => {
    for (final page in await store.loadFavoritesForBackup())
      page.durableUrl: {
        'title': page.title,
        'addedAt': page.addedAt.toIso8601String(),
      },
  };

  @override
  Future<bool> applyLocal(
    Map<String, Object?> entries, {
    required Map<String, Object?> basedOn,
    bool Function()? stillCurrent,
  }) async {
    final applied = await applyLocalForSync(
      entries, basedOn: basedOn, stillCurrent: stillCurrent,
    );
    if (applied) await localCommitCompleted(entries, basedOn: basedOn);
    return applied;
  }

  @override
  Future<bool> applyLocalForSync(
    Map<String, Object?> entries, {
    required Map<String, Object?> basedOn,
    bool Function()? stillCurrent,
  }) => store.compareAndReplaceFavorites([
      for (final entry in entries.entries)
        if (entry.value is Map)
          GakujoFavoritePage.fromJson({
            ...(entry.value as Map),
            'url': entry.key,
          }),
    ], basedOn: basedOn, beforeWrite: () => _checkAccount(stillCurrent));

  @override
  Future<void> localCommitCompleted(
    Map<String, Object?> entries, {
    required Map<String, Object?> basedOn,
  }) async {
    if (starSyncCanonicalJson(entries) != starSyncCanonicalJson(basedOn)) {
      await onChanged?.call();
    }
  }
}

class StarSyncNotifiedDeadlinesCollection extends StarSyncCollection {
  StarSyncNotifiedDeadlinesCollection(this.store);

  final GakujoActivityStore store;

  @override
  String get name => 'notified-deadlines';
  @override
  bool get growOnly => true;
  @override
  int? get maxLive => 1000;
  @override
  Comparable Function(Object?)? get order =>
      (value) => DateTime.parse(value as String);

  @override
  Future<Map<String, Object?>> readLocal() async => {
    for (final entry
        in (await store.loadNotifiedDeadlineKeysWithTimes()).entries)
      entry.key: entry.value.toUtc().toIso8601String(),
  };

  @override
  Future<bool> applyLocal(
    Map<String, Object?> entries, {
    required Map<String, Object?> basedOn,
    bool Function()? stillCurrent,
  }) => store.compareAndReplaceNotifiedDeadlineKeysWithTimes({
    for (final entry in entries.entries)
      entry.key: DateTime.parse(entry.value as String),
  }, basedOn: basedOn, beforeWrite: () => _checkAccount(stillCurrent));
}

class StarSyncSettingsCollection extends StarSyncCollection {
  StarSyncSettingsCollection({
    required this.read,
    required this.apply,
    this.localCommitStorage,
    this.commitLock,
    this.applyWithCommit,
  }) {
    final options = [localCommitStorage, commitLock, applyWithCommit];
    if (options.any((value) => value != null) &&
        options.any((value) => value == null)) {
      throw ArgumentError('Settings commit requires storage, app lock and apply');
    }
  }

  @override
  final BackupStorageParticipant? localCommitStorage;
  final Future<bool> Function(Future<bool> Function())? commitLock;
  final StarSyncCommitApply? applyWithCommit;

  @override
  Future<bool> withLocalCommitLock(Future<bool> Function() operation) =>
      commitLock == null ? operation() : commitLock!(operation);

  @override
  Future<bool> applyLocalWithCommit(
    Map<String, Object?> entries, {
    required Map<String, Object?> basedOn,
    bool Function()? stillCurrent,
    required StarSyncLocalCommit commit,
  }) => applyWithCommit == null
      ? super.applyLocalWithCommit(
          entries, basedOn: basedOn, stillCurrent: stillCurrent, commit: commit,
        )
      : applyWithCommit!({
          for (final key in starSyncPortableSettingKeys)
            if (entries.containsKey(key)) key: entries[key],
        }, basedOn: basedOn, stillCurrent: stillCurrent, commit: commit);

  final Future<Map<String, Object?>> Function() read;
  final Future<bool> Function(
    Map<String, Object?>, {
    required Map<String, Object?> basedOn,
    bool Function()? stillCurrent,
  })
  apply;

  @override
  String get name => 'settings';
  @override
  bool get preferRemoteOnFirstSync => true;
  @override
  bool get growOnly => false;
  @override
  int? get maxLive => null;
  @override
  Comparable Function(Object?)? get order => null;

  @override
  Map<String, Object?> clearSnapshot(
    Map<String, Object?> current,
    Map<String, Object?> snapshot,
  ) {
    final defaults = exportStarSyncPortableSettings(const GakujoAppSettings());
    return {
      ...current,
      for (final key in starSyncPortableSettingKeys)
        if (snapshot.containsKey(key) &&
            current.containsKey(key) &&
            starSyncCanonicalJson(current[key]) ==
                starSyncCanonicalJson(snapshot[key]))
          key: defaults[key],
    };
  }

  @override
  Map<String, Object?> restoreSnapshot(Map<String, Object?> live) => {
    ...exportStarSyncPortableSettings(const GakujoAppSettings()),
    ...live,
  };

  @override
  Future<Map<String, Object?>> readLocal() => read();

  @override
  Future<bool> applyLocal(
    Map<String, Object?> entries, {
    required Map<String, Object?> basedOn,
    bool Function()? stillCurrent,
  }) => apply({
    for (final key in starSyncPortableSettingKeys)
      if (entries.containsKey(key)) key: entries[key],
  }, basedOn: basedOn, stillCurrent: stillCurrent);
}

// Separate from secure app settings so each device can opt out of appearance
// sync independently. Each key has its own clock, including color resets.
class StarSyncAppearanceCollection extends StarSyncCollection {
  StarSyncAppearanceCollection({
    required this.store,
    required this.operations,
    required this.publish,
  });

  final GakujoLocalPrefsStore store;
  final StorageOperationQueue operations;
  final void Function(GakujoAppearance) publish;

  @override
  String get name => 'appearance';
  @override
  bool get preferRemoteOnFirstSync => true;
  // Color resets write explicit nulls. Missing keys must never become
  // deletions: the last sync snapshot can restore a lost preferences file.
  @override
  bool get growOnly => true;
  @override
  int? get maxLive => null;
  @override
  Comparable Function(Object?)? get order => null;

  @override
  Future<Map<String, Object?>> readLocal() async =>
      (await store.load())?.appearanceValues ?? {};

  @override
  Future<bool> applyLocal(
    Map<String, Object?> entries, {
    required Map<String, Object?> basedOn,
    bool Function()? stillCurrent,
  }) => operations.runExclusive(() async {
    final values = appearanceFields(entries);
    final next = decodeAppearance(values);
    if (next == null) throw const StarSyncFormatException();
    final baseline = starSyncCanonicalJson(basedOn);
    final changed = starSyncCanonicalJson(values) != baseline;
    final applied = await store.updateAppearance((local) {
      if (stillCurrent?.call() == false ||
          starSyncCanonicalJson(local) != baseline) {
        return null;
      }
      return changed ? values : local;
    });
    if (!applied) return false;
    // The atomic write succeeded. Keep the UI consistent even if the
    // session expired during that write, then stop the sync.
    if (changed) publish(next);
    _checkAccount(stillCurrent);
    return true;
  });
}

class StarSyncReportDraftsCollection extends StarSyncCollection {
  StarSyncReportDraftsCollection({required this.read, required this.apply});

  @override
  bool get journalLocalApply => true;

  final Future<Map<String, Object?>?> Function() read;
  final Future<bool> Function(
    Map<String, Object?>, {
    required Map<String, Object?> basedOn,
    bool Function()? stillCurrent,
  })
  apply;

  @override
  String get name => 'report-drafts';
  @override
  bool get growOnly => false;
  @override
  int? get maxLive => null;
  @override
  Comparable Function(Object?)? get order => null;

  @override
  int? editedAt(Object? value) {
    if (value is! Map) return null;
    final savedAt = value['savedAt'];
    return savedAt is num && savedAt.isFinite ? savedAt.toInt() : null;
  }

  @override
  Future<Map<String, Object?>?> readLocal() => read();

  @override
  Future<bool> applyLocal(
    Map<String, Object?> entries, {
    required Map<String, Object?> basedOn,
    bool Function()? stillCurrent,
  }) => apply(entries, basedOn: basedOn, stillCurrent: stillCurrent);
}
