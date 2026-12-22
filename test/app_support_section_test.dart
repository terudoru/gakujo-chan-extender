import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/widgets/app_data_sections.dart';

void main() {
  const repo = 'https://github.com/terudoru/gakujo-chan-extender';
  const destinations = [
    ('不具合を報告する', 'issues/new?template=bug.yml'),
    ('改善・新機能の要望', 'issues/new?template=request.yml'),
    ('使い方を質問する', 'discussions/new?category=q-a'),
    ('みんなの投稿を見る', 'discussions'),
    ('コード変更の提案', 'compare'),
  ];
  test('the site and app link to the same checked-in GitHub templates', () {
    final site = File('site/report/index.html').readAsStringSync();
    expect(site, isNot(contains('<iframe')));
    expect(site, isNot(contains('<form')));
    for (final (_, target) in destinations) {
      expect(site, contains('href="$repo/$target"'));
      if (target == 'discussions') continue;
      final path = switch (Uri.parse(target).queryParameters) {
        {'template': final template} => '.github/ISSUE_TEMPLATE/$template',
        {'category': final category} =>
          '.github/DISCUSSION_TEMPLATE/$category.yml',
        _ => '.github/PULL_REQUEST_TEMPLATE.md',
      };
      expect(File(path).readAsStringSync(), contains('学籍番号'));
    }
  });

  for (final (label, target) in destinations) {
    testWidgets('opens only the selected public GitHub destination for $label', (
      tester,
    ) async {
      final opened = <Uri>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            appBar: AppBar(actions: [
              AppSupportButton(onOpenUrl: (uri) async => opened.add(uri)),
            ]),
          ),
        ),
      );
      final button = find.byTooltip('報告・要望・質問');
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.textContaining('投稿は公開されます'), findsOneWidget);
      expect(find.textContaining('学籍番号'), findsOneWidget);
      expect(find.byType(ListTile), findsNWidgets(5));
      expect(find.byType(TextField), findsNothing);
      await tester.tap(find.text('キャンセル'));
      await tester.pumpAndSettle();
      expect(opened, isEmpty);
      await tester.tap(button);
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(opened, [Uri.parse('$repo/$target')]);
      expect(find.text(label), findsNothing);
    });
  }
}
