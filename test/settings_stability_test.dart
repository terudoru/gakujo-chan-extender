import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gakujo_theme/gakujo_theme.dart';
import 'package:morebettergakujo_flutter/src/gakujo_app_settings.dart';
import 'package:morebettergakujo_flutter/src/widgets/keyboard_dismiss.dart';
import 'package:morebettergakujo_flutter/src/widgets/settings_sections.dart';

void main() {
  const android = TargetPlatformVariant({TargetPlatform.android});

  Future<void> phone(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(393, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        builder: (_, child) => GakujoKeyboardDismiss(child: child!),
        home: Scaffold(body: child),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> stableTap(WidgetTester tester, Finder control) async {
    if (control.hitTestable().evaluate().isEmpty) {
      await tester.ensureVisible(control);
      await tester.pumpAndSettle();
    }
    final top = tester.getTopLeft(control).dy;
    await tester.tap(control);
    await tester.pump();
    expect(tester.getTopLeft(control).dy, top);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(control).dy, top);
  }

  testWidgets('notification controls retain their positions and card heights', (
    tester,
  ) async {
    var enabled = true;
    var messages = const GakujoMessageNotificationSettings();
    var preferences = const GakujoNotificationPreferences();
    final topics = <GakujoNotificationTopic>{};
    final permission = ValueNotifier<bool?>(false);
    addTearDown(permission.dispose);
    await phone(
      tester,
      StatefulBuilder(
        builder: (_, setState) {
          return SingleChildScrollView(
            child: NotificationTopicsSection(
              topics: topics,
              messages: messages,
              notificationsEnabled: enabled,
              notificationPermission: permission,
              onToggleNotifications: (value) => setState(() => enabled = value),
              onOpenKeywords: () {},
              onChanged: (topic, value) => setState(
                () => value ? topics.add(topic) : topics.remove(topic),
              ),
              onMessagesChanged: (update) async {
                setState(() => messages = update(messages));
                return true;
              },
              preferences: preferences,
              onPreferencesChanged: (update) async =>
                  setState(() => preferences = update(preferences)),
            ),
          );
        },
      ),
    );
    final keywordRow = find.widgetWithText(ListTile, '通知するキーワード');
    final reminder = find.text('締切前のリマインド');
    final messageHeading = find.text('連絡通知');
    final positions = [keywordRow, reminder, messageHeading];
    final warning = find.text('端末の設定で通知が許可されていません');
    final toggle = find.widgetWithText(SwitchListTile, '提出期限の通知');
    await tester.ensureVisible(toggle);
    await tester.pumpAndSettle();
    final offsets = positions
        .map((finder) => tester.getTopLeft(finder).dy)
        .toList();
    expect(warning, findsOneWidget);
    expect(find.text('オフ'), findsNothing);
    await stableTap(tester, toggle);
    expect(enabled, isFalse);
    expect(warning, findsOneWidget);
    expect(find.text('オフ'), findsNWidgets(2));
    expect(tester.widget<ListTile>(keywordRow).onTap, isNull);
    expect(positions.map((finder) => tester.getTopLeft(finder).dy), offsets);
    await stableTap(tester, toggle);
    expect(enabled, isTrue);
    for (final topic in GakujoNotificationTopic.values) {
      await stableTap(tester, find.widgetWithText(CheckboxListTile, topic.label));
      expect(topics, contains(topic));
    }
    final scroll = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    scroll.jumpTo(scroll.maxScrollExtent);
    await tester.pumpAndSettle();
    for (final mode in GakujoMessageNotificationMode.values) {
      await stableTap(tester, find.text(mode.label));
      expect(messages.mode, mode);
    }
    expect(scroll.pixels, scroll.maxScrollExtent);
  }, variant: android);

  testWidgets('download switches and save-mode radios retain their positions', (
    tester,
  ) async {
    var drive = true;
    var mode = DownloadSaveMode.autoSortToConfiguredFolder;
    await phone(
      tester,
      StatefulBuilder(
        builder: (_, setState) {
          return SingleChildScrollView(
            child: Column(
              children: [
                const SizedBox(height: 640),
                DownloadDestinationSection(
                  rootLabel: '資料',
                  isConfigured: true,
                  helperText: null,
                  saveMode: mode,
                  onSaveModeChanged: (value) => setState(() => mode = value!),
                  onPick: () async {},
                  onClear: () async {},
                ),
                DriveDownloadSwitch(
                  value: drive,
                  enabled: true,
                  signingIn: false,
                  subtitle: drive ? '保存先: first@example.test\nアカウント変更は一度オフに' : null,
                  onChanged: (value) => setState(() => drive = value),
                ),
                DriveSaveFolderTile(name: '資料', onChange: drive ? () {} : null),
              ],
            ),
          );
        },
      ),
    );
    final scroll = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    scroll.jumpTo(scroll.maxScrollExtent);
    await tester.pumpAndSettle();
    for (final value in DownloadSaveMode.values.reversed) {
      await stableTap(tester, find.text(value.label));
      expect(mode, value);
      expect(find.text('保存先フォルダ'), findsOneWidget);
      final clear = tester.widget<TextButton>(
        find.widgetWithText(TextButton, '解除'),
      );
      expect(clear.onPressed != null, value.needsConfiguredRoot);
    }
    expect(scroll.pixels, scroll.maxScrollExtent);
    scroll.jumpTo(scroll.maxScrollExtent - 60);
    await tester.pumpAndSettle();
    final account = find.textContaining('first@example.test');
    final folder = find.text('Google ドライブの保存先');
    expect(account, findsOneWidget);
    await stableTap(
      tester,
      find.widgetWithText(SwitchListTile, 'Google ドライブにも保存'),
    );
    expect(drive, isFalse);
    expect(account, findsNothing);
    expect(folder, findsOneWidget);
  }, variant: android);

  testWidgets('backup interval and generations stay visible and disabled', (
    tester,
  ) async {
    var enabled = true;
    var backup = const GakujoAutoBackupSettings();
    await phone(
      tester,
      StatefulBuilder(
        builder: (_, setState) {
          return SingleChildScrollView(
            child: Column(
              children: [
                const SizedBox(height: 660),
                GakujoAutoBackupSection(
                  settings: backup,
                  enabled: enabled,
                  onEnabledChanged: (value) => setState(() => enabled = value),
                  onIntervalChanged: (value) => setState(
                    () => backup = backup.copyWith(intervalHours: value),
                  ),
                  onGenerationsChanged: (value) => setState(
                    () => backup = backup.copyWith(generations: value),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
    final scroll = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    scroll.jumpTo(scroll.maxScrollExtent);
    await tester.pumpAndSettle();
    final interval = find.text('自動バックアップの間隔');
    final generations = find.text('残す世代数');
    final intervalY = tester.getTopLeft(interval).dy;
    final generationsY = tester.getTopLeft(generations).dy;
    await stableTap(tester, find.text('12時間'));
    expect(backup.intervalHours, 12);
    await stableTap(tester, find.text('30世代'));
    expect(backup.generations, 30);
    await stableTap(
      tester,
      find.widgetWithText(SwitchListTile, GakujoFeatureFlag.autoBackup.label),
    );
    expect(enabled, isFalse);
    expect(tester.getTopLeft(interval).dy, intervalY);
    expect(tester.getTopLeft(generations).dy, generationsY);
    for (final group in tester.widgetList<SettingsRadioGroup<int>>(
      find.byType(SettingsRadioGroup<int>),
    )) {
      expect(group.onChanged, isNull);
    }
    expect(scroll.pixels, scroll.maxScrollExtent);
  }, variant: android);

  testWidgets('outside touches dismiss input across dialogs and dropdowns', (
    tester,
  ) async {
    final first = FocusNode();
    final second = FocusNode();
    addTearDown(first.dispose);
    addTearDown(second.dispose);
    await phone(
      tester,
      Builder(
        builder: (context) => Column(
          children: [
            TextField(focusNode: first),
            TextField(focusNode: second),
            const ListTile(title: Text('背景')),
            TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (context) => AlertDialog(
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('閉じる'),
                    ),
                  ],
                ),
              ),
              child: const Text('開く'),
            ),
            SettingsRadioGroup<int>(
              groupValue: 1,
              values: const [1, 2, 3, 4, 5],
              labelFor: (value) => '項目$value',
              onChanged: (_) {},
              heading: '選択',
            ),
          ],
        ),
      ),
    );
    await tester.tap(find.byType(TextField).first);
    await tester.pump();
    expect(first.hasFocus, isTrue);
    await tester.tap(find.byType(TextField).last);
    await tester.pump();
    expect(second.hasFocus, isTrue);
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.tap(find.text('背景'));
    await tester.pump();
    expect(second.hasFocus, isFalse);
    expect(tester.testTextInput.isVisible, isFalse);

    await tester.tap(find.byType(TextField).first);
    await tester.pump();
    await tester.tap(find.text('開く'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('閉じる'));
    await tester.pumpAndSettle();
    expect(first.hasFocus, isFalse);
    expect(tester.testTextInput.isVisible, isFalse);

    await tester.tap(find.byType(TextField).first);
    await tester.pump();
    await tester.tap(find.byType(GakujoDropdownButton<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('項目2').hitTestable());
    await tester.pumpAndSettle();
    expect(first.hasFocus, isFalse);
    expect(tester.testTextInput.isVisible, isFalse);
  }, variant: android);
}
