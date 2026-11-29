import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gakujo_theme/gakujo_theme.dart';
import 'package:morebettergakujo_flutter/src/gakujo_web_app.dart';

void main() {
  testWidgets('phone toolbar targets and editor use touch dimensions', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GakujoNavigationActions(
            canGoBack: true,
            canGoForward: true,
            onBack: () {},
            onForward: () {},
          ),
        ),
      ),
    );
    for (final target in find.byType(GakujoIconButton).evaluate()) {
      expect(tester.getSize(find.byWidget(target.widget)), const Size(48, 48));
    }
    await tester.pumpWidget(
      MaterialApp(
        home: GakujoToolbarLayoutEditor(
          initialLayout: GakujoToolbarLayout.defaults(),
          onSave: (_) async => true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(AppBar), findsOneWidget);
    expect(tester.getSize(find.byType(Dialog)), const Size(393, 852));
    for (final tile in tester.widgetList<ListTile>(find.byType(ListTile))) {
      expect(tile.minTileHeight, 48);
    }
  });
}
