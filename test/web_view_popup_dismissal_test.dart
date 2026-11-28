import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gakujo_theme/gakujo_theme.dart';
import 'package:morebettergakujo_flutter/src/web_view_popup_dismissal.dart';

void main() {
  testWidgets(
    'page presses dismiss menus and dropdowns through the navigator',
    (tester) async {
      final observer = WebViewPopupObserver();
      var selections = 0;
      await tester.pumpWidget(
        MaterialApp(
          navigatorObservers: [observer],
          home: Scaffold(
            body: Column(
              children: [
                GakujoPopupMenuButton<int>(
                  tooltip: 'Toolbar menu',
                  onSelected: (_) => selections++,
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 1, child: Text('Menu choice')),
                  ],
                ),
                GakujoDropdownButton<int>(
                  value: 1,
                  items: const [
                    DropdownMenuItem(value: 1, child: Text('First choice')),
                    DropdownMenuItem(value: 2, child: Text('Second choice')),
                  ],
                  onChanged: (_) => selections++,
                ),
              ],
            ),
          ),
        ),
      );

      await tester.tap(find.byTooltip('Toolbar menu'));
      await tester.pumpAndSettle();
      expect(find.text('Menu choice'), findsOneWidget);
      observer.onPagePointerDown();
      await tester.pumpAndSettle();
      expect(find.text('Menu choice'), findsNothing);

      await tester.tap(find.text('First choice'));
      await tester.pumpAndSettle();
      expect(find.text('Second choice'), findsOneWidget);
      observer.onPagePointerDown();
      await tester.pumpAndSettle();
      expect(find.text('Second choice'), findsNothing);
      expect(selections, 0);
    },
  );

  testWidgets('page presses leave dialogs and pushed pages in place', (
    tester,
  ) async {
    final observer = WebViewPopupObserver();
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        navigatorObservers: [observer],
        home: const Scaffold(body: Text('Page')),
      ),
    );

    unawaited(
      navigator.currentState!.push<void>(
        MaterialPageRoute(
          builder: (_) => const Scaffold(body: Text('Pushed page')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    observer.onPagePointerDown();
    await tester.pumpAndSettle();
    expect(find.text('Pushed page'), findsOneWidget);

    unawaited(
      showDialog<void>(
        context: tester.element(find.text('Pushed page')),
        barrierColor: Colors.transparent,
        builder: (_) => const AlertDialog(title: Text('Dialog')),
      ),
    );
    await tester.pumpAndSettle();
    observer.onPagePointerDown();
    await tester.pumpAndSettle();
    expect(find.text('Dialog'), findsOneWidget);
  });
}
