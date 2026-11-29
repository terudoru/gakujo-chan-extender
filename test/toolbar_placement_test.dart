import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/gakujo_web_app.dart';

void main() {
  testWidgets(
    'bar reorder persists multiple spacers and remains usable at narrow widths',
    (tester) async {
      final directory = Directory.systemTemp.createTempSync(
        'toolbar-placement',
      );
      addTearDown(() => directory.delete(recursive: true));
      final store = GakujoToolbarLinksStore(directory: directory);
      var layout = GakujoToolbarLayout(
        toolbar: ['reload', 'spacer', 'settings', 'spacer', 'menu'],
        menu: [],
        links: {},
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 48,
              child: GakujoCustomToolbar(
                items: layout.toolbar,
                widthOf: (id) => id == 'spacer' ? 0 : 40,
                itemBuilder: (id) => Text(id),
                onReorder: (items) async {
                  layout = GakujoToolbarLayout(
                    toolbar: items,
                    menu: [],
                    links: {},
                  );

                  return true;
                },
              ),
            ),
          ),
        ),
      );
      await tester.longPress(find.byType(GakujoCustomToolbar));
      await tester.pumpAndSettle();
      expect(find.byType(ReorderableListView), findsOneWidget);
      final list = tester.widget<ReorderableListView>(
        find.byType(ReorderableListView),
      );
      list.onReorderItem!(0, 4);
      await tester.pumpAndSettle();
      expect(find.byType(ReorderableDragStartListener), findsNWidgets(5));
      await tester.runAsync(() async {
        await tester.tap(find.byType(TextButton));
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await tester.pumpAndSettle();
      await tester.runAsync(() => store.saveLayout(layout));
      expect((await tester.runAsync(store.loadLayout))!.toolbar, [
        'spacer',
        'settings',
        'spacer',
        'menu',
        'reload',
      ]);
      expect(find.byType(ReorderableListView), findsNothing);
      tester.view.physicalSize = const Size(180, 400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpAndSettle();
      await tester.longPress(find.byType(GakujoCustomToolbar));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
}
