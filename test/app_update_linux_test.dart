import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/app_update_installer.dart';
import 'package:morebettergakujo_flutter/src/app_update_linux.dart';
import 'package:morebettergakujo_flutter/src/app_update_method.dart';
import 'package:morebettergakujo_flutter/src/app_update_service.dart';
import 'package:path/path.dart' as p;

AppUpdateInfo _release(String suffix) {
  final name = 'Gakujo$suffix';
  return AppUpdateInfo(
    currentVersion: '1.0.0',
    latestVersion: 'v2.0.0',
    releaseUrl: 'https://github.com/example/app/releases',
    hasUpdate: true,
    assetNames: [name],
    assets: [
      AppUpdateAsset(
        name: name,
        downloadUrl: Uri.parse('https://github.com/example/app/$name'),
        size: 500,
        sha256: 'a' * 64,
      ),
    ],
  );
}

Future<String> _digest(File file) async =>
    (await sha256.bind(file.openRead()).first).toString();

Future<void> _chmod(String mode, String path) async {
  final result = await Process.run('chmod', [mode, path]);
  expect(result.exitCode, 0, reason: result.stderr.toString());
}

Future<void> _waitFor(File marker) async {
  final timeout = Stopwatch()..start();
  while (!await marker.exists()) {
    if (timeout.elapsed > const Duration(seconds: 5)) {
      fail('Timed out waiting for ${marker.path}');
    }
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
}

void main() {
  test('Linux update notices include releases with only an AppImage', () {
    expect(_release('.AppImage').hasInstallerFor(TargetPlatform.linux), isTrue);
    expect(_release('.deb').hasInstallerFor(TargetPlatform.linux), isTrue);
    expect(_release('.tar.gz').hasInstallerFor(TargetPlatform.linux), isTrue);
  });

  test(
    'deb and tar.gz installations fall back without AppImage variables',
    () async {
      for (final environment in <Map<String, String>>[
        {},
        {'APPIMAGE': '/tmp/Gakujo.AppImage'},
        {'APPDIR': '/tmp/.mount_Gakujo'},
      ]) {
        expect(
          await resolveLinuxUpdate(
            _release('.AppImage'),
            environment: environment,
          ),
          isNull,
        );
      }
    },
  );

  group('Linux AppImage', skip: !Platform.isLinux, () {
    late Directory root;
    late Directory installDir;
    late File target;
    late File download;
    late File executable;
    late Map<String, String> environment;

    setUp(() async {
      root = await Directory.systemTemp.createTemp('mbg-test-');
      addTearDown(() => root.delete(recursive: true));
      installDir = await Directory(p.join(root.path, r'''配置 先' "$''')).create();
      target = await File(p.join(installDir.path, r'''学情 ' "$.AppImage'''))
          .writeAsString('old version');
      download = await File(p.join(root.path, 'download'))
          .writeAsString('new version');
      final mount = await Directory(p.join(root.path, 'mount')).create();
      executable = await File(p.join(mount.path, 'runner')).create();
      environment = {'APPIMAGE': target.path, 'APPDIR': mount.path};
    });

    test('selects only a verified AppImage from the running mount', () async {
      final release = _release('.AppImage');
      final method = await resolveLinuxUpdate(
        release,
        environment: environment,
        executable: executable.path,
      ) as AppUpdateDownload;
      expect(method.asset, same(release.assets.single));
      expect(method.localFileName, 'update.AppImage');
      expect(method.installer.requiresAppExit, isTrue);

      for (final suffix in ['.tar.gz', '.deb']) {
        expect(
          await resolveLinuxUpdate(
            _release(suffix),
            environment: environment,
            executable: executable.path,
          ),
          isNull,
        );
      }
    });

    test(
      'rejects an inherited APPDIR even for a matching path prefix',
      () async {
        final other = await Directory('${environment['APPDIR']}-other')
            .create();
        final unrelated = await File(p.join(other.path, 'runner')).create();
        expect(
          await resolveLinuxUpdate(
            _release('.AppImage'),
            environment: environment,
            executable: unrelated.path,
          ),
          isNull,
        );
      },
    );

    test(
      'swaps the symlink target and preserves its permission bits',
      () async {
        final link = await Link(p.join(root.path, "起動 ' \".AppImage"))
            .create(p.relative(target.path, from: root.path));
        await _chmod('640', target.path);
        final oldLinkTarget = await link.target();
        environment['APPIMAGE'] = link.path;
        expect(
          await resolveLinuxUpdate(
            _release('.AppImage'),
            environment: environment,
            executable: executable.path,
          ),
          isA<AppUpdateDownload>(),
        );
        await replaceAppImage(
          download,
          File(link.path),
          await _digest(download),
        );
        expect(await link.target(), oldLinkTarget);
        expect(await target.readAsString(), 'new version');
        expect((await target.stat()).mode & 0x1ff, int.parse('740', radix: 8));
        expect(await installDir.list().map((file) => file.path).toList(), [
          target.path,
        ]);
      },
    );

    test(
      'digest mismatch keeps the old image and removes the temporary file',
      () async {
        await expectLater(
          replaceAppImage(download, target, 'a' * 64),
          throwsA(isA<AppUpdateDownloadException>()),
        );
        expect(await target.readAsString(), 'old version');
        expect(await installDir.list().map((file) => file.path).toList(), [
          target.path,
        ]);
      },
    );

    test(
      'an unwritable folder or image requires manual updating',
      () async {
        final digest = await _digest(download);
        try {
          for (final blocked in [installDir, target]) {
            await _chmod(blocked is Directory ? '500' : '400', blocked.path);
            expect(
              await resolveLinuxUpdate(
                _release('.AppImage'),
                environment: environment,
                executable: executable.path,
              ),
              isNull,
            );
            await expectLater(
              replaceAppImage(download, target, digest),
              throwsA(isA<AppUpdateDownloadException>()),
            );
            expect(await target.readAsString(), 'old version');
            expect(await installDir.list().map((file) => file.path).toList(), [
              target.path,
            ]);
            await _chmod('700', blocked.path);
          }
        } finally {
          await _chmod('700', installDir.path);
        }
      },
      skip: Platform.isLinux && Process.runSync('id', ['-u']).stdout == '0\n'
          ? 'Run as a regular user to test unwritable files'
          : null,
    );

    test('restarts the swapped image after the old process with the host environment', () async {
      final launch = File(p.join(root.path, 'restarted'));
      await download.writeAsString(r'''
#!/bin/sh
printf '%s\n' "$PWD" "$GIO_MODULE_DIR" "${GST_PLUGIN_PATH-unset}" \
  "${APPIMAGE-unset}" "${APPDIR-unset}" "${ARGV0-unset}" "${OWD-unset}" \
  "${MBG_APPIMAGE_CWD-unset}" "${MBG_HOST_GIO_MODULE_DIR-unset}" > restarted.tmp
mv restarted.tmp restarted
''');
      await replaceAppImage(download, target, await _digest(download));
      final old = await Process.start('sleep', ['30']);
      addTearDown(() {
        old.kill();
      });
      await startAppImageRestart(target, old.pid, {
        ...Platform.environment,
        ...environment,
        'PWD': environment['APPDIR']!,
        'ARGV0': 'old argv',
        'OWD': '/old-cwd',
        'GIO_MODULE_DIR': '/bundled/gio',
        'GST_PLUGIN_PATH': '/bundled/gst',
        'MBG_APPIMAGE_CWD': root.path,
        'MBG_HOST_GIO_MODULE_DIR': '1/host/gio',
        'MBG_HOST_GST_PLUGIN_PATH': '0',
      });
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(await launch.exists(), isFalse);
      old.kill();
      await old.exitCode;
      await _waitFor(launch);
      expect(await launch.readAsLines(), [
        root.path,
        '/host/gio',
        ...List.filled(7, 'unset'),
      ]);
    });

    test(
      'a failed launch keeps the update and asks the user to reopen it',
      () async {
        await download.writeAsString('#!/bin/sh\nexit 23\n');
        await replaceAppImage(download, target, await _digest(download));
        final notification = File(p.join(root.path, 'notify-send'));
        await notification.writeAsString(r'''
#!/bin/sh
printf '%s\n' "$@" > notified.tmp
mv notified.tmp notified
''');
        await _chmod('700', notification.path);
        final old = await Process.start('true', []);
        await old.exitCode;
        await startAppImageRestart(target, old.pid, {
          'PATH': '${root.path}:${Platform.environment['PATH']}',
          'PWD': root.path,
        });
        final notified = File(p.join(root.path, 'notified'));
        await _waitFor(notified);
        expect(await notified.readAsLines(), [
          'アップデート完了',
          '再起動できませんでした。アプリを開き直してください。',
        ]);
        expect(await target.readAsString(), await download.readAsString());
      },
    );
  });
}
