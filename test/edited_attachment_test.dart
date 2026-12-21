import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/gakujo_edited_attachment.dart';
import 'package:morebettergakujo_flutter/src/gakujo_web_app.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final payload = Uint8List.fromList([
    ...utf8.encode('講義1.docx\n'),
    80,
    75,
    0,
    255,
  ]);

  test('edited copies retain binary data and reject unsafe names and unsupported formats', () {
    final copy = EditedAttachment.parse(payload)!;
    expect(copy.name, '講義1.docx');
    expect(copy.mime, endsWith('wordprocessingml.document'));
    expect(copy.bytes, [80, 75, 0, 255]);
    expect(EditedAttachment.mimeForName('課題.MARKDOWN'), 'text/markdown');
    for (final name in [
      '../a.txt',
      r'a\b.txt',
      'a.exe',
      'a.xlsm',
      'a\u202epdf.txt',
      'a\r.txt',
      '.pdf',
    ]) {
      expect(EditedAttachment.parse(utf8.encode('$name\ncontent')), isNull);
    }
    expect(EditedAttachment.parse(utf8.encode('a.pdf\n')), isNull);
    expect(EditedAttachment.parse(Uint8List.fromList([255, 10, 0])), isNull);
  });

  test('a challenge or new account invalidates a held copy immediately', () {
    final slot = EditedAttachmentSlot(() {});
    addTearDown(slot.dispose);
    final identity = GakujoLoginIdentity(onActiveChanged: slot.clear)
      ..active = 'A';
    final copy = EditedAttachment.parse(payload)!;
    slot.keep('A', copy);
    expect(slot.forAccount('B'), isNull);
    expect(slot.forAccount(null), isNull);
    expect(slot.forAccount(identity.active), same(copy));
    identity.challenge();
    expect(slot.forAccount('A'), isNull);
    identity.active = 'A';
    slot.keep('A', copy);
    identity.submit('B');
    expect(slot.forAccount('A'), isNull);
    expect(slot.forAccount('B'), isNull);
  });

  testWidgets(
    'expiry restarts on replacement and clear invalidates the pending copy',
    (tester) async {
      var changes = 0;
      final slot = EditedAttachmentSlot(() => changes++);
      addTearDown(slot.dispose);
      final copy = EditedAttachment.parse(payload)!;
      slot.keep('A', copy);
      await tester.pump(const Duration(minutes: 29));
      slot.keep('A', copy);
      await tester.pump(const Duration(minutes: 1));
      expect(slot.forAccount('A'), same(copy));
      await tester.pump(const Duration(minutes: 29));
      expect(slot.forAccount('A'), isNull);
      expect(changes, 3);
      slot.keep('A', copy);
      slot.clear();
      expect(slot.forAccount('A'), isNull);
      expect(changes, 5);
    },
  );
}
