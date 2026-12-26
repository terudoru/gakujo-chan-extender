import 'dart:io';

import 'package:test/test.dart';

void main() {
  // macOS and iOS pick the language of their own menus, the WebView context
  // menu and the file pickers from the languages the bundle declares.
  for (final platform in ['macos', 'ios']) {
    test('$platform bundle declares Japanese only', () async {
      final plist = await File('$platform/Runner/Info.plist').readAsString();
      final project = await File('$platform/Runner.xcodeproj/project.pbxproj')
          .readAsString();

      final localizations = RegExp(
        r'<key>CFBundleLocalizations</key>\s*<array>(.*?)</array>',
        dotAll: true,
      ).firstMatch(plist)?.group(1);
      expect(localizations?.trim(), '<string>ja</string>');
      expect(project, contains('developmentRegion = ja;'));
    });
  }

  test('macOS settings menu item opens the settings', () async {
    final menu = await File('macos/Runner/Base.lproj/MainMenu.xib')
        .readAsString();
    final delegate = await File('macos/Runner/AppDelegate.swift')
        .readAsString();
    expect(
      menu,
      matches(
        RegExp(
          r'title="設定…"[^>]*[^/]>\s*<connections>\s*'
          r'<action selector="openAppSettings:" target="Voe-Tx-rLC"',
        ),
      ),
    );
    expect(delegate, contains('@IBAction func openAppSettings('));
  });

  test('macOS menu bar titles are Japanese', () async {
    final menu = await File('macos/Runner/Base.lproj/MainMenu.xib')
        .readAsString();
    final titles = RegExp(r'<menu(?:Item)?\b[^>]*?\btitle="([^"]*)"')
        .allMatches(menu)
        .map((match) => match.group(1)!)
        // Never shown, or replaced with the app name at launch.
        .where((title) => title != 'Main Menu' && title != 'APP_NAME')
        .toList();

    expect(titles, isNotEmpty);
    expect(
      titles.where((title) => !title.contains(RegExp('[ぁ-んァ-ヶ一-龠]'))),
      isEmpty,
    );
  });
}
