import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/gakujo_linux_preview.dart';
import 'package:morebettergakujo_flutter/src/gakujo_pdf_preview_server.dart';

void main() {
  const id = '0123456789abcdeffedcba9876543210';
  const other = '0123456789abcdeffedcba9876543211';
  late GakujoLinuxPreview bridge;
  late GakujoPdfPreviewServer server;
  late List<String> actions;
  late bool current;

  setUp(() {
    actions = [];
    current = true;
    bridge = GakujoLinuxPreview();
    server = GakujoPdfPreviewServer(
      linuxScheme: true,
      writeClipboard: (value) async {
        actions.add(value);
      },
      openExternalLink: (uri) async {
        actions.add(uri.toString());
        return true;
      },
    );
  });
  tearDown(() => server.close());

  Future<void> run(
    FutureOr<String> Function() read, {
    String key = id,
    int size = 3,
    String action = 'clipboard',
    String name = '',
  }) => bridge.handle(
    jsonEncode({'id': key, 'action': action, 'name': name, 'size': size}),
    server: server,
    current: () => current,
    evaluate: (script) async {
      if (script.contains('.finish(')) {
        actions.add(script.contains('true') ? 'done' : 'failed');
        return '';
      }
      expect(script, contains('window===window.top'));
      expect(script, contains('https://gakujo.iess.niigata-u.ac.jp'));
      return read();
    },
  );

  test(
    'ordered transfer and edit capability are scoped to this login',
    () async {
      final first = Uint8List(1024 * 1024)..[0] = 11;
      final pieces = ['pending', '$id:0:${base64Encode(first)}', '$id:1:YWJj'];
      server.keepEdit = (copy) async {
        expect(copy.name, '講義.txt');
        expect(copy.bytes.length, first.length + 3);
        expect(copy.bytes.first, 11);
        expect(copy.bytes.last, 99);
        actions.add('kept');
        return true;
      };
      final endpoint = server.editEndpoint!;
      await run(
        () => pieces.removeAt(0),
        action: endpoint,
        name: '講義.txt',
        size: first.length + 3,
      );
      server.keepEdit = null;
      await run(
        () => fail('stale capability'),
        action: endpoint,
        name: '講義.txt',
      );
      expect(actions, ['kept', 'done', 'failed']);
    },
  );

  test('changing account releases the action on the retained page', () async {
    final started = Completer<void>();
    final waiting = Completer<String>();
    final pending = run(() {
      started.complete();
      return waiting.future;
    });
    await started.future;
    current = false;
    await bridge.accountChanged((script) async => actions.add(script));
    expect(actions, ['window.__MBG_PREVIEW_ACTION?.finish("$id",false)']);
    waiting.complete('$id:0:YWJj');
    await pending;
    expect(actions, hasLength(1));
  });

  test('wrong order, length, owner and oversized files fail closed', () async {
    for (final invalid in ['$id:1:YWJj', '$id:0:YWI=', '$other:0:YWJj', '']) {
      await run(() => invalid);
    }
    await run(
      () => fail('too large'),
      name: 'a.pdf',
      action: 'share-file',
      size: 64 * 1024 * 1024 + 1,
    );
    expect(actions, List.filled(5, 'failed'));
    await run(() => '$id:0:YWJj');
    expect(actions.last, 'done');
    expect(actions, contains('abc'));
  });

  test(
    'second transfer, cancellation and page or account changes cannot write',
    () async {
      final waiting = Completer<String>();
      final started = Completer<void>();
      final pending = run(() {
        started.complete();
        return waiting.future;
      });
      await started.future;
      await run(() => fail('already running'), key: other);
      bridge.cancel();
      waiting.complete('$id:0:YWJj');
      await pending;
      await run(() {
        current = false;
        return '$id:0:YWJj';
      });
      expect(actions, ['failed', 'failed']);
    },
  );
}
