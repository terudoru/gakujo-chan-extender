import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:morebettergakujo_flutter/src/secure_storage_factory.dart';
import 'package:test/test.dart';

void main() {
  test('iOS device-only keys cover all secret keys', () {
    expect(SecureStorageFactory.iosDeviceOnlyKeys, {
      'more_better_gakujo_connector',
      'more_better_gakujo_login_credentials_v2',
      'more_better_gakujo_login_id',
      'more_better_gakujo_login_password',
      'more_better_gakujo_2fa_secret',
      'more_better_gakujo_star_sync_google_token',
      'more_better_gakujo_star_sync_config',
    });
  });

  test('macOS migration keys cover every app storage key in lib/src', () {
    final keyLiteral =
        RegExp(r'''['"](more_better_gakujo_[a-zA-Z0-9_]+)['"]''');
    const excludedKeys = {
      'more_better_gakujo_secure_storage_bundle_v1',
      'more_better_gakujo_migration_completed_v1',
      // Windows/Linux use secure storage; macOS keeps a native delivery ledger.
      'more_better_gakujo_notification_history',
      // Device-authentication protection exists only on Android and iOS.
      'more_better_gakujo_protected',
      'more_better_gakujo_protected_secrets_v1',
      'more_better_gakujo_secret_protection_v1',
    };
    final storageKeys = <String>{};
    for (final file in Directory('lib/src').listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) {
        continue;
      }
      storageKeys.addAll(
        keyLiteral
            .allMatches(file.readAsStringSync())
            .map((match) => match.group(1)!)
            .where((key) => !excludedKeys.contains(key)),
      );
    }

    final migrationKeys = SecureStorageFactory.macosMigrationKeys.toSet();
    expect(storageKeys, isNotEmpty);
    expect(
      storageKeys.difference(migrationKeys),
      isEmpty,
      reason: 'Add new storage keys to SecureStorageFactory.macosMigrationKeys',
    );
    expect(migrationKeys.intersection(excludedKeys), isEmpty);
    expect(
        migrationKeys.length, SecureStorageFactory.macosMigrationKeys.length);
  });

  test('create returns the same storage instance in macOS Flutter tests', () {
    final first = SecureStorageFactory.create();
    final second = SecureStorageFactory.create();

    expect(identical(first, second), isTrue);
  });

  test('create uses the v2 macOS keychain options in Flutter tests', () {
    if (!Platform.isMacOS) return;
    final storage = SecureStorageFactory.create();

    expect(storage.mOptions, isA<MacOsOptions>());
    final macosOptions = storage.mOptions as MacOsOptions;
    expect(
      macosOptions.accountName,
      'net.yoshida.morebettergakujoFlutter.secure_storage.v2',
    );
    expect(macosOptions.usesDataProtectionKeychain, isFalse);
  });

  test('resetMacosCache completes without throwing', () {
    expect(SecureStorageFactory.resetMacosCache, returnsNormally);
  });

  test('non-macOS reset deletes all values from the active storage', () async {
    final storage = _ResetTrackingStorage();

    await SecureStorageFactory.resetNonMacosStorage(storage);

    expect(storage.deleteAllCalls, 1);
  });
}

class _ResetTrackingStorage extends FlutterSecureStorage {
  _ResetTrackingStorage();

  int deleteAllCalls = 0;

  @override
  Future<void> deleteAll({
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    deleteAllCalls += 1;
  }
}
