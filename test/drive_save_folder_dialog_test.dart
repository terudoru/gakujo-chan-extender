import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/google_drive_file_saver.dart';
import 'package:morebettergakujo_flutter/src/secure_storage_transaction.dart';
import 'package:morebettergakujo_flutter/src/widgets/drive_save_folder_dialog.dart';

const school = GoogleDriveFolder(
  id: 'child',
  name: 'Math',
  path: 'School / Math',
);
const imported = GoogleDriveFolder(
  id: 'private-folder',
  name: 'ノート',
  path: 'ノート',
);
Finder folderOption(String path) =>
    find.widgetWithText(RadioListTile<String>, path);

Future<void> openDialog(
  WidgetTester tester, {
  String? currentId,
  Future<List<GoogleDriveFolder>> Function()? load,
  Future<GoogleDriveFolder?> Function()? pick,
  Future<String?> Function(String)? parentId,
  Future<GoogleDriveFolder?> Function(String)? pickParent,
  Future<GoogleDriveFolder> Function(String)? create,
  required Future<void> Function(String?, DriveFolderCommit) save,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => DriveSaveFolderDialog(
                currentId: currentId,
                load: load ?? () async => [school],
                pick: pick ?? () async => null,
                parentId: parentId,
                pickParent: pickParent,
                create: create ?? (_) async => school,
                save: save,
              ),
            ),
            child: const Text('開く'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('開く'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('long folder lists build visible rows and filter by parent path',
      (tester) async {
    final saved = <String?>[];
    await openDialog(
      tester,
      load: () async => [
        for (var i = 0; i < 500; i++)
          GoogleDriveFolder(id: 'id$i', name: '資料', path: 'Course $i / 資料'),
      ],
      save: (id, commit) => commit(() async => saved.add(id)),
    );
    final mountedRows = find.byType(RadioListTile<String>).evaluate().length;
    expect(mountedRows, lessThan(50));
    final filter = find.widgetWithText(TextField, 'フォルダを検索');
    await tester.enterText(filter, 'missing');
    await tester.pumpAndSettle();
    expect(find.text('該当するフォルダがありません'), findsOneWidget);
    await tester.enterText(filter, '資料　ＣＯＵＲＳＥ ４９９');
    await tester.pumpAndSettle();
    expect(folderOption('Course 499 / 資料'), findsOneWidget);
    expect(folderOption('Course 49 / 資料'), findsNothing);
    await tester.enterText(filter, ' course 499 ');
    await tester.pumpAndSettle();
    await tester.tap(folderOption('Course 499 / 資料'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('検索をクリア'));
    await tester.pumpAndSettle();
    expect(folderOption('Course 0 / 資料'), findsOneWidget);
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(saved, ['id499']);
  });

  testWidgets('a narrow picker keeps the label above its path', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await openDialog(tester, currentId: school.id, save: (_, _) async {});
    final label = find.text('Google ドライブ');
    final value = find.byTooltip(school.path);
    expect(tester.getBottomLeft(label).dy,
        lessThanOrEqualTo(tester.getTopLeft(value).dy));
    expect(tester.getTopLeft(label).dx, tester.getTopLeft(value).dx);
    final name = find.widgetWithText(TextField, 'フォルダ名');
    await tester.ensureVisible(name);
    await tester.pumpAndSettle();
    expect(name.hitTestable(), findsOneWidget);
    await tester.tap(name);
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.tap(find.text('キャンセル'));
    await tester.pumpAndSettle();
  });

  testWidgets('submitting the folder name creates it only once', (tester) async {
    final created = <String>[];
    await openDialog(
      tester,
      create: (name) async {
        created.add(name);
        return school;
      },
      save: (_, _) async {},
    );
    await tester.enterText(find.byType(TextField), 'Math');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(created, ['Math']);
    expect(tester.widget<RadioGroup<String>>(find.byType(RadioGroup<String>)).groupValue,
        school.id);
  });

  for (final action in ['load', 'pick', 'create', 'selection']) {
    testWidgets('parent lookup failure preserves successful $action without errors', (tester) async {
      final saved = <String?>[];
      await openDialog(
        tester,
        currentId: action == 'load' ? school.id : null,
        parentId: (_) async => throw StateError('parent unavailable'),
        pickParent: (_) async => imported,
        pick: () async => school,
        create: (_) async => school,
        save: (id, commit) => commit(() async => saved.add(id)),
      );
      switch (action) {
        case 'pick':
          await tester.tap(find.widgetWithText(TextButton, '変更'));
        case 'create':
          final createButton = find.widgetWithText(FilledButton, '作成');
          expect(tester.widget<FilledButton>(createButton).onPressed, isNull);
          await tester.enterText(find.byType(TextField), 'Math');
          await tester.pump();
          await tester.tap(find.text('作成'));
        case 'selection':
          await tester.tap(folderOption(school.path));
      }
      await tester.pumpAndSettle();
      final dialog = tester.widget<AlertDialog>(find.byWidgetPredicate((widget) => widget is AlertDialog));
      expect(find.descendant(of: find.byWidget(dialog.title!),
        matching: find.byType(Text)), findsOneWidget);
      expect(find.text('一覧を再読み込み'), findsNothing);
      expect(find.text('1つ上のフォルダを選ぶ'), findsNothing);
      expect(folderOption(school.path), findsOneWidget);
      expect(tester.widget<RadioGroup<String>>(find.byType(RadioGroup<String>)).groupValue, school.id);
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(saved, [school.id]);
    });
  }

  testWidgets('failed lookup for a new selection clears the previous parent', (tester) async {
    await openDialog(tester,
      currentId: school.id,
      load: () async => [school, imported],
      parentId: (id) async {
        if (id == school.id) return 'parent';
        throw StateError('parent unavailable');
      },
      pickParent: (_) async => null,
      save: (_, _) async {},
    );
    expect(find.text('1つ上のフォルダを選ぶ'), findsOneWidget);
    await tester.tap(folderOption(imported.path));
    await tester.pumpAndSettle();
    expect(find.text('1つ上のフォルダを選ぶ'), findsNothing);
    expect(tester.widget<RadioGroup<String>>(find.byType(RadioGroup<String>)).groupValue, imported.id);
    final dialog = tester.widget<AlertDialog>(find.byWidgetPredicate((widget) => widget is AlertDialog));
    expect(find.descendant(of: find.byWidget(dialog.title!),
      matching: find.byType(Text)), findsOneWidget);
  });

  const parentLabel = '1\u3064\u4e0a\u306e\u30d5\u30a9\u30eb\u30c0\u3092\u9078\u3076';
  testWidgets('parent button hides for default and root, selects parent and climbs', (tester) async {
    final picked = <String>[];
    await openDialog(tester,
      parentId: (id) async => switch (id) {
        'child' => 'parent', 'parent' => 'grandparent', _ => null,
      },
      pickParent: (id) async {
        picked.add(id);
        return GoogleDriveFolder(id: id, name: id, path: id);
      },
      save: (_, _) async {},
    );
    expect(find.text(parentLabel), findsNothing);
    await tester.tap(folderOption(school.path));
    await tester.pumpAndSettle();
    expect(find.text(parentLabel), findsOneWidget);
    await tester.tap(find.text(parentLabel));
    await tester.pumpAndSettle();
    expect(picked, ['parent']);
    expect(tester.widget<RadioGroup<String>>(find.byType(RadioGroup<String>)).groupValue, 'parent');
    await tester.tap(find.text(parentLabel));
    await tester.pumpAndSettle();
    expect(picked, ['parent', 'grandparent']);
    expect(tester.widget<RadioGroup<String>>(find.byType(RadioGroup<String>)).groupValue, 'grandparent');
    expect(find.text(parentLabel), findsNothing);
  });

  testWidgets('cancelling a parent lookup cannot open a late picker', (tester) async {
    final parent = Completer<String?>();
    var calls = 0;
    final picked = <String>[];
    await openDialog(
      tester,
      currentId: school.id,
      parentId: (_) async => ++calls == 1 ? 'parent' : parent.future,
      pickParent: (id) async {
        picked.add(id);
        return null;
      },
      save: (_, _) async {},
    );
    await tester.tap(find.text(parentLabel));
    await tester.pump();
    await tester.tap(find.text('キャンセル'));
    parent.complete('parent');
    await tester.pumpAndSettle();
    expect(picked, isEmpty);
  });

  testWidgets('parent cancellation preserves selection and busy disables duplicate picks', (tester) async {
    final pending = Completer<GoogleDriveFolder?>();
    var calls = 0;
    await openDialog(tester, currentId: school.id,
      parentId: (_) async => 'parent',
      pickParent: (_) { calls++; return pending.future; },
      save: (_, _) async {},
    );
    await tester.tap(find.text(parentLabel));
    await tester.pump();
    expect(tester.widget<OutlinedButton>(find.widgetWithText(OutlinedButton, parentLabel)).onPressed, isNull);
    expect(calls, 1);
    pending.complete(null);
    await tester.pumpAndSettle();
    expect(tester.widget<RadioGroup<String>>(find.byType(RadioGroup<String>)).groupValue, school.id);
  });

  testWidgets('a slow parent lookup does not block changing or saving the folder', (tester) async {
    final pending = Completer<String?>();
    final saved = <String?>[];
    await openDialog(
      tester,
      load: () async => [school, imported],
      parentId: (id) async => id == school.id ? pending.future : null,
      pickParent: (_) async => null,
      save: (id, commit) => commit(() async => saved.add(id)),
    );
    await tester.tap(folderOption(school.path));
    await tester.pump();
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, '保存')).onPressed, isNotNull);
    await tester.tap(folderOption(imported.path));
    await tester.pump();
    pending.complete('previous-parent');
    await tester.pumpAndSettle();
    expect(find.text(parentLabel), findsNothing);
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(saved, [imported.id]);
  });

  testWidgets('lists folders and confirms the selected ID', (tester) async {
    final saved = <String?>[];
    await openDialog(
      tester,
      save: (id, commit) => commit(() async => saved.add(id)),
    );
    expect(folderOption(school.path), findsOneWidget);
    await tester.tap(folderOption(school.path));
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(saved, [school.id]);
    expect(find.byType(DriveSaveFolderDialog), findsNothing);
  });

  testWidgets('restores the saved ID and can switch back to default', (
    tester,
  ) async {
    final saved = <String?>[];
    await openDialog(
      tester,
      currentId: school.id,
      save: (id, commit) => commit(() async => saved.add(id)),
    );
    expect(
      tester
          .widget<RadioGroup<String>>(find.byType(RadioGroup<String>))
          .groupValue,
      school.id,
    );
    await tester.tap(folderOption('既定（More Better Gakujo）'));
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(saved, [null]);
  });

  testWidgets('double create and immediate save taps wait for the new folder', (
    tester,
  ) async {
    final pending = Completer<GoogleDriveFolder>();
    final names = <String>[];
    final saved = <String?>[];
    await openDialog(
      tester,
      load: () async => [],
      create: (name) {
        names.add(name);
        return pending.future;
      },
      save: (id, commit) => commit(() async => saved.add(id)),
    );
    await tester.enterText(find.byType(TextField), 'Math');
    await tester.pump();
    await tester.tap(find.text('作成'));
    await tester.tap(find.text('作成'));
    await tester.tap(find.text('保存'));
    expect(names, ['Math']);
    expect(saved, isEmpty);
    await tester.pump();
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '保存'))
          .onPressed,
      isNull,
    );
    pending.complete(school);
    await tester.pumpAndSettle();
    expect(folderOption(school.path), findsOneWidget);
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(saved, [school.id]);
  });

  testWidgets(
    'picker cancel and rejection keep the saved selection and typed name; retry selects the imported ID',
    (tester) async {
      final pending = Completer<GoogleDriveFolder?>();
      var picks = 0;
      final saved = <String?>[];
      await openDialog(
        tester,
        currentId: school.id,
        pick: () async {
          switch (++picks) {
            case 1:
              return null;
            case 2:
              throw const GoogleDriveSaveFolderShared();
            default:
              return pending.future;
          }
        },
        save: (id, commit) => commit(() async => saved.add(id)),
      );
      String? selected() => tester
          .widget<RadioGroup<String>>(find.byType(RadioGroup<String>))
          .groupValue;
      await tester.enterText(find.byType(TextField), '入力中');
      await tester.tap(find.widgetWithText(TextButton, '変更'));
      await tester.pumpAndSettle();
      expect(selected(), school.id);
      expect(find.text('入力中'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, '変更'));
      await tester.pumpAndSettle();
      expect(find.text('自分の共有していないフォルダを選択'), findsOneWidget);
      expect(selected(), school.id);
      await tester.tap(find.widgetWithText(TextButton, '変更'));
      await tester.tap(find.widgetWithText(TextButton, '変更'));
      await tester.tap(find.text('保存'));
      await tester.pump();
      expect(picks, 3);
      expect(saved, isEmpty);
      pending.complete(imported);
      await tester.pumpAndSettle();
      expect(folderOption(imported.name), findsOneWidget);
      expect(selected(), imported.id);
      expect(saved, isEmpty);
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(saved, [imported.id]);
    },
  );

  testWidgets('closing the dialog discards a late picker result', (
    tester,
  ) async {
    final pending = Completer<GoogleDriveFolder?>();
    final saved = <String?>[];
    await openDialog(
      tester,
      pick: () => pending.future,
      save: (id, commit) => commit(() async => saved.add(id)),
    );
    await tester.tap(find.widgetWithText(TextButton, '変更'));
    await tester.pump();
    await tester.tap(find.text('キャンセル'));
    await tester.pumpAndSettle();
    pending.complete(imported);
    await tester.pump();
    expect(saved, isEmpty);
    expect(find.byType(DriveSaveFolderDialog), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final back in [false, true]) {
    for (final validating in [false, true]) {
      final exit = back ? 'Back' : 'Cancel';
      final phase = validating ? 'validation' : 'queue wait';
      testWidgets(
        '$exit during $phase discards the write and allows a fresh save',
        (tester) async {
          final queue = StorageOperationQueue();
          final upload = Completer<void>();
          final validation = Completer<void>();
          unawaited(queue.runExclusive(() => upload.future));
          final validated = <String?>[];
          final written = <String?>[];
          await openDialog(
            tester,
            save: (id, commit) => queue.runExclusive(() async {
              validated.add(id);
              await validation.future;
              await commit(() async => written.add(id));
            }),
          );
          await tester.tap(folderOption(school.path));
          await tester.tap(find.text('保存'));
          if (validating) upload.complete();
          await tester.pump();
          expect(validated, validating ? [school.id] : isEmpty);
          expect(
            tester
                .widget<TextButton>(find.widgetWithText(TextButton, 'キャンセル'))
                .onPressed,
            isNotNull,
          );
          if (back) {
            await tester.binding.handlePopRoute();
          } else {
            await tester.tap(find.text('キャンセル'));
          }
          // Let a response arrive while the popped route is still animating out.
          if (validating) validation.complete();
          await tester.pumpAndSettle();
          expect(find.byType(DriveSaveFolderDialog), findsNothing);
          expect(written, isEmpty);

          await tester.tap(find.text('開く'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('保存'));
          if (!validating) {
            upload.complete();
            validation.complete();
          }
          await tester.pumpAndSettle();
          expect(written, [null]);
          expect(find.byType(DriveSaveFolderDialog), findsNothing);
        },
      );
    }
  }

  testWidgets(
    'Back and Cancel are guarded as soon as writing starts and a failed write can be retried',
    (tester) async {
      final validated = Completer<void>();
      final write = Completer<void>();
      var writes = 0;
      await openDialog(
        tester,
        save: (id, commit) async {
          await validated.future;
          await commit(() async {
            if (++writes == 1) await write.future;
          });
        },
      );
      await tester.tap(find.text('保存'));
      await tester.pump();
      final cancel = find.widgetWithText(TextButton, 'キャンセル');
      final beforeCommit = tester.widget<TextButton>(cancel).onPressed!;
      validated.complete();
      await tester.idle();
      expect(writes, 1);
      beforeCommit();
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(tester.widget<TextButton>(cancel).onPressed, isNull);
      write.completeError(StateError('write failed'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextButton>(cancel).onPressed, isNotNull);
      expect(find.text('保存先を変更できませんでした'), findsOneWidget);
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(writes, 2);
      expect(find.byType(DriveSaveFolderDialog), findsNothing);
    },
  );

  testWidgets(
    'retries the list and failed confirmation without losing the imported selection',
    (tester) async {
      var loads = 0;
      final attempts = <String?>[];
      await openDialog(
        tester,
        load: () async {
          if (++loads == 1) throw StateError('offline');
          return [school];
        },
        pick: () async => imported,
        save: (id, commit) async {
          attempts.add(id);
          if (attempts.length == 1) throw const GoogleDriveSaveFolderMissing();
        },
      );
      await tester.tap(find.widgetWithText(TextButton, '変更'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('一覧を再読み込み'));
      await tester.pumpAndSettle();
      expect(folderOption(school.path), findsOneWidget);
      expect(folderOption(imported.name), findsOneWidget);
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(find.textContaining('現在のアカウントでは確認できません。保存先'), findsOneWidget);
      expect(find.byType(DriveSaveFolderDialog), findsOneWidget);
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(attempts, [imported.id, imported.id]);
      expect(find.byType(DriveSaveFolderDialog), findsNothing);
    },
  );
}
