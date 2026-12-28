import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';

Future<void> writeAtomicJsonFile(
  File file,
  Object value, {
  Future<void> Function(File temporary, File target)? atomicReplace,
}) async {
  await writeAtomicJsonText(file, jsonEncode(value), atomicReplace: atomicReplace);
}

/// Also accepts JSON that has already been formatted and size-checked.
Future<void> writeAtomicJsonText(
  File file,
  String text, {
  Future<void> Function(File temporary, File target)? atomicReplace,
}) async {
  final directory = await file.parent.create(recursive: true);
  if (Platform.isLinux) {
    try {
      if (((await directory.stat()).mode & 0x3f) != 0) {
        final result = await Process.run('chmod', ['--', '700', directory.path]);
        if (result.exitCode != 0) {
          throw ProcessException('chmod', const [], '', result.exitCode);
        }
      }
    } on IOException {
      developer.log('Could not restrict atomic JSON directory permissions');
    }
  }
  final temporaryFile = File(
    '${file.path}.$pid.${DateTime.now().microsecondsSinceEpoch}.tmp',
  );
  try {
    await temporaryFile.writeAsString(text, flush: true);
    if (atomicReplace == null) {
      await temporaryFile.rename(file.path);
    } else {
      await atomicReplace(temporaryFile, file);
    }
  } finally {
    try {
      if (await temporaryFile.exists()) await temporaryFile.delete();
    } on FileSystemException {
      // Cleanup must not hide the original write or replace failure.
    }
  }
}
