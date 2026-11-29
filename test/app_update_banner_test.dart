import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gakujo_theme/gakujo_theme.dart';
import 'package:morebettergakujo_flutter/src/widgets/app_update_banner.dart';

void main() {
  for (final scale in [1.0, 1.5]) {
    for (final width in [320.0, 1280.0]) {
      testWidgets('compact banner at width $width and scale $scale', (
        tester,
      ) async {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        var opened = false;
        var dismissed = false;
        await tester.pumpWidget(
          MaterialApp(
            theme: gakujoTheme(platform: TargetPlatform.android),
            home: MediaQuery(
              data: MediaQueryData(
                size: Size(width, 800),
                textScaler: TextScaler.linear(scale),
              ),
              child: Scaffold(
                body: Column(
                  children: [
                    AppUpdateBanner(
                      latestVersion: '0.76.0',
                      currentVersion: '0.75.0',
                      onOpen: () => opened = true,
                      onDismiss: () => dismissed = true,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        final height = tester.getSize(find.byType(AppUpdateBanner)).height;
        if (scale == 1) expect(height, width < 600 ? 52 : 32);
        expect(height, greaterThanOrEqualTo(32));
        final details = find.text(width < 600 ? '詳細' : '更新内容を見る');
        if (width < 600) {
          final buttons = find.byWidgetPredicate(
            (widget) => widget is FilledButton || widget is IconButton,
          );
          expect(buttons, findsNWidgets(2));
          for (final button in buttons.evaluate()) {
            final size = tester.getSize(find.byWidget(button.widget));
            expect(size.width, greaterThanOrEqualTo(48));
            expect(size.height, greaterThanOrEqualTo(48));
          }
          expect(
            tester.getTopLeft(buttons.last).dx -
                tester.getTopRight(buttons.first).dx,
            8,
          );
          final label = tester.widget<Text>(find.text('アップデート 0.76.0'));
          expect(label.maxLines, scale > 1 ? 2 : 1);
          expect(label.style?.fontSize, 14);
          final action = tester.widget<FilledButton>(buttons.first);
          expect(
            action.style!.backgroundColor!.resolve({}),
            const Color(0xff276749),
          );
          expect(action.style!.foregroundColor!.resolve({}), Colors.white);
        }
        await tester.tap(details);
        await tester.tap(
          width < 600 ? find.byTooltip('閉じる') : find.text('閉じる'),
        );
        expect(opened, isTrue);
        expect(dismissed, isTrue);
      });
    }
  }
}
