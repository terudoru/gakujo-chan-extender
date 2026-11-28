import 'package:animations/animations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gakujo_theme/gakujo_theme.dart';

void main() {
  test('shares the neutral scheme, toolbar border and caller typography', () {
    final theme = gakujoTheme(
      platform: TargetPlatform.windows,
      fontFamily: 'Preview',
      fontFamilyFallback: const ['Fallback'],
    );
    expect(theme.colorScheme.primary, const Color(0xff276749));
    expect(theme.appBarTheme.backgroundColor, theme.colorScheme.surface);
    expect(
      theme.appBarTheme.shape,
      Border(bottom: BorderSide(color: theme.colorScheme.outlineVariant)),
    );
    expect(theme.visualDensity, VisualDensity.compact);
    expect(
      theme.dialogTheme.constraints,
      const BoxConstraints(minWidth: 280, maxWidth: 560),
    );
    expect(
      theme.chipTheme.selectedColor,
      theme.colorScheme.surfaceContainerHigh,
    );
    expect(theme.textTheme.bodyMedium!.fontFamily, 'Preview');
    expect(theme.textTheme.bodyMedium!.fontFamilyFallback, ['Fallback']);
    expect(
      gakujoTheme(platform: TargetPlatform.android).visualDensity,
      ThemeData().visualDensity,
    );
  });

  for (final reduceMotion in [false, true]) {
    testWidgets('page and dialog motion with disableAnimations=$reduceMotion', (
      tester,
    ) async {
      late MaterialPageRoute<void> page;
      ModalRoute<String>? dialog;
      String? result;
      await tester.pumpWidget(
        MaterialApp(
          theme: gakujoTheme(platform: TargetPlatform.windows),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(disableAnimations: reduceMotion),
            child: Builder(
              builder: (context) => gakujoMotionBuilder(context, child),
            ),
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => Column(
                children: [
                  TextButton(
                    onPressed: () {
                      page = MaterialPageRoute<void>(
                        builder: (_) => const Scaffold(body: Text('Page')),
                      );
                      Navigator.of(context).push(page);
                    },
                    child: const Text('Open page'),
                  ),
                  TextButton(
                    onPressed: () async {
                      result = await showGakujoDialog<String>(
                        context: context,
                        barrierDismissible: false,
                        requestFocus: true,
                        builder: (context) {
                          dialog = ModalRoute.of<String>(context);
                          return AlertDialog(
                            content: const TextField(autofocus: true),
                            actions: [
                              TextButton(
                                onPressed: () =>
                                    Navigator.pop(context, 'saved'),
                                child: const Text('Save'),
                              ),
                            ],
                          );
                        },
                      );
                    },
                    child: const Text('Open dialog'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open page'));
      await tester.pump();
      expect(
        page.transitionDuration,
        reduceMotion ? Duration.zero : const Duration(milliseconds: 220),
      );
      expect(page.reverseTransitionDuration, page.transitionDuration);
      expect(
        find.byType(SharedAxisTransition),
        reduceMotion ? findsNothing : findsWidgets,
      );
      await tester.pumpAndSettle();
      page.navigator!.pop();
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open dialog'));
      await tester.pump();
      expect(
        find.byType(FadeScaleTransition),
        reduceMotion ? findsNothing : findsOneWidget,
      );
      expect(
        dialog!.transitionDuration,
        reduceMotion ? Duration.zero : const Duration(milliseconds: 180),
      );
      expect(dialog!.traversalEdgeBehavior, TraversalEdgeBehavior.closedLoop);
      await tester.pumpAndSettle();
      expect(tester.testTextInput.hasAnyClients, isTrue);
      await tester.tapAt(const Offset(10, 300));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(result, 'saved');
    });
  }
}
