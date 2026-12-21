// Run with flutter run -d windows (or linux) -t test/support/form_reload_smoke.dart.
// Uses real browser engines and a private loopback fixture. No account needed.
// Set MBG_SLOW_FORM_REPLY=1 to outwait the Linux navigation timeout.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_linux/webview_flutter_linux.dart';
import 'package:webview_flutter_windows/webview_flutter_windows.dart' as win;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final dir =
      Platform.environment['PROBE_HOME'] ??
      Directory.systemTemp.createTempSync('form-reload-').path;
  void log(String message) {
    debugPrint(message);
    File('$dir/events.txt')
        .writeAsStringSync('$message\n', mode: FileMode.append);
  }

  try {
    await runFixture(dir, log);
    log('PASS');
    exit(0);
  } catch (error, stack) {
    log('FAIL $error\n$stack');
    exit(1);
  }
}

Future<void> runFixture(String dir, void Function(String) log) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final origin = 'http://127.0.0.1:${server.port}';
  final requests = <String>[];
  server.listen((request) async {
    await request.drain<void>();
    final response = request.response;
    final path = request.uri.path;
    if (path == '/favicon.ico') {
      response.statusCode = 204;
    } else {
      requests.add('${request.method} $path');
      log(requests.last);
      if (path == '/303' || path == '/307') {
        response.statusCode = path == '/303' ? 303 : 307;
        response.headers.set('location', '/result');
      } else {
        response.headers.contentType = ContentType.html;
        response.headers.set('Cache-Control', 'no-store');
        response.write(
          '<form method=post><input name=id value=fixture></form>',
        );
      }
    }
    await response.close();
  });

  var prompts = 0;
  var accepted = 0;
  var finished = 0;
  var approve = false;
  Completer<bool>? pending;
  Future<bool> confirm() async {
    prompts++;
    log('Confirm $prompts ${pending == null ? approve : "pending"}');
    return pending?.future ?? approve;
  }

  late final Widget child;
  late final Future<void> Function(String) navigate;
  late final Future<void> Function() reload;
  late final Future<void> Function() dispose;
  late final Future<void> Function() bypassCache;
  late final Future<void> Function(String) script;
  final errors = <String>[];
  if (Platform.isWindows) {
    await win.WebviewController.initializeEnvironment(
      userDataPath: '$dir/profile',
    );
    final c = win.WebviewController();
    await c.initialize();
    c.loadingState.listen((state) {
      if (state == win.LoadingState.navigationCompleted) finished++;
    });
    c.onLoadError.listen((e) => errors.add('$e'));
    c.onConfirmFormResubmission = confirm;
    c.onReloadAccepted = () => accepted++;
    dispose = c.dispose;
    navigate = c.loadUrl;
    reload = c.reload;
    script = (js) async {
      await c.executeScript(js);
    };
    child = win.Webview(c);
  } else {
    final c = WebViewController();
    final native = c.platform as LinuxWebViewController;
    await c.setJavaScriptMode(JavaScriptMode.unrestricted);
    await c.setNavigationDelegate(
      NavigationDelegate(
        onNavigationRequest: (_) => NavigationDecision.navigate,
        onWebResourceError: (e) => errors.add(e.description),
        onPageFinished: (_) => finished++,
      ),
    );
    native.onConfirmFormResubmission = confirm;
    native.onReloadAccepted = () => accepted++;
    dispose = native.dispose;
    navigate = (url) => c.loadRequest(Uri.parse(url));
    reload = c.reload;
    bypassCache = native.reloadBypassCache;
    script = c.runJavaScript;
    child = WebViewWidget(controller: c);
  }
  runApp(MaterialApp(home: Scaffold(body: child)));
  await WidgetsBinding.instance.endOfFrame;

  Future<void> check(
    Future<void> Function() action,
    String expected, {
    bool prompt = false,
    bool allow = false,
  }) async {
    final before = requests.length;
    final initialAccepted = accepted;
    final pages = finished;
    final target = prompts + (prompt ? 1 : 0);
    approve = allow;
    await action();
    final clock = Stopwatch()..start();
    while (clock.elapsed < const Duration(seconds: 20) &&
        errors.isEmpty &&
        (prompts < target ||
            (expected.isNotEmpty &&
                (finished == pages || requests.length == before)))) {
      await Future<void>.delayed(const Duration(milliseconds: 40));
    }
    await Future<void>.delayed(const Duration(milliseconds: 200));
    final actual = requests.skip(before).join(', ');
    final reloads = accepted - initialAccepted;
    final expectedReloads =
        expected.isNotEmpty &&
        (action == reload || Platform.isLinux && action == bypassCache);
    if (errors.isNotEmpty ||
        actual != expected ||
        (expected.isEmpty && reloads != 0) ||
        (expectedReloads && reloads != 1) ||
        prompts != target ||
        (expected.isNotEmpty && pages == finished)) {
      throw StateError(
        'Expected "$expected" and $target prompts, got "$actual", '
        '$prompts prompts, $finished finished, $reloads reloads, errors $errors',
      );
    }
  }

  Future<void> submit(String path) =>
      script('document.forms[0].action="/$path"; document.forms[0].submit()');
  await check(() => navigate('$origin/start'), 'GET /start');
  await check(() => submit('result'), 'POST /result');
  await check(reload, '', prompt: true);
  await check(reload, 'POST /result', prompt: true, allow: true);
  await check(reload, '', prompt: true);
  if (Platform.isWindows) {
    await check(() => script('location.reload()'), '', prompt: true);
  } else {
    await check(bypassCache, '', prompt: true);
  }
  // Opening a notification may navigate to the URL already on screen.
  // Check both document types before performing an explicit reload.
  final beforeSameUrl = accepted;
  await check(() => navigate('$origin/result'), 'GET /result');
  final fromPost = accepted - beforeSameUrl;
  await check(() => navigate('$origin/result'), 'GET /result');
  final fromGet = accepted - beforeSameUrl - fromPost;
  log('Same-URL reloads from POST: $fromPost, from GET: $fromGet');
  if (fromPost != 0 || fromGet != 0) {
    throw StateError('Same-URL navigation was reported as a reload');
  }
  await check(reload, 'GET /result');
  await check(() => submit('303'), 'POST /303, GET /result');
  await check(reload, 'GET /result');
  await check(() => submit('307'), 'POST /307, POST /result');
  await check(reload, '', prompt: true);
  await check(reload, 'POST /result', prompt: true, allow: true);
  for (final encoding in ['multipart/form-data', 'text/plain', '']) {
    await script(
      encoding.isEmpty
          ? 'document.forms[0].innerHTML=""'
          : 'document.forms[0].enctype="$encoding"',
    );
    await check(() => submit('result'), 'POST /result');
    await check(reload, '', prompt: true);
  }
  if (Platform.environment['MBG_SLOW_FORM_REPLY'] == '1') {
    for (final allow in [true, false]) {
      pending = Completer<bool>();
      await check(reload, '', prompt: true);
      final count = requests.length;
      await Future<void>.delayed(const Duration(seconds: 32));
      if (requests.length != count) {
        throw StateError('Sent before confirmation');
      }
      await check(
        () async => pending!.complete(allow),
        allow ? 'POST /result' : '',
      );
      pending = null;
    }
  }
  pending = Completer<bool>();
  await check(reload, '', prompt: true);
  await check(() => navigate('$origin/changed'), 'GET /changed');
  await check(() async => pending!.complete(true), '');
  pending = null;
  await check(reload, 'GET /changed');
  await check(() => submit('result'), 'POST /result');
  pending = Completer<bool>();
  await check(reload, '', prompt: true);
  runApp(const SizedBox.shrink());
  await WidgetsBinding.instance.endOfFrame;
  await dispose();
  await check(() async => pending!.complete(true), '');
  await server.close(force: true);
}
