import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/app_update_service.dart';

void main() {
  group('AppUpdateService version comparison', () {
    int compare(String left, String right) {
      return AppUpdateService.compareVersionsForTesting(left, right).sign;
    }

    test('compares numeric semantic versions', () {
      expect(compare('v1.2.4', '1.2.3'), 1);
      expect(compare('1.2.3', '1.2.4'), -1);
      expect(compare('1.2.3', 'v1.2.3+45'), 0);
    });

    test('keeps pre-release suffixes from erasing patch versions', () {
      expect(compare('v1.2.3-beta.1', '1.2.2'), 1);
      expect(compare('1.2.10-rc1', '1.2.9'), 1);
    });

    test('orders betas below their final release', () {
      expect(compare('v1.2.3', '1.2.3-beta.1'), 1);
      expect(compare('1.2.3-beta.10', '1.2.3-beta.2'), 1);
    });

    test('takes the beta suffix from a matching release tag only', () {
      String installed(String tag) =>
          installedAppVersion('1.2.3', releaseTag: tag);
      expect(installed('v1.2.3-beta.1'), '1.2.3-beta.1');
      expect(installed('v1.2.3'), '1.2.3');
      expect(installed('v1.2.4-beta.1'), '1.2.3');
      expect(installed(''), '1.2.3');
    });

    test('can recover versions from prefixed tag names', () {
      expect(compare('release-2026.6.23', '2026.6.22'), 1);
      expect(compare('MoreBetterGakujo-v0.67.1', '0.67.0'), 1);
    });

    test('preserves numeric ordering and zero padding of legacy tags', () {
      expect(compare('latest', '0.0.0'), 0);
      expect(compare('1.2', '1.2.0'), 0);
      expect(compare('1.2.3.10.0', '1.2.3.9.10'), 1);
      expect(compare('1.2.3.0.1', '1.2.3'), 1);
      expect(compare('1.2.3.4.0', '1.2.3.4'), 0);
    });
  });
}
