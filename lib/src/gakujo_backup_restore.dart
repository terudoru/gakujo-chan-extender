import 'gakujo_activity_store.dart';
import 'gakujo_app_settings.dart';
import 'gakujo_backup_import.dart';
import 'gakujo_download_history_store.dart';
import 'secure_storage_transaction.dart';

Future<void> restoreGakujoBackup({
  required GakujoBackupImport backup,
  required GakujoAppSettingsStore settingsStore,
  required GakujoDownloadHistoryStore historyStore,
  required GakujoActivityStore activityStore,
  Future<void> Function(Future<void> Function())? withStarredMessagesReplacement,
  void Function()? beforeWrite,
  required bool Function(String) isAllowedUrl,
  required bool Function(String) isAllowedNavigationUrl,
}) async {
  // Validate every replacement before starting the transaction: even rollback
  // writes are unnecessary when the backup cannot be read.
  // Store replacement writers apply retention after structural validation.
  final messageExcludeKeywords = validateGakujoBackupCollection(
    'messageExcludeKeywords',
    backup.messageExcludeKeywords,
  );
  final downloadHistory = validateGakujoBackupCollection(
    'downloadHistory',
    backup.downloadHistory,
  );
  final failedDownloads = validateGakujoBackupCollection(
    'failedDownloads',
    backup.failedDownloads,
    retain: (entry) => isAllowedUrl(entry.request.url),
  );
  final favorites = validateGakujoBackupCollection(
    'favorites',
    backup.favorites,
    retain: (entry) => isAllowedNavigationUrl(entry.url),
  );
  final starredMessages = validateGakujoBackupCollection(
    'starredMessages',
    backup.starredMessages,
  );
  final deadlines = validateGakujoBackupCollection(
    'deadlines',
    backup.deadlines,
    retain: (entry) => isAllowedUrl(entry.url),
  );
  final notifiedDeadlineKeys = validateGakujoBackupCollection(
    'notifiedDeadlineKeys',
    backup.notifiedDeadlineKeys,
  );
  final reportLists = validateGakujoBackupCollection(
    'reportLists',
    backup.reportLists,
    retain: (entry) => isAllowedUrl(entry.url),
  );
  Future<void> restore() => runBackupStorageTransaction([
    settingsStore.backupStorage,
    historyStore.backupStorage,
    activityStore.backupStorage,
  ], () async {
    if (backup.downloadSaveMode != null) {
      beforeWrite?.call();
      await settingsStore.saveDownloadSaveMode(backup.downloadSaveMode!);
    }
    if (backup.pageMode != null) {
      beforeWrite?.call();
      await settingsStore.savePageMode(backup.pageMode!);
    }
    if (backup.autoBackupSettings != null) {
      beforeWrite?.call();
      await settingsStore.saveAutoBackupSettings(backup.autoBackupSettings!);
    }
    if (backup.reportInitialSort != null) {
      beforeWrite?.call();
      await settingsStore.saveReportInitialSort(backup.reportInitialSort!);
    }
    if (backup.startupPage != null) {
      beforeWrite?.call();
      await settingsStore.saveStartupPage(backup.startupPage!);
    }
    if (backup.desktopZoomSettings != null) {
      beforeWrite?.call();
      await settingsStore.saveDesktopZoomSettings(backup.desktopZoomSettings!);
    }
    if (backup.disabledFeatureFlags != null) {
      beforeWrite?.call();
      await settingsStore
          .saveDisabledFeatureFlags(backup.disabledFeatureFlags!);
    }
    if (backup.setupCompleted != null) {
      beforeWrite?.call();
      await settingsStore.saveSetupCompleted(backup.setupCompleted!);
    }
    if (backup.calendarImportSettings != null) {
      beforeWrite?.call();
      await settingsStore.saveCalendarImportSettings(
        backup.calendarImportSettings!,
      );
    }
    if (messageExcludeKeywords != null) {
      beforeWrite?.call();
      await settingsStore.saveMessageExcludeKeywords(
        messageExcludeKeywords,
      );
    }
    if (backup.notificationTopics != null) {
      beforeWrite?.call();
      await settingsStore.saveNotificationTopics(backup.notificationTopics!);
    }
    if (backup.notificationPreferences != null) {
      beforeWrite?.call();
      await settingsStore.saveNotificationPreferences(
        backup.notificationPreferences!,
      );
    }
    if (backup.messageNotification != null) {
      beforeWrite?.call();
      await settingsStore.saveMessageNotification(
        backup.messageNotification!,
      );
    }
    if (downloadHistory != null) {
      var currentHistory = const <GakujoDownloadHistoryEntry>[];
      try {
        currentHistory = await historyStore.load();
      } on Object {
        // An unreadable history cannot vouch for any restored locations.
      }
      final savedLocations = {
        for (final entry in currentHistory) (entry.fileName, entry.location),
      };
      beforeWrite?.call();
      await historyStore.replaceHistory([
        for (final entry in downloadHistory)
          if (entry.location == null ||
              savedLocations.contains((entry.fileName, entry.location)))
            entry
          else
            GakujoDownloadHistoryEntry(
              fileName: entry.fileName,
              courseName: entry.courseName,
              savedAt: entry.savedAt,
            ),
      ]);
    }
    if (failedDownloads != null) {
      beforeWrite?.call();
      await historyStore.replaceFailedDownloads([
        for (final entry in failedDownloads)
          GakujoFailedDownloadEntry.fromExternalJson(entry.toJson()),
      ]);
    }
    if (favorites != null) {
      beforeWrite?.call();
      await activityStore.replaceFavorites(favorites);
    }
    if (starredMessages != null) {
      beforeWrite?.call();
      await activityStore.replaceStarredMessages(starredMessages);
    }
    if (deadlines != null) {
      beforeWrite?.call();
      await activityStore.replaceDeadlines(deadlines);
    }
    if (notifiedDeadlineKeys != null) {
      beforeWrite?.call();
      await activityStore.replaceNotifiedDeadlineKeys(notifiedDeadlineKeys);
    }
    if (reportLists != null) {
      beforeWrite?.call();
      await activityStore.replaceReportLists(reportLists);
    }
  }, beforeOperation: beforeWrite, afterOperation: beforeWrite);
  if (starredMessages != null && withStarredMessagesReplacement != null) {
    await withStarredMessagesReplacement(restore);
  } else {
    await restore();
  }
}
