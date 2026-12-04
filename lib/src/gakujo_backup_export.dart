import 'dart:convert';

import 'gakujo_activity_store.dart';
import 'gakujo_app_settings.dart';
import 'gakujo_backup_import.dart';
import 'gakujo_download_history_store.dart';
import 'gakujo_external_url.dart';
import 'secure_storage_transaction.dart';

class GakujoBackupExportException implements Exception {
  const GakujoBackupExportException(this.message);

  final String message;

  @override
  String toString() => message;
}

String encodeGakujoBackupPayload(Map<String, Object?> payload) {
  final text = const JsonEncoder.withIndent('  ').convert(payload);
  if (utf8.encode(text).length > maxGakujoBackupBytes) {
    throw const GakujoBackupExportException('バックアップが大きすぎます（上限5 MiB）');
  }
  return text;
}

Future<Map<String, Object?>> readGakujoBackupPayload({
  required GakujoAppSettings Function() currentSettings,
  required GakujoAppSettingsStore settingsStore,
  required GakujoDownloadHistoryStore historyStore,
  required GakujoActivityStore activityStore,
  bool includeStarredMessages = true,
}) =>
    runWithBackupStorageLocks([
      settingsStore.backupStorage,
      historyStore.backupStorage,
      activityStore.backupStorage,
    ], () async {
      final history = await historyStore.load();
      final failedDownloads = await historyStore.loadFailedDownloads();
      final favorites = await activityStore.loadFavoritesForBackup();
      final starredMessages = includeStarredMessages
          ? await activityStore.loadStarredMessagesForBackup()
          : const <GakujoStarredMessage>[];
      final deadlines = await activityStore.loadDeadlinesForBackup();
      final notifiedDeadlineKeys =
          await activityStore.loadNotifiedDeadlineKeysForBackup();
      final reportLists = await activityStore.loadReportListsForBackup();
      return buildGakujoBackupPayload(
        appSettings: currentSettings(),
        downloadHistory: history,
        failedDownloads: failedDownloads,
        favorites: favorites,
        starredMessages: starredMessages,
        includeStarredMessages: includeStarredMessages,
        deadlines: deadlines,
        notifiedDeadlineKeys: notifiedDeadlineKeys,
        reportLists: reportLists,
      );
    });

Map<String, Object?> buildGakujoBackupPayload({
  required GakujoAppSettings appSettings,
  required Iterable<GakujoDownloadHistoryEntry> downloadHistory,
  required Iterable<GakujoFailedDownloadEntry> failedDownloads,
  required Iterable<GakujoFavoritePage> favorites,
  Iterable<GakujoStarredMessage> starredMessages = const [],
  bool includeStarredMessages = true,
  required Iterable<GakujoDeadlineEntry> deadlines,
  Iterable<String> notifiedDeadlineKeys = const [],
  required Iterable<GakujoCachedReportList> reportLists,
  DateTime? createdAt,
}) {
  return {
    'version': 2,
    'createdAt': (createdAt ?? DateTime.now()).toIso8601String(),
    'downloadSaveMode': appSettings.downloadSaveMode.storageValue,
    'pageMode': appSettings.pageMode.storageValue,
    'startupPage': appSettings.startupPage.name,
    'autoBackupSettings': appSettings.autoBackupSettings.toJson(),
    'reportInitialSort': appSettings.reportInitialSort.name,
    'desktopZoomSettings': appSettings.desktopZoomSettings.toJson(),
    'setupCompleted': appSettings.setupCompleted,
    'calendarImportSettings': appSettings.calendarImportSettings.toJson(),
    'messageExcludeKeywords': appSettings.messageExcludeKeywords,
    'notificationTopics':
        encodeNotificationTopics(appSettings.notificationTopics),
    'messageNotification': appSettings.messageNotification.toJson(),
    'notificationPreferences': appSettings.notificationPreferences.toJson(),
    'disabledFeatureFlags': appSettings.disabledFeatureFlags
        .map((flag) => flag.storageValue)
        .toList(),
    'downloadHistory': downloadHistory.map((entry) => entry.toJson()).toList(),
    'failedDownloads':
        failedDownloads.map((entry) => entry.toExternalJson()).toList(),
    'favorites': [
      for (final entry in favorites)
        {...entry.toJson(), 'url': sanitizeGakujoCopyUrl(entry.durableUrl)},
    ],
    if (includeStarredMessages)
      'starredMessages': starredMessages.map((entry) => entry.toJson()).toList(),
    'deadlines': deadlines.map((entry) => sanitizeGakujoExternalEntry(
      entry.toJson()..remove('notificationAccount'),
    )).toList(),
    'notifiedDeadlineKeys': notifiedDeadlineKeys
        .map(sanitizeGakujoNotificationKey)
        .toSet()
        .toList(),
    'reportLists': reportLists.map((entry) => sanitizeGakujoExternalEntry(entry.toJson())).toList(),
  };
}
