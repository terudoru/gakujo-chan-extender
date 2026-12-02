import 'dart:convert';
import 'dart:io';

import 'package:morebettergakujo_flutter/src/gakujo_message_reader_script.dart';
import 'package:test/test.dart';

import 'support/page_script_dom_harness.dart';

void main() {
  test('builds bulk message read controls', () {
    final script = GakujoMessageReaderScript.build();

    expect(script, contains('__MBG_MESSAGE_READER_VERSION'));
    expect(script, contains('document.getElementById("main-frame-if")'));
    expect(script, contains('|| document'));
    expect(script, contains('doc.querySelector("table.normal:nth-child(9)")'));
    expect(script, contains('既読にする'));
    expect(script, contains('既読にする数(半角数字)'));
    expect(script, contains('credentials: "include"'));
    expect(script, contains('if (response.ok)'));
    expect(script, contains('markReadWithFrame(url)'));
    expect(script, contains('location.reload()'));
  });

  test('matches original extension by reading the first requested rows', () {
    final script = GakujoMessageReaderScript.build();

    expect(
      script,
      contains('for (var i = 1; i < table.rows.length && urls.length < limit'),
    );
    expect(
      script,
      contains('var link = row.querySelector("a[href]")'),
    );
    expect(script, isNot(contains('classList')));
    expect(script, isNot(contains('fontWeight')));
  });

  test('reads only visible desktop rows within the requested limit', () async {
    for (final hiddenRow in [
      {'filtered': 'true', 'display': 'none'},
      {'filtered': 'true'},
      {'display': 'none'},
      {'computedDisplay': 'none'},
    ]) {
      final result = await evaluateMessageReaderScript(
        buildScript: GakujoMessageReaderScript.build(),
        fetchStatuses: [200, 200],
        messageUrls: ['/campusweb/message/A', '/campusweb/message/B'],
        messageRows: [hiddenRow, {'filtered': 'false'}],
        inputValue: '1',
      );

      expect(result['fetchCallCount'], 1, reason: '$hiddenRow');
      expect(result['fetchUrls'], [
        'https://gakujo.iess.niigata-u.ac.jp/campusweb/message/B',
      ], reason: '$hiddenRow');
    }
  });

  test('re-arms when filtering replaces all five selected messages', () async {
    final result = await evaluateMessageReaderScript(
      buildScript: GakujoMessageReaderScript.build(),
      fetchStatuses: List.filled(5, 200),
      messageUrls: List.generate(10, (i) => '/campusweb/message/$i'),
      messageRows: List.generate(10, (i) => {'filtered': '${i >= 5}'}),
      messageRowsAfterArming: List.generate(
        10,
        (i) => {'filtered': '${i < 5}'},
      ),
    );

    expect(result['afterArming']['fetchCallCount'], 0);
    expect(result['afterFilterChange']['fetchCallCount'], 0);
    expect(result['fetchUrls'], [
      for (var i = 5; i < 10; i++)
        'https://gakujo.iess.niigata-u.ac.jp/campusweb/message/$i',
    ]);
  });

  test('reloads after all requested messages are marked read', () async {
    final result = await evaluateMessageReaderScript(
      buildScript: GakujoMessageReaderScript.build(),
      fetchStatuses: [200, 200, 200],
    );

    expect(result['fetchCallCount'], 3);
    expect(result['frameCallCount'], 0);
    expect(result['statusText'], '3件を既読にしました（失敗0件）');
    expect(result['reloadCount'], 1);
  });

  for (final replacementAt in ['duringRead', 'afterRead']) {
    test('does not reload after the list document is replaced ($replacementAt)',
        () async {
      final result = await evaluateMessageReaderScript(
        buildScript: GakujoMessageReaderScript.build(),
        fetchStatuses: [200, 200, 200],
        replaceListDocumentAt: replacementAt,
      );

      expect(result['fetchCallCount'], 3);
      expect(result['frameCallCount'], 0);
      expect(result['statusText'], '3件を既読にしました（失敗0件）');
      expect(result['reloadCount'], 0);
      expect(result['buttonDisabled'], isFalse);
      expect(result['timeoutIds'], isEmpty);
    });
  }

  test('reports a non-2xx fetch without treating iframe load as success',
      () async {
    final result = await evaluateMessageReaderScript(
      buildScript: GakujoMessageReaderScript.build(),
      fetchStatuses: [200, 403],
      iframeOutcomes: [true],
    );

    expect(result['fetchCallCount'], 2);
    expect(result['frameCallCount'], 0);
    expect(result['statusText'], '1件を既読にしました（失敗1件）');
    expect(result['reloadCount'], 0);
  });

  test('an expired page answered with 200 is not counted as read', () async {
    final result = await evaluateMessageReaderScript(
      buildScript: GakujoMessageReaderScript.build(),
      fetchStatuses: [200, 200],
      fetchBodies: [
        '<html><body>連絡通知</body></html>',
        '<html><head><title>ページの有効期限ぎれ</title></head>'
            '<body>ページの有効期限が過ぎています。</body></html>',
      ],
    );

    expect(result['statusText'], '1件を既読にしました（失敗1件）');
    expect(result['reloadCount'], 0);
  });

  test('a stalled response body times out and re-enables the read button',
      () async {
    for (final supportsAbortController in [true, false]) {
      final result = await evaluateMessageReaderScript(
        buildScript: GakujoMessageReaderScript.build(),
        fetchStatuses: [200],
        fetchBodies: [null],
        supportsAbortController: supportsAbortController,
      );

      expect(result['beforeTimeout']['buttonDisabled'], isTrue);
      expect(result['buttonDisabled'], isFalse);
      expect(result['statusText'], '0件を既読にしました（失敗1件）');
      expect(result['abortedFetchCount'], supportsAbortController ? 1 : 0);
      expect(result['frameCallCount'], 0);
      expect(result['reloadCount'], 0);
      expect(result['timeoutIds'], isEmpty);
    }
  });

  test('does not count the iframe initial about:blank load as success',
      () async {
    final result = await evaluateMessageReaderScript(
      buildScript: GakujoMessageReaderScript.build(),
      fetchStatuses: [null],
      iframeOutcomes: [false],
    );

    expect(result['fetchCallCount'], 1);
    expect(result['frameCallCount'], 1);
    expect(result['statusText'], '0件を既読にしました（失敗1件）');
    expect(result['reloadCount'], 0);
  });

  for (final frameDocument in ['inaccessible', 'missing']) {
    test('reports an $frameDocument iframe document as a failure', () async {
      final result = await evaluateMessageReaderScript(
        buildScript: GakujoMessageReaderScript.build(),
        fetchStatuses: [null],
        iframeOutcomes: [true],
        iframeDocuments: [frameDocument],
      );

      expect(result['fetchCallCount'], 1);
      expect(result['frameCallCount'], 1);
      expect(result['statusText'], '0件を既読にしました（失敗1件）');
      expect(result['buttonDisabled'], isFalse);
      expect(result['reloadCount'], 0);
      expect(result['timeoutIds'], isEmpty);
    });
  }

  test('owns the visible result status for teardown', () async {
    final result = await evaluateMessageReaderScript(
      buildScript: GakujoMessageReaderScript.build(),
      fetchStatuses: [200],
    );

    expect(result['statusOwned'], 'true');
    expect(result['controlIds'], contains('mbg-read-status'));
  });

  test('does not reload or fetch for an empty or invalid count', () async {
    for (final input in ['', '0', '-1', 'invalid', '0.5']) {
      final result = await evaluateMessageReaderScript(
        buildScript: GakujoMessageReaderScript.build(),
        fetchStatuses: [200],
        inputValue: input,
      );
      expect(result['fetchCallCount'], 0, reason: input);
      expect(result['reloadCount'], 0, reason: input);
    }
  });

  test('resolves query-only links against the owning document', () async {
    final result = await evaluateMessageReaderScript(
      buildScript: GakujoMessageReaderScript.build(),
      fetchStatuses: [200],
      messageUrls: ['?_flowId=notice-flow&_eventId=detail'],
    );

    expect(result['fetchUrls'], [
      'https://gakujo.iess.niigata-u.ac.jp/campusweb/campusportal.do'
          '?_flowId=notice-flow&_eventId=detail',
    ]);
  });

  test('resolves document-relative links against the owning document',
      () async {
    final result = await evaluateMessageReaderScript(
      buildScript: GakujoMessageReaderScript.build(),
      fetchStatuses: [200],
      messageUrls: ['message/1'],
      owningDocument: {
        'baseURI':
            'https://gakujo.iess.niigata-u.ac.jp/campusweb/notices/list.do',
        'locationHref':
            'https://gakujo.iess.niigata-u.ac.jp/campusweb/ignored.do',
      },
    );

    expect(result['fetchUrls'], [
      'https://gakujo.iess.niigata-u.ac.jp/campusweb/notices/message/1',
    ]);
  });

  test('keeps root-relative and absolute allowed links unchanged', () async {
    const absoluteUrl =
        'https://gakujo.iess.niigata-u.ac.jp/campusweb/message/2';
    final result = await evaluateMessageReaderScript(
      buildScript: GakujoMessageReaderScript.build(),
      fetchStatuses: [200, 200],
      messageUrls: [
        '/campusweb/message/1',
        absoluteUrl,
      ],
    );

    expect(result['fetchUrls'], [
      'https://gakujo.iess.niigata-u.ac.jp/campusweb/message/1',
      absoluteUrl,
    ]);
  });

  test('falls back to the fixed base when the owning document has no base',
      () async {
    final result = await evaluateMessageReaderScript(
      buildScript: GakujoMessageReaderScript.build(),
      fetchStatuses: [200],
      messageUrls: ['message/1'],
      owningDocument: {
        'baseURI': null,
        'locationHref': 'not a usable URL',
      },
    );

    expect(result['fetchUrls'], [
      'https://gakujo.iess.niigata-u.ac.jp/campusweb/message/1',
    ]);
  });

  test('ignores links that cannot identify an allowed notification page',
      () async {
    for (final url in [
      'https://example.com/message',
      'javascript:alert(1)',
      'https://[invalid',
      '#',
      'https://gakujo.iess.niigata-u.ac.jp:8443/message',
      'https://user:pass@gakujo.iess.niigata-u.ac.jp/message',
    ]) {
      final result = await evaluateMessageReaderScript(
        buildScript: GakujoMessageReaderScript.build(),
        fetchStatuses: [200],
        messageUrls: [url],
      );
      expect(result['fetchCallCount'], 0, reason: url);
      expect(result['fetchUrls'], isEmpty, reason: url);
      expect(result['frameCallCount'], 0, reason: url);
      expect(result['reloadCount'], 0, reason: url);
    }

    final disallowedBaseResult = await evaluateMessageReaderScript(
      buildScript: GakujoMessageReaderScript.build(),
      fetchStatuses: [200],
      messageUrls: ['message/1'],
      owningDocument: {
        'baseURI': 'https://example.com/notifications/list.do',
      },
    );
    expect(disallowedBaseResult['fetchCallCount'], 0);
    expect(disallowedBaseResult['fetchUrls'], isEmpty);
    expect(disallowedBaseResult['frameCallCount'], 0);
    expect(disallowedBaseResult['reloadCount'], 0);
  });

  test('a single tap only asks for confirmation', () async {
    final result = await evaluateMessageReaderScript(
      buildScript: GakujoMessageReaderScript.build(),
      fetchStatuses: [200, 200],
      clickCount: 0,
    );
    expect(result['fetchCallCount'], 0);
    expect(result['reloadCount'], 0);
  });

  test('coalesces repeated clicks while a read is pending', () async {
    final result = await evaluateMessageReaderScript(
      buildScript: GakujoMessageReaderScript.build(),
      fetchStatuses: [200, 200],
      clickCount: 2,
    );
    expect(result['fetchCallCount'], 2);
    expect(result['reloadCount'], 1);
    expect(result['statusText'], '2件を既読にしました（失敗0件）');
  });

  test('changing the count requires confirmation of the new count', () async {
    final result = await evaluateMessageReaderScript(
      buildScript: GakujoMessageReaderScript.build(),
      fetchStatuses: [200, 200, 200],
      inputValue: '1',
      inputValueAfterArming: '3',
    );

    expect(result['afterArming']['buttonText'], startsWith('1件'));
    final rearmed = result['afterCountChange'] as Map;
    expect(rearmed['fetchCallCount'], 0);
    expect(rearmed['frameCallCount'], 0);
    expect(rearmed['buttonText'], '3件を既読（もう一度押す）');
    expect(rearmed['timeoutIds'], hasLength(1));
    expect(rearmed['timeoutIds'], isNot(result['afterArming']['timeoutIds']));
    expect(result['fetchCallCount'], 3);
    expect(result['statusText'], '3件を既読にしました（失敗0件）');
    expect(result['reloadCount'], 1);
  });

  for (final frame in ['empty', 'list', 'none', 'inaccessible', 'both']) {
    test('reads the first three smartphone unread messages (frame: $frame)',
        () async {
      final result = await _evaluateSmartphoneReader(frame: frame);

      expect(result['wrapperIsPreviousSibling'], isTrue);
      expect(result['wrapperCount'], 1);
      expect(result['controlIdsInWrapper'], [
        'mbg-read-button',
        'mbg-read-num-input',
        'mbg-read-status',
      ]);
      expect(result['controlsOutsideMessageRows'], isTrue);
      expect(result['controlsVisibleAfterFirstRowHidden'], isTrue);
      expect(result['buttonText'], '既読にする');
      expect(result['inputType'], 'number');
      expect(result['defaultValue'], '5');
      expect(result['statusLive'], 'polite');
      expect(result['frameUrls'], [
        for (var index = 2; index <= 4; index += 1)
          'https://gakujo.iess.niigata-u.ac.jp/campusweb/'
              '${frame == 'both' ? 'main' : 'mobile'}/'
              'campussquare.do?_flowExecutionKey=mobile%20key'
              '&_eventId=displayMidoku&keijitype=1&genrecd=40&seqNo=$index',
      ]);
      expect(result['statusText'], '3件を既読にしました（失敗0件）');
      expect(result['reloadCount'], 1);
      expect(result['ownedElementCount'], 4);
    });

    test('does not add controls to a smartphone genre list (frame: $frame)',
        () async {
      final result =
          await _evaluateSmartphoneReader(frame: frame, unread: false);

      expect(result['wrapperCount'], 0);
      expect(result['controlIdsInWrapper'], isEmpty);
      expect(result['frameUrls'], isEmpty);
      expect(result['ownedElementCount'], 0);
      expect(result['reloadCount'], 0);
    });
  }

  for (final frame in ['none', 'list']) {
    test('smartphone reader skips hidden outer rows before counting ($frame)',
        () async {
      for (final hidden in [
        {'filtered': 'true', 'display': 'none'},
        {'filtered': 'true'},
        {'display': 'none'},
        {'computedDisplay': 'none'},
      ]) {
        final result = await _evaluateSmartphoneReader(
          frame: frame,
          messageRows: [hidden, {'filtered': 'false'}],
          inputValue: '1',
        );
        expect(result['frameUrls'], [
          'https://gakujo.iess.niigata-u.ac.jp/campusweb/mobile/'
              'campussquare.do?_flowExecutionKey=mobile%20key'
              '&_eventId=displayMidoku&keijitype=1&genrecd=40&seqNo=2',
        ], reason: '$hidden');
        expect(result['statusText'], '1件を既読にしました（失敗0件）');
      }
    });

    test('smartphone reader leaves an all-hidden list unread ($frame)', () async {
      final result = await _evaluateSmartphoneReader(
        frame: frame,
        messageRows: List.generate(4, (_) => {'filtered': 'true'}),
      );
      expect(result['frameUrls'], isEmpty);
      expect(result['reloadCount'], 0);
      expect(result['statusText'], isNot(contains('既読にしました')));
    });

    test('smartphone reader preserves visible message order ($frame)', () async {
      final result = await _evaluateSmartphoneReader(
        frame: frame,
        messageRows: [],
      );
      expect(
          (result['frameUrls'] as List)
              .map((url) => Uri.parse(url).queryParameters['seqNo']),
          ['1', '2', '3']);
      expect(result['statusText'], '3件を既読にしました（失敗0件）');
    });

    test('smartphone reader adopts controls after version change ($frame)',
        () async {
      final result = await _evaluateSmartphoneReader(
        frame: frame,
        previousVersion: true,
        inputValue: '1',
      );
      expect(result['inputValueAfterAdoption'], '2');
      expect(result['clickListenerCount'], 2);
      expect(result['intervalCount'], 1);
      expect(result['wrapperCount'], 1);
      expect(
          (result['frameUrls'] as List)
              .map((url) => Uri.parse(url).queryParameters['seqNo']),
          ['2']);
    });

    test('smartphone reader adopts a disabled old batch button ($frame)',
        () async {
      final result = await _evaluateSmartphoneReader(
        frame: frame,
        previousVersion: true,
        previousInFlight: true,
        inputValue: '1',
      );
      expect(result['oldRequestCount'], 1);
      expect(result['buttonDisabledAfterAdoption'], isFalse);
      expect(result['inputValueAfterAdoption'], '2');
      expect(result['statusBeforeCurrent'], isEmpty);
      expect(result['reloadBeforeCurrent'], 0);
      expect(result['clickListenerCount'], 2);
      expect(result['intervalCount'], 1);
      expect(
          (result['frameUrls'] as List)
              .map((url) => Uri.parse(url).queryParameters['seqNo']),
          ['2']);
    });
  }

  test('smartphone controls stay outside the only unread message row',
      () async {
    final result = await _evaluateSmartphoneReader(messageUrls: ['?seqNo=1']);

    expect(result['wrapperIsPreviousSibling'], isTrue);
    expect(result['controlsOutsideMessageRows'], isTrue);
    expect(result['controlsVisibleAfterFirstRowHidden'], isTrue);
    expect(result['frameUrls'], isEmpty);
  });

  test('smartphone onclick URLs retain the Gakujo origin restrictions',
      () async {
    final result = await _evaluateSmartphoneReader(messageUrls: [
      'https://example.com/message?seqNo=1',
      'javascript:alert(1)?seqNo=2',
      'https://gakujo.iess.niigata-u.ac.jp:8443/message?seqNo=3',
      'https://user:pass@gakujo.iess.niigata-u.ac.jp/message?seqNo=4',
      '?seqNo=5',
      '/campusweb/message?seqNo=6',
    ]);

    expect(result['frameUrls'], [
      'https://gakujo.iess.niigata-u.ac.jp/campusweb/mobile/list.do?seqNo=5',
      'https://gakujo.iess.niigata-u.ac.jp/campusweb/message?seqNo=6',
    ]);
    expect(result['statusText'], '2件を既読にしました（失敗0件）');
  });
}

Future<Map<String, dynamic>> _evaluateSmartphoneReader({
  String frame = 'empty',
  bool unread = true,
  List<String>? messageUrls,
  List<Map<String, String>>? messageRows,
  String inputValue = '3',
  bool previousVersion = false,
  bool previousInFlight = false,
}) async {
  final directory =
      Directory.systemTemp.createTempSync('gakujo_message_reader_mobile_');
  try {
    final input = File.fromUri(directory.uri.resolve('input.json'))
      ..writeAsStringSync(
        jsonEncode({
          'script': GakujoMessageReaderScript.build(),
          'teardown': '',
          'frame': frame,
          'unread': unread,
          'messageUrls': messageUrls,
          'messageRows': messageRows,
          'inputValue': inputValue,
          'previousVersion': previousVersion,
          'previousInFlight': previousInFlight,
        }),
        encoding: utf8,
      );
    final result = await Process.run(
      'node',
      ['test/support/gakujo_message_reader_script_smartphone_reader_harness.cts', input.path],
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    );
    expect(result.exitCode, 0, reason: 'Node failed: ${result.stderr}');
    return jsonDecode(result.stdout as String) as Map<String, dynamic>;
  } finally {
    directory.deleteSync(recursive: true);
  }
}
