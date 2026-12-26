import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'covers personal details without changing the page',
    () async {
      final result = await Process.run('node', [
        'test/support/privacy_mask_browser.mjs',
      ]);
      expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
    },
    timeout: const Timeout(Duration(seconds: 90)),
    // Uses the Edge that comes with Windows.
    skip:
        !Platform.isWindows ||
        !Directory('web_scripts/node_modules/playwright-core').existsSync(),
  );
}
