import 'dart:convert';
import 'dart:io';

import 'package:morebettergakujo_flutter/src/gakujo_message_list_script.dart';
import 'package:morebettergakujo_flutter/src/gakujo_message_star_script.dart';
import 'package:morebettergakujo_flutter/src/generated/page_text_activity.g.dart';
import 'package:test/test.dart';

const _title = '情報セキュリティ概論 第4回 授業資料';
const _period = '2026/10/22 13:57から 2026/11/05 13:57まで';
const _rowText = '2026/10/22 14:00:54 $_title - 授業連絡 (工) 落合 博幸 $_period';

void main() {
  test(
    'keyword fetch reads beyond row 60 with a listing-only paging GET',
    () async {
      final fetched = await _evaluate('fetch', 'pagedDesktop', [
        gakujoKeywordMessageListFetchScript,
      ]);
      final items = fetched['result']['items'] as List;
    expect(fetched['result']['complete'], isTrue);
      expect(items, hasLength(62));
      expect(items.last['url'], contains('seqNo=508243'));
      final requests = fetched['requests'] as List;
      expect(requests, hasLength(2));
      expect(requests.map((request) => request['method']), everyElement('GET'));
      final pageUrl = Uri.parse(requests.last['url'] as String);
      expect(pageUrl.queryParameters, {
        '_flowExecutionKey': 'desktop key',
        '_eventId': 'paging',
        '_displayOffset': '60',
      });
    },
  );

  test('desktop fetch and page scan retain the desktop row text and URLs',
      () async {
    final fetched =
        await _evaluate('fetch', 'desktop', [gakujoMessageListFetchScript]);
    final scanned = await _evaluate('scan', 'desktop', [
      GakujoMessageStarScript.build(),
      _pageScanScript(),
      _pageScanScript(),
    ]);
    expect(fetched['result']['status'], 'ok');
    expect((fetched['result']['items'] as List).length, 60);
    final items = scanned['scans'][0]['messageItems'] as List;
    expect(items.length, 160);
    expect(fetched['result']['items'][0], items.first);
    expect(items.first['title'], _title);
    expect(items.first['text'],
        '2026/10/22 14:00:54 $_title - 授業連絡 工学部 落合 博幸 2026/10/22 13:57～2026/11/05 13:57');
    expect(
        Uri.parse(items.first['url'] as String)
            .queryParameters['_flowExecutionKey'],
        'desktop key');
  });

  for (final (scenario, complete) in [
    ('onePage', true),
    ('partialPage', false),
    ('itemCap', false),
    ('unsafeNext', false),
  ]) {
    test('first-page fetch reports whether $scenario is the whole list',
        () async {
      final fetched =
          await _evaluate('fetch', scenario, [gakujoMessageListFetchScript]);
      expect(fetched['requests'], hasLength(1));
      expect(fetched['result']['complete'], complete);
    });
  }

  for (final scenario in ['desktop', 'unread']) {
    for (final (name, listing, count, complete) in [
      ('exact limit', {'rows': 60}, 60, true),
      ('next page', {'rows': 60, 'next': true}, 60, false),
      ('over limit', {'rows': 61}, 60, false),
      if (scenario == 'desktop')
        ('missing link beyond limit', {'rows': 61, 'issue': 'link'}, 60, false),
      ('missing title', {'rows': 2, 'issue': 'title'}, 1, false),
      ('missing link', {'rows': 2, 'issue': 'link'}, 1, false),
      ('missing date', {'rows': 2, 'issue': 'date'},
          scenario == 'desktop' ? 1 : 2, false),
      ('count mismatch', {'rows': 1, 'label': '未読一覧 未読が2件あります。'}, 1, false),
      ('conflicting totals', {'rows': 1, 'label': '未読一覧 1件 未読が2件あります。'},
          1, false),
      if (scenario == 'unread')
        ('malformed action', {'rows': 2, 'issue': 'malformed'}, 1, false),
      ('duplicate', {'rows': 2, 'issue': 'duplicate', 'label': '未読一覧 2件'},
          1, false),
      ('unrecognized entry', {'rows': 1, 'issue': 'unknown'}, 1, false),
      ('row despite zero', {'rows': 1, 'label': '未読一覧 0件'}, 1, false),
      ('explicit zero', {'rows': 0, 'label': '未読一覧 未読が0件あります。'}, 0, true),
    ]) {
      test('unread headings $scenario $name', () async {
        final fetched = await _evaluate('fetch', scenario, [
          gakujoMessageListFetchScript,
        ], listing: listing);
        expect(fetched['requests'], [
          {
            'method': 'GET',
            'url': '/campusweb/campussquare.do?_flowId=KJW0001100-flow',
            'async': false,
          },
        ]);
        expect(fetched['navigations'], 0);
        final result = fetched['result'];
        expect(result['status'], 'ok');
        expect(result['items'], hasLength(count));
        expect(result['complete'], complete);
      });
    }

    for (final (name, listing) in [
      ('no rows or count', {'rows': 0}),
      ('positive count', {'rows': 0, 'label': '未読一覧 未読が10件あります。'}),
      ('unrelated zero', {'rows': 0, 'label': '未読一覧 既読0件'}),
      ('reply count', {'rows': 0, 'label': '未読一覧 返信未読が0件あります。'}),
      ('conflicting zero', {'rows': 0, 'label': '未読一覧 0件 未読が2件あります。'}),
      ('zero with unknown entry',
          {'rows': 0, 'label': '未読一覧 0件', 'issue': 'unknown'}),
      ('zero with next page', {'rows': 0, 'label': '未読一覧 0件', 'next': true}),
      ('only title missing', {'rows': 1, 'issue': 'title'}),
      if (scenario == 'desktop')
        ('only date missing', {'rows': 1, 'issue': 'date'}),
    ]) {
      test('unread headings $scenario rejects $name', () async {
        final fetched = await _evaluate('fetch', scenario, [
          gakujoMessageListFetchScript,
        ], listing: listing);
        expect(fetched['requests'], hasLength(1));
        expect(fetched['result'], {
          'status': 'missing',
          'items': [],
          'complete': false,
        });
      });
    }
  }

  for (final (mode, script) in [
    ('headings', gakujoMessageListFetchScript),
    ('keywords', gakujoKeywordMessageListFetchScript),
  ]) {
    test('desktop $mode keeps only dated links in the unread table', () async {
      final fetched = await _evaluate('fetch', 'desktop', [script],
          listing: {'rows': 1, 'issue': 'otherTable'});
      expect(fetched['requests'], hasLength(1));
      expect(fetched['navigations'], 0);
      final result = fetched['result'];
      expect((result['items'] as List).single['title'], _title);
      expect(result['complete'], isTrue);
    });
  }

  test('a smartphone genre action cannot join the unread rows', () async {
    final fetched = await _evaluate('fetch', 'unread', [
      gakujoMessageListFetchScript,
    ], listing: {'rows': 2, 'issue': 'mixed', 'title': '別件'});
    final result = fetched['result'];
    expect((result['items'] as List).single['title'], _title);
    expect(result['complete'], isFalse);
  });

  const unread = '?_eventId=displayMidoku&keijitype=1&genrecd=40&seqNo=7';
  test('an unread action outside the desktop list is left unparsed', () async {
    final fetched = await _evaluate('fetch', 'desktop', [
      gakujoMessageListFetchScript,
    ], listing: {'rows': 1, 'issue': 'otherTable', 'otherHref': unread});
    final result = fetched['result'];
    expect((result['items'] as List).single['title'], _title);
    expect(result['complete'], isFalse);
  });

  for (final (name, href) in [
    ('ordinary link', '/other'),
    ('read action', unread.replaceFirst('displayMidoku', 'confirm')),
    ('other origin', 'https://example.test/campusweb/campussquare.do$unread'),
    ('other path', '/other$unread'),
    ('ambiguous action', '$unread&_eventId=confirm'),
    ('missing identity', '?_eventId=displayMidoku&seqNo=7'),
  ]) {
    test('desktop headings skip $name in the unread table', () async {
      final fetched = await _evaluate('fetch', 'desktop', [
        gakujoMessageListFetchScript,
      ], listing: {'rows': 2, 'title': '別件', 'href': href});
      final result = fetched['result'];
      expect((result['items'] as List).single['title'], _title);
      expect(result['complete'], isFalse);
      expect(fetched['requests'], hasLength(1));
    });
  }

  test('a date in a smartphone subject cannot supply a missing posting date',
      () async {
    const subject = '2026/12/24 休講';
    final fetched = await _evaluate('fetch', 'unread', [
      gakujoMessageListFetchScript,
    ], listing: {'rows': 1, 'issue': 'date', 'title': subject});
    final result = fetched['result'];
    final item = (result['items'] as List).single;
    expect(item['title'], subject);
    expect(item['text'], startsWith(subject));
    expect(item['postedAt'], '');
    expect(result['complete'], isFalse);
  });

  test('keyword paging keeps later headings after a skipped row', () async {
    final fetched = await _evaluate('fetch', 'pagedDesktop', [
      gakujoKeywordMessageListFetchScript,
    ], listing: {'issue': 'date'});
    expect(fetched['requests'], hasLength(2));
    expect(fetched['result']['status'], 'ok');
    expect(fetched['result']['complete'], isFalse);
    final items = fetched['result']['items'] as List;
    expect(items, hasLength(61));
    expect(items.last['url'], contains('seqNo=508243'));
  });

  test('overlapping next page keeps new headings and reports partial coverage',
      () async {
    final fetched = await _evaluate('fetch', 'pagedDesktop', [
      gakujoKeywordMessageListFetchScript,
    ], listing: {'issue': 'overlap'});
    expect(fetched['requests'], hasLength(2));
    expect(fetched['result']['complete'], isFalse);
    final items = fetched['result']['items'] as List;
    expect(items, hasLength(61));
    expect(items.last['url'], contains('seqNo=508243'));
  });

  for (final (scenario, requests, status) in [
    ('requestCap', 4, 'ok'),
    ('itemCap', 1, 'ok'),
    ('repeatPage', 2, 'ok'),
    ('partialPage', 2, 'partial'),
    ('unsafeNext', 1, 'ok'),
  ]) {
    test('keyword fetch leaves coverage incomplete for $scenario', () async {
      final fetched = await _evaluate('fetch', scenario, [
        gakujoKeywordMessageListFetchScript,
      ]);
      expect(fetched['requests'], hasLength(requests));
      expect(fetched['result']['status'], status);
      expect(fetched['result']['complete'], isFalse);
    });
  }

  for (final scenario in [
    'unread',
    'genre',
    'singleDigitDate',
    'officeSender'
  ]) {
    test('smartphone $scenario fetch keeps title, flow key and posted time',
        () async {
      final result =
          await _evaluate('fetch', scenario, [gakujoMessageListFetchScript]);
      expect(result['result']['status'], 'ok');
      final items = result['result']['items'] as List;
      expect(items.length, 60);
      final item = items.first as Map;
      expect(item.keys, unorderedEquals(['title', 'url', 'text']));
      expect(item['title'], _title);
      expect(
          item['text'],
          scenario == 'singleDigitDate'
              ? _rowText.replaceFirst(
                  '2026/10/22 14:00:54', '2026/01/02 14:00:54')
              : scenario == 'officeSender'
                  ? _rowText.replaceFirst('(工) 落合 博幸', '学務部 教務課')
                  : _rowText);
      expect(
          RegExp(r'^([0-9]{4})/([0-9]{1,2})/([0-9]{1,2})\s+([0-9]{1,2}):([0-9]{2})')
              .hasMatch(item['text'] as String),
          isTrue);
      expect(Uri.parse(item['url'] as String).queryParameters, {
        '_flowExecutionKey': 'mobile key',
        '_eventId': scenario == 'genre' ? 'confirm' : 'displayMidoku',
        'keijitype': '1',
        'genrecd': '40',
        'seqNo': '508182',
      });
      expect(
          item['url'],
          startsWith(
              'https://gakujo.iess.niigata-u.ac.jp/campusweb/campussquare.do?'));
      expect(result['requests'], [
        {
          'method': 'GET',
          'url': '/campusweb/campussquare.do?_flowId=KJW0001100-flow',
          'async': false
        }
      ]);
    });
  }

  for (final scenario in [
    'missing',
    'noMessageLabel',
    'httpError',
    'networkError'
  ]) {
    test('smartphone fetch rejects $scenario', () async {
      final result =
          await _evaluate('fetch', scenario, [gakujoMessageListFetchScript]);
      expect(result['result'], {
        'status': scenario.endsWith('Error') ? 'error' : 'missing',
        'items': [],
        'complete': false,
      });
    });
  }

  test(
      'smartphone page scan uses p titles with stars installed, including frames',
      () async {
    for (final scenario in ['unread', 'iframe', 'topWithIframe']) {
      final result = await _evaluate('scan', scenario, [
        GakujoMessageStarScript.build(),
        _pageScanScript(),
        _pageScanScript(),
      ]);
      expect(result['scans'][0], result['scans'][1]);
      final items = result['scans'][0]['messageItems'] as List;
      expect(items.length, 160);
      expect(items.first['title'], _title);
      expect(items.first['text'], _rowText);
      expect(Uri.parse(items.first['url'] as String).queryParameters['seqNo'],
          '508182');
      expect(items.map((item) => item['url']).toSet().length, 160);
    }
  });

  for (final scenario in [
    'unread',
    'genre',
    'officeSender',
    'iframe',
    'topWithIframe',
    'sameDocument',
    'inaccessibleIframe',
  ]) {
    test('smartphone $scenario stars stay inside actions and stop navigation',
        () async {
      final result = await _evaluate('list', scenario, [
        GakujoMessageStarScript.build(),
        GakujoMessageStarScript.buildRefresh(['1|40|508182']),
        GakujoMessageStarScript.build(starredIds: ['1|40|508182']),
        GakujoMessageStarScript.build(),
      ]);
      expect(result['counts'], [160, 160, 160, 160]);
      expect(result['pressed'], ['false', 'true', 'true', 'false']);
      expect(result['inside'], isTrue);
      expect(result['beforeTitle'], isTrue);
      expect(result['prevented'], isTrue);
      expect(result['stopped'], isTrue);
      expect(result['navigations'], 0);
      expect(result['timerReadsUnchanged'], isTrue);
      expect(result['rowTextUnchanged'], isTrue);
      expect(result['intervalCounts'], [1, 1, 1, 1]);
      expect(result['listenerCounts'], [1, 1, 1, 1]);
      // The feature and the shared design each install a stylesheet.
      expect(result['styleCounts'], [2, 2, 2, 2]);
      expect(result['listenerAddCounts'], [1, 1, 1, 1]);
      if (scenario == 'topWithIframe' || scenario == 'iframe') {
        expect(result['otherListenerCounts'], [1, 1, 1, 1]);
        expect(result['otherButtonCounts'], [0, 0, 0, 0]);
      }
      expect((result['messages'] as List).single, {
        'action': 'toggle',
        'keijitype': '1',
        'genrecd': '40',
        'seqNo': '508182',
        'title': _title,
        'genre': '授業連絡',
        'sender': scenario == 'officeSender' ? '学務部 教務課' : '(工) 落合 博幸',
        'period': _period,
        'postedAt': '2026/10/22 14:00:54',
        'body': '',
      });
    });
  }

  for (final scenario in [
    'attachment',
    'remembered',
    'longBody',
    'topWithIframe',
    'iframe',
  ]) {
    test('smartphone $scenario detail extracts fields and stable identity',
        () async {
      final result = await _evaluate('detail', scenario, [
        GakujoMessageStarScript.build(starredIds: ['1|40|508182']),
        GakujoMessageStarScript.build(starredIds: ['1|40|508182']),
      ]);
      expect(result['counts'], [1, 1]);
      expect(result['messages'].length, 2);
      final detail = result['messages'][0];
      expect(detail, {
        'action': 'detail',
        'keijitype': '1',
        'genrecd': '40',
        'seqNo': '508182',
        'title': _title,
        'genre': '',
        'sender': '工学部 ／ 落合 博幸',
        'period': '',
        'postedAt': '2026/10/20 10:14:19',
        'body': scenario == 'longBody' ? '文' * 4000 : '本文の一行目\n二行目',
      });
      expect(result['messages'][1]['action'], 'toggle');
    });
  }

  test('both documents keep their own list buttons, data and listeners',
      () async {
    final result = await _evaluate('documents', 'bothDocuments', [
      GakujoMessageStarScript.build(),
      GakujoMessageStarScript.buildRefresh(['1|40|508182']),
      GakujoMessageStarScript.build(),
    ]);
    expect(result['counts'], [160, 160, 160]);
    expect(result['otherButtonCounts'], [160, 160, 160]);
    expect(result['listenerCounts'], [1, 1, 1]);
    expect(result['otherListenerCounts'], [1, 1, 1]);
    expect(result['styleCounts'], [2, 2, 2]);
    expect(result['otherStyleCounts'], [2, 2, 2]);
    expect(result['timerReadsUnchanged'], isTrue);
    expect(result['messages'][0]['title'], _title);
    expect(result['messages'][1]['title'], 'フレームの連絡通知');
    expect(result['rememberedTitles'], [_title, 'フレームの連絡通知']);
    expect(result['removedFrameListener'], isTrue);
    expect(result['removedFrameButtons'], 0);
    expect(result['remainingTopButtons'], 160);
  });

  test('both documents report each starred detail only once', () async {
    final result = await _evaluate('detail', 'bothDocuments', [
      GakujoMessageStarScript.build(starredIds: ['1|40|508182']),
      GakujoMessageStarScript.build(starredIds: ['1|40|508182']),
    ]);
    expect(result['counts'], [1, 1]);
    expect(result['otherButtonCounts'], [1, 1]);
    final details = (result['messages'] as List)
        .where((message) => message['action'] == 'detail')
        .toList();
    expect(details.map((message) => message['title']), ['フレームの連絡通知', _title]);
  });

  for (final scenario in ['unread', 'genre', 'topWithIframe']) {
    test(
        'smartphone $scenario title click binds identity only to the opened document',
        () async {
      final result = await _evaluate('remember', scenario, [
        GakujoMessageStarScript.build(starredIds: ['1|40|508182'])
      ]);
      expect(result['capture'], isTrue);
      expect(result['remembered'], {
        'keijitype': '1',
        'genrecd': '40',
        'seqNo': '508182',
        'title': _title,
      });
      expect(result['navigations'], 1);
      expect(result['detailCounts'], [1, 0]);
      expect(result['oldListenerRemoved'], isTrue);
      expect(result['oldButtonCount'], 0);
      expect(
          (result['messages'] as List)
              .where((m) => m['action'] == 'detail')
              .length,
          1);
    });
  }

  for (final scenario in ['mismatch', 'storageDenied']) {
    test('smartphone detail does not guess identity with $scenario', () async {
      final result = await _evaluate(
          'detail', scenario, [GakujoMessageStarScript.build()]);
      expect(result['counts'], [0]);
      expect(result['messages'], isEmpty);
    });
  }
}

// Exercise the actual private page-scan script, including its shared helpers.
String _pageScanScript() => gakujoPageTextActivityJs;

Future<Map<String, dynamic>> _evaluate(
    String mode, String scenario, List<String> scripts,
    {Map<String, Object>? listing}) async {
  final directory =
      Directory.systemTemp.createTempSync('gakujo_message_mobile_');
  try {
    final harness = File.fromUri(directory.uri.resolve('harness.cts'))
      ..writeAsStringSync(
          File('test/support/gakujo_message_smartphone_harness.cts')
              .readAsStringSync(),
          encoding: utf8);
    final input = File.fromUri(directory.uri.resolve('input.json'))
      ..writeAsStringSync(
          jsonEncode({
            'mode': mode,
            'scenario': scenario,
            'scripts': scripts,
            'listing': listing,
          }),
          encoding: utf8);
    final result = await Process.run('node', [harness.path, input.path],
        stdoutEncoding: utf8, stderrEncoding: utf8);
    expect(result.exitCode, 0, reason: 'Node failed: ${result.stderr}');
    return jsonDecode(result.stdout as String) as Map<String, dynamic>;
  } finally {
    directory.deleteSync(recursive: true);
  }
}
