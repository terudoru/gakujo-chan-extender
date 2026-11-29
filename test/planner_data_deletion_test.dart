import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/drive_planner_handoff.dart';
import 'package:morebettergakujo_flutter/src/star_sync/star_sync_google_drive_transport.dart';

import 'support/fake_google_drive.dart';
import 'support/memory_secure_storage.dart';

import 'package:morebettergakujo_flutter/src/star_sync/star_sync_quota_meter.dart';

void main() {
  for (final fail in [false, true]) {
    test('planner deletion preserves unrelated files; failure=$fail', () async {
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
      for (final name in [
        drivePlannerHandoffName,
        driveScopedPlannerHandoffName,
        drivePlannerTimetableName,
        'stars/data',
        'mbg-planner-google-v1.other',
      ]) {
        drive.add(name, [1]);
      }
      final cache = {
        'planner_drive_capture_v5_test': 'cached',
        'planner_drive_sharing_enabled': 'false',
        'other': 'keep',
      };
      if (fail) {
        drive.failures = 100;
        drive.failureStatus = 403;
      }
      final deletion = deleteDrivePlannerData(
        transport: transport,
        readCache: () async => Map.of(cache),
        deleteCache: (key) async {
          cache.remove(key);
        },
      );
      if (fail) {
        await expectLater(deletion, throwsA(isA<Exception>()));
        expect(drive.files.length, 5);
      } else {
        await deletion;
        expect(drive.files.map((f) => f.name), [
          'stars/data',
          'mbg-planner-google-v1.other',
        ]);
      }
      expect(cache, {
        'planner_drive_sharing_enabled': 'false',
        'other': 'keep',
      });
    });
  }
}
