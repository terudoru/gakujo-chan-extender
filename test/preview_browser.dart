// Opt-in integration test. See docs/development.md for the browser install.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/generated/assignment_attachment.g.dart';
import 'package:morebettergakujo_flutter/src/gakujo_pdf_preview_server.dart';
import 'package:morebettergakujo_flutter/src/gakujo_upload_preview_script.dart';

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
    final directory = await Directory.systemTemp.createTemp(
      'mbg-preview-browser',
    );
    addTearDown(() => directory.delete(recursive: true));
    final script = File('${directory.path}/upload.js');
    await script.writeAsString(GakujoUploadPreviewScript.build());
    final edits = <String>[];
    final fixture = File('${directory.path}/fixture.txt');
    server.keepEdit = (copy) async {
      edits.add(copy.name);
      if (copy.name == 'answer.txt') await fixture.writeAsBytes(copy.bytes);
      return true;
    };
    final attachment = File('${directory.path}/attachment.js');
    await attachment.writeAsString(
      gakujoAssignmentAttachmentJs({
        'scan': false,
        'shared': false,
        'drop': false,
        'edited': false,
        'editEndpoint': server.editEndpoint,
      }),
    );
    final url = await server.start();
    final result = await Process.run(
      'node',
      ['web_scripts/preview/smoke.mjs'],
      environment: {
        'PREVIEW_URL': url.toString(),
        'EDIT_ENDPOINT': server.editEndpoint!,
        'UPLOAD_SCRIPT': script.path,
        'ATTACHMENT_SCRIPT': attachment.path,
        'EDIT_FIXTURE': fixture.path,
      },
    );
    final log = '${result.stdout}\n${result.stderr}';
    expect(
      result.exitCode,
      0,
      reason: log.replaceAll(url.pathSegments.first, '<token>'),
    );
    expect(opened, ['https://example.org/test', 'https://example.com/qr']);
    expect(edits, ['answer.txt', '画像.png']);
  }, timeout: const Timeout(Duration(minutes: 2)));
}
