import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gakujo_theme/gakujo_theme.dart';
import 'package:morebettergakujo_flutter/src/widgets/settings_card.dart';
import 'package:morebettergakujo_flutter/src/widgets/settings_dialog.dart';
import 'package:morebettergakujo_flutter/src/widgets/settings_sections.dart';

void main() {
  testWidgets(
    'forms use the settings heading and scroll independently of actions',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var saved = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: gakujoDarkTheme(platform: TargetPlatform.android),
          home: MediaQuery(
            data: MediaQueryData(
              size: const Size(320, 640),
              textScaler: TextScaler.linear(1.5),
            ),
            child: SettingsFormDialog(
              title: '初回セットアップ',
              icon: Icons.settings,
              children: const [
                SettingsSubheading('ログイン自動入力', icon: Icons.login),
                TextField(),
                settingsCardBreak,
                SizedBox(height: 500),
                Text('最後の項目'),
              ],
              actions: [
                FilledButton(
                  onPressed: () => saved = true,
                  child: const Text('保存'),
                ),
              ],
            ),
          ),
        ),
      );
      final cards = find.byType(SettingsCard);
      expect(cards, findsNWidgets(2));
      expect(
        tester.getTopLeft(cards.last).dy - tester.getBottomLeft(cards.first).dy,
        16,
      );
      final context = tester.element(cards.first);
      final title = tester.widget<Text>(find.text('初回セットアップ')).style!;
      final heading = tester.widget<Text>(find.text('ログイン自動入力')).style!;
      final alert = Theme.of(context).dialogTheme.titleTextStyle!;
      expect(title, heading);
      expect(title.fontSize, alert.fontSize);
      expect(title.fontWeight, alert.fontWeight);
      expect(find.text('最後の項目').hitTestable(), findsNothing);
      await tester.ensureVisible(find.text('最後の項目'));
      await tester.pumpAndSettle();
      expect(find.text('最後の項目').hitTestable(), findsOneWidget);
      await tester.tap(find.text('保存'));
      expect(saved, isTrue);
    },
  );

  for (final platform in [TargetPlatform.windows, TargetPlatform.android]) {
    testWidgets('short lists fit their contents on $platform', (tester) async {
      final phone = platform == TargetPlatform.android;
      final size = phone ? const Size(320, 640) : const Size(1280, 800);
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));

      for (final dark in [false, true]) {
        final theme = (dark ? gakujoDarkTheme : gakujoTheme)(
          platform: platform,
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: SettingsListDialog(
              title: 'お気に入り',
              icon: Icons.bookmark_outline,
              content: SettingsRecordList(
                itemCount: 2,
                itemBuilder: (_, i) => ListTile(
                  title: Text('講義 $i'),
                  subtitle: const Text('資料'),
                  onTap: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final card = find.byType(SettingsCard);
        final surface = find
            .descendant(of: card, matching: find.byType(Material))
            .first;
        final context = tester.element(card);
        expect(
          tester.widget<Material>(surface).color,
          settingsCardColor(context),
        );
        expect(
          DialogTheme.of(context).backgroundColor,
          settingsBackground(context),
        );
        expect(find.byType(SettingsHairline), findsOneWidget);
        expect(tester.getSize(card).width, lessThanOrEqualTo(432));
        expect(tester.getSize(card).height, lessThan(size.height / 3));
        expect(find.text('閉じる').hitTestable(), findsOneWidget);
        if (phone) {
          expect(
            tester.getSize(find.byType(ListTile).first).height,
            greaterThanOrEqualTo(48),
          );
        }
      }
    });
  }

  testWidgets('large text and many rows leave the dialog actions reachable', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: gakujoTheme(platform: TargetPlatform.android, kawaii: true),
        home: MediaQuery(
          data: MediaQueryData(
            size: const Size(320, 640),
            textScaler: TextScaler.linear(1.5),
          ),
          child: SettingsListDialog(
            title: '保存済み課題一覧',
            icon: Icons.list,
            action: TextButton(onPressed: () {}, child: const Text('削除')),
            content: SettingsRecordList(
              itemCount: 500,
              itemBuilder: (_, i) => ExpansionTile(
                title: Text('レポート $i'),
                children: const [Text('講義資料.pdf')],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('レポート 0'));
    await tester.pumpAndSettle();
    expect(find.text('講義資料.pdf'), findsOneWidget);
    expect(find.byType(ExpansionTile).evaluate().length, lessThan(30));
    await tester.drag(find.byType(ListView), const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(find.text('レポート 0').hitTestable(), findsNothing);
    expect(find.text('削除').hitTestable(), findsOneWidget);
    expect(find.text('閉じる').hitTestable(), findsOneWidget);
  });
}
