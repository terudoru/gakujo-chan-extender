import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/legacy_academic_data.dart';
import 'package:morebettergakujo_flutter/src/star_sync/star_sync_google_drive_transport.dart';
import 'package:morebettergakujo_flutter/src/star_sync/star_sync_quota_meter.dart';

import 'support/fake_google_drive.dart';
import 'support/memory_secure_storage.dart';

const reports = [
  'mbg-gakujo-handoff.v1.json',
  'mbg-gakujo-handoff.v2.json',
  'mbg-gakujo-timetable.v1.json',
];

void main() {
  test('upgrade clears capture markers once and preserves opt-out', () async {
    final storage = MemorySecureStorage();
    storage.values.addAll({
      'planner_drive_capture_v5_test': 'cached',
      'planner_drive_capture_v2': 'old',
      'planner_drive_last_success_first': '2026-12-01T00:00:00Z',
      'more_better_gakujo_planner_login_scope': 'scope',
      'planner_drive_sharing_enabled': 'false',
      'unrelated': 'keep',
    });
    await clearLegacyAcademicCache(storage);
    await clearLegacyAcademicCache(storage);
    expect(storage.writeKeys, hasLength(1));
    expect(storage.values, {
      storage.writeKeys.single: 'done',
      'planner_drive_sharing_enabled': 'false',
      'unrelated': 'keep',
    });
  });

  test('clears old account timestamps even after the first cleanup', () async {
    final storage = MemorySecureStorage();
    storage.values.addAll({
      'more_better_gakujo_academic_cleanup_v1': 'done',
      'planner_drive_last_success_first': '2026-12-01T00:00:00Z',
      'planner_drive_last_success_second': '2026-12-02T00:00:00Z',
      'planner_drive_sharing_enabled': 'false',
      'other_last_success_first': 'keep',
    });
    await clearLegacyAcademicCache(storage);
    await clearLegacyAcademicCache(storage);
    expect(storage.writeKeys, ['more_better_gakujo_academic_cleanup_v2']);
    expect(storage.values, {
      'more_better_gakujo_academic_cleanup_v2': 'done',
      'planner_drive_sharing_enabled': 'false',
      'other_last_success_first': 'keep',
    });
  });

  for (final fail in [false, true]) {
    test('only explicit cleanup removes exact reports, failure=$fail', () async {
      final drive = FakeGoogleDrive(
        await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
      );
      final transport = StarSyncGoogleDriveTransport(
        quotaMeter: StarSyncQuotaMeter(storage: MemorySecureStorage()),
        apiBase: drive.base,
        accessToken: ({bool forceRefresh = false}) async => 'synthetic',
        delay: (_) async {},
      );
      addTearDown(() async {
        transport.close();
        await drive.server.close(force: true);
      });
      drive.pageSize = 2;
      for (final name in [...reports, reports.first]) {
        drive.add(name, [1]);
      }
      final preserved = [
        drive.add('stars/data', [2]),
        drive.add('mbg-planner-google-v1.other', [3]),
        drive.add('${reports.first}.bak', [4]),
        drive.add(reports.first, [5])..spaces = ['drive'],
      ];
      for (final name in reports) {
        expect(await transport.get(name), isNull);
        await transport.delete(name);
        await expectLater(transport.put(name, [2]), throwsArgumentError);
      }
      expect(drive.files, hasLength(8));
      expect(drive.counts.keys, ['GET /drive/v3/files']);
      if (fail) {
        drive.failures = 100;
        drive.failureStatus = 403;
      }
      final deletion = transport.deleteLegacyAcademicFiles();
      if (fail) {
        await expectLater(deletion, throwsA(isA<Exception>()));
        expect(drive.files, hasLength(8));
      } else {
        await deletion;
        expect(drive.files, preserved);
        expect(drive.files.map((f) => f.bytes.single), [2, 3, 4, 5]);
      }
    });
  }
}
