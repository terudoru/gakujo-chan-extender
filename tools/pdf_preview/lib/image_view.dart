import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:gakujo_theme/gakujo_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart';

import 'preview_app.dart'
    show PreviewMenuLabel, PreviewZoomController, previewMaxScale, previewToolbarIconSize;
import 'preview_qr.dart';

/// Titles carry arbitrary file names, so name the bundled fonts explicitly.
const previewTitleStyle = TextStyle(
  fontFamily: 'MBGPreviewNoto',
  fontFamilyFallback: ['Unifont'],
);

class ImagePreview extends StatefulWidget {
  const ImagePreview({
    super.key,
    required this.title,
    required this.bytes,
    required this.onMessage,
    this.zoomController,
    this.onOpenLink,
  });
  final String title;
  final Uint8List bytes;
  final ValueChanged<String> onMessage;
  final PreviewZoomController? zoomController;
  final ValueChanged<Uri>? onOpenLink;

  @override
  State<ImagePreview> createState() => _ImagePreviewState();
}

class _ImagePreviewState extends State<ImagePreview> {
  static const _fullResolutionZoom = 1.5;
  static const _fitResolutionStep = 256;
  final _transform = TransformationController();
  final _viewerKey = GlobalKey();
  int _rotation = 0;
  bool _reported = false;
  Future<Uri?>? _qr;
  double _scale = 1;
  bool _showFullResolution = false;
  _PreviewMemoryImage? _image;

  @override
  void initState() {
    super.initState();
    _transform.addListener(_updateScale);
    widget.zoomController?.addListener(_nativeZoom);
    _scanQr();
  }

  void _scanQr() {
    _qr = widget.onOpenLink == null ? null : previewImageQr(widget.bytes);
  }

  void _nativeZoom() {
    final next = (_scale * widget.zoomController!.factor).clamp(.25, previewMaxScale);
    final ratio = next / _scale;
    final viewport = _viewerKey.currentContext?.size ?? Size.zero;
    final centre = viewport.center(Offset.zero);
    final matrix = _transform.value.clone();
    final translation = matrix.getTranslation();
    matrix.scaleByDouble(ratio, ratio, 1, 1);
    matrix.setTranslationRaw((translation.x - centre.dx) * ratio + centre.dx,
        (translation.y - centre.dy) * ratio + centre.dy, 0);
    _transform.value = matrix;
  }

  void _scroll(PointerSignalEvent event) {
    // Browsers report trackpad two-finger scrolling as a mouse wheel, so
    // trackpadScrollCausesScale alone cannot distinguish it from zoom.
    if (event is! PointerScrollEvent || event.kind == PointerDeviceKind.trackpad) return;
    final viewport = _viewerKey.currentContext?.size ?? Size.zero;
    final matrix = _transform.value.clone();
    final translation = matrix.getTranslation();
    final width = viewport.width * (1 - _scale), height = viewport.height * (1 - _scale);
    matrix.setTranslationRaw(
      (translation.x - event.scrollDelta.dx).clamp(width < 0 ? width : 0, width > 0 ? width : 0),
      (translation.y - event.scrollDelta.dy).clamp(height < 0 ? height : 0, height > 0 ? height : 0), 0);
    _transform.value = matrix;
  }

  @override
  void didUpdateWidget(ImagePreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.bytes != oldWidget.bytes ||
        (widget.onOpenLink == null) != (oldWidget.onOpenLink == null)) {
      _scanQr();
    }
    if (widget.zoomController != oldWidget.zoomController) {
      oldWidget.zoomController?.removeListener(_nativeZoom);
      widget.zoomController?.addListener(_nativeZoom);
    }
  }

  void _updateScale() {
    final scale = _transform.value.getMaxScaleOnAxis();
    if (mounted && (scale - _scale).abs() > .001) {
      setState(() {
        _scale = scale;
        _showFullResolution = _showFullResolution
            ? scale > 1.0
            : scale >= _fullResolutionZoom;
      });
    }
  }

  void _zoom(double factor) {
    final scale = (_scale * factor).clamp(.25, previewMaxScale);
    _transform.value = Matrix4.identity()..scaleByDouble(scale, scale, 1, 1);
  }

  void _report(String value) {
    if (_reported) return;
    _reported = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onMessage(value);
    });
  }

  ImageProvider<MemoryImage> _displayImage(BoxConstraints bounds) {
    int? fitExtent;
    if (!_showFullResolution &&
        bounds.hasBoundedWidth &&
        bounds.hasBoundedHeight) {
      final pixelScale = math.max(1.0, MediaQuery.devicePixelRatioOf(context));
      final needed =
          bounds.biggest.longestSide * pixelScale * _fullResolutionZoom;
      final previous = _image;
      final previousExtent = previous?.fitExtent;
      if (previous?.bytes == widget.bytes &&
          previousExtent != null &&
          previousExtent >= needed &&
          previousExtent <= 2 * needed) {
        return previous!;
      }
      // Use the same decode key after rotation and across small resizes.
      fitExtent =
          math.max(1, (needed / _fitResolutionStep).ceil()) * _fitResolutionStep;
    }
    final next = _PreviewMemoryImage(widget.bytes, fitExtent);
    if (_image != next) {
      _evictPreviewImage();
      _image = next;
    }
    return _image!;
  }

  void _evictPreviewImage() {
    if (_image case final image?) {
      PaintingBinding.instance.imageCache.evict(image, includeLive: false);
    }
  }

  @override
  void dispose() {
    _evictPreviewImage();
    widget.zoomController?.removeListener(_nativeZoom);
    _transform.removeListener(_updateScale);
    _transform.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < 600;
    void action(String value) {
      switch (value) {
        case 'fit':
          _transform.value = Matrix4.identity();
        case 'rotate':
          setState(() => _rotation = (_rotation + 1) % 4);
      }
    }

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            widget.onMessage('mbg-preview-close'),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          appBar: AppBar(
            flexibleSpace: gakujoAppBarBackdrop,
            title: Text(
              widget.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: previewTitleStyle,
            ),
            actions: [
              if (_qr case final link?)
                PreviewQrButton(link: link, onOpen: widget.onOpenLink!),
              GakujoIconButton(
                tooltip: '縮小',
                onPressed: () => _zoom(1 / 1.2),
                icon: const Icon(
                  LucideIcons.zoomOut,
                  size: previewToolbarIconSize,
                ),
              ),
              Text('${(_scale * 100).round()}%'),
              GakujoIconButton(
                tooltip: '拡大',
                onPressed: () => _zoom(1.2),
                icon: const Icon(
                  LucideIcons.zoomIn,
                  size: previewToolbarIconSize,
                ),
              ),
              if (!narrow) ...[
                GakujoIconButton(
                  tooltip: '全体を表示',
                  onPressed: () => action('fit'),
                  icon: const Icon(
                    LucideIcons.scan,
                    size: previewToolbarIconSize,
                  ),
                ),
                GakujoIconButton(
                  tooltip: '右に回転',
                  onPressed: () => action('rotate'),
                  icon: const Icon(
                    LucideIcons.rotateCw,
                    size: previewToolbarIconSize,
                  ),
                ),
              ] else
                GakujoPopupMenuButton<String>(
                  icon: const Icon(
                    LucideIcons.ellipsisVertical,
                    size: previewToolbarIconSize,
                  ),
                  tooltip: 'その他',
                  onSelected: action,
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: 'fit',
                      child: PreviewMenuLabel(LucideIcons.scan, '全体を表示'),
                    ),
                    PopupMenuItem(
                      value: 'rotate',
                      child: PreviewMenuLabel(LucideIcons.rotateCw, '右に回転'),
                    ),
                  ],
                ),
              GakujoIconButton(
                tooltip: '閉じる',
                onPressed: () => widget.onMessage('mbg-preview-close'),
                icon: const Icon(LucideIcons.x, size: previewToolbarIconSize),
              ),
            ],
          ),
          body: Listener(
            onPointerSignal: _scroll,
            child: InteractiveViewer(
              key: _viewerKey,
              transformationController: _transform,
              minScale: .25,
              maxScale: previewMaxScale,
              trackpadScrollCausesScale: false,
              // PointerScaleEvent and pan/zoom pinches still use their real scale.
              scaleFactor: double.infinity,
              child: Center(
                child: RotatedBox(
                  quarterTurns: _rotation,
                  child: LayoutBuilder(
                    builder: (context, bounds) => Image(
                      image: _displayImage(bounds),
                      fit: BoxFit.contain,
                      gaplessPlayback: true,
                      frameBuilder: (context, child, frame, synchronous) {
                        if (frame != null || synchronous) {
                          _report('mbg-preview-loaded');
                        }
                        return child;
                      },
                      errorBuilder: (context, error, stack) {
                        _report('mbg-preview-failed');
                        return const Center(
                          child: Text('画像を開けません', style: previewTitleStyle),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}


class _PreviewMemoryImage extends MemoryImage {
  const _PreviewMemoryImage(super.bytes, this.fitExtent);

  final int? fitExtent;

  @override
  ImageStreamCompleter loadImage(MemoryImage key, ImageDecoderCallback decode) {
    final extent = fitExtent;
    if (extent == null) return super.loadImage(key, decode);
    return super.loadImage(key, (buffer, {getTargetSize}) {
      return decode(buffer, getTargetSize: (width, height) {
        final factor = math.min(1.0, extent / math.max(width, height));
        return ui.TargetImageSize(
          width: math.max(1, (width * factor).round()),
          height: math.max(1, (height * factor).round()),
        );
      });
    });
  }

  @override
  bool operator ==(Object other) =>
      other is _PreviewMemoryImage &&
      super == other &&
      fitExtent == other.fitExtent;

  @override
  int get hashCode => Object.hash(super.hashCode, fitExtent);
}
