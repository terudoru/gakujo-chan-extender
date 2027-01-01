import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/gakujo_connector.dart';
import 'package:morebettergakujo_flutter/src/gakujo_connector_balances.dart';
import 'package:morebettergakujo_flutter/src/web_view_service.dart';
import 'package:pdf_cos/pdf_cos.dart';

class _View extends Fake implements GakujoWebViewController {
  _View(this.read);
  final FutureOr<Object?> Function() read;
  final calls = <String>[];

  @override
  Future<Object?> runJavaScriptReturningResult(String script) async {
    calls.add(script);
    return script.contains('?.cancel(') ? null : await read();
  }
}

const _zero = {'category': '教養', 'earned': '0'};
String _payload(
  List<Object?> rows, {
  bool complete = true,
  bool empty = false,
}) =>
    jsonEncode({'rows': rows, 'complete': complete, if (empty) 'empty': true});

void main() {
  test(
    'generated script reads only balances and the named registration report',
    () async {
      final view = _View(() => _payload([_zero]));
      await readConnectorBalances(view, () => true);
      final process = await Process.start('node', [
        'test/support/gakujo_connector_balances_harness.cts',
      ]);
      final errors = process.stderr.transform(utf8.decoder).join();
      process.stdin.add(utf8.encode(view.calls.single));
      await process.stdin.close();
      expect(await process.exitCode, 0, reason: await errors);
    },
  );

  test('only passes category and decimal strings, without adding repeats or subtotals', () async {
    const subtotal = {'category': '専門 小計（夜間）', 'earned': '10.50'};
    const total = {'category': '卒業単位の合計', 'earned': '999.99'};
    final capture = [
      '"pending"',
      jsonEncode(
        _payload([
          {..._zero, 'studentName': 'PRIVATE', 'grade': '優'},
          subtotal,
          _zero,
          total,
        ]),
      ),
    ];
    final view = _View(() => capture.removeAt(0));
    final value = await readConnectorBalances(view, () => true);
    expect(value.complete, isFalse);
    expect(value.rows, [_zero, subtotal, total]);
    expect(view.calls.last, contains('?.take('));
  });

  test(
    'a conflicting category stays excluded even when repeated again',
    () async {
      const other = {'category': '専門', 'earned': '1'};
      final result = await readConnectorBalances(
        _View(
          () => _payload([
            _zero,
            other,
            {..._zero, 'earned': '1'},
            _zero,
          ]),
        ),
        () => true,
      );
      expect(result.rows, [other]);
      expect(result.complete, isFalse);
    },
  );

  test('recognizes compound credit labels without accepting links or identities', () async {
    const entries = [
      {'category': 'グローバル教育/外国語（昼間）', 'earned': '2.0'},
      {'category': '総単位数（夜間）', 'earned': '0.0'},
      {'category': '人文,社会', 'earned': '1'},
      {'category': '文化理解', 'earned': '2'},
      {'category': '共通科/専門', 'earned': '2'},
      {'category': '教養科(選択)', 'earned': '2'},
      {'category': '遠隔授業単位数', 'earned': '2'},
      {'category': '総 計（夜間）', 'earned': '0.0'},
      {'category': '総 単 位 数（昼間）', 'earned': '8.0'},
    ];
    final result = await readConnectorBalances(_View(() => _payload([
      ...entries,
      {'category': '教養//外国語', 'earned': '1'},
      {'category': '山田太郎/必修', 'earned': '1'},
      {'category': '${'科学科' * 35}氏名', 'earned': '1'},
    ])), () => true);
    expect(result.rows, entries);
    expect(result.complete, isFalse);
  });

  test('HTML and PDF separators agree in the preview and snapshot', () async {
    const name = '教養/外国語（昼間）';
    for (final separator in ['/', ' / ', ' /', '/ ', '／']) {
      final label = '教養$separator外国語';
      for (final pdf in [false, true]) {
        final input = pdf
            ? jsonEncode({'balancePdf': _report(label: label)})
            : _payload([{'category': '$label（昼間）', 'earned': '4.5'}]);
        final result = await readConnectorBalances(_View(() => input), () => true);
        expect(result.complete, !pdf);
        final agenda = GakujoAgenda.capture(
          now: DateTime.utc(2026, 5),
          account: 'fixture',
          extras: {AgendaExtra.creditBalances},
          creditList: result,
        );
        expect(agenda.sharingProblem, isNull);
        expect(agenda.preview, contains('$name　4.5単位'));
        expect((agenda.toJson()['creditBalances'] as List).first, {'category': name, 'earned': '4.5'});
      }
    }
  });

  test('separator variants are deduplicated and conflicting balances are excluded', () async {
    const entry = {'category': '教養/外国語', 'earned': '1'};
    for (final earned in ['1', '2']) {
      final rows = [_zero, entry, {'category': '教養 / 外国語', 'earned': earned}];
      final result = await readConnectorBalances(_View(() => _payload(rows)), () => true);
      expect(result.rows, [_zero, if (earned == '1') entry]);
      expect(result.complete, isFalse);
    }
  });

  test('equivalent credit decimals keep the first printed value', () async {
    final rows = [
      _zero,
      {'category': '専門', 'earned': '1.50'},
      {'category': '教養', 'earned': '0.0'},
      {'category': '専門', 'earned': '1.5'},
    ];
    final result = await readConnectorBalances(
      _View(() => _payload(rows)),
      () => true,
    );
    expect(result.rows, rows.take(2).toList());
    expect(result.complete, isFalse);
  });

  test('allows 200 distinct rows and a 140-character category', () async {
    final items = [
      for (var i = 0; i < 199; i++)
        {'category': '区分${'教養' * (i ~/ 10)}${i % 10}', 'earned': '0'},
      {'category': '${'専門' * 68}（昼間）', 'earned': '1'},
    ];
    final result = await readConnectorBalances(
      _View(() => _payload(items)),
      () => true,
    );
    expect(result.rows, items);
    expect(result.complete, isTrue);
  });

  test(
    'drops ambiguous, invalid and private rows and marks the rest incomplete',
    () async {
      final value = await readConnectorBalances(
        _View(
          () => _payload([
            _zero,
            {'category': '専門', 'earned': '1.5'},
            {'category': '専門', 'earned': '3'},
            for (final category in [
              '',
              '氏名 PRIVATE',
              '山田太郎',
              '教養 山田太郎',
              '学籍番号',
              '23a1234b',
              '専門12345678',
              '専門\n',
              '優',
              'S（昼間）',
              'GPA（夜間）',
              '評価',
              '科目名',
              'https://PRIVATE',
              '/教養',
              '教養/',
              '教養 /（昼間）',
              '教養 /(夜間)',
              '教養 / / 外国語',
              '教養／ ／外国語',
              '/campusweb/教養',
              '教養' * 71,
            ])
              {'category': category, 'earned': '4'},
            for (final earned in [
              '*2',
              '',
              '１.０',
              '-1',
              '1.000',
              '1234',
              1,
              '12\n',
              '1e2',
            ])
              {'category': '外国語', 'earned': earned},
          ]),
        ),
        () => true,
      );
      expect(value.rows, [_zero]);
      expect(value.complete, isFalse);
    },
  );

  test('only explicitly empty tables can return zero rows, all failures are sanitized', () async {
    final empty = await readConnectorBalances(
      _View(() => _payload([], empty: true)),
      () => true,
    );
    expect(empty.rows, isEmpty);
    expect(empty.complete, isTrue);
    for (final input in [
      null,
      'null',
      'PRIVATE',
      '{}',
      _payload([]),
      _payload([], complete: false, empty: true),
      _payload([_zero], empty: true),
      _payload([
        {'category': '教養', 'earned': ''},
      ]),
      _payload(List.filled(201, _zero)),
      ' ' * (3 * 1024 * 1024 + 1),
      jsonEncode({'balancePdf': 'a' * 2800000}),
      jsonEncode({'balancePdf': base64Encode(utf8.encode('PRIVATE'))}),
      Exception('PRIVATE'),
    ]) {
      await expectLater(
        readConnectorBalances(
          _View(() => input is Exception ? throw input : input),
          () => true,
        ),
        throwsA(
          isA<Exception>().having(
            (e) => e.toString(),
            'message',
            'Exception: Credit inquiry failed',
          ),
        ),
      );
    }
  });

  test('checks current before requesting, after each evaluation and before returning', () async {
    final stale = _View(() => null);
    await expectLater(
      readConnectorBalances(stale, () => false),
      throwsException,
    );
    expect(stale.calls, isEmpty);
    for (final answer in [
      'pending',
      _payload([_zero]),
    ]) {
      var current = true;
      final view = _View(() {
        current = false;
        return answer;
      });
      await expectLater(
        readConnectorBalances(view, () => current),
        throwsException,
      );
      expect(view.calls, hasLength(2));
      expect(view.calls.last, contains('?.cancel('));
    }
  });

  testWidgets('aborts a stale poll and bounds stalled evaluations', (
    tester,
  ) async {
    var current = true;
    final view = _View(() => 'pending');
    final cancelled = expectLater(
      readConnectorBalances(view, () => current),
      throwsException,
    );
    await tester.pump();
    current = false;
    await tester.pump(const Duration(milliseconds: 200));
    await cancelled;
    expect(view.calls, hasLength(2));
    expect(view.calls.last, contains('?.cancel('));

    final stalled = _View(() => Completer<Object?>().future);
    final expired = expectLater(
      readConnectorBalances(stalled, () => true),
      throwsException,
    );
    await tester.pump(const Duration(seconds: 4));
    await expired;
    expect(stalled.calls.last, contains('?.cancel('));
  });

  test('compact PDF reaches the preview with just the two earned columns', () async {
    final response = jsonEncode({'balancePdf': _report(compact: true)});
    final result = await readConnectorBalances(_View(() => response), () => true);
    final agenda = GakujoAgenda.capture(
      now: DateTime.utc(2026, 5),
      account: 'fixture',
      extras: {AgendaExtra.creditBalances},
      creditList: result,
    );
    expect(agenda.sharingProblem, isNull);
    expect(agenda.preview, contains('区分別の修得単位数 2件（一部のみ）'));
    expect(agenda.preview, contains('大学独自の区分（昼間）　2.5単位'));
    expect(agenda.preview, contains('大学独自の区分（夜間）　0.0単位'));
    expect(agenda.toJson()['creditBalancesComplete'], isFalse);
    expect(agenda.toJson()['creditBalances'], [
      {'category': '大学独自の区分（昼間）', 'earned': '2.5'},
      {'category': '大学独自の区分（夜間）', 'earned': '0.0'},
    ]);
  });

  test('projects only earned PDF columns, never combines sources or recovers starred credits', () async {
    final html = jsonDecode(_payload([_zero]));
    final result = jsonEncode({'balancePdf': _report(), 'html': html});
    final value = await readConnectorBalances(_View(() => result), () => true);
    expect(value.rows, [
      {'category': '大学独自の区分（昼間）', 'earned': '4.5'},
      {'category': '大学独自の区分（夜間）', 'earned': '0'},
      {'category': '合計（夜間）', 'earned': '1.25'},
    ]);
    expect(value.complete, isFalse);
    final fallback = await readConnectorBalances(
      _View(() => jsonEncode({'balancePdf': 'invalid', 'html': html})),
      () => true,
    );
    expect(fallback.rows, [_zero]);
    expect(fallback.complete, isFalse);
    var checks = 0;
    await expectLater(
      readConnectorBalances(_View(() => result), () => ++checks < 4),
      throwsException,
    );
    expect(checks, greaterThanOrEqualTo(4));
  });
}

// Synthetic official grid. The timetable and the first two numeric columns
// must not reach the caller even if they look like credits.
String _report({String label = '大学独自の区分', bool compact = false}) {
  final builder = CosDocumentBuilder();
  final codes = <String>{};
  String cell(String text, int x, int y) {
    final hex = text.codeUnits
        .map((u) => u.toRadixString(16).padLeft(4, '0'))
        .toList();
    codes.addAll(hex);
    return 'BT 1 0 0 1 $x $y Tm /CID 11 Tf <${hex.join()}> Tj ET';
  }

  final body = [
    cell('履修科目確認表', 250, 780),
    cell('区分', 336, 752),
    cell('履修単位', 423, 752),
    cell('既修得単位', 497, 752),
    cell('昼間', 414, 736),
    cell('夜間', 454, 736),
    cell('昼間', 494, 736),
    cell('夜間', 534, 736),
    cell('別表の科目名', 84, 715),
    cell(label, 292, 715),
    if (compact) ...[
      cell('7.5', 422, 715),
      cell('6.0', 468, 715),
      cell('2.5', 502, 715),
      cell('0.0', 539, 715),
    ] else ...[
      cell('90', 414, 715),
      cell('88', 454, 715),
      cell('４．５', 489, 715),
      cell('0', 534, 715),
      cell('認定分', 292, 697),
      cell('＊2.5', 523, 697),
      cell('合計', 292, 679),
      cell('1.25', 523, 679),
    ],
    cell('山田太郎', 292, 661),
    cell('99', 494, 661),
  ].join('\n');
  CosStream stream(String text) => CosStream(
    CosDictionary({'Length': CosInteger(text.length)}),
    Uint8List.fromList(ascii.encode(text)),
  );
  final cmap = codes.map((code) => '<$code> <$code>').join('\n');
  final font = builder.add(
    CosDictionary({
      'Type': const CosName('Font'),
      'Subtype': const CosName('Type0'),
      'BaseFont': const CosName('FixtureCID'),
      'Encoding': const CosName('Identity-H'),
      'ToUnicode': builder.add(
        stream('${codes.length} beginbfchar\n$cmap\nendbfchar'),
      ),
      'DescendantFonts': CosArray([
        CosDictionary({
          'Type': const CosName('Font'),
          'Subtype': const CosName('CIDFontType2'),
          'DW': const CosInteger(1000),
        }),
      ]),
    }),
  );
  final pages = CosDictionary({
    'Type': const CosName('Pages'),
    'Count': const CosInteger(1),
  });
  final parent = builder.add(pages);
  pages['Kids'] = CosArray([
    builder.add(
      CosDictionary({
        'Type': const CosName('Page'),
        'Parent': parent,
        'MediaBox': CosArray(const [
          CosInteger(0),
          CosInteger(0),
          CosInteger(595),
          CosInteger(842),
        ]),
        'Resources': CosDictionary({
          'Font': CosDictionary({'CID': font}),
        }),
        'Contents': builder.add(stream(body)),
      }),
    ),
  ]);
  final root = builder.add(
    CosDictionary({'Type': const CosName('Catalog'), 'Pages': parent}),
  );
  return base64Encode(builder.build(root: root));
}
