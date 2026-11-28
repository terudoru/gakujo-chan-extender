import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/main.dart' show gakujoLocale;
import 'package:morebettergakujo_flutter/src/widgets/app_about_section.dart';

void main() {
  testWidgets('shows version and opens the app page and licenses', (tester) async {
    Uri? opened;
    await tester.pumpWidget(
      MaterialApp(
        locale: gakujoLocale,
        supportedLocales: const [gakujoLocale],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Scaffold(
          body: SingleChildScrollView(
            child: AppAboutSection(
              loadVersion: () async => '1.2.3',
              onOpenUrl: (url) => opened = url,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('バージョン 1.2.3'), findsOneWidget);
    await tester.ensureVisible(find.text('アプリの説明'));
    await tester.tap(find.text('アプリの説明'));
    expect(
      opened,
      Uri.parse('https://terudoru.com/apps/more-better-gakujo-flutter'),
    );
    await tester.ensureVisible(find.text('オープンソースライセンス'));
    await tester.tap(find.text('オープンソースライセンス'));
    await tester.pumpAndSettle();
    final page = find.byType(LicensePage);
    expect(page, findsOneWidget);
    expect(find.text('ライセンス'), findsOneWidget);
    expect(find.byTooltip('戻る'), findsOneWidget);
    expect(
      tester.widget<LicensePage>(page).applicationLegalese,
      'MIT License\n非公式アプリ',
    );
    final theme = Theme.of(tester.element(page));
    expect(theme.cardTheme.shadowColor, Colors.transparent);
    expect(theme.colorScheme.shadow, Colors.transparent);
    expect(theme.dividerTheme.color, theme.colorScheme.outlineVariant);
  });
}
