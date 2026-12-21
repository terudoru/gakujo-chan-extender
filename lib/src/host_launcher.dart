import 'dart:io';

import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

const _cwd = 'MBG_APPIMAGE_CWD';
const _prefix = 'MBG_HOST_';

/// AppRun tags each overridden variable with 0 (absent) or 1 plus its value.
/// Do not edit the live environment: WebKit may restart at any time.
Map<String, String> hostEnvironment(Map<String, String> environment) {
  final cwd = environment[_cwd];
  if (cwd == null) return environment;
  final result = Map.of(environment)
    ..remove(_cwd)
    ..['PWD'] = cwd;
  for (final entry in environment.entries) {
    if (!entry.key.startsWith(_prefix)) continue;
    final name = entry.key.substring(_prefix.length);
    if (!name.startsWith('GST_') &&
        !const {
          'GIO_MODULE_DIR',
          'GIO_EXTRA_MODULES',
          'GSETTINGS_SCHEMA_DIR',
          'XDG_DATA_DIRS',
          'GTK_PATH',
          'GTK_IM_MODULE_FILE',
          'GDK_PIXBUF_MODULE_FILE',
        }.contains(name)) {
      continue;
    }
    result.remove(entry.key);
    if (entry.value == '0') {
      result.remove(name);
    } else if (entry.value.startsWith('1')) {
      result[name] = entry.value.substring(1);
    }
  }
  return result;
}

Future<ProcessResult> runHostProgram(String program, List<String> args) {
  final env = Platform.environment;
  if (!Platform.isLinux || !env.containsKey(_cwd)) {
    return Process.run(program, args);
  }
  return _runRedirectedHostProgram(program, args, env);
}

// A browser can inherit gio's pipes and keep Process.run waiting until the
// last window closes. Redirect before exec, keeping paths and URLs as argv.
Future<ProcessResult> _runRedirectedHostProgram(
  String program,
  List<String> args,
  Map<String, String> env,
) => Process.run(
  '/bin/sh',
  ['-c', r'exec "$0" "$@" </dev/null >/dev/null 2>&1', program, ...args],
  environment: hostEnvironment(env),
  includeParentEnvironment: false,
  workingDirectory: env[_cwd],
);

Future<bool> launchHostUrl(Uri url) async {
  if (Platform.isLinux) {
    final env = Platform.environment;
    if (env.containsKey(_cwd)) return openUrlWithGio(url, env);
    // GTK reports success before the asynchronous launch. Keep its window
    // context when possible, but get a real exit status for unassociated files.
    if (url.scheme == 'file' && !await _hasFileHandler(url)) {
      return openUrlWithGio(url, env);
    }
  }
  return launchUrl(url, mode: LaunchMode.externalApplication);
}

Future<bool> _hasFileHandler(Uri url) async {
  const channel = MethodChannel('net.yoshida.morebettergakujo/window');
  try {
    return await channel.invokeMethod<bool>('hasFileHandler', url.toString()) ??
        false;
  } on PlatformException {
    return false;
  } on MissingPluginException {
    return false;
  }
}

Future<bool> openUrlWithGio(Uri url, Map<String, String> env) async {
  // url_launcher_linux uses GTK in-process, with no per-launch environment.
  if (!url.hasScheme) return false;
  try {
    final args = [url.toString()];
    final gio = await _runRedirectedHostProgram('gio', ['open', ...args], env);
    if (gio.exitCode != 127) return gio.exitCode == 0;
    // Some desktops run the browser in the foreground from xdg-open.
    return await _runRedirectedHostProgram('xdg-open', args, env)
        .then((result) => result.exitCode == 0)
        .timeout(const Duration(seconds: 2), onTimeout: () => true);
  } on ProcessException {
    return false;
  }
}
