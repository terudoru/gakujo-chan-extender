import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/generated/assignment_attachment.g.dart';

void main() {
  test(
    'desktop file drops select only valid attachments for the target input',
    () async {
      final dir = await Directory.systemTemp.createTemp('mbg-attachment-drop-');
      try {
        final script = File('${dir.path}/attachment.js');
        await script.writeAsString(
          gakujoAssignmentAttachmentJs({
            'scan': false,
            'shared': false,
            'drop': true,
          }),
        );
        final linuxScript = File('${dir.path}/attachment-linux.js');
        await linuxScript.writeAsString(
          gakujoAssignmentAttachmentJs({
            'scan': false,
            'shared': false,
            'drop': true,
            'linuxFileDrop': true,
          }),
        );
        for (final target in [script, linuxScript]) {
          final result = await Process.run('node', [
            'test/desktop_attachment_drop.mjs',
            target.path,
            if (target == linuxScript) 'linux',
          ]);
          expect(
            result.exitCode,
            0,
            reason: '${target.path}\n${result.stdout}\n${result.stderr}',
          );
        }
      } finally {
        await dir.delete(recursive: true);
      }
    },
  );
}
