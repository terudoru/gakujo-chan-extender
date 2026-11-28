import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mbg_pdf_preview/preview_links.dart';
import 'package:mbg_pdf_preview/preview_qr.dart';
import 'package:mbg_pdf_preview/text_view.dart';

void main() {
  test(
    'detects explicit web links and preserves query and balanced brackets',
    () {
      const text =
          '参照（https://example.org/wiki/Item_(A)）。\n'
          '(https://example.net/?a=1&b=2). http://[::1]:8080/。';
      final links = previewTextLinks(text).toList();
      expect(links.map((link) => text.substring(link.start, link.end)), [
        'https://example.org/wiki/Item_(A)',
        'https://example.net/?a=1&b=2',
        'http://[::1]:8080/',
      ]);
      for (final invalid in [
        'javascript:alert(1)',
        'data:text/plain,hello',
        'file:///tmp',
        '/relative',
        '//example.com',
        'https://user@example.com',
        'https://@example.com',
        'https:///no-host',
        'https://example.com\\test',
      ]) {
        expect(previewHttpUrl(invalid), isNull, reason: invalid);
        expect(previewTextLinks(invalid), isEmpty, reason: invalid);
      }
    },
  );

  testWidgets('text link forwards just the URL to the opener', (tester) async {
    final opened = <Uri>[];
    await tester.pumpWidget(
      MaterialApp(
        home: TextPreview(
          title: 'example.txt',
          text: 'https://example.org/path',
          onMessage: (_) {},
          onOpenLink: opened.add,
        ),
      ),
    );
    await tester.tap(find.text('https://example.org/path'));
    expect(opened, [Uri.parse('https://example.org/path')]);
  });

  testWidgets('image QR decodes offline and exposes its URL in the button', (
    tester,
  ) async {
    final bytes = File('../../test/fixtures/auto_links/url.png')
        .readAsBytesSync();
    final url = await tester.runAsync(() => previewImageQr(bytes));
    expect(url, Uri.parse('https://example.com/qr'));
    final opened = <Uri>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PreviewQrButton(link: Future.value(url), onOpen: opened.add),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('https://example.com/qr'));
    expect(opened, [url]);
  });
}
