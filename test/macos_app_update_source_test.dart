import 'dart:io';

import 'package:test/test.dart';

void main() {
  test('macOS enables only manually requested Sparkle updates', () {
    final info = File('macos/Runner/Info.plist').readAsStringSync();
    expect(
      info,
      contains(
        'https://github.com/terudoru/gakujo-chan-extender/'
        'releases/latest/download/appcast.xml',
      ),
    );
    expect(
      info,
      matches(
        RegExp(
          r'<key>SUPublicEDKey</key>\s*<string>\$\(SPARKLE_PUBLIC_ED_KEY\)</string>',
        ),
      ),
    );
    for (final key in [
      'SUEnableInstallerLauncherService',
      'SUVerifyUpdateBeforeExtraction',
    ]) {
      expect(info, matches(RegExp('<key>$key</key>\\s*<true/>')));
    }
    for (final key in [
      'SUEnableAutomaticChecks',
      'SUAllowsAutomaticUpdates',
      'SUAutomaticallyUpdate',
      'SUEnableSystemProfiling',
    ]) {
      expect(info, matches(RegExp('<key>$key</key>\\s*<false/>')));
    }
    expect(info, isNot(contains('SUEnableDownloaderService')));
    expect(
      File('macos/Runner/Configs/AppInfo.xcconfig').readAsStringSync(),
      matches(
        RegExp(
          r'^SPARKLE_PUBLIC_ED_KEY = [A-Za-z0-9+/]{43}=$',
          multiLine: true,
        ),
      ),
    );
  });

  test('macOS packages and signs the pinned Sparkle framework', () {
    final project = File('macos/Runner.xcodeproj/project.pbxproj')
        .readAsStringSync();
    expect(project, contains('https://github.com/sparkle-project/Sparkle'));
    expect(
      project,
      matches(RegExp(r'kind = exactVersion;\s*version = 2\.9\.6;')),
    );
    expect(
      RegExp(r'MACOSX_DEPLOYMENT_TARGET = (\S+);')
          .allMatches(project)
          .map((match) => match.group(1)),
      ['10.15', '10.15', '10.15'],
    );
    expect(project, contains('Sparkle in Frameworks'));
    expect(project, contains('Sparkle in Bundle Framework'));
    expect(project, contains('CodeSignOnCopy'));
    expect(project, contains('MacosUpdateBridge.swift in Sources'));
  });

  test('both macOS entitlements let Sparkle reach its installer', () {
    for (final file in ['DebugProfile.entitlements', 'Release.entitlements']) {
      final entitlements = File('macos/Runner/$file').readAsStringSync();
      expect(
        entitlements,
        matches(
          RegExp(
            r'<key>com\.apple\.security\.temporary-exception\.mach-lookup\.global-name</key>\s*'
            r'<array>\s*<string>\$\(PRODUCT_BUNDLE_IDENTIFIER\)-spks</string>\s*'
            r'<string>\$\(PRODUCT_BUNDLE_IDENTIFIER\)-spki</string>\s*</array>',
          ),
        ),
      );
    }
  });

  test('Sparkle is started only by the channel user action', () {
    final delegate = File('macos/Runner/AppDelegate.swift').readAsStringSync();
    final bridge = File('macos/Runner/MacosUpdateBridge.swift')
        .readAsStringSync();
    expect(delegate, contains('updateBridge.register(messenger:'));
    expect(delegate, isNot(contains('func applicationShouldTerminate(')));
    expect(bridge, contains('case "available":'));
    expect(bridge, contains('case "start":'));
    expect(bridge, contains('volumeIsReadOnly'));
    expect(bridge, contains('/AppTranslocation/'));
    expect(bridge, contains('controller.checkForUpdates(nil)'));
  });
}
