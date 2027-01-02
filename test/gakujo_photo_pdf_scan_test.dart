import 'dart:async';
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
    if (await directory.exists()) {
      await directory.delete(recursive: true);
    }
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

  group('normalizeGakujoPhotoPdfFileName', () {
    test('appends .pdf and avoids duplicating existing .pdf suffixes', () {
      expect(normalizeGakujoPhotoPdfFileName('第3回レポート'), '第3回レポート.pdf');
      expect(normalizeGakujoPhotoPdfFileName('answer.pdf'), 'answer.pdf');
      expect(normalizeGakujoPhotoPdfFileName('answer.PDF.pdf'), 'answer.pdf');
      expect(normalizeGakujoPhotoPdfFileName('  report 1  '), 'report 1.pdf');
    });

    test('falls back to the default filename for empty or dot-only input', () {
      expect(normalizeGakujoPhotoPdfFileName(''), '撮影した答案.pdf');
      expect(normalizeGakujoPhotoPdfFileName('   '), '撮影した答案.pdf');
      expect(normalizeGakujoPhotoPdfFileName('.pdf'), '撮影した答案.pdf');
      expect(normalizeGakujoPhotoPdfFileName('..'), '撮影した答案.pdf');
      expect(normalizeGakujoPhotoPdfFileName('///:::'), '撮影した答案.pdf');
    });

    test('sanitizes forbidden characters, bidi controls, and reserved names', () {
      expect(
        normalizeGakujoPhotoPdfFileName('../提出:1/課題*.pdf\u202E'),
        '..提出1課題.pdf',
      );
      expect(normalizeGakujoPhotoPdfFileName('CON'), '_CON.pdf');
      expect(normalizeGakujoPhotoPdfFileName('nul.txt'), '_nul.txt.pdf');
    });

    test('truncates long ASCII and Japanese filenames while keeping .pdf', () {
      final longAscii = normalizeGakujoPhotoPdfFileName('a' * 300);
      expect(longAscii, endsWith('.pdf'));
      expect(longAscii.length, lessThanOrEqualTo(200));
      expect(utf8.encode(longAscii).length, lessThanOrEqualTo(240));

      final longJapanese = normalizeGakujoPhotoPdfFileName('あ' * 120);
      expect(longJapanese, endsWith('.pdf'));
      expect(longJapanese.length, lessThanOrEqualTo(200));
      expect(utf8.encode(longJapanese).length, lessThanOrEqualTo(240));
    });
  });

  test('discardGakujoPhotoPdf deletes custom-named PDFs inside scan dirs only', () async {
    final scanDir = await directory.createTemp('mbg-photo-pdf-');
    final customPdf = File('${scanDir.path}${Platform.pathSeparator}課題1.pdf');
    await customPdf.writeAsBytes([1, 2, 3]);

    final otherDir = await directory.createTemp('other-');
    final otherPdf = File('${otherDir.path}${Platform.pathSeparator}課題1.pdf');
    await otherPdf.writeAsBytes([1, 2, 3]);

    await discardGakujoPhotoPdf(
      XFile(customPdf.path, name: '課題1.pdf'),
      temporaryDirectory: () async => directory,
    );
    await discardGakujoPhotoPdf(
      XFile(otherPdf.path, name: '課題1.pdf'),
      temporaryDirectory: () async => directory,
    );

    expect(await customPdf.exists(), isFalse);
    expect(await scanDir.exists(), isFalse);
    expect(await otherPdf.exists(), isTrue);
  });

  testWidgets('picks existing gallery photos and outputs a custom PDF name', (tester) async {
    final first = await tester.runAsync(() => writePortrait('gallery-1'));
    final second = await tester.runAsync(() => writePortrait('gallery-2'));
    final picker = _FakeScannerImagePicker(
      multiImages: [
        [XFile(first!), XFile(second!)],
      ],
    );
    var completed = false;
    XFile? created;

    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () {
            unawaited(
              showGakujoPhotoPdfScanner(
                context,
                imagePicker: picker,
                temporaryDirectory: () async => directory,
              ).then((value) {
                created = value;
                completed = true;
              }),
            );
          },
          child: const Text('開く'),
        ),
      ),
    ));

    await tester.tap(find.text('開く'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('写真を選ぶ'));
    await tester.pumpAndSettle();

    expect(picker.lastMultiLimit, 20);
    expect(find.text('1ページ'), findsOneWidget);
    expect(find.text('2ページ'), findsOneWidget);
    expect(find.text('PDFを添付（2ページ）'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '解析学_第3回.pdf');
    await tester.pump();

    await tester.tap(find.text('PDFを添付（2ページ）'));
    for (var i = 0; i < 100 && !completed; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();

    expect(completed, isTrue);
    expect(created, isNotNull);
    expect(created!.name, '解析学_第3回.pdf');
    final bytes = await tester.runAsync(() => File(created!.path).readAsBytes());
    final content = latin1.decode(bytes!);
    expect(content, startsWith('%PDF-'));
    expect(RegExp(r'/Type\s*/Page\b').allMatches(content), hasLength(2));

    await tester.runAsync(
      () => discardGakujoPhotoPdf(
        created!,
        temporaryDirectory: () async => directory,
      ),
    );
    expect(await tester.runAsync(() => File(created!.path).exists()), isFalse);
  });

  testWidgets('falls back to default filename when input is cleared', (tester) async {
    final photo = await tester.runAsync(() => writePortrait('gallery-default'));
    final picker = _FakeScannerImagePicker(
      multiImages: [
        [XFile(photo!)],
      ],
    );
    var completed = false;
    XFile? created;

    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () {
            unawaited(
              showGakujoPhotoPdfScanner(
                context,
                imagePicker: picker,
                temporaryDirectory: () async => directory,
              ).then((value) {
                created = value;
                completed = true;
              }),
            );
          },
          child: const Text('開く'),
        ),
      ),
    ));

    await tester.tap(find.text('開く'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('写真を選ぶ'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '   ');
    await tester.pump();

    await tester.tap(find.text('PDFを添付（1ページ）'));
    for (var i = 0; i < 100 && !completed; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();

    expect(completed, isTrue);
    expect(created, isNotNull);
    expect(created!.name, '撮影した答案.pdf');
  });

  testWidgets('enforces 20-page limit and uses single gallery pick for the last slot', (tester) async {
    final initial = await tester.runAsync(() async {
      return [
        for (var i = 0; i < 19; i++) XFile(await writePortrait('p$i')),
      ];
    });
    final lastSlot = await tester.runAsync(() => writePortrait('p19'));
    final picker = _FakeScannerImagePicker(
      multiImages: [initial!],
      galleryImage: XFile(lastSlot!),
    );

    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => showGakujoPhotoPdfScanner(
            context,
            imagePicker: picker,
            temporaryDirectory: () async => directory,
          ),
          child: const Text('開く'),
        ),
      ),
    ));

    await tester.tap(find.text('開く'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('写真を選ぶ'));
    await tester.pumpAndSettle();
    expect(find.text('PDFを添付（19ページ）'), findsOneWidget);

    await tester.tap(find.text('写真を選ぶ'));
    await tester.pumpAndSettle();
    expect(picker.singleGalleryCalls, 1);
    expect(find.text('PDFを添付（20ページ）'), findsOneWidget);

    final chooseButton = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, '写真を選ぶ'),
    );
    expect(chooseButton.onPressed, isNull);

    await tester.tap(find.byTooltip('キャンセル'));
    await tester.pumpAndSettle();
  });

  testWidgets('trims overflow gallery results, reports error, and cleans up dropped files', (tester) async {
    final files = await tester.runAsync(() async {
      return [
        for (var i = 0; i < 22; i++) XFile(await writePortrait('over$i')),
      ];
    });
    final picker = _FakeScannerImagePicker(multiImages: [files!]);

    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => showGakujoPhotoPdfScanner(
            context,
            imagePicker: picker,
            temporaryDirectory: () async => directory,
          ),
          child: const Text('開く'),
        ),
      ),
    ));

    await tester.tap(find.text('開く'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('写真を選ぶ'));
    await tester.pumpAndSettle();

    expect(find.text('PDFを添付（20ページ）'), findsOneWidget);
    expect(find.text('最大20ページのため、先頭20枚を追加しました。'), findsOneWidget);
    expect(await tester.runAsync(() => File(files[20].path).exists()), isFalse);
    expect(await tester.runAsync(() => File(files[21].path).exists()), isFalse);

    await tester.tap(find.byTooltip('キャンセル'));
    await tester.pumpAndSettle();
  });

  testWidgets('handles gallery errors and duplicate photo paths safely', (tester) async {
    final shared = await tester.runAsync(() => writePortrait('dup'));
    final picker = _FakeScannerImagePicker(
      multiImages: [
        [XFile(shared!), XFile(shared)],
      ],
      multiErrorOnCall: 2,
    );

    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => showGakujoPhotoPdfScanner(
            context,
            imagePicker: picker,
            temporaryDirectory: () async => directory,
          ),
          child: const Text('開く'),
        ),
      ),
    ));

    await tester.tap(find.text('開く'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('写真を選ぶ'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('PDFを添付（2ページ）'), findsOneWidget);

    await tester.tap(find.byTooltip('1ページを削除'));
    await tester.pumpAndSettle();
    expect(find.text('PDFを添付（1ページ）'), findsOneWidget);
    // The shared file is still referenced by the remaining page.
    expect(await tester.runAsync(() => File(shared).exists()), isTrue);

    await tester.tap(find.text('写真を選ぶ'));
    await tester.pumpAndSettle();
    expect(find.text('写真へのアクセス許可を確認してください'), findsOneWidget);

    await tester.tap(find.byTooltip('キャンセル'));
    await tester.pumpAndSettle();
  });
}

class _FakeScannerImagePicker extends ImagePicker {
  _FakeScannerImagePicker({
    this.multiImages = const [],
    this.galleryImage,
    this.multiErrorOnCall,
  });

  final List<List<XFile>> multiImages;
  final XFile? galleryImage;
  final int? multiErrorOnCall;
  int _multiCalls = 0;
  int singleGalleryCalls = 0;
  int? lastMultiLimit;

  @override
  Future<List<XFile>> pickMultiImage({
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    int? limit,
    bool requestFullMetadata = true,
  }) async {
    _multiCalls++;
    lastMultiLimit = limit;
    if (multiErrorOnCall == _multiCalls) {
      throw StateError('permission denied');
    }
    if (_multiCalls - 1 < multiImages.length) {
      return multiImages[_multiCalls - 1];
    }
    return const [];
  }

  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) async {
    if (source == ImageSource.gallery) {
      singleGalleryCalls++;
      return galleryImage;
    }
    return null;
  }
}
