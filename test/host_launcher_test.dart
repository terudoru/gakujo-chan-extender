import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/host_launcher.dart';

void main() {
  test('ordinary packages keep the original environment', () {
    const input = {'GTK_IM_MODULE_FILE': '/host', 'PWD': '/start'};
    expect(hostEnvironment(input), same(input));
  });

  test('AppImage host launches restore unset, empty and custom values', () {
    const input = {
      'MBG_APPIMAGE_CWD': '/original path',
      'PWD': '/image/usr',
      'GIO_MODULE_DIR': '/image/gio',
      'MBG_HOST_GIO_MODULE_DIR': '0',
      'MBG_HOST_GIO_EXTRA_MODULES': '1',
      'GTK_IM_MODULE_FILE': '/image/gtk',
      'GTK_PATH': '/image/gtk-3.0',
      'MBG_HOST_GTK_PATH': '1/host/modules',
      'MBG_HOST_GTK_IM_MODULE_FILE': '1/host/im modules',
      'GST_PLUGIN_PATH_1_0': '',
      'MBG_HOST_GST_PLUGIN_PATH_1_0': '1/host/plugins',
      'GST_REGISTRY': '/image/registry',
      'MBG_HOST_GST_REGISTRY': '0',
      'PATH': '/usr/bin',
    };
    expect(hostEnvironment(input), {
      'PWD': '/original path',
      'GIO_EXTRA_MODULES': '',
      'GTK_IM_MODULE_FILE': '/host/im modules',
      'GTK_PATH': '/host/modules',
      'GST_PLUGIN_PATH_1_0': '/host/plugins',
      'PATH': '/usr/bin',
    });
    expect(input['GST_REGISTRY'], '/image/registry');
    expect(
      hostEnvironment({...input, 'MBG_HOST_GTK_PATH': '0'}),
      isNot(contains('GTK_PATH')),
    );
  });

  test('AppImage launches do not wait for a browser to close', () async {
    final dir = await Directory.systemTemp.createTemp('host launcher ');
    addTearDown(() => dir.delete(recursive: true));
    final env = {
      'PATH': dir.path,
      'MBG_APPIMAGE_CWD': dir.path,
      'GIO_MODULE_DIR': '/image/gio',
      'MBG_HOST_GIO_MODULE_DIR': '1/host/gio',
    };
    Future<File> stub(String name, String body) async {
      final file = File('${dir.path}/$name');
      await file.writeAsString('#!/bin/sh\n$body\n');
      expect((await Process.run('chmod', ['+x', file.path])).exitCode, 0);
      return file;
    }

    final link = Uri.parse('https://example.invalid/?a=1&b=2');
    final gio = await stub('gio', r'''
printf '%s\n' "$GIO_MODULE_DIR" "$PWD" "$1" "$2" > seen
/bin/sleep 3 &
exit 0''');
    expect(
      await openUrlWithGio(link, env).timeout(const Duration(seconds: 2)),
      isTrue,
    );
    expect(await File('${dir.path}/seen').readAsLines(), [
      '/host/gio',
      dir.path,
      'open',
      link.toString(),
    ]);
    await stub('xdg-open', 'exit 0');
    await stub('gio', 'exit 1');
    expect(await openUrlWithGio(link, env), isFalse);
    await gio.delete();
    expect(await openUrlWithGio(link, env), isTrue);
    final file = Uri.file('/tmp/授業 #1.ics');
    await stub('xdg-open', 'printf "%s" "\$1" > "${dir.path}/uri"');
    expect(await openUrlWithGio(file, {'PATH': dir.path}), isTrue);
    expect(await File('${dir.path}/uri').readAsString(), file.toString());
    await File('${dir.path}/xdg-open').delete();
    expect(await openUrlWithGio(link, env), isFalse);
  }, skip: !Platform.isLinux);
}
