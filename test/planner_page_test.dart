import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/planner_bridge/planner_page.dart';
import 'package:morebettergakujo_flutter/src/star_sync/star_sync_google_auth.dart';
import 'package:morebettergakujo_flutter/src/web_view_service.dart';

class _Auth extends Fake implements StarSyncGoogleAuth {
  int revision = 0;
  int tokenAttempts = 0;
  String? email;
  @override
  int get generation => revision;
  @override
  String? get currentEmail => email;
  @override
  Future<String> accessToken({bool forceRefresh = false}) async {
    tokenAttempts++;
    throw const StarSyncGoogleAuthException(StarSyncGoogleAuthErrorKind.network);
  }
}

class _Controller extends Fake implements GakujoWebViewController {
  late GakujoNavigationDelegate delegate;
  String? url;
  final scripts = <String>[];
  bool failScript = false;
  late FutureOr<void> Function(String) receive;
  @override
  Future<void> setJavaScriptModeUnrestricted() async {}
  @override
  Future<void> addJavaScriptChannel(
    String name, {
    required FutureOr<void> Function(String) onMessageReceived,
  }) async {
    receive = onMessageReceived;
  }

  @override
  Future<void> setNavigationDelegate(GakujoNavigationDelegate value) async {
    delegate = value;
  }

  @override
  Future<void> loadUrl(String value) async {
    url = value;
  }

  @override
  Future<String?> currentUrl() async => url;
  @override
  Future<void> runJavaScript(String script) async {
    if (failScript) throw StateError('bridge unavailable');
    scripts.add(script);
  }

  @override
  Future<void> dispose() async {}
}

class _Service extends Fake implements GakujoWebViewService {
  final controller = _Controller();
  @override
  GakujoWebViewController createController() => controller;
  @override
  Widget buildWidget(
    GakujoWebViewController controller, {
    ValueChanged<String>? onError,
  }) => const Text('dedicated webview');
}

void main() {
  testWidgets('slow initial load delivers the session and errors allow retry', (
    tester,
  ) async {
    final service = _Service();
    var checks = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: HostedPlannerPage(
          service: service,
          auth: _Auth(),
          student: () {
            checks++;
            return null;
          },
          signIn: () async {},
          signOut: () async {},
          onExternalLink: (_) {},
        ),
      ),
    );
    await tester.pump();
    final controller = service.controller;
    final url = controller.url!;
    await tester.pump(const Duration(seconds: 2));
    await controller.delegate.onPageFinished!(url);
    expect(controller.scripts.last, contains('"event":"session"'));
    controller.delegate.onWebResourceError!(
      const GakujoWebResourceError(description: 'offline'),
    );
    await tester.pump();
    final before = checks;
    await tester.pump(const Duration(seconds: 2));
    expect(checks, before);
    controller.url = null;
    await tester.tap(find.text('再読み込み'));
    await tester.pumpAndSettle();
    expect(controller.url, url);
    expect(find.text('dedicated webview'), findsOneWidget);
    controller.failScript = true;
    await controller.delegate.onPageFinished!(url);
    await tester.pump();
    expect(find.text('再読み込み'), findsOneWidget);
    controller.failScript = false;
    await tester.tap(find.text('再読み込み'));
    await tester.pumpAndSettle();
    await controller.delegate.onPageFinished!(url);
    expect(controller.scripts.last, contains('"event":"session"'));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('backs off failed Drive checks until retry or disposal', (
    tester,
  ) async {
    final service = _Service();
    final auth = _Auth()..email = 'offline@example.invalid';
    await tester.pumpWidget(
      MaterialApp(
        home: HostedPlannerPage(
          service: service,
          auth: auth,
          student: () => null,
          signIn: () async {},
          signOut: () async {},
          onExternalLink: (_) {},
        ),
      ),
    );
    await tester.pump();
    final controller = service.controller;
    await controller.delegate.onPageFinished!(controller.url!);
    expect(auth.tokenAttempts, 1);
    await tester.pump(const Duration(seconds: 4));
    expect(auth.tokenAttempts, 1);
    await tester.pump(const Duration(seconds: 1));
    expect(auth.tokenAttempts, 2);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
    expect(auth.tokenAttempts, 2);
  });

  testWidgets('Google sign-in notifies the host without reopening the planner', (
    tester,
  ) async {
    final service = _Service();
    final auth = _Auth();
    var cancel = true;
    final authorized = <String?>[];
    await tester.pumpWidget(
      MaterialApp(
        home: HostedPlannerPage(
          service: service,
          auth: auth,
          student: () => null,
          signIn: () async {
            if (cancel) {
              throw const StarSyncGoogleAuthException(
                StarSyncGoogleAuthErrorKind.cancelled,
              );
            }
            auth.email = 'authorized@example.invalid';
            auth.revision++;
          },
          signOut: () async {},
          onExternalLink: (_) {},
          onAuthorized: () => authorized.add(auth.currentEmail),
        ),
      ),
    );
    await tester.pump();
    final controller = service.controller;
    await controller.delegate.onPageFinished!(controller.url!);
    final capability = RegExp(r'const capability = "([a-f0-9]+)"')
        .firstMatch(controller.scripts.first)!
        .group(1);
    Future<void> signIn(String id) async => controller.receive(jsonEncode([
      capability,
      jsonEncode({'v': 2, 'id': id, 'op': 'signIn', 'args': {}}),
    ]));
    await signIn('00000000-0000-4000-8000-000000000001');
    expect(controller.scripts.last, contains('"code":"auth-cancelled"'));
    expect(authorized, isEmpty);
    cancel = false;
    await signIn('00000000-0000-4000-8000-000000000002');
    expect(controller.scripts.last, contains('"code":"network"'));
    expect(authorized, [auth.email]);
    await tester.pumpWidget(const SizedBox());
  });

  for (final navigation in ['fragment', 'document', 'path', 'query']) {
    testWidgets('bridge capability after $navigation navigation', (
      tester,
    ) async {
      final service = _Service();
      final auth = _Auth();
      var signIns = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: HostedPlannerPage(
            service: service,
            auth: auth,
            student: () => null,
            signIn: () async {
              signIns++;
              auth.revision++;
            },
            signOut: () async {},
            onExternalLink: (_) {},
          ),
        ),
      );
      await tester.pump();
      final controller = service.controller;
      final initialUrl = controller.url!;
      await controller.delegate.onPageFinished!(initialUrl);
      final capability = RegExp(r'const capability = "([a-f0-9]+)"')
          .firstMatch(controller.scripts.first)!
          .group(1);
      controller.scripts.clear();
      final urls = switch (navigation) {
        'fragment' => [
          '$initialUrl#view=setup&term=1',
          '$initialUrl#view=notebook&term=2',
          initialUrl,
        ],
        'path' => ['${initialUrl}nested#view=setup'],
        'query' => ['$initialUrl?year=2026#view=setup'],
        _ => [initialUrl],
      };
      for (final url in urls) {
        controller.delegate.onNavigationStarting!(url);
        if (navigation == 'document') {
          controller.delegate.onDocumentStarted!();
        }
        controller.url = url;
        controller.delegate.onPageStarted!(url);
        const id = '00000000-0000-4000-8000-000000000002';
        await controller.receive(
          jsonEncode([
            capability,
            jsonEncode({'v': 2, 'id': id, 'op': 'signIn', 'args': {}}),
          ]),
        );
        if (navigation == 'fragment') {
          expect(controller.scripts, hasLength(2));
          expect(controller.scripts.first, contains('"id":"$id"'));
          expect(controller.scripts.last, contains('"event":"session"'));
          controller.scripts.clear();
          await controller.delegate.onPageFinished!(url);
          expect(controller.scripts, isEmpty);
        } else {
          expect(controller.scripts, isEmpty);
        }
      }
      expect(signIns, navigation == 'fragment' ? urls.length : 0);
      if (navigation == 'fragment') {
        // Background session delivery must keep working on the hash route too.
        auth.revision++;
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pump();
        expect(controller.scripts.single, contains('"event":"session"'));
      }
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets(
    'hosted screen guards frame, origin and path and keeps one controller',
    (tester) async {
      final service = _Service();
      final auth = _Auth();
      final external = <Uri>[];
      await tester.pumpWidget(
        MaterialApp(
          home: HostedPlannerPage(
            service: service,
            auth: auth,
            student: () => null,
            signIn: () async {},
            signOut: () async {
              auth.revision++;
            },
            onExternalLink: external.add,
          ),
        ),
      );
      await tester.pump();
      final controller = service.controller;
      expect(controller.url, 'https://gakujo.terudoru.com/syllabus/');
      expect(find.text('履修手帖'), findsOneWidget);
      for (final (url, main, allowed) in [
        ('https://gakujo.terudoru.com/syllabus/', true, true),
        ('https://gakujo.terudoru.com/syllabus/nested', true, true),
        ('https://gakujo.terudoru.com/syllabus/', false, false),
        ('https://gakujo.terudoru.com/planner/', true, false),
        ('https://evil.invalid/syllabus/', true, false),
        ('javascript:alert(1)', true, false),
      ]) {
        expect(
          await controller.delegate.onNavigationRequest!(
            GakujoNavigationRequest(url: url, isMainFrame: main),
          ),
          allowed
              ? GakujoNavigationDecision.navigate
              : GakujoNavigationDecision.prevent,
        );
      }
      expect(external.length, 2);
      await controller.delegate.onPageFinished!(controller.url!);
      expect(controller.scripts, hasLength(2));
      expect(controller.scripts.first, contains('MbgPlannerBridge'));
      expect(controller.scripts.last, contains('"signedIn":false'));
      final capability = RegExp(r'const capability = "([a-f0-9]+)"')
          .firstMatch(controller.scripts.first)!
          .group(1);
      const id = '00000000-0000-4000-8000-000000000001';
      await controller.receive(
        jsonEncode([
          capability,
          jsonEncode({'v': 2, 'id': id, 'op': 'signOut', 'args': {}}),
        ]),
      );
      expect(controller.scripts, hasLength(4));
      expect(controller.scripts[2], contains('"id":"$id"'));
      expect(controller.scripts[3], contains('"event":"session"'));
      controller.delegate.onDocumentStarted!();
      await tester.pumpWidget(const SizedBox());
    },
  );
}
