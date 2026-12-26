import 'dart:ui' show PointerDeviceKind;

import 'package:animations/animations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gakujo_theme/gakujo_theme.dart';

void main() {
  for (final behavior in [null, ...SnackBarBehavior.values]) {
    testWidgets('frosted snackbar supports behavior $behavior', (tester) async {
      final messenger = GlobalKey<ScaffoldMessengerState>();
      await tester.pumpWidget(
        MaterialApp(
          scaffoldMessengerKey: messenger,
          theme: ThemeData(
            snackBarTheme: SnackBarThemeData(behavior: behavior),
            extensions: const [GakujoSurfaceTheme(frostedOverlays: true)],
          ),
          home: const Scaffold(body: SizedBox.expand()),
        ),
      );
      messenger.currentState!.showSnackBar(
        const GakujoSnackBar(content: Text('Saved')),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Saved'), findsOneWidget);
      final inner = tester.widget<SnackBar>(find.byType(SnackBar));
      expect(inner.behavior, behavior ?? SnackBarBehavior.fixed);
      expect(
        inner.margin,
        behavior == SnackBarBehavior.floating ? EdgeInsets.zero : null,
      );
      expect(find.byType(GakujoFrostedSurface), findsOneWidget);
      expect(find.byType(ClipRRect), findsOneWidget);
    });
  }

  for (final (brightness, buildTheme) in [
    (Brightness.light, gakujoTheme),
    (Brightness.dark, gakujoDarkTheme),
  ]) {
    test('${brightness.name} surfaces meet AA over both backdrops', () {
      final theme = buildTheme(
        platform: TargetPlatform.windows,
        windowBackdrop: true,
      );
      expect(theme.brightness, brightness);
      final colors = theme.colorScheme;
      final tooltip = theme.tooltipTheme.decoration! as BoxDecoration;

      expect(theme.scaffoldBackgroundColor, colors.surface);
      expect(
        theme.appBarTheme.backgroundColor,
        brightness == Brightness.dark
            ? colors.surfaceContainerLow
            : colors.surface,
      );
      expect(
        theme.extension<GakujoSurfaceTheme>()!.frostedChrome,
        brightness == Brightness.light,
      );
      for (final background in [
        colors.surface.withValues(alpha: .85),
        theme.dialogTheme.backgroundColor!,
        theme.popupMenuTheme.color!,
        tooltip.color!,
      ]) {
        expect(background.a, lessThan(1));
        _expectAA(colors.onSurface, background);
        _expectAA(colors.onSurfaceVariant, background);
        _expectAA(theme.disabledColor, background);
        _expectAA(colors.primary, background);
      }
      _expectAA(colors.onSurfaceVariant, colors.surfaceContainerHighest);
      _expectAA(
        colors.primary,
        Color.alphaBlend(colors.primary.withValues(alpha: .12), colors.surface),
      );
      _expectAA(colors.onSurface, theme.snackBarTheme.backgroundColor!);
      _expectAA(colors.primary, theme.snackBarTheme.backgroundColor!);
      expect(theme.snackBarTheme.behavior, SnackBarBehavior.floating);
      expect(theme.snackBarTheme.insetPadding, const EdgeInsets.all(16));

      final linux = buildTheme(
        platform: TargetPlatform.linux,
        windowBackdrop: true,
      );
      expect(linux.extension<GakujoSurfaceTheme>()!.windowBackdrop, isFalse);
      expect(linux.extension<GakujoSurfaceTheme>()!.frostedOverlays, isFalse);
      expect(linux.scaffoldBackgroundColor.a, 1);
      final plain = buildTheme(platform: TargetPlatform.windows);
      expect(plain.scaffoldBackgroundColor.a, 1);
    });
  }

  testWidgets('dark primary controls preserve foreground contrast', (
    tester,
  ) async {
    final theme = gakujoDarkTheme(platform: TargetPlatform.windows);
    final colors = theme.colorScheme;
    const button = FilledButton(onPressed: _noop, child: Text('Save'));
    await tester.pumpWidget(MaterialApp(theme: theme, home: button));
    final defaults = button.defaultStyleOf(
      tester.element(find.byWidget(button)),
    );
    final style = theme.filledButtonTheme.style!;
    const enabled = <WidgetState>{};
    const selected = {WidgetState.selected};
    _expectAA(
      style.foregroundColor?.resolve(enabled) ??
          defaults.foregroundColor!.resolve(enabled)!,
      style.backgroundColor?.resolve(enabled) ??
          defaults.backgroundColor!.resolve(enabled)!,
    );
    _expectAA(
      theme.checkboxTheme.checkColor?.resolve(selected) ?? colors.onPrimary,
      theme.checkboxTheme.fillColor?.resolve(selected) ?? colors.primary,
    );
    _expectContrast(
      theme.switchTheme.thumbColor?.resolve(selected) ?? colors.onPrimary,
      theme.switchTheme.trackColor?.resolve(selected) ?? colors.primary,
      3,
    );
  });

  test('dark match, chip and snackbar colors are distinguishable', () {
    final theme = gakujoDarkTheme(platform: TargetPlatform.windows);
    final colors = theme.colorScheme;
    final match = gakujoSearchMatchColor(colors);
    expect(match, colors.primaryContainer);
    _expectContrast(match, colors.surface, 2);
    _expectAA(colors.onPrimaryContainer, match);

    final chip = theme.chipTheme;
    final chipFill = chip.selectedColor!;
    expect(chipFill, colors.primaryContainer);
    expect(chip.showCheckmark, isTrue);
    _expectAA(chip.checkmarkColor!, chipFill);
    _expectAA(chip.labelStyle?.color ?? colors.onSurfaceVariant, chipFill);
    final chipBorder = WidgetStateProperty.resolveAs<BorderSide?>(chip.side, {
      WidgetState.selected,
    });
    _expectContrast(chipBorder!.color, chipFill, 3);

    final snack = theme.snackBarTheme;
    final snackFill = snack.backgroundColor!;
    expect(snackFill, colors.surfaceContainerHigh);
    final snackBorder = (snack.shape! as OutlinedBorder).side.color;
    _expectContrast(snackBorder, snackFill, 3);
    _expectContrast(snackBorder, colors.surface, 3);
    _expectAA(snack.contentTextStyle!.color!, snackFill);
    _expectAA(snack.actionTextColor!, snackFill);
  });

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

  testWidgets('popup rows share one backdrop and keep their actions', (
    tester,
  ) async {
    int? selection;
    await tester.pumpWidget(
      MaterialApp(
        theme: gakujoTheme(platform: TargetPlatform.windows),
        home: Scaffold(
          body: GakujoPopupMenuButton<int>(
            child: const Text('Open options'),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 1, child: Text('First option')),
              PopupMenuItem(
                value: 2,
                enabled: false,
                child: Text('Unavailable'),
              ),
              PopupMenuItem(value: 3, child: Text('Last option')),
            ],
            onSelected: (value) => selection = value,
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open options'));
    await tester.pumpAndSettle();
    final backdrop = find.byType(BackdropFilter);
    expect(backdrop, findsOneWidget);
    for (final option in ['First option', 'Unavailable', 'Last option']) {
      final label = find.text(option);
      expect(find.descendant(of: backdrop, matching: label), findsOneWidget);
      final row = find.ancestor(of: label, matching: find.byType(InkWell));
      expect(
        tester.widget<InkWell>(row).borderRadius,
        BorderRadius.circular(10),
      );
      expect(Theme.of(tester.element(label)).hoverColor.a, closeTo(.07, .001));
    }
    await tester.tap(find.text('Unavailable'));
    await tester.pumpAndSettle();
    expect(backdrop, findsOneWidget);
    expect(selection, isNull);
    await tester.tap(find.text('Last option'));
    await tester.pumpAndSettle();
    expect(backdrop, findsNothing);
    expect(selection, 3);
  });

  testWidgets('a menu moves together with its rows', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: gakujoTheme(platform: TargetPlatform.windows),
        home: Scaffold(
          body: GakujoPopupMenuButton<int>(
            child: const Text('Open options'),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 1, child: Text('Option')),
            ],
          ),
        ),
      ),
    );
    final option = find.text('Option');
    double opacity() => tester
        .widgetList<FadeTransition>(
          find.ancestor(of: option, matching: find.byType(FadeTransition)),
        )
        .fold(1, (value, fade) => value * fade.opacity.value);
    double width() => tester.getRect(find.byType(BackdropFilter)).width;

    await tester.tap(find.text('Open options'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    final opening = width();
    expect(opacity(), inExclusiveRange(0, 1));
    await tester.pumpAndSettle();
    expect(opacity(), 1);
    expect(opening, inExclusiveRange(width() * .9, width()));

    await tester.tapAt(const Offset(700, 500));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(opacity(), inExclusiveRange(0, 1));
    await tester.pumpAndSettle();
    expect(option, findsNothing);
  });

  testWidgets('popup focus highlight follows the opening input', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: gakujoTheme(platform: TargetPlatform.windows),
        home: Scaffold(
          body: GakujoPopupMenuButton<int>(
            tooltip: 'Options',
            itemBuilder: (_) => const [
              PopupMenuItem(value: 1, child: Text('First option')),
              PopupMenuItem(value: 2, child: Text('Second option')),
            ],
          ),
        ),
      ),
    );

    final trigger = find.byTooltip('Options');
    final first = find.text('First option');
    final surface = find.byType(BackdropFilter);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    final ink = Theme.of(tester.element(trigger)).colorScheme.onSurface
        .withAlpha(18);
    final focusPaint = paints
      ..rrect()
      ..rrect(color: ink);
    await tester.tap(trigger, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(first, findsOneWidget);
    Focus.of(tester.element(first)).requestFocus();
    await tester.pumpAndSettle();
    expect(Focus.of(tester.element(first)).hasPrimaryFocus, isTrue);
    expect(surface, isNot(focusPaint));

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(Focus.of(tester.element(first)).hasPrimaryFocus, isTrue);
    expect(surface, focusPaint);
  });

  testWidgets(
    'frosted dropdown keeps the selected item and keyboard selection',
    (tester) async {
      int? selection;
      const field = ValueKey('dropdown');
      await tester.pumpWidget(
        MaterialApp(
          theme: gakujoTheme(platform: TargetPlatform.windows),
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 250,
                child: GakujoDropdownButtonFormField<int>(
                  key: field,
                  initialValue: 2,
                  decoration: const InputDecoration(labelText: 'Choices'),
                  onChanged: (value) => selection = value,
                  items: [
                    const DropdownMenuItem(value: 1, child: Text('First')),
                    const DropdownMenuItem(value: 2, child: Text('Second')),
                    const DropdownMenuItem(value: 3, child: Text('Third')),
                    for (var value = 4; value <= 20; value++)
                      DropdownMenuItem(
                        value: value,
                        child: Text('Option $value'),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(field));
      await tester.pumpAndSettle();
      final backdrop = find.byType(BackdropFilter);
      expect(backdrop, findsOneWidget);
      final viewport = find.ancestor(
        of: backdrop,
        matching: find.byType(SingleChildScrollView),
      );
      final bounds = tester.getRect(viewport);
      expect(
        bounds.top,
        greaterThanOrEqualTo(tester.getBottomLeft(find.byKey(field)).dy),
      );
      expect(bounds.width, 250);
      expect(bounds.height, inInclusiveRange(40, 320));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(selection, 3);
      expect(find.byType(BackdropFilter), findsNothing);
      expect(find.text('Third'), findsOneWidget);
    },
  );

  testWidgets('dropdowns open at once with reduced motion', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: gakujoTheme(platform: TargetPlatform.windows),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: Scaffold(
          body: GakujoDropdownButton<int>(
            value: 1,
            items: const [
              DropdownMenuItem(value: 1, child: Text('First')),
              DropdownMenuItem(value: 2, child: Text('Second')),
            ],
            onChanged: (_) {},
          ),
        ),
      ),
    );
    await tester.tap(find.text('First'));
    await tester.pump();
    final route = ModalRoute.of(tester.element(find.text('Second')))!;
    expect(route.transitionDuration, Duration.zero);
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

void _expectAA(Color foreground, Color surface) {
  for (final backdrop in [Colors.black, Colors.white]) {
    final background = Color.alphaBlend(surface, backdrop);
    _expectContrast(foreground, background, 4.5);
  }
}

void _expectContrast(Color foreground, Color background, double minimum) {
  final light = [
    Color.alphaBlend(foreground, background).computeLuminance(),
    background.computeLuminance(),
  ]..sort();
  expect(
    (light.last + .05) / (light.first + .05),
    greaterThanOrEqualTo(minimum),
    reason:
        '${foreground.toARGB32().toRadixString(16)} on ${background.toARGB32().toRadixString(16)}',
  );
}

void _noop() {}
