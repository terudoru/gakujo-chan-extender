import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/gakujo_web_app.dart';

void main() {
  const ics = 'BEGIN:VCALENDAR\r\nSUMMARY:授業\r\nEND:VCALENDAR\r\n';
  final cancelled = throwsA(isA<PlatformException>()
      .having((error) => error.code, 'code', 'cancelled'));
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('calendar export ');
  });
  tearDown(() async {
    debugDefaultTargetPlatformOverride = null;
    await dir.delete(recursive: true);
  });

  for (final platform in [TargetPlatform.windows, TargetPlatform.linux]) {
    test('$platform saves the exact iCalendar bytes with one extension', () async {
      debugDefaultTargetPlatformOverride = platform;
      for (final entry in {
        '授業': '授業.ics',
        '授業.ics': '授業.ics',
        '授業.ICS': '授業.ICS',
        '2026.前期': '2026.前期.ics',
      }.entries) {
        final file = await saveGakujoCalendarFile(
          '${dir.path}/${entry.key}',
          ics,
          confirmOverwrite: (_) => fail('unexpected prompt'),
        );
        expect(file.path, '${dir.path}/${entry.value}');
        expect(await file.readAsBytes(), utf8.encode(ics));
        await file.delete();
      }
    });

    test('$platform confirms the actual target and respects cancellation', () async {
      debugDefaultTargetPlatformOverride = platform;
      final path = '${dir.path}/授業';
      final target = File('$path.ics');
      await target.writeAsString('original');
      final prompts = <String>[];
      Future<File> save(String? selection, bool allow) =>
          saveGakujoCalendarFile(selection, ics, confirmOverwrite: (name) async {
            prompts.add(name);
            return allow;
          });
      await expectLater(save(null, false), cancelled);
      expect(prompts, isEmpty);
      await expectLater(save(path, false), cancelled);
      expect(await target.readAsString(), 'original');
      await save(path, true);
      expect(prompts, [target.path, target.path]);
      expect(await target.readAsString(), ics);
      expect(await dir.list().length, 1);
    });
  }

  test('macOS writes to the selected file without replacing its link', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    final target = await File('${dir.path}/original.ics').writeAsString('old');
    final link = await Link('${dir.path}/授業.ics').create(target.path);
    await saveGakujoCalendarFile(
      link.path,
      ics,
      confirmOverwrite: (_) => fail('the picker already confirmed this file'),
    );
    expect(await link.target(), target.path);
    expect(await target.readAsBytes(), utf8.encode(ics));
  }, skip: Platform.isWindows);

  test('a slow or missing handler never hides the saved path', () async {
    final file = File('${dir.path}/授業.ics');
    await file.writeAsString(ics);
    final saved = '保存しました ${file.path}';
    for (final outcome in ['success', 'absent', 'error']) {
      final messages = <String>[];
      final handler = Completer<bool>();
      final called = Completer<void>();
      var launches = 0;
      final done = openGakujoSavedDownload(
        file.path,
        platform: TargetPlatform.linux,
        openNative: (_) => fail('unexpected native call'),
        openExternal: (uri) {
          launches++;
          called.complete();
          return handler.future;
        },
        showSnackBar: messages.add,
        savedMessage: saved,
      );
      await called.future;
      expect(messages, [saved]);
      if (outcome == 'error') {
        handler.completeError(const ProcessException('gio', []));
      } else {
        handler.complete(outcome == 'success');
      }
      await done;
      expect(launches, 1);
      expect(messages.last, contains(saved));
      expect(messages.last.contains('開けませんでした'), outcome != 'success');
    }
  });
}
