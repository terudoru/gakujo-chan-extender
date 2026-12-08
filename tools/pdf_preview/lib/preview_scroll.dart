import 'dart:ui' show Offset;

import 'package:flutter/scheduler.dart' show TickerProvider;
import 'package:pdfrx/pdfrx.dart';

class PreviewScrollInteractionProvider
    extends PdfViewerScrollInteractionDelegateProvider {
  const PreviewScrollInteractionProvider();

  @override
  PdfViewerScrollInteractionDelegate create() => _PreviewScrollInteraction();

  @override
  bool operator ==(Object other) => other is PreviewScrollInteractionProvider;

  @override
  int get hashCode => runtimeType.hashCode;
}

class _PreviewScrollInteraction implements PdfViewerScrollInteractionDelegate {
  final _pan = const PdfViewerScrollInteractionDelegateProviderPhysics(
    panFriction: 24,
  ).create();
  final _zoom = const PdfViewerScrollInteractionDelegateProviderInstant()
      .create();
  PdfViewerController? _controller;

  @override
  void init(PdfViewerController controller, TickerProvider vsync) {
    _controller = controller;
    _pan.init(controller, vsync);
    _zoom.init(controller, vsync);
  }

  @override
  void pan(Offset delta, PdfViewerLayoutMetrics layoutMetrics) {
    final controller = _controller;
    if (controller == null || !controller.isReady) return;
    // The instant delegate scales its matrix translation by the current zoom.
    _pan.pan(delta * controller.currentZoom, layoutMetrics);
  }

  @override
  void zoom(double scale, Offset focalPoint, PdfViewerLayoutMetrics metrics) {
    stop();
    _zoom.zoom(scale, focalPoint, metrics);
  }

  @override
  void stop() => _pan.stop();

  @override
  void dispose() {
    _controller = null;
    _pan.dispose();
    _zoom.dispose();
  }
}
