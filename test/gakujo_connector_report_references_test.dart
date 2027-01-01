import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/gakujo_assignment.dart';
import 'package:morebettergakujo_flutter/src/gakujo_connector.dart';
import 'package:morebettergakujo_flutter/src/gakujo_web_app.dart';
import 'package:morebettergakujo_flutter/src/generated/report_instructions.g.dart';
import 'package:morebettergakujo_flutter/src/widgets/gakujo_connector_dialog.dart';
import 'package:webview_flutter_windows/webview_flutter_windows.dart'
    as windows;

import 'support/desktop_settings_fixture.dart';
import 'support/real_io_wait.dart';

const _period = '2099/04/01 09:00 ～ 2099/04/30 16:00';

Map<String, String> _report(int index) => {
  'kind': 'レポート',
  'code': 'A123',
  'title': '演習$index',
  'course': '演習',
  'status': '提出済',
  'period': _period,
};

class _Reports {
  late List<Map<String, String>> rows;
  final requests = <Map<String, dynamic>>[];
  final cancelled = <String>[];
  final inline = <Map<String, Object>>[];
  String? slow;
  String? stop;
  late GakujoConnectorDialog dialog;

  void load(int count, {String? slow, String? stop}) {
    rows = List.generate(count, _report);
    inline.clear();
    this.slow = slow;
    this.stop = stop;
  }

  Future<void> open(WidgetTester tester) async {
    final app = DesktopSettingsFixture(tester);
    app.data['more_better_gakujo_active_login_account'] = 'fixture';
    await app.start();
    var ready = false;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('io.jns.webview.win/85'),
      (call) async {
        if (call.method != 'executeScript') return null;
        final script = call.arguments as String;
        if (script == gakujoPortalAuthStateProbeScript) {
          return jsonEncode({'hasAuthenticatedMarker': true});
        }
        if (script.contains('__MBG_REPORT_WATCH_DISPOSE')) ready = true;
        if (script == gakujoReportInstructionsJs) return jsonEncode('null');
        if (script == gakujoConnectorReportListScript) {
          return jsonEncode(
            jsonEncode({
              'status': 'ok',
              'total': rows.length,
              'rows': rows,
              'references': List.generate(rows.length, (i) => i),
              'details': inline,
            }),
          );
        }
        if (script.startsWith('window.__mbgConnectorRead?.cancel(')) {
          cancelled.add(script);
        } else if (script.startsWith('window.__mbgConnectorRead?.take(')) {
          final title = requests.last['title'];
          if (title == slow) {
            await Future<void>.delayed(const Duration(minutes: 1));
          } else {
            // With the bridge's 150 ms poll interval each read takes two seconds.
            await Future<void>.delayed(const Duration(milliseconds: 1850));
          }
          if (title == stop) return jsonEncode(jsonEncode({'stop': true}));
          return jsonEncode(
            jsonEncode({
              'kind': 'レポート',
              'code': 'A123',
              'title': title,
              'content': '本文 $title',
            }),
          );
        } else if (script.contains('__mbgConnectorRead')) {
          final config = script.substring(
            script.lastIndexOf('})(') + 3,
            script.lastIndexOf(')'),
          );
          requests.add(jsonDecode(config) as Map<String, dynamic>);
          return jsonEncode('pending');
        }
        return jsonEncode('');
      },
    );
    await app.finishPageLoad();
    expect(await waitForRealIo(tester, () => ready), isTrue);
    await app.openSettings();
    if (find.text('コネクタ').evaluate().isEmpty) {
      await app.tap(find.text('アカウントと連携').first);
    }
    await app.tap(find.widgetWithText(ListTile, 'コネクタ'));
    dialog = tester.widget(find.byType(GakujoConnectorDialog));
  }

  Future<GakujoAgenda> capture({bool past = false}) {
    requests.clear();
    cancelled.clear();
    return dialog.capture(false, true, {
      AgendaExtra.reportContent,
      if (past) AgendaExtra.pastAssignments,
    });
  }
}

Future<void> _checkBulk(WidgetTester tester, _Reports page) async {
  page.load(24);
  final capture = page.capture();
  await tester.pump();
  for (var i = 0; i < page.rows.length; i++) {
    expect(page.requests.length, i + 1);
    expect(page.cancelled.length, i);
    final request = page.requests.last;
    expect(request['title'], page.rows[i]['title']);
    expect(request['code'], 'A123');
    expect(request['period'], _period);
    await tester.pump(const Duration(seconds: 2));
    expect(
      page.cancelled[i],
      contains('cancel(${jsonEncode(request['attempt'])})'),
    );
  }
  final agenda = await capture;
  expect(page.cancelled.length, 24);
  expect(agenda.contentCount, 24);
  for (final row in agenda.assignments!) {
    expect(row['content'], '本文 ${row['title']}');
  }
  expect(agenda.isCurrent, isTrue);
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    'io.jns.webview.win/85/events',
    const StandardMethodCodec().encodeSuccessEnvelope({
      'type': 'loadingStateChanged',
      'value': windows.LoadingState.loading.index,
    }),
    null,
  );
  await tester.pump();
  expect(agenda.isCurrent, isFalse, reason: 'Same-URL reload after capture');
}

Future<void> _checkFilters(WidgetTester tester, _Reports page) async {
  const old = '2001/04/01 09:00 ～ 2001/04/30 16:00';
  page.load(7, stop: '演習5');
  page.rows[1]['period'] = old;
  page.rows[2]['kind'] = '小テスト';
  page.rows.add({..._report(0), 'period': old});
  page.inline.add({'index': 3, 'content': '一覧の本文'});
  for (final past in [false, true]) {
    final capture = page.capture(past: past);
    await tester.pump();
    await tester.pump(const Duration(seconds: 10));
    final agenda = await capture;
    expect(page.requests.map((r) => r['title']), [
      if (past) '演習1',
      '演習4',
      '演習5',
    ]);
    expect(agenda.contentCount, past ? 3 : 2);
  }
}

Future<void> _checkLateResponse(WidgetTester tester, _Reports page) async {
  page.load(2, slow: '演習0');
  final capture = page.capture();
  await tester.pump();
  await tester.pump(const Duration(seconds: 5));
  expect(page.requests, hasLength(1));
  await tester.pump(const Duration(milliseconds: 150));
  expect(page.cancelled, hasLength(1));
  expect(page.requests, hasLength(2));
  await tester.pump(const Duration(minutes: 2));
  final agenda = await capture;
  expect(page.requests.map((r) => r['title']), ['演習0', '演習1']);
  expect(page.cancelled, hasLength(2));
  expect(agenda.contentCount, 1);
  expect(agenda.assignments!.map((row) => row['content']), contains('本文 演習1'));
}

Future<void> _checkInterruption(
  WidgetTester tester,
  _Reports page, {
  required String type,
  required Object value,
  required String reason,
}) async {
  page.load(3, slow: '演習1');
  final capture = expectLater(
    page.capture(),
    throwsA(
      isA<ConnectorException>().having(
        (e) => e.message,
        'reason',
        contains(reason),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(seconds: 3));
  expect(page.requests, hasLength(2));
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    'io.jns.webview.win/85/events',
    const StandardMethodCodec().encodeSuccessEnvelope({
      'type': type,
      'value': value,
    }),
    null,
  );
  await tester.pump(const Duration(minutes: 2));
  await capture;
  expect(page.requests, hasLength(2));
  expect(page.cancelled, hasLength(2));
}

void main() {
  testWidgets(
    'connector reads all report references sequentially and stops on context changes',
    (tester) async {
      // Keep the app's shared futures on one widget-test clock.
      final page = _Reports();
      await page.open(tester);
      await _checkBulk(tester, page);
      await _checkFilters(tester, page);
      await _checkLateResponse(tester, page);
      await _checkInterruption(
        tester,
        page,
        type: 'urlChanged',
        value: gakujoHomePortalUrl,
        reason: '画面が変わり',
      );
      await _checkInterruption(
        tester,
        page,
        type: 'loadingStateChanged',
        value: windows.LoadingState.loading.index,
        reason: '画面が変わり',
      );
      await _checkInterruption(
        tester,
        page,
        type: 'navigationStarting',
        value: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/login.do',
        reason: 'ログイン状態',
      );
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
    skip: !Platform.isWindows,
  );
}
