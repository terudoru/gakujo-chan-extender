import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/private_clipboard.dart';

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const channel = MethodChannel(
    'net.yoshida.morebettergakujo/device_auth_support',
  );
  const copiedText = 'private handoff';
  const clearDelay = Duration(minutes: 3);
  late String? clipboard;
  late bool failRead;
  late bool failWrite;
  late int reads;

  setUp(() {
    clipboard = null;
    failRead = false;
    failWrite = false;
    reads = 0;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      switch (call.method) {
        case 'Clipboard.setData':
          if (failWrite) throw PlatformException(code: 'write_failed');
          clipboard = (call.arguments as Map)['text'] as String;
          return null;
        case 'Clipboard.getData':
          reads++;
          if (failRead) throw PlatformException(code: 'read_failed');
          return {'text': clipboard};
        default:
          return null;
      }
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    messenger.setMockMethodCallHandler(channel, null);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('clears the original text after three minutes', (tester) async {
    await copyPrivateText(copiedText, clearLater: true);
    await tester.pump(clearDelay - const Duration(seconds: 1));
    expect(clipboard, copiedText);
    expect(reads, 0);
    await tester.pump(const Duration(seconds: 1));
    expect(clipboard, isEmpty);
    expect(reads, 1);
  });

  testWidgets('preserves newer clipboard text', (tester) async {
    await copyPrivateText(copiedText, clearLater: true);
    await Clipboard.setData(const ClipboardData(text: 'new text'));
    await tester.pump(clearDelay);
    expect(clipboard, 'new text');
  });

  testWidgets('does not schedule a read when clearLater is false', (
    tester,
  ) async {
    await copyPrivateText(copiedText, clearLater: false);
    await tester.pump(clearDelay);
    expect(clipboard, copiedText);
    expect(reads, 0);
  });

  testWidgets('a failed read leaves the clipboard alone', (tester) async {
    await copyPrivateText(copiedText, clearLater: true);
    failRead = true;
    await tester.pump(clearDelay);
    expect(clipboard, copiedText);
    expect(reads, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an initial write failure reaches the caller', (tester) async {
    failWrite = true;
    await expectLater(
      copyPrivateText(copiedText, clearLater: true),
      throwsA(isA<PlatformException>()),
    );
    await tester.pump(clearDelay);
    expect(reads, 0);
  });

  for (final answer in [true, false, null]) {
    test('Android clipboard channel response: ${answer ?? 'throws'}', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      String? method;
      messenger.setMockMethodCallHandler(channel, (call) async {
        method = call.method;
        if (answer == null) throw PlatformException(code: 'unavailable');
        return answer;
      });
      expect(await clipboardOpenToOtherApps(), answer ?? false);
      expect(method, 'clipboardOpenToOtherApps');
    });
  }

  test('skips the clipboard channel off Android', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    var queried = false;
    messenger.setMockMethodCallHandler(channel, (_) async {
      queried = true;
      return true;
    });
    expect(await clipboardOpenToOtherApps(), isFalse);
    expect(queried, isFalse);
  });
}
