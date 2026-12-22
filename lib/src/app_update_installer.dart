import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'app_update_service.dart';

class AppUpdateDownloadException implements Exception {
  const AppUpdateDownloadException(this.message);

  final String message;

  @override
  String toString() => message;
}

class AppUpdateCancelled implements Exception {
  const AppUpdateCancelled();
}

/// Stops a running download, including one still waiting for the server.
class AppUpdateCancelToken {
  final _cancelled = Completer<void>();

  bool get isCancelled => _cancelled.isCompleted;

  Future<void> get whenCancelled => _cancelled.future;

  void cancel() {
    if (!_cancelled.isCompleted) _cancelled.complete();
  }
}

class _DigestSink implements Sink<Digest> {
  Digest? _digest;

  Digest get digest => _digest!;

  @override
  void add(Digest data) => _digest = data;

  @override
  void close() {}
}

/// Downloads a release file into the app's cache and keeps it only when its
/// size and SHA-256 match what GitHub reported for it.
class AppUpdateDownloader {
  AppUpdateDownloader({
    this.httpClientFactory,
    Future<Directory> Function()? cacheDirectory,
  }) : _cacheDirectory = cacheDirectory ?? getTemporaryDirectory;

  final HttpClient Function()? httpClientFactory;
  final Future<Directory> Function() _cacheDirectory;

  static const directoryName = 'app_update';
  static const apkFileName = 'update.apk';

  Future<Directory> _updateDirectory() async {
    final base = await _cacheDirectory();
    return Directory(p.join(base.path, directoryName));
  }

  /// Removes leftovers of earlier downloads.
  Future<void> clean() async {
    final directory = await _updateDirectory();
    if (await directory.exists()) {
      await directory.delete(recursive: true);
    }
  }

  Future<File> download(
    AppUpdateAsset asset, {
    required void Function(int received, int total) onProgress,
    AppUpdateCancelToken? cancelToken,
  }) async {
    await clean();
    final directory = await _updateDirectory();
    await directory.create(recursive: true);
    final partial = File(p.join(directory.path, '$apkFileName.part'));
    final target = File(p.join(directory.path, apkFileName));
    final client = httpClientFactory?.call() ?? HttpClient();
    client.connectionTimeout = const Duration(seconds: 15);
    IOSink? sink;
    final cancelled = cancelToken?.whenCancelled.then<Never>((_) {
      // Ends a body that has stopped arriving.
      client.close(force: true);
      throw const AppUpdateCancelled();
    });
    cancelled?.ignore();
    try {
      Future<HttpClientResponse> connect() async {
        final request = await client.getUrl(asset.downloadUrl);
        request.headers.set(HttpHeaders.userAgentHeader, 'MoreBetterGakujo');
        return request.close();
      }

      final response = await Future.any([
        connect().timeout(const Duration(seconds: 30)),
        ?cancelled,
      ]);
      if (response.statusCode < 200 || response.statusCode > 299) {
        throw AppUpdateDownloadException(
          'ダウンロードに失敗しました（HTTP ${response.statusCode}）',
        );
      }
      final digestSink = _DigestSink();
      final hasher = sha256.startChunkedConversion(digestSink);
      sink = partial.openWrite();
      var received = 0;
      await for (final chunk in response.timeout(const Duration(seconds: 30))) {
        if (cancelToken?.isCancelled ?? false) throw const AppUpdateCancelled();
        received += chunk.length;
        if (received > asset.size) {
          throw const AppUpdateDownloadException(
            'ダウンロードしたファイルが想定より大きいため中止しました',
          );
        }
        hasher.add(chunk);
        sink.add(chunk);
        onProgress(received, asset.size);
      }
      hasher.close();
      await sink.flush();
      await sink.close();
      sink = null;
      if (cancelToken?.isCancelled ?? false) throw const AppUpdateCancelled();
      if (received != asset.size) {
        throw const AppUpdateDownloadException('ダウンロードが途中で終わりました。もう一度お試しください');
      }
      if (digestSink.digest.toString() != asset.sha256) {
        throw const AppUpdateDownloadException(
          'ダウンロードしたファイルが公開されたものと一致しないため破棄しました',
        );
      }
      await partial.rename(target.path);
      return target;
    } on Object {
      try {
        await sink?.close();
      } on Object {
        // The original failure is the one worth reporting.
      }
      if (await directory.exists()) {
        await directory.delete(recursive: true);
      }
      if (cancelToken?.isCancelled ?? false) throw const AppUpdateCancelled();
      rethrow;
    } finally {
      client.close(force: true);
    }
  }
}

/// Hands a downloaded APK to Android's package installer.
class AndroidAppInstaller {
  const AndroidAppInstaller({
    this.channel = const MethodChannel(
      'net.yoshida.morebettergakujo/app_installer',
    ),
  });

  final MethodChannel channel;

  /// Whether the user has allowed this app to install packages.
  Future<bool> canInstall() async =>
      await channel.invokeMethod<bool>('canInstall') ?? false;

  /// Opens the system page where that permission is granted.
  Future<bool> openInstallSettings() async =>
      await channel.invokeMethod<bool>('openInstallSettings') ?? false;

  /// Opens the system installer for [apk]. The user still confirms there.
  Future<void> install(File apk) =>
      channel.invokeMethod<void>('install', {'path': apk.path});
}
