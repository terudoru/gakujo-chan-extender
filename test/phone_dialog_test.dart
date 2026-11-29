import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/gakujo_notification_history.dart';
import 'package:morebettergakujo_flutter/src/widgets/notification_history_dialog.dart';
import 'package:morebettergakujo_flutter/src/widgets/phone_dialog.dart';

void main() {
  for (final platform in [
    TargetPlatform.android,
    TargetPlatform.iOS,
    TargetPlatform.windows,
    TargetPlatform.macOS,
    TargetPlatform.linux,
  ]) {
    testWidgets('compact notification history respects $platform', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(393, 852);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final activeAccount = ValueNotifier<String?>(null);
      addTearDown(activeAccount.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: platform),
          home: Scaffold(
            body: NotificationHistoryDialog(
              account: null,
              activeAccount: activeAccount,
              entries: Future.value([]),
              targetUrl: (_) => null,
            ),
          ),
        ),
      );
      final touch =
          platform == TargetPlatform.android || platform == TargetPlatform.iOS;
      expect(find.byType(AppBar), touch ? findsOneWidget : findsNothing);
      if (touch) {
        expect(
          tester.getSize(find.byType(IconButton)).height,
          greaterThanOrEqualTo(48),
        );
        expect(find.byTooltip('閉じる'), findsOneWidget);
      }
    });
  }

  testWidgets('signed-out phone history fills the route and opens login', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 24, bottom: 24);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPadding);
    final active = ValueNotifier<String?>(null);
    addTearDown(active.dispose);
    var openedLogin = false;

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.android),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showGakujoPhoneDialog<void>(
                context: context,
                builder: (_) => NotificationHistoryDialog(
                  account: null,
                  activeAccount: active,
                  entries: Future.value([]),
                  targetUrl: (_) => null,
                  onLogin: () => openedLogin = true,
                ),
              ),
              child: const Text('履歴を開く'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('履歴を開く'));
    await tester.pumpAndSettle();
    final dialog = find.descendant(
      of: find.byType(PhoneDialog),
      matching: find.byType(Scaffold),
    );
    expect(tester.getRect(dialog), const Rect.fromLTWH(0, 0, 393, 852));
    final login = find.widgetWithText(FilledButton, 'ログイン画面を開く');
    expect(tester.getSize(login).height, greaterThanOrEqualTo(48));
    expect(tester.getCenter(login).dy, inInclusiveRange(426, 536));
    await tester.tap(login);
    await tester.pumpAndSettle();
    expect(openedLogin, isTrue);
    expect(dialog, findsNothing);
  });

  testWidgets('existing dialogs stay full screen on narrow desktop', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.windows),
        home: const PhoneDialog(title: Text('Title'), content: Text('Body')),
      ),
    );
    expect(find.byIcon(Icons.close), findsOneWidget);
    expect(find.byType(AppBar), findsOneWidget);
  });

  testWidgets('phone notification history filters and sorts from the app bar', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final account = ValueNotifier<String?>('test');
    addTearDown(account.dispose);
    final entries = Future.value([
      GakujoNotificationHistoryEntry(
        title: 'New notice',
        body: 'Lecture notes',
        postedAt: DateTime(2026, 11, 28),
      ),
      GakujoNotificationHistoryEntry(
        title: 'Old notice',
        body: 'Deadline reminder',
        postedAt: DateTime(2026, 11, 27),
      ),
    ]);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.android),
        home: NotificationHistoryDialog(
          account: account.value,
          activeAccount: account,
          entries: entries,
          targetUrl: (_) => null,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final appBar = find.byType(AppBar);
    final field = find.descendant(of: appBar, matching: find.byType(TextField));
    final oldNotice = find.text('Old notice');
    final newNotice = find.text('New notice');
    expect(
      tester.getTopLeft(newNotice).dy,
      lessThan(tester.getTopLeft(oldNotice).dy),
    );
    await tester.tap(find.text('新しい順'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('古い順').last);
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(oldNotice).dy,
      lessThan(tester.getTopLeft(newNotice).dy),
    );
    await tester.enterText(field, 'deadline');
    await tester.pumpAndSettle();
    expect(oldNotice, findsOneWidget);
    expect(newNotice, findsNothing);
  });
}
