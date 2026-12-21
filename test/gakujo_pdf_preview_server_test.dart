import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show consolidateHttpClientResponseBytes;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/gakujo_edited_attachment.dart';
import 'package:morebettergakujo_flutter/src/gakujo_pdf_preview_server.dart';
import 'package:morebettergakujo_flutter/src/gakujo_preview_share.dart';
import 'package:path/path.dart' as path;

class _ViewerBundle extends CachingAssetBundle {
  int loads = 0;
  bool failNextLoad = false;

  @override
  Future<ByteData> load(String key) async {
    loads++;
    if (failNextLoad) {
      failNextLoad = false;
      throw StateError('Temporary read failure');
    }
    if (key != 'assets/preview/index.html') {
      throw StateError('Unexpected asset');
    }
    return ByteData.sublistView(
      Uint8List.fromList(
        utf8.encode(
          '<html><head><base href="/"></head><body>'
          '<script src="popup_relay.js"></script>'
          '<script type="module" src="preview.js"></script></body></html>',
        ),
      ),
    );
  }
}

class _FileBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async =>
      ByteData.sublistView(await File(key).readAsBytes());
}

class _FontBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async {
    if (key != 'tools/pdf_preview/assets/NotoSansCJK-Regular.ttc') {
      throw StateError('Unexpected asset');
    }
    return ByteData.sublistView(Uint8List.fromList([9, 1, 2, 3, 9]), 1, 4);
  }
}

class _PackagedFile extends Fake implements File {
  _PackagedFile(this.file, {this.resolvedPath, this.handle});

  final File file;
  final String? resolvedPath;
  final RandomAccessFile? handle;

  @override
  String get path => file.path;

  @override
  Future<FileStat> stat() => file.stat();

  @override
  Future<String> resolveSymbolicLinks() async =>
      resolvedPath ?? await file.resolveSymbolicLinks();

  @override
  Future<RandomAccessFile> open({FileMode mode = FileMode.read}) async =>
      handle ?? await file.open(mode: mode);
}

class _TruncatedAsset extends Fake implements RandomAccessFile {
  final allowEof = Completer<void>();
  final closed = Completer<void>();
  var reads = 0;

  @override
  Future<int> length() async => 65536;

  @override
  Future<Uint8List> read(int count) async {
    if (reads++ == 0) return Uint8List(32768);
    await allowEof.future;
    return Uint8List(0);
  }

  @override
  Future<RandomAccessFile> close() async {
    closed.complete();
    return this;
  }
}

void main() {
  test('Linux viewer uses only the private origin and HTTP is read-only', () async {
    final server = GakujoPdfPreviewServer(bundle: _ViewerBundle(), linuxScheme: true);
    final client = HttpClient()..findProxy = (_) => 'DIRECT';
    addTearDown(() async {
      client.close(force: true);
      await server.close();
    });
    final local = await server.start();
    final viewer = server.viewerUrl(local);
    expect(viewer.scheme, 'mbg-preview');
    expect(server.isViewerUrl(viewer.toString()), isTrue);
    expect(server.isViewerUrl(local.toString()), isFalse);
    expect(server.isViewerUrl('$viewer?x'), isFalse);
    final response = await (await client.getUrl(local)).close();
    final csp = response.headers.value('content-security-policy')!;
    expect(csp, contains('mbg-preview://127.0.0.1:${local.port}'));
    expect(csp, isNot(contains('http:')));
    await response.drain<void>();
    final request = await client.postUrl(local.resolve('clipboard'));
    request.headers.set('origin', 'null');
    request.headers.contentType = ContentType.text;
    request.write('ignore');
    expect((await request.close()).statusCode, HttpStatus.notFound);
  });

  test('share stages only the requested file and never serves it back', () async {
    final temp = await Directory.systemTemp.createTemp('preview-share-');
    final shown = <String>[];
    final picker = Completer<void>();
    final opened = Completer<void>();
    final share = GakujoPreviewShare(
      cacheDirectory: () async => temp,
      present: (params) async {
        final file = params.files!.single;
        expect(file.mimeType, 'application/pdf');
        expect(file.name, '講義 #1.pdf');
        expect(await file.readAsBytes(), [37, 80, 68, 70, 0, 255]);
        shown.add(file.path);
        opened.complete();
        await picker.future;
      },
    );
    final server = GakujoPdfPreviewServer(bundle: _ViewerBundle(), share: share);
    final client = HttpClient()..findProxy = (_) => 'DIRECT';
    addTearDown(() async {
      if (!picker.isCompleted) picker.complete();
      client.close(force: true);
      await server.close();
      await temp.delete(recursive: true);
    });
    final base = await server.start();
    Future<int> send(String name, {String method = 'POST', String origin = 'null'}) async {
      final uri = base.resolve('share-file/${Uri.encodeComponent(name)}');
      final request = await client.openUrl(method, uri);
      if (method == 'POST') {
        request.headers.contentType = ContentType.text;
        request.headers.set('Origin', origin);
        request.contentLength = 6;
        request.add([37, 80, 68, 70, 0, 255]);
      }
      final response = await request.close();
      await response.drain<void>();
      return response.statusCode;
    }
    const name = '講義 #1.pdf';
    expect(await send(name, origin: 'https://example.org'), 403);
    for (final unsafe in ['../other.pdf', r'..\other.pdf', 'aux.pdf', 'x.exe', 'x:1.pdf']) {
      expect(await send(unsafe), 400, reason: unsafe);
    }
    expect(shown, isEmpty);
    final result = send(name);
    await opened.future.timeout(const Duration(seconds: 5));
    expect(await send(name, origin: base.origin), 409);
    picker.complete();
    expect(await result, 204);
    expect(await send(name, method: 'GET'), 404);
    final file = File(shown.single);
    await share.prune();
    expect(await file.exists(), isTrue);
    expect(path.isWithin(temp.path, file.path), isTrue);
    await share.prune(now: DateTime.now().add(const Duration(hours: 2)));
    expect(await file.exists(), isFalse);
  });

  test('edited endpoint is write-only and requires a live handler, token and viewer origin', () async {
    final server = GakujoPdfPreviewServer(bundle: _ViewerBundle());
    final payload = Uint8List.fromList([
      ...utf8.encode('講義1.docx\n'),
      80,
      75,
      0,
      255,
    ]);
    final client = HttpClient()..findProxy = (_) => 'DIRECT';
    addTearDown(() async {
      client.close(force: true);
      await server.close();
    });
    final base = await server.start();
    var endpoint = base.resolve('edited');
    Future<int> send({
      String method = 'POST',
      String origin = 'null',
      Uri? url,
      Uint8List? body,
    }) async {
      final request = await client.openUrl(method, url ?? endpoint);
      if (method == 'POST') {
        final data = body ?? payload;
        request.headers.contentType = ContentType.text;
        request.headers.set('Origin', origin);
        request.contentLength = data.length;
        request.add(data);
      }
      final response = await request.close();
      await response.drain<void>();
      return response.statusCode;
    }

    expect(await send(), 404);
    final received = <EditedAttachment>[];
    server.keepEdit = (copy) async {
      received.add(copy);
      return true;
    };
    endpoint = base.resolve(server.editEndpoint!);
    expect(await send(url: endpoint.resolve('/invalid/edited')), 404);
    expect(await send(origin: 'https://example.org'), 403);
    expect(await send(body: utf8.encode('a.exe\nx')), 400);
    expect(received, isEmpty);
    expect(await send(), 204);
    expect(received.single.bytes, [80, 75, 0, 255]);
    expect(await send(method: 'GET'), 404);
    server.keepEdit = (_) async => false;
    expect(await send(), 404, reason: 'Old account popup cannot write a new copy');
    endpoint = base.resolve(server.editEndpoint!);
    expect(await send(origin: endpoint.origin), 409);
  });

  test(
    'open-link accepts only absolute HTTP URLs on the protected route',
    () async {
      final opened = <Uri>[];
      final server = GakujoPdfPreviewServer(
        bundle: _ViewerBundle(),
        openExternalLink: (url) async {
          opened.add(url);
          return true;
        },
      );
      final client = HttpClient()..findProxy = (_) => 'DIRECT';
      addTearDown(() async {
        client.close(force: true);
        await server.close();
      });
      final endpoint = (await server.start()).resolve('open-link');
      Future<int> post(Uri target, String value) async {
        final request = await client.postUrl(target);
        request.headers.contentType = ContentType.text;
        request.headers.set('Origin', 'null');
        request.write(value);
        final response = await request.close();
        await response.drain<void>();
        return response.statusCode;
      }

      const valid = 'https://example.com/path?a=1&b=2';
      expect(await post(endpoint.resolve('/invalid/open-link'), valid), 404);
      for (final invalid in [
        '/relative',
        'https://@example.com',
        'https://user@example.com',
        'javascript:alert(1)',
        'data:text/plain,abc',
        'file:///test',
      ]) {
        expect(await post(endpoint, invalid), 400, reason: invalid);
      }
      expect(await post(endpoint, valid), 204);
      expect(opened, [Uri.parse(valid)]);
    },
  );

  test('retries a failed bind and shares pending and successful starts', () async {
    final server = GakujoPdfPreviewServer(bundle: _ViewerBundle());
    final client = HttpClient()..findProxy = (_) => 'DIRECT';
    addTearDown(() async {
      client.close(force: true);
      await server.close();
    });
    const error = SocketException('Preview bind failed');
    final stackTrace = StackTrace.fromString('preview bind failure stack');
    final failed = IOOverrides.runZoned(
      server.start,
      serverSocketBind: (address, port,
          {int backlog = 0, bool v6Only = false, bool shared = false}) {
        return Future<ServerSocket>.error(error, stackTrace);
      },
    );
    expect(server.start(), same(failed));
    await failed.then<void>(
      (_) => fail('The first bind should fail'),
      onError: (Object caught, StackTrace caughtStack) {
        expect(caught, same(error));
        expect(caughtStack.toString(), contains('preview bind failure stack'));
      },
    );

    final retry = server.start();
    expect(server.start(), same(retry));
    final url = await retry;
    expect(server.start(), same(retry));
    expect(server.isViewerUrl(url.toString()), isTrue);
    final response = await (await client.getUrl(url)).close();
    expect(response.statusCode, HttpStatus.ok);
    await response.drain<void>();
  });

  test('a closed viewer never hands out a stale endpoint', () async {
    final server = GakujoPdfPreviewServer(bundle: _ViewerBundle());
    final url = await server.start();
    await server.close();
    expect(server.isViewerUrl(url.toString()), isFalse);
    await expectLater(server.start(), throwsStateError);
  });

  test('entry point retries failed reads and shares subsequent loads', () async {
    final bundle = _ViewerBundle()..failNextLoad = true;
    final server = GakujoPdfPreviewServer(bundle: bundle);
    final client = HttpClient()..findProxy = (_) => 'DIRECT';
    addTearDown(() async {
      client.close(force: true);
      await server.close();
    });
    final url = await server.start();
    final failed = await (await client.getUrl(url)).close();
    expect(failed.statusCode, HttpStatus.internalServerError);
    await failed.drain<void>();
    Future<String> read() async {
      final response = await (await client.getUrl(url)).close();
      expect(response.statusCode, HttpStatus.ok);
      return utf8.decoder.bind(response).join();
    }
    final responses = await Future.wait([read(), read(), read()]);
    expect(responses.toSet(), hasLength(1));
    expect(responses.first, contains('popup_relay.js'));
    expect(responses.first, contains(url.pathSegments.first));
    expect(bundle.loads, 2);
  });

  test('only the capability URL can read bundled resources', () async {
    final server = GakujoPdfPreviewServer(bundle: _ViewerBundle());
    final client = HttpClient()..findProxy = (_) => 'DIRECT';
    addTearDown(() async {
      client.close(force: true);
      await server.close();
    });
    final url = await server.start();
    expect(server.isViewerUrl(url.toString()), isTrue);
    expect(server.isViewerUrl('$url?x=1'), isFalse);

    final response = await (await client.getUrl(url)).close();
    final html = await utf8.decoder.bind(response).join();
    expect(response.statusCode, HttpStatus.ok);
    expect(html, contains('<base href="/${url.pathSegments.first}/">'));
    expect(html, contains('<script src="popup_relay.js"></script>'));
    expect(response.headers.value('access-control-allow-origin'), '*');
    expect(response.headers.value('cache-control'), contains('no-store'));
    expect(response.headers.value('x-frame-options'), isNull);
    expect(
      response.headers.value('content-security-policy'),
      contains("default-src 'none'"),
    );

    Future<int> status(String method, Uri target, {String? host}) async {
      final request = await client.openUrl(method, target);
      if (host != null) request.headers.set(HttpHeaders.hostHeader, host);
      final result = await request.close();
      await result.drain<void>();
      return result.statusCode;
    }

    expect(await status('POST', url), HttpStatus.notFound);
    expect(
      await status('GET', url.replace(query: 'extra=1')),
      HttpStatus.notFound,
    );
    expect(
      await status('GET', url.replace(path: '/wrong/index.html')),
      HttpStatus.notFound,
    );
    expect(
      await status(
        'GET',
        url.replace(path: '/${url.pathSegments.first}/document.pdf'),
      ),
      HttpStatus.notFound,
    );
    expect(await status('GET', url, host: 'example.org'), HttpStatus.notFound);
    expect(await status('HEAD', url), HttpStatus.ok);
    final relayUrl = url.replace(
      path: '/${url.pathSegments.first}/popup_relay.js',
    );
    final relayResponse = await (await client.getUrl(relayUrl)).close();
    final relay = await utf8.decoder.bind(relayResponse).join();
    expect(relayResponse.statusCode, HttpStatus.ok);
    expect(relay, contains('if (source === opener) return true;'));
    expect(relay, contains('return source === opener.top;'));
    expect(relay, contains('fromOpener(event.source) && event.data instanceof ArrayBuffer'));
    expect(relay, contains('event.data instanceof ArrayBuffer'));
    expect(relay, contains('event.data.type === "mbg-preview-title"'));
    expect(relay, contains('typeof event.data.name === "string"'));
    expect(relay, contains('type: "mbg-preview-title", name: event.data.name'));
    expect(relay, contains('event.data.type === "mbg-preview-image"'));
    expect(relay, contains('event.data.type === "mbg-preview-text"'));
    expect(relay, contains('event.data.indexOf("mbg-preview-") === 0'));
    final directory = await Directory.systemTemp.createTemp('popup-relay-');
    try {
      final script = File('${directory.path}/relay.js');
      await script.writeAsString(relay);
      final result = await Process.run('node', [
        'test/popup_relay_lifecycle.mts',
        script.path,
      ]);
      expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
    } finally {
      await directory.delete(recursive: true);
    }
  });

  test('the viewer files and fallback fonts can be served', () async {
    final server = GakujoPdfPreviewServer(bundle: _FileBundle());
    final client = HttpClient()..findProxy = (_) => 'DIRECT';
    addTearDown(() async {
      client.close(force: true);
      await server.close();
    });
    final url = await server.start();
    for (final name in [
      'index.html',
      'preview.js',
      'office.js',
      'media.js',
      'cropper.css',
      'embedpdf.js',
      'embedpdf-worker.js',
      'encoder-worker.js',
      'embedpdf.wasm',
      'image.js',
      'photoswipe.css',
      'text.js',
      'formatted.js',
      'formatted.css',
      'assets/assets/NotoSansCJK-Regular.ttc',
      'assets/assets/unifont.otf',
    ]) {
      final target = url.replace(path: '/${url.pathSegments.first}/$name');
      final response = await (await client.getUrl(target)).close();
      expect(response.statusCode, HttpStatus.ok, reason: name);
      expect(response.contentLength, greaterThan(0), reason: name);
      if (name.endsWith('.js')) {
        expect(
          response.headers.contentType?.mimeType,
          'application/javascript',
        );
      }
      if (name.endsWith('.wasm')) {
        expect(response.headers.contentType?.mimeType, 'application/wasm');
      }
      if (name.endsWith('.css')) {
        expect(response.headers.contentType?.mimeType, 'text/css');
      }
      await response.drain<void>();
    }
    for (final name in [
      'flutter_bootstrap.js',
      'main.dart.js',
      'document.pdf',
    ]) {
      final response = await (await client.getUrl(url.resolve(name))).close();
      expect(response.statusCode, HttpStatus.notFound);
      await response.drain<void>();
    }
  });

  test('injected bundle keeps exact GET and HEAD lengths', () async {
    final server = GakujoPdfPreviewServer(bundle: _FontBundle());
    final client = HttpClient()..findProxy = (_) => 'DIRECT';
    addTearDown(() async {
      client.close(force: true);
      await server.close();
    });
    final url = await server.start();
    final font = url.resolve('assets/assets/NotoSansCJK-Regular.ttc');
    for (final method in ['GET', 'HEAD']) {
      final response = await (await client.openUrl(method, font)).close();
      expect(response.statusCode, HttpStatus.ok);
      expect(response.contentLength, 3);
      expect(response.headers.contentType?.mimeType, 'font/collection');
      expect(
        await response.expand((chunk) => chunk).toList(),
        method == 'GET' ? [1, 2, 3] : isEmpty,
      );
      final missing = url.resolve('assets/assets/unifont.otf');
      final error = await (await client.openUrl(method, missing)).close();
      expect(error.statusCode, HttpStatus.internalServerError);
      await error.drain<void>();
    }
  });

  group('packaged preview assets', () {
    const fontRoute = 'assets/assets/NotoSansCJK-Regular.ttc';
    final fontBytes = Uint8List.fromList(
      List<int>.generate(300000, (index) => index % 251),
    );
    late Directory scratch;
    late Directory package;
    late Directory assets;
    late File fontFile;
    late HttpClient client;

    setUp(() async {
      scratch = await Directory.systemTemp.createTemp('preview-package-');
      addTearDown(() => scratch.delete(recursive: true));
      package = Directory(path.join(scratch.path, 'package'));
      assets = Directory(path.join(package.path, 'data', 'flutter_assets'));
      fontFile = File(
        path.join(
          assets.path,
          'tools',
          'pdf_preview',
          'assets',
          'NotoSansCJK-Regular.ttc',
        ),
      );
      await fontFile.parent.create(recursive: true);
      await fontFile.writeAsBytes(fontBytes);
      client = HttpClient()..findProxy = (_) => 'DIRECT';
      addTearDown(() => client.close(force: true));
    });

    GakujoPdfPreviewServer createServer(Directory directory) {
      final server = GakujoPdfPreviewServer.withPackagedAssetsForTesting(
        packageDirectory: directory,
        bundle: _FontBundle(),
      );
      addTearDown(server.close);
      return server;
    }

    test('serves exact GET and HEAD through a linked package path', () async {
      final alias = Directory(path.join(scratch.path, 'alias'));
      final server = createServer(alias);
      final url = await IOOverrides.runZoned(
        server.start,
        createDirectory: (name) => switch (name) {
          _ when name == alias.path => package,
          _ when name == path.join(alias.path, 'data', 'flutter_assets') =>
            assets,
          _ => Zone.root.run(() => Directory(name)),
        },
      );
      for (final method in ['GET', 'HEAD']) {
        final request = await client.openUrl(method, url.resolve(fontRoute));
        final response = await request.close();
        expect(response.statusCode, HttpStatus.ok);
        expect(response.contentLength, fontBytes.length);
        expect(response.headers.contentType?.mimeType, 'font/collection');
        expect(
          await consolidateHttpClientResponseBytes(response),
          method == 'GET' ? orderedEquals(fontBytes) : isEmpty,
        );
      }
      final attachment = File(
        path.join(assets.path, 'assets', 'preview', 'document.pdf'),
      );
      await attachment.parent.create(recursive: true);
      await attachment.writeAsString('synthetic forbidden attachment');
      final font = url.resolve(fontRoute);
      for (final (method, target, host) in [
        ('GET', url.resolve('document.pdf'), null),
        ('GET', url.resolve('assets/assets/%2e%2e%2fdocument.pdf'), null),
        ('GET', font.replace(path: '/wrong/$fontRoute'), null),
        ('GET', font.replace(query: 'extra=1'), null),
        ('GET', font, 'example.org'),
        ('POST', font, null),
      ]) {
        final request = await client.openUrl(method, target);
        if (host != null) request.headers.set(HttpHeaders.hostHeader, host);
        final response = await request.close();
        expect(
          response.statusCode,
          HttpStatus.notFound,
          reason: '$method $target',
        );
        await response.drain<void>();
      }
    });

    test(
      'falls back when the root or asset resolves outside the package',
      () async {
        final resolvedFont = await fontFile.resolveSymbolicLinks();
        final outside = Directory(path.join(scratch.path, 'outside'));
        final outsideFile = File(
          path.join(
            outside.path,
            path.relative(fontFile.path, from: assets.path),
          ),
        );
        await outsideFile.parent.create(recursive: true);
        await outsideFile.writeAsBytes([7, 8]);
        for (final redirectRoot in [true, false]) {
          final server = createServer(package);
          final url = await IOOverrides.runZoned(
            server.start,
            createDirectory: (name) => redirectRoot && name == assets.path
                ? outside
                : Zone.root.run(() => Directory(name)),
            createFile: (name) {
              final file = Zone.root.run(() => File(name));
              return !redirectRoot && path.equals(name, resolvedFont)
                  ? _PackagedFile(file, resolvedPath: outsideFile.path)
                  : file;
            },
          );
          final response = await (await client.getUrl(url.resolve(fontRoute)))
              .close();
          expect(response.statusCode, HttpStatus.ok);
          expect(response.contentLength, 3);
          expect(await consolidateHttpClientResponseBytes(response), [1, 2, 3]);
        }
      },
    );

    test('closes a packaged file when it ends before Content-Length', () async {
      final resolvedFont = await fontFile.resolveSymbolicLinks();
      final shortFile = _TruncatedAsset();
      final server = createServer(package);
      final url = await IOOverrides.runZoned(
        server.start,
        createFile: (name) {
          final file = Zone.root.run(() => File(name));
          return path.equals(name, resolvedFont)
              ? _PackagedFile(file, handle: shortFile)
              : file;
        },
      );
      const timeout = Duration(seconds: 5);
      try {
        final response = await (await client.getUrl(url.resolve(fontRoute)))
            .close()
            .timeout(timeout);
        expect(response.statusCode, HttpStatus.ok);
        expect(response.contentLength, 65536);
        final failure = expectLater(
          response.drain<void>().timeout(timeout),
          throwsA(isA<HttpException>()),
        );
        shortFile.allowEof.complete();
        await failure;
        await shortFile.closed.future.timeout(timeout);
      } finally {
        if (!shortFile.allowEof.isCompleted) shortFile.allowEof.complete();
      }
    });
  });
}
