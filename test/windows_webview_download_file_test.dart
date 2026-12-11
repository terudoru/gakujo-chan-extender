import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:morebettergakujo_flutter/src/file_system_gakujo_download_service.dart';
import 'package:morebettergakujo_flutter/src/gakujo_app_settings.dart';
import 'package:morebettergakujo_flutter/src/gakujo_download_request.dart';
import 'package:morebettergakujo_flutter/src/gakujo_web_app.dart';
import 'package:morebettergakujo_flutter/src/windows_webview_authenticated_download.dart';
import 'package:test/test.dart';

const _request = GakujoDownloadRequest(
  url: 'https://gakujo.iess.niigata-u.ac.jp/file',
  method: 'GET',
  fileName: 'large.bin',
  courseName: '',
  formFields: {},
);

void main() {
  test('Windows rejects HTTP 206 for a full-file download', () async {
    final root = await Directory.systemTemp.createTemp('mbg-partial-webview-');
    addTearDown(() => root.delete(recursive: true));
    final states = [
      {'state': 'chunk', 'index': 0, 'bodyBase64': 'AQID'},
      {
        'state': 'done',
        'payload': {
          'status': 206,
          'ok': true,
          'finalUrl': _request.url,
          'bodyByteLength': 3,
          'chunkCount': 1,
        },
      },
    ].iterator;
    await expectLater(
      receiveWindowsWebViewDownload(
        request: _request,
        temporaryRoot: root,
        start: () async {},
        readState: () async {
          states.moveNext();
          return jsonEncode(states.current);
        },
        cleanup: () async {},
      ),
      throwsA(
        isA<PlatformException>().having(
          (error) => error.code,
          'code',
          'download_failed',
        ),
      ),
    );
    expect(await root.list().toList(), isEmpty);
  });

  test(
      'Windows page errors preserve the exact message and remove scratch files',
      () async {
    final root = await Directory.systemTemp.createTemp('mbg-page-error-');
    var cleaned = false;
    try {
      await expectLater(
        receiveWindowsWebViewDownload(
          request: _request,
          temporaryRoot: root,
          start: () async {},
          readState: () async => jsonEncode({
            'state': 'error',
            'code': 'page_response',
            'message': 'ページが返されました。再ログインしてダウンロード',
          }),
          cleanup: () async {
            cleaned = true;
          },
        ),
        throwsA(isA<PlatformException>().having((error) => error.message,
            'message', 'ページが返されました。再ログインしてダウンロード')),
      );
      expect(cleaned, isTrue);
      expect(await root.list().toList(), isEmpty);
    } finally {
      await root.delete(recursive: true);
    }
  });

  for (final (name, mimeType, body, dispositionName, urlPath, rejected) in [
    (
      'attachment.pdf',
      'text/html; charset=UTF-8',
      '<html>login</html>',
      null,
      'file',
      true,
    ),
    (
      'attachment.pdf',
      'application/xhtml+xml',
      '\uFEFF \n<!DoCtYpE hTmL><html>expired</html>',
      null,
      'file',
      true,
    ),
    ('attachment.pdf', '', '\t<HtMl>login</HtMl>', null, 'file', true),
    (
      'attachment.pdf',
      'application/pdf',
      '<html>login</html>',
      null,
      'file',
      true
    ),
    ('attachment.pdf', 'text/html', '%PDF-1.7', null, 'file', false),
    ('notes.txt', 'text/plain', '<html> is an HTML tag', null, 'file', false),
    (
      'attachment.HTML',
      'text/html',
      '<html>attachment</html>',
      null,
      'file',
      false
    ),
    (
      'Download',
      'text/html',
      '<html>attachment</html>',
      'page.HTM',
      'file',
      false
    ),
    (
      'Download',
      'text/html',
      '<html>attachment</html>',
      null,
      'page.HTML?download=1',
      false
    ),
    (
      'Download',
      'text/html',
      '<html>login</html>',
      null,
      'file?name=page.html',
      true
    ),
    ('', 'text/html', '<html>login</html>', null, 'file', true),
  ]) {
    test(
        'Windows validates pages and cleans temporary files: $name / $mimeType / $urlPath',
        () async {
      final root = await Directory.systemTemp.createTemp('mbg-page-webview-');
      final bytes = utf8.encode(body);
      final states = [
        jsonEncode({
          'state': 'chunk',
          'index': 0,
          'bodyBase64': base64Encode(bytes.sublist(0, 2)),
        }),
        jsonEncode({
          'state': 'chunk',
          'index': 1,
          'bodyBase64': base64Encode(bytes.sublist(2)),
        }),
        jsonEncode({
          'state': 'done',
          'payload': {
            'status': 200,
            'ok': true,
            'finalUrl': 'https://gakujo.iess.niigata-u.ac.jp/$urlPath',
            'mimeType': mimeType,
            'contentDisposition': dispositionName == null
                ? ''
                : 'attachment; filename="$dispositionName"',
            'bodyByteLength': bytes.length,
            'chunkCount': 2,
          },
        }),
      ];
      var cleaned = false;
      try {
        final downloading = receiveWindowsWebViewDownload(
          request: GakujoDownloadRequest(
            url: 'https://gakujo.iess.niigata-u.ac.jp/$urlPath',
            method: 'GET',
            fileName: name,
            courseName: '',
            formFields: {},
          ),
          temporaryRoot: root,
          start: () async {},
          readState: () async => states.removeAt(0),
          cleanup: () async {
            cleaned = true;
          },
        );
        if (rejected) {
          await expectLater(
              downloading,
              throwsA(isA<PlatformException>()
                  .having((error) => error.code, 'code', 'download_failed')
                  .having((error) => error.message, 'message',
                      'ページが返されました。再ログインしてダウンロード')));
        } else {
          final downloaded = await downloading;
          expect(await downloaded.readBytes(), bytes);
          await downloaded.dispose();
        }
        expect(cleaned, isTrue);
        expect(await root.list().toList(), isEmpty);
      } finally {
        await root.delete(recursive: true);
      }
    });
  }

  test('streams the JavaScript response through Dart to a saved file',
      () async {
    final root = await Directory.systemTemp.createTemp('mbg-stream-test-');
    final scratch = await Directory('${root.path}/scratch').create();
    final destination = await Directory('${root.path}/saved').create();
    FlutterSecureStorage.setMockInitialValues({
      'more_better_gakujo_download_root_path': destination.path,
    });
    final bridge = await _Bridge.create();
    try {
      final service = FileSystemGakujoDownloadService(
        usesNativeDownloadRoot: false,
        authenticatedBytesLoader: (request, {userAgent}) =>
            receiveWindowsWebViewDownload(
          request: request,
          temporaryRoot: scratch,
          start: () async {
            expect(await bridge.exchange('start'), 'true');
          },
          readState: () => bridge.exchange('poll'),
          cleanup: () async {
            expect(await bridge.exchange('cleanup'), 'true');
          },
        ),
      );
      final result = await service.download(_request,
          saveMode: DownloadSaveMode.flatToConfiguredFolder);
      final file = File(result.location!);
      expect(await file.length(), 8 * 1024 * 1024 + 13);
      var offset = 0;
      var valid = true;
      await for (final chunk in file.openRead()) {
        for (var index = 0; index < chunk.length; index++) {
          if (chunk[index] != (offset + index) % 251) valid = false;
        }
        offset += chunk.length;
      }
      expect(valid, isTrue);
      expect(await scratch.list().toList(), isEmpty);
      expect(await bridge.exchange('poll'), 'null');
    } finally {
      try {
        await bridge.close();
      } finally {
        await root.delete(recursive: true);
      }
    }
  });

  for (final badState in [
    {
      'state': 'done',
      'payload': {'status': 200, 'ok': true}
    },
    {
      'state': 'done',
      'payload': {'status': 200, 'ok': true, 'bodyBase64': 'AQID'}
    },
    {'state': 'chunk', 'index': 2, 'bodyBase64': 'BAUG'},
    {
      'state': 'done',
      'payload': {
        'status': 200,
        'ok': true,
        'bodyByteLength': 8,
        'chunkCount': 1
      }
    },
    {'state': 'error', 'message': 'network disconnected'},
  ]) {
    test('incomplete download removes its temporary file: $badState', () async {
      final root = await Directory.systemTemp.createTemp('mbg-stream-failure-');
      var cleaned = false;
      final states = [
        jsonEncode({'state': 'chunk', 'index': 0, 'bodyBase64': 'AQID'}),
        jsonEncode(badState),
      ];
      try {
        await expectLater(
            receiveWindowsWebViewDownload(
              request: _request,
              temporaryRoot: root,
              start: () async {},
              readState: () async => states.removeAt(0),
              cleanup: () async {
                cleaned = true;
              },
            ),
            throwsA(anyOf(isFormatException, isA<PlatformException>())));
        expect(cleaned, isTrue);
        expect(await root.list().toList(), isEmpty);
      } finally {
        await root.delete(recursive: true);
      }
    });
  }

  test('a destination failure still removes the completed temporary file',
      () async {
    final root = await Directory.systemTemp.createTemp('mbg-save-failure-');
    FlutterSecureStorage.setMockInitialValues({
      'more_better_gakujo_download_root_path': '${root.path}/missing',
    });
    try {
      final states = [
        '{"state":"chunk","index":0,"bodyBase64":"AQID"}',
        '{"state":"done","payload":{"status":200,"ok":true,"bodyByteLength":3,"chunkCount":1}}',
      ];
      final service = FileSystemGakujoDownloadService(
        usesNativeDownloadRoot: false,
        authenticatedBytesLoader: (request, {userAgent}) =>
            receiveWindowsWebViewDownload(
          request: request,
          temporaryRoot: root,
          start: () async {},
          readState: () async => states.removeAt(0),
          cleanup: () async {},
        ),
      );
      await expectLater(
          service.download(_request,
              saveMode: DownloadSaveMode.flatToConfiguredFolder),
          throwsA(isA<PlatformException>()));
      expect(await root.list().toList(), isEmpty);
    } finally {
      await root.delete(recursive: true);
    }
  });
}

class _Bridge {
  _Bridge(this.process)
      : lines = StreamIterator(process.stdout
            .transform(utf8.decoder)
            .transform(const LineSplitter())),
        errors = process.stderr.transform(utf8.decoder).join();
  final Process process;
  final StreamIterator<String> lines;
  final Future<String> errors;
  static Future<_Bridge> create() async {
    const id = 'file-fixture';
    return _Bridge(await Process.start('node', [
      'test/support/windows_webview_download_file_bridge_script.cts',
      WindowsWebViewAuthenticatedDownloadScript.start(
          requestId: id, request: _request),
      WindowsWebViewAuthenticatedDownloadScript.poll(id),
      WindowsWebViewAuthenticatedDownloadScript.cleanup(id),
    ]));
  }

  Future<String> exchange(String command) async {
    process.stdin.writeln(command);
    if (!await lines.moveNext().timeout(const Duration(seconds: 3))) {
      throw StateError('JavaScript bridge closed unexpectedly');
    }
    return lines.current;
  }

  Future<void> close() async {
    try {
      // Stop the fixture explicitly so shutdown does not depend on pipe EOF.
      process.stdin.writeln('close');
      await process.stdin.flush();
      await process.stdin.close();
      final exitCode = await process.exitCode.timeout(
        const Duration(seconds: 3),
      );
      expect(exitCode, 0, reason: await errors);
    } on TimeoutException {
      process.kill();
      rethrow;
    } finally {
      await lines.cancel();
    }
  }
}
