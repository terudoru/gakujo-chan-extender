import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/gakujo_preview_share.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('net.yoshida.morebettergakujo/window');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final file = File('/cache/資料 #5%.txt');
  final calls = <String>[];
  var mail = false;
  var show = true;
  var active = true;
  var cancelAfter = '';

  setUp(() {
    calls.clear();
    mail = false;
    show = true;
    active = true;
    cancelAfter = '';
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (cancelAfter == call.method) active = false;
      if (call.method == 'hasMailClient') return mail;
      expect(call.method, 'showFile');
      expect(Uri.parse(call.arguments as String), file.uri);
      return show;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  Future<String?> share({bool success = true}) => shareLinuxFile(
    file,
    () => active,
    run: (program, args) async {
      calls.add(program);
      expect(args, ['--attach', file.path]);
      return ProcessResult(0, success ? 0 : 1, '', '');
    },
    open: (uri) async {
      calls.add('open');
      expect(uri, file.parent.uri);
      return success;
    },
  );

  test('opens a draft once and asks to verify the attachment', () async {
    mail = true;
    expect(await share(), 'メールの下書きを開きました。ファイルが添付されているか確認してください');
    expect(calls, ['hasMailClient', 'xdg-email']);
    expect(await share(success: false), isNull);
  });

  test('shows the staged copy for browser or missing mail client', () async {
    expect(await share(), '共有するファイルを表示しました。メールなどに添付してください');
    expect(calls, ['hasMailClient', 'showFile']);
  });

  test('unsafe characters anywhere in the staged path bypass mail', () async {
    for (final mark in ["'", ',']) {
      for (final path in ['/cache/one${mark}two.txt', '/ca${mark}che/a.txt']) {
        final copy = File(path);
        messenger.setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          expect(call.arguments, copy.uri.toString());
          return true;
        });
        expect(await shareLinuxFile(copy, () => true), contains('表示'));
      }
    }
    expect(calls, List.filled(4, 'showFile'));
  });

  test(
    'opens only the folder if selection fails and surfaces failure',
    () async {
      show = false;
      expect(await share(), contains('表示'));
      expect(calls, ['hasMailClient', 'showFile', 'open']);
      messenger.setMockMethodCallHandler(channel, null);
      expect(await share(success: false), isNull);
    },
  );

  test('account change stops a draft or folder fallback', () async {
    mail = true;
    cancelAfter = 'hasMailClient';
    expect(await share(), isNull);
    expect(calls, ['hasMailClient']);
    active = true;
    mail = show = false;
    cancelAfter = 'showFile';
    expect(await share(), isNull);
    expect(calls, ['hasMailClient', 'hasMailClient', 'showFile']);
  });
}
