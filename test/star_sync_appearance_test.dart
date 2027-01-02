import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/gakujo_local_prefs_store.dart';
import 'package:morebettergakujo_flutter/src/widgets/star_sync_section.dart';

import 'support/desktop_settings_fixture.dart';

void main() {
  testWidgets(
    'sync setup excludes the local theme from counts and the clear snapshot',
    (tester) async {
      final appearance = defaultAppearance
          .withColor(0x254588)
          .select(kawaii: true, matchSite: false)
          .withColor(0x84cafe);
      final fixture = DesktopSettingsFixture(
        tester,
        initialLocalPrefs: GakujoLocalPrefs(
          appearanceValues: appearance.toJson(),
        ),
      );
      await fixture.start();
      await fixture.openSettings();
      await fixture.tap(find.text('同期とデータ管理'));
      final section = tester.widget<StarSyncSection>(
        find.byType(StarSyncSection),
      );
      final counts = await section.onLocalCollectionCounts!();
      expect(counts, contains('settings'));
      expect(counts, isNot(contains('appearance')));
      final snapshot = await section.onSnapshotLocalStars();
      final collections = jsonDecode(snapshot.values.single) as Map;
      expect(collections, contains('settings'));
      expect(collections, isNot(contains('appearance')));
      for (final key in appearance.toJson().keys) {
        expect(collections['settings'], isNot(contains(key)));
      }
    },
    variant: const TargetPlatformVariant({TargetPlatform.windows}),
    skip: !Platform.isWindows,
  );
}
