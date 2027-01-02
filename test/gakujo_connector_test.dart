import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart' show XFile;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PlatformException, SystemChannels;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gakujo_theme/gakujo_theme.dart';
import 'package:morebettergakujo_flutter/src/gakujo_connector.dart';
import 'package:morebettergakujo_flutter/src/keyring_lock_gate_storage.dart';
import 'package:morebettergakujo_flutter/src/gakujo_assignment.dart';
import 'package:morebettergakujo_flutter/src/gakujo_academic_calendar.dart';
import 'package:morebettergakujo_flutter/src/gakujo_calendar_export.dart';
import 'package:morebettergakujo_flutter/src/gakujo_calendar_service.dart';
import 'package:morebettergakujo_flutter/src/generated/report_instructions.g.dart';
import 'package:morebettergakujo_flutter/src/generated/connector_read.g.dart';
import 'package:morebettergakujo_flutter/src/generated/report_watch.g.dart';
import 'package:morebettergakujo_flutter/src/star_sync/star_sync_transport.dart';
import 'package:morebettergakujo_flutter/src/widgets/gakujo_connector_dialog.dart';
import 'package:morebettergakujo_flutter/src/widgets/settings_card.dart';
import 'package:morebettergakujo_flutter/src/widgets/settings_sections.dart';

import 'support/memory_secure_storage.dart';

class _Headers extends Fake implements HttpHeaders {
  _Headers([this.values = const {}]);
  final Map<String, String> values;
  @override
  String? value(String name) => values[name.toLowerCase()];
}

final _now = DateTime.utc(2026, 12, 20, 15);
final _server = Uri.parse('https://agenda.example.org');

StarSyncHttpResponse discovery(Uri url, String key, List<int> body) {
  expect(url, _server.resolve('/.well-known/oauth-protected-resource/mcp'));
  expect(key, isEmpty);
  expect(body, isEmpty);
  return StarSyncHttpResponse(
    200,
    _Headers(),
    utf8.encode(
      jsonEncode({
        'resource_name': 'More Better Gakujo',
        'resource': _server.resolve('/mcp').toString(),
      }),
    ),
  );
}

GakujoAgenda sample({
  bool classes = true,
  bool assignments = true,
  String account = 'student-a',
}) {
  GakujoAssignment report(String? account, DateTime due, String title) =>
      GakujoAssignment(
        kind: 'レポート',
        title: title,
        course: '情報科学',
        status: '未提出',
        capturedAt: _now,
        dueAt: due,
        notificationAccount: account,
        url: 'https://example.org/?private',
        courseCode: 'private',
      );
  return GakujoAgenda.capture(
    now: _now,
    account: account,
    events: !classes
        ? null
        : [
            GakujoCalendarEvent(
              id: 'private',
              title: '情報科学',
              location: '101',
              start: DateTime(2026, 12, 22, 8, 30),
              end: DateTime(2026, 12, 22, 10),
              notes: 'private',
              teacher: 'private',
            ),
            GakujoCalendarEvent(
              id: 'private',
              title: '過去の授業',
              start: DateTime(2026, 12, 20, 8, 30),
              end: DateTime(2026, 12, 20, 10),
            ),
          ],
    reports: !assignments
        ? null
        : [
            report('student-a', _now.add(const Duration(days: 2)), '課題1'),
            report('student-a', _now, '今日の課題'),
            report(
              'student-a',
              _now.subtract(const Duration(seconds: 1)),
              '過去',
            ),
            report('student-b', _now, '別の学生'),
            report(null, _now, '不明'),
          ],
  );
}

class _ReadOnlyStorage extends Fake implements FlutterSecureStorage {
  _ReadOnlyStorage(this.data);
  String data;
  bool writable = false;
  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #read) return Future<String?>.value(data);
    if (invocation.memberName == #write) {
      if (!writable) throw StateError('read-only');
      data = invocation.namedArguments[#value] as String;
      return Future<void>.value();
    }
    return super.noSuchMethod(invocation);
  }
}

class _CancelUnlockOnce extends MemorySecureStorage {
  int attempts = 0;

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (++attempts == 1) throw PlatformException(code: 'KeyringLocked');
    return values[key];
  }
}

class _Service {
  final storage = MemorySecureStorage();
  FlutterSecureStorage? overrideStorage;
  int statusResponse = 200;
  bool googleRequired = false;
  String? statusBody;
  bool missingShare = false;
  final methods = <String>[];
  final shared = <String, dynamic>{};
  int putStatus = 204;
  String putBody = '';
  ConnectorRequest? management;
  ConnectorRequest? google;
  bool loseReply = false;
  bool needPair = false;
  bool failPair = false;
  bool suspended = false;
  bool failDelete = false;
  bool loseDeleteReply = false;
  bool throttleDelete = false;
  String? deletedKey;

  Future<DeviceDisconnectResult> stop() => GakujoConnector.revokeDeviceShares(
    current: () => true,
    storage: overrideStorage ?? storage,
    request: send,
  );

  GakujoConnector connect([String student = 'student-a']) => GakujoConnector(
    account: student,
    current: () => true,
    storage: overrideStorage ?? storage,
    request: send,
  );

  Future<StarSyncHttpResponse> send(
    String method,
    Uri url,
    String key,
    List<int> body,
    void Function() check,
  ) async {
    check();
    if (url.path.startsWith('/share/google')) {
      expect(key, hasLength(43));
      if (google != null) return google!(method, url, key, body, check);
      expect(url, _server.resolve('/share/google'));
      expect(method, 'GET');
      return _reply(404);
    }
    methods.add(method);
    if (url.path == '/share/join' ||
        url.path.startsWith('/share/connections')) {
      return management!(method, url, key, body, check);
    }
    if (method == 'GET' && url == _server.resolve('/share/status')) {
      expect(key, hasLength(43));
      expect(body, isEmpty);
      if (statusResponse == 0) throw const SocketException('offline');
      return StarSyncHttpResponse(
        statusResponse,
        _Headers({if (googleRequired) 'x-mbg-google': 'required'}),
        utf8.encode(
          statusBody ??
              (shared.containsKey(key)
                  ? '{"active":true,"expires":4102444800}'
                  : '{"active":false}'),
        ),
      );
    }
    if (method == 'GET') return discovery(url, key, body);
    if (method == 'POST' && suspended) {
      return _reply(403, {'error': 'suspended'});
    }
    if (method == 'POST' && missingShare) {
      expect(url.path, anyOf('/share', '/share/token'));
      return StarSyncHttpResponse(404, _Headers(), []);
    }
    if (method == 'POST' && url == _server.resolve('/share/token')) {
      return _reply(200, {'token': 'mbg_${'a' * 64}'});
    }
    expect(url, _server.resolve('/share'));
    if (method == 'PUT') {
      if (putStatus == 204) shared[key] = jsonDecode(utf8.decode(body));
      if (loseReply) throw const SocketException('response lost');
      return StarSyncHttpResponse(
        putStatus,
        _Headers({
          'x-mbg-reconnect': needPair ? 'required' : 'unchanged',
          'x-mbg-expires': '4102444800',
        }),
        utf8.encode(putBody),
      );
    }
    if (method == 'POST') {
      if (failPair) throw const SocketException('pair failed');
      return StarSyncHttpResponse(
        200,
        _Headers(),
        utf8.encode('{"code":"0123456789abcdef1234"}'),
      );
    }
    expect(method, 'DELETE');
    expect(body, isEmpty);
    if (failDelete) throw const SocketException('unavailable');
    if (throttleDelete) return StarSyncHttpResponse(429, _Headers(), []);
    deletedKey = key;
    shared.remove(key);
    if (loseDeleteReply) throw const SocketException('lost');
    return StarSyncHttpResponse(204, _Headers(), []);
  }
}

Future<void> _tap(WidgetTester tester, String text, {bool last = false}) async {
  final finder = last ? find.text(text).last : find.text(text);
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _open(
  WidgetTester tester,
  _Service service, {
  String? defaultOrigin,
  Future<bool> Function(Uri)? openUrl,
  GakujoAgenda? agenda,
  GakujoAgenda Function(Set<AgendaExtra> extras)? academicCapture,
  Future<XFile?> Function()? pickFile,
  Future<Map?> Function(GakujoAgenda, Map<String, Object?> Function())?
  loadNotice,
  Future<Map?> Function(GakujoAgenda, Map<String, Object?> Function())?
  loadReport,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: gakujoTheme(platform: TargetPlatform.android),
      home: Scaffold(
        body: GakujoConnectorDialog(
          connector: service.connect(),
          openUrl: openUrl ?? (_) async => false,
          loadNotice: loadNotice,
          loadReport: loadReport,
          pickFile: pickFile,
          defaultOrigin: defaultOrigin ?? _server.origin,
          capture: (classes, assignments, extras) async =>
              academicCapture?.call(extras) ??
              agenda ??
              sample(classes: classes, assignments: assignments),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

const _invite = '0123456789abcdef0123456789abcdef';

StarSyncHttpResponse _reply(int status, [Object? value]) =>
    StarSyncHttpResponse(
      status,
      _Headers(),
      value == null ? [] : utf8.encode(jsonEncode(value)),
    );

Matcher _problem(String hint) => throwsA(
  isA<ConnectorException>().having((e) => e.message, 'message', contains(hint)),
);

Map<String, Object?> _grant(String id, {bool token = false}) => {
  'id': id,
  'type': token ? 'token' : 'oauth',
  'name': token ? '' : '予定の確認',
  'host': token ? '' : 'app.example.org',
  'createdAt': token ? null : 1767225600,
};

Map<String, Object?> _list(List<Object> connections) => {
  'connections': connections,
  'usedBytes': 1024,
  'quotaBytes': null,
};

class _GoogleServer extends _Service {
  _GoogleServer() {
    google = (method, url, key, body, check) async {
      calls.add(url.path);
      expect(url.origin, _server.origin);
      check();
      if (url.path == '/share/google') {
        expect(method, 'GET');
        expect(body, isEmpty);
        return _reply(200, {
          'required': true,
          'linked': linked,
          if (linked) 'label': label,
        });
      }
      expect(method, 'POST');
      final stored = storage.values.values.single;
      expect(stored, contains(key));
      expect(stored, isNot(contains(ticket)));
      expect(stored, isNot(contains(attempt)));
      expect(stored, isNot(contains('@example.org')));
      if (url.path == '/share/google/start') {
        return _reply(200, {
          'ticket': ticket,
          'attempt': attempt,
          'label': label,
          'comparison': '008123',
        });
      }
      expect(jsonDecode(utf8.decode(body)), {'attempt': attempt});
      switch (url.path) {
        case '/share/google/check':
          return ready ? _reply(200, {'email': 'student@example.org'}) : _reply(202);
        case '/share/google/confirm':
          linked = true;
          return _reply(204);
        case '/share/google/cancel':
          return _reply(204);
        default:
          fail('Unexpected Google request');
      }
    };
  }

  final calls = <String>[];
  final ticket = 'T' * 43;
  final attempt = 'A' * 43;
  final label = '端末 1234ABCD';
  bool ready = false;
  bool linked = false;
}

void main() {
  test('Google migration keeps an existing share and checking status starts no login', () async {
    final service = _Service();
    final first = service.connect();
    await first.share(_server, sample());
    final saved = service.storage.values.values.single;
    service.overrideStorage = _ReadOnlyStorage(saved)..writable = true;
    service.googleRequired = true;
    final app = service.connect();
    await app.load();
    expect(app.needsStatusCheck, isTrue);
    service.methods.clear();
    await app.checkStatus();
    expect(service.methods, ['GET']);
    expect(app.active, isTrue);
    expect(app.needsGoogle, isTrue);
    await expectLater(app.issueCode(), throwsA(isA<ConnectorGoogleRequired>()));
    expect(service.methods, ['GET']);
  });

  test('Google discovery only permits a negative response or an old server to pair', () async {
    for (final response in [
      _reply(404),
      _reply(200, {'required': false, 'linked': false}),
      _reply(503),
      _reply(200, {'required': true}),
      _reply(200, {'required': false, 'linked': true}),
    ]) {
      final service = _Service()..google = (_, _, _, _, _) async => response;
      final app = service.connect();
      if (response.statusCode == 404 || utf8.decode(response.bytes) == '{"required":false,"linked":false}') {
        await app.share(_server, sample());
        expect(await app.issueCode(), hasLength(20));
      } else {
        await expectLater(app.share(_server, sample()), _problem('確認できません'));
        expect(service.shared, isEmpty);
        expect(service.storage.values, isEmpty);
      }
    }
  });

  test('Google login saves only the device and requires fresh confirmation after restart', () async {
    final service = _GoogleServer();
    final app = service.connect();
    await expectLater(app.share(_server, sample()), throwsA(isA<ConnectorGoogleRequired>()));
    final login = await app.startGoogleLogin();
    expect(await app.checkGoogleLogin(login), isNull);
    await expectLater(app.confirmGoogleLogin(login), throwsA(isA<ConnectorException>()));
    final restarted = service.connect();
    await restarted.load();
    expect(restarted.registrationOnly, isTrue);
    expect(restarted.needsGoogle, isTrue);
    expect(restarted.uploadPending, isFalse);
    expect(restarted.active, isFalse);
    final retry = await restarted.startGoogleLogin();
    service.ready = true;
    expect(await restarted.checkGoogleLogin(retry), 'student@example.org');
    await restarted.cancelGoogleLogin(retry);
    expect(service.calls.last, '/share/google/cancel');
    expect(service.shared, isEmpty);
    expect(service.linked, isFalse);
    expect(service.storage.values.values.single, isNot(contains('@example.org')));
  });

  for (final width in [360.0, 1024.0]) {
    testWidgets('Google login confirms the account before upload and skips pairing at $width', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 760);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final service = _GoogleServer();
      final opened = <Uri>[];
      await _open(tester, service, openUrl: (url) async {
        opened.add(url);
        return true;
      });
      await _tap(tester, '内容を確認');
      await _tap(tester, '共有する');
      expect(find.text('008123'), findsOneWidget);
      expect(opened, isEmpty);
      await _tap(tester, 'Google でログイン');
      expect(opened.single, _server.resolve('/google/start?ticket=${service.ticket}'));
      service.ready = true;
      await _tap(tester, 'ログイン結果を確認');
      expect(find.text('student@example.org'), findsOneWidget);
      await _tap(tester, '戻る');
      expect(service.linked, isFalse);
      expect(service.calls.last, '/share/google/cancel');
      await _tap(tester, '共有する');
      await _tap(tester, 'Google でログイン');
      await _tap(tester, 'ログイン結果を確認');
      await _tap(tester, 'このアカウントで連携');
      expect(service.linked, isTrue);
      expect(service.shared, isEmpty);
      await _tap(tester, '共有する');
      expect(service.shared, hasLength(1));
      expect(service.methods, ['GET', 'PUT']);
      expect(find.text('MCP サーバー URL'), findsOneWidget);
      expect(find.textContaining('ペアリングコード'), findsNothing);
      expect(find.textContaining(service.label), findsOneWidget);
      expect(service.storage.values.values.single, isNot(contains('@example.org')));
      await _tap(tester, '戻る');
      expect(find.text('コネクタを追加'), findsOneWidget);
      await _tap(tester, 'コネクタを追加');
      expect(service.methods, ['GET', 'PUT']);
      expect(tester.takeException(), isNull);
    });
  }

  test(
    'join validates before discovery and stores nothing on a wrong server',
    () async {
      final storage = MemorySecureStorage();
      final requests = <String>[];
      final connector = GakujoConnector(
        account: 'student-a',
        current: () => true,
        storage: storage,
        request: (method, url, key, body, check) async {
          requests.add(method);
          expect(
            url,
            _server.resolve('/.well-known/oauth-protected-resource/mcp'),
          );
          expect(key, isEmpty);
          expect(body, isEmpty);
          return _reply(200, {
            'resource_name': 'More Better Gakujo',
            'resource': 'https://other.example.org/mcp',
          });
        },
      );
      for (final invalid in [
        '',
        'a' * 31,
        '0' * 33,
        'g' * 32,
        _invite.toUpperCase(),
      ]) {
        await expectLater(connector.join(_server, invalid), _problem('32文字'));
      }
      expect(requests, isEmpty);
      await expectLater(connector.join(_server, _invite), _problem('URL'));
      expect(requests, ['GET']);
      expect(storage.values, isEmpty);

      final service = _Service()..overrideStorage = _ReadOnlyStorage('{}');
      await expectLater(
        service.connect().join(_server, _invite),
        throwsStateError,
      );
      expect(service.methods, ['GET']);
    },
  );

  test(
    'join retries a lost reply with the saved key, then makes its first share',
    () async {
      final service = _Service();
      final keys = <String>{};
      var lose = true;
      service.management = (method, url, key, body, check) async {
        expect(method, 'POST');
        expect(url, _server.resolve('/share/join'));
        expect(key, hasLength(43));
        expect(jsonDecode(utf8.decode(body)), {'code': _invite});
        keys.add(key);
        final saved = service.overrideStorage == null
            ? service.storage.values.values.single
            : (service.overrideStorage as _ReadOnlyStorage).data;
        expect(saved, contains(key));
        expect(saved, isNot(contains(_invite)));
        expect(saved, isNot(contains('classes')));
        if (lose) throw const SocketException('lost');
        return _reply(204);
      };
      final first = service.connect();
      await expectLater(
        first.join(_server, _invite),
        throwsA(isA<SocketException>()),
      );
      expect(service.methods, ['GET', 'POST']);
      final restarted = _ReadOnlyStorage(service.storage.values.values.single)
        ..writable = true;
      service.overrideStorage = restarted;
      final other = service.connect('student-b');
      await other.load();
      expect(other.origin, isNull);
      final app = service.connect();
      await app.load();
      expect(app.registrationPending, isTrue);
      expect(app.needsStatusCheck, isFalse);
      expect(app.uploadPending, isFalse);
      expect(app.canPair, isFalse);
      await app.checkStatus();
      await expectLater(
        app.join(Uri.parse('https://other.example.org'), _invite),
        _problem('解除'),
      );
      expect(service.methods, ['GET', 'POST']);
      lose = false;
      await app.join(_server, _invite);
      expect(keys, hasLength(1));
      expect(app.registrationPending, isFalse);
      expect(app.registrationOnly, isTrue);
      expect(app.active, isFalse);
      expect(restarted.data, isNot(contains(_invite)));
      expect(await app.share(_server, sample()), ShareOutcome.created);
      expect(app.registrationOnly, isFalse);
      expect(service.methods, ['GET', 'POST', 'POST', 'PUT']);
      expect(service.shared.keys.single, keys.single);
      expect(service.shared.values.single, jsonDecode(jsonEncode(sample())));
    },
  );

  test('a consumed invitation recovers on 409 with proof for the same key after restart', () async {
    final service = _Service();
    String? owner;
    service.management = (method, url, key, body, check) async {
      if (owner == null) {
        owner = key;
        throw const SocketException('lost 204');
      }
      expect(key, owner);
      if (method == 'POST') return _reply(409);
      expect(url, _server.resolve('/share/connections'));
      expect(body, isEmpty);
      return _reply(200, {..._list([]), 'quotaBytes': 4096});
    };
    await expectLater(
      service.connect().join(_server, _invite),
      throwsA(isA<SocketException>()),
    );
    final store = _ReadOnlyStorage(service.storage.values.values.single)
      ..writable = true;
    service.overrideStorage = store;
    final app = service.connect();
    await app.load();
    expect(await app.join(_server, _invite), JoinOutcome.recovered);
    expect(service.methods, ['GET', 'POST', 'POST', 'GET']);
    expect(app.registrationPending, isFalse);
    expect(app.registrationOnly, isTrue);
    expect(app.canPair, isFalse);
    expect(store.data, isNot(contains(_invite)));
    service.overrideStorage = _ReadOnlyStorage(store.data)..writable = true;
    final reopened = service.connect();
    await reopened.load();
    expect(reopened.registrationPending, isFalse);
    expect(await reopened.share(_server, sample()), ShareOutcome.created);
    expect(service.shared.keys.single, owner);
  });

  test('join recovery requires a valid list with a quota and unchanged account and record', () async {
    for (final failure in [
      'offline',
      'missing',
      'invalid',
      'account',
      'record',
    ]) {
      final service = _Service();
      var current = true;
      final app = GakujoConnector(
        account: 'student-a',
        current: () => current,
        storage: service.storage,
        request: service.send,
      );
      final store = service.storage.values;
      service.management = (method, url, key, body, check) async {
        if (method == 'POST') {
          if (service.methods.length == 2) throw const SocketException('lost');
          return _reply(409);
        }
        if (failure == 'offline') throw const SocketException('offline');
        if (failure == 'missing') return _reply(200, _list([]));
        if (failure == 'account') current = false;
        if (failure == 'record') store[store.keys.single] = '{}';
        return _reply(200, {
          ..._list([if (failure == 'invalid') _grant('bad')]),
          'quotaBytes': 4096,
        });
      };
      await expectLater(
        app.join(_server, _invite),
        throwsA(isA<SocketException>()),
      );
      final saved = store.values.single;
      await expectLater(app.join(_server, _invite), switch (failure) {
        'offline' => throwsA(isA<SocketException>()),
        'account' || 'record' => _problem('変わりました'),
        'invalid' => _problem('接続先'),
        _ => _problem('別の登録'),
      });
      expect(service.methods, ['GET', 'POST', 'POST', 'GET']);
      expect(app.registrationPending, isTrue);
      expect(store.values.single, failure == 'record' ? '{}' : saved);
    }
  });

  test(
    'join cancels before sending an invitation if the account changes',
    () async {
      final storage = MemorySecureStorage();
      var current = true;
      var sent = false;
      final app = GakujoConnector(
        account: 'student-a',
        current: () => current,
        storage: storage,
        request: (method, url, key, body, check) async {
          if (method == 'GET') return discovery(url, key, body);
          current = false;
          check();
          sent = true;
          return _reply(204);
        },
      );
      await expectLater(app.join(_server, _invite), _problem('変わりました'));
      expect(sent, isFalse);
      expect(storage.values.values.single, isNot(contains(_invite)));
    },
  );

  test(
    'inactive status after a lost first PUT preserves an invited owner',
    () async {
      final service = _Service()
        ..management = (method, url, key, body, check) async => _reply(204);
      final app = service.connect();
      await app.join(_server, _invite);
      final saved = service.storage.values.values.single;
      service.loseReply = true;
      service.putStatus = 503;
      await expectLater(
        app.share(_server, sample()),
        throwsA(isA<SocketException>()),
      );
      expect(app.needsStatusCheck, isTrue);
      await app.checkStatus();
      expect(app.registrationOnly, isTrue);
      expect(app.cleanupRequired, isFalse);
      expect(service.storage.values.values.single == saved, isTrue);
      expect(await service.stop(), DeviceDisconnectResult.disconnected);
      expect(service.methods, ['GET', 'POST', 'PUT', 'GET', 'DELETE']);
      expect(service.storage.values.values.single, '{}');
    },
  );

  for (final changeAccount in [false, true]) {
    test(
      'lost join after an unanswered PUT survives restart and bulk removal (account change=$changeAccount)',
      () async {
        final service = _Service()
          ..loseReply = true
          ..putStatus = 403;
        var current = true;
        final app = GakujoConnector(
          account: 'student-a',
          current: () => current,
          storage: service.storage,
          request: service.send,
        );
        await expectLater(
          app.share(_server, sample(classes: false)),
          throwsA(isA<SocketException>()),
        );
        final store = service.storage.values;
        final owner = jsonDecode(store.values.single)['student-a']['key'];
        var joined = false;
        service.management = (method, url, key, body, check) async {
          expect(key, owner);
          if (method == 'GET') {
            expect(url.path, '/share/connections');
            return _reply(200, {..._list([]), 'quotaBytes': 4096});
          }
          expect(url.path, '/share/join');
          if (joined) return _reply(409);
          joined = true;
          if (!changeAccount) throw const SocketException('lost 204');
          current = false;
          return _reply(204);
        };
        await expectLater(
          app.join(_server, _invite),
          changeAccount ? _problem('変わりました') : throwsA(isA<SocketException>()),
        );
        expect(store.values.single, isNot(contains(_invite)));
        final restarted = _ReadOnlyStorage(store.values.single)
          ..writable = true;
        service.overrideStorage = restarted;
        final retry = service.connect();
        await retry.load();
        expect(retry.registrationPending, isTrue);
        expect(retry.uploadPending, isTrue);
        expect(retry.sharedClasses, isFalse);
        expect(await retry.join(_server, _invite), JoinOutcome.recovered);
        expect(retry.canPair, isFalse);
        await retry.checkStatus();
        expect(retry.registrationOnly, isTrue);
        expect(retry.registrationPending, isFalse);
        expect(retry.cleanupRequired, isFalse);
        expect(restarted.data, isNot(contains(_invite)));
        expect(await service.stop(), DeviceDisconnectResult.disconnected);
        expect(service.methods, [
          'GET',
          'PUT',
          'POST',
          'POST',
          'GET',
          'GET',
          'DELETE',
        ]);
        expect(service.deletedKey, owner);
        expect(restarted.data, '{}');
      },
    );
  }

  test(
    'a new invitation cannot erase a confirmed registration when it fails',
    () async {
      final service = _Service()
        ..management = (method, url, key, body, check) async => _reply(204);
      final app = service.connect();
      expect(await app.join(_server, _invite), JoinOutcome.accepted);
      final saved = service.storage.values.values.single;
      for (final lost in [false, true]) {
        service.management = (method, url, key, body, check) async {
          if (lost) throw const SocketException('lost');
          return _reply(409);
        };
        await expectLater(
          app.join(_server, 'b' * 32),
          lost ? throwsA(isA<SocketException>()) : _problem('別の登録'),
        );
        expect(service.storage.values.values.single, saved);
        expect(app.registrationPending, isFalse);
        expect(app.registrationOnly, isTrue);
      }
      expect(service.methods, ['GET', 'POST', 'POST', 'POST']);
    },
  );

  test(
    'quota recovery preserves the verified scope of a legacy share',
    () async {
      final service = _Service();
      await service.connect().share(_server, sample(classes: false));
      final legacy = jsonDecode(service.storage.values.values.single);
      legacy['student-a'].remove('registration');
      service.overrideStorage = _ReadOnlyStorage(jsonEncode(legacy))
        ..writable = true;
      service.management = (method, url, key, body, check) async =>
          _reply(200, {..._list([]), 'quotaBytes': 4096});
      final app = service.connect();
      await app.load();
      await app.checkStatus();
      final shared = app.lastShared;
      expect(shared, isNotNull);
      await app.connections();
      expect(app.lastShared, shared);
      expect(app.sharedClasses, isFalse);
      expect(app.canPair, isTrue);
      expect(service.methods, ['GET', 'PUT', 'GET', 'GET']);
    },
  );

  for (final probe in ['retry', 'connections', 'none']) {
    test(
      'legacy unanswered PUT keeps a possible device after inactive status ($probe)',
      () async {
        final service = _Service();
        final owner = 'a' * 43;
        final store = _ReadOnlyStorage(
          jsonEncode({
            'student-a': {
              'origin': _server.origin,
              'key': owner,
              'classes': false,
              'assignments': true,
            },
          }),
        )..writable = true;
        service.overrideStorage = store;
        service.management = (method, url, key, body, check) async {
          expect(key, owner);
          if (url.path == '/share/join') return _reply(409);
          expect(url.path, '/share/connections');
          return _reply(200, {..._list([]), 'quotaBytes': 4096});
        };
        final app = service.connect();
        await app.load();
        if (probe == 'retry') {
          expect(await app.join(_server, _invite), JoinOutcome.recovered);
        } else if (probe == 'connections') {
          await app.connections();
        }
        await app.checkStatus();
        expect(app.registrationOnly, isTrue);
        expect(app.registrationPending, probe == 'none');
        expect(await service.stop(), DeviceDisconnectResult.disconnected);
        expect(service.deletedKey, owner);
        expect(service.methods, [
          if (probe == 'retry') 'POST',
          if (probe != 'none') 'GET',
          'GET',
          'DELETE',
        ]);
        expect(store.data, '{}');
      },
    );
  }

  test(
    'join refusals preserve a share and success requires checking its status',
    () async {
      final service = _Service();
      final app = service.connect();
      await app.share(_server, sample(classes: false));
      final before = service.storage.values.values.single;
      final key = service.shared.keys.single;
      service.methods.clear();
      for (final (status, reason) in [
        (400, '無効'),
        (403, '停止'),
        (404, '対応していません'),
        (409, '別の登録'),
        (429, '待って'),
        (507, '運営者'),
        (503, '再試行'),
        (204, ''),
      ]) {
        service.management = (method, url, sent, bytes, check) async {
          expect(sent, key);
          expect(url, _server.resolve('/share/join'));
          return _reply(status, {'other': _invite});
        };
        if (status == 204) {
          await app.join(_server, _invite);
          expect(app.active, isFalse);
          expect(app.lastShared, isNull);
          expect(app.canPair, isFalse);
          expect(app.needsStatusCheck, isTrue);
          await app.checkStatus();
          expect(service.methods.removeLast(), 'GET');
        } else {
          await expectLater(app.join(_server, _invite), _problem(reason));
          expect(service.storage.values.values.single, before);
        }
        expect(app.canPair, isTrue);
        expect(app.lastShared, isNotNull);
        expect(app.sharedClasses, isFalse);
        expect(app.registrationOnly, isFalse);
        expect(service.methods.removeLast(), 'POST');
      }
      expect(service.methods, isEmpty);
      expect(service.storage.values.values.single, isNot(contains(_invite)));
      expect(service.shared.keys.single, key);
    },
  );

  test('invite, suspension, personal limit and quota refusals keep confirmed share', () async {
    final service = _Service();
    final app = service.connect();
    await app.share(_server, sample(assignments: false));
    final before = service.storage.values.values.single;
    final shared = jsonEncode(service.shared);
    for (final (status, body, hint) in [
      (403, '{"error":"invite_required"}', '招待コード'),
      (403, '{"error":"suspended"}', '停止'),
      (409, '{"error":"personal_limit"}', '個人用'),
      (
        507,
        '{"error":"quota","usedBytes":5,"quotaBytes":7,"requiredBytes":9}',
        '使用中　5 バイト\n上限　7 バイト\n更新後の合計　9 バイト',
      ),
      (
        507,
        '{"error":"quota","usedBytes":5.0,"quotaBytes":7,"requiredBytes":9}',
        '運営者',
      ),
      (
        507,
        '{"error":"quota","usedBytes":-1,"quotaBytes":7,"requiredBytes":9}',
        '運営者',
      ),
      (507, 'legacy', '運営者'),
      (403, _invite, '接続先'),
      (409, '{}', '接続先'),
    ]) {
      service.putStatus = status;
      service.putBody = body;
      await expectLater(app.share(_server, sample()), _problem(hint));
      expect(service.storage.values.values.single, before);
      expect(jsonEncode(service.shared), shared);
      if (body.contains('suspended') ||
          body.contains('invite_required') ||
          body.contains('personal_limit')) {
        expect(app.canPair, isFalse);
        expect(app.needsStatusCheck, isTrue);
        await app.checkStatus();
      }
      expect(app.canPair, isTrue);
      expect(app.lastUploadUnconfirmed, isFalse);
    }
  });

  test(
    'paused issuance keeps the key and allows status checks after resume',
    () async {
      final service = _Service();
      final app = service.connect();
      await app.share(_server, sample());
      final before = service.storage.values.values.single;
      for (final issue in [app.issueCode, app.issueReadToken]) {
        service.suspended = true;
        await expectLater(issue(), _problem('停止'));
        expect(app.expired, isFalse);
        expect(app.needsStatusCheck, isTrue);
        service.statusResponse = 403;
        service.statusBody = '{"error":"suspended"}';
        await expectLater(app.checkStatus(), _problem('停止'));
        expect(service.storage.values.values.single, before);
        service.suspended = false;
        service.statusResponse = 200;
        service.statusBody = null;
        await app.checkStatus();
        expect(app.canPair, isTrue);
      }
    },
  );

  test(
    'uncertain gateway responses cannot confirm a previous selection',
    () async {
      for (final status in [502, 503, 504]) {
        final service = _Service();
        final app = service.connect();
        await app.share(_server, sample(assignments: false));
        final key = service.shared.keys.single;
        service.putStatus = status;
        await expectLater(app.share(_server, sample()), _problem('接続先'));
        expect(app.lastUploadUnconfirmed, isTrue);
        expect(app.canPair, isFalse);
        expect(app.needsStatusCheck, isTrue);
        expect(app.lastShared, isNull);
        expect(service.storage.values.values.single, contains(key));
        await app.revoke();
        expect(service.shared, isEmpty);
      }
    },
  );

  test(
    'connections enforce 1 MiB and reject malformed or incomplete lists',
    () async {
      final service = _Service();
      final app = service.connect();
      await app.share(_server, sample());
      final valid = _grant('a' * 64);
      final response = _reply(200, _list([valid]));
      var reply = response;
      service.management = (method, url, key, body, check) async => reply;
      final max = [
        ...response.bytes,
        ...List.filled(1024 * 1024 - response.bytes.length, 32),
      ];
      reply = StarSyncHttpResponse(200, _Headers(), max);
      expect((await app.connections()).items.single.name, '予定の確認');
      final invalid = [
        _reply(404),
        _reply(204),
        _reply(200, []),
        StarSyncHttpResponse(200, _Headers(), [...max, 32]),
        StarSyncHttpResponse(200, _Headers(), [0xff]),
        _reply(200, {'connections': [], 'usedBytes': 0}),
        _reply(200, {..._list([]), 'usedBytes': -1}),
        _reply(200, {..._list([]), 'quotaBytes': '10'}),
        _reply(200, _list([valid, valid])),
        for (final patch in [
          {'id': 'A' * 64},
          {'id': 'b' * 63},
          {'id': '../share'},
          {'type': 'other'},
          {'name': null},
          {'host': 1},
          {'createdAt': '123'},
          {'createdAt': 99999999999999},
        ])
          _reply(
            200,
            _list([
              valid,
              {...valid, 'id': 'b' * 64, ...patch},
            ]),
          ),
      ];
      for (final bad in invalid) {
        reply = bad;
        await expectLater(app.connections(), _problem('接続先'));
      }
      expect(app.canPair, isTrue);
      expect(service.methods, isNot(contains('DELETE')));
    },
  );

  for (final change in ['account', 'record']) {
    test(
      'join and grant actions ignore late replies after changing the $change',
      () async {
        for (final action in ['join', 'list', 'remove']) {
          final service = _Service();
          await service.connect().share(_server, sample());
          final store = service.storage.values;
          final original = store.values.single;
          final expected = jsonDecode(original);
          if (action == 'join') {
            expected['student-a']['registration'] = 'pending';
          }
          final beforeChange = jsonEncode(expected);
          var current = true;
          var changeNow = false;
          late int writesBeforeChange;
          service.management = (method, url, key, body, check) async {
            if (changeNow) {
              // Only the pre-send attempt may differ. A late response must
              // never write to either the old or the replacement record.
              expect(store.values.single, beforeChange);
              writesBeforeChange = service.storage.writeKeys.length;
              if (change == 'account') {
                current = false;
              } else {
                store[store.keys.single] = '{}';
              }
            }
            return method == 'GET'
                ? _reply(200, _list([_grant('a' * 64)]))
                : _reply(204);
          };
          final app = GakujoConnector(
            account: 'student-a',
            current: () => current,
            request: service.send,
            storage: service.storage,
          );
          await app.load();
          final item = (await app.connections()).items.single;
          changeNow = true;
          await expectLater(switch (action) {
            'join' => app.join(_server, _invite),
            'list' => app.connections(),
            _ => app.revokeConnection(item),
          }, _problem('変わりました'));
          expect(service.storage.writeKeys, hasLength(writesBeforeChange));
          expect(
            store.values.single,
            change == 'account' ? beforeChange : '{}',
          );
          service.methods.clear();
          await expectLater(app.revokeConnection(item), _problem('変わりました'));
          expect(service.methods, isEmpty);
        }
      },
    );
  }

  test('a preview belongs only to the account that captured it', () async {
    final service = _Service();
    final a = service.connect(), b = service.connect('student-b');
    final first = sample();
    final second = sample(account: 'student-b');
    await a.share(_server, first);
    await b.share(_server, second);
    expect(service.shared, hasLength(2));
    expect(service.shared.values, [
      jsonDecode(jsonEncode(first)),
      jsonDecode(jsonEncode(second)),
    ]);
    expect(jsonEncode(service.shared), isNot(contains('student-')));
    final saved = service.storage.values.values.single;
    service.methods.clear();
    await expectLater(b.share(_server, first), _problem('アカウント'));
    await expectLater(a.share(_server, second), _problem('アカウント'));
    expect(service.methods, isEmpty);
    expect(service.storage.values.values.single, saved);
  });

  testWidgets('a mismatched preview is never displayed or copied', (tester) async {
    final service = _Service();
    await _open(tester, service, agenda: sample(account: 'student-b'));
    await _tap(tester, '内容を確認');
    expect(find.textContaining('別のアカウント'), findsOneWidget);
    expect(find.textContaining('別の学生'), findsNothing);
    expect(find.text('コピー'), findsNothing);
    expect(find.text('共有する'), findsNothing);
    expect(service.methods, isEmpty);
  });

  test('switching account cancels queued uploads and pairing', () async {
    final service = _Service();
    var current = true;
    final app = GakujoConnector(
      account: 'student-a',
      current: () => current,
      storage: service.storage,
      request: service.send,
    );
    await app.share(_server, sample());
    service.methods.clear();
    final upload = app.share(_server, sample(classes: false));
    final pair = app.issueCode();
    final token = app.issueReadToken();
    current = false;
    for (final result in [upload, pair, token]) {
      await expectLater(result, _problem('ログイン状態'));
    }
    expect(service.methods, isEmpty);
  });

  test('a grant selected for one owner cannot be deleted by another', () async {
    final service = _Service();
    final a = service.connect(), b = service.connect('student-b');
    await a.share(_server, sample());
    await b.share(_server, sample(account: 'student-b'));
    service.management = (method, url, key, body, check) async =>
        _reply(200, _list([_grant('a' * 64)]));
    final selected = (await a.connections()).items.single;
    await expectLater(b.revokeConnection(selected), _problem('変わりました'));
    expect(service.methods, isNot(contains('DELETE')));
  });

  void smallPhone(WidgetTester tester) {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets(
    'checking connections confirms a lost join and binds grants to the saved record',
    (tester) async {
      final service = _Service();
      final grant = _grant('a' * 64);
      var removed = false;
      service.management = (method, url, key, body, check) async {
        if (method == 'POST') throw const SocketException('lost 204');
        if (method == 'DELETE') {
          expect(url.path, '/share/connections/${grant['id']}');
          removed = true;
          return _reply(204);
        }
        return _reply(200, {
          ..._list([if (!removed) grant]),
          'quotaBytes': 4096,
        });
      };
      await expectLater(
        service.connect().join(_server, _invite),
        throwsA(isA<SocketException>()),
      );
      await _open(tester, service);
      expect(find.textContaining('登録結果は未確認'), findsOneWidget);
      await _tap(tester, '接続先と保存容量');
      expect(find.text('この端末の登録を確認しました。'), findsOneWidget);
      await _tap(tester, 'この接続を解除');
      await _tap(tester, 'この接続先だけ解除');
      expect(removed, isTrue);
      await _tap(tester, '戻る');
      expect(find.textContaining('端末を登録済み'), findsOneWidget);
      expect(find.textContaining('登録結果は未確認'), findsNothing);
      expect(find.text('ペアリングコードを発行'), findsNothing);
      expect(service.methods, ['GET', 'POST', 'GET', 'DELETE', 'GET']);
    },
  );

  testWidgets(
    'an unanswered join keeps the share scope and registration checks separate',
    (tester) async {
      smallPhone(tester);
      final service = _Service();
      final app = service.connect();
      await app.share(_server, sample(assignments: false));
      final owner = service.shared.keys.single;
      service.management = (method, url, key, body, check) async {
        expect(key, owner);
        if (method == 'POST') throw const SocketException('lost');
        return _reply(200, {..._list([]), 'quotaBytes': 4096});
      };
      await expectLater(
        app.join(_server, _invite),
        throwsA(isA<SocketException>()),
      );
      final store = _ReadOnlyStorage(service.storage.values.values.single)
        ..writable = true;
      service.overrideStorage = store;
      await _open(tester, service);
      expect(find.textContaining('登録結果は未確認'), findsOneWidget);
      expect(find.textContaining('共有状況は未確認'), findsOneWidget);
      await _tap(tester, '接続先と保存容量');
      expect(find.text('この端末の登録を確認しました。'), findsOneWidget);
      await _tap(tester, '戻る');
      expect(find.text('ペアリングコードを発行'), findsNothing);
      expect(find.textContaining('登録結果は未確認'), findsNothing);
      await _tap(tester, '共有状況を確認');
      expect(find.text('共有中　授業予定'), findsOneWidget);
      expect(find.text('ペアリングコードを発行'), findsOneWidget);
      expect(service.methods, ['GET', 'PUT', 'POST', 'GET', 'GET']);
      expect(store.data, isNot(contains(_invite)));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a different invitation cannot claim success when the old device is recovered',
    (tester) async {
      smallPhone(tester);
      final service = _Service();
      final other = 'b' * 32;
      String? owner;
      service.management = (method, url, key, body, check) async {
        if (owner == null) {
          owner = key;
          expect(jsonDecode(utf8.decode(body)), {'code': _invite});
          throw const SocketException('lost 204');
        }
        expect(key, owner);
        if (method == 'POST') {
          expect(jsonDecode(utf8.decode(body)), {'code': other});
          return _reply(409);
        }
        return _reply(200, {..._list([]), 'quotaBytes': 4096});
      };
      await expectLater(
        service.connect().join(_server, _invite),
        throwsA(isA<SocketException>()),
      );
      final store = _ReadOnlyStorage(service.storage.values.values.single)
        ..writable = true;
      service.overrideStorage = store;
      await _open(tester, service);
      await _tap(tester, '招待コードを使う');
      await tester.enterText(find.widgetWithText(TextField, '招待コード'), other);
      await _tap(tester, '登録する');
      expect(find.textContaining('端末を登録しました'), findsNothing);
      expect(find.textContaining('既存の登録'), findsOneWidget);
      expect(find.textContaining('今回の招待コードが使われたかは確認できません'), findsOneWidget);
      expect(find.textContaining('端末を登録済み'), findsOneWidget);
      for (final code in [_invite, other]) {
        expect(find.textContaining(code), findsNothing);
        expect(store.data, isNot(contains(code)));
      }
      expect(service.methods, ['GET', 'POST', 'POST', 'GET']);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'invite_required on the first PUT requires re-registration after restart',
    (tester) async {
      smallPhone(tester);
      final service = _Service()
        ..putStatus = 403
        ..management = (method, url, key, body, check) async => _reply(204);
      final app = service.connect();
      await app.join(_server, _invite);
      final saved = service.storage.values.values.single;
      final owner = jsonDecode(saved)['student-a']['key'];
      for (final (body, hint) in [
        ('{"error":"suspended"}', '停止'),
        ('{"error":"unknown"}', '接続先'),
        ('invalid', '接続先'),
      ]) {
        service.putBody = body;
        await expectLater(app.share(_server, sample()), _problem(hint));
        expect(service.storage.values.values.single, saved);
      }
      service.putBody = '{"error":"invite_required"}';
      await expectLater(app.share(_server, sample()), _problem('再登録'));
      final store = _ReadOnlyStorage(service.storage.values.values.single)
        ..writable = true;
      expect(store.data, contains(owner));
      service.overrideStorage = store;
      await _open(tester, service);
      expect(find.textContaining('登録済み'), findsNothing);
      expect(find.textContaining('再登録'), findsOneWidget);
      expect(find.textContaining('登録結果は未確認'), findsNothing);
      expect(find.text('共有状況を確認'), findsNothing);
      expect(find.text('ペアリングコードを発行'), findsNothing);
      await _tap(tester, '招待コードを使う');
      await tester.enterText(find.widgetWithText(TextField, '招待コード'), 'b' * 32);
      await _tap(tester, '登録する');
      expect(find.textContaining('再登録'), findsNothing);
      expect(find.textContaining('端末を登録しました'), findsOneWidget);
      expect(find.textContaining('端末を登録済み'), findsOneWidget);
      expect(store.data, saved);
      expect(service.shared, isEmpty);
      expect(service.methods, [
        'GET',
        'POST',
        'PUT',
        'PUT',
        'PUT',
        'PUT',
        'POST',
      ]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'rejoining after admin removal hides the previous scope until checked',
    (tester) async {
      final service = _Service()
        ..management = (method, url, key, body, check) async => _reply(204);
      final app = service.connect();
      await app.join(_server, _invite);
      await app.share(_server, sample(assignments: false));
      await _open(tester, service);
      expect(find.text('共有中　授業予定'), findsOneWidget);
      service.shared.clear();
      service.methods.clear();
      await _tap(tester, '招待コードを使う');
      await tester.enterText(find.widgetWithText(TextField, '招待コード'), 'a' * 32);
      await _tap(tester, '登録する');
      expect(find.textContaining('共有中　'), findsNothing);
      expect(find.textContaining('前回の共有　'), findsNothing);
      expect(find.text('ペアリングコードを発行'), findsNothing);
      for (final issue in [app.issueCode, app.issueReadToken]) {
        await expectLater(issue(), _problem('確認'));
      }
      expect(service.methods, ['POST']);
      await _tap(tester, '共有状況を確認');
      expect(find.textContaining('端末を登録済み'), findsOneWidget);
      expect(find.text('記録の削除を再試行'), findsNothing);
      expect(service.methods, ['POST', 'GET']);
    },
  );

  testWidgets(
    'join quota refusal explains unused invitation without exposing usage or changing the share',
    (tester) async {
      smallPhone(tester);
      final service = _Service()
        ..management = (method, url, key, body, check) async =>
            _reply(507, {'error': 'quota'});
      await service.connect().share(_server, sample(assignments: false));
      final before = service.storage.values.values.single;
      final shared = jsonEncode(service.shared);
      await _open(tester, service);
      await _tap(tester, '招待コードを使う');
      await tester.enterText(find.widgetWithText(TextField, '招待コード'), _invite);
      await _tap(tester, '登録する');
      expect(find.textContaining('招待コードは未使用'), findsOneWidget);
      expect(find.textContaining('容量を増やせるか管理者に相談'), findsOneWidget);
      expect(find.textContaining('バイト'), findsNothing);
      expect(find.textContaining(_invite), findsNothing);
      await _tap(tester, '戻る');
      expect(find.text('共有中　授業予定'), findsOneWidget);
      expect(find.text('ペアリングコードを発行'), findsOneWidget);
      expect(service.storage.values.values.single, before);
      expect(jsonEncode(service.shared), shared);
      expect(service.methods, ['GET', 'PUT', 'POST']);
    },
  );

  testWidgets(
    'a malformed invitation replaces the hint on a narrow phone without sending',
    (tester) async {
      smallPhone(tester);
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final service = _Service()
        ..management = (method, url, key, body, check) async => _reply(400);
      await _open(tester, service, defaultOrigin: '');
      await _tap(tester, '招待コードを使う');
      final url = find.widgetWithText(TextField, 'MCP サーバー URL');
      final input = find.widgetWithText(TextField, '招待コード');
      TextField field() => tester.widget<TextField>(input);
      await tester.enterText(url, 'https://lab.example.org/mcp');
      await tester.pumpAndSettle();
      expect(find.text('登録先　https://lab.example.org'), findsOneWidget);
      final hint = field().decoration!.helperText!;
      expect(hint, contains('32文字'));
      await tester.enterText(input, '1234');
      await _tap(tester, '登録する');
      expect(field().controller!.text, isEmpty);
      expect(service.methods, isEmpty);
      expect(service.storage.values, isEmpty);
      expect(find.textContaining('32文字'), findsOneWidget);
      expect(find.text(hint), findsNothing);
      expect(field().decoration!.error, isNotNull);
      final error = tester.widget<Text>(find.textContaining('32文字')).data!;
      expect(error, contains('32文字'));
      expect(error, contains('a〜f'));
      expect(
        find.ancestor(of: find.text(error), matching: input),
        findsOneWidget,
      );
      expect(
        tester.getSemantics(find.text(error)).flagsCollection.isLiveRegion,
        isTrue,
      );
      await tester.enterText(input, 'abcd');
      await tester.pumpAndSettle();
      expect(field().decoration!.error, isNull);
      expect(find.text(hint), findsOneWidget);
      await _tap(tester, '登録する');
      expect(find.text(error), findsOneWidget);
      await tester.enterText(url, _server.resolve('/mcp').toString());
      await tester.pumpAndSettle();
      expect(field().decoration!.error, isNull);
      expect(service.methods, isEmpty);
      await tester.enterText(input, _invite);
      await _tap(tester, '登録する');
      expect(service.methods, ['GET', 'POST']);
      expect(field().controller!.text, isEmpty);
      expect(field().decoration!.error, isNull);
      expect(find.textContaining('招待コードが無効です'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'join without capturing data, restart and remove an unshared device',
    (tester) async {
      smallPhone(tester);
      final service = _Service()
        ..management = (method, url, key, body, check) async => _reply(204);
      await _open(
        tester,
        service,
        defaultOrigin: '',
        academicCapture: (_) => throw StateError('unexpected capture'),
      );
      await _tap(tester, '招待コードを使う');
      final url = find.widgetWithText(TextField, 'MCP サーバー URL');
      final input = find.widgetWithText(TextField, '招待コード');
      expect(input, findsNothing);
      await tester.enterText(url, _server.origin);
      await tester.pumpAndSettle();
      expect(find.text('登録先　${_server.origin}'), findsOneWidget);
      expect(tester.widget<TextField>(input).obscureText, isTrue);
      await tester.enterText(input, _invite);
      await tester.enterText(url, 'https://other.example.org');
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(input).controller!.text, isEmpty);
      await tester.enterText(url, _server.origin);
      await tester.enterText(input, _invite);
      expect(service.methods, isEmpty);
      await _tap(tester, '登録する');
      expect(service.methods, ['GET', 'POST']);
      expect(find.textContaining('共有はまだ作成していません'), findsOneWidget);
      expect(find.textContaining(_invite), findsNothing);
      await tester.pumpWidget(const SizedBox());
      final restarted = _ReadOnlyStorage(service.storage.values.values.single)
        ..writable = true;
      service.overrideStorage = restarted;
      await _open(tester, service);
      expect(find.text(_server.host), findsOneWidget);
      expect(find.textContaining('共有はまだ作成していません'), findsOneWidget);
      expect(find.textContaining('共有状況が不明'), findsNothing);
      expect(find.text('共有状況を確認'), findsNothing);
      expect(find.text('ペアリングコードを発行'), findsNothing);
      await _tap(tester, '接続を解除');
      expect(service.methods, ['GET', 'POST']);
      await _tap(tester, '削除して解除');
      expect(service.methods, ['GET', 'POST', 'DELETE']);
      expect(restarted.data, '{}');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'self-hosted invitation keeps the preview and needs a separate share tap',
    (tester) async {
      smallPhone(tester);
      final service = _Service()
        ..putStatus = 403
        ..putBody = '{"error":"invite_required"}';
      var joinStatus = 404;
      service.management = (method, url, key, body, check) async =>
          _reply(joinStatus, {'secret': _invite});
      await _open(
        tester,
        service,
        defaultOrigin: 'https://default.example.org',
      );
      await _tap(tester, '内容を確認');
      await _tap(tester, '自分のMCPサーバーを使う');
      await tester.enterText(
        find.widgetWithText(TextField, 'MCP サーバー URL'),
        _server.resolve('/mcp').toString(),
      );
      await tester.pumpAndSettle();
      await _tap(tester, '共有する');
      expect(find.textContaining('招待が必要'), findsOneWidget);
      await _tap(tester, '招待コードを使う');
      expect(find.text('登録先　${_server.origin}'), findsOneWidget);
      final input = find.widgetWithText(TextField, '招待コード');
      await tester.enterText(input, _invite);
      await _tap(tester, '戻る');
      expect(service.methods, ['GET', 'PUT']);
      await _tap(tester, '招待コードを使う');
      expect(tester.widget<TextField>(input).controller!.text, isEmpty);
      await tester.enterText(input, _invite);
      await _tap(tester, '登録する');
      expect(find.textContaining('対応していません'), findsOneWidget);
      expect(tester.widget<TextField>(input).controller!.text, isEmpty);
      expect(find.textContaining(_invite), findsNothing);
      joinStatus = 204;
      await tester.enterText(input, _invite);
      await _tap(tester, '登録する');
      expect(find.textContaining('今日の課題'), findsOneWidget);
      expect(service.methods, ['GET', 'PUT', 'GET', 'POST', 'GET', 'POST']);
      final registered = service.storage.values.values.single;
      expect(registered, isNot(contains(_invite)));
      service.putStatus = 507;
      service.putBody =
          '{"error":"quota","usedBytes":8,"quotaBytes":9,"requiredBytes":10}';
      await _tap(tester, '共有する');
      expect(find.textContaining('更新後の合計　10 バイト'), findsOneWidget);
      expect(find.textContaining('超過分　1 バイト'), findsOneWidget);
      expect(service.storage.values.values.single, registered);
      expect(service.shared, isEmpty);
      service.putStatus = 204;
      await _tap(tester, '共有する');
      expect(service.methods.sublist(6), ['PUT', 'PUT', 'POST']);
      expect(
        service.shared.keys.single,
        jsonDecode(registered)['student-a']['key'],
      );
      expect(find.textContaining('再接続'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'narrow connections view distinguishes failure, empty and revoked, rechecks after DELETE',
    (tester) async {
      smallPhone(tester);
      final service = _Service();
      await service.connect().share(_server, sample());
      final before = service.storage.values.values.single;
      final owner = service.shared.keys.single;
      final oauth = _grant('a' * 64);
      final token = _grant('b' * 64, token: true);
      final grants = <Map<String, Object?>>[];
      var getStatus = 404;
      var deleteStatus = 200;
      final requests = <String>[];
      service.management = (method, url, key, body, check) async {
        expect(key, owner);
        expect(body, isEmpty);
        requests.add(method);
        if (method == 'GET') {
          expect(url, _server.resolve('/share/connections'));
          return _reply(getStatus, {..._list(grants), 'quotaBytes': 4096});
        }
        expect(method, 'DELETE');
        expect(url, _server.resolve('/share/connections/${token['id']}'));
        if (deleteStatus == 204) grants.remove(token);
        return _reply(deleteStatus);
      };
      await _open(tester, service);
      expect(requests, isEmpty);
      await _tap(tester, '接続先と保存容量');
      expect(find.textContaining('対応状況'), findsOneWidget);
      expect(find.textContaining('接続中のサービスはありません'), findsNothing);
      getStatus = 200;
      await _tap(tester, '再読み込み');
      expect(find.textContaining('接続中のサービスはありません'), findsOneWidget);
      grants.addAll([oauth, token]);
      await _tap(tester, '再読み込み');
      expect(find.textContaining('自己申告'), findsWidgets);
      expect(find.textContaining('読み取り専用です'), findsOneWidget);
      expect(find.textContaining('app.example.org'), findsOneWidget);
      expect(find.textContaining('2026-01-01 09:00 JST'), findsOneWidget);
      expect(find.textContaining('4096 バイト'), findsOneWidget);
      expect(find.textContaining('1024 バイト'), findsOneWidget);
      expect(find.text('読み取り専用トークン'), findsOneWidget);
      expect(find.textContaining('b' * 64), findsNothing);
      expect(find.textContaining(owner), findsNothing);
      await _tap(tester, 'この接続を解除', last: true);
      expect(find.textContaining('取得済みの内容は削除されません'), findsOneWidget);
      await _tap(tester, '戻る');
      expect(requests, ['GET', 'GET', 'GET']);
      await _tap(tester, 'この接続を解除', last: true);
      await _tap(tester, 'この接続先だけ解除');
      expect(find.textContaining('解除を確認できません'), findsOneWidget);
      expect(find.text('読み取り専用トークン'), findsOneWidget);
      deleteStatus = 204;
      await _tap(tester, 'この接続を解除', last: true);
      await _tap(tester, 'この接続先だけ解除');
      expect(requests.sublist(3), ['DELETE', 'GET', 'DELETE', 'GET']);
      expect(find.textContaining('接続先を解除しました'), findsOneWidget);
      expect(find.text('読み取り専用トークン'), findsNothing);
      expect(find.textContaining('app.example.org'), findsOneWidget);
      expect(service.storage.values.values.single, before);
      expect(service.shared.keys.single, owner);
      await _tap(tester, '戻る');
      expect(find.textContaining('共有中　'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'connection pages hide echoed secrets and clear stale results on failure',
    (tester) async {
      smallPhone(tester);
      final service = _Service();
      await service.connect().share(_server, sample());
      final saved = service.storage.values.values.single;
      final owner = service.shared.keys.single;
      final token = 'mbg_${'1' * 64}';
      var offline = false;
      service.management = (method, url, key, body, check) async {
        if (offline) throw SocketException('lost $owner $token $_invite');
        return _reply(
          200,
          _list([
            for (var i = 0; i < 11; i++)
              {
                ..._grant(i.toRadixString(16).padLeft(64, '0')),
                'name': '接続番号 $i　$owner　$_invite　$token',
                'host': 'app$i.example.org',
              },
          ]),
        );
      };
      await _open(tester, service);
      await _tap(tester, '接続先と保存容量');
      expect(find.textContaining('上限　設定なし'), findsOneWidget);
      expect(find.textContaining('app0.example.org'), findsOneWidget);
      expect(find.textContaining('app10.example.org'), findsNothing);
      for (final secret in [owner, token, _invite]) {
        expect(find.textContaining(secret), findsNothing);
      }
      await _tap(tester, '次の接続先');
      expect(find.textContaining('app10.example.org'), findsOneWidget);
      await _tap(tester, '前の接続先');
      expect(find.textContaining('app0.example.org'), findsOneWidget);
      offline = true;
      await _tap(tester, '再読み込み');
      expect(find.textContaining('通信環境'), findsOneWidget);
      expect(find.textContaining('接続中のサービスはありません'), findsNothing);
      expect(find.text('この接続を解除'), findsNothing);
      for (final secret in [owner, token, _invite]) {
        expect(find.textContaining(secret), findsNothing);
      }
      expect(service.storage.values.values.single, saved);
      expect(service.methods, ['GET', 'PUT', 'GET', 'GET']);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('self-hosting and restoring the default fit a narrow preview', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final service = _Service();
    const preset = 'https://default.example.org';
    await _open(tester, service, defaultOrigin: preset);
    expect(find.text('セルフホストの手順を見る'), findsNothing);
    await _tap(tester, '内容を確認');
    expect(find.text('共有先　$preset'), findsOneWidget);
    expect(find.text('自分のMCPサーバーを使う'), findsOneWidget);
    await _tap(tester, '自分のMCPサーバーを使う');
    final address = find.widgetWithText(TextField, 'MCP サーバー URL');
    expect(tester.widget<TextField>(address).controller!.text, isEmpty);
    await tester.enterText(address, _server.resolve('/mcp').toString());
    await tester.pumpAndSettle();
    expect(find.text('送信先　${_server.origin}'), findsOneWidget);
    await _tap(tester, '既定のサーバーに戻す');
    expect(address, findsNothing);
    expect(find.text('共有先　$preset'), findsOneWidget);
    expect(find.text('自分のMCPサーバーを使う'), findsOneWidget);
    expect(service.methods, isEmpty);
  });

  testWidgets('without a default the server URL can be entered directly', (
    tester,
  ) async {
    smallPhone(tester);
    final service = _Service();
    await _open(tester, service, defaultOrigin: '');
    await _tap(tester, '内容を確認');
    expect(find.textContaining('セルフホスト'), findsNothing);
    expect(find.text('自分のMCPサーバーを使う'), findsNothing);
    expect(find.text('既定のサーバーに戻す'), findsNothing);
    expect(find.text('コピーだけなら空欄で構いません。'), findsOneWidget);
    expect(find.textContaining('今日の課題'), findsOneWidget);
    expect(find.textContaining('別の学生'), findsNothing);
    expect(find.textContaining('ほかのアプリからも読める'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'MCP サーバー URL'),
      _server.resolve('/mcp').toString(),
    );
    await tester.pumpAndSettle();
    expect(find.text('送信先　${_server.origin}'), findsOneWidget);
    expect(find.textContaining('30日間保存'), findsOneWidget);
    expect(find.textContaining('接続を許可したサービス'), findsOneWidget);
    expect(find.textContaining('信頼できる共有先'), findsOneWidget);
    expect(service.methods, isEmpty);
  });

  testWidgets('a bundled default can be replaced only before the first share', (
    tester,
  ) async {
    final service = _Service();
    const preset = 'https://default.example.org';
    await _open(tester, service, defaultOrigin: preset);
    await _tap(tester, '内容を確認');
    await _tap(tester, '自分のMCPサーバーを使う');
    final address = find.widgetWithText(TextField, 'MCP サーバー URL');
    await tester.enterText(address, 'http://agenda.example.org');
    await tester.pumpAndSettle();
    await _tap(tester, '共有する');
    expect(service.methods, isEmpty);
    await tester.enterText(address, _server.resolve('/mcp').toString());
    await tester.pumpAndSettle();
    expect(find.text('送信先　${_server.origin}'), findsOneWidget);
    await _tap(tester, '共有する');
    expect(service.methods, ['GET', 'PUT', 'POST']);
    await tester.pumpWidget(const SizedBox());
    await _open(tester, service, defaultOrigin: preset);
    await _tap(tester, '内容を確認');
    expect(find.text('共有先　${_server.origin}'), findsOneWidget);
    expect(find.text('自分のMCPサーバーを使う'), findsNothing);
    expect(find.text('既定のサーバーに戻す'), findsNothing);
    expect(address, findsNothing);
    expect(find.textContaining('「戻る」→「接続を解除」'), findsOneWidget);
    expect(find.textContaining('以前の共有内容をすべて置き換えます'), findsOneWidget);
    expect(find.textContaining('追加した項目は接続済みのサービスにも渡ります'), findsOneWidget);
    await _tap(tester, '戻る');
    expect(find.text('接続を解除'), findsOneWidget);
    expect(service.methods, ['GET', 'PUT', 'POST']);
  });

  testWidgets(
    'narrow preview permits individual credit exclusions and sends only the review',
    (tester) async {
      tester.view.physicalSize = const Size(375, 750);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final service = _Service();
      late GakujoAgenda review;
      await _open(
        tester,
        service,
        academicCapture: (extras) {
          expect(extras, {AgendaExtra.creditBalances});
          review = GakujoAgenda.capture(
            now: _now,
            account: 'student-a',
            extras: extras,
            creditList: (
              rows: [
                {'category': '外国語', 'earned': '2.5'},
                {'category': '別区分', 'earned': '0', 'grade': 'PRIVATE'},
              ],
              complete: true,
            ),
          );
          return review;
        },
      );
      await _tap(tester, '授業予定');
      await _tap(tester, '課題');
      expect(find.text('シラバスの要点'), findsNothing);
      await _tap(tester, '履修登録状況');
      await _tap(tester, 'シラバスの要点');
      await _tap(tester, '公式シラバスのURL');
      await _tap(tester, '履修の学期・曜日・時限');
      await _tap(tester, '履修登録状況');
      expect(find.text('シラバスの要点'), findsNothing);
      await _tap(tester, '区分別の修得単位数');
      await _tap(tester, '内容を確認');
      expect(find.textContaining('接続済みのサービスにも共有'), findsOneWidget);
      expect(service.methods, isEmpty);
      await _tap(tester, '共有する単位区分を選ぶ');
      await _tap(tester, '別区分　0単位');
      expect(review.preview, contains('外国語　2.5単位'));
      expect(review.preview, isNot(contains('別区分')));
      expect(review.preview, contains('一部のみ'));
      await _tap(tester, '外国語　2.5単位');
      expect(find.textContaining('単位区分を1件以上'), findsOneWidget);
      expect(find.text('共有する'), findsNothing);
      expect(review.toJson().containsKey('creditBalances'), isFalse);
      await _tap(tester, '外国語　2.5単位');
      await _tap(tester, '共有する');
      final payload = service.shared.values.single;
      expect(payload, review.toJson());
      expect(payload['creditBalancesComplete'], false);
      expect(jsonEncode(payload), isNot(matches('PRIVATE|別区分')));
      expect(
        service.storage.values.toString(),
        isNot(matches('PRIVATE|別区分|外国語')),
      );
    },
  );
  testWidgets(
    'annual calendar alone can be previewed without opting in to classes',
    (tester) async {
      final year = await AgendaYear.load(2026, (_) async => [], () => true);
      final service = _Service();
      await _open(
        tester,
        service,
        academicCapture: (extras) {
          expect(extras, {AgendaExtra.annualCalendar});
          return GakujoAgenda.capture(
            now: _now,
            account: 'student-a',
            extras: extras,
            annualCalendar: year,
          );
        },
      );
      await _tap(tester, '授業予定');
      await _tap(tester, '課題');
      await _tap(tester, '年間学年暦');
      await _tap(tester, '内容を確認');
      expect(find.textContaining('2026年度 年間学年暦（アプリ同梱分）'), findsOneWidget);
      expect(find.textContaining('第4ターム'), findsOneWidget);
      expect(service.methods, isEmpty);
    },
  );

  GakujoAgenda pendingAgenda({bool Function()? current}) {
    GakujoAssignment report(
      int i, {
      String kind = 'レポート',
      String status = '未提出',
    }) => GakujoAssignment(
      kind: kind,
      title: '演習$i',
      status: status,
      course: '合成科目',
      courseCode: '260DA201',
      notificationAccount: 'student-a',
      dueAt: _now.add(Duration(days: i)),
      capturedAt: _now,
    );
    final rows = [
      report(3),
      report(2),
      report(1),
      report(4),
      report(4),
      report(5, kind: '小テスト'),
      report(6, status: '一時保存'),
    ];
    return GakujoAgenda.capture(
      account: 'student-a',
      now: _now,
      reports: rows,
      current: current,
      extras: {AgendaExtra.reportContent},
      pendingReports: {
        for (final (i, item) in rows.indexed)
          item: (id: '01/400$i/2026/12', period: '期間$i'),
      },
    );
  }

  testWidgets('only selected pending reports are opened, in preview order', (
    tester,
  ) async {
    final service = _Service();
    final agenda = pendingAgenda();
    final opened = <String>[];
    await _open(
      tester,
      service,
      agenda: agenda,
      loadReport: (a, prepare) async {
        final request = prepare();
        opened.add(request['pendingReport'] as String);
        return {
          'source': 'heading',
          'kind': 'レポート',
          'title': request['title'],
          'code': request['code'],
          'content': "課題文 ${request['title']}",
        };
      },
    );
    await _tap(tester, '課題本文');
    await _tap(tester, '内容を確認');
    expect(agenda.pendingReportIndices, [0, 1, 2]);
    const select = '未提出の課題文を選んで取得（3件）';
    await _tap(tester, select);
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, '選んだ0件の課題文を取得'),
          )
          .onPressed,
      isNull,
    );
    await _tap(tester, '演習2');
    await _tap(tester, '戻る');
    await _tap(tester, '内容を確認');
    await _tap(tester, select);
    expect(find.text('選んだ0件の課題文を取得'), findsOneWidget);
    await _tap(tester, '演習3');
    await _tap(tester, '演習1');
    expect(opened, isEmpty);
    await _tap(tester, '選んだ2件の課題文を取得');
    expect(opened, ['01/4002/2026/12', '01/4000/2026/12']);
    expect(agenda.assignments![0]['content'], '課題文 演習1');
    expect(agenda.assignments![1]['content'], isNull);
    expect(agenda.assignments![2]['content'], '課題文 演習3');
    expect(agenda.pendingReportIndices, [1]);
    expect(agenda.sharingProblem, isNull);
    for (final private in ['4002/2026', 'pendingReport', '260DA201', '期間2']) {
      expect(jsonEncode(agenda), isNot(contains(private)));
      expect(agenda.preview, isNot(contains(private)));
    }
    expect(service.methods, isEmpty);
  });

  test('pending report reads discard mismatches and stale results', () async {
    var current = true;
    final agenda = pendingAgenda(current: () => current);
    Map<String, String> result(String title) => {
      'source': 'heading',
      'kind': 'レポート',
      'code': '260DA201',
      'title': title,
      'content': '架空の課題',
    };
    expect(
      await agenda.readPendingReport(0, (prepare) async {
        prepare();
        return result('別の課題');
      }),
      isFalse,
    );
    expect(
      await agenda.readPendingReport(0, (_) async => fail('retried')),
      isFalse,
    );
    agenda.editReport(1, '手入力');
    expect(
      await agenda.readPendingReport(1, (_) async => fail('overwritten')),
      isFalse,
    );
    await expectLater(
      agenda.readPendingReport(2, (prepare) async {
        prepare();
        current = false;
        return result('演習3');
      }),
      throwsA(isA<ConnectorException>()),
    );
    expect(agenda.contentCount, 1);
    expect(agenda.assignments![1]['content'], '手入力');
  });

  test(
    'generated report reader only inspects labelled fields and selected details',
    () async {
      final process = await Process.start('node', [
        'test/support/gakujo_report_instructions_harness.cts',
      ]);
      final errors = process.stderr.transform(utf8.decoder).join();
      process.stdin.add(
        utf8.encode(
          jsonEncode({
            'script': gakujoReportInstructionsJs,
            'list': gakujoConnectorReportListScript,
            'normal': gakujoAssignmentListFetchScript,
            'watch': gakujoReportWatchJs({'revision': 42}),
            'stop': gakujoReportWatchJs({'revision': -1}),
            'messages': gakujoConnectorReadJs({
              'attempt': 'test',
              'readMessages': true,
            }),
            'noticeReads': {
              'headings': gakujoConnectorReadJs({
                'attempt': 'test',
                'unreadMessages': true,
              }),
              'fileList': gakujoConnectorReadJs({
                'attempt': '1234',
                'listAttachments': true,
                'openUnread': true,
                'notice': {
                  'id': '1/2/2',
                  'title': '既読',
                  'postedAt': '2026/12/24',
                  'source': 'unread',
                },
              }),
              'fileGet': gakujoConnectorReadJs({
                'attempt': '5678',
                'attachment': '1234-0',
              }),
              for (final which in [
                'listUnread',
                'currentRead',
                'unopened',
                'confirmed',
              ])
                which: gakujoConnectorReadJs({
                  'attempt': 'test',
                  'messageContent': true,
                  'messageDetails': true,
                  if (which == 'listUnread')
                    'unreadMessages': true
                  else
                    'notice': {
                      'id': '1/2/2',
                      'title': '既読',
                      'postedAt': '2026/12/24',
                      'source': which == 'currentRead'
                          ? 'displayJugyo'
                          : 'unread',
                    },
                  if (which == 'confirmed') 'openUnread': true,
                }),
            },
            'reference': gakujoConnectorReadJs({
              'attempt': 'test',
              'code': '123A4567',
              'title': '演習',
              'period': '2026/12/23',
            }),
          }),
        ),
      );
      await process.stdin.close();
      expect(await process.exitCode, 0, reason: await errors);
    },
  );

  test('reversed time ranges are caught before any sharing request', () async {
    final service = _Service();
    for (final report in [true, false]) {
      final agenda = sample();
      if (report) {
        agenda.assignments!.first['opensAt'] = '2099-12-01T01:00:00+09:00';
      } else {
        agenda.classes!.first['end'] = '2001-01-01T01:00:00+09:00';
      }
      expect(agenda.sharingProblem, contains(report ? '締切' : '終了'));
      await expectLater(
        service.connect().share(_server, agenda),
        throwsA(isA<ConnectorException>()),
      );
      expect(service.methods, isEmpty);
    }
  });

  const detail = {
    'title': '実験',
    'course': '情報科学',
    'code': 'A123',
    'kind': 'レポート',
    'period': '2026/12/21 09:00 ～ 2026/12/23 10:00',
    'content': '研究\r\n結果を示す\u0000',
    'answer': 'PRIVATE',
  };
  test('alphanumeric headings reach live and remembered report previews', () {
    for (final code in [
      '260DA201',
      '261AB2345',
      '260DA20',
      '260DA20199',
      '260DA-01',
    ]) {
      final page = {
        'kind': 'レポート',
        'title': '実験',
        'code': code,
        'source': 'heading',
        'content': '課題の説明',
      };
      final report = GakujoAssignment.fromReportRow(
        {...detail, 'code': code},
        capturedAt: _now,
        notificationAccount: 'student-a',
      )!;
      final valid = code == '260DA201' || code == '261AB2345';
      for (final live in [true, false]) {
        final agenda = GakujoAgenda.capture(
          now: _now,
          account: 'student-a',
          loginRevision: 1,
          reports: [report],
          openReport: live ? page : null,
          viewedReports: live
              ? null
              : (GakujoViewedReports('student-a', 1)..remember(page, _now)),
          extras: {AgendaExtra.assignmentDetails, AgendaExtra.reportContent},
        );
        final row = (agenda.toJson()['assignments'] as List).single;
        expect(row['courseCode'], code);
        expect(row['content'], valid ? '課題の説明' : null, reason: '$code $live');
      }
    }
  });

  test('recent headings are unique across all deadlines, expire with the login and stay out of storage', () {
    final memory = GakujoViewedReports('student-a', 2);
    const page = {
      'kind': 'レポート',
      'title': '実験',
      'code': '123A4567',
      'source': 'heading',
      'content': '閲覧した内容',
    };
    final report = GakujoAssignment.fromReportRow(
      {...detail, 'code': '123A4567'},
      capturedAt: _now,
      notificationAccount: 'student-a',
    )!;
    final past = GakujoAssignment.fromReportRow(
      {...detail, 'code': '123A4567', 'period': '2026/12/19 15:30'},
      capturedAt: _now,
      notificationAccount: 'student-a',
    )!;
    GakujoAgenda capture({
      int revision = 2,
      bool duplicate = false,
      Map? live,
      String? inline,
      GakujoViewedReports? cache,
      bool optIn = true,
    }) => GakujoAgenda.capture(
      now: _now,
      account: 'student-a',
      loginRevision: revision,
      reports: [report, if (duplicate) past],
      openReport: live,
      extras: {if (optIn) AgendaExtra.reportContent},
      viewedReports: cache ?? memory,
      inlineReports: {report: ?inline},
    );
    memory.remember(page, _now);
    final one = capture();
    expect(one.preview, contains('閲覧時の本文'));
    expect(one.assignments!.single['content'], '閲覧した内容');
    expect(jsonEncode(one), isNot(contains('閲覧時の本文')));
    expect(capture(duplicate: true).contentCount, 0);
    expect(capture(live: page, duplicate: true).contentCount, 0);
    expect(capture(revision: 3).contentCount, 0);
    expect(capture(optIn: false).contentCount, 0);
    expect(
      capture(cache: GakujoViewedReports('student-b', 2)..remember(page, _now))
          .contentCount,
      0,
    );
    memory.remember({...page, 'content': '再閲覧'}, _now);
    expect(capture().assignments!.single['content'], '再閲覧');
    expect(capture(live: page).assignments!.single['content'], '閲覧した内容');
    expect(
      capture(live: page, inline: '一覧').assignments!.single['content'],
      '一覧',
    );
    one.editReport(0, '変更');
    expect(one.viewedAt(0), isNull);
    for (var i = 0; i < 20; i++) {
      memory.remember({...page, 'title': '別の課題$i'}, _now);
    }
    expect(capture().assignments!.single['content'], '再閲覧');
    final invalid = GakujoViewedReports('student-a', 2);
    invalid.remember({...page, 'content': 'a' * 10001}, _now);
    expect(capture(cache: invalid).contentCount, 0);
  });
  test(
    'past assignments are opt-in and still limited to the active account',
    () {
      final rows = [
        for (final account in ['student-a', 'student-b'])
          GakujoAssignment.fromReportRow(
            {...detail, 'period': '2026/12/20 23:59'},
            capturedAt: _now,
            notificationAccount: account,
          )!,
      ];
      GakujoAgenda capture(Set<AgendaExtra> extras) => GakujoAgenda.capture(
        now: _now,
        account: 'student-a',
        reports: rows,
        extras: extras,
      );
      expect(capture({}).assignments, isEmpty);
      expect(
        capture({AgendaExtra.pastAssignments}).assignments!.single['title'],
        '実験',
      );
    },
  );
  GakujoAssignment report([
    String account = 'student-a',
    String kind = 'レポート',
  ]) => GakujoAssignment.fromReportRow(
    {...detail, 'kind': kind},
    capturedAt: _now,
    notificationAccount: account,
  )!;
  GakujoAgenda reports({
    Map? source = detail,
    List<GakujoAssignment>? items,
    bool Function()? current,
  }) => GakujoAgenda.capture(
    now: _now,
    account: 'student-a',
    reports: items ?? [report()],
    extras: {AgendaExtra.assignmentDetails, AgendaExtra.reportContent},
    openReport: source,
    current: current,
  );

  test('changing the page while connecting cancels the PUT and restores the old selection', () async {
    final service = _Service();
    var pageMatches = true;
    var switchPage = false;
    final connector = GakujoConnector(
      account: 'student-a',
      current: () => true,
      storage: service.storage,
      request: (method, url, key, bytes, check) async {
        check();
        if (method == 'PUT' && switchPage) pageMatches = false;
        return service.send(method, url, key, bytes, check);
      },
    );
    await connector.share(_server, sample());
    final previous = service.storage.values.values.single;
    service.methods.clear();
    switchPage = true;
    await expectLater(
      connector.share(_server, reports(current: () => pageMatches)),
      throwsA(isA<ConnectorException>()),
    );
    expect(service.methods, isEmpty);
    expect(service.storage.values.values.single, previous);
    expect(connector.sharedExtra(AgendaExtra.reportContent), isFalse);
  });

  test('the queued upload and its scope match the preview at confirmation', () async {
    final service = _Service();
    final agenda = reports()..editReport(0, '確認済み');
    final reviewed = jsonDecode(jsonEncode(agenda));
    final connector = GakujoConnector(
      account: 'student-a',
      current: () => true,
      storage: service.storage,
      request: (method, url, key, bytes, check) async {
        if (method == 'GET') agenda.editReport(0, '');
        return service.send(method, url, key, bytes, check);
      },
    );
    final upload = connector.share(_server, agenda);
    agenda.editReport(0, '後から追加');
    await upload;
    expect(service.shared.values.single, reviewed);
    expect(connector.sharedExtra(AgendaExtra.reportContent), isTrue);
    expect(service.storage.values.toString(), isNot(contains('確認済み')));
  });

  test('content requires a unique report identity in this account, matching both dates', () {
    final agenda = reports(items: [report('student-b'), report()]);
    expect(agenda.assignments!.single, {
      'kind': 'レポート',
      'course': '情報科学',
      'title': '実験',
      'status': '',
      'due': '2026-12-23T10:00:00+09:00',
      'courseCode': 'A123',
      'opensAt': '2026-12-21T09:00:00+09:00',
      'contentStatus': 'available',
      'content': '研究\n結果を示す',
    });
    expect(agenda.preview, contains('研究\n結果を示す'));
    expect(jsonEncode(agenda), isNot(contains('PRIVATE')));
    expect(jsonEncode(report()), isNot(contains('研究')));
    for (final bad in [
      reports(items: [report(), report()]),
      reports(items: [report('student-b')]),
      reports(items: [report('student-a', '小テスト')]),
      reports(source: {...detail, 'code': 'B321'}),
      reports(source: {...detail, 'title': '別の課題'}),
      reports(
        source: {...detail, 'period': '2026/12/21 09:01 ～ 2026/12/23 10:00'},
      ),
      reports(source: {...detail, 'period': '2026/12/23 10:00'}),
    ]) {
      expect(bad.contentCount, 0);
      expect(bad.preview, isNot(contains('研究')));
    }
    final legacy = GakujoAgenda.capture(
      now: _now,
      account: 'student-a',
      reports: [report()],
      openReport: detail,
    );
    expect(
      legacy.assignments!.single.keys,
      unorderedEquals(['title', 'kind', 'course', 'status', 'due']),
    );
  });

  test('report edits preserve lines, observe the UTF-16 limit and do not persist locally', () async {
    final agenda = reports(source: null);
    expect(agenda.assignments!.single['contentStatus'], 'not_captured');
    agenda.editReport(0, '😀' * 5000);
    expect(agenda.sharingProblem, isNull);
    agenda.editReport(0, '😀' * 5000 + 'a');
    expect(agenda.sharingProblem, contains('10,000'));
    agenda.editReport(0, '<例>\r本文');
    final service = _Service();
    final client = service.connect();
    await client.share(_server, agenda);
    expect(service.shared.values.single, agenda.toJson());
    expect(agenda.preview, contains('<例>\n本文'));
    expect(service.storage.values.values.single, isNot(contains('<例>')));
    expect(client.sharedExtra(AgendaExtra.reportContent), isTrue);
    agenda.editReport(0, ' ');
    expect(agenda.assignments!.single.containsKey('content'), isFalse);
    expect(agenda.contentCount, 0);
    await client.share(_server, sample());
    expect(client.sharedExtra(AgendaExtra.reportContent), isFalse);
    expect(jsonEncode(service.shared), isNot(contains('contentStatus')));
    service.putStatus = 400;
    await expectLater(
      client.share(_server, reports()),
      throwsA(isA<ConnectorException>()),
    );
    expect(client.sharedExtra(AgendaExtra.reportContent), isFalse);
    expect(client.lastShared, isNotNull);
    service.methods.clear();
    await expectLater(
      client.share(_server, reports(current: () => false)),
      throwsA(isA<ConnectorException>()),
    );
    expect(service.methods, isEmpty);
  });

  test('read notices, term and enrollment are separate opt-ins with explicit coverage', () {
    final list = {
      'status': 'ok',
      'items': [
        {
          'title': '休講のお知らせ',
          'genre': '授業',
          'postedAt': '2026/12/3 10:00',
          'url': 'PRIVATE',
          'sender': 'PRIVATE',
        },
      ],
      'complete': false,
    };
    final term = GakujoCalendarTermRange(
      start: DateTime(2026, 12, 1),
      end: DateTime(2027, 1, 20),
    );
    final registration = (
      rows: [
        {
          'title': '演習',
          'courseCode': '123A4567',
          'status': '許可',
          'year': '2026',
          'credits': '2',
          'student': 'PRIVATE',
        },
      ],
      complete: false,
    );
    GakujoAgenda capture(Set<AgendaExtra> extras) => GakujoAgenda.capture(
      now: _now,
      account: 'student-a',
      events: const [],
      extras: extras,
      term: term,
      termLabel: '次のターム（2026年度 第4ターム）',
      termName: '第4ターム',
      readList: list,
      registrationList: registration,
    );
    final old = capture({}).toJson();
    expect(old.keys, unorderedEquals(['classes', 'assignments', 'capturedAt']));
    final agenda = capture({
      AgendaExtra.term,
      AgendaExtra.read,
      AgendaExtra.registrations,
    });
    final json = agenda.toJson();
    expect(json['readMessages'], [
      {'title': '休講のお知らせ', 'genre': '授業', 'postedOn': '2026-12-03'},
    ]);
    expect(json['term'], {
      'start': '2026-12-01',
      'end': '2027-01-20',
      'name': '第4ターム',
    });
    expect(json['registrationsComplete'], isFalse);
    expect(jsonEncode(json), isNot(contains('次のターム')));
    expect(json['readComplete'], isFalse);
    expect(jsonEncode(json), isNot(contains('PRIVATE')));
    expect(agenda.preview, contains('2単位'));
    expect(agenda.preview, contains('既読連絡 1件（一覧の一部のみ）'));
    expect(agenda.sharingProblem, isNull);
    for (final option in [AgendaExtra.read, AgendaExtra.registrations]) {
      expect(
        () => GakujoAgenda.capture(now: _now, account: 'a', extras: {option}),
        throwsA(isA<ConnectorException>()),
      );
      final empty = GakujoAgenda.capture(
        now: _now,
        account: 'a',
        extras: {option},
        readList: {'status': 'ok', 'items': [], 'complete': true},
        registrationList: (rows: [], complete: true),
      );
      expect(
        empty.toJson()[option == AgendaExtra.read
            ? 'readMessages'
            : 'registrations'],
        isEmpty,
      );
    }
  });

  test('class metadata stays independent of the registration and teacher options', () {
    final event = GakujoCalendarEvent(
      id: 'fixture',
      title: '演習',
      start: DateTime(2026, 12, 21, 9),
      end: DateTime(2026, 12, 21, 10),
      period: 1,
      courseCode: '260A0000',
      teacher: 'テスト教員',
    );
    for (final option in [AgendaExtra.classDetails, AgendaExtra.teachers]) {
      final agenda = GakujoAgenda.capture(
        account: 'fixture',
        now: _now,
        events: [event],
        extras: {option},
        registrationList: (
          rows: [{'title': 'PRIVATE'}],
          complete: true,
        ),
      );
      final data = agenda.toJson();
      final row = agenda.classes!.single;
      expect(row.containsKey('courseCode'), option == AgendaExtra.classDetails);
      expect(row.containsKey('teacher'), option == AgendaExtra.teachers);
      expect(data.containsKey('registrations'), isFalse);
      expect(data.containsKey('registrationsComplete'), isFalse);
      for (final text in [agenda.preview, jsonEncode(data)]) {
        expect(text, isNot(contains('PRIVATE')));
        expect(text.contains('260A0000'), option == AgendaExtra.classDetails);
        expect(text.contains('テスト教員'), option == AgendaExtra.teachers);
      }
    }
  });

  test('connector shows explicit dates even on non-teaching days', () {
    final dates = [for (final d in [21, 22, 23]) DateTime(2026, 12, d)];
    final a = GakujoAgenda.capture(
      account: 'student-a',
      now: _now,
      extras: {AgendaExtra.calendar},
      term: GakujoCalendarTermRange(
        start: dates.first,
        end: dates.last,
        noClassDates: dates,
      ),
      classChanges: [
        GakujoClassChange(kind: GakujoClassChangeKind.cancelled,
            date: dates[1], course: '休講科目', period: 1),
        GakujoClassChange(kind: GakujoClassChangeKind.makeUp,
            date: dates.last, course: '追加分', period: 2),
      ],
      events: [
        for (final d in [dates.first, dates.last])
          GakujoCalendarEvent(
            id: d.toString(),
            title: d == dates.last ? '追加分' : '試験日指定',
            start: DateTime.utc(d.year, d.month, d.day - 1, 23, 45),
            end: DateTime.utc(d.year, d.month, d.day, 2),
          ),
      ],
    );
    expect(a.academicDates!.map((row) => row['title']), [
      '通常授業日外（学情に個別予定あり）', '授業なし', '通常授業日外（学情に個別予定あり）',
    ]);
    expect(a.classes, hasLength(2));
    expect(a.changes!.map((row) => row['kind']), ['休講', '補講']);
  });

  test('calendar extras use only dates in scope and notices never contain links or raw rows', () {
    final agenda = GakujoAgenda.capture(
      now: _now,
      account: 'student-a',
      extras: {
        AgendaExtra.calendar,
        AgendaExtra.classDetails,
        AgendaExtra.teachers,
        AgendaExtra.unread,
      },
      events: [
        GakujoCalendarEvent(
          id: 'PRIVATE',
          title: '実験',
          courseCode: 'C312',
          period: 2,
          teacher: '担当者',
          notes: 'PRIVATE',
          start: DateTime(2026, 12, 23, 10),
          end: DateTime(2026, 12, 23, 11),
        ),
      ],
      term: GakujoCalendarTermRange(
        start: DateTime(2026, 12, 1),
        end: DateTime(2026, 12, 29),
        noClassDates: [
          DateTime(2026, 12, 20),
          DateTime(2026, 12, 24),
          DateTime(2026, 12, 30),
        ],
        classDaySwaps: [
          GakujoClassDaySwap(date: DateTime(2026, 12, 25), weekday: 1),
        ],
      ),
      classChanges: [
        for (final d in [20, 23, 30])
          GakujoClassChange(
            kind: GakujoClassChangeKind.roomChange,
            date: DateTime(2026, 12, d),
            period: 2,
            course: '実験',
            room: '201',
            courseCode: 'C312',
          ),
      ],
      unreadList: {
        'status': 'ok',
        'complete': false,
        'items': [
          {'title': '資料公開', 'text': '2026/12/19 PRIVATE', 'url': 'PRIVATE'},
          {'title': '日付不明', 'text': 'PRIVATE 2026/12/20'},
        ],
      },
    );
    expect(agenda.classes!.single['teacher'], '担当者');
    expect(agenda.changes!.single['room'], '201');
    expect(agenda.academicDates!.map((r) => r['title']), ['授業なし', '月曜の授業に振替']);
    expect(agenda.unreadMessages, [
      {'title': '資料公開', 'postedOn': '2026-12-19'},
      {'title': '日付不明'},
    ]);
    expect(agenda.preview, contains('一覧の一部'));
    expect(agenda.preview, contains('開講番号 C312 2限'));
    expect(jsonEncode(agenda), isNot(contains('PRIVATE')));
    expect(agenda.preview, isNot(contains('PRIVATE')));
    expect(
      () => GakujoAgenda.capture(
        now: _now,
        account: 'student-a',
        extras: {AgendaExtra.unread},
        unreadList: {'status': 'error', 'items': []},
      ),
      throwsA(isA<ConnectorException>()),
    );
  });

  test('a fully cancelled schedule still shares the cancellation', () {
    final day = DateTime(2026, 12, 22);
    final term = GakujoCalendarTermRange(start: day, end: day);
    final change = GakujoClassChange(
      kind: GakujoClassChangeKind.cancelled,
      date: day,
      period: 1,
      course: '実験',
    );
    final courses = GakujoCalendarExport.applyClassChanges(
      [GakujoCalendarCourse(title: '実験', weekday: day.weekday, period: 1)],
      [change],
    );
    expect(courses, isNotEmpty);
    final events = GakujoCalendarEventBuilder.buildEvents(
      courses: courses,
      rangeStart: day,
      rangeEnd: day,
    );
    final empty = GakujoAgenda.capture(
      now: _now,
      account: 'student-a',
      events: events,
      term: term,
      classChanges: [change],
      extras: {AgendaExtra.calendar},
    );
    expect(empty.classes, isEmpty);
    expect(empty.changes!.single['kind'], '休講');
    expect(empty.preview, contains('休講 実験'));
    expect(empty.sharingProblem, isNull);
    final missing = GakujoAgenda.capture(
      now: _now,
      account: 'student-a',
      events: [
        GakujoCalendarEvent(
          id: 'local',
          title: '実験',
          start: day,
          end: day.add(const Duration(hours: 1)),
        ),
      ],
      extras: {AgendaExtra.teachers, AgendaExtra.classDetails},
    );
    expect(missing.preview, contains('開講番号 不明'));
    expect(missing.preview, contains('担当教員 不明'));
  });

  GakujoAgenda notices({
    bool optIn = true,
    bool files = false,
    bool Function()? current,
  }) {
    Map<String, Object> list(bool unread) => {
      'status': 'ok',
      'complete': true,
      'items': [
        {
          'title': unread ? '未開封のお知らせ' : '授業のお知らせ',
          'postedAt': '2026/12/24 14:15',
          'id': unread ? '9/8/765' : '9/8/764',
          'source': unread ? 'unread' : 'displayJugyo',
          'sender': '担当窓口',
          'genre': '掲示',
          'period': '12月まで',
          'url': 'PRIVATE',
          'content': 'PRIVATE',
          'text': 'PRIVATE',
        },
      ],
    };
    return GakujoAgenda.capture(
      now: DateTime(2026),
      account: 'student-a',
      readList: list(false),
      unreadList: list(true),
      current: current,
      extras: {
        AgendaExtra.read,
        AgendaExtra.unread,
        if (files) AgendaExtra.documents,
        if (optIn) ...[
          AgendaExtra.messageDetails,
          AgendaExtra.messageSender,
          AgendaExtra.messageContent,
        ],
      },
    );
  }

  test(
    'edited bodies omit portal lines from preview, copy and upload',
    () async {
      final service = _Service();
      final connector = service.connect();
      const edits =
          '先頭\r\n/campusweb/example?private=HIDDEN\r\n'
          'link?_flowExecutionKey=HIDDEN\n'
          '%2Fcampusweb%2Fexample?private=HIDDEN\n'
          '/campus\u200bweb/example?private=HIDDEN\n'
          '資料\u202e ABC\u202c\n'
          'https://example.org/info\n末尾';
      final messages = notices();
      messages.notices.first.edit(edits);
      final reports = GakujoAgenda.capture(
        now: _now,
        account: 'student-a',
        reports: [
          GakujoAssignment(
            kind: 'レポート',
            title: '課題',
            course: '演習',
            status: '未提出',
            capturedAt: _now,
            dueAt: _now.add(const Duration(days: 1)),
            notificationAccount: 'student-a',
          ),
        ],
        extras: {AgendaExtra.reportContent},
      )..editReport(0, edits);
      for (final data in [messages, reports]) {
        await connector.share(_server, data);
        for (final output in [
          data.preview,
          jsonEncode(service.shared.values.single),
        ]) {
          expect(output, isNot(contains('HIDDEN')));
          expect(output, contains('［学情の内部リンクを省略］'));
          expect(output, contains('資料 ABC'));
          expect(output, contains('https://example.org/info'));
          expect(output, contains('末尾'));
        }
      }
    },
  );

  testWidgets('checking files preserves edited notice text', (
    tester,
  ) async {
    final service = _Service();
    final data = notices(files: true);
    final read = data.notices.last..edit('編集した本文');
    var calls = 0;
    await _open(
      tester,
      service,
      agenda: data,
      loadNotice: (_, prepare) async {
        calls++;
        final request = prepare();
        expect(request['messageContent'], isNull);
        expect(request['listAttachments'], isTrue);
        expect(request['openUnread'], isNull);
        return {
          'content': '置換しない',
          'attachmentCount': 1,
          'files': [
            {'format': 'txt', 'name': 'example.txt', 'handle': '123-0'},
          ],
        };
      },
    );
    await _tap(tester, '内容を確認');
    expect(find.text('既読の本文をまとめて取得'), findsNothing);
    await _tap(tester, '授業のお知らせ');
    await _tap(tester, '学情の添付を確認');
    expect(calls, 1);
    expect(read.row['content'], '編集した本文');
    expect(read.fileLinks, hasLength(1));
    expect(read.canLoad, isFalse);
    expect(data.notices.first.attempted, isFalse);
    expect(data.preview, isNot(contains('置換しない')));
  });

  test('encoded portal links are omitted from notice headings and details', () {
    const internal = '%2Fcampusweb%2Fexample?%5FflowExecutionKey=HIDDEN';
    final data = GakujoAgenda.capture(
      now: _now,
      account: 'a',
      extras: {
        AgendaExtra.read,
        AgendaExtra.messageContent,
        AgendaExtra.messageDetails,
        AgendaExtra.messageSender,
      },
      readList: {
        'status': 'ok',
        'complete': true,
        'items': [
          {
            'title': '件名 $internal',
            'postedAt': '2026/12/24 14:15',
            'id': '1/2/3',
            'source': 'displayJugyo',
            'genre': internal,
            'sender': internal,
          },
        ],
      },
    );
    final item = data.notices.single;
    expect(
      item.request(confirmUnread: false)['notice'],
      containsPair('title', '件名 $internal'),
    );
    expect(item.accept({'content': '本文', 'period': internal}), isTrue);
    expect(data.preview, isNot(contains('HIDDEN')));
    expect(jsonEncode(data), isNot(contains('HIDDEN')));
    expect(data.preview, contains('本文'));
    final unread = GakujoAgenda.capture(
      now: _now,
      account: 'a',
      extras: {AgendaExtra.unread, AgendaExtra.messageContent},
      unreadList: {
        'status': 'ok',
        'complete': true,
        'items': [
          {
            'title': internal,
            'postedAt': '2026/12/24 14:15',
            'id': '1/2/3',
            'source': 'unread',
          },
        ],
      },
    );
    // Never ask for irreversible confirmation with a redacted heading.
    expect(unread.notices.single.canLoad, isFalse);
  });

  testWidgets('notice count without a body is shown only while shared', (
    tester,
  ) async {
    final service = _Service();
    final data = notices(files: true);
    final read = data.notices.last;
    read.request(confirmUnread: false);
    expect(read.accept({'files': [], 'attachmentCount': 3}), isFalse);
    final c = service.connect();
    await c.share(_server, data);
    expect(
      service.shared.values.single['readMessages'].single['attachmentCount'],
      3,
    );
    await _open(tester, service);
    expect(
      find.textContaining('共有中　').evaluate().single.widget,
      isA<Text>().having((w) => w.data, 'scope', contains('連絡の添付件数のみ')),
    );
    read.excluded = true;
    await c.share(_server, data);
    expect(c.sharedExtra(AgendaExtra.messageContent), isFalse);
    expect(service.shared.values.single['readMessages'], isEmpty);
  });

  test('notice bodies and metadata require opt-in and never serialize portal targets', () {
    final old = notices(optIn: false);
    expect(old.notices.first.canLoad, isFalse);
    expect(
      old.unreadMessages!.single.keys,
      unorderedEquals(['title', 'postedOn']),
    );
    expect(
      old.readMessages!.single.keys,
      unorderedEquals(['title', 'postedOn', 'genre']),
    );
    final data = notices();
    final first = data.notices.first;
    expect(
      () => first.request(confirmUnread: false),
      throwsA(isA<ConnectorException>()),
    );
    expect(first.request(confirmUnread: true)['openUnread'], true);
    expect(first.accept({'content': '学情?＿_flowExecutionKey=PRIVATE'}), isFalse);
    final read = data.notices.last;
    expect(read.request(confirmUnread: false)['openUnread'], isNull);
    expect(
      read.accept({
        'content': '本文\r\n😀',
        'course': '英語',
        'courseCode': '123A4567',
        'attachmentCount': 3,
        'href': 'PRIVATE',
        'sender': 'PRIVATE@example.com',
      }),
      isTrue,
    );
    expect(data.preview, contains('本文\n😀'));
    expect(data.preview, contains('担当窓口'));
    expect(data.preview, contains('添付 3件'));
    expect(jsonEncode(data), isNot(matches(r'PRIVATE|displayJugyo|9/8/76')));
    expect(read.canLoad, isFalse);
    read.edit('😀' * 5000);
    expect(data.sharingProblem, isNull);
    read.edit('😀' * 5001);
    expect(data.sharingProblem, contains('10,000'));
    read.edit('');
    expect(jsonEncode(data), isNot(contains('attachmentCount')));
    expect(data.noticeContentCount, 0);
    first.excluded = true;
    expect(data.unreadComplete, isFalse);
    expect(data.unreadMessages, isEmpty);
    expect(data.preview, isNot(contains('未開封のお知らせ')));
  });

  Map<String, Object> noticeList(int count, {required bool unread}) => {
    'status': 'ok',
    'complete': true,
    'items': [
      for (var i = 1; i <= count; i++)
        {
          'title': '${unread ? '未読' : '既読'}のお知らせ $i',
          'id': '1/${unread ? 2 : 3}/$i',
          'source': unread ? 'unread' : 'displayJugyo',
          'postedAt': '2026/11/01',
        },
    ],
  };

  Future<void> expectPreviewCopy(WidgetTester tester, GakujoAgenda data) async {
    String? copied;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    await _tap(tester, 'コピー');
    expect(copied, data.preview);
    await tester.pump(const Duration(minutes: 3));
  }

  testWidgets('self-host guide and copy work without a server', (tester) async {
    smallPhone(tester);
    final service = _Service();
    final data = sample();
    final opened = <Uri>[];
    await _open(
      tester,
      service,
      defaultOrigin: '',
      agenda: data,
      openUrl: (url) async {
        opened.add(url);
        return true;
      },
    );
    expect(find.textContaining('サーバーがなくてもコピーできます'), findsOneWidget);
    expect(find.textContaining('MCP での共有には自分のサーバーが必要'), findsOneWidget);
    expect(find.text('授業と課題は今日以降が対象です。'), findsOneWidget);
    expect(opened, isEmpty);
    await _tap(tester, 'セルフホストの手順を見る');
    expect(opened, [
      Uri.parse(
        'https://github.com/terudoru/gakujo-chan-extender/blob/main/connector/README.md#セルフホスト',
      ),
    ]);
    await _tap(tester, '内容を確認');
    final address = find.widgetWithText(TextField, 'MCP サーバー URL');
    expect(tester.widget<TextField>(address).controller!.text, isEmpty);
    final share = find.widgetWithText(FilledButton, '共有する');
    expect(tester.widget<FilledButton>(share).onPressed, isNull);
    await expectPreviewCopy(tester, data);
    expect(service.methods, isEmpty);
    expect(opened, hasLength(1));
  });

  testWidgets('notice pages keep edits and exclusions until recapture', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final service = _Service();
    var count = 61;
    late GakujoAgenda data;
    final requests = <Map<String, Object?>>[];
    await _open(
      tester,
      service,
      academicCapture: (extras) => data = GakujoAgenda.capture(
        now: _now,
        account: 'student-a',
        extras: extras,
        unreadList: noticeList(count, unread: true),
        readList: noticeList(count, unread: false),
      ),
      loadNotice: (_, prepare) async {
        requests.add(prepare());
        return {'content': '取得した本文'};
      },
    );
    expect(find.textContaining('全ページから'), findsNWidgets(2));
    expect(find.textContaining('最大60件'), findsNothing);
    await _tap(tester, '未読連絡の見出し');
    await _tap(tester, '既読連絡の見出し');
    expect(find.textContaining('20件'), findsNothing);
    expect(find.textContaining('256 KiB'), findsNothing);
    await _tap(tester, '連絡本文と添付件数');
    await _tap(tester, '内容を確認');
    expect(find.byType(ExpansionTile), findsNWidgets(31));
    expect(find.text('全122件中 1〜30件目'), findsOneWidget);
    expect(find.text('未読のお知らせ 30'), findsOneWidget);
    expect(find.text('未読のお知らせ 31'), findsNothing);
    expect(find.text('既読のお知らせ 61'), findsNothing);
    expect(find.text(data.itemsLabel), findsOneWidget);
    expect(data.itemsLabel, contains('既読のお知らせ 61'));
    expect(find.textContaining('未取得122件'), findsOneWidget);
    final search = find.byKey(const ValueKey('notice-title-filter'));
    await tester.enterText(search, '既読のお知らせ 61');
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(ObjectKey(data.notices.last)),
        matching: find.text('既読のお知らせ 61'),
      ),
      findsOneWidget,
    );
    expect(find.text('未読のお知らせ 1'), findsNothing);
    expect(data.readMessages, hasLength(61));
    expect(data.unreadMessages, hasLength(61));
    expect(requests, isEmpty);
    await tester.enterText(search, '該当しない語');
    await tester.pumpAndSettle();
    expect(find.text('一致する件名はありません。'), findsOneWidget);
    await tester.ensureVisible(find.byTooltip('検索をクリア'));
    await tester.tap(find.byTooltip('検索をクリア'));
    await tester.pumpAndSettle();
    expect(find.text('全122件中 1〜30件目'), findsOneWidget);
    await _tap(tester, '次のページ', last: true);
    expect(find.text('未読のお知らせ 31').hitTestable(), findsOneWidget);
    await _tap(tester, '既読の先頭');
    expect(find.text('既読のお知らせ 1'), findsOneWidget);
    expect(find.text('未読のお知らせ 61'), findsNothing);
    await _tap(tester, '前のページ', last: true);
    await _tap(tester, '未読のお知らせ 61');
    await _tap(tester, '未読の本文を取得…');
    await _tap(tester, 'キャンセル');
    expect(requests, isEmpty);
    await _tap(tester, 'この連絡を共有・コピーに含める');
    await _tap(tester, '次のページ', last: true);
    await _tap(tester, '最後へ');
    expect(find.text('全122件中 122件目'), findsOneWidget);
    await _tap(tester, '既読のお知らせ 61');
    await tester.enterText(find.byType(TextFormField), '末尾の編集');
    await tester.pumpAndSettle();
    await _tap(tester, '未読の先頭');
    expect(find.text('未読のお知らせ 1'), findsOneWidget);
    expect(data.itemsLabel, isNot(contains('未読のお知らせ 61')));
    expect(data.unreadMessages, hasLength(60));
    expect(data.readMessages, hasLength(61));
    expect(data.itemsLabel, contains('末尾の編集'));
    expect(find.text(data.itemsLabel), findsOneWidget);

    await expectPreviewCopy(tester, data);
    await _tap(tester, '最後へ');
    await _tap(tester, '既読のお知らせ 61');
    expect(find.text('末尾の編集'), findsOneWidget);
    await _tap(tester, '戻る');
    count = 16;
    await _tap(tester, '内容を確認');
    expect(find.text('全32件中 1〜16件目'), findsOneWidget);
    expect(find.text('未読のお知らせ 1'), findsOneWidget);
    expect(find.textContaining('末尾の編集'), findsNothing);
    expect(requests, isEmpty);
    expect(service.methods, isEmpty);
  });

  testWidgets(
    'bulk only opens read notices, opening one unread needs confirmation and preview edits survive',
    (tester) async {
      final service = _Service();
      final data = notices();
      final requests = <Map<String, Object?>>[];
      await _open(
        tester,
        service,
        agenda: data,
        loadNotice: (agenda, prepare) async {
          final cfg = prepare();
          requests.add(cfg);
          return {
            'content': cfg['openUnread'] == true ? '開いた本文' : '取得した連絡',
            'attachmentCount': 2,
          };
        },
      );
      await _tap(tester, '未読連絡の見出し');
      await _tap(tester, '既読連絡の見出し');
      await _tap(tester, '連絡本文と添付件数');
      await _tap(tester, '内容を確認');
      expect(find.text('次のページ'), findsNothing);
      expect(requests, isEmpty);
      await _tap(tester, '既読の本文をまとめて取得');
      expect(requests.single['openUnread'], isNull);
      expect(data.preview, contains('取得した連絡'));
      await _tap(tester, '未開封のお知らせ');
      await _tap(tester, '未読の本文を取得…');
      await _tap(tester, 'キャンセル');
      expect(requests, hasLength(1));
      await _tap(tester, '未読の本文を取得…');
      await _tap(tester, '既読にして本文を取得');
      expect(requests, hasLength(2));
      expect(requests.last['openUnread'], true);
      expect(data.preview, contains('開いた本文'));
      expect(service.methods, isEmpty);
      if (find.byType(TextFormField).evaluate().isEmpty) {
        await _tap(tester, '未開封のお知らせ');
      }
      expect(
        tester.widget<TextFormField>(find.byType(TextFormField)).initialValue,
        '開いた本文',
      );
      await tester.enterText(find.byType(TextFormField), '編集後\n2行目');
      await tester.pumpAndSettle();
      await _tap(tester, '共有する');
      final posted = service.shared.values.single;
      expect(posted['unreadMessages'][0]['opened'], true);
      expect(posted['unreadMessages'][0]['content'], '編集後\n2行目');
      expect(posted['readMessages'][0]['content'], '取得した連絡');
      expect(posted.toString(), isNot(matches(r'9/8/76|開いた本文|PRIVATE')));
      expect(
        service.storage.values.toString(),
        isNot(matches(r'取得した連絡|編集後|9/8/76')),
      );
    },
  );

  testWidgets(
    'batch reads all pages past 20, skipping excluded and edited notices',
    (tester) async {
      final data = GakujoAgenda.capture(
        now: _now,
        account: 'student-a',
        extras: {AgendaExtra.read, AgendaExtra.messageContent},
        readList: noticeList(61, unread: false),
      );
      data.notices[2].edit('手入力');
      final ids = <String>[];
      await _open(
        tester,
        _Service(),
        agenda: data,
        loadNotice: (agenda, prepare) async {
          final cfg = prepare();
          ids.add((cfg['notice'] as Map)['id'] as String);
          return ids.length == 1 ? null : {'content': '取得成功'};
        },
      );
      await _tap(tester, '内容を確認');
      await _tap(tester, '既読のお知らせ 1');
      await _tap(tester, 'この連絡を共有・コピーに含める');
      await _tap(tester, '最後へ');
      await _tap(tester, '既読の本文をまとめて取得');
      expect(ids, ['1/3/2', for (var i = 4; i <= 61; i++) '1/3/$i']);
      expect(data.noticeContentCount, 59);
      expect(data.readComplete, false);
      expect(data.readMessages!.first['title'], '既読のお知らせ 2');
      expect(data.readMessages![1]['content'], '手入力');
      expect(data.readMessages!.last['content'], '取得成功');
      expect(find.text('既読連絡の本文を59件中58件取得しました。'), findsOneWidget);
      expect(find.text('既読の本文をまとめて取得'), findsNothing);
      await _tap(tester, '既読のお知らせ 61');
      expect(find.text('この本文を取得'), findsNothing);
    },
  );

  for (final sent in [false, true]) {
    testWidgets(
      'stop a batch ${sent ? 'after' : 'before'} sending and resume only remaining reads',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final data = GakujoAgenda.capture(
          now: _now,
          account: 'student-a',
          extras: {
            AgendaExtra.read,
            AgendaExtra.unread,
            AgendaExtra.messageContent,
          },
          unreadList: noticeList(1, unread: true),
          readList: noticeList(24, unread: false),
        );
        final gate = Completer<void>();
        final ids = <String>[];
        var calls = 0;
        await _open(
          tester,
          _Service(),
          agenda: data,
          loadNotice: (_, prepare) async {
            final pause = ++calls == 22;
            if (pause && !sent) await gate.future;
            final cfg = prepare();
            ids.add((cfg['notice'] as Map)['id'] as String);
            if (pause && sent) await gate.future;
            return {'content': '本文$calls'};
          },
        );
        await _tap(tester, '内容を確認');
        await _tap(tester, '既読の本文をまとめて取得');
        expect(calls, 22);
        expect(find.textContaining('21 / 24件完了'), findsOneWidget);
        expect(
          tester
              .widget<LinearProgressIndicator>(
                find.byType(LinearProgressIndicator),
              )
              .value,
          21 / 24,
        );
        expect(find.text('共有する'), findsNothing);
        expect(find.text('一括取得を中止').hitTestable(), findsOneWidget);
        await _tap(tester, '一括取得を中止');
        expect(find.textContaining('終わり次第、中止'), findsOneWidget);
        gate.complete();
        await tester.pumpAndSettle();
        final completed = sent ? 22 : 21;
        expect(
          find.textContaining('一括取得を中止しました。24件中$completed件'),
          findsOneWidget,
        );
        expect(data.noticeContentCount, completed);
        expect(ids, [for (var i = 1; i <= completed; i++) '1/3/$i']);
        await _tap(tester, '既読の本文をまとめて取得');
        expect(ids, [for (var i = 1; i <= 24; i++) '1/3/$i']);
        expect(data.notices.first.attempted, isFalse);
        await _tap(tester, '未読のお知らせ 1');
        await _tap(tester, '未読の本文を取得…');
        expect(ids, hasLength(24));
        await _tap(tester, '既読にして本文を取得');
        expect(ids.last, '1/2/1');
        expect(data.noticeContentCount, 25);
      },
    );
  }

  testWidgets(
    'an interrupted batch validates the partial result before sharing',
    (tester) async {
      final data = GakujoAgenda.capture(
        now: _now,
        account: 'student-a',
        extras: {
          AgendaExtra.read,
          AgendaExtra.messageContent,
          AgendaExtra.messageSender,
        },
        readList: noticeList(3, unread: false),
      );
      var attempts = 0;
      await _open(
        tester,
        _Service(),
        agenda: data,
        loadNotice: (_, prepare) async {
          if (++attempts == 2) throw const ConnectorException('ほかの処理が進行中です。');
          prepare();
          return {'content': '取得成功', 'sender': '名' * 301};
        },
      );
      await _tap(tester, '内容を確認');
      expect(find.text('共有する'), findsOneWidget);
      await _tap(tester, '既読の本文をまとめて取得');
      expect(attempts, 2);
      expect(data.noticeContentCount, 1);
      expect(data.notices[1].canLoad, isTrue);
      expect(find.text('ほかの処理が進行中です。').hitTestable(), findsOneWidget);
      expect(find.textContaining('発信元が300文字を超えています'), findsOneWidget);
      expect(find.text('共有する'), findsNothing);
      expect(find.text('既読の本文をまとめて取得'), findsOneWidget);
    },
  );

  testWidgets('a lost portal session stops the whole batch before the next row', (
    tester,
  ) async {
    final data = GakujoAgenda.capture(
      now: _now,
      account: 'student-a',
      extras: {AgendaExtra.read, AgendaExtra.messageContent},
      readList: noticeList(40, unread: false),
    );
    var calls = 0;
    await _open(
      tester,
      _Service(),
      agenda: data,
      loadNotice: (_, prepare) async {
        prepare();
        return ++calls == 23 ? {'stop': true} : {'content': '資料'};
      },
    );
    await _tap(tester, '内容を確認');
    await _tap(tester, '既読の本文をまとめて取得');
    expect(calls, 23);
    expect(data.noticeContentCount, 22);
    expect(data.notices.last.attempted, isFalse);
    expect(find.textContaining('学情の画面かログイン状態が変わった'), findsOneWidget);
  });

  testWidgets('a long batch preview scrolls lazily and copies every body', (
    tester,
  ) async {
    final data = GakujoAgenda.capture(
      now: _now,
      account: 'student-a',
      extras: {
        AgendaExtra.read,
        AgendaExtra.messageContent,
        AgendaExtra.documents,
      },
      readList: noticeList(32, unread: false),
    );
    var count = 0;
    await _open(
      tester,
      _Service(),
      agenda: data,
      loadNotice: (_, prepare) async {
        prepare();
        return {'content': '本文${++count}番　${'あ' * 3000}😀'};
      },
    );
    await _tap(tester, '内容を確認');
    await _tap(tester, '既読の本文をまとめて取得');
    expect(data.snapshotBytes, greaterThan(256 * 1024));
    expect(find.text('共有する'), findsOneWidget);
    expect(
      find.textContaining(
        '共有全体のサイズ　${(data.snapshotBytes / 1024).toStringAsFixed(1)} KiB',
      ),
      findsOneWidget,
    );
    expect(find.text(data.itemsLabel), findsNothing);
    expect(find.textContaining('本文1番'), findsOneWidget);
    final last = find.textContaining('本文32番');
    expect(last, findsNothing);
    await tester.scrollUntilVisible(
      last,
      2400,
      scrollable: find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.pumpAndSettle();
    expect(last, findsOneWidget);
    expect(data.preview, endsWith('😀'));
    await expectPreviewCopy(tester, data);
  });

  testWidgets(
    'blocked unread requests can retry, interrupted ones warn about read status',
    (tester) async {
      final data = notices();
      var busy = true;
      await _open(
        tester,
        _Service(),
        agenda: data,
        loadNotice: (agenda, prepare) async {
          if (busy) throw const ConnectorException('処理中です。');
          prepare();
          throw const ConnectorException('画面が変わりました。');
        },
      );
      await _tap(tester, '内容を確認');
      await _tap(tester, '未開封のお知らせ');
      await _tap(tester, '未読の本文を取得…');
      await _tap(tester, '既読にして本文を取得');
      expect(data.notices.first.canLoad, isTrue);
      expect(find.text('処理中です。'), findsOneWidget);
      expect(find.textContaining('既読になった可能性'), findsNothing);
      busy = false;
      if (find.text('未読の本文を取得…').evaluate().isEmpty) {
        await _tap(tester, '未開封のお知らせ');
      }
      await _tap(tester, '未読の本文を取得…');
      await _tap(tester, '既読にして本文を取得');
      expect(data.notices.first.canLoad, isFalse);
      expect(data.notices.first.opened, isFalse);
      expect(find.text('画面が変わりました。 学情では既読になった可能性があります。'), findsOneWidget);
    },
  );

  testWidgets('late message responses are discarded after changing pages', (
    tester,
  ) async {
    var current = true;
    final data = notices(current: () => current);
    await _open(
      tester,
      _Service(),
      agenda: data,
      loadNotice: (agenda, prepare) async {
        prepare();
        current = false;
        return {'content': 'PRIVATE'};
      },
    );
    await _tap(tester, '内容を確認');
    await _tap(tester, '既読の本文をまとめて取得');
    expect(data.noticeContentCount, 0);
    expect(find.textContaining('PRIVATE'), findsNothing);
    expect(find.text('共有する'), findsNothing);
  });

  GakujoAgenda withDocuments({bool alone = false, bool Function()? current}) =>
      GakujoAgenda.capture(
        now: _now,
        account: 'student-a',
        current: current,
        extras: {AgendaExtra.documents, if (!alone) AgendaExtra.read},
        readList: alone
            ? null
            : {
                'status': 'ok',
                'complete': true,
                'items': [
                  {
                    'title': '授業資料のお知らせ',
                    'postedAt': '2026/12/21',
                    'source': 'displayJugyo',
                    'id': '1/3/4',
                  },
                ],
              },
        reports: alone
            ? null
            : [
                GakujoAssignment.fromReportRow(
                  detail,
                  capturedAt: _now,
                  notificationAccount: 'student-a',
                )!,
              ],
      );

  test('documents stay with their row, enforce review limits and exclude hidden rows', () {
    final agenda = withDocuments();
    final notice = agenda.notices.single;
    final task = agenda.assignments!.single;
    final file = AgendaDocument(
      format: 'txt',
      content: '授業資料\r\n/campusweb/?_flowExecutionKey=PRIVATE',
    );
    expect(
      () => sample().updateDocument(null, null, file),
      throwsA(isA<ConnectorException>()),
    );
    expect(
      () => agenda.updateDocument({...task}, null, file),
      throwsA(isA<ConnectorException>()),
    );
    expect(
      () => AgendaDocument(format: 'txt', content: '😀' * 15001),
      throwsA(isA<ConnectorException>()),
    );
    expect(
      () => AgendaDocument(format: 'txt', content: 'x', title: 'x' * 301),
      throwsA(isA<ConnectorException>()),
    );
    expect(
      () => AgendaDocument(format: 'exe', content: 'x'),
      throwsA(isA<ConnectorException>()),
    );
    for (var i = 0; i < 5; i++) {
      agenda.updateDocument(task, null, file);
    }
    expect(
      () => agenda.updateDocument(task, null, file),
      throwsA(isA<ConnectorException>()),
    );
    agenda.updateDocument(
      notice.row,
      null,
      AgendaDocument(format: 'pdf', title: '目次', content: '添付の本文'),
    );
    expect(agenda.preview, contains('添付の本文'));
    expect(agenda.preview, isNot(contains('PRIVATE')));
    expect(
      (agenda.toJson()['assignments'] as List).single['attachments'],
      hasLength(5),
    );
    expect(
      (agenda.toJson()['readMessages'] as List)
          .single['attachments']
          .single['title'],
      '目次',
    );
    notice.excluded = true;
    expect(jsonEncode(agenda), isNot(matches('目次|添付の本文|PRIVATE')));
    expect(agenda.preview, isNot(contains('添付の本文')));
    expect(agenda.documentCount, 5);
    final alone = withDocuments(alone: true);
    expect(alone.sharingProblem, isNotNull);
    final max = AgendaDocument(format: 'txt', content: '😀' * 15000);
    for (var i = 0; i < 10; i++) {
      alone.updateDocument(null, null, max);
    }
    expect(
      () => alone.updateDocument(null, null, max),
      throwsA(isA<ConnectorException>()),
    );
    expect(alone.snapshotBytes, greaterThan(256 * 1024));
    expect(alone.sharingProblem, isNull);
    for (var i = 0; i < 9; i++) {
      alone.updateDocument(null, max, null);
    }
    expect(alone.sharingProblem, isNull);
    alone.updateDocument(null, max, null);
    expect(alone.toJson(), isNot(contains('documents')));
  });

  Future<void> waitForDocument(WidgetTester tester) async {
    for (var i = 0; i < 100 && find.text('確認して追加').evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump(const Duration(milliseconds: 30));
    }
    expect(find.text('確認して追加'), findsOneWidget);
  }

  Future<void> loadFile(WidgetTester tester, String label) async {
    final finder = find.text(label);
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pump();
    await waitForDocument(tester);
  }

  testWidgets(
    'a standalone file requires review, can be edited and shares no filename or original',
    (tester) async {
      final storage = _Service();
      final data = withDocuments(alone: true);
      await _open(
        tester,
        storage,
        agenda: data,
        pickFile: () async => XFile.fromData(
          Uint8List.fromList(utf8.encode('PRIVATE 取り込み前')),
          name: 'PRIVATE.txt',
          path: 'PRIVATE.txt',
        ),
      );
      await _tap(tester, '授業予定');
      await _tap(tester, '課題');
      await _tap(tester, '添付ファイル・授業資料のテキスト');
      await _tap(tester, '内容を確認');
      expect(find.text('共有する'), findsNothing);
      await loadFile(tester, '資料を端末から選ぶ');
      expect(find.text('PRIVATE 取り込み前'), findsOneWidget);
      expect(data.documentCount, 0);
      expect(storage.methods, isEmpty);
      await tester.enterText(find.byType(TextFormField).first, '講義資料');
      await tester.enterText(find.byType(TextFormField).last, '今週の範囲');
      await _tap(tester, '確認して追加');
      expect(data.documentCount, 1);
      expect(data.preview, contains('今週の範囲'));
      expect(data.preview, isNot(contains('PRIVATE')));
      expect(storage.methods, isEmpty);
      await _tap(tester, '共有する');
      expect(storage.shared.values.single['documents'], [
        {'format': 'txt', 'title': '講義資料', 'content': '今週の範囲'},
      ]);
      expect(
        storage.storage.values.toString(),
        isNot(matches('今週の範囲|PRIVATE|講義資料')),
      );
    },
  );

  testWidgets('notice pages keep attachments when returning and sharing', (
    tester,
  ) async {
    final service = _Service();
    final data = GakujoAgenda.capture(
      now: _now,
      account: 'student-a',
      extras: {AgendaExtra.read, AgendaExtra.documents},
      readList: noticeList(62, unread: false),
    );
    await _open(
      tester,
      service,
      agenda: data,
      pickFile: () async => XFile.fromData(
        Uint8List.fromList(utf8.encode('末尾の資料')),
        name: 'example.txt',
        path: 'example.txt',
      ),
    );
    await _tap(tester, '内容を確認');
    expect(find.text('未読の先頭'), findsNothing);
    await _tap(tester, '最後へ');
    await _tap(tester, '既読のお知らせ 62');
    await loadFile(tester, '添付を端末から選ぶ');
    await _tap(tester, '戻る');
    expect(data.documentCount, 0);
    await _tap(tester, '既読のお知らせ 62');
    await loadFile(tester, '添付を端末から選ぶ');
    await _tap(tester, '確認して追加');
    expect(find.text('既読のお知らせ 62'), findsOneWidget);
    await _tap(tester, '既読の先頭');
    await _tap(tester, '既読のお知らせ 1');
    await _tap(tester, 'この連絡を共有・コピーに含める');
    await _tap(tester, '共有する');
    final sent = service.shared.values.single['readMessages'] as List;
    expect(sent, hasLength(61));
    expect(sent.first['title'], '既読のお知らせ 2');
    expect(sent.last['title'], '既読のお知らせ 62');
    expect(sent.last['attachments'], [
      {'format': 'txt', 'content': '末尾の資料'},
    ]);
  });

  testWidgets(
    'notice attachment is fetched individually without sharing message content',
    (tester) async {
      final service = _Service();
      final data = withDocuments();
      var downloads = 0;
      await _open(
        tester,
        service,
        agenda: data,
        loadNotice: (agenda, prepare) async {
          final cfg = prepare();
          if (cfg.containsKey('attachment')) {
            expect(cfg, {'attachment': '111-0'});
            downloads++;
            return {'bytes': Uint8List.fromList(utf8.encode('資料の本文'))};
          }
          expect(cfg['listAttachments'], true);
          expect(cfg['messageContent'], isNull);
          return {
            'content': 'PRIVATE',
            'attachmentCount': 1,
            'files': [
              {'name': 'PRIVATE.txt', 'format': 'txt', 'handle': '111-0'},
            ],
          };
        },
      );
      await _tap(tester, '内容を確認');
      await _tap(tester, '授業資料のお知らせ');
      await _tap(tester, '学情の添付を確認');
      expect(downloads, 0);
      if (find.text('学情から読み込む　PRIVATE.txt').evaluate().isEmpty) {
        await _tap(tester, '授業資料のお知らせ');
      }
      expect(find.textContaining('学情の添付は1件です'), findsOneWidget);
      await loadFile(tester, '学情から読み込む　PRIVATE.txt');
      expect(downloads, 1);
      expect(data.documentCount, 0);
      await _tap(tester, '確認して追加');
      expect(data.preview, contains('資料の本文'));
      await _tap(tester, '共有する');
      final json = service.shared.values.single;
      expect(json['readMessages'][0].containsKey('attachmentCount'), false);
      expect(json['readMessages'][0]['attachments'], [
        {'format': 'txt', 'content': '資料の本文'},
      ]);
      expect(json.toString(), isNot(matches('PRIVATE|111-0')));
      expect(
        service.storage.values.toString(),
        isNot(matches('資料の本文|PRIVATE|111-0')),
      );
    },
  );

  testWidgets(
    'unread attachment requires confirmation, late download is discarded',
    (tester) async {
      var current = true;
      final data = notices(optIn: false, files: true, current: () => current);
      final service = _Service();
      final requests = <Map<String, Object?>>[];
      await _open(
        tester,
        service,
        agenda: data,
        loadNotice: (_, prepare) async {
          final cfg = prepare();
          requests.add(cfg);
          if (cfg.containsKey('attachment')) {
            current = false;
            return {'bytes': utf8.encode('PRIVATE')};
          }
          expect(cfg['listAttachments'], true);
          expect(cfg['openUnread'], true);
          expect(cfg.containsKey('messageContent'), isFalse);
          return {
            'files': [
              {'name': '案内.txt', 'handle': '123-1', 'format': 'txt'},
            ],
          };
        },
      );
      await _tap(tester, '内容を確認');
      await _tap(tester, '未開封のお知らせ');
      await _tap(tester, '未読の添付を確認…');
      await _tap(tester, 'キャンセル');
      expect(requests, isEmpty);
      await _tap(tester, '未読の添付を確認…');
      await _tap(tester, '既読にして添付を確認');
      expect(requests, hasLength(1));
      if (find.text('学情から読み込む　案内.txt').evaluate().isEmpty) {
        await _tap(tester, '未開封のお知らせ');
      }
      await _tap(tester, '学情から読み込む　案内.txt');
      expect(requests, hasLength(2));
      expect(requests.last, {'attachment': '123-1'});
      expect(data.documentCount, 0);
      expect(find.textContaining('PRIVATE'), findsNothing);
      expect(find.text('共有する'), findsNothing);
      expect(service.methods, isEmpty);
    },
  );

  testWidgets(
    'a manually chosen report handout can be discarded or attached without a report body',
    (tester) async {
      final service = _Service();
      final data = withDocuments();
      await _open(
        tester,
        service,
        agenda: data,
        pickFile: () async => XFile.fromData(
          utf8.encode('配布文'),
          name: 'PRIVATE.md',
          path: 'PRIVATE.md',
        ),
      );
      await _tap(tester, '内容を確認');
      await _tap(tester, '添付を追加　実験');
      await loadFile(tester, '添付を端末から選ぶ');
      await _tap(tester, '戻る');
      expect(data.documentCount, 0);
      expect(find.textContaining('配布文'), findsNothing);
      if (find.text('添付を端末から選ぶ').evaluate().isEmpty) {
        await _tap(tester, '添付を追加　実験');
      }
      await loadFile(tester, '添付を端末から選ぶ');
      await _tap(tester, '確認して追加');
      await _tap(tester, '共有する');
      final json = service.shared.values.single;
      expect(json['assignments'].single['attachments'], [
        {'format': 'md', 'content': '配布文'},
      ]);
      expect(json['assignments'].single.containsKey('content'), false);
      expect(json.toString(), isNot(contains('PRIVATE')));
    },
  );

  test('a date in the title is not a missing posting date', () {
    const title = '2026/12/24 休講';
    final agenda = GakujoAgenda.capture(
      now: _now,
      account: 'student-a',
      extras: {AgendaExtra.unread},
      unreadList: {
        'status': 'ok',
        'complete': false,
        'items': [
          {'title': title, 'text': '$title - 授業'},
          {'title': title, 'postedAt': '', 'text': '$title - 授業'},
          {'title': title, 'postedAt': '2026/12/20 15:00:00'},
          {'title': title, 'text': '2026/12/21 15:00:00 $title'},
        ],
      },
    );
    expect(agenda.toJson()['unreadMessages'], [
      {'title': title},
      {'title': title},
      {'title': title, 'postedOn': '2026-12-20'},
      {'title': title, 'postedOn': '2026-12-21'},
    ]);
  });

  testWidgets('manual report input stays in the preview until confirmed', (
    tester,
  ) async {
    final service = _Service();
    await _open(tester, service, agenda: reports(source: null));
    await _tap(tester, '課題本文');
    expect(find.textContaining('「見出し」を自動'), findsOneWidget);
    expect(find.textContaining('未保存の入力'), findsOneWidget);
    await _tap(tester, '授業予定');
    expect(find.textContaining('未保存の入力'), findsNothing);
    await _tap(tester, '内容を確認');
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '共有する'))
          .onPressed,
      isNull,
    );
    await _tap(tester, '本文を追加　実験');
    await tester.enterText(find.byType(TextFormField), '調査\n例を挙げる');
    await tester.pumpAndSettle();
    expect(find.textContaining('本文　調査\n例を挙げる'), findsOneWidget);
    expect(service.methods, isEmpty);
    await _tap(tester, '共有する');
    expect(
      service.shared.values.single['assignments'][0]['content'],
      '調査\n例を挙げる',
    );
    expect(service.storage.values.values.single, isNot(contains('調査')));
  });

  for (final bulk in [false, true]) {
    testWidgets(
      'lost DELETE survives reopening, blocks pairing and retries (bulk=$bulk)',
      (tester) async {
        final service = _Service();
        final app = service.connect();
        await app.share(_server, sample());
        service.loseDeleteReply = true;
        if (bulk) {
          expect(await service.stop(), DeviceDisconnectResult.unconfirmed);
        } else {
          await expectLater(app.revoke(), throwsA(isA<SocketException>()));
        }
        expect(service.shared, isEmpty);
        final restored = service.connect();
        await restored.load();
        expect(restored.revocationPending, isTrue);
        expect(restored.lastShared, isNull);
        service.methods.clear();
        for (final action in [
          restored.issueCode,
          restored.issueReadToken,
          () => restored.share(_server, sample()),
        ]) {
          await expectLater(action(), throwsA(isA<ConnectorException>()));
        }
        expect(service.methods, isEmpty);
        service.loseDeleteReply = false;
        service.throttleDelete = true;
        await expectLater(
          restored.revoke(),
          throwsA(isA<ConnectorException>()),
        );
        await _open(tester, service);
        expect(find.textContaining('解除を確認できていません'), findsOneWidget);
        expect(find.text('ペアリングコードを発行'), findsNothing);
        expect(find.text('内容を確認'), findsNothing);
        expect(find.textContaining('共有中　'), findsNothing);
        service.throttleDelete = false;
        await _tap(tester, '解除を再試行');
        expect(service.methods, ['DELETE', 'DELETE']);
        expect(await service.stop(), DeviceDisconnectResult.noRecords);
        expect(find.text('内容を確認'), findsOneWidget);
      },
    );
  }

  test('explicit device retry requests another keyring unlock', () async {
    final service = _Service();
    await service.connect().share(_server, sample());
    final inner = _CancelUnlockOnce()..values.addAll(service.storage.values);
    final gate = KeyringLockGateStorage(inner: inner);
    service.overrideStorage = gate;
    service.methods.clear();
    expect(await service.stop(), DeviceDisconnectResult.unconfirmed);
    await expectLater(
      gate.read(key: 'background'),
      throwsA(isA<PlatformException>()),
    );
    expect(inner.attempts, 1);
    expect(service.methods, isEmpty);
    expect(await service.stop(), DeviceDisconnectResult.disconnected);
    expect(service.methods, ['DELETE']);
  });

  for (final device in [false, true]) {
    testWidgets(
      'server deletion survives read-only storage on reopen (device=$device)',
      (tester) async {
        final service = _Service();
        await service.connect().share(_server, sample());
        service.overrideStorage = _ReadOnlyStorage(
          service.storage.values.values.single,
        );
        if (device) {
          await service.stop();
        } else {
          final c = service.connect();
          await c.load();
          await expectLater(c.revoke(), throwsA(isA<ConnectorException>()));
        }
        expect(service.shared, isEmpty);
        await _open(tester, service);
        expect(find.textContaining('共有中　'), findsNothing);
        expect(find.textContaining('サーバーでの停止'), findsOneWidget);
        expect(find.text('ペアリングコードを発行'), findsNothing);
        final store = service.overrideStorage! as _ReadOnlyStorage;
        store.writable = true;
        service.methods.clear();
        await _tap(tester, '記録の削除を再試行');
        expect(service.methods, isEmpty);
        expect(store.data, '{}');
        expect(find.text('内容を確認'), findsOneWidget);
      },
    );
  }

  for (final device in [false, true]) {
    testWidgets('cold restart never revives a deleted share (device=$device)', (
      tester,
    ) async {
      final service = _Service();
      await service.connect().share(_server, sample(assignments: false));
      final saved = service.storage.values.values.single;
      service.overrideStorage = _ReadOnlyStorage(saved);
      if (device) {
        expect(await service.stop(), DeviceDisconnectResult.cleanupRequired);
      } else {
        final c = service.connect();
        await c.load();
        await expectLater(c.revoke(), throwsA(isA<ConnectorException>()));
      }
      expect(service.shared, isEmpty);
      // A new storage instance, with only the durable bytes from before DELETE.
      final restarted = _ReadOnlyStorage(
        (service.overrideStorage! as _ReadOnlyStorage).data,
      );
      expect(restarted.data, saved);
      service.overrideStorage = restarted;
      service.methods.clear();
      await _open(tester, service);
      expect(find.textContaining('共有中　'), findsNothing);
      expect(find.textContaining('前回の共有　'), findsNothing);
      expect(find.text('ペアリングコードを発行'), findsNothing);
      expect(service.methods, isEmpty);
      await _tap(tester, '共有状況を確認');
      expect(find.textContaining('サーバーでの停止'), findsOneWidget);
      expect(find.textContaining('共有中　'), findsNothing);
      expect(service.methods, ['GET']);
      restarted.writable = true;
      await _tap(tester, '記録の削除を再試行');
      expect(restarted.data, '{}');
      expect(service.methods, ['GET']);
    });
  }

  for (final reuse in [true, false]) {
    testWidgets('retained personal slot survives restart (reuse=$reuse)', (
      tester,
    ) async {
      final service = _Service()..loseReply = true;
      await expectLater(
        service.connect().share(_server, sample()),
        throwsA(isA<SocketException>()),
      );
      final owner = service.shared.keys.single;
      service.shared.clear();
      service.loseReply = false;
      service.statusBody = '{"active":false,"retained":true}';
      service.methods.clear();
      await _open(tester, service);
      await _tap(tester, '共有状況を確認');
      expect(find.textContaining('個人用'), findsOneWidget);
      expect(find.text('記録の削除を再試行'), findsNothing);
      expect(find.text('共有状況を確認'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      final restarted = _ReadOnlyStorage(service.storage.values.values.single)
        ..writable = true;
      service.overrideStorage = restarted;
      final app = service.connect();
      await app.load();
      expect(app.active, isFalse);
      expect(app.registrationOnly, isFalse);
      expect(app.registrationPending, isFalse);
      expect(app.uploadPending, isFalse);
      expect(app.cleanupRequired, isFalse);
      expect(app.needsStatusCheck, isFalse);
      expect(app.canPair, isFalse);
      expect(app.lastShared, isNull);
      expect(restarted.data, contains(owner));
      await _open(tester, service);
      expect(find.textContaining('個人用'), findsOneWidget);
      expect(find.textContaining('登録済み'), findsNothing);
      expect(find.textContaining('共有中　'), findsNothing);
      expect(find.text('ペアリングコードを発行'), findsNothing);
      expect(service.methods, ['GET']);
      if (reuse) {
        await _tap(tester, '内容を確認');
        await _tap(tester, '共有する');
        expect(service.shared.keys.single, owner);
        expect(service.methods, ['GET', 'PUT', 'POST']);
      } else {
        await _tap(tester, '接続を解除');
        await _tap(tester, '削除して解除');
        expect(service.methods, ['GET', 'DELETE']);
        expect(service.deletedKey, owner);
        expect(restarted.data, '{}');
      }
    });
  }

  for (final delivered in [true, false]) {
    testWidgets('check status after a lost first reply (stored=$delivered)', (
      tester,
    ) async {
      final service = _Service()
        ..loseReply = true
        ..putStatus = delivered ? 204 : 503;
      await expectLater(
        service.connect().share(_server, sample()),
        throwsA(isA<SocketException>()),
      );
      final saved = service.storage.values.values.single;
      final restarted = _ReadOnlyStorage(saved)..writable = true;
      service.overrideStorage = restarted;
      service.methods.clear();
      await _open(tester, service);
      expect(find.textContaining('共有状況が不明'), findsOneWidget);
      expect(service.methods, isEmpty);
      await _tap(tester, '共有状況を確認');
      expect(service.methods, ['GET']);
      expect(find.textContaining('共有中　'), findsNothing);
      expect(find.text('ペアリングコードを発行'), findsNothing);
      expect(restarted.data, saved);
      if (delivered) {
        expect(find.textContaining('共有は有効です'), findsOneWidget);
        final reopened = service.connect();
        await reopened.load();
        expect(reopened.remainingLifetime, isNotNull);
        expect(reopened.lastShared, isNull);
        for (final issue in [reopened.issueCode, reopened.issueReadToken]) {
          await expectLater(issue(), throwsA(isA<ConnectorException>()));
        }
        expect(service.methods, ['GET']);
        await reopened.revoke();
        expect(service.methods, ['GET', 'DELETE']);
      } else {
        expect(find.textContaining('サーバーでの停止'), findsOneWidget);
        await _tap(tester, '記録の削除を再試行');
        expect(service.methods, ['GET']);
      }
      expect(restarted.data, '{}');
    });
  }

  testWidgets('cold restart restores only a confirmed, matching active scope', (
    tester,
  ) async {
    final service = _Service();
    await service.connect().share(_server, sample(assignments: false));
    final saved = service.storage.values.values.single;
    final restarted = _ReadOnlyStorage(saved);
    service.overrideStorage = restarted;
    service.methods.clear();
    await _open(tester, service);
    expect(find.textContaining('共有中　'), findsNothing);
    expect(service.methods, isEmpty);
    await _tap(tester, '共有状況を確認');
    expect(find.text('共有中　授業予定'), findsOneWidget);
    expect(find.text('ペアリングコードを発行'), findsOneWidget);
    expect(restarted.data, saved);
    expect(service.methods, ['GET']);
    await tester.pumpWidget(const SizedBox());
    await _open(tester, service);
    expect(find.text('共有中　授業予定'), findsOneWidget);
    expect(service.methods, ['GET']);
    expect(service.shared, hasLength(1));
  });

  testWidgets(
    'unavailable or malformed status leaves the share unconfirmed and revocable',
    (tester) async {
      final service = _Service();
      await service.connect().share(_server, sample());
      final saved = service.storage.values.values.single;
      final restarted = _ReadOnlyStorage(saved)..writable = true;
      service.overrideStorage = restarted;
      service.methods.clear();
      await _open(tester, service);
      for (final (status, body) in [
        (0, ''),
        (403, '{"error":"suspended"}'),
        (403, '{"active":false}'),
        (404, ''),
        (429, ''),
        (503, ''),
        (200, 'not json'),
        (200, '{"active":"false"}'),
        (200, '{"active":false,"expires":1}'),
        (200, '{"active":false,"retained":false}'),
        (200, '{"active":false,"retained":true,"expires":1}'),
        (200, '{"active":true}'),
        (200, '{"active":true,"expires":-1}'),
      ]) {
        service.statusResponse = status;
        service.statusBody = body;
        await _tap(tester, '共有状況を確認');
        expect(find.textContaining('共有中　'), findsNothing);
        expect(find.textContaining('前回の共有　'), findsNothing);
        expect(find.text('ペアリングコードを発行'), findsNothing);
        expect(find.text('記録の削除を再試行'), findsNothing);
        expect(restarted.data, saved);
      }
      expect(service.methods, List.filled(13, 'GET'));
      await _tap(tester, '接続を解除');
      await _tap(tester, '削除して解除');
      expect(service.methods.last, 'DELETE');
      expect(service.shared, isEmpty);
      expect(restarted.data, '{}');
    },
  );

  for (final legacy in [false, true]) {
    testWidgets(
      'active share with unmatched expiry hides old scope (legacy=$legacy)',
      (tester) async {
        final service = _Service();
        await service.connect().share(_server, sample(assignments: false));
        final records = jsonDecode(service.storage.values.values.single);
        if (legacy) records['student-a'].remove('expires');
        final saved = jsonEncode(records);
        final restarted = _ReadOnlyStorage(saved);
        service.overrideStorage = restarted;
        final end = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 60;
        service.statusBody = jsonEncode({'active': true, 'expires': end});
        await _open(tester, service);
        await _tap(tester, '共有状況を確認');
        expect(find.textContaining('共有は有効です'), findsOneWidget);
        expect(find.textContaining('共有中　'), findsNothing);
        expect(find.textContaining('前回の共有　'), findsNothing);
        expect(restarted.data, saved);
        await _tap(tester, 'ペアリングコードを発行');
        expect(find.text('0123456789abcdef1234'), findsOneWidget);
        await tester.pump(const Duration(seconds: 61));
        expect(find.text('0123456789abcdef1234'), findsNothing);
        expect(find.textContaining('共有期限が切れています'), findsOneWidget);
      },
    );
  }

  test('duplicate owner keys cannot authorize a second account', () async {
    final service = _Service();
    final a = service.connect();
    await a.share(_server, sample());
    final store = service.storage.values;
    final records = jsonDecode(store.values.single) as Map;
    records['student-b'] = {...records['student-a'] as Map, 'classes': false};
    store[store.keys.single] = jsonEncode(records);
    service.methods.clear();
    final b = service.connect('student-b');
    await expectLater(b.load(), _problem('重複'));
    expect(b.origin, isNull);
    expect(b.canPair, isFalse);
    await expectLater(b.issueCode(), throwsA(isA<ConnectorException>()));
    await expectLater(a.connections(), _problem('重複'));
    await expectLater(a.issueReadToken(), _problem('重複'));
    await expectLater(a.share(_server, sample()), _problem('重複'));
    expect(service.methods, isEmpty);
    expect(await service.stop(), DeviceDisconnectResult.disconnected);
    expect(service.shared, isEmpty);
  });

  test(
    'restart requires a check per account, even for identical saved bytes',
    () async {
      final service = _Service();
      await service.connect().share(_server, sample());
      final records = jsonDecode(service.storage.values.values.single);
      final restarted = _ReadOnlyStorage(jsonEncode(records));
      service.overrideStorage = restarted;
      service.methods.clear();
      final a = service.connect();
      final b = service.connect('student-b');
      await a.load();
      await a.checkStatus();
      expect(a.active, isTrue);
      // Exercise the in-memory session cache independently of duplicate keys
      // in a single storage read, which are now rejected during load.
      restarted.data = jsonEncode({'student-b': records['student-a']});
      await b.load();
      expect(b.needsStatusCheck, isTrue);
      expect(b.lastShared, isNull);
      for (final issue in [b.issueCode, b.issueReadToken]) {
        await expectLater(issue(), throwsA(isA<ConnectorException>()));
      }
      expect(service.methods, ['GET']);
    },
  );

  for (final change in ['account', 'record']) {
    test('ignore a late positive status after changing the $change', () async {
      final service = _Service();
      await service.connect().share(_server, sample());
      final saved = service.storage.values.values.single;
      final restarted = _ReadOnlyStorage(saved);
      service.overrideStorage = restarted;
      var current = true;
      final c = GakujoConnector(
        account: 'student-a',
        storage: restarted,
        current: () => current,
        request: (method, url, key, body, check) async {
          final response = await service.send(method, url, key, body, check);
          if (change == 'account') {
            current = false;
          } else {
            restarted.data = '{}';
          }
          return response;
        },
      );
      await c.load();
      await expectLater(c.checkStatus(), throwsA(isA<ConnectorException>()));
      expect(c.active, isFalse);
      restarted.data = saved;
      final reopened = service.connect();
      await reopened.load();
      expect(reopened.needsStatusCheck, isTrue);
    });
  }

  for (final late in [true, false]) {
    for (final token in [true, false]) {
      test('ignore stale issuance (late=$late, token=$token)', () async {
        final service = _Service();
        await service.connect().share(_server, sample());
        service.methods.clear();
        final client = GakujoConnector(
          account: 'student-a',
          storage: service.storage,
          current: () => true,
          request: (method, url, key, body, check) async {
            check();
            service.methods.add(method);
            service.storage.values.clear();
            return StarSyncHttpResponse(
              200,
              _Headers(),
              utf8.encode(
                jsonEncode(
                  token ? {'token': 'mbg_${'a' * 64}'} : {'code': '0' * 20},
                ),
              ),
            );
          },
        );
        await client.load();
        if (!late) service.storage.values.clear();
        await expectLater(
          token ? client.issueReadToken() : client.issueCode(),
          throwsA(isA<ConnectorException>()),
        );
        expect(service.methods, late ? ['POST'] : isEmpty);
        expect(service.storage.values, isEmpty);
      });
    }
  }

  testWidgets('failed local cleanup is distinct from a failed DELETE', (
    tester,
  ) async {
    final service = _Service();
    await service.connect().share(_server, sample());
    service.overrideStorage = _ReadOnlyStorage(
      service.storage.values.values.single,
    );
    await _open(tester, service);
    await _tap(tester, '接続を解除');
    await _tap(tester, '削除して解除');
    expect(find.textContaining('サーバーでの停止'), findsOneWidget);
    expect(find.text('端末の設定だけを削除'), findsNothing);
    expect(find.text('記録の削除を再試行'), findsOneWidget);
    expect(find.textContaining('共有中　'), findsNothing);
  });

  testWidgets('connector uses settings rows and keeps phone tap targets', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await _open(tester, _Service());

    void checkStep(String title) {
      expect(find.widgetWithText(SettingsSubheading, title), findsOneWidget);
      expect(find.byType(SettingsCard), findsOneWidget);
    }

    checkStep('コネクタ');
    final classes = find.widgetWithText(CheckboxListTile, '授業予定');
    final context = tester.element(classes);
    expect(
      ListTileTheme.of(context).titleTextStyle,
      settingsListTileTheme(context).titleTextStyle,
    );
    expect(tester.getSize(classes).height, greaterThanOrEqualTo(48));
    await _tap(tester, '内容を確認');
    checkStep('共有内容の確認');
    await _tap(tester, '共有する');
    checkStep('コネクタを追加');
    for (final service in ['Claude', 'ChatGPT']) {
      final row = find.widgetWithText(ListTile, 'URLをコピーして$serviceを開く');
      expect(tester.getSize(row).height, greaterThanOrEqualTo(48));
    }
    final copy = find.ancestor(
      of: find.byTooltip('MCP サーバー URLをコピー'),
      matching: find.byType(IconButton),
    );
    expect(tester.getSize(copy).shortestSide, greaterThanOrEqualTo(48));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('service guides copy only public setup data on a narrow phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final service = _Service();
    final opened = <String>[];
    final copies = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copies.add((call.arguments as Map)['text'] as String);
        }
        return null;
      },
    );
    await _open(
      tester,
      service,
      defaultOrigin: 'https://default.example.org',
      openUrl: (url) async {
        opened.add(url.toString());
        return true;
      },
    );
    await _tap(tester, '内容を確認');
    await _tap(tester, '自分のMCPサーバーを使う');
    const mcp = 'https://agenda.example.org/mcp';
    await tester.enterText(find.widgetWithText(TextField, 'MCP サーバー URL'), mcp);
    await tester.pumpAndSettle();
    await _tap(tester, '共有する');
    expect(find.byType(ChoiceChip), findsNWidgets(3));
    expect(find.text('Claude・ChatGPT'), findsOneWidget);
    expect(find.text('Claude'), findsNothing);
    expect(find.text('ChatGPT'), findsNothing);
    for (final name in ['Muse', 'その他', 'Claude・ChatGPT']) {
      await _tap(tester, name);
    }
    expect(opened, isEmpty);
    expect(copies, isEmpty);
    expect(service.methods, ['GET', 'PUT', 'POST']);
    expect(find.textContaining('カスタムコネクタ'), findsOneWidget);
    expect(find.textContaining('Plugins'), findsOneWidget);
    expect(find.textContaining('権限'), findsOneWidget);
    expect(find.textContaining('OAuth'), findsOneWidget);
    expect(find.text(mcp), findsOneWidget);
    expect(find.text('0123456789abcdef1234'), findsOneWidget);
    expect(find.text('URLをコピーしてClaudeを開く'), findsOneWidget);
    expect(find.text('URLをコピーしてChatGPTを開く'), findsOneWidget);
    expect(find.text('トークンを発行してコピー'), findsNothing);
    await _tap(tester, 'URLをコピーしてClaudeを開く');
    expect(opened, ['https://claude.ai/customize/connectors']);
    expect(copies, [mcp]);

    await _tap(tester, 'URLをコピーしてChatGPTを開く');
    expect(opened.last, 'https://chatgpt.com/plugins');
    expect(copies, [mcp, mcp]);

    await _tap(tester, 'Muse');
    expect(find.text('URLをコピーしてClaudeを開く'), findsNothing);
    expect(find.text('URLをコピーしてChatGPTを開く'), findsNothing);
    expect(find.text('0123456789abcdef1234'), findsNothing);
    expect(find.text(mcp), findsNothing);
    expect(
      find.text('https://agenda.example.org/openapi.json'),
      findsOneWidget,
    );
    await _tap(tester, 'Muse のヘルプを開く');
    expect(opened, [
      'https://claude.ai/customize/connectors',
      'https://chatgpt.com/plugins',
      'https://www.meta.com/en-gb/help/superintelligence/1687253048996149/',
    ]);
    expect(copies, [mcp, mcp]);
    await _tap(tester, 'Muse への依頼文をコピー');
    final prompt = copies.last;
    expect(prompt, contains('https://agenda.example.org/openapi.json'));
    expect(prompt, contains('GET /mcp/agenda'));
    expect(prompt, contains('Bearer'));
    expect(prompt, contains('チャットでは求めない'));
    expect(prompt, contains('認証欄がなければ中止'));
    expect(prompt, isNot(contains('0123456789abcdef1234')));
    expect(prompt, isNot(contains('mbg_')));
    expect(prompt, isNot(contains('課題1')));
    expect(prompt, isNot(contains(service.shared.keys.single)));
    expect(service.methods, ['GET', 'PUT', 'POST']);
    await _tap(tester, 'トークンを発行してコピー');
    expect(service.methods, ['GET', 'PUT', 'POST', 'POST']);
    expect(copies.last, 'mbg_${'a' * 64}');
    expect(find.textContaining('mbg_'), findsNothing);
    await _tap(tester, 'Muse への依頼文をコピー');
    expect(copies.last, prompt);
    await tester.pump(const Duration(minutes: 3));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('failed launches keep the MCP URL and pairing code available', (
    tester,
  ) async {
    final service = _Service();
    var attempts = 0;
    await _open(
      tester,
      service,
      openUrl: (_) async {
        if (++attempts == 1) return false;
        throw const FormatException();
      },
    );
    await _tap(tester, '内容を確認');
    await _tap(tester, '共有する');
    for (var i = 1; i <= 2; i++) {
      await _tap(tester, 'URLをコピーしてChatGPTを開く');
      expect(attempts, i);
      expect(find.textContaining('開けませんでした'), findsOneWidget);
      expect(find.text('https://agenda.example.org/mcp'), findsOneWidget);
      expect(find.text('0123456789abcdef1234'), findsOneWidget);
    }
    expect(service.methods, ['GET', 'PUT', 'POST']);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('normal ten minute code timeout does not end a valid share', (
    tester,
  ) async {
    final service = _Service();
    await service.connect().share(_server, sample());
    await _open(tester, service);
    await _tap(tester, 'ペアリングコードを発行');
    await _tap(tester, 'その他');
    await tester.pump(const Duration(minutes: 9));
    expect(find.text('0123456789abcdef1234'), findsOneWidget);
    await tester.pump(const Duration(minutes: 1));
    expect(find.text('0123456789abcdef1234'), findsNothing);
    expect(find.text('ペアリングコードを発行'), findsOneWidget);
    await _tap(tester, 'ペアリングコードを発行');
    expect(find.text('REST API・その他の認証方法'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  for (final token in [false, true]) {
    test(
      'missing share during issuance clears active scope (token=$token)',
      () async {
        final service = _Service();
        final c = service.connect();
        await c.share(_server, sample());
        service.missingShare = true;
        await expectLater(
          token ? c.issueReadToken() : c.issueCode(),
          throwsA(isA<ConnectorException>()),
        );
        expect(c.expired, isTrue);
        final loaded = service.connect();
        await loaded.load();
        expect(loaded.expired, isTrue);
        expect(await loaded.share(_server, sample()), ShareOutcome.updated);
        expect(loaded.expired, isFalse);
      },
    );
  }

  for (final pair in [false, true]) {
    testWidgets('idle share expires with no code visible (paired=$pair)', (
      tester,
    ) async {
      final service = _Service();
      await service.connect().share(_server, sample());
      final records = jsonDecode(service.storage.values.values.single);
      final end = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 60;
      records['student-a']['expires'] = end;
      service.overrideStorage = _ReadOnlyStorage(jsonEncode(records));
      service.statusBody = jsonEncode({'active': true, 'expires': end});
      await _open(tester, service);
      await _tap(tester, '共有状況を確認');
      if (pair) {
        await _tap(tester, 'ペアリングコードを発行');
        await _tap(tester, '戻る');
      }
      expect(find.textContaining('共有中　'), findsOneWidget);
      service.methods.clear();
      await tester.pump(const Duration(seconds: 61));
      expect(find.textContaining('共有中　'), findsNothing);
      expect(find.textContaining('共有期限が切れています'), findsOneWidget);
      expect(find.text('ペアリングコードを発行'), findsNothing);
      expect(service.methods, isEmpty);
    });
  }

  testWidgets(
    'code disappears when share expires before the ten minute limit',
    (tester) async {
      final service = _Service();
      await service.connect().share(_server, sample());
      final values = service.storage.values;
      final records = jsonDecode(values.values.single);
      records['student-a']['expires'] =
          DateTime.now().millisecondsSinceEpoch ~/ 1000 + 60;
      values[values.keys.single] = jsonEncode(records);
      service.statusBody = jsonEncode({
        'active': true,
        'expires': records['student-a']['expires'],
      });
      await _open(tester, service);
      expect(find.text('ペアリングコードを発行'), findsNothing);
      await _tap(tester, '共有状況を確認');
      await _tap(tester, 'ペアリングコードを発行');
      expect(find.text('0123456789abcdef1234'), findsOneWidget);
      await tester.pump(const Duration(seconds: 61));
      expect(find.text('0123456789abcdef1234'), findsNothing);
      expect(find.textContaining('共有期限'), findsWidgets);
      expect(find.text('ペアリングコードを発行'), findsNothing);
    },
  );

  test('throttled DELETE restores the confirmed record and a failed store still sends DELETE', () async {
    final service = _Service();
    final app = service.connect();
    await app.share(_server, sample(classes: false));
    final before = service.storage.values.values.single;
    await expectLater(app.forgetLocally(), throwsA(isA<ConnectorException>()));
    service.throttleDelete = true;
    expect(await service.stop(), DeviceDisconnectResult.unconfirmed);
    expect(service.storage.values.values.single == before, isTrue);
    service.throttleDelete = false;
    service.methods.clear();
    final result = await GakujoConnector.revokeDeviceShares(
      storage: _ReadOnlyStorage(before),
      current: () => true,
      request: service.send,
    );
    expect(result, DeviceDisconnectResult.cleanupRequired);
    expect(service.methods, ['DELETE']);
    expect(service.shared, isEmpty);
  });

  testWidgets('malformed records do not hide or erase another account', (
    tester,
  ) async {
    final service = _Service();
    expect(await service.stop(), DeviceDisconnectResult.noRecords);
    await service
        .connect('student-b')
        .share(_server, sample(account: 'student-b'));
    final store = service.storage.values;
    final key = store.keys.single;
    store[key] = jsonEncode({
      'student-a': 'broken',
      ...jsonDecode(store[key]!) as Map,
    });
    expect(await service.stop(), DeviceDisconnectResult.unconfirmed);
    expect(service.shared, isEmpty);
    await _open(tester, service);
    expect(find.textContaining('設定が壊れて'), findsOneWidget);
    await _tap(tester, '端末の設定だけを削除');
    expect(find.textContaining('最長30日間'), findsOneWidget);
    await _tap(tester, '端末からのみ削除');
    expect(await service.stop(), DeviceDisconnectResult.noRecords);
    store[key] = '{';
    expect(await service.stop(), DeviceDisconnectResult.unconfirmed);
    expect(store[key], '{');
  });

  testWidgets('a refused update after restart preserves the edited preview', (
    tester,
  ) async {
    final service = _Service();
    await service.connect().share(_server, sample());
    final saved = service.storage.values.values.single;
    final restarted = _ReadOnlyStorage(saved);
    service.overrideStorage = restarted;
    service.methods.clear();
    await _open(tester, service, agenda: reports(source: null));
    await _tap(tester, '課題本文');
    await _tap(tester, '内容を確認');
    await _tap(tester, '本文を追加　実験');
    await tester.enterText(find.byType(TextFormField), '編集中の課題文');
    await tester.pumpAndSettle();
    await _tap(tester, '共有する');
    expect(service.methods, isEmpty);
    expect(find.textContaining('本文　編集中の課題文'), findsOneWidget);
    restarted.writable = true;
    for (final status in [429, 507, 400, 413, 415]) {
      service.putStatus = status;
      await _tap(tester, '共有する');
      expect(service.methods.removeLast(), 'PUT');
      expect(restarted.data, saved);
      expect(find.textContaining('本文　編集中の課題文'), findsOneWidget);
    }
    service.putStatus = 204;
    await _tap(tester, '共有する');
    expect(service.methods, ['PUT']);
    expect(
      service.shared.values.single['assignments'][0]['content'],
      '編集中の課題文',
    );
    expect(restarted.data, isNot(contains('編集中の課題文')));
  });

  testWidgets(
    'confirmed scope is separate from the edited selection after refusal',
    (tester) async {
      final service = _Service();
      await service.connect().share(_server, sample(assignments: false));
      await _open(tester, service);
      await _tap(tester, '課題');
      for (final status in [429, 507]) {
        service.putStatus = status;
        await _tap(tester, '内容を確認');
        await _tap(tester, '共有を更新');
        await _tap(tester, '戻る');
        expect(find.text('共有中　授業予定'), findsOneWidget);
        expect(
          tester
              .widget<CheckboxListTile>(
                find.widgetWithText(CheckboxListTile, '課題'),
              )
              .value,
          isTrue,
        );
      }
      service.putStatus = 204;
      service.loseReply = true;
      await _tap(tester, '内容を確認');
      await _tap(tester, '共有を更新');
      expect(find.textContaining('共有状況が不明'), findsOneWidget);
      expect(find.textContaining('共有中　'), findsNothing);
    },
  );

  testWidgets(
    'term is only shown in the preview and expired scope is not active',
    (tester) async {
      final service = _Service();
      await service.connect().share(_server, sample());
      final store = service.storage.values;
      final data = jsonDecode(store.values.single);
      data['student-a']['expires'] = 0;
      store[store.keys.single] = jsonEncode(data);
      final agenda = GakujoAgenda.capture(
        account: 'student-a',
        now: _now,
        events: const [],
        termLabel: '次のターム（第2ターム）',
      );
      await _open(tester, service, agenda: agenda);
      expect(find.textContaining('共有期限が切れています'), findsOneWidget);
      expect(find.textContaining('共有中　'), findsNothing);
      await _tap(tester, '内容を確認');
      expect(find.textContaining('次のターム（第2ターム）'), findsOneWidget);
      expect(jsonEncode(agenda), isNot(contains('ターム')));
      expect(agenda.preview, isNot(contains('ターム')));
    },
  );

  for (final result in DeviceDisconnectResult.values) {
    testWidgets('storage reset requires confirmation after $result', (
      tester,
    ) async {
      bool? proceed;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                proceed = await showGakujoDialog<bool>(
                  context: context,
                  builder: (_) => GakujoDeviceDisconnectDialog(
                    resetStorage: true,
                    revoke: () async => result,
                  ),
                );
              },
              child: const Text('開く'),
            ),
          ),
        ),
      );
      await _tap(tester, '開く');
      await _tap(tester, '解除してリセット');
      if (result == DeviceDisconnectResult.unconfirmed) {
        expect(proceed, isNull);
        await _tap(tester, 'キャンセル');
        expect(proceed, isFalse);
      } else if (result == DeviceDisconnectResult.cleanupRequired) {
        expect(proceed, isNull);
        expect(find.textContaining('サーバーでの停止'), findsOneWidget);
        await _tap(tester, 'リセットを続ける');
        expect(proceed, isTrue);
      } else {
        expect(proceed, isTrue);
      }
    });
  }

  test(
    'lost update response keeps new choices unconfirmed and revocable',
    () async {
      final service = _Service();
      final app = service.connect();
      await app.load();
      await app.share(_server, sample(assignments: false));
      service.loseReply = true;
      await expectLater(
        app.share(_server, sample(classes: false)),
        throwsA(isA<SocketException>()),
      );
      expect(service.shared.values.single['assignments'], isNotEmpty);
      final reopened = service.connect();
      await reopened.load();
      expect(reopened.lastShared, isNull);
      expect(reopened.sharedAssignments, isTrue);
      expect(reopened.sharedClasses, isFalse);
      expect(reopened.needsStatusCheck, isTrue);
      await reopened.checkStatus();
      expect(reopened.lastShared, isNull);
      expect(reopened.remainingLifetime, isNotNull);
      await expectLater(
        reopened.issueCode(),
        throwsA(isA<ConnectorException>()),
      );
      await reopened.revoke();
      expect(service.shared, isEmpty);
    },
  );

  test(
    'capacity and rate limit failures keep previous confirmed selection',
    () async {
      final service = _Service();
      final app = service.connect();
      await app.load();
      await app.share(_server, sample(classes: false));
      for (final (status, hint) in [
        (413, '受信上限'),
        (429, '待って'),
        (507, '保存容量'),
      ]) {
        service.putStatus = status;
        await expectLater(
          app.share(_server, sample()),
          throwsA(
            isA<ConnectorException>().having(
              (e) => e.message,
              'message',
              contains(hint),
            ),
          ),
        );
        final restored = service.connect();
        await restored.load();
        expect(restored.lastShared, isNotNull);
        expect(restored.sharedClasses, isFalse);
      }
    },
  );

  test('client enforces fields and rows without truncating large shares', () async {
    final service = _Service();
    final app = service.connect();
    await app.load();
    final agenda = sample();
    final report = agenda.assignments!.first;
    report['title'] = '題' * 300;
    expect(agenda.sharingProblem, isNull);
    report['title'] = '題' * 301;
    expect(agenda.sharingProblem, contains('課題の1件目の題名'));
    await expectLater(
      app.share(_server, agenda),
      throwsA(isA<ConnectorException>()),
    );
    expect(service.methods, isEmpty);
    report['title'] = '';
    expect(agenda.sharingProblem, contains('題名がありません'));
    report['title'] = '題' * 300;
    report['course'] = '科' * 300;
    agenda.assignments!.addAll(List.filled(198, report));
    expect(agenda.snapshotBytes, greaterThan(256 * 1024));
    expect(agenda.sharingProblem, isNull);
    await app.share(_server, agenda);
    expect(service.shared.values.single, jsonDecode(jsonEncode(agenda)));
    agenda.assignments!.add(report);
    expect(agenda.sharingProblem, contains('200件'));
    agenda.classes!.addAll(List.filled(500, agenda.classes!.first));
    expect(agenda.sharingProblem, contains('500件'));
  });

  test(
    'device-only action removes only confirmed shares and retries failures',
    () async {
      final service = _Service();
      final a = service.connect(), b = service.connect('student-b');
      await a.load();
      await b.load();
      await a.share(_server, sample());
      await b.share(_server, sample(account: 'student-b'));
      service.methods.clear();
      var calls = 0;
      Future<DeviceDisconnectResult> stop() =>
          GakujoConnector.revokeDeviceShares(
            current: () => true,
            storage: service.storage,
            request: (method, url, key, body, check) {
              service.failDelete = ++calls == 1;
              return service.send(method, url, key, body, check);
            },
          );
      expect(await stop(), DeviceDisconnectResult.unconfirmed);
      expect(service.shared, hasLength(1));
      expect(jsonDecode(service.storage.values.values.single), hasLength(1));
      expect(await stop(), DeviceDisconnectResult.disconnected);
      expect(await stop(), DeviceDisconnectResult.noRecords);
      expect(service.shared, isEmpty);
      expect(service.methods, ['DELETE', 'DELETE', 'DELETE']);
      final reopened = service.connect();
      await reopened.load();
      expect(await reopened.share(_server, sample()), ShareOutcome.created);
      expect(service.shared, hasLength(1));
    },
  );

  testWidgets(
    'expired share prompts for a new code even if local expiry is later',
    (tester) async {
      final service = _Service();
      await service.connect().share(_server, sample());
      service.needPair = true;
      await _open(tester, service);
      await _tap(tester, '内容を確認');
      await _tap(tester, '共有を更新');
      expect(find.textContaining('再接続'), findsOneWidget);
      expect(find.text('ペアリングコード（10分・1回）'), findsOneWidget);
      expect(service.methods.last, 'POST');
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'pairing failure does not report a failed upload; local removal needs confirmation',
    (tester) async {
      final service = _Service()..failPair = true;
      await _open(tester, service);
      await _tap(tester, '内容を確認');
      await _tap(tester, '共有する');
      expect(find.textContaining('共有は完了しました'), findsOneWidget);
      expect(find.text('ペアリングコードを発行'), findsOneWidget);
      service.failDelete = true;
      await _tap(tester, '接続を解除');
      expect(find.text('端末の設定だけを削除'), findsNothing);
      await _tap(tester, '削除して解除');
      await _tap(tester, '端末の設定だけを削除');
      expect(find.textContaining('最長30日間'), findsOneWidget);
      expect(service.storage.values.values.single, isNot('{}'));
      await _tap(tester, '端末からのみ削除');
      expect(service.shared, hasLength(1));
      expect(service.storage.values.values.single, '{}');
      expect(find.text('接続を解除しました。'), findsNothing);
    },
  );

  testWidgets('oversized title keeps local copy but prevents uploading', (
    tester,
  ) async {
    final service = _Service();
    final agenda = sample();
    agenda.assignments!.first['title'] = '題' * 301;
    await _open(tester, service, agenda: agenda);
    await _tap(tester, '内容を確認');
    expect(find.textContaining('300文字'), findsOneWidget);
    expect(find.text('コピー'), findsOneWidget);
    expect(find.text('共有する'), findsNothing);
    expect(service.methods, isEmpty);
  });

  testWidgets('storage reset warns before losing unconfirmed keys', (
    tester,
  ) async {
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: gakujoTheme(platform: TargetPlatform.android),
        home: Scaffold(
          body: GakujoDeviceDisconnectDialog(
            resetStorage: true,
            revoke: () async {
              calls++;
              return DeviceDisconnectResult.unconfirmed;
            },
          ),
        ),
      ),
    );
    expect(find.textContaining('解除用の鍵'), findsOneWidget);
    expect(find.text('解除を確認せずにリセット'), findsNothing);
    expect(calls, 0);
    await _tap(tester, '解除してリセット');
    expect(calls, 1);
    expect(find.textContaining('最長30日間'), findsOneWidget);
    expect(find.text('解除を確認せずにリセット'), findsOneWidget);
    expect(find.text('キャンセル'), findsOneWidget);
  });

  test(
    'Japan dates, allowlisted fields, account isolation and omitted categories',
    () {
      final agenda = sample();
      expect(agenda.toJson(), {
        'capturedAt': '2026-12-21T00:00:00+09:00',
        'classes': [
          {
            'title': '情報科学',
            'room': '101',
            'start': '2026-12-22T08:30:00+09:00',
            'end': '2026-12-22T10:00:00+09:00',
          },
        ],
        'assignments': [
          for (final (day, title) in [(21, '今日の課題'), (23, '課題1')])
            {
              'title': title,
              'course': '情報科学',
              'kind': 'レポート',
              'status': '未提出',
              'due': '2026-12-${day}T00:00:00+09:00',
            },
        ],
      });
      for (final excluded in ['private', '過去', '別の学生', '不明', 'student-a']) {
        expect(agenda.preview, isNot(contains(excluded)));
      }
      expect(sample(classes: false).classes, isNull);
      expect(sample(assignments: false).assignments, isNull);
      expect(
        () => sample(classes: false, assignments: false),
        throwsA(isA<ConnectorException>()),
      );
    },
  );

  test('only a clean HTTPS origin or MCP URL can be used', () {
    expect(connectorOrigin('https://agenda.example.org/mcp'), _server);
    for (final invalid in [
      'http://host',
      'https://u@host',
      'https://host:123',
      'https://host/?t=1',
      'https://host#f',
      'https://host/path',
    ]) {
      expect(connectorOrigin(invalid), isNull);
    }
  });

  test('unrecognized server receives no management key or agenda', () async {
    final storage = MemorySecureStorage();
    final methods = <String>[];
    final connector = GakujoConnector(
      account: 'student-a',
      current: () => true,
      storage: storage,
      request: (method, url, key, body, check) async {
        methods.add(method);
        expect(key, isEmpty);
        expect(body, isEmpty);
        return StarSyncHttpResponse(
          200,
          _Headers(),
          utf8.encode(
            jsonEncode({
              'resource_name': 'Unrelated',
              'resource': _server.resolve('/mcp').toString(),
            }),
          ),
        );
      },
    );
    await connector.load();
    await expectLater(
      connector.share(_server, sample()),
      throwsA(isA<ConnectorException>()),
    );
    expect(methods, ['GET']);
    expect(connector.origin, isNull);
    expect(storage.values, isEmpty);
  });

  test('lost responses leave a revocable, host-bound key only on this device for this student', () async {
    final storage = MemorySecureStorage();
    final requests = <String>[];
    var active = true;
    var fail = true;
    final keys = <String>{};
    GakujoConnector connect(String account) => GakujoConnector(
      account: account,
      current: () => active,
      storage: storage,
      request: (method, url, key, data, check) async {
        check();
        if (url.path == '/share/google') return _reply(404);
        if (method == 'GET') return discovery(url, key, data);
        expect(url, _server.resolve('/share'));
        expect(key.length, 43);
        expect(storage.values.values.single, contains(key));
        keys.add(key);
        requests.add(method);
        if (fail) throw const SocketException('offline');
        return StarSyncHttpResponse(204, _Headers(), []);
      },
    );
    final first = connect('student-a');
    await first.load();
    await expectLater(
      first.share(_server, sample()),
      throwsA(isA<SocketException>()),
    );
    final other = connect('student-b');
    await other.load();
    expect(other.origin, isNull);
    final restored = connect('student-a');
    await restored.load();
    expect(restored.origin, _server);
    await expectLater(
      restored.share(Uri.parse('https://other.example.org'), sample()),
      throwsA(isA<ConnectorException>()),
    );
    active = false;
    await expectLater(restored.issueCode(), throwsA(isA<ConnectorException>()));
    active = true;
    await expectLater(restored.revoke(), throwsA(isA<SocketException>()));
    fail = false;
    await restored.revoke();
    expect(keys, hasLength(1));
    expect(requests, ['PUT', 'DELETE', 'DELETE']);
    expect(storage.values.values.single, '{}');
  });

  testWidgets(
    'small phone: review locally, opt in, connect another client, confirm removal',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 740);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final requests = <String>[];
      final storage = MemorySecureStorage();
      final connector = GakujoConnector(
        account: 'student-a',
        current: () => true,
        storage: storage,
        request: (method, url, key, data, check) async {
          if (url.path == '/share/google') return _reply(404);
          if (method == 'GET') return discovery(url, key, data);
          requests.add(method);
          if (method == 'PUT') {
            expect(
              jsonDecode(utf8.decode(data)),
              sample(classes: false).toJson(),
            );
          }
          if (method == 'POST') {
            return StarSyncHttpResponse(
              200,
              _Headers(),
              utf8.encode('{"code":"0123456789abcdef1234"}'),
            );
          }
          return StarSyncHttpResponse(204, _Headers(), []);
        },
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: gakujoTheme(platform: TargetPlatform.android),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showGakujoDialog<void>(
                  context: context,
                  builder: (_) => GakujoConnectorDialog(
                    connector: connector,
                    defaultOrigin: _server.origin,
                    capture: (classes, assignments, extras) async =>
                        sample(classes: classes, assignments: assignments),
                  ),
                ),
                child: const Text('開く'),
              ),
            ),
          ),
        ),
      );
      Future<void> tap(String text) async {
        final finder = find.text(text);
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tap('開く');
      await tap('授業予定');
      await tap('内容を確認');
      expect(find.textContaining('今日の課題'), findsOneWidget);
      expect(requests, isEmpty);
      await tap('共有する');
      expect(find.text('https://agenda.example.org/mcp'), findsOneWidget);
      await tap('その他');
      await tap('REST API・その他の認証方法');
      expect(
        find.text('https://agenda.example.org/mcp/agenda'),
        findsOneWidget,
      );
      expect(
        find.text('https://agenda.example.org/openapi.json'),
        findsOneWidget,
      );
      expect(storage.values.values.single, isNot(contains('課題1')));
      expect(
        storage.values.values.single,
        isNot(contains('0123456789abcdef1234')),
      );
      await tap('戻る');
      await tap('ペアリングコードを発行');
      await tap('戻る');
      await tap('接続を解除');
      expect(requests, ['PUT', 'POST', 'POST']);
      await tap('削除して解除');
      expect(requests.last, 'DELETE');
      expect(find.text('接続を解除しました。'), findsOneWidget);
      await tap('閉じる');
    },
  );
}
