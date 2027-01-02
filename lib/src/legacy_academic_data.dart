import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Discard obsolete local capture markers after an upgrade. Preserve the
/// sharing preference so a downgrade cannot turn sharing back on.
Future<void> clearLegacyAcademicCache(FlutterSecureStorage storage) async {
  const completed = 'more_better_gakujo_academic_cleanup_v2';
  try {
    if (await storage.read(key: completed) == 'done') return;
    for (final key in (await storage.readAll()).keys) {
      if (key == 'more_better_gakujo_academic_cleanup_v1' ||
          key == 'more_better_gakujo_planner_login_scope' ||
          key.startsWith('planner_drive_capture_') ||
          key.startsWith('planner_drive_last_success_')) {
        await storage.delete(key: key);
      }
    }
    await storage.write(key: completed, value: 'done');
  } on Object {
    // A locked keyring must not prevent normal sign-in. Retry next launch.
  }
}
