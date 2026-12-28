import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:morebettergakujo_flutter/main.dart' show buildGakujoTheme;
import 'package:morebettergakujo_flutter/src/gakujo_local_prefs_store.dart';
import 'package:morebettergakujo_flutter/src/widgets/appearance_settings.dart';

import 'support/desktop_settings_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'kawaii uses the bundled face and preserves its palette in both modes',
    () async {
      final manifest =
          jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
      final family = manifest.singleWhere(
        (f) => f['family'] == 'Mochiy Pop One',
      );
      expect(
        family['fonts'].single['asset'],
        'assets/fonts/MochiyPopOne-Regular.ttf',
      );
      for (final dark in [true, false]) {
        final theme = buildGakujoTheme(
          TargetPlatform.windows,
          kawaii: true,
          dark: dark,
        );
        expect(theme.textTheme.bodyMedium!.fontFamily, 'Mochiy Pop One');
        final panel = dark
            ? theme.colorScheme.surfaceContainer
            : theme.colorScheme.surfaceContainerLowest;
        expect(theme.bottomSheetTheme.modalBackgroundColor, panel);
        expect(theme.popupMenuTheme.color, panel);
        expect(
          theme.popupMenuTheme.labelTextStyle!.resolve({})!.fontFamily,
          'Mochiy Pop One',
        );
        expect(theme.dialogTheme.backgroundColor, panel);
        expect(theme.snackBarTheme.backgroundColor, panel);
        expect(
          theme.snackBarTheme.contentTextStyle!.fontFamily,
          'Mochiy Pop One',
        );
        expect(theme.tooltipTheme.textStyle!.fontFamily, 'Mochiy Pop One');
        expect(
          theme.textTheme.bodyMedium!.fontFamilyFallback!.first,
          'LINE Seed JP',
        );
        expect(
          theme.colorScheme.surface,
          Color(dark ? 0xff21191f : 0xfffff0f4),
        );
        expect(
          theme.colorScheme.primary,
          Color(dark ? 0xffffadc9 : 0xffa43b66),
        );
      }
    },
  );

  test('custom colors keep the theme font and readable text and controls', () {
    for (final dark in [true, false]) {
      for (final rgb in [
        0xffffff,
        0,
        0xff00ff,
        0x6ddaba,
        0x009966,
        0x184080,
        0xffef00,
      ]) {
        final accent = Color(0xff000000 | rgb);
        final theme = buildGakujoTheme(
          TargetPlatform.android,
          dark: dark,
          accent: accent,
        );
        final c = theme.colorScheme;
        expect(theme.textTheme.bodyMedium!.fontFamily, 'LINE Seed JP');
        if (rgb == 0x184080 && !dark) expect(c.primary, accent);
        for (final (ink, background) in [
          (c.primary, c.surface),
          (c.onPrimary, c.primary),
          (c.primary, dark ? c.surfaceContainer : c.surfaceContainerLowest),
          (c.onSurface, c.primaryContainer),
        ]) {
          final x = ink.computeLuminance() + .05;
          final y = background.computeLuminance() + .05;
          expect(
            x > y ? x / y : y / x,
            greaterThanOrEqualTo(4.5),
            reason: '$accent dark=$dark $ink on $background',
          );
        }
      }
    }
  });

  testWidgets(
    'settings apply immediately, cancel and reset only the active color without reloading',
    (tester) async {
      final current = ValueNotifier(defaultAppearance);
      final initial = defaultAppearance.withColor(0x184080);
      final fixture = DesktopSettingsFixture(
        tester,
        initialLocalPrefs: GakujoLocalPrefs(appearanceValues: initial.toJson()),
      );
      var saved = initial;
      var fail = false;
      await fixture.start(
        onAppearanceChanged: (value) => current.value = value,
        saveAppearance: (value) async {
          if (fail) throw StateError('write failed');
          saved = value;
        },
        wrapApp: (home) => ValueListenableBuilder(
          valueListenable: current,
          builder: (context, value, child) => MaterialApp(
            theme: buildGakujoTheme(
              TargetPlatform.windows,
              kawaii: value.kawaii,
              accent: value.accent == null
                  ? null
                  : Color(0xff000000 | value.accent!),
            ),
            home: child,
          ),
          child: home,
        ),
      );
      expect(current.value, initial);
      await fixture.openSettings();
      await fixture.tap(find.byIcon(LucideIcons.panelTop));
      fixture.loads.clear();
      final section = find.byType(AppearanceSettingsSection);
      Finder row(String label) =>
          find.descendant(of: section, matching: find.text(label));
      await fixture.tap(row('kawaii'));
      expect(
        Theme.of(tester.element(section)).textTheme.bodyMedium!.fontFamily,
        'Mochiy Pop One',
      );
      expect(current.value.matchSite, isTrue);
      expect(saved, current.value);
      await fixture.tap(row('テーマカラー'));
      final field = find.descendant(
        of: find.bySubtype<AlertDialog>(),
        matching: find.byType(TextField),
      );
      await tester.enterText(field, '123');
      await tester.pump();
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, '適用'))
            .onPressed,
        isNull,
      );
      await tester.enterText(field, '#246390');
      await tester.pump();
      await fixture.tap(find.text('適用'));
      expect(current.value.accent, 0x246390);
      expect(saved, current.value);
      await fixture.tap(row('テーマカラー'));
      await tester.enterText(field, '000000');
      await fixture.tap(find.text('キャンセル'));
      expect(saved.accent, 0x246390);
      await fixture.tap(row('テーマカラー'));
      await fixture.tap(find.text('初期色に戻す'));
      expect(saved, initial.select(kawaii: true));
      expect(
        Theme.of(tester.element(section)).colorScheme.primary,
        const Color(0xffa43b66),
      );
      await fixture.tap(row('学情サイトにもテーマを適用'));
      expect(saved.matchSite, isFalse);
      await fixture.tap(row('標準'));
      expect(current.value, initial.select(matchSite: false));
      fail = true;
      await fixture.tap(row('kawaii'));
      expect(current.value, saved);
      expect(current.value.kawaii, isFalse);
      expect(fixture.loads, isEmpty);
    },
    variant: const TargetPlatformVariant({TargetPlatform.windows}),
    skip: !Platform.isWindows,
  );
}
