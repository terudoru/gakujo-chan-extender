import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:morebettergakujo_flutter/src/gakujo_app_settings.dart';

import 'support/desktop_settings_fixture.dart';

void main() {
  const windows = TargetPlatformVariant({TargetPlatform.windows});

  testWidgets(
    'successful page mode opens after the next save fails',
    (tester) async {
      final fixture = DesktopSettingsFixture(tester);
      await fixture.start();
      await fixture.openSettings();
      await fixture.tap(find.byIcon(LucideIcons.panelTop));
      fixture.loads.clear();
      final mode = find.text('モバイル版');
      final started = Completer<void>();
      final release = Completer<void>();
      var writes = 0;
      fixture.beforeWrite = (key) async {
        if (key != desktopPageModeKey) return;
        if (++writes == 2) throw StateError('Second page mode write failed');
        started.complete();
        await release.future;
      };

      await fixture.tap(mode);
      expect(started.isCompleted, isTrue);
      await fixture.tap(mode);
      Navigator.of(tester.element(mode)).pop();
      await tester.pumpAndSettle();
      release.complete();
      await tester.pumpAndSettle();

      expect(writes, 2);
      expect(fixture.data[desktopPageModeKey], 'mobile');
      expect(fixture.loads, [GakujoPageMode.mobile.startUrl]);
    },
    variant: windows,
    skip: !Platform.isWindows,
  );
}
