import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/gakujo_local_prefs_store.dart';
import 'package:morebettergakujo_flutter/src/gakujo_site_theme.dart';
import 'package:morebettergakujo_flutter/src/gakujo_timeout_popup_script.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final kawaii = defaultAppearance.select(kawaii: true);

  test(
    'untouched defaults do nothing and navigation stops an in-flight font',
    () async {
      final theme = GakujoSiteTheme();
      var calls = 0;
      Future<void> apply(GakujoAppearance appearance) => theme.apply(
        appearance: appearance,
        brightness: Brightness.light,
        isCurrent: () => calls < 2,
        evaluate: (js) async {
          calls++;
          return 'true';
        },
      );
      await apply(defaultAppearance);
      expect(calls, 0);
      await apply(kawaii);
      expect(calls, 2);
    },
  );

  test(
    'portal colors, fonts, frames and reset work in a browser',
    () async {
      final theme = GakujoSiteTheme();
      Future<List<String>> scripts(
        GakujoAppearance appearance, {
        bool dark = false,
        bool font = false,
      }) async {
        final results = <String>[];
        await theme.apply(
          appearance: appearance,
          brightness: dark ? Brightness.dark : Brightness.light,
          isCurrent: () => true,
          evaluate: (js) async {
            results.add(js);
            return font;
          },
        );
        expect(results.length, font ? greaterThan(1) : equals(1));
        return results;
      }

      final dir = await Directory.systemTemp.createTemp('gakujo-site-theme');
      try {
        final file = File('${dir.path}/scripts.json');
        await file.writeAsString(
          jsonEncode({
            'early': theme.documentStart(
              appearance: kawaii,
              brightness: Brightness.light,
            ),
            'kawaii': await scripts(kawaii, font: true),
            'custom': await scripts(kawaii.withColor(0x184080)),
            'dark': await scripts(kawaii, dark: true),
            'reset': await scripts(kawaii),
            'standard': await scripts(
              defaultAppearance.select(matchSite: true),
              font: true,
            ),
            'off': await scripts(defaultAppearance),
            'timeout': GakujoTimeoutPopupScript.build(),
          }),
        );
        final result = await Process.run('node', [
          'test/support/site_theme_browser.mjs',
          file.path,
        ]);
        expect(
          result.exitCode,
          0,
          reason: '${result.stdout}\n${result.stderr}',
        );
      } finally {
        await dir.delete(recursive: true);
      }
    },
    timeout: const Timeout(Duration(seconds: 90)),
    skip:
        !Platform.isWindows ||
        !Directory('web_scripts/node_modules/playwright-core').existsSync(),
  );
}
