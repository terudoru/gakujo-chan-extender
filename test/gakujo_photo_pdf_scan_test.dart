import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image/image.dart' as img;
import 'package:morebettergakujo_flutter/src/gakujo_photo_pdf_scan.dart';

void main() {
  late Directory directory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('mbg-photo-pdf-test-');
  });

  tearDown(() async {
    for (final entry in await directory.list().toList()) {
      await entry.delete();
    }
    await directory.delete();
  });

  Future<String> writePortrait(String name, {int? orientation}) async {
    final pixels = img.Image(width: 16, height: 32);
    pixels.exif.imageIfd.orientation = orientation;
    final file = File('${directory.path}${Platform.pathSeparator}$name.jpg');
    await file.writeAsBytes(img.encodeJpg(pixels));
    return file.path;
  }

  test(
    'writes pages in the requested order and applies both kinds of rotation',
    () async {
      final portrait = await writePortrait('portrait');
      final jpegRotated = await writePortrait('landscape', orientation: 6);

      final bytes = await buildGakujoPhotoPdf([
        (path: jpegRotated, turns: 0),
        (path: portrait, turns: 0),
        (path: portrait, turns: 1),
      ]);
      expect(bytes.length, lessThanOrEqualTo(5000000));

      final content = latin1.decode(bytes);
      expect(content, startsWith('%PDF-'));
      expect(RegExp(r'/Type\s*/Page\b').allMatches(content), hasLength(3));
      final sizes = [
        for (final box in RegExp(
          r'/MediaBox\s*\[\s*0\s+0\s+([\d.]+)\s+([\d.]+)\s*\]',
        ).allMatches(content))
          double.parse(box.group(1)!) > double.parse(box.group(2)!),
      ];
      expect(sizes, [true, false, true]);
    },
  );

  testWidgets('rapid taps use the displayed page only once', (tester) async {
    final photo = await tester.runAsync(() => writePortrait('scan'));
    var recovered = 0;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => showGakujoPhotoPdfScanner(
            context,
            takeRecoveredPhoto: () {
              recovered++;
              return recovered == 1 ? XFile(photo!) : null;
            },
          ),
          child: const Text('撮影'),
        ),
      ),
    ));
    await tester.tap(find.text('撮影'));
    await tester.pumpAndSettle();
    final add = find.text('直前に撮った写真を追加');
    await tester.tap(add);
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(recovered, 1);
    expect(find.text('撮影した写真が見つかりませんでした。'), findsNothing);
    final rotate = find.byTooltip('1ページを右に回転');
    await tester.tap(rotate);
    await tester.tap(rotate);
    await tester.pumpAndSettle();
    final preview = find.ancestor(of: find.byType(Image), matching: find.byType(RotatedBox));
    expect(tester.widget<RotatedBox>(preview).quarterTurns, 2);
    final remove = find.byTooltip('1ページを削除');
    await tester.tap(remove);
    await tester.tap(remove);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('PDFを添付（0ページ）'), findsOneWidget);
    await tester.tap(find.byTooltip('キャンセル'));
    await tester.pumpAndSettle();
    // Removing a page deletes its file asynchronously, outside the frame loop.
    // Wait for that deletion before tearDown enumerates the temporary files.
    await tester.runAsync(() async {
      final source = File(photo!);
      final timer = Stopwatch()..start();
      while (await source.exists() && timer.elapsed < const Duration(seconds: 5)) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(await source.exists(), isFalse);
    });
  });

  test('rejects an invalid photograph without creating a PDF', () async {
    final file = File('${directory.path}${Platform.pathSeparator}invalid.jpg');
    await file.writeAsString('not an image');
    await expectLater(
      buildGakujoPhotoPdf([(path: file.path, turns: 0)]),
      throwsFormatException,
    );
  });

  test('does not read sources when the page count is out of range', () async {
    await expectLater(buildGakujoPhotoPdf([]), throwsFormatException);
    await expectLater(
      buildGakujoPhotoPdf(List.filled(21, (path: 'not needed', turns: 0))),
      throwsFormatException,
    );
  });
}
