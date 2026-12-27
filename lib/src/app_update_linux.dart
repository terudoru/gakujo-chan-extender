import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'app_update_installer.dart';
import 'app_update_method.dart';
import 'app_update_service.dart';
import 'host_launcher.dart';

Future<AppUpdateMethod?> resolveLinuxUpdate(
  AppUpdateInfo info, {
  Map<String, String>? environment,
  String? executable,
}) async {
  final asset = info.assetForSuffix('.AppImage');
  final env = environment ?? Platform.environment;
  final appImage = env['APPIMAGE'];
  final appDir = env['APPDIR'];
  if (asset == null ||
      appImage == null ||
      !p.isAbsolute(appImage) ||
      appDir == null ||
      !p.isAbsolute(appDir)) {
    return null;
  }
  try {
    final mountedDir = await Directory(appDir).resolveSymbolicLinks();
    final runningFile = File(executable ?? Platform.resolvedExecutable);
    if (!await runningFile.exists() ||
        !p.isWithin(mountedDir, await runningFile.resolveSymbolicLinks())) {
      return null;
    }
    final target = File(await File(appImage).resolveSymbolicLinks());
    if (!await _canReplace(target)) return null;
    return AppUpdateDownload(
      asset: asset,
      localFileName: 'update.AppImage',
      installer: LinuxAppImageInstaller(target, env),
    );
  } on IOException {
    return null;
  }
}

Future<bool> _canReplace(File target) async {
  if (!await target.exists()) return false;
  final file = await Process.run('test', ['-w', target.path]);
  if (file.exitCode != 0) return false;
  final parent = await Process.run('test', ['-w', target.parent.path]);
  if (parent.exitCode != 0) return false;
  final search = await Process.run('test', ['-x', target.parent.path]);
  return search.exitCode == 0;
}

class LinuxAppImageInstaller extends AppUpdateInstaller {
  const LinuxAppImageInstaller(this._target, this._environment);

  final File _target;
  final Map<String, String> _environment;

  @override
  bool get requiresAppExit => true;

  @override
  Future<void> install(File file, AppUpdateAsset asset) async {
    await replaceAppImage(file, _target, asset.sha256);
    try {
      await startAppImageRestart(_target, pid, _environment);
    } on ProcessException {
      throw const AppUpdateRestartException();
    }
  }
}

/// Stages the new image alongside the target so the final rename is atomic.
Future<void> replaceAppImage(
  File download,
  File target,
  String expectedSha256,
) async {
  target = File(await target.resolveSymbolicLinks());
  if (!await _canReplace(target)) {
    throw const AppUpdateDownloadException('AppImage を書き換えられません。');
  }
  final mode = (await target.stat()).mode;
  final result = await Process.run('mktemp', [
    '--',
    p.join(target.parent.path, '.mbg-update.XXXXXXXX'),
  ]);
  if (result.exitCode != 0) {
    throw const AppUpdateDownloadException('更新用ファイルを作成できません。');
  }
  // mktemp prints the path followed by a single newline.
  final path = result.stdout as String;
  final staged = File(path.substring(0, path.length - 1));
  try {
    final output = await staged.open(mode: FileMode.writeOnly);
    try {
      await for (final chunk in download.openRead()) {
        await output.writeFrom(chunk);
      }
      await output.flush();
    } finally {
      await output.close();
    }
    final digest = await sha256.bind(staged.openRead()).first;
    if (digest.toString() != expectedSha256) {
      throw const AppUpdateDownloadException('更新用ファイルが破損しています。');
    }
    // Preserve rwx permissions and make the new owner's copy executable.
    final permissions = ((mode & 0x1ff) | 0x40).toRadixString(8);
    final chmod = await Process.run('chmod', ['--', permissions, staged.path]);
    if (chmod.exitCode != 0) {
      throw const AppUpdateDownloadException('実行権限を設定できません。');
    }
    await staged.rename(target.path);
  } finally {
    if (await staged.exists()) await staged.delete();
  }
}

// Keep the old process's procfs directory open so PID reuse cannot keep the
// restart waiting. AppRun has its own per-invocation cache and cleans it on exit.
// The image path and PID are passed as arguments, including when the path has
// shell metacharacters. Keep the helper alive to report a failed launch.
const _restartScript = r'''
(
  exec 3<"/proc/$1"
  while [ -e /proc/self/fd/3/stat ]; do sleep 0.1; done
) 2>/dev/null
started=$(date +%s)
if "$2"; then exit 0; fi
# A later crash is not a failed restart.
if [ $(($(date +%s) - started)) -ge 10 ]; then exit 0; fi
title='アップデート完了'
message='再起動できませんでした。アプリを開き直してください。'
notify-send "$title" "$message" ||
  gdbus call --session --dest org.freedesktop.Notifications \
    --object-path /org/freedesktop/Notifications \
    --method org.freedesktop.Notifications.Notify \
    'More Better Gakujo' 0 '' "$title" "$message" '[]' '{}' 10000 ||
  zenity --warning --title="$title" --text="$message" ||
  kdialog --title "$title" --msgbox "$message"
''';

Future<void> startAppImageRestart(
  File target,
  int oldPid,
  Map<String, String> environment,
) async {
  final host = Map.of(hostEnvironment(environment))
    ..remove('APPIMAGE')
    ..remove('APPDIR')
    ..remove('ARGV0')
    ..remove('OWD');
  final cwd = host['PWD'];
  await Process.start(
    '/bin/sh',
    ['-c', _restartScript, 'mbg-appimage-restart', '$oldPid', target.path],
    environment: host,
    includeParentEnvironment: false,
    workingDirectory: cwd != null && await Directory(cwd).exists()
        ? cwd
        : target.parent.path,
    mode: ProcessStartMode.detached,
  );
}
