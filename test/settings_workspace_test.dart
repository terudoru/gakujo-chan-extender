import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:morebettergakujo_flutter/src/gakujo_app_settings.dart';
import 'package:morebettergakujo_flutter/src/widgets/settings_search.dart';
import 'package:morebettergakujo_flutter/src/widgets/settings_sections.dart';
import 'package:morebettergakujo_flutter/src/widgets/settings_workspace.dart';

const _titles = [
  'アカウントと連携',
  'ツールバーと画面',
  '課題と連絡',
  'ダウンロード',
  '通知',
  'カレンダー',
  '同期とデータ管理',
  'このアプリについて',
];

Future<void> _show(
  WidgetTester tester,
  double width, {
  SettingsSectionId? initial,
  ValueChanged<SettingsSectionId>? onSelected,
  GlobalKey<SettingsWorkspaceState>? workspace,
  GlobalKey? downloads,
  bool reducedMotion = false,
  String loginLabel = 'ログイン自動入力',
  ValueNotifier<GakujoAppSettings>? preferences,
}) async {
  await tester.binding.setSurfaceSize(
    Size(width, width == 393 ? tester.view.physicalSize.height : 700),
  );
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reducedMotion),
        child: child!,
      ),
      home: SettingsWorkspace(
        key: workspace,
        initialSection: initial,
        onSelected: onSelected ?? (_) {},
        sections: [
          for (final id in SettingsSectionId.values)
            SettingsPageSection(
              id: id,
              title: _titles[id.index],
              subtitle: id == SettingsSectionId.notifications
                  ? '締切のお知らせ'
                  : 'セクションの説明',
              icon: LucideIcons.settings,
              child: switch (id) {
                SettingsSectionId.login => SettingsSubheading(loginLabel),
                SettingsSectionId.portal => GakujoPageModeSection(
                  pageMode: GakujoPageMode.desktop,
                  onChanged: (_) {},
                ),
                SettingsSectionId.downloads => SettingsSearchColumn(
                  children: [
                    const SizedBox(height: 1000),
                    SwitchListTile(
                      key: downloads,
                      title: const SettingsSearchLabel('Google ドライブにも保存'),
                      value: false,
                      onChanged: (_) {},
                    ),
                  ],
                ),
                SettingsSectionId.notifications => SettingsSearchColumn(
                  children: [
                    if (preferences != null)
                      ValueListenableBuilder(
                        valueListenable: preferences,
                        builder: (context, settings, _) => FeatureFlagsSection(
                          settings: settings,
                          flags: settingsNotificationFeatureFlags,
                          title: null,
                          onChanged: (flag, enabled) =>
                              preferences.value = settings.copyWith(
                                disabledFeatureFlags: {if (!enabled) flag},
                              ),
                        ),
                      ),
                    const SizedBox(height: 900),
                    SwitchListTile(
                      title: const SettingsSearchLabel('締切リマインド'),
                      subtitle: const SettingsSearchLabel('提出期限の前に通知'),
                      value: false,
                      onChanged: (_) {},
                    ),
                    FilterChip(label: const Text('3日前'), onSelected: (_) {}),
                  ],
                ),
                _ => SettingsSubheading('${_titles[id.index]}の設定'),
              },
            ),
        ],
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('search retains a disabled setting', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final open = ValueNotifier(true);
    addTearDown(open.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ValueListenableBuilder(
            valueListenable: open,
            builder: (_, value, _) => SettingsWorkspace(
              initialSection: SettingsSectionId.portal,
              onSelected: (_) {},
              sections: [
                SettingsPageSection(
                  id: SettingsSectionId.portal,
                  title: '画面',
                  subtitle: '',
                  icon: LucideIcons.settings,
                  child: SettingsSearchColumn(
                    children: [
                      SwitchListTile(
                        title: const SettingsSearchLabel('表示倍率を固定'),
                        value: value,
                        onChanged: (next) => open.value = next,
                      ),
                      ListTile(
                        title: const SettingsSearchLabel('固定の表示倍率'),
                        enabled: value,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), '表示倍率');
    await tester.pumpAndSettle();
    expect(
      find.textContaining('› 固定の表示倍率', findRichText: true),
      findsOneWidget,
    );
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('› 固定の表示倍率', findRichText: true),
      findsOneWidget,
    );
    expect(
      tester.widget<ListTile>(find.widgetWithText(ListTile, '固定の表示倍率')).enabled,
      isFalse,
    );
    expect(
      find.textContaining('› 表示倍率を固定', findRichText: true),
      findsOneWidget,
    );
  });

  testWidgets(
    'phone search clears with Escape and reveals actionable results',
    (tester) async {
      tester.view.physicalSize = const Size(393, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await _show(tester, 393);
      expect(find.byKey(SettingsWorkspace.searchKey), findsOneWidget);
      await tester.enterText(find.byKey(SettingsWorkspace.searchKey), 'ログイン');
      await tester.pumpAndSettle();
      expect(find.textContaining('アカウントと連携 ›'), findsWidgets);
      expect(
        find.text(_titles[SettingsSectionId.downloads.index]),
        findsNothing,
      );
      final result = find.byType(ListTile).first;
      expect(tester.getSize(result).height, greaterThanOrEqualTo(48));
      final clear = find.byTooltip('検索をクリア');
      expect(tester.getSize(clear), const Size.square(48));
      await tester.tapAt(tester.getTopLeft(clear) + const Offset(4, 4));
      await tester.pumpAndSettle();
      final search = find.byKey(SettingsWorkspace.searchKey);
      expect(tester.widget<TextField>(search).controller!.text, isEmpty);
      await tester.enterText(search, 'ログイン');
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(find.byKey(SettingsWorkspace.searchKey))
            .controller!
            .text,
        isEmpty,
      );
    },
  );

  testWidgets('sidebar clears old selection and pointer focus paint', (
    tester,
  ) async {
    final workspace = GlobalKey<SettingsWorkspaceState>();
    final downloads = GlobalKey();
    await _show(tester, 1280, workspace: workspace, downloads: downloads);
    final sidebar = find.byKey(SettingsWorkspace.sidebarKey);
    final tiles = find.descendant(of: sidebar, matching: find.byType(ListTile));
    void expectSelection(int index) {
      final items = tester.widgetList<ListTile>(tiles).toList();
      expect(items.where((tile) => tile.selected), hasLength(1));
      expect(items[index].selected, isTrue);
      for (final tile in items) {
        expect(tile.focusColor, Colors.transparent);
      }
    }

    Finder outlines() => find.descendant(
      of: sidebar,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is DecoratedBox &&
            widget.position == DecorationPosition.foreground &&
            widget.decoration is BoxDecoration &&
            (widget.decoration as BoxDecoration).border is Border &&
            ((widget.decoration as BoxDecoration).border! as Border)
                    .top
                    .width ==
                2,
      ),
    );
    await tester.tap(tiles.at(0));
    await tester.pumpAndSettle();
    await tester.tap(tiles.at(3));
    await tester.pumpAndSettle();
    expectSelection(3);
    expect(outlines(), findsNothing);
    final oldInk = tester.widget<InkWell>(
      find.descendant(of: tiles.at(0), matching: find.byType(InkWell)),
    );
    expect(oldInk.focusColor, Colors.transparent);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    // Pointer activation does not move focus on every desktop platform.
    expect(
      tester.widgetList<ListTile>(tiles).where((tile) => tile.selected),
      hasLength(1),
    );
    expect(outlines(), findsOneWidget);
    await tester.tap(tiles.at(6));
    await tester.pumpAndSettle();
    expectSelection(6);
    expect(outlines(), findsNothing);

    final reveal = workspace.currentState!.reveal(
      SettingsSectionId.downloads,
      downloads,
    );
    await tester.pumpAndSettle();
    await reveal;
    expectSelection(SettingsSectionId.downloads.index);
    expect(outlines(), findsNothing);
  });

  testWidgets('wide settings show eight sidebar items and one pane', (
    tester,
  ) async {
    SettingsSectionId? selected;
    await _show(tester, 1280, onSelected: (section) => selected = section);
    final sidebar = find.byKey(SettingsWorkspace.sidebarKey);
    expect(
      find.descendant(of: sidebar, matching: find.byType(ListTile)),
      findsNWidgets(8),
    );
    expect(
      tester
          .getSize(
            find.descendant(of: sidebar, matching: find.byType(ListTile)).first,
          )
          .height,
      40,
    );
    expect(find.text('セクションの説明'), findsNothing);
    expect(find.text('ログイン自動入力'), findsOneWidget);

    await tester.tap(find.text('同期とデータ管理'));
    await tester.pumpAndSettle();
    expect(find.text('同期とデータ管理の設定'), findsOneWidget);
    expect(find.text('ログイン自動入力'), findsNothing);
    expect(selected, SettingsSectionId.sync);

    await tester.pumpWidget(const SizedBox());
    await _show(tester, 1280, initial: selected);
    expect(find.text('同期とデータ管理の設定'), findsOneWidget);

    await tester.binding.setSurfaceSize(const Size(900, 700));
    await tester.pumpAndSettle();
    expect(sidebar, findsNothing);
    expect(find.text('同期とデータ管理の設定'), findsOneWidget);
    await tester.binding.setSurfaceSize(const Size(1280, 700));
    await tester.pumpAndSettle();
    expect(sidebar, findsOneWidget);
    expect(find.text('同期とデータ管理の設定'), findsOneWidget);
  });

  testWidgets('a search stays editable when the sidebar collapses', (
    tester,
  ) async {
    await _show(tester, 1280);
    final input = find.byKey(SettingsWorkspace.searchKey);
    await tester.enterText(input, '保存');
    await tester.pumpAndSettle();
    await tester.binding.setSurfaceSize(const Size(900, 700));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(input).controller!.text, '保存');
    await tester.tap(find.byTooltip('検索をクリア'));
    await tester.pumpAndSettle();
    expect(input.hitTestable(), findsOneWidget);
    expect(find.byType(SettingsNavigationRow), findsNWidgets(8));
  });

  testWidgets('backspace after resizing keeps search ready for a new query', (
    tester,
  ) async {
    await _show(tester, 1280);
    final input = find.byKey(SettingsWorkspace.searchKey);
    await tester.enterText(input, '保存');
    await tester.binding.setSurfaceSize(const Size(900, 700));
    await tester.pumpAndSettle();
    await tester.enterText(input, '');
    await tester.pumpAndSettle();
    expect(input.hitTestable(), findsOneWidget);
    await tester.enterText(input, '通知');
    await tester.pumpAndSettle();
    expect(find.text('通知 › 締切リマインド'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(input.hitTestable(), findsOneWidget);
  });

  testWidgets('compact mixed-width queries highlight the original setting', (
    tester,
  ) async {
    await _show(tester, 1280);
    final input = find.byKey(SettingsWorkspace.searchKey);
    await tester.enterText(input, 'Ｇｏｏｇｌｅﾄﾞﾗｲﾌﾞ 保存');
    await tester.pumpAndSettle();
    expect(find.text('ダウンロード › Google ドライブにも保存'), findsOneWidget);
    final label = tester.widget<Text>(find.text('Google ドライブにも保存'));
    final spans = (label.textSpan! as TextSpan).children!.cast<TextSpan>();
    expect(
      spans.where((s) => s.style?.backgroundColor != null).map((s) => s.text),
      ['Google ドライブ', '保存'],
    );
    await tester.enterText(input, 'ダウンロードGoogle');
    await tester.pumpAndSettle();
    expect(find.text('該当なし'), findsWidgets);
  });

  testWidgets('Ctrl+F returns from a narrow section to search', (tester) async {
    final workspace = GlobalKey<SettingsWorkspaceState>();
    await _show(tester, 900, workspace: workspace);
    await tester.tap(find.text('アカウントと連携'));
    await tester.pumpAndSettle();
    final scope = FocusScope.of(workspace.currentContext!);
    scope.onKeyEvent = workspace.currentState!.handlePageKey;
    final input = find.byKey(SettingsWorkspace.searchKey);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(input.hitTestable(), findsOneWidget);
    expect(tester.widget<TextField>(input).focusNode!.hasFocus, isTrue);
    await tester.enterText(input, '存在しない項目');
    await tester.pumpAndSettle();
    expect(find.text('該当なし'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(input.hitTestable(), findsOneWidget);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(input.hitTestable(), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(input.hitTestable(), findsOneWidget);
  });

  testWidgets('macOS focuses the search with Cmd+F', (tester) async {
    final workspace = GlobalKey<SettingsWorkspaceState>();
    await _show(tester, 1280, workspace: workspace);
    final scope = FocusScope.of(workspace.currentContext!);
    scope.onKeyEvent = workspace.currentState!.handlePageKey;
    final focus = tester
        .widget<TextField>(find.byKey(SettingsWorkspace.searchKey))
        .focusNode!;
    expect(focus.hasFocus, isFalse);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pump();
    expect(focus.hasFocus, isTrue);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('phone search follows changes to mounted settings', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final key = GlobalKey<SettingsWorkspaceState>();
    await _show(tester, 393, workspace: key);
    final input = find.byKey(SettingsWorkspace.searchKey);
    await tester.enterText(input, '自動入力');
    await tester.pumpAndSettle();
    expect(find.textContaining('アカウントと連携 ›'), findsOneWidget);
    await _show(tester, 393, workspace: key, loginLabel: '端末の認証');
    expect(tester.widget<TextField>(input).controller!.text, '自動入力');
    expect(find.textContaining('アカウントと連携 ›'), findsNothing);
    expect(find.text('該当なし'), findsOneWidget);
  });

  testWidgets('narrow section back restores the list offset', (tester) async {
    tester.view.physicalSize = const Size(393, 420);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final selected = <SettingsSectionId>[];
    await _show(
      tester,
      393,
      initial: SettingsSectionId.downloads,
      onSelected: selected.add,
    );
    final list = find.byKey(SettingsWorkspace.listKey);
    final about = find.text('このアプリについて');
    expect(find.byKey(SettingsWorkspace.searchKey), findsOneWidget);
    expect(find.byType(SettingsNavigationRow), findsNWidgets(8));
    expect(selected, isEmpty);
    await tester.drag(list, const Offset(0, -420));
    await tester.pumpAndSettle();
    expect(about.hitTestable(), findsOneWidget);
    final y = tester.getCenter(about).dy;

    for (final systemBack in [false, true]) {
      await tester.tap(about);
      await tester.pumpAndSettle();
      expect(find.byKey(SettingsWorkspace.searchKey), findsNothing);
      expect(find.text('このアプリについての設定'), findsOneWidget);
      if (systemBack) {
        await tester.binding.handlePopRoute();
      } else {
        await tester.tap(find.byTooltip('戻る'));
      }
      await tester.pumpAndSettle();
      expect(tester.getCenter(about).dy, y);
      expect(find.text('このアプリについての設定'), findsNothing);
    }
    expect(selected, [SettingsSectionId.about, SettingsSectionId.about]);
  });

  testWidgets('system back clears narrow search and restores sections', (
    tester,
  ) async {
    await _show(tester, 900);
    final search = find.byKey(SettingsWorkspace.searchKey);
    await tester.enterText(search, 'ログイン');
    await tester.pumpAndSettle();
    expect(find.text('アカウントと連携 › ログイン自動入力'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(search).controller!.text, isEmpty);
    expect(find.byType(SettingsNavigationRow), findsNWidgets(8));
  });

  testWidgets(
    'search folds width and kana, clears on Esc and reveals a label',
    (tester) async {
      await _show(tester, 1280, reducedMotion: true);
      final input = find.byKey(SettingsWorkspace.searchKey);
      final result = find.text('通知 › 締切リマインド');
      await tester.enterText(input, '３日前');
      await tester.pump();
      expect(find.text('通知 › 3日前'), findsOneWidget);
      for (final query in ['ﾘﾏｲﾝﾄﾞ', 'りまいんど', '提出期限']) {
        await tester.enterText(input, query);
        await tester.pump();
        expect(result, findsOneWidget);
      }
      await tester.pumpAndSettle();
      expect(find.widgetWithText(SwitchListTile, '締切リマインド'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(input).controller!.text, isEmpty);
      expect(result, findsNothing);

      await tester.enterText(input, 'リマインド');
      await tester.pump();
      await tester.tap(result);
      await tester.pumpAndSettle();
      expect(find.text('締切リマインド').hitTestable(), findsOneWidget);
      expect(find.byKey(SettingsWorkspace.highlightKey), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 750));
      expect(find.byKey(SettingsWorkspace.highlightKey), findsNothing);
    },
  );

  testWidgets('search highlights text after combining kana and expanded case', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: SettingsSearchScope(
          terms: ['保存'],
          visible: {},
          showAll: true,
          child: SettingsSearchLabel('İ ﾄﾞ 保存'),
        ),
      ),
    );
    final label = tester.widget<Text>(find.text('İ ﾄﾞ 保存'));
    final spans = (label.textSpan! as TextSpan).children!.cast<TextSpan>();
    expect(spans.last.style?.backgroundColor, isNotNull);
    expect(spans.last.text, '保存');
  });

  testWidgets('the former page mode heading finds the current setting', (
    tester,
  ) async {
    await _show(tester, 1280);
    await tester.enterText(find.byKey(SettingsWorkspace.searchKey), '表示版');
    await tester.pumpAndSettle();

    expect(find.text('開く画面'), findsWidgets);
    expect(find.text('デスクトップ版'), findsOneWidget);
  });

  testWidgets('search pane shows only grouped matches and an empty state', (
    tester,
  ) async {
    await _show(tester, 1280);
    final search = find.byKey(SettingsWorkspace.searchKey);
    final pane = find.byKey(SettingsWorkspace.paneKey);
    Finder inPane(String label) =>
        find.descendant(of: pane, matching: find.text(label));

    await tester.enterText(search, '保存');
    await tester.pumpAndSettle();
    expect(inPane('ダウンロード'), findsOneWidget);
    expect(inPane('Google ドライブにも保存'), findsOneWidget);
    expect(inPane('同期とデータ管理'), findsNothing);
    expect(inPane('同期とデータ管理の設定'), findsNothing);
    expect(inPane('アカウントと連携'), findsNothing);
    expect(inPane('ログイン自動入力'), findsNothing);
    expect(
      find.widgetWithText(SwitchListTile, 'Google ドライブにも保存'),
      findsOneWidget,
    );
    expect(find.widgetWithText(SwitchListTile, '締切リマインド'), findsNothing);

    await tester.enterText(search, '該当する設定がない検索');
    await tester.pumpAndSettle();
    expect(inPane('該当なし'), findsOneWidget);
    expect(inPane('ダウンロード'), findsNothing);
    expect(inPane('アカウントと連携'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(inPane('ログイン自動入力'), findsOneWidget);
  });

  testWidgets('a switch in search updates the preference and stays mounted', (
    tester,
  ) async {
    const flag = GakujoFeatureFlag.deadlineNotifications;
    final preferences = ValueNotifier(const GakujoAppSettings());
    addTearDown(preferences.dispose);
    await _show(tester, 1280, preferences: preferences, reducedMotion: true);
    final search = find.byKey(SettingsWorkspace.searchKey);
    final pane = find.byKey(SettingsWorkspace.paneKey);
    final tile = find.widgetWithText(SwitchListTile, flag.label);
    final result = find.text('通知 › ${flag.label}');

    await tester.tap(find.text('通知'));
    await tester.pumpAndSettle();
    final originalElement = tester.element(tile);
    await tester.enterText(search, '提出期限の通知');
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: pane, matching: tile).hitTestable(),
      findsOneWidget,
    );
    expect(tester.element(tile), same(originalElement));
    expect(tester.widget<SwitchListTile>(tile).value, isTrue);

    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(preferences.value.isFeatureEnabled(flag), isFalse);
    expect(tester.widget<SwitchListTile>(tile).value, isFalse);
    expect(result, findsOneWidget);
    expect(find.byType(FilterChip), findsNothing);

    await tester.tap(result);
    await tester.pump();
    await tester.pump();
    expect(tester.widget<TextField>(search).controller!.text, isEmpty);
    expect(tester.element(tile), same(originalElement));
    expect(tester.widget<SwitchListTile>(tile).value, isFalse);
    expect(find.byKey(SettingsWorkspace.highlightKey), findsOneWidget);
  });

  testWidgets('arrows move through sidebar sections and results, Enter opens', (
    tester,
  ) async {
    SettingsSectionId? selected;
    await _show(tester, 1280, onSelected: (section) => selected = section);
    Future<void> key(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    await key(LogicalKeyboardKey.arrowDown);
    await key(LogicalKeyboardKey.arrowDown);
    await key(LogicalKeyboardKey.arrowUp);
    await key(LogicalKeyboardKey.enter);
    expect(selected, SettingsSectionId.portal);

    await tester.enterText(find.byKey(SettingsWorkspace.searchKey), '保存');
    await tester.pumpAndSettle();
    await key(LogicalKeyboardKey.arrowDown);
    await key(LogicalKeyboardKey.arrowDown);
    await key(LogicalKeyboardKey.arrowUp);
    await key(LogicalKeyboardKey.enter);
    expect(selected, SettingsSectionId.downloads);
    expect(find.text('Google ドライブにも保存').hitTestable(), findsOneWidget);
    expect(find.byKey(SettingsWorkspace.highlightKey), findsOneWidget);
  });

  for (final width in [900.0, 1280.0]) {
    testWidgets('Drive shortcut reveals its setting at width $width', (
      tester,
    ) async {
      final workspace = GlobalKey<SettingsWorkspaceState>();
      final downloads = GlobalKey();
      await _show(tester, width, workspace: workspace, downloads: downloads);
      final operation = workspace.currentState!.reveal(
        SettingsSectionId.downloads,
        downloads,
      );
      await tester.pumpAndSettle();
      await operation;
      expect(find.byKey(downloads).hitTestable(), findsOneWidget);
    });
  }
}
