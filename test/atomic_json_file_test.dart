import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/atomic_json_file.dart';

void main() {
  for (final existing in [true, false]) {
    test(
      'restricts permissions for an ${existing ? 'existing' : 'absent'} directory',
      () async {
        final root = await Directory.systemTemp.createTemp(
          'atomic-json-test-',
        );
        addTearDown(() => root.delete(recursive: true));
        final file = File('${root.path}/data/current.json');
        final older = File('${file.parent.path}/older.json');
        if (existing) {
          await file.parent.create();
          await older.writeAsString('{"old":true}');
          final chmod = await Process.run('chmod', [
            '--',
            '755',
            file.parent.path,
          ]);
          expect(chmod.exitCode, 0);
        }

        const json = '{"current":true}';
        await writeAtomicJsonText(file, json);

        expect((await file.parent.stat()).mode & 0x3f, 0);
        expect(await file.readAsString(), json);
        if (existing) expect(await older.readAsString(), '{"old":true}');
      },
      skip: !Platform.isLinux,
    );
  }
}
