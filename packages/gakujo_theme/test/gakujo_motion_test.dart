import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gakujo_theme/gakujo_theme.dart';

void main() {
  Future<void> pump(
    WidgetTester tester, {
    required bool visible,
    bool reducedMotion = false,
  }) => tester.pumpWidget(
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reducedMotion),
        child: Center(
          child: GakujoReveal(
            child: visible
                ? const SizedBox(width: 100, height: 80, child: Text('内容'))
                : null,
          ),
        ),
      ),
    ),
  );

  double height(WidgetTester tester) =>
      tester.getSize(find.byType(GakujoReveal)).height;

  testWidgets('a reveal grows, then drops its child after closing', (
    tester,
  ) async {
    await pump(tester, visible: false);
    expect(height(tester), 0);

    await pump(tester, visible: true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(height(tester), inExclusiveRange(0, 80));
    await tester.pumpAndSettle();
    expect(height(tester), 80);

    await pump(tester, visible: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.text('内容'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('内容'), findsNothing);
  });

  testWidgets('a reveal reopened while closing keeps its child', (
    tester,
  ) async {
    await pump(tester, visible: true);
    await pump(tester, visible: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    await pump(tester, visible: true);
    await tester.pumpAndSettle();
    expect(height(tester), 80);
  });

  testWidgets('reduced motion skips both transitions', (tester) async {
    await pump(tester, visible: false, reducedMotion: true);
    await pump(tester, visible: true, reducedMotion: true);
    expect(height(tester), 80);
    await pump(tester, visible: false, reducedMotion: true);
    expect(find.text('内容'), findsNothing);
  });
}
