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
      'GST_PLUGIN_PATH_1_0': '/host/plugins',
      'PATH': '/usr/bin',
    });
    expect(input['GST_REGISTRY'], '/image/registry');
  });
}
