import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/gakujo_activity_store.dart';
import 'package:morebettergakujo_flutter/src/gakujo_app_settings.dart';
import 'package:morebettergakujo_flutter/src/gakujo_assignment.dart';
import 'package:morebettergakujo_flutter/src/gakujo_local_prefs_store.dart';
import 'package:morebettergakujo_flutter/src/gakujo_message_list_script.dart';
import 'package:morebettergakujo_flutter/src/gakujo_message_star_script.dart';
import 'package:morebettergakujo_flutter/src/gakujo_web_app.dart';
import 'package:morebettergakujo_flutter/src/generated/history_marker.g.dart';
import 'package:morebettergakujo_flutter/src/generated/report_instructions.g.dart';
import 'package:morebettergakujo_flutter/src/secure_storage_transaction.dart';
import 'package:webview_flutter_windows/webview_flutter_windows.dart'
    as windows;

import 'support/real_io_wait.dart';

const _portal = 'https://gakujo.iess.niigata-u.ac.jp/campusweb/';
const _home = '${_portal}campusportal.do?page=main&tabId=home';
const _detail =
    '${_portal}campussquare.do?_flowExecutionKey=public'
    '&_eventId=confirm&keijitype=1&genrecd=40&seqNo=2';
const _favorite = '${_portal}campusportal.do?page=main&tabId=sch';
const _report = '${_portal}campusportal.do?page=main&tabId=en';
const _listKeys = {
  'starred': 'more_better_gakujo_starred_messages',
  'favorites': 'more_better_gakujo_favorites',
  'cachedReports': 'more_better_gakujo_cached_report_lists',
};
final _back = find.byTooltip(RegExp(r'^前のページ(?: \(|$)'));
final _forward = find.byTooltip(RegExp(r'^次のページ(?: \(|$)'));
final _return = find.byTooltip('ページに戻る');
final _homeButton = find.byTooltip(RegExp(r'^学情のHOMEへ(?: \(|$)'));
final _stars = find.byTooltip('スター付き連絡通知');

class _Prefs extends Fake implements GakujoLocalPrefsStore {
  @override
  Future<GakujoLocalPrefs?> load() async => null;
  @override
  Future<void> saveAppSettings(GakujoAppSettings settings) async {}
}

class _HeldRead {
  _HeldRead(this.key);
  final String key;
  final started = Completer<void>();
  final released = Completer<void>();
}

// The widget host uses the secure-storage method channel. Serialize all six
// operations as Windows does, including the entire wait inside a held read.
class _Storage {
  final data = {
    'more_better_gakujo_setup_completed': 'true',
    'more_better_gakujo_disabled_feature_flags': 'update_notice',
  };
  final queue = StorageOperationQueue();
  final holds = <_HeldRead>[];

  _HeldRead hold(String kind) {
    final read = _HeldRead(_listKeys[kind]!);
    holds.add(read);
    return read;
  }

  Future<Object?> handle(MethodCall call) => queue.run(() async {
    final key = call.arguments['key'] as String?;
    switch (call.method) {
      case 'read':
        for (final hold in holds) {
          if (hold.key == key && !hold.started.isCompleted) {
            hold.started.complete();
            await hold.released.future;
            break;
          }
        }
        return data[key];
      case 'write':
        data[key!] = call.arguments['value'] as String;
      case 'containsKey':
        return data.containsKey(key);
      case 'delete':
        data.remove(key);
      case 'deleteAll':
        data.clear();
      case 'readAll':
        return Map.of(data);
      default:
        throw UnsupportedError(call.method);
    }
    return null;
  });
}

class _Page {
  _Page(this.tester);
  final WidgetTester tester;
  final storage = _Storage();
  final loads = <String>[];
  final history = <String>[];
  final markerByUrl = <String, String>{};
  final reads = <String>[];
  final probes = <String>[];
  final deliveredNotifications = <MethodCall>[];
  List<Map<String, String>>? messageItems;
  bool messageListComplete = false;
  List<Map<String, String>>? assignmentRows;
  int reportReads = 0;
  int referenceRequests = 0;
  int unreadHeadingRequests = 0;
  int noticeRequests = 0;
  int attachmentRequests = 0;
  final attachmentChunks = <Map<String, Object>>[];
  bool simulateSubmissionResponse = false;
  int balanceReads = 0;
  int? reportRevision;
  bool readingHeading = false;
  int assignmentFetches = 0;
  int messageFetches = 0;
  var reloads = 0;
  var disposed = false;
  var document = '';
  late MockStreamHandlerEventSink events;

  Future<void> mount() async {
    const plugin = MethodChannel('io.jns.webview.win');
    const view = MethodChannel('io.jns.webview.win/73');
    const stream = EventChannel('io.jns.webview.win/73/events');
    const notifications = MethodChannel(
      'net.yoshida.morebettergakujo/notifications',
    );
    const downloads = MethodChannel('net.yoshida.morebettergakujo/downloads');
    final messenger = tester.binding.defaultBinaryMessenger;
    const secureStorage = MethodChannel(
      'plugins.it_nomads.com/flutter_secure_storage',
    );
    const launcher = MethodChannel('plugins.flutter.io/url_launcher');
    messenger.setMockMethodCallHandler(secureStorage, storage.handle);
    messenger.setMockMethodCallHandler(plugin, (call) async {
      if (call.method == 'initialize') return {'textureId': 73};
      if (call.method == 'dispose') disposed = true;
      return null;
    });
    messenger.setMockMethodCallHandler(view, handle);
    messenger.setMockStreamHandler(
      stream,
      MockStreamHandler.inline(
        onListen: (_, sink) {
          events = sink;
        },
      ),
    );
    for (final channel in [
      notifications,
      downloads,
      SystemChannels.platform,
      launcher,
    ]) {
      messenger.setMockMethodCallHandler(channel, (_) async => null);
    }
    if (messageItems != null) {
      messenger.setMockMethodCallHandler(notifications, (call) async {
        if (call.method == 'requestPermission' ||
            call.method == 'checkPermission') {
          return true;
        }
        if (call.method == 'notifyDeadline') {
          deliveredNotifications.add(call);
          return true;
        }
        return null;
      });
    }
    addTearDown(() async {
      for (final channel in [
        plugin,
        view,
        notifications,
        downloads,
        secureStorage,
        SystemChannels.platform,
        launcher,
      ]) {
        messenger.setMockMethodCallHandler(channel, null);
      }
      messenger.setMockStreamHandler(stream, null);
      await tester.binding.setSurfaceSize(null);
    });
    final store = GakujoActivityStore();
    final date = DateTime.now();
    await store.replaceStarredMessages([
      GakujoStarredMessage(
        keijitype: '1',
        genrecd: '40',
        seqNo: '2',
        title: 'Beta',
        starredAt: date,
      ),
    ]);
    await store.replaceFavorites([
      GakujoFavoritePage(
        title: 'Fixture timetable',
        url: _favorite,
        addedAt: date,
      ),
    ]);
    await store.replaceReportLists([
      GakujoCachedReportList(
        title: 'Fixture reports',
        url: _report,
        capturedAt: date,
        items: const ['Example assignment'],
      ),
    ]);
    await tester.binding.setSurfaceSize(const Size(1400, 1800));
    await tester.pumpWidget(
      MaterialApp(
        home: GakujoWebApp(
          localPrefsStore: _Prefs(),
          gakujoReachable: () async => false,
        ),
      ),
    );
    await waitFor('startup load', () => loads.isNotEmpty);
    await finish(loads.single);
  }

  Future<Object?> handle(MethodCall call) async {
    switch (call.method) {
      case 'loadUrl':
        loads.add(call.arguments as String);
      case 'goBack':
      case 'goForward':
        history.add(call.method);
      case 'reload':
        reloads++;
      case 'addScriptToExecuteOnDocumentCreated':
        return 'script';
      case 'executeScript':
        final script = call.arguments as String;
        if (script.contains('__mbgConnectorBalances')) {
          balanceReads++;
          return jsonEncode(jsonEncode({
            'complete': true,
            'rows': [
              {'category':'外国語（昼間）','earned':'1.5','name':'PRIVATE'},
              {'category':'英語（夜間）','earned':'0','grade':'PRIVATE'},
            ],
          }));
        }
        if (script.contains('window.__mbgConnectorRegistrations') ||
            (script.contains('__mbgConnectorRegistrations') && script.contains('RSW0001000-flow'))) {
          return jsonEncode(jsonEncode({
            'complete': true,
            'rows': [
              {'courseCode':'123A4567','title':'履修した講義','status':'許可','credits':'2','year':'2026'},
              {'courseCode':'260H2056','title':'ロシア言語文化概説A','status':'許可','year':'2026'},
            ],
            if (script.contains('"schedule":true')) 'semesters': [
              [{'semester':1, 'meetings':[{'day':1, 'period':2}]}],
              [{'semester':2, 'meetings':[{'day':2, 'period':3}]}],
            ],
          }));
        }
        if (script.contains('"attachment":"111-0"') && script.contains('__mbgConnectorRead')) {
          attachmentRequests++;
          final bytes = utf8.encode('前半と後半');
          attachmentChunks.addAll([
            {'chunk': base64Encode(bytes.sublist(0, 4))},
            {'chunk': base64Encode(bytes.sublist(4))},
            {'complete': true},
          ]);
          return jsonEncode('pending');
        }
        if (script.startsWith('window.__mbgConnectorRead?.take(') && attachmentChunks.isNotEmpty) {
          return jsonEncode(jsonEncode(attachmentChunks.removeAt(0)));
        }
        if (script.contains('"notice":{') && script.contains('__mbgConnectorRead')) {
          noticeRequests++;
          expect(script, contains('"messageContent":true'));
          expect(script, contains('"id":"1/2/3"'));
          expect(script, isNot(contains('"openUnread":true')));
          return jsonEncode(jsonEncode({
            'content':'授業連絡の本文', 'attachmentCount':2, 'courseCode':'123A4567',
            if (script.contains('"listAttachments":true'))
              'files': [{'name': '資料.txt', 'format': 'txt', 'handle': '111-0'}],
            'sender':'PRIVATE', 'url':'PRIVATE',
          }));
        }
        if (script.contains('"unreadMessages":true') && script.contains('__mbgConnectorRead')) {
          unreadHeadingRequests++;
          expect(script, isNot(contains('"openUnread":true')));
          expect(script, isNot(contains('"messageContent":true')));
          return jsonEncode(jsonEncode({
            'status': 'ok', 'complete': messageListComplete, 'items': messageItems,
          }));
        }
        if (script.contains('"readMessages":true') && script.contains('__mbgConnectorRead')) {
          return jsonEncode(jsonEncode({
            'status': 'ok', 'complete': false,
            'items': [
              {'title':'確認済みの連絡','genre':'お知らせ','postedAt':'2099/10/01',
                'url':'PRIVATE','id':'1/2/3','source':'displayJugyo'},
            ],
          }));
        }
        if (script.contains('__MBG_REPORT_WATCH_DISPOSE')) {
          final match = RegExp(r'"revision":(\d+)').firstMatch(script);
          reportRevision = int.tryParse(match?.group(1) ?? '');
        }
        if (script == gakujoReportInstructionsJs) {
          reportReads++;
          if (simulateSubmissionResponse) return jsonEncode('null');
          if (readingHeading) {
            return jsonEncode(jsonEncode({
              'kind': 'レポート', 'source': 'heading', 'code': '123A4567',
              'title': '閲覧した課題', 'content': '前の画面の見出し',
            }));
          }
          return jsonEncode(jsonEncode({
            ...assignmentRows!.first,
            'content': '実験結果を表にまとめる',
            'answer': 'PRIVATE',
          }));
        }
        if (simulateSubmissionResponse && script.contains('__mbgConnectorRead') &&
            script.contains('"code":')) {
          expect(script, contains(jsonEncode(assignmentRows!.first['period'])));
          referenceRequests++;
          return jsonEncode(jsonEncode({'stop': true}));
        }
        if (assignmentRows != null && (script == gakujoAssignmentListFetchScript ||
            script == gakujoConnectorReportListScript)) {
          assignmentFetches++;
          return jsonEncode(jsonEncode({
            'status': 'ok',
            'rows': assignmentRows,
            'total': assignmentRows!.length,
            if (simulateSubmissionResponse) 'references': [0, 2],
            if (script == gakujoConnectorReportListScript)
              'details': [{'index': 1, 'content': '一覧で示された課題文'}],
          }));
        }
        if (messageItems != null && script == gakujoAssignmentListFetchScript) {
          assignmentFetches++;
          if (assignmentFetches > 1) {
            throw PlatformException(code: 'fixture-assignment-fetch');
          }
          return jsonEncode(jsonEncode({'status': 'missing'}));
        }
        if (messageItems != null &&
            (script == gakujoKeywordMessageListFetchScript ||
                script == gakujoMessageListFetchScript)) {
          messageFetches++;
          return jsonEncode(
            jsonEncode(
              messageItems!.isEmpty
                  ? {'status': 'error'}
                  : {
                      'status': 'ok',
                      'items': messageItems,
                      'complete': messageListComplete,
                    },
            ),
          );
        }
        if (script ==
            GakujoMessageStarScript.buildOpen(
              keijitype: '1',
              genrecd: '40',
              seqNo: '2',
            )) {
          return jsonEncode(jsonEncode({'status': 'ok', 'url': _detail}));
        }
        for (final kind in _listKeys.keys) {
          if (script ==
              gakujoHistoryMarkerJs({'action': 'stamp-dialog', 'kind': kind})) {
            markerByUrl[document] = kind;
            return jsonEncode('ok');
          }
        }
        if (script == gakujoHistoryMarkerJs({'action': 'read'})) {
          reads.add(document);
          return jsonEncode(
            jsonEncode({
              'dialog': markerByUrl[document],
              'preview': null,
              'active': 'none',
              'activeToken': null,
            }),
          );
        }
        if (script == gakujoPortalAuthStateProbeScript) {
          probes.add(document);
          return jsonEncode({'hasAuthenticatedMarker': true});
        }
        return jsonEncode('');
    }
    return null;
  }

  Future<void> waitFor(String what, bool Function() condition) async {
    // Page-finish asset reads also need real event-loop turns.
    final done = await waitForRealIo(
      tester,
      condition,
      fakeStep: const Duration(milliseconds: 10),
    );
    if (!done) fail('Timed out waiting for $what');
  }

  Future<void> finish(String url, {bool storageHeld = false}) async {
    Future<void> emit(String type, Object value) async {
      events.success({'type': type, 'value': value});
      await tester.idle();
    }

    final initialProbes = probes.length;
    final initialReads = reads.length;
    document = url;
    await emit('navigationStarting', url);
    await emit('urlChanged', url);
    await emit('historyChanged', {'canGoBack': true, 'canGoForward': true});
    await emit('loadingStateChanged', windows.LoadingState.loading.index);
    await emit(
      'loadingStateChanged',
      windows.LoadingState.navigationCompleted.index,
    );
    await waitFor(
      'accepted completion of $url',
      () => probes.skip(initialProbes).contains(url),
    );
    if (!storageHeld) {
      await waitFor(
        'page-finish marker read for $url',
        () => reads.skip(initialReads).contains(url),
      );
    }
    await tester.pumpAndSettle();
  }

  Future<void> tap(Finder target) async {
    expect(target, findsOneWidget);
    await tester.ensureVisible(target);
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> showReport(int revision) async {
    readingHeading = true;
    events.success({
      'type':'webMessageReceived',
      'value':jsonEncode({
        'channel':'GakujoMessageStars',
        'message':jsonEncode({'type':'reportVisible', 'revision': revision}),
      }),
    });
    await tester.pumpAndSettle();
    readingHeading = false;
  }

  Future<void> select(String kind) async {
    final before = loads.length;
    if (kind == 'starred') {
      await tap(_stars);
      expect(_return, findsNothing);
      await tap(find.text('Beta'));
    } else {
      await tap(find.byTooltip(RegExp(r'^設定(?: \(|$)')));
      await tap(find.text(kind == 'favorites' ? 'ツールバーと画面' : '課題と連絡'));
      final favorite = kind == 'favorites';
      await tap(
        find.widgetWithText(ListTile, favorite ? 'お気に入り' : '保存済み課題一覧'),
      );
      expect(_return, findsNothing);
      await tap(find.text(favorite ? 'Fixture timetable' : 'Fixture reports'));
      if (!favorite) await tap(find.text('開く'));
      await tap(find.byTooltip('閉じる'));
    }
    final url = {
      'starred': _detail,
      'favorites': _favorite,
      'cachedReports': _report,
    }[kind]!;
    expect(loads.skip(before), [url]);
    await finish(url);
    expect(markerByUrl[url], kind);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
  }

  Future<_HeldRead> startReturn(String kind) async {
    final read = storage.hold(kind);
    await tap(_back);
    await waitFor('queued $kind read', () => read.started.isCompleted);
    expect(
      find.byWidgetPredicate((widget) => widget is AlertDialog),
      findsNothing,
    );
    return read;
  }

  Future<void> homeWhileReading() async {
    final before = loads.length;
    await tap(_homeButton);
    expect(loads.skip(before), [_home]);
    await finish(_home, storageHeld: true);
  }
}

class _DeletionClient extends Fake implements HttpClient {
  bool offline = false;
  final stopped = <String>[];

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    if (offline || method != 'DELETE' || url.path != '/share') {
      throw const SocketException('offline');
    }
    return _DeletionRequest(() => stopped.add(url.host));
  }

  @override
  void close({bool force = false}) {}
}

class _Headers extends Fake implements HttpHeaders {
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {}
}

class _DeletionRequest extends Fake implements HttpClientRequest {
  _DeletionRequest(this.sent);
  final VoidCallback sent;
  @override
  HttpHeaders get headers => _Headers();
  @override
  set followRedirects(bool value) {}
  @override
  set contentLength(int value) {}
  @override
  Future<HttpClientResponse> close() async {
    sent();
    return _Deleted();
  }
}

class _Deleted extends Fake implements HttpClientResponse {
  @override
  int get statusCode => 204;
  @override
  HttpHeaders get headers => _Headers();
  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => const Stream<List<int>>.empty().listen(onData, onDone: onDone);
}

Future<void> _verifyDeviceDisconnect(WidgetTester tester) async {
  final app = _Page(tester);
  final client = _DeletionClient();
  const key = 'more_better_gakujo_connector';
  Map<String, String> record(String id) => {
    'origin': 'https://$id.example.org',
    'key': id * 43,
    'lastShared': '2026-12-29T00:00:00+09:00',
  };
  app.storage.data['more_better_gakujo_active_login_account'] = 'student-a';
  app.storage.data[key] = jsonEncode({'student-a': record('a')});
  final tile = find.widgetWithText(ListTile, 'コネクタ');
  try {
    await HttpOverrides.runZoned(() async {
      await app.mount();
      await app.finish(_home);
      await app.tap(find.byTooltip(RegExp(r'^設定(?: \(|$)')));
      if (find.text('コネクタ').evaluate().isEmpty) {
        await app.tap(find.text('アカウントと連携').first);
      }
      await app.tap(tile);
      client.offline = true;
      await app.tap(find.text('接続を解除'));
      await app.tap(find.text('削除して解除'));
      await app.tap(find.text('端末の設定だけを削除'));
      expect(find.textContaining('最長30日間'), findsOneWidget);
      await app.tap(find.text('端末からのみ削除'));
      expect(app.storage.data[key], '{}');
      client.offline = false;
      for (final count in [0, 1, 2]) {
        if (count != 0) {
          app.storage.data[key] = jsonEncode({
            if (count == 2) 'student-a': record('a'),
            'student-b': record('b'),
          });
          await app.tap(tile);
        }
        client.stopped.clear();
        expect(find.textContaining('student-b'), findsNothing);
        expect(find.textContaining('b.example.org'), findsNothing);
        await app.tap(find.text('この端末の共有を停止（記録 $count件）'));
        await app.tap(find.text('記録のある共有を停止'));
        expect(find.textContaining('最長30日間'), findsOneWidget);
        expect(find.textContaining('停止しました'), count == 0 ? findsNothing : findsOneWidget);
        expect(client.stopped, [
          if (count == 2) 'a.example.org',
          if (count >= 1) 'b.example.org',
        ]);
        expect(app.storage.data[key], '{}');
        await app.tap(find.text('閉じる').hitTestable());
      }
      await app.tap(tile);
      expect(find.text('内容を確認'), findsOneWidget);
      expect(find.text('接続を解除'), findsNothing);
    }, createHttpClient: (_) => client);
  } finally {
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  }
}

Future<void> _verifySignedOutDisconnect(WidgetTester tester) async {
  final app = _Page(tester);
  try {
    await app.mount();
    await app.finish(_home);
    await app.tap(find.byTooltip(RegExp(r'^設定(?: \(|$)')));
    if (find.text('コネクタ').evaluate().isEmpty) {
      await app.tap(find.text('アカウントと連携').first);
    }
    await app.tap(find.widgetWithText(ListTile, 'コネクタ'));
    expect(find.text('内容を確認'), findsNothing);
    await app.tap(find.text('この端末の共有を停止'));
    expect(find.textContaining('アカウントを問わず'), findsOneWidget);
    expect(find.text('ペアリングコードを発行'), findsNothing);
    await app.tap(find.text('記録のある共有を停止'));
    expect(find.textContaining('停止できる共有の記録はありません'), findsOneWidget);
    expect(find.textContaining('最長30日間'), findsOneWidget);
    expect(find.textContaining('停止しました'), findsNothing);
  } finally {
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  }
}

Future<void> _verifyConnectorPreview(WidgetTester tester) async {
  final app = _Page(tester);
  app.storage.data['more_better_gakujo_active_login_account'] = 'fixture-student';
  app.assignmentRows = [
    {
      'kind': 'レポート',
      'title': '演習の提出',
      'course': '情報科学',
      'code': 'A123',
      'status': '未提出',
      'period': '2099/10/01 09:30 ～ 2099/10/30 09:30',
    },
  ];
  try {
    await app.mount();
    await app.finish(_home);
    final revision = app.reportRevision!;
    await app.showReport(revision);
    expect(app.reportReads, 1);
    await app.finish(_report);
    await app.showReport(revision);
    expect(app.reportReads, 1, reason: 'a signal from an old page must be ignored');
    await app.tap(find.byTooltip(RegExp(r'^設定(?: \(|$)')));
    if (find.text('コネクタ').evaluate().isEmpty) {
      await app.tap(find.text('アカウントと連携').first);
    }
    await app.tap(find.widgetWithText(ListTile, 'コネクタ'));
    await app.tap(find.text('授業予定'));
    app.assignmentRows!.add({'title': '読めない課題'});
    await app.tap(find.text('内容を確認'));
    expect(find.textContaining('課題の一覧をすべて取得できません'), findsOneWidget);
    expect(find.text('共有する'), findsNothing);
    app.assignmentRows!.removeLast();
    await app.tap(find.text('内容を確認'));
    expect(find.textContaining('情報科学 レポート 演習の提出 未提出'), findsOneWidget);
    expect(find.textContaining('fixture-student'), findsNothing);
    expect(app.reportReads, 1, reason: 'no extra detail read without opt-in');
    expect(app.balanceReads, 0);
    expect(find.textContaining('前の画面の見出し'), findsNothing);
    expect(find.textContaining('A123'), findsNothing);
    await app.tap(find.text('戻る'));
    await app.tap(find.text('課題本文'));
    app.assignmentRows!.add({...app.assignmentRows!.first, 'title': '演習の続き'});
    app.assignmentRows!.add({...app.assignmentRows!.first, 'title':'閲覧した課題', 'code':'123A4567'});
    await app.tap(find.text('課題の開講番号・開始日時'));
    await app.tap(find.text('未読連絡の見出し'));
    await app.tap(find.text('既読連絡の見出し'));
    await app.tap(find.text('履修登録状況'));
    await app.tap(find.text('履修の学期・曜日・時限'));
    await app.tap(find.text('シラバスの要点'));
    await app.tap(find.text('公式シラバスのURL'));
    await app.tap(find.text('区分別の修得単位数'));
    app.messageItems = [
      {'title':'学内のお知らせ', 'postedAt':'2099/10/02', 'url':'PRIVATE', 'text':'2099/10/03 PRIVATE'},
    ];
    await tester.tap(find.text('内容を確認'));
    await tester.pump();
    await app.waitFor('bundled syllabus preview', () => find.text('戻る').evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    expect(app.reportReads, 2);
    expect(app.unreadHeadingRequests, 1);
    expect(find.textContaining('実験結果を表にまとめる'), findsOneWidget);
    expect(find.textContaining('一覧で示された課題文'), findsOneWidget);
    expect(find.textContaining('前の画面の見出し'), findsOneWidget);
    expect(find.textContaining('2099-10-01 お知らせ 確認済みの連絡'), findsOneWidget);
    expect(find.textContaining('既読連絡 1件（一覧の一部のみ）'), findsOneWidget);
    expect(find.textContaining('2026年度 123A4567 履修した講義 許可 2単位'), findsOneWidget);
    expect(find.textContaining('第1学期　月曜2限'), findsOneWidget);
    expect(find.textContaining('第2学期　火曜3限'), findsOneWidget);
    expect(find.textContaining('チェックテスト 30%'), findsOneWidget);
    expect(find.textContaining('バルト三国'), findsOneWidget);
    expect(find.textContaining('01_260H2056_ja_JP.html'), findsOneWidget);
    expect(find.textContaining('公式シラバス　未収録'), findsOneWidget);
    expect(app.balanceReads, 1);
    expect(find.textContaining('外国語（昼間）　1.5単位'), findsOneWidget);
    expect(find.textContaining('英語（夜間）　0単位'), findsOneWidget);
    expect(app.storage.data.toString(), isNot(contains('外国語（昼間）')));
    expect(app.storage.data.toString(), isNot(contains('260H2056')));
    expect(app.storage.data.toString(), isNot(contains('前の画面の見出し')));
    expect(find.textContaining('本文あり3件、未取得0件'), findsOneWidget);
    expect(find.textContaining('開講番号 A123'), findsOneWidget);
    expect(find.textContaining('2099-10-02 学内のお知らせ'), findsOneWidget);
    expect(find.textContaining('PRIVATE'), findsNothing);
    expect(app.storage.data.toString(), isNot(contains('実験結果を表にまとめる')));
    expect(app.storage.data.containsKey('more_better_gakujo_connector'), isFalse);
    await app.tap(find.text('戻る'));
    await app.tap(find.text('シラバスの要点'));
    await app.tap(find.text('公式シラバスのURL'));
    await app.tap(find.text('区分別の修得単位数'));
    app.simulateSubmissionResponse = true;
    await app.tap(find.text('内容を確認'));
    expect(app.balanceReads, 1);
    expect(find.textContaining('外国語（昼間）'), findsNothing);
    expect(find.textContaining('チェックテスト 30%'), findsNothing);
    expect(app.referenceRequests, 1, reason: 'an input page must stop the next reference');
    expect(app.unreadHeadingRequests, 2);
    expect(find.textContaining('本文あり2件、未取得1件'), findsOneWidget);
    expect(find.textContaining('PRIVATE'), findsNothing);
    expect(app.noticeRequests, 0);
    await app.tap(find.text('戻る'));
    await app.tap(find.text('課題'));
    await app.tap(find.text('未読連絡の見出し'));
    await app.tap(find.text('連絡本文と添付件数'));
    await app.tap(find.text('連絡のジャンル・科目・掲示期間'));
    await app.tap(find.text('内容を確認'));
    expect(app.unreadHeadingRequests, 2, reason: 'unread headings are now off');
    expect(app.noticeRequests, 0);
    await app.tap(find.text('既読の本文をまとめて取得'));
    expect(app.noticeRequests, 1);
    expect(find.textContaining('授業連絡の本文'), findsOneWidget);
    expect(find.textContaining('添付 2件'), findsOneWidget);
    expect(find.textContaining('PRIVATE'), findsNothing);
    expect(app.storage.data.toString(), isNot(contains('授業連絡の本文')));
    expect(app.attachmentRequests, 0);
    await app.tap(find.text('戻る'));
    await app.tap(find.text('添付ファイル・授業資料のテキスト'));
    await app.tap(find.text('内容を確認'));
    await app.tap(find.text('既読の本文をまとめて取得'));
    await app.tap(find.text('確認済みの連絡'));
    expect(app.attachmentRequests, 0);
    final load = find.text('学情から読み込む　資料.txt');
    await tester.ensureVisible(load);
    await tester.tap(load);
    await tester.pump();
    await app.waitFor('attachment review', () => find.text('確認して追加').evaluate().isNotEmpty);
    expect(app.attachmentRequests, 1);
    expect(app.attachmentChunks, isEmpty);
    expect(find.text('前半と後半'), findsOneWidget);
    await app.tap(find.text('確認して追加'));
    expect(find.textContaining('前半と後半'), findsOneWidget);
    expect(app.storage.data.toString(), isNot(matches('前半と後半|資料.txt|111-0')));
    await app.tap(find.text('確認済みの連絡'));
    await app.tap(find.byTooltip('この資料を外す'));
    expect(find.textContaining('前半と後半'), findsNothing);
    expect(find.textContaining('授業連絡の本文'), findsWidgets);
  } finally {
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  }
}

Future<void> _verifyPartialAssignments(WidgetTester tester) async {
  const key = 'more_better_gakujo_assignments';
  const whole = 'more_better_gakujo_whole_assignment_list';
  const row = {
    'kind': 'レポート',
    'title': '先週の課題',
    'course': '授業',
    'status': '未提出',
    'period': '2099/10/30 09:30',
  };
  final app = _Page(tester);
  app.storage.data[key] = jsonEncode([
    GakujoAssignment.fromReportRow(row, capturedAt: DateTime.now())!,
  ]);
  app.assignmentRows = [
    {...row, 'period': '2099/10/30 09:'},
    {...row, 'title': '今週の課題'},
  ];
  try {
    await app.mount();
    await app.waitFor('partial assignment merge', () =>
        app.storage.data[whole] != null && app.storage.data[key]!.contains('今週の課題'));
    expect(app.storage.data[key], contains('先週の課題'));
    expect(app.storage.data[whole], 'false');
    final attempts = app.assignmentFetches;
    app.assignmentRows = [];
    await app.finish(_home);
    await app.waitFor('complete refresh after a partial read', () =>
        app.assignmentFetches > attempts && app.storage.data[whole] == 'true');
    expect(jsonDecode(app.storage.data[key]!), isEmpty);
  } finally {
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  }
}

Future<void> _verifyBackgroundMessageScan(WidgetTester tester) async {
  final app = _Page(tester)..messageItems = [];
  final now = DateTime.now();
  app.storage.data['more_better_gakujo_message_exclude_keywords'] =
      jsonEncode(['教材担当']);
  app.storage.data['more_better_gakujo_message_notification'] = jsonEncode(
    GakujoMessageNotificationSettings(
      mode: GakujoMessageNotificationMode.keywords,
      keywords: const ['教材'],
      since: now.subtract(const Duration(minutes: 2)),
    ).toJson(),
  );
  final posted = now
      .toUtc()
      .add(const Duration(hours: 9))
      .subtract(const Duration(seconds: 30))
      .toIso8601String()
      .substring(0, 19)
      .replaceAll('-', '/')
      .replaceFirst('T', ' ');
  try {
    await app.mount();
    await app.waitFor('first message list error', () => app.messageFetches > 0);
    expect(app.assignmentFetches, greaterThan(0));
    expect(app.deliveredNotifications, isEmpty);
    final beforeRetry = app.messageFetches;

    app.messageItems = [
      for (var i = 0; i < 60; i++)
        {
          'title': '一般のお知らせ$i',
          'url': _detail.replaceFirst('seqNo=2', 'seqNo=${100 + i}'),
          'text': '$posted 一般のお知らせ$i',
        },
      {
        'title': '資料を公開しました',
        'url': _detail,
        'text': '$posted 資料を公開しました - 授業連絡 教材担当',
      },
    ];
    await app.finish(_home);
    await app.waitFor(
      'keyword notification',
      () => app.deliveredNotifications.isNotEmpty,
    );
    expect(app.assignmentFetches, greaterThan(1));
    expect(app.messageFetches, greaterThan(beforeRetry));
    final notification = app.deliveredNotifications.single.arguments as Map;
    expect(notification['title'], '連絡通知');
    expect(notification['body'], '資料を公開しました\n$posted - 授業連絡 教材担当');
    final assignmentAttempts = app.assignmentFetches;
    final messageAttempts = app.messageFetches;
    await app.finish(_favorite);
    await app.waitFor(
      'assignment retry',
      () => app.assignmentFetches > assignmentAttempts,
    );
    expect(app.messageFetches, messageAttempts);
    expect(app.deliveredNotifications, hasLength(1));
  } finally {
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  }
}

Future<void> _verifyKeywordReadReconciliation(
  WidgetTester tester, {
  required bool complete,
  bool deadlines = false,
}) async {
  const historyKey = 'more_better_gakujo_notified_deadline_keys';
  final now = DateTime.now();
  final posted = now
      .toUtc()
      .add(const Duration(hours: 9))
      .subtract(const Duration(seconds: 30))
      .toIso8601String()
      .substring(0, 19)
      .replaceAll('-', '/')
      .replaceFirst('T', ' ');
  final cached = GakujoDeadlineEntry(
    title: '教材の公開',
    url: _detail.replaceFirst('seqNo=2', 'seqNo=3'),
    dueText: deadlines
        ? '提出期限 ${now.add(const Duration(days: 3)).toIso8601String().substring(0, 10)}'
        : '$posted 教材の公開',
    messageText: deadlines ? '$posted 教材の公開' : '',
    detectedAt: now,
    kind: deadlines ? 'deadline' : 'notice',
    source: '連絡通知',
  );
  final app = _Page(tester)
    ..messageListComplete = complete
    ..messageItems = [
      {
        'title': '別の連絡',
        'url': _detail,
        'text': '$posted 別の連絡',
      },
    ];
  app.storage.data['more_better_gakujo_deadlines'] = jsonEncode([
    cached.toJson(),
  ]);
  app.storage.data['more_better_gakujo_message_notification'] = jsonEncode(
    GakujoMessageNotificationSettings(
      mode: deadlines
          ? GakujoMessageNotificationMode.deadlines
          : GakujoMessageNotificationMode.keywords,
      keywords: const ['教材'],
      since: now.subtract(const Duration(minutes: 2)),
    ).toJson(),
  );
  try {
    await app.mount();
    await app.waitFor(
      'notification history after keyword scan (complete: $complete)',
      () => app.storage.data.containsKey(historyKey),
    );
    await tester.pumpAndSettle();
    expect(
      jsonDecode(app.storage.data[historyKey]!),
      contains(gakujoMessageNotificationKey(cached.url)),
    );
    if (complete) {
      expect(app.deliveredNotifications, isEmpty);
    } else {
      final notification = app.deliveredNotifications.single.arguments as Map;
      expect(notification['title'], '連絡通知');
      expect(
        notification['body'],
        '${cached.title}\n${deadlines ? cached.dueText : posted}',
      );
    }
  } finally {
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  }
}

void main() {
  testWidgets(
    'returned lists belong to the initiating navigation',
    (tester) async {
      // Shared app futures must stay on one widget-test clock across mounts.
      Future<void> journey(Future<void> Function(_Page) exercise) async {
        final app = _Page(tester);
        try {
          await app.mount();
          await exercise(app);
          expect(tester.takeException(), isNull);
        } finally {
          for (final hold in app.storage.holds) {
            if (!hold.released.isCompleted) hold.released.complete();
          }
          await tester.pumpWidget(const SizedBox());
          await tester.pump(const Duration(minutes: 4));
          await tester.pumpAndSettle();
        }
      }

      for (final kind in _listKeys.keys) {
        // HOME remains usable after each kind of delayed list read.
        await journey((app) async {
          await app.select(kind);
          final saved = app.storage.data[_listKeys[kind]];
          final read = await app.startReturn(kind);
          await app.tap(_back);
          await app.homeWhileReading();
          final before = app.reads.length;
          read.released.complete();
          // No history button or delayed browser traversal runs on HOME here.
          await app.waitFor(
            'final HOME marker',
            () => app.reads.skip(before).contains(_home),
          );
          await app.tester.pumpAndSettle();
          expect(_return, findsNothing);
          expect(_homeButton.hitTestable(), findsOneWidget);
          expect(app.storage.data[_listKeys[kind]], saved);
          expect(app.history, isEmpty);
        });
      }

      // A same-URL reload abandons the old returned list.
      await journey((app) async {
        await app.select('starred');
        final read = await app.startReturn('starred');
        await app.tap(find.byTooltip(RegExp(r'^再読み込み(?: \(|$)')));
        expect(app.reloads, 1);
        await app.finish(_detail, storageHeld: true);
        final before = app.reads.length;
        read.released.complete();
        await app.waitFor(
          'reloaded page marker',
          () => app.reads.length > before,
        );
        await app.tester.pumpAndSettle();
        expect(_return, findsNothing);
        await app.tap(_back);
        expect(_return.hitTestable(), findsOneWidget);
        expect(find.text('Beta'), findsOneWidget);
      });

      // Old cleanup preserves the pending return on the new revision.
      await journey((app) async {
        await app.select('favorites');
        final old = await app.startReturn('favorites');
        await app.tap(find.byTooltip(RegExp(r'^再読み込み(?: \(|$)')));
        expect(app.reloads, 1);
        await app.finish(_favorite, storageHeld: true);
        final current = app.storage.hold('favorites');
        await app.tap(_back);
        old.released.complete();
        await app.waitFor(
          'new favorites read',
          () => current.started.isCompleted,
        );
        expect(_return, findsNothing);
        await app.tap(_forward);
        expect(app.history, isEmpty);
        await app.tap(_back);
        current.released.complete();
        await app.tester.pumpAndSettle();
        expect(_return.hitTestable(), findsOneWidget);
        expect(find.text('Fixture timetable'), findsOneWidget);
        await app.tap(_return);
        expect(
          find.byWidgetPredicate((widget) => widget is AlertDialog),
          findsNothing,
        );
      });

      // The current page coalesces Back and Forward until the route opens.
      await journey((app) async {
        await app.select('starred');
        final read = await app.startReturn('starred');
        await app.tap(_back);
        await app.tap(_forward);
        read.released.complete();
        await app.tester.pumpAndSettle();
        expect(_return.hitTestable(), findsOneWidget);
        expect(find.text('Beta'), findsOneWidget);
        final mouse = await app.tester.createGesture(
          kind: PointerDeviceKind.mouse,
          buttons: kForwardMouseButton,
        );
        await mouse.down(
          app.tester.getCenter(
            find.byWidgetPredicate((widget) => widget is AlertDialog),
          ),
        );
        await mouse.up();
        await app.tester.pumpAndSettle();
        expect(
          find.byWidgetPredicate((widget) => widget is AlertDialog),
          findsNothing,
        );
        expect(app.history, isEmpty);
      });

      // Disposal during the read leaves no returned route.
      await journey((app) async {
        await app.select('starred');
        final read = await app.startReturn('starred');
        await app.tester.pumpWidget(const SizedBox());
        await app.waitFor('WebView disposal', () => app.disposed);
        read.released.complete();
        await app.tester.pumpAndSettle();
        expect(
          find.byWidgetPredicate((widget) => widget is AlertDialog),
          findsNothing,
        );
        expect(app.history, isEmpty);
      });

      // Ordinary toolbar opening survives navigation during its read.
      await journey((app) async {
        final read = app.storage.hold('starred');
        await app.tap(_stars);
        await app.waitFor(
          'ordinary starred read',
          () => read.started.isCompleted,
        );
        await app.homeWhileReading();
        read.released.complete();
        await app.tester.pumpAndSettle();
        expect(find.text('Beta'), findsOneWidget);
        expect(_return, findsNothing);
        await app.tap(find.text('閉じる'));
        expect(_homeButton.hitTestable(), findsOneWidget);
      });

      for (final direction in ['goBack', 'goForward']) {
        // Both ordinary browser history actions work while the old read is held.
        await journey((app) async {
          await app.select('starred');
          final read = await app.startReturn('starred');
          await app.homeWhileReading();
          await app.tap(direction == 'goBack' ? _back : _forward);
          expect(app.history, [direction]);
          read.released.complete();
          await app.tester.pumpAndSettle();
          expect(
            find.byWidgetPredicate((widget) => widget is AlertDialog),
            findsNothing,
          );
        });
      }

      // Exercise the message scan on the same fake clock as the other mounts.
      await _verifyPartialAssignments(tester);
      await _verifyConnectorPreview(tester);
      await _verifyDeviceDisconnect(tester);
      await _verifySignedOutDisconnect(tester);
      await _verifyBackgroundMessageScan(tester);
      await _verifyKeywordReadReconciliation(tester, complete: true);
      await _verifyKeywordReadReconciliation(tester, complete: false);
      for (final complete in [true, false]) {
        await _verifyKeywordReadReconciliation(
          tester,
          complete: complete,
          deadlines: true,
        );
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
    skip: !Platform.isWindows,
  );
}
