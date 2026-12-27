import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/gakujo_activity_store.dart';
import 'package:morebettergakujo_flutter/src/gakujo_app_settings.dart';
import 'package:morebettergakujo_flutter/src/gakujo_local_prefs_store.dart';
import 'package:morebettergakujo_flutter/src/gakujo_message_star_script.dart';
import 'package:morebettergakujo_flutter/src/gakujo_web_app.dart';
import 'package:morebettergakujo_flutter/src/generated/history_marker.g.dart';
import 'package:morebettergakujo_flutter/src/protected_secret_page_probe.dart';
import 'package:morebettergakujo_flutter/src/protected_secrets_vault.dart';
import 'package:morebettergakujo_flutter/src/star_sync/star_sync_config.dart';
import 'package:morebettergakujo_flutter/src/star_sync/star_sync_engine.dart';
import 'package:morebettergakujo_flutter/src/star_sync/star_sync_google_auth.dart';
import 'package:webview_flutter_windows/webview_flutter_windows.dart'
    as windows;

import 'support/real_io_wait.dart';

const _portal = 'https://gakujo.iess.niigata-u.ac.jp/campusweb/';
const _home = '${_portal}campusportal.do?page=main&tabId=home';
const _favorite = '${_portal}campusportal.do?page=main&tabId=sch';
const _starsKey = 'more_better_gakujo_starred_messages';
const _titles = {'1': 'Alpha', '2': 'Beta'};
const _plugin = MethodChannel('io.jns.webview.win');
const _notifications = MethodChannel(
  'net.yoshida.morebettergakujo/notifications',
);
const _downloads = MethodChannel('net.yoshida.morebettergakujo/downloads');

String _detail(String seqNo) =>
    '${_portal}campussquare.do?_flowExecutionKey=public&_eventId=confirm'
    '&keijitype=1&genrecd=40&seqNo=$seqNo';

class _Prefs extends Fake implements GakujoLocalPrefsStore {
  @override
  Future<GakujoLocalPrefs?> load() async => null;

  @override
  Future<void> saveAppSettings(GakujoAppSettings settings) async {}
}

class _ExpiredGoogle extends Fake implements StarSyncGoogleAuth {
  var signIns = 0;

  @override
  String? currentEmail;

  @override
  int get generation => signIns;

  @override
  Future<String?> restore({String? expectedEmail}) async => null;

  @override
  Future<String> signIn({
    List<String> optionalScopes = const [],
    String? loginHint,
  }) async {
    signIns++;
    return currentEmail = loginHint!;
  }

  @override
  Future<String> accessToken({bool forceRefresh = false}) async =>
      throw const StarSyncGoogleAuthException(
        StarSyncGoogleAuthErrorKind.network,
      );

  @override
  void cancelPendingSignIn() {}
}

class _Journey {
  _Journey(this.tester, this.textureId);

  final int textureId;
  late final view = MethodChannel('io.jns.webview.win/$textureId');
  late final eventChannel = EventChannel(
    'io.jns.webview.win/$textureId/events',
  );

  final WidgetTester tester;
  final google = _ExpiredGoogle();
  var titles = _titles;
  final firstReply = Completer<String>();
  final lookups = <String>[];
  final loads = <String>[];
  final stamps = <(String, String)>[];
  final dialogByPage = <String, String>{};
  final storage = {
    'more_better_gakujo_setup_completed': 'true',
    'more_better_gakujo_disabled_feature_flags': 'update_notice',
  };
  late final String savedRows;
  late MockStreamHandlerEventSink events;
  var document = _home;
  var historyReads = 0;
  var webViewBacks = 0;
  var viewDisposed = false;
  var loginFormShown = false;
  final maskScripts = <String>[];

  Future<void> mount({TargetPlatform? layout}) async {
    FlutterSecureStorage.setMockInitialValues(storage);
    final store = GakujoActivityStore();
    await store.replaceStarredMessages([
      for (final entry in titles.entries)
        GakujoStarredMessage(
          keijitype: '1',
          genrecd: '40',
          seqNo: entry.key,
          title: entry.value,
          body: 'Saved ${entry.value}',
          starredAt: DateTime.utc(2026, 11, int.parse(entry.key)),
        ),
    ]);
    savedRows = storage[_starsKey]!;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_plugin, (call) async {
      if (call.method == 'initialize') return {'textureId': textureId};
      if (call.method == 'dispose' && call.arguments == textureId) {
        viewDisposed = true;
      }
      return null;
    });
    messenger.setMockMethodCallHandler(view, _handleWebView);
    messenger.setMockMethodCallHandler(_notifications, (_) async => null);
    messenger.setMockMethodCallHandler(_downloads, (_) async => null);
    messenger.setMockStreamHandler(
      eventChannel,
      MockStreamHandler.inline(
        onListen: (_, sink) {
          events = sink;
        },
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: layout == null ? null : ThemeData(platform: layout),
        home: GakujoWebApp(
          localPrefsStore: _Prefs(),
          // Protected logins exist only on phones.
          appSettingsStore: loginFormShown
              ? GakujoAppSettingsStore(
                  protectionState: SecretProtectionState(supported: true),
                )
              : null,
          googleAuth: google,
          gakujoReachable: () async => false,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await waitFor('initial portal load', () => loads.isNotEmpty);
    await finishPage(_home, canGoBack: false);
    loads.clear();
  }

  Future<Object?> _handleWebView(MethodCall call) async {
    switch (call.method) {
      case 'loadUrl':
        loads.add(call.arguments as String);
        return null;
      case 'goBack':
        webViewBacks++;
        return null;
      case 'addScriptToExecuteOnDocumentCreated':
        return 'script';
      case 'executeScript':
        break;
      default:
        return null;
    }
    final script = call.arguments as String;
    if (script.contains('mbg-privacy')) maskScripts.add(script);
    for (final id in _titles.keys) {
      if (script !=
          GakujoMessageStarScript.buildOpen(
            keijitype: '1',
            genrecd: '40',
            seqNo: id,
          )) {
        continue;
      }
      lookups.add(id);
      final status = lookups.length == 1 ? await firstReply.future : 'ok';
      return jsonEncode(
        jsonEncode({'status': status, if (status == 'ok') 'url': _detail(id)}),
      );
    }
    for (final kind in ['starred', 'favorites']) {
      if (script ==
          gakujoHistoryMarkerJs({'action': 'stamp-dialog', 'kind': kind})) {
        stamps.add((document, kind));
        dialogByPage[document] = kind;
        return jsonEncode('ok');
      }
    }
    if (script == gakujoHistoryMarkerJs({'action': 'read'})) {
      historyReads++;
      return jsonEncode(
        jsonEncode({
          'dialog': dialogByPage[document],
          'preview': null,
          'active': 'none',
          'activeToken': null,
        }),
      );
    }
    if (script == ProtectedSecretPageProbe.login()) {
      return jsonEncode(loginFormShown);
    }
    if (script == gakujoPortalAuthStateProbeScript) {
      return jsonEncode({'hasAuthenticatedMarker': true});
    }
    return jsonEncode('');
  }

  Future<void> waitFor(String description, bool Function() condition) async {
    // Page-finished asset reads run outside the widget tester's fake clock.
    final done = await waitForRealIo(
      tester,
      condition,
      fakeStep: const Duration(milliseconds: 10),
    );
    if (!done) fail('Timed out waiting for $description');
  }

  Future<void> finishPage(
    String url, {
    bool canGoBack = true,
    bool readsHistory = true,
  }) async {
    Future<void> emit(String type, Object value) async {
      events.success({'type': type, 'value': value});
      await tester.idle();
    }

    document = url;
    await emit('navigationStarting', url);
    await emit('urlChanged', url);
    await emit('historyChanged', {
      'canGoBack': canGoBack,
      'canGoForward': false,
    });
    await emit('loadingStateChanged', windows.LoadingState.loading.index);
    final previousReads = historyReads;
    await emit(
      'loadingStateChanged',
      windows.LoadingState.navigationCompleted.index,
    );
    if (readsHistory) {
      await waitFor(
        'page-finished history read',
        () => historyReads > previousReads,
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

  Future<void> showStars() async {
    await tap(find.byTooltip('スター付き連絡通知'));
    expect(find.text('2 / 2 件'), findsOneWidget);
  }

  Future<void> select(String title, {bool fromMenu = false}) async {
    await showStars();
    final row = find.text(title);
    if (fromMenu) {
      final tile = find.ancestor(of: row, matching: find.byType(ListTile));
      await tap(find.descendant(of: tile, matching: find.byTooltip('連絡通知の操作')));
      await tap(find.text('学情で開く'));
    } else {
      await tap(row);
    }
    expect(
      find.byWidgetPredicate((widget) => widget is AlertDialog),
      findsNothing,
    );
  }

  Future<void> completeWithDetail(
    String id,
    List<String> expectedLookups,
  ) async {
    expect(lookups, ['1']);
    expect(loads, isEmpty);
    firstReply.complete('ok');
    await waitFor('detail load', () => loads.isNotEmpty);
    expect(lookups, expectedLookups);
    expect(loads, [_detail(id)]);
    await finishPage(_detail(id));
  }

  Future<void> expectReturnToStars(String id) async {
    await tap(find.byTooltip(RegExp(r'^前のページ(?: \(|$)')));
    expect(find.text('2 / 2 件'), findsOneWidget);
    expect(find.byTooltip('ページに戻る'), findsOneWidget);
    expect(webViewBacks, 0);
    expect(stamps, [(_detail(id), 'starred')]);
  }

  Future<void> unmount() async {
    await tester.pumpWidget(const SizedBox());
    if (!firstReply.isCompleted) firstReply.complete('ok');
    await tester.pump(const Duration(minutes: 4));
    await waitFor('WebView disposal', () => viewDisposed);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'Back follows the latest saved-list selection',
    (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      addTearDown(() async {
        for (final channel in [_plugin, _notifications, _downloads]) {
          messenger.setMockMethodCallHandler(channel, null);
        }
        FlutterSecureStorage.setMockInitialValues({});
        await tester.binding.setSurfaceSize(null);
      });
      await tester.binding.setSurfaceSize(const Size(1400, 1800));

      // Mount each scenario with fresh history and storage. The app's shared
      // storage queues must run on the same widget-test clock across mounts.
      var nextTextureId = 73;
      Future<void> withApp(
        Future<void> Function(_Journey) exercise, {
        TargetPlatform? layout,
        bool syncEnabled = false,
        bool sessionKnown = false,
        bool brokenLogin = false,
      }) async {
        final app = _Journey(tester, nextTextureId++);
        if (brokenLogin) {
          app.loginFormShown = true;
          app.storage[secretProtectionStateKey] = jsonEncode(
            {'version': 1, 'enabled': true, 'hasTwoFactorSecret': false},
          );
          app.storage[protectedSecretsKey] = 'broken';
        }
        if (sessionKnown) {
          // Stars missing from the sync record would ask for a review first.
          app.titles = {};
          app.storage['more_better_gakujo_active_login_account'] = 'account';
        }
        if (syncEnabled) {
          app.storage[starSyncConfigKey] = jsonEncode(
            const StarSyncConfig(googleEmail: 'a@example.com').toJson(),
          );
          app.storage[starSyncStateKey] = jsonEncode(
            StarSyncState(
              deviceId: 'device',
              dataKey: base64Encode(List.filled(32, 0)),
              keyId: 'key',
              boundAccount: 'account',
            ).toJson(),
          );
        }
        try {
          await app.mount(layout: layout);
          await exercise(app);
        } finally {
          await app.unmount();
          messenger.setMockMethodCallHandler(app.view, null);
          messenger.setMockStreamHandler(app.eventChannel, null);
        }
      }

      Future<void> duringLookup(
        Future<void> Function(_Journey) exercise,
      ) => withApp((app) async {
        await app.select('Alpha');
        await app.waitFor('first lookup', () => app.lookups.isNotEmpty);
        await exercise(app);
        expect(app.storage[_starsKey], app.savedRows);
      });

      await withApp((app) async {
        await app.showStars();
        await tester.enterText(find.byType(TextField), 'Beta');
        await tester.pumpAndSettle();
        expect(find.text('1 / 2 件'), findsOneWidget);
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        await tester.pumpAndSettle();
        final field = find.widgetWithText(TextField, '通知を検索');
        final context = tester.element(find.byType(TextField));
        expect(field, findsOneWidget,
            reason: '${MediaQuery.sizeOf(context)} ${Theme.of(context).platform}');
        expect(tester.widget<EditableText>(find.byType(EditableText)).controller.text,
            'Beta');
        expect(find.text('Alpha'), findsNothing);
        await app.tap(find.byTooltip('検索をクリア'));
        expect(find.text('Alpha'), findsOneWidget);
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        await tester.pumpAndSettle();
        expect(find.text('2 / 2 件'), findsOneWidget);
        await app.tap(find.text('閉じる'));
      }, layout: TargetPlatform.android);

      // Syncing from the list reports why it could not fetch.
      const paused = '同期停止中。学情にログインすると再開';
      await withApp((app) async {
        await app.showStars();
        expect(find.byTooltip('今すぐ同期'), findsNothing);
      });
      for (final layout in [TargetPlatform.windows, TargetPlatform.android]) {
        await withApp((app) async {
          await app.tap(find.byTooltip('スター付き連絡通知'));
          // Opening the list syncs, and says why it may be out of date.
          await app.waitFor(
            'sync on open',
            () => find.text(paused).evaluate().isNotEmpty,
          );
          if (layout == TargetPlatform.android) {
            tester.view.devicePixelRatio = 1;
            tester.view.physicalSize = const Size(390, 844);
            await tester.binding.setSurfaceSize(const Size(390, 844));
            await tester.pumpAndSettle();
            await tester.fling(find.text('Beta'), const Offset(0, 400), 1000);
            await tester.pumpAndSettle();
          } else {
            await app.tap(find.byTooltip('今すぐ同期'));
          }
          await app.waitFor(
            'sync result',
            () => find.text(paused).evaluate().isNotEmpty,
          );
          await tester.pumpAndSettle();
          expect(find.byTooltip('今すぐ同期').hitTestable(), findsOneWidget);
          expect(find.text('Alpha'), findsOneWidget);
          expect(tester.takeException(), isNull);
        }, layout: layout, syncEnabled: true);
      }
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      await tester.binding.setSurfaceSize(const Size(1400, 1800));

      // An expired Google login can be renewed right under the error.
      await withApp((app) async {
        await app.tap(find.byTooltip('スター付き連絡通知'));
        final error = find.text('Google へのログインが切れました');
        final button = find.widgetWithText(FilledButton, 'Google に再ログイン');
        await app.waitFor('expired login', () => button.evaluate().isNotEmpty);
        expect(
          tester.getTopLeft(button).dy - tester.getBottomLeft(error).dy,
          inInclusiveRange(0, 16),
        );
        await app.tap(button);
        await app.waitFor(
          'sync after login',
          () => find.textContaining('接続できませんでした').evaluate().isNotEmpty,
        );
        expect(app.google.signIns, 1);
        expect(error, findsNothing);
        expect(button, findsNothing);
      }, syncEnabled: true, sessionKnown: true);

      // An unreadable saved login leads to the section that stores it again.
      await withApp((app) async {
        await app.waitFor(
          'login error',
          () => find.textContaining('ログイン情報を読み込めません').evaluate().isNotEmpty,
        );
        await tester.pumpAndSettle();
        await app.tap(find.widgetWithText(SnackBarAction, '設定'));
        expect(find.byType(LoginCredentialsSection), findsOneWidget);
        await app.tap(find.byTooltip('閉じる'));
      }, brokenLogin: true);

      // Hiding personal details lasts across pages until it is turned off.
      await withApp((app) async {
        Future<void> choose(String label) async {
          await app.tap(find.byTooltip('メニュー'));
          await app.tap(find.text(label));
        }

        await app.finishPage(_favorite);
        expect(app.maskScripts, isEmpty);
        await choose('個人情報を隠す');
        expect(app.maskScripts.single, contains('"enabled":true'));
        expect(find.textContaining('氏名・学籍番号・連絡先・顔写真を隠しました'), findsOneWidget);
        await app.finishPage(_home);
        expect(app.maskScripts, hasLength(2));
        await choose('個人情報を表示');
        expect(app.maskScripts.last, contains('"enabled":false'));
        await app.finishPage(_favorite);
        // Another site may still remember the mask, so later pages are told.
        expect(app.maskScripts, hasLength(4));
        expect(app.maskScripts.last, contains('"enabled":false'));
      });

      await withApp((app) async {
        await app.finishPage('https://www.niigata-u.ac.jp/', readsHistory: false);
        await app.tap(find.byTooltip('メニュー'));
        await app.tap(find.text('個人情報を隠す'));
        expect(app.maskScripts, isEmpty);
        expect(
          find.text('このページは対象外です。学情のページでは個人情報を隠します'),
          findsOneWidget,
        );
        await app.finishPage(_home);
        expect(app.maskScripts.single, contains('"enabled":true'));
      });

      // An empty list has nothing to search or sort.
      await withApp((app) async {
        app.titles = {};
        await GakujoActivityStore().replaceStarredMessages([]);
        await app.tap(find.byTooltip('スター付き連絡通知'));
        expect(find.byType(TextField), findsNothing);
        expect(find.text('0 / 0 件'), findsNothing);
        expect(find.text('スターを付けた順'), findsNothing);
        await app.tap(find.text('閉じる'));
      });

      // Filtering a scrolled list should show the first matching notification.
      await withApp((app) async {
        await GakujoActivityStore().replaceStarredMessages([
          for (var i = 1; i <= 60; i++)
            GakujoStarredMessage(
              keijitype: '1',
              genrecd: '40',
              seqNo: '$i',
              title: 'Notice $i',
              body: i.isEven ? '講義' : '課題',
              starredAt: DateTime.utc(2026, 12, 1, 10, i),
            ),
        ]);
        await app.tap(find.byTooltip('スター付き連絡通知'));
        expect(find.text('60 / 60 件'), findsOneWidget);
        final list = find.ancestor(
          of: find.text('Notice 60'),
          matching: find.byType(ListView),
        );
        await tester.drag(list, const Offset(0, -900));
        await tester.pumpAndSettle();
        expect(find.text('Notice 60').hitTestable(), findsNothing);
        await tester.enterText(find.byType(TextField), '講義');
        await tester.pumpAndSettle();
        expect(find.text('30 / 60 件'), findsOneWidget);
        expect(find.text('Notice 60').hitTestable(), findsOneWidget);
      });

      // The toolbar remains available both for another message and for reselection.
      for (final id in ['2', '1']) {
        await duringLookup((app) async {
          await app.select(_titles[id]!, fromMenu: true);
          await app.completeWithDetail(id, ['1', id]);
          await app.expectReturnToStars(id);
        });
      }

      // Beta is superseded while still waiting for the first Alpha lookup.
      await duringLookup((app) async {
        await app.select('Beta', fromMenu: true);
        await app.select('Alpha');
        await app.completeWithDetail('1', ['1', '1']);
        await app.expectReturnToStars('1');
      });

      await duringLookup((app) async {
        await app.showStars();
        await app.tap(find.text('閉じる'));
        await app.completeWithDetail('1', ['1']);
        await app.expectReturnToStars('1');
      });

      await duringLookup((app) async {
        app.firstReply.complete('missing');
        await tester.pumpAndSettle();
        expect(find.text('学情へのログインが必要です'), findsOneWidget);
        expect(app.loads, isEmpty);
        // An ordinary in-page link after a failure should have no dialog marker.
        await app.finishPage(_favorite);
        await app.tap(find.byTooltip(RegExp(r'^前のページ(?: \(|$)')));
        expect(app.stamps, isEmpty);
        expect(app.webViewBacks, 1);
      });

      await duringLookup((app) async {
        await app.select('Beta', fromMenu: true);
        await tester.pump(const Duration(minutes: 3));
        await app.completeWithDetail('2', ['1', '2']);
        await app.tap(find.byTooltip(RegExp(r'^前のページ(?: \(|$)')));
        expect(app.stamps, isEmpty);
        expect(app.webViewBacks, 1);
      });

      await duringLookup((app) async {
        await GakujoActivityStore().replaceFavorites([
          GakujoFavoritePage(
            title: 'Saved timetable',
            url: _favorite,
            addedAt: DateTime.utc(2026, 11),
          ),
        ]);
        await app.tap(find.byTooltip(RegExp(r'^設定(?: \(|$)')));
        await app.tap(find.text('ツールバーと画面'));
        await app.tap(find.widgetWithText(ListTile, 'お気に入り'));
        await app.tap(find.text('Saved timetable'));
        await app.tap(find.byTooltip('閉じる'));
        expect(app.loads, [_favorite]);
        app.firstReply.complete('ok');
        await app.finishPage(_favorite);
        await app.tap(find.byTooltip(RegExp(r'^前のページ(?: \(|$)')));
        expect(find.text('Saved timetable'), findsOneWidget);
        expect(find.byTooltip('ページに戻る'), findsOneWidget);
        expect(app.stamps, [(_favorite, 'favorites')]);
        expect(app.loads, [_favorite]);
        expect(app.lookups, ['1']);
        expect(app.webViewBacks, 0);
      });

      await duringLookup((app) async {
        await app.select('Beta', fromMenu: true);
        await app.unmount();
        expect(app.lookups, ['1']);
        expect(app.loads, isEmpty);
        expect(app.stamps, isEmpty);
        expect(tester.takeException(), isNull);
      });
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
    skip: !Platform.isWindows,
  );
}
