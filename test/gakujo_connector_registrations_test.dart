import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/gakujo_connector_registrations.dart';
import 'package:morebettergakujo_flutter/src/generated/connector_registrations.g.dart';
import 'package:morebettergakujo_flutter/src/web_view_service.dart';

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

const _course = {'courseCode': '261A1234', 'title': '情報科学', 'status': '申請中'};
String _payload(
  List<Object?> rows, {
  bool complete = true,
  Object? semesters,
}) => jsonEncode({'rows': rows, 'complete': complete, 'semesters': ?semesters});

void main() {
  test(
    'generated inquiry only follows same-year read-only semester links',
    () async {
      final process = await Process.start('node', [
        'test/support/gakujo_connector_registrations_harness.cts',
      ]);
      final errors = process.stderr.transform(utf8.decoder).join();
      process.stdin.add(
        utf8.encode(
          jsonEncode([
            gakujoConnectorRegistrationsJs({'attempt': 'test'}),
            gakujoConnectorRegistrationsJs({
              'attempt': 'test',
              'schedule': true,
            }),
          ]),
        ),
      );
      await process.stdin.close();
      expect(await process.exitCode, 0, reason: await errors);
    },
  );

  test(
    'unquotes WebView results and exposes only registration fields',
    () async {
      final results = [
        '"pending"',
        jsonEncode(
          _payload([
            {
              ..._course,
              'year': '2026',
              'credits': '2.5',
              'teacher': 'PRIVATE',
              'url': 'PRIVATE',
              'semesters': 'PRIVATE',
            },
            {'courseCode': '261A1235', 'title': '数学', 'status': 'PRIVATE'},
          ], complete: false),
        ),
      ];
      final view = _View(() => results.removeAt(0));
      final value = await readConnectorRegistrations(view, () => true);
      expect(value.complete, isFalse);
      expect(value.rows, [
        {..._course, 'year': '2026', 'credits': '2.5'},
        {'courseCode': '261A1235', 'title': '数学', 'status': '要確認'},
      ]);
      expect(view.calls, hasLength(2));
      expect(view.calls.first, isNot(contains('"schedule":true')));
      expect(view.calls.last, contains('?.take('));
    },
  );

  test('schedule is opt-in and only projects distinct numeric slots', () async {
    const slot = {'day': 1, 'period': 7};
    const semester = {
      'semester': 2,
      'teacher': 'PRIVATE',
      'meetings': [
        {...slot, 'link': 'PRIVATE'},
        slot,
      ],
    };
    const denied = {'courseCode': '261G0001', 'title': '物理', 'status': '不許可'};
    final data = _payload(
      [
        {..._course, 'teacher': 'PRIVATE'},
        denied,
      ],
      semesters: [
        [semester],
        [semester],
      ],
    );
    final view = _View(() => jsonEncode(data));
    final result = await readConnectorRegistrationSchedule(view, () => true);
    expect(view.calls.single, contains('"schedule":true'));
    expect(result.complete, isTrue);
    expect(result.rows, [_course, denied]);
    expect(result.semesters, [
      [
        {
          'semester': 2,
          'meetings': [slot],
        },
      ],
      [
        {'semester': 2, 'meetings': []},
      ],
    ]);
  });

  test('unknown semesters and missing meetings are incomplete', () async {
    for (final terms in [
      [],
      [
        {'semester': 1, 'meetings': []},
      ],
    ]) {
      final view = _View(() => _payload([_course], semesters: [terms]));
      final result = await readConnectorRegistrationSchedule(view, () => true);
      expect(result.complete, isFalse);
      expect(result.semesters.single, terms);
    }
  });

  test('keeps slots scoped to each term in a partial response', () async {
    const meetings = [
      {'day': 7, 'period': 1},
    ];
    const terms = [
      {'semester': 1, 'meetings': meetings},
      {'semester': 2, 'meetings': meetings},
    ];
    final view = _View(
      () => _payload([_course], complete: false, semesters: [terms]),
    );
    final result = await readConnectorRegistrationSchedule(view, () => true);
    expect(result.complete, isFalse);
    expect(result.semesters.single, terms);
  });

  test(
    'rejects misaligned, invalid or unbounded schedule data safely',
    () async {
      const term = {'semester': 1, 'meetings': []};
      List<Object> oneTerm(Object value) => [
        [value],
      ];
      List<Object> withSlots(Object meetings) =>
          oneTerm({...term, 'meetings': meetings});
      for (final semesters in [
        null,
        [],
        [[], []],
        ['PRIVATE'],
        [
          [term, term],
        ],
        [
          [term, term, term],
        ],
        for (final value in [0, 3, '1', 1.0])
          oneTerm({...term, 'semester': value}),
        withSlots('PRIVATE'),
        withSlots(List.filled(50, {'day': 1, 'period': 1})),
        for (final value in [null, 0, 8, '1', 1.0, 'PRIVATE']) ...[
          withSlots([
            {'day': value, 'period': 1},
          ]),
          withSlots([
            {'day': 1, 'period': value},
          ]),
        ],
      ]) {
        final view = _View(() => _payload([_course], semesters: semesters));
        await expectLater(
          readConnectorRegistrationSchedule(view, () => true),
          throwsA(
            predicate(
              (e) => e.toString() == 'Exception: Registration inquiry failed',
            ),
          ),
        );
      }
    },
  );

  test('confirmed empty results are distinct from failed reads', () async {
    final empty = await readConnectorRegistrations(
      _View(() => _payload([])),
      () => true,
    );
    expect(empty.complete, isTrue);
    expect(empty.rows, isEmpty);
    for (final data in [
      null,
      'null',
      '{"rows":[]}',
      'PRIVATE',
      _payload([{}]),
      _payload([
        {..._course, 'title': ' '},
      ]),
      _payload([
        {..._course, 'title': '担当教員 PRIVATE'},
      ]),
      _payload([
        {..._course, 'title': '/campusweb/PRIVATE'},
      ]),
      _payload([
        {..._course, 'courseCode': '26a1234b'},
      ]),
      _payload([
        {..._course, 'year': 'PRIVATE'},
      ]),
      _payload([
        {..._course, 'credits': 2},
      ]),
      _payload(List.filled(501, _course)),
      ' ' * (512 * 1024) + _payload([]),
    ]) {
      await expectLater(
        readConnectorRegistrations(_View(() => data), () => true),
        throwsA(
          isA<Exception>().having(
            (e) => e.toString(),
            'safe error',
            isNot(contains('PRIVATE')),
          ),
        ),
      );
    }
  });

  test(
    'a stale request does not start, poll or return captured values',
    () async {
      final stale = _View(() => null);
      await expectLater(
        readConnectorRegistrations(stale, () => false),
        throwsException,
      );
      expect(stale.calls, isEmpty);
      for (final result in [
        'pending',
        _payload([_course]),
      ]) {
        var current = true;
        final view = _View(() async {
          await Future<void>.value();
          current = false;
          return result;
        });
        await expectLater(
          readConnectorRegistrations(view, () => current),
          throwsException,
        );
        expect(view.calls, hasLength(2));
        expect(view.calls.last, contains('?.cancel('));
      }
    },
  );

  testWidgets(
    'checks current again between polls and bounds stalled WebView calls',
    (tester) async {
      var current = true;
      final polling = _View(() => 'pending');
      final cancelled = expectLater(
        readConnectorRegistrations(polling, () => current),
        throwsException,
      );
      await tester.pump();
      current = false;
      await tester.pump(const Duration(milliseconds: 200));
      await cancelled;
      expect(polling.calls, hasLength(2));
      expect(polling.calls.last, contains('?.cancel('));

      final stalled = _View(() => Completer<Object?>().future);
      final timeout = expectLater(
        readConnectorRegistrations(stalled, () => true),
        throwsException,
      );
      await tester.pump(const Duration(seconds: 4));
      await timeout;
      expect(stalled.calls.last, contains('?.cancel('));
    },
  );
}
