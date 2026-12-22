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
    final login = find.widgetWithText(FilledButton, 'ログイン画面');
    expect(tester.getSize(login).height, greaterThanOrEqualTo(48));
    expect(tester.getCenter(login).dy, inInclusiveRange(426, 536));
    await tester.tap(login);
    await tester.pumpAndSettle();
    expect(openedLogin, isTrue);
    expect(dialog, findsNothing);
  });

  testWidgets(
    'signed-out notification history offers the login page on desktop',
    (tester) async {
      final active = ValueNotifier<String?>(null);
      addTearDown(active.dispose);
      var openedLogin = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: TargetPlatform.windows),
          home: Builder(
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
      );
      await tester.tap(find.text('履歴を開く'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'ログイン画面'));
      await tester.pumpAndSettle();
      expect(openedLogin, isTrue);
      expect(find.byType(NotificationHistoryDialog), findsNothing);
    },
  );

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

  testWidgets('changing history filters starts at the first result', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 580);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final account = ValueNotifier<String?>('test');
    addTearDown(account.dispose);
    final entries = List.generate(
      60,
      (i) => GakujoNotificationHistoryEntry(
        title: '通知 $i',
        body: i.isEven ? '講義' : '課題',
        postedAt: DateTime(2026, 12, 1).subtract(Duration(minutes: i)),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.iOS),
        home: NotificationHistoryDialog(
          account: account.value,
          activeAccount: account,
          entries: Future.value(entries),
          targetUrl: (_) => null,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final list = find.byType(ListView);
    await tester.drag(list, const Offset(0, -800));
    await tester.pumpAndSettle();
    expect(find.text('通知 0').hitTestable(), findsNothing);

    await tester.enterText(find.byType(TextField), '講義');
    await tester.pumpAndSettle();
    expect(find.text('通知 0').hitTestable(), findsOneWidget);
    await tester.drag(list, const Offset(0, -800));
    await tester.pumpAndSettle();
    await tester.tap(find.text('新しい順'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('古い順').last);
    await tester.pumpAndSettle();
    expect(find.text('通知 58').hitTestable(), findsOneWidget);
    expect(entries.first.title, '通知 0');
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

    await tester.enterText(field, 'ＯＬＤ　ＲＥＭＩＮＤＥＲ');
    await tester.pumpAndSettle();
    expect(oldNotice, findsOneWidget);
    expect(newNotice, findsNothing);

    await tester.enterText(field, 'no matches');
    await tester.pumpAndSettle();
    expect(find.text('一致する通知はありません。'), findsOneWidget);
    final clear = find.byTooltip('検索をクリア');
    expect(tester.getSize(clear).shortestSide, greaterThanOrEqualTo(48));
    await tester.tap(clear);
    await tester.pumpAndSettle();
    expect(clear, findsNothing);
    expect(
      tester.getTopLeft(oldNotice).dy,
      lessThan(tester.getTopLeft(newNotice).dy),
    );

    await tester.enterText(field, 'deadline');
    await tester.pumpAndSettle();
    account.value = 'other';
    await tester.pumpAndSettle();
    expect(oldNotice, findsNothing);
    expect(find.text('学情にログインしてください。'), findsOneWidget);
    expect(field, findsNothing);
    expect(find.text('deadline'), findsNothing);
    expect(find.text('古い順'), findsNothing);

    account.value = 'test';
    await tester.pumpAndSettle();
    expect(find.text('deadline'), findsNothing);
    expect(newNotice, findsOneWidget);
    expect(oldNotice, findsOneWidget);
  });
}
