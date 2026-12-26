import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/widgets/privacy_mask_dialog.dart';

void main() {
  test('words are split, trimmed and too-short ones dropped', () {
    expect(parsePrivacyMaskWords(' 架空 花子、abc,abc，x、 '), ['架空 花子', 'abc']);
  });

  test(
    'covers personal details without changing the page',
    () async {
      final result = await Process.run('node', [
        'test/support/privacy_mask_browser.mjs',
      ]);
      expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
    },
    // Uses the Edge that comes with Windows.
    skip:
        !Platform.isWindows ||
        !Directory('web_scripts/node_modules/playwright-core').existsSync(),
  );
}
