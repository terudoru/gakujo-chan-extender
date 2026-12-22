import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/widgets/settings_card.dart';
import 'package:morebettergakujo_flutter/src/widgets/settings_search.dart';
import 'package:morebettergakujo_flutter/src/widgets/settings_sections.dart';
import 'package:morebettergakujo_flutter/src/widgets/settings_segments.dart';

void main() {
  late int value;

  Future<void> pumpGroup(
    WidgetTester tester, {
    required double width,
    String Function(int)? labelFor,
    bool reducedMotion = false,
  }) {
    value = 1;
    return tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reducedMotion),
          child: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: width,
                child: StatefulBuilder(
                  builder: (_, setState) => SettingsRadioGroup<int>(
                    groupValue: value,
                    values: const [1, 6, 24],
                    labelFor: labelFor ?? (value) => '$value時間',
                    onChanged: (next) => setState(() => value = next!),
                    heading: '間隔',
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  double thumb(WidgetTester tester) =>
      tester.getTopLeft(find.byType(FractionallySizedBox)).dx;

  testWidgets('short choices sit beside the label and slide on a tap', (
    tester,
  ) async {
    await pumpGroup(tester, width: 600);
    expect(
      tester.getCenter(find.text('間隔')).dy,
      closeTo(tester.getCenter(find.text('6時間')).dy, 1),
    );
    final start = thumb(tester);

    await tester.tap(find.text('24時間'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(value, 24);
    final midway = thumb(tester);
    await tester.pumpAndSettle();
    expect(midway, inExclusiveRange(start, thumb(tester)));
  });

  testWidgets('arrow keys move between the choices', (tester) async {
    await pumpGroup(tester, width: 600);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(value, 6);
  });

  testWidgets('reduced motion moves the thumb at once', (tester) async {
    await pumpGroup(tester, width: 600, reducedMotion: true);
    await tester.tap(find.text('24時間'));
    await tester.pump();
    final moved = thumb(tester);
    await tester.pumpAndSettle();
    expect(moved, thumb(tester));
  });

  testWidgets('a narrow card stacks the choices, long ones become a list', (
    tester,
  ) async {
    await pumpGroup(tester, width: 270);
    expect(find.byType(SettingsSegments<int>), findsOneWidget);
    expect(
      tester.getBottomLeft(find.text('間隔')).dy,
      lessThan(tester.getTopLeft(find.text('6時間')).dy),
    );

    await pumpGroup(
      tester,
      width: 270,
      labelFor: (value) => '$value時間ごとに指定フォルダへ保存',
    );
    expect(find.byType(RadioListTile<int>), findsNWidgets(3));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a break starts a new card', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SettingsSearchColumn.cards(
            children: [
              Text('一'),
              Text('二'),
              settingsCardBreak,
              settingsCardBreak,
              Text('三'),
            ],
          ),
        ),
      ),
    );
    final cards = find.byType(SettingsCard);
    expect(cards, findsNWidgets(2));
    expect(
      find.descendant(of: cards.first, matching: find.text('二')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: cards.last, matching: find.text('三')),
      findsOneWidget,
    );
  });
}
