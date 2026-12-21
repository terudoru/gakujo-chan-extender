import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';
import 'package:path/path.dart' as path;
import 'package:url_launcher/url_launcher.dart';

import 'generated/popup_relay.g.dart';
import 'gakujo_edited_attachment.dart';
import 'gakujo_external_url.dart';
import 'gakujo_preview_share.dart';

typedef _PackagedAssetLayout = ({String package, String assets});

/// Only static viewer resources can be read. Explicit edits and share requests
/// use a guarded script channel on Linux and capability-protected POSTs elsewhere.
class GakujoPdfPreviewServer {
  Future<bool> Function(EditedAttachment)? _keepEdit;
  String? _editEndpoint;
  String? get editEndpoint => _editEndpoint;
  // A viewer opened before a login change must never write into the next
  // account, even if its popup outlives the parent page.
  set keepEdit(Future<bool> Function(EditedAttachment)? handler) {
    _keepEdit = handler;
    _editEndpoint = handler == null ? null : 'edited-${_newToken()}';
  }
  bool _receivingEdit = false;
  GakujoPdfPreviewServer({
    bool linuxScheme = false,
    AssetBundle? bundle,
    GakujoPreviewShare? share,
    Future<void> Function(String)? writeClipboard,
    Future<bool> Function(Uri)? openExternalLink,
  }) : this._(
         bundle ?? rootBundle,
         bundle == null ? _desktopAssetLayout() : null,
         linuxScheme: linuxScheme,
         share: share,
         writeClipboard: writeClipboard,
         openExternalLink: openExternalLink,
       );

  @visibleForTesting
  GakujoPdfPreviewServer.withPackagedAssetsForTesting({
    required Directory packageDirectory,
    required AssetBundle bundle,
  }) : this._(
         bundle,
         _dataAssetLayout(packageDirectory.absolute.path),
       );

  GakujoPdfPreviewServer._(
    this._bundle,
    this._packagedLayout, {
    this.linuxScheme = false,
    GakujoPreviewShare? share,
    Future<void> Function(String)? writeClipboard,
    Future<bool> Function(Uri)? openExternalLink,
  }) : _share = share ?? GakujoPreviewShare(),
       _writeClipboard =
           writeClipboard ??
           ((text) => Clipboard.setData(ClipboardData(text: text))),
       _openExternalLink =
           openExternalLink ??
           ((url) => launchUrl(url, mode: LaunchMode.externalApplication));

  final AssetBundle _bundle;
  final bool linuxScheme;
  Uri viewerUrl(Uri local) => linuxScheme ? local.replace(scheme: 'mbg-preview') : local;
  final GakujoPreviewShare _share;
  final _PackagedAssetLayout? _packagedLayout;
  final Future<void> Function(String) _writeClipboard;
  final Future<bool> Function(Uri) _openExternalLink;
  HttpServer? _server;
  Future<Uri>? _starting;
  Future<List<int>>? _entryPoint;
  bool _closed = false;
  late final String _token = _newToken();

  static String _newToken() {
    final random = Random.secure();
    return base64Url
        .encode(List<int>.generate(32, (_) => random.nextInt(256)))
        .replaceAll('=', '');
  }

  // This allowlist intentionally cannot name files outside the viewer bundle.
  static const _resources = <String>{
    'index.html',
    'image.js',
    'cropper.css',
    'office.js',
    'media.js',
    'text.js',
    'formatted.js',
    'formatted.css',
    'photoswipe.css',
    'preview.js',
    'embedpdf.js',
    'embedpdf-worker.js',
    'encoder-worker.js',
    'embedpdf.wasm',
    'popup_relay.js',
    'assets/assets/NotoSansCJK-Regular.ttc',
    'assets/assets/unifont.otf',
  };

  Future<Uri> start() {
    final pending = _starting;
    if (pending != null) return pending;
    late final Future<Uri> starting;
    starting = _start().onError((Object error, StackTrace stackTrace) {
      if (identical(_starting, starting)) _starting = null;
      Error.throwWithStackTrace(error, stackTrace);
    });
    return _starting = starting;
  }

  Future<Uri> _start() async {
    if (_closed) throw StateError('PDF preview server is closed');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    if (_closed) {
      await server.close(force: true);
      throw StateError('PDF preview server is closed');
    }
    // Dart's default SAMEORIGIN header would block this intentionally
    // sandboxed, cross-origin iframe. The random capability still gates every
    // static resource, and the server never serves document data.
    server.defaultResponseHeaders.removeAll('x-frame-options');
    _server = server;
    unawaited(_share.prune());
    server.listen((request) => unawaited(_serve(request)), onError: (_) {});
    return Uri.parse('http://127.0.0.1:${server.port}/$_token/index.html');
  }

  bool isViewerUrl(String url) {
    final server = _server;
    if (server == null) return false;
    return url == viewerUrl(Uri.parse('http://127.0.0.1:${server.port}/$_token/index.html')).toString();
  }

  Future<void> close() async {
    _closed = true;
    _starting = null;
    _entryPoint = null;
    final server = _server;
    _server = null;
    if (server != null) await server.close(force: true);
  }

  Future<List<int>> _loadEntryPoint() async {
    final bytes = await _bundle.load('assets/preview/index.html');
    final html = utf8.decode(
      bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
    );
    const base = '<base href="/">';
    if (!html.contains(base) || !html.contains('src="preview.js"')) {
      throw StateError('Invalid viewer entry point');
    }
    return utf8.encode(html.replaceFirst(base, '<base href="/$_token/">'));
  }

  Future<void> _serve(HttpRequest request) async {
    final response = request.response;
    // A disconnected client can fail both addStream and the response sink.
    response.done.ignore();
    RandomAccessFile? packagedFile;
    var bodyStarted = false;
    try {
      final server = _server;
      final segments = request.uri.pathSegments;
      final name = segments.skip(1).join('/');
      if (server == null ||
          request.headers.value(HttpHeaders.hostHeader) !=
              '127.0.0.1:${server.port}' ||
          request.uri.hasQuery ||
          segments.isEmpty ||
          segments.first != _token) {
        response.statusCode = HttpStatus.notFound;
        return;
      }
      if ((name == 'clipboard' || name == 'open-link' ||
              (segments.length == 3 && segments[1] == 'share-file') ||
              name == _editEndpoint) &&
          request.method == 'POST' && !linuxScheme) {
        await _handleViewerAction(request, name);
        return;
      }
      if ((request.method != 'GET' && request.method != 'HEAD') ||
          !_resources.contains(name)) {
        response.statusCode = HttpStatus.notFound;
        return;
      }
      List<int>? data;
      if (name == 'popup_relay.js') {
        data = utf8.encode(_popupRelay);
      } else if (name == 'index.html') {
        // Only this server's rewritten HTML is shared, never document bytes.
        _entryPoint ??= _loadEntryPoint().onError((Object error, StackTrace stack) {
          _entryPoint = null;
          Error.throwWithStackTrace(error, stack);
        });
        data = await _entryPoint;
      } else {
        final asset = name.startsWith('assets/assets/')
            ? 'tools/pdf_preview/${name.substring('assets/'.length)}'
            : 'assets/preview/$name';
        packagedFile = await _openPackagedAsset(asset);
        if (packagedFile == null) {
          final bytes = await _bundle.load(asset);
          data = bytes.buffer.asUint8List(
            bytes.offsetInBytes,
            bytes.lengthInBytes,
          );
        }
      }
      final length = data?.length ?? await packagedFile!.length();
      final origin = viewerUrl(Uri.parse('http://127.0.0.1:${server.port}')).toString();
      response.headers
        ..set(HttpHeaders.contentTypeHeader, _contentType(name))
        ..set(HttpHeaders.cacheControlHeader, 'no-store')
        ..set('X-Content-Type-Options', 'nosniff')
        ..set('Access-Control-Allow-Origin', '*')
        ..set(
          'Content-Security-Policy',
          "default-src 'none'; script-src 'wasm-unsafe-eval' blob: $origin; "
              "style-src 'unsafe-inline' $origin; img-src blob: data: $origin; "
              "font-src blob: data: $origin; connect-src blob: $origin; "
              "worker-src blob:; media-src blob:; frame-src $origin; form-action 'none'; base-uri $origin",
        );
      response.contentLength = length;
      if (request.method == 'GET') {
        bodyStarted = true;
        if (packagedFile != null) {
          await response.addStream(_readAsset(packagedFile, length));
        } else {
          response.add(data!);
        }
      }
    } catch (_) {
      if (!bodyStarted && !_closed) {
        response.statusCode = HttpStatus.internalServerError;
      }
    } finally {
      if (packagedFile != null) {
        try {
          await packagedFile.close();
        } on FileSystemException {
          // The client may have disconnected during an interrupted read.
        }
      }
      try {
        await response.close();
      } catch (_) {
        // The viewer may be closed while an asset is still being delivered.
      }
    }
  }

  static _PackagedAssetLayout _dataAssetLayout(String package) => (
    package: package,
    assets: path.join(package, 'data', 'flutter_assets'),
  );

  static _PackagedAssetLayout? _desktopAssetLayout() {
    final runner = path.dirname(Platform.resolvedExecutable);
    final contents = path.dirname(runner);
    return switch (Platform.operatingSystem) {
      'windows' || 'linux' => _dataAssetLayout(runner),
      'macos' when path.basename(runner) == 'MacOS' => (
        package: contents,
        assets: path.join(
          contents,
          'Frameworks',
          'App.framework',
          'Resources',
          'flutter_assets',
        ),
      ),
      _ => null,
    };
  }

  Future<RandomAccessFile?> _openPackagedAsset(String asset) async {
    final layout = _packagedLayout;
    if (layout == null) return null;
    try {
      final package = await Directory(layout.package).resolveSymbolicLinks();
      final root = await Directory(layout.assets).resolveSymbolicLinks();
      if (!path.isWithin(package, root)) return null;
      final file = File(path.joinAll([root, ...asset.split('/')]));
      // Resolve framework links in the root but reject links within it.
      if ((await file.stat()).type != FileSystemEntityType.file ||
          !path.equals(file.path, await file.resolveSymbolicLinks())) {
        return null;
      }
      return await file.open();
    } on FileSystemException {
      return null;
    }
  }

  static Stream<List<int>> _readAsset(RandomAccessFile file, int length) async* {
    var remaining = length;
    while (remaining > 0) {
      final chunk = await file.read(min(remaining, 256 * 1024));
      if (chunk.isEmpty) {
        throw const FileSystemException('Packaged preview asset ended early');
      }
      remaining -= chunk.length;
      yield chunk;
    }
  }

  Future<void> _handleViewerAction(HttpRequest request, String action) async {
    final response = request.response;
    response.headers
      ..set('Access-Control-Allow-Origin', '*')
      ..set(HttpHeaders.cacheControlHeader, 'no-store')
      ..set('X-Content-Type-Options', 'nosniff');
    // A sandboxed iframe has an opaque origin; Apple popups use our origin.
    final origin = request.headers.value('origin');
    final viewerOrigin = 'http://127.0.0.1:${_server!.port}';
    final sharing = action.startsWith('share-file/');
    // Native media controls live on the portal page, outside the iframe.
    final portalShare = sharing && origin == 'https://gakujo.iess.niigata-u.ac.jp';
    if ((origin != 'null' && origin != viewerOrigin && !portalShare) ||
        request.headers.contentType?.mimeType != 'text/plain') {
      response.statusCode = HttpStatus.forbidden;
      return;
    }
    response.statusCode = await _performAction(
      sharing ? 'share-file' : action, request.uri.pathSegments.last,
      request, request.contentLength, () => !_closed,
    );
  }

  Future<bool> linuxAction(String action, String name, Stream<List<int>> input,
      int length, bool Function() active) async {
    if (!linuxScheme || _closed || !active() || length < 1 ||
        length > EditedAttachment.maxBytes ||
        (action != 'clipboard' && action != 'open-link' &&
         action != 'share-file' && action != _editEndpoint)) {
      return false;
    }
    return await _performAction(action, name, input, length,
        () => !_closed && active()) == HttpStatus.noContent;
  }

  Future<int> _performAction(String action, String name, Stream<List<int>> input,
      int length, bool Function() active) async {
    if (action == 'share-file') {
      return _share.receiveStream(input, length, name, active);
    }
    if (action == _editEndpoint) {
      if (_receivingEdit) {
        return HttpStatus.conflict;
      }
      _receivingEdit = true;
      try {
        final handler = _keepEdit;
        const limit = EditedAttachment.maxBytes + 1025;
        if (length < 1 || length > limit) {
          return HttpStatus.requestEntityTooLarge;
        }
        final bytes = BytesBuilder(copy: false);
        if (linuxScheme) {
          if (EditedAttachment.mimeForName(name) == null) return HttpStatus.badRequest;
          bytes.add(utf8.encode('$name\n'));
        }
        await for (final chunk in input.timeout(Duration(seconds: linuxScheme ? 15 : 10))) {
          if (bytes.length + chunk.length > limit) {
            return HttpStatus.requestEntityTooLarge;
          }
          bytes.add(chunk);
        }
        final copy = EditedAttachment.parse(bytes.takeBytes());
        if (copy == null || !active() || handler == null ||
            action != _editEndpoint || !identical(handler, _keepEdit)) {
          return HttpStatus.badRequest;
        }
        return await handler(copy)
            ? HttpStatus.noContent
            : HttpStatus.conflict;
      } finally {
        _receivingEdit = false;
      }
    }
    final maxBytes = action == 'clipboard' ? 16 * 1024 * 1024 : 8192;
    if (length > maxBytes) {
      return HttpStatus.requestEntityTooLarge;
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in input.timeout(Duration(seconds: linuxScheme ? 15 : 10))) {
      if (bytes.length + chunk.length > maxBytes) {
        return HttpStatus.requestEntityTooLarge;
      }
      bytes.add(chunk);
    }
    final text = utf8.decode(bytes.takeBytes());
    if (text.isEmpty || text.length > 4000000 || !active()) {
      return HttpStatus.badRequest;
    }
    if (action == 'clipboard') {
      await _writeClipboard(text);
    } else {
      final url = parseExternalHttpUrl(text);
      if (url == null) {
        return HttpStatus.badRequest;
      }
      if (!await _openExternalLink(url)) {
        return HttpStatus.serviceUnavailable;
      }
    }
    return HttpStatus.noContent;
  }

  // The isolated viewer expects its PDF from its parent frame. A macOS
  // top-level popup relays only messages from its opener into itself; no PDF
  // bytes are served over HTTP or written to disk.
  static const _popupRelay = gakujoPopupRelayJs;

  static String _contentType(String name) {
    if (name.endsWith('.html')) return 'text/html; charset=utf-8';
    if (name.endsWith('.js')) return 'application/javascript; charset=utf-8';
    if (name.endsWith('.css')) return 'text/css; charset=utf-8';
    if (name.endsWith('.wasm')) return 'application/wasm';
    if (name.endsWith('.otf')) return 'font/otf';
    if (name.endsWith('.ttc')) return 'font/collection';
    return 'application/octet-stream';
  }
}
