import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Rect;

import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'gakujo_edited_attachment.dart';
import 'host_launcher.dart';

/// Stage a single copy for the OS picker. No destination is ever supplied by
/// the viewer. A receiving app can open the file after the picker returns.
class GakujoPreviewShare {
  GakujoPreviewShare({
    this.cacheDirectory = getApplicationCacheDirectory,
    this.present,
  });

  final Future<Directory> Function() cacheDirectory;
  final Future<void> Function(ShareParams)? present;
  static const _lease = Duration(hours: 1);
  bool _busy = false;

  Future<Directory> _root() async =>
      Directory(path.join((await cacheDirectory()).path, 'mbg-preview-share'));

  Future<void> prune({DateTime? now}) async {
    try {
      final root = await _root();
      if (!await root.exists()) return;
      final cutoff = (now ?? DateTime.now()).subtract(_lease);
      await for (final entry in root.list(followLinks: false)) {
        if (entry is Directory &&
            path.basename(entry.path).startsWith('copy-') &&
            (await entry.stat()).modified.isBefore(cutoff)) {
          await _remove(entry);
        }
      }
    } catch (_) {
      // Cache storage is optional until a share is requested.
    }
  }

  Future<void> _remove(Directory directory) async {
    try {
      await directory.delete(recursive: true);
    } on FileSystemException {
      // An open handle can defer cleanup to the next launch.
    }
  }

  Future<int> receive(
    HttpRequest request,
    String name,
    bool Function() active,
  ) => receiveStream(request, request.contentLength, name, active);

  Future<int> receiveStream(
    Stream<List<int>> bytes,
    int length,
    String name,
    bool Function() active,
  ) async {
    final mime = EditedAttachment.mimeForName(name);
    if (mime == null ||
        RegExp(r'[<>?"|*]').hasMatch(name) ||
        RegExp(
          r'^(?:con|prn|aux|nul|com[1-9]|lpt[1-9]) *\.',
          caseSensitive: false,
        ).hasMatch(name) ||
        utf8.encode(name).length > 255) {
      return HttpStatus.badRequest;
    }
    final limit = mime == 'application/pdf'
        ? 512 * 1024 * 1024
        : EditedAttachment.maxBytes;
    if (length < 1 || length > limit) {
      return HttpStatus.requestEntityTooLarge;
    }
    if (_busy) return HttpStatus.conflict;
    _busy = true;
    Directory? staging;
    try {
      final root = await _root();
      await root.create(recursive: true);
      final dir = staging = await root.createTemp('copy-');
      final file = File(path.join(dir.path, name));
      // Stream large PDFs to the cache instead of allocating another document
      // in the Flutter heap or passing a base64 string over a JS channel.
      final sink = file.openWrite();
      try {
        await sink.addStream(bytes.timeout(const Duration(seconds: 15)));
      } finally {
        await sink.close();
      }
      if (await file.length() != length || !active()) {
        return HttpStatus.badRequest;
      }
      final params = ShareParams(
        title: name,
        files: [XFile(file.path, mimeType: mime)],
        // iPad and macOS require a nonempty anchor within the active view.
        sharePositionOrigin: const Rect.fromLTWH(1, 1, 1, 1),
      );
      if (present != null) {
        await present!(params);
      } else if (Platform.isLinux) {
        // share_plus cannot attach files on Linux. Open an unaddressed draft.
        final result = await runHostProgram('xdg-email', [
          '--attach',
          file.path,
        ]);
        if (result.exitCode != 0) return HttpStatus.serviceUnavailable;
      } else {
        final result = await SharePlus.instance.share(params);
        // Android hands out a URI for the plugin's own cache copy.
        if (Platform.isAndroid ||
            result.status == ShareResultStatus.dismissed) {
          return HttpStatus.noContent;
        }
      }
      staging = null;
      Timer(_lease, () => unawaited(_remove(dir)));
      return HttpStatus.noContent;
    } finally {
      _busy = false;
      if (staging != null) await _remove(staging);
    }
  }
}
