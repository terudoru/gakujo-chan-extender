// Opt-in integration test. See docs/development.md for the browser install.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/generated/assignment_attachment.g.dart';
import 'package:morebettergakujo_flutter/src/gakujo_pdf_preview_server.dart';
import 'package:morebettergakujo_flutter/src/gakujo_preview_share.dart';
import 'package:morebettergakujo_flutter/src/gakujo_upload_preview_script.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('bundled file viewers in a real browser', () async {
    final opened = <String>[];
    final directory = await Directory.systemTemp.createTemp(
      'mbg-preview-browser',
    );
    addTearDown(() => directory.delete(recursive: true));
    final shared = <String>[];
    final csv = <List<int>>[];
    final pages = int.parse(Platform.environment['PREVIEW_PAGES'] ?? '100');
    final server = GakujoPdfPreviewServer(
      share: GakujoPreviewShare(
        cacheDirectory: () async => directory,
        present: (params) async {
          final file = params.files!.single;
          shared.add(file.name);
          if (file.name.endsWith('.csv')) csv.add(await file.readAsBytes());
          if (file.name.endsWith('.pdf')) {
            expect(file.mimeType, 'application/pdf');
            expect(await file.length(), greaterThan(pages * 1024 * 1024));
            final tail = await file
                .openRead(await file.length() - 6)
                .expand((x) => x)
                .toList();
            expect(ascii.decode(tail), '%%EOF\n');
          }
        },
      ),
      openExternalLink: (uri) async {
        opened.add(uri.toString());
        return true;
      },
      writeClipboard: (_) async {},
    );
    addTearDown(server.close);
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
    expect(shared, [
      '課題.MARKDOWN',
      '回答.csv',
      'two.csv',
      'two.csv',
      'landscape.png',
      'audio.wav',
      'audio.wav',
      'answer.txt',
      'lecture.pdf',
    ]);
    expect(csv, [
      utf8.encode('項目,備考\r\n001,"1行目\n2行目"\r\n002,ABC\r\n003,DEF'),
      utf8.encode('\uFEFF日本語,2\r\n'),
      utf8.encode('\uFEFF提出用'),
    ]);
  }, timeout: const Timeout(Duration(minutes: 2)));
}
