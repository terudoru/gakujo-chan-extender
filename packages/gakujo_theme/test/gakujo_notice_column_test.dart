import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gakujo_theme/gakujo_theme.dart';

void main() {
  Future<void> show(
    WidgetTester tester,
    List<String> items, {
    bool animateSize = true,
    bool reducedMotion = false,
  }) => tester.pumpWidget(
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reducedMotion),
        child: Align(
          alignment: Alignment.topLeft,
          child: GakujoNoticeColumn<String>(
            items: items,
            animateSize: animateSize,
            frameBuilder: (_, column) =>
                SizedBox(key: const Key('frame'), width: 200, child: column),
            itemBuilder: (_, item) => SizedBox(height: 50, child: Text(item)),
          ),
        ),
      ),
    ),
  );

  final frame = find.byKey(const Key('frame'));
  double opacity(WidgetTester tester, String item) => tester
      .widget<FadeTransition>(
        find
            .ancestor(
              of: find.text(item),
              matching: find.byType(FadeTransition),
            )
            .first,
      )
      .opacity
      .value;

  testWidgets('a notice eases in and pushes the older one down', (
    tester,
  ) async {
    await show(tester, const []);
    expect(frame, findsNothing);

    await show(tester, const ['a']);
    expect(opacity(tester, 'a'), 0);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(opacity(tester, 'a'), inExclusiveRange(0, 1));
    expect(tester.getSize(frame).height, inExclusiveRange(0, 50));
    await tester.pumpAndSettle();
    expect(tester.getSize(frame).height, 50);

    await show(tester, const ['b', 'a']);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(tester.getTopLeft(find.text('a')).dy, inExclusiveRange(0, 50));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('a')).dy, 50);
  });

  testWidgets('a closed notice fades out in place, then is gone', (
    tester,
  ) async {
    await show(tester, const ['a', 'b', 'c']);
    // Notices that were already there do not replay their entrance.
    expect(opacity(tester, 'b'), 1);

    await show(tester, const ['a', 'c']);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(opacity(tester, 'b'), inExclusiveRange(0, 1));
    expect(find.text('b').hitTestable(), findsNothing);
    expect(tester.getTopLeft(find.text('c')).dy, inExclusiveRange(50, 100));

    // A second change keeps the first one leaving.
    await show(tester, const ['d', 'a', 'c']);
    await tester.pumpAndSettle();
    expect(find.text('b'), findsNothing);
    expect(tester.getTopLeft(find.text('d')).dy, 0);
    expect(tester.getTopLeft(find.text('c')).dy, 100);

    await show(tester, const []);
    await tester.pumpAndSettle();
    expect(frame, findsNothing);
  });

  testWidgets('a notice closed before its first frame leaves at once', (
    tester,
  ) async {
    await show(tester, const []);
    await show(tester, const ['a']);
    await show(tester, const []);
    expect(find.text('a'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a fixed size only fades', (tester) async {
    await show(tester, const [], animateSize: false);
    await show(tester, const ['a'], animateSize: false);
    expect(tester.getSize(frame).height, 50);
    await tester.pumpAndSettle();
    await show(tester, const [], animateSize: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(tester.getSize(frame).height, 50);
    await tester.pumpAndSettle();
    expect(frame, findsNothing);
  });

  testWidgets('reduced motion shows and hides at once', (tester) async {
    await show(tester, const [], reducedMotion: true);
    await show(tester, const ['a'], reducedMotion: true);
    expect(opacity(tester, 'a'), 1);
    expect(tester.getSize(frame).height, 50);
    await show(tester, const [], reducedMotion: true);
    expect(frame, findsNothing);
  });
}
