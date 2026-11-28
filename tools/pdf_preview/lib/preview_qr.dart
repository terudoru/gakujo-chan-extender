import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:synchronized/synchronized.dart';
import 'package:zxing2/qrcode.dart';

import 'preview_links.dart';

const _scanSize = 1024;

Uri? _decodeQr(int width, int height, Uint8List pixels) {
  if (width < 24 || height < 24) return null;
  // Both RGBA and BGRA place green in byte 1 and alpha in byte 3.
  final luminance = Int8List(width * height);
  for (var i = 0; i < luminance.length; i++) {
    final offset = i * 4;
    final alpha = pixels[offset + 3];
    final light =
        (pixels[offset] + 2 * pixels[offset + 1] + pixels[offset + 2]) ~/ 4;
    luminance[i] = (light * alpha + 255 * (255 - alpha)) ~/ 255;
  }
  final source = RGBLuminanceSource.crop(
    luminance,
    width,
    height,
    0,
    0,
    width,
    height,
  );
  try {
    final result = QRCodeReader().decode(BinaryBitmap(HybridBinarizer(source)));
    return previewHttpUrl(result.text);
  } on ReaderException {
    return null;
  }
}

Future<Uri?> previewImageQr(Uint8List bytes) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  final codec = await ui.instantiateImageCodecWithSize(
    buffer,
    getTargetSize: (width, height) {
      final scale = math.min(1.0, _scanSize / math.max(width, height));
      return ui.TargetImageSize(
        width: math.max(1, (width * scale).round()),
        height: math.max(1, (height * scale).round()),
      );
    },
  );
  try {
    final frame = await codec.getNextFrame();
    try {
      final data = await frame.image.toByteData(
        format: ui.ImageByteFormat.rawStraightRgba,
      );
      if (data == null) return null;
      return _decodeQr(
        frame.image.width,
        frame.image.height,
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
    } finally {
      frame.image.dispose();
    }
  } finally {
    codec.dispose();
  }
}

class PdfQrLinks {
  final _scans = Expando<Future<Uri?>>();
  final _lock = Lock();

  Future<Uri?> scan(PdfPage page) =>
      _scans[page] ??= _lock.synchronized(() async {
        if (!page.isLoaded || page.width <= 0 || page.height <= 0) return null;
        final scale = _scanSize / math.max(page.width, page.height);
        final width = math.max(1, (page.width * scale).round());
        final height = math.max(1, (page.height * scale).round());
        final image = await page.render(
          width: width,
          height: height,
          fullWidth: width.toDouble(),
          fullHeight: height.toDouble(),
          annotationRenderingMode: PdfAnnotationRenderingMode.none,
        );
        if (image == null) return null;
        try {
          return _decodeQr(image.width, image.height, image.pixels);
        } finally {
          image.dispose();
        }
      });
}

class PreviewQrButton extends StatelessWidget {
  const PreviewQrButton({super.key, required this.link, required this.onOpen});

  final Future<Uri?> link;
  final ValueChanged<Uri> onOpen;

  @override
  Widget build(BuildContext context) => FutureBuilder<Uri?>(
    future: link,
    builder: (context, snapshot) {
      final url = snapshot.data;
      if (url == null) return const SizedBox.shrink();
      return IconButton.filledTonal(
        tooltip: url.toString(),
        onPressed: () => onOpen(url),
        icon: const Icon(LucideIcons.qrCode, size: 18),
      );
    },
  );
}
