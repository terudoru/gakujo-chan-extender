import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:morebettergakujo_flutter/src/app_update_installer.dart';
import 'package:morebettergakujo_flutter/src/app_update_method.dart';
import 'package:morebettergakujo_flutter/src/app_update_service.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

const _apkUrl =
    'https://github.com/terudoru/gakujo-chan-extender/releases/download/'
    'v1.0.0/MoreBetterGakujo-v1.0.0.apk';
final _hash = 'a' * 64;

Map<String, Object?> _asset({
  String name = 'MoreBetterGakujo-v1.0.0.apk',
  Object? url = _apkUrl,
  Object? size = 1000,
  Object? digest,
}) => {
  'name': name,
  'browser_download_url': url,
  'size': size,
  'digest': digest ?? 'sha256:$_hash',
  'state': 'uploaded',
};

void main() {
  group('AppUpdateAsset.tryParse', () {
    test('accepts an https github.com asset with a sha256 digest', () {
      final asset = AppUpdateAsset.tryParse(
        _asset(digest: 'sha256:${'AB' * 32}'),
      );
      expect(asset, isNotNull);
      expect(asset!.sha256, 'ab' * 32);
      expect(asset.size, 1000);
      expect(asset.downloadUrl.host, 'github.com');
    });

    test('rejects what cannot be verified or is not from github.com', () {
      expect(AppUpdateAsset.tryParse(_asset(digest: 'md5:abc')), isNull);
      expect(AppUpdateAsset.tryParse(_asset(digest: 'sha256:abc')), isNull);
      expect(AppUpdateAsset.tryParse(_asset(size: 0)), isNull);
      expect(AppUpdateAsset.tryParse(_asset(size: '10')), isNull);
      expect(AppUpdateAsset.tryParse(_asset(url: null)), isNull);
      expect(
        AppUpdateAsset.tryParse(_asset(url: 'http://github.com/a.apk')),
        isNull,
      );
      expect(
        AppUpdateAsset.tryParse(_asset(url: 'https://evil.example/a.apk')),
        isNull,
      );
      expect(
        AppUpdateAsset.tryParse(
          _asset(url: 'https://github.com.evil.io/a.apk'),
        ),
        isNull,
      );
      final noDigest = _asset()..remove('digest');
      noDigest['digest'] = null;
      expect(AppUpdateAsset.tryParse(noDigest), isNull);
    });
  });

  group('checkLatestRelease verifiable assets', () {
    Future<AppUpdateInfo> check(List<Object?> assets) async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        request.response.write(
          jsonEncode({'tag_name': 'v2.0.0', 'assets': assets}),
        );
        await request.response.close();
      });
      final client = _LocalClient(server.port);
      try {
        return await AppUpdateService(httpClientFactory: () => client)
            .checkLatestRelease(currentVersion: '1.0.0');
      } finally {
        client.close(force: true);
        await server.close(force: true);
      }
    }

    test(
      'keeps each verifiable asset and matches suffixes case-insensitively',
      () async {
        final info = await check([
          _asset(name: 'MoreBetterGakujo-v2.0.0.dmg'),
          _asset(name: 'MoreBetterGakujo-v2.0.0.apk'),
        ]);
        expect(
          info.assetForSuffix('.APK')?.name,
          'MoreBetterGakujo-v2.0.0.apk',
        );
        expect(
          info.assetForSuffix('.dmg')?.name,
          'MoreBetterGakujo-v2.0.0.dmg',
        );
        expect(info.assets, hasLength(2));
        expect(info.assetForSuffix('.ipa'), isNull);
      },
    );

    test('has no in-app update when the apk lacks a digest', () async {
      final asset = _asset()..['digest'] = null;
      final info = await check([asset]);
      expect(info.assetForSuffix('.apk'), isNull);
      expect(info.assetNames, ['MoreBetterGakujo-v1.0.0.apk']);
    });
  });

  group('AppUpdateDownloader', () {
    late Directory cache;
    late HttpServer server;
    late List<int> body;
    var respond = (HttpRequest request) async {};

    setUp(() async {
      cache = await Directory.systemTemp.createTemp('app_update_test');
      body = List<int>.generate(5000, (i) => i % 251);
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      respond = (request) async {
        request.response.add(body);
        await request.response.close();
      };
      server.listen((request) => respond(request));
    });

    tearDown(() async {
      await server.close(force: true);
      await cache.delete(recursive: true);
    });

    AppUpdateAsset assetFor(List<int> content, {int? size, String? hash}) =>
        AppUpdateAsset(
          name: 'update.apk',
          downloadUrl: Uri.parse('http://127.0.0.1:${server.port}/a.apk'),
          size: size ?? content.length,
          sha256: hash ?? sha256.convert(content).toString(),
        );

    AppUpdateDownloader downloader() =>
        AppUpdateDownloader(cacheDirectory: () async => cache);

    File apkFile() => File(p.join(cache.path, 'app_update', 'update.apk'));

    test(
      'keeps a file whose size and sha256 match and reports progress',
      () async {
        final seen = <int>[];
        final file = await downloader().download(
          assetFor(body),
          localFileName: 'update.apk',
          onProgress: (received, total) => seen.add(received),
        );
        expect(file.path, apkFile().path);
        expect(await file.readAsBytes(), body);
        expect(seen.last, body.length);
        expect(apkFile().parent.listSync().map((e) => e.path), [
          file.path,
        ], reason: 'no partial file may remain');
      },
    );

    test('uses the installer-provided file name', () async {
      final file = await downloader().download(
        assetFor(body),
        localFileName: 'MoreBetterGakujo.AppImage',
        onProgress: (_, _) {},
      );
      expect(
        file.path,
        p.join(cache.path, 'app_update', 'MoreBetterGakujo.AppImage'),
      );
    });

    test('discards a download whose sha256 differs', () async {
      await expectLater(
        downloader().download(
          assetFor(body, hash: 'b' * 64),
          localFileName: 'update.apk',
          onProgress: (_, _) {},
        ),
        throwsA(isA<AppUpdateDownloadException>()),
      );
      expect(Directory('${cache.path}/app_update').existsSync(), isFalse);
    });

    test('stops when the body is larger than announced', () async {
      await expectLater(
        downloader().download(
          assetFor(body, size: 100),
          localFileName: 'update.apk',
          onProgress: (_, _) {},
        ),
        throwsA(isA<AppUpdateDownloadException>()),
      );
      expect(Directory('${cache.path}/app_update').existsSync(), isFalse);
    });

    test('rejects a body shorter than announced', () async {
      await expectLater(
        downloader().download(
          assetFor(body, size: body.length + 1),
          localFileName: 'update.apk',
          onProgress: (_, _) {},
        ),
        throwsA(isA<AppUpdateDownloadException>()),
      );
      expect(Directory('${cache.path}/app_update').existsSync(), isFalse);
    });

    test('rejects an HTTP error', () async {
      respond = (request) async {
        request.response.statusCode = 404;
        await request.response.close();
      };
      await expectLater(
        downloader().download(
          assetFor(body),
          localFileName: 'update.apk',
          onProgress: (_, _) {},
        ),
        throwsA(isA<AppUpdateDownloadException>()),
      );
    });

    test('cancelling removes the partial file', () async {
      final token = AppUpdateCancelToken();
      await expectLater(
        downloader().download(
          assetFor(body),
          localFileName: 'update.apk',
          cancelToken: token,
          onProgress: (_, _) => token.cancel(),
        ),
        throwsA(isA<AppUpdateCancelled>()),
      );
      expect(Directory('${cache.path}/app_update').existsSync(), isFalse);
    });

    for (final sendHeaders in [false, true]) {
      test(
        'cancelling ends a stalled download (headers: $sendHeaders)',
        () async {
          final waiting = Completer<void>();
          respond = (request) async {
            if (sendHeaders) {
              request.response.contentLength = body.length;
              request.response.add(body.sublist(0, 100));
              await request.response.flush();
            }
            waiting.complete();
          };
          final token = AppUpdateCancelToken();
          final result = expectLater(
            downloader().download(
              assetFor(body),
              localFileName: 'update.apk',
              cancelToken: token,
              onProgress: (_, _) {},
            ),
            throwsA(isA<AppUpdateCancelled>()),
          );
          await waiting.future;
          token.cancel();
          await result.timeout(const Duration(seconds: 5));
          expect(Directory('${cache.path}/app_update').existsSync(), isFalse);
        },
      );
    }

    test('removes an older download before starting', () async {
      Directory('${cache.path}/app_update').createSync(recursive: true);
      File('${cache.path}/app_update/old.apk').writeAsStringSync('old');
      await downloader().download(
        assetFor(body),
        localFileName: 'update.apk',
        onProgress: (_, _) {},
      );
      expect(File('${cache.path}/app_update/old.apk').existsSync(), isFalse);
    });
  });

  test('Android sources let only the update cache folder be installed', () {
    const root = 'android/app/src/main';
    final manifest = File('$root/AndroidManifest.xml').readAsStringSync();
    expect(manifest, contains('android.permission.REQUEST_INSTALL_PACKAGES'));
    expect(manifest, contains(r'${applicationId}.updatefileprovider'));
    expect(manifest, contains('android:exported="false"'));
    expect(manifest, contains('android:grantUriPermissions="true"'));
    expect(manifest, contains('android:name=".UpdateFileProvider"'));
    final paths = File('$root/res/xml/update_file_paths.xml')
        .readAsStringSync();
    expect(paths, contains('<cache-path name="app_update" path="app_update/"'));
    expect(RegExp('<(files|external|root)-path').hasMatch(paths), isFalse);
    final installer = File(
      '$root/kotlin/net/yoshida/morebettergakujo/AppInstaller.kt',
    ).readAsStringSync();
    expect(installer, contains('canRequestPackageInstalls'));
    expect(installer, contains('isUpdateApk(file)'));
    expect(installer, contains('canonicalFile'));
    final activity = File(
      '$root/kotlin/net/yoshida/morebettergakujo/MainActivity.kt',
    ).readAsStringSync();
    expect(activity, contains('AppInstaller(this).attach('));
  });
}

class _LocalClient implements HttpClient {
  _LocalClient(this.port);

  final int port;
  final _inner = HttpClient();

  @override
  Future<HttpClientRequest> getUrl(Uri url) =>
      _inner.getUrl(Uri.parse('http://127.0.0.1:$port${url.path}'));

  @override
  void close({bool force = false}) => _inner.close(force: force);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
