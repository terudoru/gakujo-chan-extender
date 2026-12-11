import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mbg_pdf_preview/image_view.dart';
import 'package:mbg_pdf_preview/text_view.dart';
import 'package:mbg_pdf_preview/preview_app.dart';
import 'package:mbg_pdf_preview/clipboard_messenger.dart';

void main() {
  testWidgets('image trackpad scroll pans while pinches alone change scale', (tester) async {
    final nativeZoom = PreviewZoomController();
    addTearDown(nativeZoom.dispose);
    final png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg==');
    await tester.pumpWidget(PreviewApp(home: ImagePreview(
      title: 'image.png', bytes: png, onMessage: (_) {}, zoomController: nativeZoom,
    )));
    await tester.pump();
    expect(
      tester.getSize(find.byType(AppBar)).height,
      defaultTargetPlatform == TargetPlatform.android ? 48 : 40,
    );
    for (var i = 0; i < 12; i++) {
      await tester.tap(find.byTooltip('拡大'));
      await tester.pump();
    }
    final viewer = tester.widget<InteractiveViewer>(find.byType(InteractiveViewer));
    final transform = viewer.transformationController!;
    final centre = tester.getCenter(find.byType(InteractiveViewer));
    final before = transform.value.clone();
    expect(before.getMaxScaleOnAxis(), greaterThan(8));
    await tester.sendEventToBinding(PointerScrollEvent(position: centre, scrollDelta: const Offset(30, 40)));
    await tester.pump();
    expect(transform.value.getMaxScaleOnAxis(), before.getMaxScaleOnAxis());
    expect(transform.value.getTranslation(), isNot(before.getTranslation()));
    final trackpad = await tester.createGesture(kind: PointerDeviceKind.trackpad);
    await trackpad.panZoomStart(centre);
    final panScale = transform.value.getMaxScaleOnAxis();
    await trackpad.panZoomUpdate(centre, pan: const Offset(20, 10));
    await tester.pump();
    expect(transform.value.getMaxScaleOnAxis(), panScale);
    await trackpad.panZoomEnd();
    await trackpad.panZoomStart(centre);
    await trackpad.panZoomUpdate(centre, scale: 1.25);
    await tester.pump();
    expect(transform.value.getMaxScaleOnAxis(), greaterThan(panScale));
    await trackpad.panZoomEnd();
    final webPinchScale = transform.value.getMaxScaleOnAxis();
    await tester.sendEventToBinding(PointerScaleEvent(position: centre, scale: 1.1));
    await tester.pump();
    expect(transform.value.getMaxScaleOnAxis(), closeTo(webPinchScale * 1.1, .001),
      reason:'web ctrl-wheel pinches still use the real scale event');
    final nativeScale = transform.value.getMaxScaleOnAxis();
    nativeZoom.zoomBy(1.1);
    await tester.pump();
    expect(transform.value.getMaxScaleOnAxis(), closeTo(nativeScale * 1.1, .001));
    final afterNative = transform.value.clone();
    nativeZoom.zoomBy(double.nan);
    await tester.pump();
    expect(transform.value, afterNative);
    for (var i = 0; i < 10; i++) {
      nativeZoom.zoomBy(1.33);
      await tester.pump();
    }
    expect(transform.value.getMaxScaleOnAxis(), closeTo(16, .001));
    await tester.tap(find.byTooltip('拡大'));
    await tester.pump();
    expect(transform.value.getMaxScaleOnAxis(), closeTo(16, .001));
    await tester.pumpWidget(const SizedBox());
  }, variant: TargetPlatformVariant({TargetPlatform.windows, TargetPlatform.android}));

  testWidgets('host zoom changes text size without losing the current document', (tester) async {
    final nativeZoom = PreviewZoomController();
    addTearDown(nativeZoom.dispose);
    await tester.pumpWidget(PreviewApp(home: TextPreview(
      title: 'sample.txt', text: 'synthetic text', onMessage: (_) {}, zoomController: nativeZoom,
    )));
    final line = find.byWidgetPredicate((widget) => widget is Text && widget.textSpan != null);
    final before = tester.widget<Text>(line.first).style!.fontSize!;
    var expected = before;
    for (var i = 0; i < 5; i++) {
      nativeZoom.zoomBy(1.25);
      expected *= 1.25;
      await tester.pump();
    }
    final after = tester.widget<Text>(line.first).style!.fontSize!;
    expect(after, greaterThan(32));
    expect(after, closeTo(expected, .001));
    await tester.tap(find.byTooltip('拡大'));
    await tester.pump();
    expect(tester.widget<Text>(line.first).style!.fontSize, after + 2);
    for (var i = 0; i < 12; i++) {
      nativeZoom.zoomBy(1.33);
      await tester.pump();
    }
    expect(tester.widget<Text>(line.first).style!.fontSize, 16 * 16);
    expect(find.text('sample.txt'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('text search navigates matches and adjusts font size', (tester) async {
    final messages = <String>[];
    await tester.pumpWidget(PreviewApp(home: TextPreview(
      title: 'sample.txt', text: 'red blue\nred green\nred',
      note: 'notice', onMessage: messages.add,
    )));
    expect(find.text('notice'), findsOneWidget);
    await tester.tap(find.text('閉じる').first);
    await tester.pump();
    expect(find.text('notice'), findsNothing);
    await tester.tap(find.byTooltip('検索'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'red');
    await tester.pumpAndSettle();
    expect(find.text('1 / 3'), findsOneWidget);
    await tester.tap(find.byTooltip('次の検索結果'));
    await tester.pumpAndSettle();
    expect(find.text('2 / 3'), findsOneWidget);
    await tester.tap(find.byTooltip('前の検索結果'));
    await tester.pumpAndSettle();
    expect(find.text('1 / 3'), findsOneWidget);
    final lineFinder = find.byWidgetPredicate((widget) => widget is Text && widget.textSpan != null);
    final textBefore = tester.widget<Text>(lineFinder.first);
    final oldSize = textBefore.style!.fontSize!;
    await tester.tap(find.byTooltip('拡大'));
    await tester.pumpAndSettle();
    final textAfter = tester.widget<Text>(lineFinder.first);
    expect(textAfter.style!.fontSize, oldSize + 2);
    await tester.tap(find.byTooltip('閉じる'));
    expect(messages, contains('mbg-preview-close'));
  });

  testWidgets('image reports decode and close', (tester) async {
    final messages = <String>[];
    final png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg==');
    await tester.pumpWidget(PreviewApp(home: ImagePreview(title: 'image.png', bytes: png, onMessage: messages.add)));
    // Image decoding completes outside the fake test clock.
    for (var i = 0; i < 20 && !messages.contains('mbg-preview-loaded'); i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
    expect(messages, contains('mbg-preview-loaded'));
    await tester.tap(find.byTooltip('拡大'));
    await tester.pump();
    expect(find.text('120%'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(messages, contains('mbg-preview-close'));
  });

  testWidgets('invalid image reports failure', (tester) async {
    final messages = <String>[];
    await tester.pumpWidget(PreviewApp(home: ImagePreview(title: 'bad', bytes: Uint8List.fromList([1, 2, 3]), onMessage: messages.add)));
    for (var i = 0; i < 20 && !messages.contains('mbg-preview-failed'); i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
    expect(messages, contains('mbg-preview-failed'));
  });

  testWidgets('fit uses less image memory and zoom restores full detail', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 600);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final bytes = await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawColor(Colors.red, BlendMode.src);
      final picture = recorder.endRecording();
      final image = await picture.toImage(1600, 1);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      picture.dispose();
      return Uint8List.sublistView(png!);
    });
    await tester.pumpWidget(PreviewApp(home: ImagePreview(
      title: 'wide.png', bytes: bytes!, onMessage: (_) {},
    )));

    ui.Image? displayedImage() =>
        tester.widget<RawImage>(find.byType(RawImage)).image;
    Future<void> waitForWidth(int expected) async {
      for (var i = 0; i < 20 && displayedImage()?.width != expected; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
      }
      expect(displayedImage()?.width, expected);
      expect(displayedImage()?.height, 1);
    }

    await waitForWidth(1280);
    final fitImage = displayedImage();
    tester.view.physicalSize = const Size(807, 600);
    await tester.pump();
    expect(displayedImage(), same(fitImage));
    await tester.tap(find.byTooltip('右に回転'));
    await tester.pump();
    expect(displayedImage(), same(fitImage));
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.byTooltip('拡大'));
      await tester.pump();
    }
    await waitForWidth(1600);
    final fullImage = displayedImage();
    await tester.tap(find.byTooltip('縮小'));
    await tester.pump();
    expect(displayedImage(), same(fullImage));
    await tester.tap(find.byTooltip('全体を表示'));
    await tester.pump();
    await waitForWidth(1280);
  });

  testWidgets('the actual app shell supplies localized text selection and copy failure feedback', (tester) async {
    final messengerKey = GlobalKey<ScaffoldMessengerState>();
    await tester.pumpWidget(PreviewApp(
      scaffoldMessengerKey: messengerKey,
      home: TextPreview(title: 'sample.txt', text: 'copy this text', onMessage: (_) {}),
    ));
    await tester.pumpAndSettle();
    final selectionArea = tester.state<SelectionAreaState>(find.byType(SelectionArea));
    selectionArea.selectableRegion.selectAll(SelectionChangedCause.toolbar);
    await tester.pumpAndSettle();
    expect(find.text('コピー'), findsOneWidget);

    const message = 'コピーできません';
    final messenger = PreviewClipboardMessenger(
      tester.binding.defaultBinaryMessenger,
      writeText: (_) async => throw StateError('clipboard unavailable'),
      onError: () => messengerKey.currentState!.showSnackBar(
        const SnackBar(content: Text(message)),
      ),
    );
    const codec = JSONMethodCodec();
    final response = await messenger.send('flutter/platform', codec.encodeMethodCall(
      const MethodCall('Clipboard.setData', {'text': 'copy'}),
    ));
    expect(() => codec.decodeEnvelope(response!), throwsA(isA<PlatformException>()));
    await tester.pump();
    expect(find.text(message), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
