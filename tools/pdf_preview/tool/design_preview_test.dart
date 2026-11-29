import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gakujo_theme/gakujo_loading_indicator.dart';
import 'package:mbg_pdf_preview/bounded_text_searcher.dart';
import 'package:mbg_pdf_preview/image_view.dart';
import 'package:mbg_pdf_preview/outline_view.dart';
import 'package:mbg_pdf_preview/preview_app.dart';
import 'package:mbg_pdf_preview/search_view.dart';
import 'package:mbg_pdf_preview/text_view.dart';
import 'package:mbg_pdf_preview/thumbnails_view.dart';
import 'package:pdfrx/pdfrx.dart';

Future<void> loadFont(String family, String path) async {
  final data = await File(path).readAsBytes();
  await (FontLoader(
    family,
  )..addFont(Future.value(ByteData.sublistView(data)))).load();
}

void main() {
  _DesignPreviewBinding();
  const capture = String.fromEnvironment(
    'PREVIEW_CAPTURE',
    defaultValue: 'after',
  );
  final output = Directory(
    capture == 'dark'
        ? 'build/design_preview_dark'
        : 'build/design_preview/$capture',
  );

  setUpAll(() async {
    final pubCache = Platform.environment['PUB_CACHE'] ?? 'E:/dev/pub-cache';
    await loadFont('MBGPreviewUI', 'assets/MBGPreviewUI.otf');
    await loadFont('MBGPreviewNoto', 'assets/NotoSansCJK-Regular.ttc');
    await loadFont('Unifont', 'assets/unifont.otf');
    await loadFont(
      'packages/lucide_icons_flutter/Lucide',
      '$pubCache/hosted/pub.dev/lucide_icons_flutter-4.0.5/assets/lucide.ttf',
    );
    if (capture == 'before') {
      await loadFont(
        'MaterialIcons',
        '../../assets/pdf_preview/web/assets/fonts/MaterialIcons-Regular.otf',
      );
    }
    await output.create(recursive: true);
  });

  testWidgets('capture preview toolbars with bundled fonts', (tester) async {
    tester.binding.platformDispatcher.platformBrightnessTestValue =
        capture == 'dark' ? Brightness.dark : Brightness.light;
    addTearDown(
      tester.binding.platformDispatcher.clearPlatformBrightnessTestValue,
    );
    final previousCache = Pdfrx.cacheDirectoryPath;
    final previousEngine = PdfrxEntryFunctions.instance;
    Pdfrx.cacheDirectoryPath = output.absolute.path;
    PdfrxEntryFunctions.instance = _PreviewPdfEngine();
    addTearDown(() {
      Pdfrx.cacheDirectoryPath = previousCache;
      PdfrxEntryFunctions.instance = previousEngine;
    });
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final boundaryKey = GlobalKey();

    Future<void> show(Widget home) async {
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundaryKey,
          child: PreviewApp(home: home),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        Theme.of(tester.element(find.byWidget(home))).brightness,
        capture == 'dark' ? Brightness.dark : Brightness.light,
      );
    }

    Future<void> save(String name) async {
      final boundary =
          boundaryKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final image = await boundary.toImage();
        try {
          final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
          await File('${output.path}/$name.png').writeAsBytes(
            png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
          );
        } finally {
          image.dispose();
        }
      });
      expect(tester.takeException(), isNull);
    }

    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg==',
    );
    final messages = <String>[];
    await show(
      ImagePreview(
        title: '配布資料_Résumé_2026.png',
        bytes: png,
        onMessage: messages.add,
      ),
    );
    expect(
      tester.widget<Text>(find.text('配布資料_Résumé_2026.png')).style?.fontFamily,
      'MBGPreviewNoto',
    );
    for (var attempt = 0; attempt < 20 && messages.isEmpty; attempt++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }
    expect(messages, contains('mbg-preview-loaded'));
    await save('image');
    final mouse = await tester.createGesture(kind: ui.PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(find.byTooltip('縮小')));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('縮小'), findsOneWidget);
    await save('image-tooltip');
    await mouse.removePointer();
    await tester.pumpAndSettle();

    await show(
      TextPreview(
        title: '配布資料.txt',
        text: '配布資料\n\n授業の予定\n授業の内容\n提出する資料',
        onMessage: (_) {},
      ),
    );
    await tester.tap(find.byTooltip('検索'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '資料');
    await tester.pumpAndSettle();
    expect(find.text('1 / 2'), findsOneWidget);
    await save('text-search');

    tester.view.physicalSize = const Size(560, 800);
    await show(
      ImagePreview(
        title: '配布資料_Résumé_2026.png',
        bytes: png,
        onMessage: (_) {},
      ),
    );
    await tester.tap(find.byTooltip('その他'));
    await tester.pumpAndSettle();
    expect(find.text('全体を表示'), findsOneWidget);
    await save('image-menu');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    await show(TextPreview(title: '配布資料.txt', text: '配布資料', onMessage: (_) {}));
    await tester.tap(find.byTooltip('その他'));
    await tester.pumpAndSettle();
    expect(find.text('折り返し'), findsOneWidget);
    await save('text-menu');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    tester.view.physicalSize = const Size(1280, 800);
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundaryKey,
        child: const PreviewApp(
          home: Scaffold(body: GakujoLoadingIndicator(label: 'PDFを読み込み中')),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    await save('pdf-loading');
    await show(const Scaffold(body: PdfLoadFailure()));
    await save('pdf-error');

    Future<void> showPanel(Widget child) => show(
      Scaffold(
        body: Align(
          alignment: Alignment.centerLeft,
          child: SizedBox(width: 280, child: child),
        ),
      ),
    );

    final controller = _PreviewController();
    final searcher = _PreviewSearcher(controller);
    addTearDown(searcher.dispose);
    await showPanel(TextSearchView(textSearcher: searcher));
    await save('pdf-search-idle');
    await tester.enterText(find.byType(TextField), '架空語');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('該当なし'), findsOneWidget);
    await save('pdf-search-empty');
    await showPanel(OutlineView(outline: const [], controller: controller));
    await save('pdf-outline-empty');
    await showPanel(
      OutlineView(outline: null, controller: controller, error: true),
    );
    await save('pdf-outline-error');
    await showPanel(
      ThumbnailsView(
        documentRef: PdfDocumentRefDirect(_EmptyDocument(), autoDispose: false),
        controller: controller,
      ),
    );
    expect(find.text('ページなし'), findsOneWidget);
    await save('pdf-thumbnails-empty');
  });
}

class _EmptyDocument extends Fake implements PdfDocument {
  @override
  String get sourceName => 'preview-empty-document';

  @override
  List<PdfPage> get pages => const [];

  @override
  Stream<PdfDocumentEvent> get events => const Stream.empty();

  @override
  Future<void> loadPagesProgressively<T>({
    PdfPageLoadingCallback<T>? onPageLoadProgress,
    T? data,
    Duration loadUnitDuration = const Duration(milliseconds: 250),
    int? startPageNumber,
  }) async {}
}

class _PreviewPdfEngine extends Fake implements PdfrxEntryFunctions {
  @override
  Future<void> init() async {}
}

class _PreviewPage extends Fake implements PdfPage {
  @override
  int get pageNumber => 1;
}

class _SearchDocument extends _EmptyDocument {
  @override
  List<PdfPage> get pages => [_PreviewPage()];
}

class _PreviewController extends PdfViewerController {
  @override
  bool get isReady => true;

  @override
  final PdfDocument document = _SearchDocument();

  @override
  void invalidate() {}

  @override
  FutureOr<T?> useDocument<T>(
    FutureOr<T> Function(PdfDocument) task, {
    bool ensureLoaded = true,
    Completer? cancelLoading,
  }) => task(document);
}

class _PreviewSearcher extends BoundedPdfTextSearcher {
  _PreviewSearcher(super.controller);

  @override
  Future<PdfPageText?> loadText({required int pageNumber}) async => PdfPageText(
    pageNumber: pageNumber,
    fullText: '配布資料',
    charRects: const [],
    fragments: const [],
  );
}

class _DesignPreviewBinding extends AutomatedTestWidgetsFlutterBinding {
  @override
  bool get disableShadows => false;
}
