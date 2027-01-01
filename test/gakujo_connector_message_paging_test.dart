import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/gakujo_connector.dart';

void main() {
  GakujoAgenda capture(int count, {String suffix = ''}) {
    Map<String, Object> list(bool read) => {
      'status': 'ok',
      'complete': true,
      'items': [
        for (var i = 1; i <= count; i++)
          {
            'title': '${read ? '既読' : '未読'}-$i$suffix',
            'postedAt': '2026/12/24',
            'id': '1/2/$i',
            'source': read ? 'displayJugyo' : 'unread',
          },
      ],
    };
    return GakujoAgenda.capture(
      now: DateTime(2026, 12, 25),
      account: 'fixture',
      extras: {
        AgendaExtra.unread,
        AgendaExtra.read,
        AgendaExtra.messageContent,
      },
      unreadList: list(false),
      readList: list(true),
    );
  }

  test('all headings survive preview and sharing, including later pages', () {
    final agenda = capture(501);
    expect(agenda.sharingProblem, isNull);
    expect(agenda.readComplete, isTrue);
    expect(agenda.unreadComplete, isTrue);
    for (final key in ['unreadMessages', 'readMessages']) {
      expect(agenda.toJson()[key], hasLength(501));
    }
    expect(agenda.preview, contains('未読-501'));
    expect(agenda.preview, contains('既読-501'));
    expect(jsonEncode(agenda.toJson()), isNot(contains('displayJugyo')));
    expect(agenda.notices.every((notice) => !notice.attempted), isTrue);
    agenda.notices.last.excluded = true;
    expect(agenda.readComplete, isFalse);
    expect(agenda.unreadComplete, isTrue);
    expect(agenda.toJson()['readMessages'], hasLength(500));
    expect(agenda.preview, isNot(contains('既読-501')));
  });

  test('late rows are validated and oversized shares are never truncated', () {
    final agenda = capture(61);
    agenda.notices.last.row['title'] = '字' * 301;
    expect(agenda.sharingProblem, contains('既読連絡の61件目'));
    final large = capture(200, suffix: '字' * 250);
    expect(large.snapshotBytes, greaterThan(256 * 1024));
    expect(large.sharingProblem, isNull);
    expect(large.toJson()['unreadMessages'], hasLength(200));
    expect(large.toJson()['readMessages'], hasLength(200));
  });

  test('later bodies are checked for portal links even inside a redirect', () {
    final agenda = capture(32);
    final last = agenda.notices.last;
    const hidden =
        'https://example.org/?dest=%252Fcampusweb%252Fportal?ref=PRIVATE';
    const clean = 'https://example.org/guide?q=campus';
    last.edit('案内\n$hidden\n$clean');
    for (final text in [
      agenda.preview,
      jsonEncode(agenda),
      AgendaDocument.clean('$hidden\n$clean'),
    ]) {
      expect(text, contains('［学情の内部リンクを省略］'));
      expect(text, isNot(contains('PRIVATE')));
      expect(text, contains(clean));
    }
    expect(
      () => AgendaDocument(format: 'txt', content: '配布資料', title: hidden),
      throwsA(isA<ConnectorException>()),
    );
  });

  test('a large batch keeps per-item consent and validates its final body', () {
    final agenda = capture(80);
    for (final notice in agenda.notices) {
      if (notice.wasUnread) {
        expect(
          () => notice.request(confirmUnread: false),
          throwsA(isA<ConnectorException>()),
        );
        expect(notice.attempted, isFalse);
        continue;
      }
      notice.request(confirmUnread: false);
      expect(notice.accept({'content': '連' * 10000}), isTrue);
    }
    expect(agenda.snapshotBytes, greaterThan(2 * 1024 * 1024));
    expect(agenda.sharingProblem, isNull);
    final data = jsonDecode(jsonEncode(agenda)) as Map;
    expect((data['readMessages'] as List).last['content'], '連' * 10000);
    expect(
      (data['unreadMessages'] as List).any((row) => row.containsKey('content')),
      isFalse,
    );
    agenda.notices.last.edit('字' * 10001);
    expect(agenda.sharingProblem, contains('既読連絡の80件目'));
    agenda.notices.last.excluded = true;
    expect(agenda.sharingProblem, isNull);
    expect(agenda.readComplete, isFalse);
    expect(agenda.toJson()['readMessages'], hasLength(79));
  });
}
