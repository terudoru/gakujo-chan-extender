import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/gakujo_message_star_script.dart';
import 'package:morebettergakujo_flutter/src/gakujo_web_app.dart';
import 'package:morebettergakujo_flutter/src/star_sync/star_sync_engine.dart';
import 'package:morebettergakujo_flutter/src/widgets/gakujo_connector_dialog.dart';
import 'package:webview_flutter_windows/webview_flutter_windows.dart'
    as windows;

import 'support/desktop_settings_fixture.dart';
import 'support/real_io_wait.dart';

void main() {
  testWidgets(
    'only a new login can unlock the connector, including after a 2FA reload',
    (tester) async {
      final app = DesktopSettingsFixture(tester);
      await app.start();
      var back = false;
      var page = 'login';
      var navigation = 'navigate';
      var finished = false;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('io.jns.webview.win/85'),
        (call) async {
          if (call.method == 'goBack') back = true;
          if (call.method != 'executeScript') return null;
          if (call.arguments == gakujoPortalAuthStateProbeScript) {
            return jsonEncode({
              'hasLoginFields': page == 'login',
              'hasTwoFactorField': page == '2FA',
              'hasAuthenticatedMarker': page == 'portal',
              'navigationType': navigation,
            });
          }
          if ((call.arguments as String).contains(
            '__MBG_REPORT_WATCH_DISPOSE',
          )) {
            finished = true;
          }
          return jsonEncode('');
        },
      );
      Future<void> event(String type, Object value) async {
        await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
          'io.jns.webview.win/85/events',
          const StandardMethodCodec().encodeSuccessEnvelope({
            'type': type,
            'value': value,
            if (type == 'navigationStarting')
              'isReload': navigation == 'reload',
          }),
          null,
        );
        await tester.pump();
      }

      await event('historyChanged', {'canGoBack': true, 'canGoForward': false});
      await app.finishPageLoad();
      Future<void> load(String url) async {
        await event('navigationStarting', url);
        await event('urlChanged', url);
        await event('loadingStateChanged', windows.LoadingState.loading.index);
        await app.finishPageLoad();
      }

      const challenge =
          'https://gakujo.iess.niigata-u.ac.jp/campusweb/login.do';
      for (final scenario in [
        'app back',
        'navigate',
        'unknown',
        '2FA reload',
        'unchanged document',
        'same URL',
        'back_forward',
      ]) {
        page = 'login';
        navigation = 'navigate';
        final sameUrl =
            scenario == 'same URL' || scenario == 'unchanged document';
        await load(sameUrl ? gakujoHomePortalUrl : challenge);
        await app.postPageMessage(
          GakujoMessageStarScript.channelName,
          jsonEncode({'type': 'gakujoLoginSubmitted', 'loginId': 'student-b'}),
        );
        if (scenario == 'app back') {
          await app.tap(find.byTooltip(RegExp(r'^前のページ(?: \(|$)')));
          expect(back, isTrue);
        } else if (scenario == '2FA reload') {
          page = '2FA';
          await load(challenge);
          navigation = 'reload';
          await load(challenge);
          navigation = 'navigate';
        } else if (!sameUrl) {
          // Native history gestures do not go through the app's Back button.
          navigation = scenario;
        }
        page = 'portal';
        finished = false;
        if (sameUrl) {
          // WebView2 can replace the login form without a SourceChanged event.
          await event('navigationStarting', gakujoHomePortalUrl);
          if (scenario == 'same URL') {
            await event(
              'loadingStateChanged',
              windows.LoadingState.loading.index,
            );
          }
          await app.finishPageLoad();
        } else {
          await load(gakujoHomePortalUrl);
        }
        expect(
          await waitForRealIo(tester, () => finished),
          isTrue,
          reason: scenario,
        );
        final authorized = const {
          'navigate',
          '2FA reload',
          'same URL',
        }.contains(scenario);
        expect(
          app.data['more_better_gakujo_active_login_account'],
          authorized ? starSyncAccountHash('student-b') : null,
          reason: scenario,
        );
      }
      await app.openSettings();
      if (find.text('コネクタ').evaluate().isEmpty) {
        await app.tap(find.text('アカウントと連携').first);
      }
      await app.tap(find.widgetWithText(ListTile, 'コネクタ'));
      expect(find.byType(GakujoConnectorDialog), findsNothing);
      expect(find.text('コピーや共有をするには、学情にログインしてください。'), findsOneWidget);
      expect(find.text('この端末の共有を停止'), findsOneWidget);
      await tester.pump(const Duration(minutes: 6));
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
    skip: !Platform.isWindows,
  );
}
