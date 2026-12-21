// Opt-in integration test. See docs/development.md for the browser install.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/gakujo_pdf_preview_server.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('bundled file viewers in a real browser', () async {
    final opened = <String>[];
    final server = GakujoPdfPreviewServer(
      openExternalLink: (uri) async {
        opened.add(uri.toString());
        return true;
      },
      writeClipboard: (_) async {},
    );
    addTearDown(server.close);
    final url = await server.start();
    final result = await Process.run(
      'node',
      ['web_scripts/preview/smoke.mjs'],
      environment: {'PREVIEW_URL': url.toString()},
    );
    final log = '${result.stdout}\n${result.stderr}';
    expect(
      result.exitCode,
      0,
      reason: log.replaceAll(url.pathSegments.first, '<token>'),
    );
    expect(opened, ['https://example.org/test', 'https://example.com/qr']);
  }, timeout: const Timeout(Duration(minutes: 2)));
}
