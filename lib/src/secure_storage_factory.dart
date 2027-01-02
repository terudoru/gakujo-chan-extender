import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'bundled_secure_storage.dart';
import 'device_only_secret_storage.dart';
import 'keyring_lock_gate_storage.dart';
import 'migrating_secure_storage.dart';

enum LinuxSecretServiceStatus { running, activatable, missing, unknown }

Future<LinuxSecretServiceStatus> linuxSecretServiceStatus() async {
  try {
    final status =
        await const MethodChannel('net.yoshida.morebettergakujo/window')
            .invokeMethod<String>('secretServiceStatus')
            .timeout(const Duration(seconds: 3));
    return switch (status) {
      'running' => LinuxSecretServiceStatus.running,
      'activatable' => LinuxSecretServiceStatus.activatable,
      'missing' => LinuxSecretServiceStatus.missing,
      _ => LinuxSecretServiceStatus.unknown,
    };
  } on MissingPluginException {
    return LinuxSecretServiceStatus.unknown;
  } on PlatformException {
    return LinuxSecretServiceStatus.unknown;
  } on TimeoutException {
    return LinuxSecretServiceStatus.unknown;
  }
}

class SecureStorageFactory {
  const SecureStorageFactory._();

  static const iosDeviceOnlyKeys = <String>{
    'more_better_gakujo_connector',
    'more_better_gakujo_login_credentials_v2',
    'more_better_gakujo_login_id',
    'more_better_gakujo_login_password',
    'more_better_gakujo_2fa_secret',
    'more_better_gakujo_star_sync_google_token',
    'more_better_gakujo_star_sync_config',
  };

  static const macosMigrationKeys = [
    'more_better_gakujo_connector',
    'more_better_gakujo_2fa_secret',
    'more_better_gakujo_academic_cleanup_v1',
    'more_better_gakujo_academic_cleanup_v2',
    'more_better_gakujo_active_login_account',
    'more_better_gakujo_activity_changes',
    'more_better_gakujo_activity_snapshots',
    'more_better_gakujo_assignments',
    'more_better_gakujo_cached_report_lists',
    'more_better_gakujo_calendar_import_settings',
    'more_better_gakujo_deadlines',
    'more_better_gakujo_disabled_feature_flags',
    'more_better_gakujo_download_history',
    'more_better_gakujo_download_root_path',
    'more_better_gakujo_download_save_mode',
    'more_better_gakujo_drive_pending_checks',
    'more_better_gakujo_failed_downloads',
    'more_better_gakujo_favorites',
    'more_better_gakujo_google_quota',
    'more_better_gakujo_google_signed_in_email',
    'more_better_gakujo_last_url',
    'more_better_gakujo_login_credentials_v2',
    'more_better_gakujo_login_id',
    'more_better_gakujo_login_password',
    'more_better_gakujo_message_exclude_keywords',
    'more_better_gakujo_message_notification',
    'more_better_gakujo_notification_preferences',
    'more_better_gakujo_notification_topics',
    'more_better_gakujo_notified_deadline_keys',
    'more_better_gakujo_notified_deadline_times',
    'more_better_gakujo_page_mode',
    'more_better_gakujo_startup_page',
    'more_better_gakujo_auto_backup_settings',
    'more_better_gakujo_report_initial_sort',
    'more_better_gakujo_desktop_zoom_settings',
    'more_better_gakujo_pending_draft_clear',
    'more_better_gakujo_planner_login_scope',
    'more_better_gakujo_setup_completed',
    'more_better_gakujo_star_sync_config',
    'more_better_gakujo_star_sync_google_token',
    'more_better_gakujo_star_sync_state',
    'more_better_gakujo_starred_messages',
    'more_better_gakujo_whole_assignment_list',
  ];

  static const _macosCurrentAccountName =
      'net.yoshida.morebettergakujoFlutter.secure_storage.v2';
  static const _macosBundleKey = 'more_better_gakujo_secure_storage_bundle_v1';
  static const _macosMigrationMarkerKey =
      'more_better_gakujo_migration_completed_v1';
  // Ad-hoc signed updates can require the user to approve Keychain access.
  static const _macosStorageOperationTimeout = Duration(minutes: 2);

  static const FlutterSecureStorage _macosStorage = FlutterSecureStorage(
    mOptions: MacOsOptions(
      accountName: _macosCurrentAccountName,
      usesDataProtectionKeychain: false,
    ),
  );

  static final BundledSecureStorage _macosBundledStorage = BundledSecureStorage(
    storage: _macosStorage,
    bundleKey: _macosBundleKey,
    uncachedKeys: {
      'more_better_gakujo_login_credentials_v2',
      'more_better_gakujo_login_id',
      'more_better_gakujo_login_password',
      'more_better_gakujo_2fa_secret',
    },
  );

  static const FlutterSecureStorage _macosLegacyClassicStorage =
      FlutterSecureStorage(
    mOptions: MacOsOptions(
      usesDataProtectionKeychain: false,
    ),
  );

  static final FlutterSecureStorage _macosMigratingStorage =
      MigratingSecureStorage(
    primary: _macosBundledStorage,
    fallback: MigratingSecureStorage(
      primary: _macosStorage,
      // Direct GitHub releases are ad-hoc signed. The data-protection
      // keychain requires the restricted keychain-access-groups entitlement
      // and a provisioning profile, so every unsigned-distribution fallback
      // must stay on the traditional macOS keychain.
      fallback: _macosLegacyClassicStorage,
      deleteFallbackAfterMigration: false,
      migrationKeys: macosMigrationKeys,
      operationTimeout: _macosStorageOperationTimeout,
    ),
    deleteFallbackAfterMigration: false,
    migrationMarkerKey: _macosMigrationMarkerKey,
    migrationKeys: macosMigrationKeys,
    operationTimeout: _macosStorageOperationTimeout,
  );

  static const FlutterSecureStorage _nonMacosStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false, migrateWithBackup: true),
  );
  static final FlutterSecureStorage _iosStorage = DeviceOnlySecretStorage(
    inner: _nonMacosStorage,
    secretKeys: iosDeviceOnlyKeys,
  );
  static final KeyringLockGateStorage _linuxStorage = KeyringLockGateStorage(
    inner: _nonMacosStorage,
    beforeFirstAccess: () async {
      try {
        await const MethodChannel('net.yoshida.morebettergakujo/window')
            .invokeMethod<bool>('waitUntilShown')
            .timeout(const Duration(seconds: 5));
      } on MissingPluginException {
        return;
      } on PlatformException {
        return;
      } on TimeoutException {
        return;
      }
    },
  );

  static FlutterSecureStorage create() {
    if (Platform.isMacOS) {
      if (_isFlutterTest) {
        return _macosStorage;
      }
      return _macosMigratingStorage;
    }
    // The plugin's defaults delete every stored value (login, 2FA, settings,
    // history) when one entry cannot be decrypted, and drop old keys before a
    // cipher migration is committed. Fail the read instead; callers already
    // fall back per key and report unreadable data.
    if (Platform.isIOS && !_isFlutterTest) {
      return _iosStorage;
    }
    if (Platform.isLinux && !_isFlutterTest) {
      return _linuxStorage;
    }
    return _nonMacosStorage;
  }

  static bool get _isFlutterTest {
    if (kReleaseMode) {
      return false;
    }
    return Platform.resolvedExecutable.contains('flutter_tester') ||
        Platform.environment['FLUTTER_TEST'] == 'true';
  }

  static void resetMacosCache() {
    // The macOS bundled storage caches the decoded bundle in memory; drop it
    // so recovery flows re-read from the keychain instead of serving a stale
    // (possibly empty) cached bundle.
    _macosBundledStorage.clearCache();
  }

  static void reopenLinuxKeyringGate() {
    if (Platform.isLinux && !_isFlutterTest) {
      _linuxStorage.reopen();
    }
  }

  static Future<void> resetStorage() {
    if (Platform.isMacOS) {
      return resetMacosStorage();
    }
    return resetNonMacosStorage(create());
  }

  @visibleForTesting
  static Future<void> resetNonMacosStorage(FlutterSecureStorage storage) {
    return storage.deleteAll();
  }

  static Future<void> resetMacosStorage() async {
    if (!Platform.isMacOS) {
      return;
    }

    Object? primaryError;
    StackTrace? primaryStackTrace;
    resetMacosCache();

    try {
      await _macosMigratingStorage.deleteAll();
    } on Object catch (error, stackTrace) {
      primaryError = error;
      primaryStackTrace = stackTrace;
    }

    resetMacosCache();
    if (primaryError != null) {
      Error.throwWithStackTrace(primaryError, primaryStackTrace!);
    }
  }
}
