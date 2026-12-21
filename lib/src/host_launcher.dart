import 'dart:io';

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
  return Process.run(
    program,
    args,
    environment: hostEnvironment(env),
    includeParentEnvironment: false,
    workingDirectory: env[_cwd],
  );
}

Future<bool> launchHostUrl(Uri url) async {
  if (!Platform.isLinux || !Platform.environment.containsKey(_cwd)) {
    return launchUrl(url, mode: LaunchMode.externalApplication);
  }
  // url_launcher_linux uses GTK in-process, with no per-launch environment.
  // Ask the host's GIO to use the same desktop associations.
  if (!url.hasScheme) return false;
  try {
    return (await runHostProgram('gio', ['open', url.toString()])).exitCode ==
        0;
  } on ProcessException catch (error) {
    if (error.errorCode != 2) rethrow;
    return (await runHostProgram('xdg-open', [url.toString()])).exitCode == 0;
  }
}
