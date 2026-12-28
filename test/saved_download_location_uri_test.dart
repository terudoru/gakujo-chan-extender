import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/gakujo_download_history_store.dart';
import 'package:morebettergakujo_flutter/src/gakujo_web_app.dart';

void main() {
  test('Linux opens the exact file immediately and from history', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp('saved_download_');
    addTearDown(() => dir.delete(recursive: true));
    for (final suffix in ['', ' ', '\n', '%20']) {
      final name = '資料 #100%.pdf$suffix';
      final file = File('${dir.path}/$name');
      await file.writeAsString(name);
      await GakujoDownloadHistoryStore().add(GakujoDownloadHistoryEntry(
        fileName: name,
        courseName: '',
        savedAt: DateTime.now(),
        location: file.path,
      ));
      final saved = (await GakujoDownloadHistoryStore().load()).first;
      expect(saved.location, file.path);
      final opened = <String>[];
      for (final path in [file.path, saved.location!]) {
        await openGakujoSavedDownload(
          path,
          platform: TargetPlatform.linux,
          openNative: (_) async => false,
          openExternal: (uri) async {
            opened.add(await File.fromUri(uri).readAsString());
            return true;
          },
          showSnackBar: fail,
        );
      }
      expect(opened, [name, name]);
    }
  }, skip: !Platform.isLinux);

  test('blank locations, URI strings and Windows paths still trim padding', () {
    expect(savedDownloadLocation(' \t '), isNull);
    for (final location in [
      r'C:\files\a.pdf',
      'file:///tmp/x',
      'content://downloads/x',
    ]) {
      expect(savedDownloadLocation(' $location '), location);
      expect(savedDownloadLocationUri(' $location '),
          savedDownloadLocationUri(location));
    }
  });

  test('does not contact remote UNC locations or file URI hosts', () async {
    const network = 'ネットワーク上の保存先は開けません';
    for (final (location, message) in [
      (r'\\untrusted.example\share\file.pdf', network),
      ('file://untrusted.example/share/file.pdf', network),
      ('file:////untrusted.example/share/file.pdf', network),
      ('file://localhost//untrusted.example/share/file.pdf', network),
      (r'\\?\UNC\untrusted.example\share\file.pdf', network),
      ('//untrusted.example/share/file.pdf', network),
      // Without a drive the target is unclear, but it is not on the network.
      ('file:///Example%20Folder/file.pdf', 'ファイルを開けませんでした'),
    ]) {
      final messages = <String>[];
      var fileChecks = 0;
      var openCalls = 0;
      Future<bool> open(Uri _) async {
        openCalls++;
        return true;
      }

      await IOOverrides.runZoned(
        () => openGakujoSavedDownload(
          location,
          platform: TargetPlatform.windows,
          openNative: open,
          openExternal: open,
          showSnackBar: messages.add,
        ),
        createFile: (_) {
          fileChecks++;
          throw StateError('Unexpected file access');
        },
      );
      expect(fileChecks, 0, reason: location);
      expect(openCalls, 0, reason: location);
      expect(messages, [message], reason: location);
    }
  });

  test('opens Windows drive paths and file URIs with the same local URI',
      () async {
    final directory = await Directory.systemTemp.createTemp('saved_download_');
    addTearDown(() => directory.delete(recursive: true));
    final file = File.fromUri(directory.uri.resolve('report.pdf'));
    await file.writeAsString('pdf');
    final opened = <Uri>[];
    for (final location in [file.path, file.uri.toString()]) {
      await openGakujoSavedDownload(
        location,
        platform: TargetPlatform.windows,
        openNative: (_) async => fail('unexpected native open'),
        openExternal: (uri) async {
          opened.add(uri);
          return true;
        },
        showSnackBar: fail,
      );
    }
    expect(opened, [file.uri, file.uri]);
  }, skip: !Platform.isWindows);

  test('missing files and launcher errors show the open-failure message',
      () async {
    final directory = Directory.systemTemp.createTempSync('saved_download_');
    addTearDown(() => directory.deleteSync(recursive: true));
    final file = File('${directory.path}/report.pdf')..writeAsStringSync('pdf');
    final messages = <String>[];
    var launchCalls = 0;
    Future<void> open(String location, Future<bool> Function(Uri) launch) =>
        openGakujoSavedDownload(
          location,
          platform:
              Platform.isWindows ? TargetPlatform.windows : TargetPlatform.linux,
          openNative: (_) async => throw StateError('unexpected native open'),
          openExternal: (uri) {
            launchCalls += 1;
            return launch(uri);
          },
          showSnackBar: messages.add,
        );

    await open(file.path, (_) async => true);
    expect(messages, isEmpty);
    expect(launchCalls, 1);

    file.deleteSync();
    for (final location in [file.path, file.uri.toString()]) {
      await open(location, (_) async => true);
    }
    expect(launchCalls, 1, reason: 'missing files must not reach the launcher');
    expect(messages, List.filled(2, 'ファイルを開けませんでした'));

    file.writeAsStringSync('pdf');
    for (final error in [
      PlatformException(code: 'open_failed'),
      StateError('file moved after the existence check'),
    ]) {
      await open(file.path, (_) async => throw error);
    }
    await open(file.path, (_) async => false);
    expect(launchCalls, 4);
    expect(messages, List.filled(5, 'ファイルを開けませんでした'));
  });

  test('converts Windows drive paths to file uris', () {
    final uri = savedDownloadLocationUri(r'C:\Users\student\Downloads\資料.pdf');

    expect(uri.scheme, 'file');
    expect(uri.toString(),
        'file:///C:/Users/student/Downloads/%E8%B3%87%E6%96%99.pdf');
  });

  test('keeps Android content locations as content uris', () {
    final uri = savedDownloadLocationUri('content://downloads/report.pdf');

    expect(uri.scheme, 'content');
    expect(uri.toString(), 'content://downloads/report.pdf');
  });

  test('treats unknown schemes as local file paths', () {
    final uri = savedDownloadLocationUri('javascript:alert(1)');

    expect(uri.scheme, 'file');
  });

  test('opens Android content uris through the native read grant', () {
    final content = savedDownloadLocationUri(
      'content://com.android.externalstorage.documents/document/primary%3Ax.pdf',
    );
    final file = savedDownloadLocationUri('/tmp/x.pdf');

    expect(opensSavedDownloadNatively(content, TargetPlatform.android), isTrue);
    expect(opensSavedDownloadNatively(file, TargetPlatform.android), isFalse);
    expect(opensSavedDownloadNatively(content, TargetPlatform.iOS), isFalse);
  });

  test('opens saved iOS and macOS files natively', () {
    final file = savedDownloadLocationUri('/private/var/mobile/x.pdf');

    expect(opensSavedDownloadNatively(file, TargetPlatform.iOS), isTrue);
    expect(
      opensSavedDownloadNatively(file, TargetPlatform.macOS),
      isTrue,
      reason: 'macOS needs the download folder security scope while opening.',
    );
  });
}
