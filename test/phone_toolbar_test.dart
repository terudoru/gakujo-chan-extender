import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gakujo_theme/gakujo_theme.dart';
import 'package:morebettergakujo_flutter/src/gakujo_web_app.dart';

void main() {
  testWidgets('landscape editor keeps both lists and save reachable', (
    tester,
  ) async {
    const size = Size(852, 393);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var saved = false;
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(1.5)),
          child: child!,
        ),
        home: GakujoToolbarLayoutEditor(
          initialLayout: GakujoToolbarLayout.defaults(),
          onSave: (_) async => saved = true,
        ),
      ),
    );
    final lists = find.byType(ReorderableListView);
    final toolbar = tester.getRect(lists.first);
    final menu = tester.getRect(lists.last);
    expect(toolbar.right, lessThan(menu.left));
    expect(toolbar.height, greaterThanOrEqualTo(250));
    expect(menu.height, toolbar.height);
    expect(
      tester.widget<Scaffold>(find.byType(Scaffold)).bottomNavigationBar,
      isNull,
    );
    final appBar = find.byType(AppBar);
    final save = find.descendant(
      of: appBar,
      matching: find.widgetWithText(FilledButton, '保存'),
    );
    final menuButton = find.byTooltip('編集メニュー').hitTestable();
    final addLink = find.descendant(
      of: appBar,
      matching: find.widgetWithText(OutlinedButton, 'リンクを追加'),
    );
    expect(addLink, findsOneWidget);
    expect(menuButton, findsOneWidget);
    expect(addLink.hitTestable(), findsOneWidget);
    expect(tester.getSize(addLink).height, greaterThanOrEqualTo(48));
    expect(
      tester.getRect(menuButton).left,
      greaterThanOrEqualTo(tester.getRect(save).right),
    );
    expect(tester.getSize(save).height, greaterThanOrEqualTo(48));
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(saved, isTrue);
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets(
    'desktop toolbar stays compact at phone and desktop widths',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      for (final width in [393.0, 1280.0]) {
        tester.view.physicalSize = Size(width, 852);
        await tester.pumpWidget(
          MaterialApp(
            theme: gakujoTheme(platform: defaultTargetPlatform),
            home: Scaffold(
              appBar: AppBar(
                toolbarHeight: 40,
                actions: [
                  GakujoNavigationActions(
                    canGoBack: true,
                    canGoForward: true,
                    onBack: () {},
                    onForward: () {},
                  ),
                ],
              ),
            ),
          ),
        );
        expect(
          tester.getSize(find.byType(GakujoNavigationActions)),
          const Size(88, 40),
        );
        for (final button in tester.widgetList<IconButton>(
          find.byType(IconButton),
        )) {
          expect(
            button.constraints,
            const BoxConstraints.tightFor(width: 40, height: 40),
          );
        }
      }
    },
    variant: TargetPlatformVariant({
      TargetPlatform.windows,
      TargetPlatform.macOS,
      TargetPlatform.linux,
    }),
  );

  testWidgets(
    'phone visible subset fits and long press edits the full layout',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      for (final width in [320.0, 393.0, 430.0]) {
        tester.view.physicalSize = Size(width, 852);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: SizedBox(
                  height: 48,
                  child: GakujoCustomToolbar(
                    key: ValueKey(width),
                    items: const [
                      'navigation',
                      'reload',
                      'home',
                      'settings',
                      'menu',
                    ],
                    visibleItems: const [
                      'navigation',
                      'reload',
                      'home',
                      'menu',
                    ],
                    widthOf: (id) => id == 'navigation' ? 104 : 48,
                    itemBuilder: (id) => Text(id),
                    onReorder: (_) async => true,
                  ),
                ),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        expect(find.text('settings'), findsNothing);
        expect(
          tester.getRect(find.text('navigation')).left,
          greaterThanOrEqualTo(0),
        );
        expect(
          tester.getRect(find.text('menu')).right,
          lessThanOrEqualTo(width),
        );
        await tester.longPress(find.byType(GakujoCustomToolbar));
        await tester.pumpAndSettle();
        final list = tester.widget<ReorderableListView>(
          find.byType(ReorderableListView),
        );
        expect(list.itemCount, 5);
        expect(tester.takeException(), isNull);
      }
    },
    variant: TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
    }),
  );

  testWidgets('phone toolbar targets and editor use touch dimensions', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GakujoNavigationActions(
            canGoBack: true,
            canGoForward: true,
            onBack: () {},
            onForward: () {},
          ),
        ),
      ),
    );
    for (final target in find.byType(GakujoIconButton).evaluate()) {
      expect(tester.getSize(find.byWidget(target.widget)), const Size(48, 48));
    }
    await tester.pumpWidget(
      MaterialApp(
        home: GakujoToolbarLayoutEditor(
          initialLayout: GakujoToolbarLayout.defaults(),
          onSave: (_) async => true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(AppBar), findsOneWidget);
    expect(tester.getSize(find.byType(Dialog)), const Size(393, 852));
    for (final tile in tester.widgetList<ListTile>(find.byType(ListTile))) {
      expect(tile.minTileHeight, 48);
    }
    final akiko = find.text('AKIKO（空き講義室検索）');
    for (final width in [320.0, 393.0]) {
      tester.view.physicalSize = Size(width, 852);
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(akiko).maxLines, 2);
      expect(
        tester.renderObject<RenderParagraph>(akiko).didExceedMaxLines,
        isFalse,
      );
    }
    final scrollbars = tester.widgetList<Scrollbar>(find.byType(Scrollbar));
    expect(scrollbars, hasLength(2));
    final lists = find.byType(ReorderableListView);
    for (final (index, scrollbar) in scrollbars.indexed) {
      expect(scrollbar.thumbVisibility, isTrue);
      await tester.drag(lists.at(index), const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(scrollbar.controller!.offset, greaterThan(0));
    }
    expect(find.text('表示倍率'), findsNothing);
    await tester.tap(find.byTooltip('追加').last);
    await tester.pumpAndSettle();
    expect(
      find.byWidgetPredicate(
        (widget) => widget is PopupMenuItem<String> && widget.value == 'divider',
      ),
      findsOneWidget,
    );
    expect(find.text('表示倍率'), findsNothing);
  }, variant: TargetPlatformVariant({TargetPlatform.android}));
}
