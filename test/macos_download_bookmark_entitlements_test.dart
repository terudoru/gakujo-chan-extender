import 'dart:io';

import 'package:test/test.dart';

void main() {
  for (final path in [
    'macos/Runner/DebugProfile.entitlements',
    'macos/Runner/Release.entitlements',
  ]) {
    test('$path grants app-scoped download bookmarks', () async {
      final contents = await File(path).readAsString();

      expect(
        contents,
        matches(
          RegExp(
            r'<key>com\.apple\.security\.files\.bookmarks\.app-scope</key>\s*<true\s*/>',
          ),
        ),
      );
    });
  }
}
