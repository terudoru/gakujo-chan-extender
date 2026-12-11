import 'dart:async';
import 'dart:math' as math;
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:gakujo_theme/gakujo_theme.dart';
import 'package:web/web.dart' as web;

import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:gakujo_theme/gakujo_loading_indicator.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart' as pdfrx_material;
import 'package:pdfrx/pdfrx.dart';
import 'package:synchronized/synchronized.dart';

import 'outline_view.dart';
import 'bounded_text_searcher.dart';
import 'search_view.dart';
import 'selection_menu.dart';
import 'thumbnails_view.dart';
import 'image_view.dart';
import 'text_view.dart';
import 'clipboard_messenger.dart';
import 'viewer_actions_web.dart';
import 'preview_app.dart';
import 'preview_links.dart';
import 'preview_qr.dart';
import 'preview_scroll.dart';

const _maxPdfBytes = 512 * 1024 * 1024;
const _maxPdfPages = 2000;
final _clipboardMessenger = GlobalKey<ScaffoldMessengerState>();

void main(List<String> args) {
  LucideIcons.forceCompileTimeTreeShaking();
  PreviewClipboardBinding(
    writeText: writePreviewClipboard,
    onError: () => _clipboardMessenger.currentState?.showSnackBar(
      GakujoSnackBar(content: Text('コピーできません')),
    ),
  );
  runApp(
    PreviewApp(
      scaffoldMessengerKey: _clipboardMessenger,
      home: const MainPage(),
    ),
  );
}

class MainPage extends StatefulWidget {
  const MainPage({super.key});

  @override
  State<MainPage> createState() => _MainPageState();
}

class _MainPageState extends State<MainPage> with WidgetsBindingObserver {
  final documentRef = ValueNotifier<PdfDocumentRef?>(null);
  final controller = PdfViewerController();
  final _nativeZoom = PreviewZoomController();
  final showLeftPane = ValueNotifier<bool>(false);
  final outline = ValueNotifier<List<PdfOutlineNode>?>(null);
  final outlineError = ValueNotifier<bool>(false);
  int _outlineRequest = 0;
  bool _textLimitReached = false;
  bool _receivedDocument = false;
  bool _reportReadingProgress = false;
  int _initialPdfPage = 1;
  int? _lastPdfPage;
  String _title = 'PDFプレビュー';
  Uint8List? _imageData;
  String? _textData;
  String? _textNote;
  final textSearcher = ValueNotifier<BoundedPdfTextSearcher?>(null);
  final _fontManager = SerialPdfFontManager();
  late final _qrLinks = PdfQrLinks(controller);
  VoidCallback? _releaseDocument;
  String? _pdfBlobUrl;
  Future<String?>? _pendingPassword;
  String? _lastPassword;

  late final JSFunction _previewListener;
  late final JSFunction _textLimitListener;
  late final JSFunction _viewportListener;

  void _update() {
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _openExternalLink(Uri url) async {
    try {
      await openPreviewLink(url);
    } catch (_) {
      if (mounted) {
        _clipboardMessenger.currentState?.showSnackBar(
          GakujoSnackBar(content: Text('ブラウザーでリンクを開けません')),
        );
      }
    }
  }

  Future<String?> _requestPassword() {
    // pdfrx reloads a successfully opened document when fallback fonts arrive.
    // Reuse its password only after the first load succeeded; wrong passwords
    // must still prompt again. The value remains in memory for this preview.
    if (documentRef.value?.resolveListenable().document != null &&
        _lastPassword != null) {
      return Future.value(_lastPassword);
    }
    return _pendingPassword ??= _showPasswordDialog().whenComplete(() {
      _pendingPassword = null;
    });
  }

  Future<String?> _showPasswordDialog() async {
    if (!mounted) return null;
    web.window.parent?.postMessage(
      'mbg-preview-password-requested'.toJS,
      '*'.toJS,
    );
    try {
      final password = await showGakujoDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (_) => const _PasswordDialog(),
      );
      _lastPassword = password;
      return password;
    } finally {
      web.window.parent?.postMessage(
        'mbg-preview-password-finished'.toJS,
        '*'.toJS,
      );
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    showLeftPane.addListener(_update);
    _viewportListener = ((web.Event event) => _update()).toJS;
    web.window.addEventListener('resize', _viewportListener);
    _textLimitListener = ((web.Event event) {
      if (mounted && !_textLimitReached) {
        setState(() => _textLimitReached = true);
      }
    }).toJS;
    web.window.addEventListener('mbg-pdf-text-limited', _textLimitListener);
    _previewListener = ((web.Event event) {
      final message = event as web.MessageEvent;
      // The app runs the page script in the top frame while this viewer is
      // attached to CampusSquare's inner frame, so the browser reports the
      // top window as the sender. Accept only the parent and its top window.
      final parent = web.window.parent;
      if (parent == null ||
          (!identical(message.source, parent) &&
              !identical(message.source, parent.top))) {
        return;
      }
      final data = message.data;
      if (data != null && data.isA<JSObject>() && !data.isA<JSArrayBuffer>()) {
        final object = data as JSObject;
        final type = object.getProperty<JSAny?>('type'.toJS);
        final name = object.getProperty<JSAny?>('name'.toJS);
        if (type != null && type.isA<JSString>() &&
            (type as JSString).toDart == 'mbg-preview-title' &&
            name != null && name.isA<JSString>()) {
          final trimmed = (name as JSString).toDart.trim();
          setState(() => _title = trimmed.isEmpty
              ? 'PDFプレビュー'
              : trimmed.substring(0, math.min(trimmed.length, 200)));
        } else if (type != null && type.isA<JSString>() &&
            (type as JSString).toDart == 'mbg-preview-zoom') {
          final raw = object.getProperty<JSAny?>('factor'.toJS);
          if (raw != null && raw.isA<JSNumber>()) {
            final factor = (raw as JSNumber).toDartDouble;
            if (factor.isFinite && factor > 0) {
              if (_imageData != null || _textData != null) {
                _nativeZoom.zoomBy(factor);
              } else if (controller.isReady) {
                final zoom = (controller.currentZoom * factor.clamp(.75, 1.33))
                    .clamp(controller.minScale, controller.maxScale);
                unawaited(controller.setZoom(
                  controller.centerPosition,
                  zoom,
                  duration: Duration.zero,
                ));
              }
            }
          }
        } else if (!_receivedDocument && type != null && type.isA<JSString>()) {
          final kind = (type as JSString).toDart;
          if (kind == 'mbg-preview-pdf') {
            final raw = object.getProperty<JSAny?>('data'.toJS);
            if (raw == null) return;
            final rawPage = object.getProperty<JSAny?>('initialPage'.toJS);
            if (raw.isA<web.Blob>()) {
              _receivePdfBlob(
                raw as web.Blob,
                rawPage == null ? null : _parseInitialPdfPage(rawPage),
              );
            } else if (raw.isA<JSArrayBuffer>()) {
              _receivePdf(
                raw as JSArrayBuffer,
                initialPage: _parseInitialPdfPage(rawPage),
              );
            }
          } else if (kind == 'mbg-preview-image') {
            final raw = object.getProperty<JSAny?>('data'.toJS);
            final mime = object.getProperty<JSAny?>('mime'.toJS);
            if (raw != null && raw.isA<JSArrayBuffer>() && mime != null &&
                mime.isA<JSString>() &&
                const {'image/png', 'image/jpeg', 'image/webp'}
                    .contains((mime as JSString).toDart)) {
              final bytes = (raw as JSArrayBuffer).toDart.asUint8List();
              if (bytes.isNotEmpty && bytes.lengthInBytes <= 64 * 1024 * 1024) {
                _receivedDocument = true;
                setState(() => _imageData = bytes);
              }
            }
          } else if (kind == 'mbg-preview-text') {
            final raw = object.getProperty<JSAny?>('text'.toJS);
            final note = object.getProperty<JSAny?>('note'.toJS);
            if (raw != null && raw.isA<JSString>() &&
                (note == null || note.isA<JSString>())) {
              final text = (raw as JSString).toDart;
              final noteText = note == null ? null : (note as JSString).toDart;
              if (text.length <= 4000000 && (noteText?.length ?? 0) <= 4000000) {
                _receivedDocument = true;
                setState(() { _textData = text; _textNote = noteText; });
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) _postPreviewMessage('mbg-preview-loaded');
                });
              }
            }
          }
        }
        return;
      }
      if (data == null || !data.isA<JSArrayBuffer>()) return;
      _receivePdf(data as JSArrayBuffer);
    }).toJS;
    web.window.addEventListener('message', _previewListener);
    web.window.parent?.postMessage('mbg-preview-ready'.toJS, '*'.toJS);
  }

  int _parseInitialPdfPage(JSAny? value) {
    if (value == null || !value.isA<JSNumber>()) return 1;
    final page = (value as JSNumber).toDartDouble;
    if (!page.isFinite || page < 1 || page > _maxPdfPages) return 1;
    final integer = page.toInt();
    return page == integer ? integer : 1;
  }

  void _receivePdf(JSArrayBuffer data, {int? initialPage}) {
    if (_receivedDocument) return;
    final bytes = data.toDart.asUint8List();
    if (bytes.isEmpty || bytes.lengthInBytes > _maxPdfBytes) return;
    _showPdf(
      PdfDocumentRefData(
        bytes,
        sourceName: 'preview.pdf',
        passwordProvider: _requestPassword,
        useProgressiveLoading: true,
      ),
      initialPage,
    );
  }

  void _receivePdfBlob(web.Blob blob, int? initialPage) {
    if (_receivedDocument || blob.size <= 0 || blob.size > _maxPdfBytes) return;
    _pdfBlobUrl = web.URL.createObjectURL(blob);
    _showPdf(
      PdfDocumentRefByLoader(
        (_) async {
          await pdfrxFlutterInitialize();
          final url = _pdfBlobUrl;
          if (url != null) {
            try {
              return await PdfDocument.openUri(
                Uri.parse(url),
                passwordProvider: _requestPassword,
                useProgressiveLoading: true,
                preferRangeAccess: true,
              );
            } on PdfPasswordException {
              rethrow;
            } catch (_) {
              // A browser may reject Range requests on an opaque Blob URL.
              // Keep the original Blob available to load the document again.
              web.URL.revokeObjectURL(url);
              _pdfBlobUrl = null;
              if (!mounted) rethrow;
            }
          }
          final data = await blob.arrayBuffer().toDart;
          return PdfDocument.openData(
            data.toDart.asUint8List(),
            sourceName: 'preview.pdf',
            passwordProvider: _requestPassword,
            useProgressiveLoading: true,
          );
        },
        key: PdfDocumentRefKey('preview.pdf'),
      ),
      initialPage,
    );
  }

  void _showPdf(PdfDocumentRef ref, int? initialPage) {
    _receivedDocument = true;
    _reportReadingProgress = initialPage != null;
    _initialPdfPage = initialPage ?? 1;
    if (_textLimitReached) setState(() => _textLimitReached = false);
    _lastPassword = null;
    _releaseDocument?.call();
    // Keep one shared load alive while viewport/keyboard changes rebuild the
    // viewer. Otherwise an in-flight password prompt can be orphaned.
    _releaseDocument = ref.resolveListenable().addListener(() {});
    documentRef.value = ref;
  }

  void _reportPdfPage(int? page) {
    if (!mounted ||
        !_reportReadingProgress ||
        _lastPdfPage == null ||
        page == null ||
        page < 1 ||
        page > _maxPdfPages ||
        page == _lastPdfPage) {
      return;
    }
    _lastPdfPage = page;
    web.window.parent?.postMessage(
      {'type': 'mbg-preview-page', 'page': page}.jsify(),
      '*'.toJS,
    );
  }

  @override
  void dispose() {
    web.window.removeEventListener('message', _previewListener);
    web.window.removeEventListener('mbg-pdf-text-limited', _textLimitListener);
    web.window.removeEventListener('resize', _viewportListener);
    WidgetsBinding.instance.removeObserver(this);
    textSearcher.value?.dispose();
    textSearcher.dispose();
    showLeftPane.removeListener(_update);
    showLeftPane.dispose();
    outline.dispose();
    outlineError.dispose();
    _lastPassword = null;
    _nativeZoom.dispose();
    _qrLinks.dispose();
    _releaseDocument?.call();
    final url = _pdfBlobUrl;
    if (url != null) web.URL.revokeObjectURL(url);
    documentRef.dispose();
    super.dispose();
  }

  @override
  void didChangeMetrics() {
    super.didChangeMetrics();
    if (mounted) setState(() {});
  }

  void _closePreview() {
    _postPreviewMessage('mbg-preview-close');
  }

  void _postPreviewMessage(String message) =>
      web.window.parent?.postMessage(message.toJS, '*'.toJS);

  static bool determineWhetherMobileDeviceOrNot() {
    final data = MediaQueryData.fromView(
      WidgetsBinding.instance.platformDispatcher.views.single,
    );
    return data.size.shortestSide < 600;
  }

  @override
  Widget build(BuildContext context) {
    if (_imageData != null) {
      return ImagePreview(
        title: _title,
        bytes: _imageData!,
        onMessage: _postPreviewMessage,
        onOpenLink: _openExternalLink,
        zoomController: _nativeZoom,
      );
    }
    if (_textData != null) {
      return TextPreview(
        title: _title,
        text: _textData!,
        note: _textNote,
        onMessage: _postPreviewMessage,
        onOpenLink: _openExternalLink,
        zoomController: _nativeZoom,
      );
    }
    // Flutter Web's MediaQuery can lag the embedded frame's actual height
    // while Android's keyboard is animating. Use the frame's own viewport.
    final width = web.window.innerWidth;
    final height = web.window.innerHeight;
    final narrow = MediaQuery.sizeOf(context).width < 600;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final compactSearch =
        web.window.navigator.userAgent.contains('Android') &&
        showLeftPane.value &&
        width > height &&
        height < 180;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): _closePreview,
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          appBar: compactSearch
              ? null
              : AppBar(
                  flexibleSpace: gakujoAppBarBackdrop,
                  bottom: _textLimitReached
                      ? const PreferredSize(
                          preferredSize: Size.fromHeight(40),
                          child: Padding(
                            padding: EdgeInsets.all(8),
                            child: Text('文書のサイズにより一部の検索・選択を省略'),
                          ),
                        )
                      : null,
                  leading: GakujoIconButton(
                    tooltip: 'サイドパネル',
                    isSelected: showLeftPane.value,
                    icon: const Icon(
                      LucideIcons.panelLeft,
                      size: previewToolbarIconSize,
                    ),
                    selectedIcon: const Icon(
                      LucideIcons.panelLeftClose,
                      size: previewToolbarIconSize,
                    ),
                    onPressed: () => showLeftPane.value = !showLeftPane.value,
                  ),
                  title: Text(
                    _title,
                    style: previewTitleStyle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  actions: [
                    if (!narrow)
                      GakujoIconButton(
                        tooltip: 'ページの並びを変更',
                        onPressed: _changeLayoutType,
                        icon: const Icon(
                          LucideIcons.columns2,
                          size: previewToolbarIconSize,
                        ),
                      ),
                    GakujoIconButton(
                      tooltip: '縮小',
                      onPressed: () {
                        if (controller.isReady) {
                          unawaited(controller.zoomDown());
                        }
                      },
                      icon: const Icon(
                        LucideIcons.zoomOut,
                        size: previewToolbarIconSize,
                      ),
                    ),
                    GakujoIconButton(
                      tooltip: '拡大',
                      onPressed: () {
                        if (controller.isReady) unawaited(controller.zoomUp());
                      },
                      icon: const Icon(
                        LucideIcons.zoomIn,
                        size: previewToolbarIconSize,
                      ),
                    ),
                    if (!narrow)
                      GakujoIconButton(
                        tooltip: '最初のページ',
                        onPressed: () {
                          if (controller.isReady) {
                            unawaited(controller.goToPage(pageNumber: 1));
                          }
                        },
                        icon: const Icon(
                          LucideIcons.skipBack,
                          size: previewToolbarIconSize,
                        ),
                      ),
                    if (!narrow)
                      GakujoIconButton(
                        tooltip: '最後のページ',
                        onPressed: () {
                          if (controller.isReady) {
                            unawaited(
                              controller.goToPage(
                                pageNumber: controller.pageCount,
                              ),
                            );
                          }
                        },
                        icon: const Icon(
                          LucideIcons.skipForward,
                          size: previewToolbarIconSize,
                        ),
                      ),
                    if (narrow)
                      GakujoPopupMenuButton<String>(
                        icon: const Icon(
                          LucideIcons.ellipsisVertical,
                          size: previewToolbarIconSize,
                        ),
                        tooltip: 'その他',
                        onSelected: (value) {
                          if (value == 'layout') {
                            _changeLayoutType();
                          } else if (controller.isReady) {
                            unawaited(
                              controller.goToPage(
                                pageNumber: value == 'first'
                                    ? 1
                                    : controller.pageCount,
                              ),
                            );
                          }
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(
                            value: 'layout',
                            child: PreviewMenuLabel(
                              LucideIcons.columns2,
                              'ページの並びを変更',
                            ),
                          ),
                          PopupMenuItem(
                            value: 'first',
                            child: PreviewMenuLabel(
                              LucideIcons.skipBack,
                              '最初のページ',
                            ),
                          ),
                          PopupMenuItem(
                            value: 'last',
                            child: PreviewMenuLabel(
                              LucideIcons.skipForward,
                              '最後のページ',
                            ),
                          ),
                        ],
                      ),
                    GakujoIconButton(
                      tooltip: '閉じる',
                      onPressed: _closePreview,
                      icon: const Icon(
                        LucideIcons.x,
                        size: previewToolbarIconSize,
                      ),
                    ),
                  ],
                ),
          body: Row(
            children: [
              AnimatedSize(
                duration: const Duration(milliseconds: 300),
                child: ValueListenableBuilder(
                  valueListenable: showLeftPane,
                  builder: (context, isLeftPaneShown, child) {
                    final isMobileDevice = determineWhetherMobileDeviceOrNot();
                    return Visibility(
                      visible: isLeftPaneShown,
                      maintainState: true,
                      child: SizedBox(
                        width: isMobileDevice
                            ? MediaQuery.sizeOf(context).width * .8
                            : 300,
                        child: DecoratedBox(
                          position: DecorationPosition.foreground,
                          decoration: BoxDecoration(
                            border: Border(
                              right: BorderSide(color: colors.outlineVariant),
                            ),
                          ),
                          child: GakujoFrostedSurface(
                            chrome: true,
                            color: colors.surfaceContainerLow,
                            child: DefaultTabController(
                              length: 3,
                              child: Column(
                                children: [
                                  SizedBox(
                                    height: compactSearch ? 0 : null,
                                    child: ClipRect(
                                      child: TabBar(
                                        dividerColor: colors.outlineVariant,
                                        tabs: [
                                          const GakujoTooltip(
                                            message: '検索',
                                            child: Tab(
                                              icon: Icon(
                                                LucideIcons.search,
                                                size: previewToolbarIconSize,
                                              ),
                                            ),
                                          ),
                                          const GakujoTooltip(
                                            message: '目次',
                                            child: Tab(
                                              icon: Icon(
                                                LucideIcons.listTree,
                                                size: previewToolbarIconSize,
                                              ),
                                            ),
                                          ),
                                          const GakujoTooltip(
                                            message: 'ページ一覧',
                                            child: Tab(
                                              icon: Icon(
                                                LucideIcons.images,
                                                size: previewToolbarIconSize,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    child: TabBarView(
                                      children: [
                                        ValueListenableBuilder(
                                          valueListenable: textSearcher,
                                          builder: (context, textSearcher, child) {
                                            if (textSearcher == null) {
                                              return const GakujoLoadingIndicator(
                                                label: 'PDFを読み込み中',
                                              );
                                            }
                                            return TextSearchView(
                                              key: ObjectKey(textSearcher),
                                              textSearcher: textSearcher,
                                            );
                                          },
                                        ),
                                        ValueListenableBuilder(
                                          valueListenable: outline,
                                          builder: (context, outline, child) =>
                                              ValueListenableBuilder(
                                                valueListenable: outlineError,
                                                builder:
                                                    (context, error, child) =>
                                                        OutlineView(
                                                          outline: outline,
                                                          controller:
                                                              controller,
                                                          error: error,
                                                        ),
                                              ),
                                        ),
                                        ValueListenableBuilder(
                                          valueListenable: documentRef,
                                          builder:
                                              (context, documentRef, child) =>
                                                  ThumbnailsView(
                                                    documentRef: documentRef,
                                                    controller: controller,
                                                  ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              Expanded(
                child: Stack(
                  children: [
                    ValueListenableBuilder(
                      valueListenable: documentRef,
                      builder: (context, docRef, child) {
                        if (docRef == null) {
                          return const GakujoLoadingIndicator(
                            label: 'PDFを読み込み中',
                          );
                        }
                        final viewer = PdfViewer(
                          docRef,
                          controller: controller,
                          fontManager: _fontManager,
                          initialPageNumber: _initialPdfPage,
                          params: PdfViewerParams(
                            backgroundColor: colors.surfaceContainer,
                            matchTextColor: colors.tertiary.withValues(
                              alpha: .35,
                            ),
                            activeMatchTextColor: colors.primary.withValues(
                              alpha: .50,
                            ),
                            // A font reload can initialize the same document again.
                            calculateInitialPageNumber: (_, _) => _lastPdfPage,
                            onPageChanged: _reportPdfPage,
                            layoutPages: _layoutPages[_layoutTypeIndex],
                            maxImageBytesCachedOnMemory:
                                determineWhetherMobileDeviceOrNot()
                                ? 16 * 1024 * 1024
                                : 32 * 1024 * 1024,
                            horizontalCacheExtent: isHorizontalLayout ? .5 : .25,
                            verticalCacheExtent: isHorizontalLayout ? .25 : .5,
                            getPageRenderingScale:
                                (context, page, controller, estimatedScale) {
                                  final area = page.width * page.height;
                                  if (!area.isFinite || area <= 0) {
                                    return estimatedScale;
                                  }
                                  final pixelLimit =
                                      determineWhetherMobileDeviceOrNot()
                                      ? 2500000
                                      : 8000000;
                                  return math.min(
                                    math.min(
                                      estimatedScale,
                                      controller.coverScale *
                                          MediaQuery.devicePixelRatioOf(context),
                                    ),
                                    math.sqrt(pixelLimit / area),
                                  );
                                },
                            // pdfrx's default is 0.2, which makes each wheel and
                            // trackpad scroll move only one fifth of its delta.
                            scrollByMouseWheel: 1.0,
                            scrollHorizontallyByMouseWheel: isHorizontalLayout,
                            interactionDelegateProvider:
                                MediaQuery.disableAnimationsOf(context)
                                ? const PdfViewerScrollInteractionDelegateProviderInstant()
                                : const PreviewScrollInteractionProvider(),
                            zoomStepsDelegateProvider:
                                const PreviewZoomStepsProvider(),
                            pageAnchor: isHorizontalLayout
                                ? PdfPageAnchor.left
                                : PdfPageAnchor.top,
                            pageAnchorEnd: isHorizontalLayout
                                ? PdfPageAnchor.right
                                : PdfPageAnchor.bottom,
                            textSelectionParams: const PdfTextSelectionParams(),
                            buildContextMenu: buildSelectionMenu,
                            onKey: (_, key, isRealKeyPress) =>
                                handleSelectionCopyKey(
                                  controller.textSelectionDelegate,
                                  key,
                                  isRealKeyPress,
                                ),
                            keyHandlerParams: PdfViewerKeyHandlerParams(
                              autofocus: true,
                            ),
                            sizeDelegateProvider:
                                PdfViewerSizeDelegateProviderLegacy(
                                  useAlternativeFitScaleAsMinScale: false,
                                  maxScale: previewMaxScale,
                                ),
                            // #547: At least, on Flutter Web on Windows, the default scroll physics
                            // seems to have some issues with zooming and we don't use it here.
                            //scrollPhysics: PdfViewerParams.getScrollPhysics(context),
                            viewerOverlayBuilder:
                                (context, size, handleLinkTap) => [
                                  //
                                  // Example use of PdfOverlayInteractionRegion to handle double-tap for zooming
                                  //
                                  PdfOverlayInteractionRegion(
                                    onDoubleTap: (details) {
                                      unawaited(
                                        controller.zoomUpOnLocalPosition(
                                          localPosition: details.localPosition,
                                          loop: true,
                                        ),
                                      );
                                      return true;
                                    },
                                    child: SizedBox(
                                      width: size.width,
                                      height: size.height,
                                    ),
                                  ),
                                  PdfViewerScrollThumb(
                                    key: ValueKey(isHorizontalLayout),
                                    controller: controller,
                                    orientation: isHorizontalLayout
                                        ? ScrollbarOrientation.bottom
                                        : ScrollbarOrientation.right,
                                    thumbSize: const Size(40, 25),
                                    thumbBuilder:
                                        (
                                          context,
                                          thumbSize,
                                          pageNumber,
                                          controller,
                                        ) => Container(
                                          decoration: BoxDecoration(
                                            color:
                                                colors.surfaceContainerHighest,
                                            border: Border.all(
                                              color: colors.outlineVariant,
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              8,
                                            ),
                                          ),
                                          alignment: Alignment.center,
                                          child: Text(
                                            pageNumber.toString(),
                                            style: theme.textTheme.labelMedium,
                                          ),
                                        ),
                                  ),
                                ],
                            //
                            loadingBannerBuilder:
                                (context, bytesDownloaded, totalBytes) =>
                                    GakujoLoadingIndicator(
                                      label: 'PDFを読み込み中',
                                      value: totalBytes != null
                                          ? bytesDownloaded / totalBytes
                                          : null,
                                    ),
                            // pdfrx loads PDF annotations and PDFium text-detected links.
                            linkWidgetBuilder: (context, link, size) {
                              final destination = link.dest;
                              if (destination != null) {
                                return GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () => unawaited(
                                    controller.goToDest(destination),
                                  ),
                                );
                              }
                              final url = previewHttpUrl(
                                link.url?.toString() ?? '',
                              );
                              if (url == null) return null;
                              return Tooltip(
                                message: url.toString(),
                                child: MouseRegion(
                                  cursor: SystemMouseCursors.click,
                                  child: GestureDetector(
                                    onTap: () =>
                                        unawaited(_openExternalLink(url)),
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .primary
                                            .withAlpha(36),
                                      ),
                                      child: const SizedBox.expand(),
                                    ),
                                  ),
                                ),
                              );
                            },
                            pageOverlaysBuilder: (context, pageRect, page) => [
                              if (page.isLoaded)
                                Positioned(
                                  right: 4,
                                  top: 4,
                                  child: ListenableBuilder(
                                    listenable: _qrLinks,
                                    builder: (context, child) {
                                      final link = _qrLinks.scan(page);
                                      return link == null
                                          ? const SizedBox.shrink()
                                          : PreviewQrButton(
                                              link: link,
                                              onOpen: _openExternalLink,
                                            );
                                    },
                                  ),
                                ),
                            ],
                            pagePaintCallbacks: [
                              if (textSearcher.value != null)
                                textSearcher.value!.pageTextMatchPaintCallback,
                            ],
                            onDocumentChanged: (document) async {
                              if (!mounted) return;
                              _outlineRequest++;
                              outline.value = null;
                              outlineError.value = false;
                              if (document == null) {
                                textSearcher.value?.dispose();
                                textSearcher.value = null;
                              }
                            },
                            errorBannerBuilder: (context, error, stack, ref) {
                              unawaited(
                                Future.microtask(
                                  () => web.window.parent?.postMessage(
                                    'mbg-preview-failed'.toJS,
                                    '*'.toJS,
                                  ),
                                ),
                              );
                              return const PdfLoadFailure();
                            },
                            onViewerReady: (document, controller) async {
                              _qrLinks.viewportChanged();
                              _lastPdfPage = controller.pageNumber;
                              final outlineRequest = ++_outlineRequest;
                              outline.value = null;
                              outlineError.value = false;
                              web.window.parent?.postMessage(
                                'mbg-preview-loaded'.toJS,
                                '*'.toJS,
                              );
                              textSearcher.value?.dispose();
                              textSearcher.value = BoundedPdfTextSearcher(
                                controller,
                              )..addListener(_update);
                              try {
                                final entries = await document.loadOutline();
                                if (mounted &&
                                    outlineRequest == _outlineRequest) {
                                  outline.value = entries;
                                }
                              } catch (_) {
                                if (mounted &&
                                    outlineRequest == _outlineRequest) {
                                  outlineError.value = true;
                                }
                              }
                              if (!mounted) return;
                              controller.requestFocus();
                            },
                          ),
                        );
                        // pdfrx uses a separate Material theme for PDF selections.
                        return pdfrx_material.Theme(
                          data: pdfrx_material.ThemeData(
                            textSelectionTheme:
                                pdfrx_material.TextSelectionThemeData(
                                  selectionColor:
                                      theme.textSelectionTheme.selectionColor,
                                ),
                          ),
                          child: viewer,
                        );
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  int _layoutTypeIndex = 0;

  /// Change the layout logic; see [_layoutPages] for the logics
  void _changeLayoutType() {
    setState(() {
      _layoutTypeIndex = (_layoutTypeIndex + 1) % _layoutPages.length;
    });
  }

  bool get isHorizontalLayout => _layoutTypeIndex == 1;

  /// Page reading order; true to L-to-R that is commonly used by books like manga or such
  var isRightToLeftReadingOrder = false;

  /// Use the first page as cover page
  var needCoverPage = true;

  late final List<PdfPageLayoutFunction?> _layoutPages = [
    // The default layout
    null,
    // Horizontal layout
    (pages, params) {
      final height =
          pages.fold(0.0, (prev, page) => math.max(prev, page.height)) +
          params.margin * 2;
      final pageLayouts = <Rect>[];
      double x = params.margin;
      for (var page in pages) {
        pageLayouts.add(
          Rect.fromLTWH(
            x,
            (height - page.height) / 2, // center vertically
            page.width,
            page.height,
          ),
        );
        x += page.width + params.margin;
      }
      return PdfPageLayout(
        pageLayouts: pageLayouts,
        documentSize: Size(x, height),
      );
    },
    // Facing pages layout
    (pages, params) {
      final width = pages.fold(0.0, (prev, page) => math.max(prev, page.width));

      final pageLayouts = <Rect>[];
      final offset = needCoverPage ? 1 : 0;
      double y = params.margin;
      for (int i = 0; i < pages.length; i++) {
        final page = pages[i];
        final pos = i + offset;
        final isLeft = isRightToLeftReadingOrder
            ? (pos & 1) == 1
            : (pos & 1) == 0;

        final otherSide = (pos ^ 1) - offset;
        final h = 0 <= otherSide && otherSide < pages.length
            ? math.max(page.height, pages[otherSide].height)
            : page.height;

        pageLayouts.add(
          Rect.fromLTWH(
            isLeft
                ? width + params.margin - page.width
                : params.margin * 2 + width,
            y + (h - page.height) / 2,
            page.width,
            page.height,
          ),
        );
        if (pos & 1 == 1 || i + 1 == pages.length) {
          y += h + params.margin;
        }
      }
      return PdfPageLayout(
        pageLayouts: pageLayouts,
        documentSize: Size((params.margin + width) * 2 + params.margin, y),
      );
    },
  ];
}

class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog();

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final _password = TextEditingController();

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GakujoAlertDialog(
    title: const Text('PDFのパスワード'),
    content: TextField(
      controller: _password,
      autofocus: true,
      obscureText: true,
      onSubmitted: (value) => Navigator.of(context).pop(value),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('キャンセル'),
      ),
      TextButton(
        onPressed: () => Navigator.of(context).pop(_password.text),
        child: const Text('開く'),
      ),
    ],
  );
}

class LocalPdfFontResolver implements PdfFontResolver {
  @override
  Future<PdfFontResolution?> resolve(
    PdfFontQuery query,
    PdfFontResolveContext context,
  ) async {
    final isCjk = {
      PdfFontCharset.shiftJis,
      PdfFontCharset.hangul,
      PdfFontCharset.gb2312,
      PdfFontCharset.chineseBig5,
    }.contains(query.charset);
    final path = isCjk
        ? 'assets/NotoSansCJK-Regular.ttc'
        : 'assets/unifont.otf';
    return PdfFontResolution(
      targetFace: isCjk ? '__mbg_cjk' : '__mbg_default',
      resolvedFace: isCjk ? 'Noto Sans CJK JP' : 'Unifont',
      loadData: ({onProgress}) async {
        final data = await rootBundle.load(path);
        final bytes = Uint8List.sublistView(data);
        // The Web backend transfers the whole backing buffer to its worker.
        // The font manager already deduplicates successful registrations.
        return bytes.offsetInBytes == 0 &&
                bytes.lengthInBytes == bytes.buffer.lengthInBytes
            ? bytes
            : Uint8List.fromList(bytes);
      },
    );
  }
}

/// Concurrent page loads can request the same large fallback at once.
/// Serialize registrations so the upstream manager can deduplicate them.
class SerialPdfFontManager extends PdfFontManager {
  SerialPdfFontManager() : super(resolvers: [LocalPdfFontResolver()]);

  final _lock = Lock();

  @override
  Future<PdfFontLoadResult> loadMissingFonts(
    Iterable<PdfFontQuery> queries, {
    PdfFontResolveContext context = const PdfFontResolveContext(),
    bool reloadFonts = true,
    PdfFontLoadProgressCallback? onProgress,
  }) => _lock.synchronized(
    () => super.loadMissingFonts(
      queries,
      context: context,
      reloadFonts: reloadFonts,
      onProgress: onProgress,
    ),
  );
}
