import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/allowed_web_origins.dart';
import 'package:morebettergakujo_flutter/src/desktop_page_zoom_script.dart';
import 'package:morebettergakujo_flutter/src/gakujo_app_settings.dart';
import 'package:morebettergakujo_flutter/src/gakujo_calendar_export.dart';
import 'package:morebettergakujo_flutter/src/gakujo_download_capture_script.dart';
import 'package:morebettergakujo_flutter/src/gakujo_download_request.dart';
import 'package:morebettergakujo_flutter/src/gakujo_download_service.dart';
import 'package:morebettergakujo_flutter/src/gakujo_gpa_display_script.dart';
import 'package:morebettergakujo_flutter/src/gakujo_message_reader_script.dart';
import 'package:morebettergakujo_flutter/src/gakujo_message_star_script.dart';
import 'package:morebettergakujo_flutter/src/gakujo_report_sorter_script.dart';
import 'package:morebettergakujo_flutter/src/gakujo_upload_compression_libraries.dart';
import 'package:morebettergakujo_flutter/src/gakujo_web_app.dart';
import 'package:morebettergakujo_flutter/src/login_autofill_assist_script.dart';
import 'package:morebettergakujo_flutter/src/web_view_service.dart';

void main() {
  group('expired session reopening', () {
    bool canReopen({
      bool manual = false,
      bool inBackground = false,
      bool previewVisible = false,
      bool pageOperationRunning = false,
      Duration? sinceLastReopen,
    }) => shouldReopenExpiredGakujoSession(
      manual: manual,
      inBackground: inBackground,
      previewVisible: previewVisible,
      pageOperationRunning: pageOperationRunning,
      sinceLastReopen: sinceLastReopen,
    );

    test('automatic reopening waits for foreground, preview and cooldown', () {
      expect(canReopen(), isTrue);
      expect(canReopen(inBackground: true), isFalse);
      expect(canReopen(previewVisible: true), isFalse);
      expect(canReopen(sinceLastReopen: const Duration(seconds: 59)), isFalse);
      expect(canReopen(sinceLastReopen: const Duration(minutes: 1)), isTrue);
    });

    test('manual reopening bypasses restrictions except page operations', () {
      expect(canReopen(manual: true, inBackground: true, previewVisible: true,
          sinceLastReopen: Duration.zero), isTrue);
      expect(canReopen(pageOperationRunning: true), isFalse);
      expect(canReopen(manual: true, pageOperationRunning: true), isFalse);
    });

    test('reopen URL keeps durable pages and removes fragments', () {
      const portal =
          'https://gakujo.iess.niigata-u.ac.jp/campusweb/campusportal.do';
      const reports = '$portal?page=main&tabId=en';
      expect(gakujoExpiredSessionReopenUrl(reports, debugAllowed: false), reports);
      expect(gakujoExpiredSessionReopenUrl('$reports#report', debugAllowed: false),
          reports);
      expect(gakujoExpiredSessionReopenUrl(
          'https://gakujo.iess.niigata-u.ac.jp/campusweb/campussquare.do?_flowExecutionKey=e1s2',
          debugAllowed: false), portal);
      expect(gakujoExpiredSessionReopenUrl(null, debugAllowed: false), portal);
      expect(gakujoExpiredSessionReopenUrl('https://example.com/', debugAllowed: false),
          portal);
    });
  });

  test('Drive retains the detected course in flat and picker save modes', () {
    for (final location in ['/downloads/notes.pdf', 'content://downloads/1']) {
      final result = GakujoDownloadResult(
        fileName: 'notes.pdf', courseName: '', location: location);
      expect(gakujoDriveDownloadCourseName(result, 'Physics'), 'Physics');
    }
    expect(gakujoDriveDownloadCourseName(
      const GakujoDownloadResult(fileName: 'notes.pdf', courseName: 'Sorted'),
      'Physics'), 'Sorted');
  });

  test('page scripts remain selected with retired disabled values', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    try {
      FlutterSecureStorage.setMockInitialValues({
        'more_better_gakujo_disabled_feature_flags':
            'gpa_display,report_tools,message_tools,message_stars,upload_compression',
      });
      final oldSettings = await GakujoAppSettingsStore().load();
      expect(oldSettings.disabledFeatureFlags,
          {GakujoFeatureFlag.uploadCompression});
      for (final settings in [const GakujoAppSettings(), oldSettings]) {
        final scripts = gakujoPageScriptBuilders(settings);
        expect(scripts['gpa']!(), GakujoGpaDisplayScript.build());
        expect(scripts['report']!(), GakujoReportSorterScript.build());
        expect(scripts['reader']!(), GakujoMessageReaderScript.build());
        expect(scripts['stars']!(), GakujoMessageStarScript.build());
        expect(scripts.containsKey('upload_compression'),
            settings.isFeatureEnabled(GakujoFeatureFlag.uploadCompression));
      }
    } finally {
      FlutterSecureStorage.setMockInitialValues({});
    }
  });

  group('login identity confirmation', () {
    test('failed login and two-factor pages keep a submission pending', () {
      final identity = GakujoLoginIdentity();
      expect(identity.submit('account-a'), isTrue);
      identity.challenge();
      expect(identity.active, isNull);
      expect(identity.pending, 'account-a');
      identity.challenge();
      expect(identity.pending, 'account-a');
      expect(identity.confirm(GakujoPortalAuthState.authenticated), 'account-a');
      identity.active = 'account-a';
      expect(identity.active, 'account-a');
    });

    test('a new submission replaces the candidate and clears active identity', () {
      final identity = GakujoLoginIdentity()..active = 'account-a';
      expect(identity.submit('account-b'), isTrue);
      expect(identity.active, isNull);
      identity.submit('account-c');
      expect(identity.confirm(GakujoPortalAuthState.authenticated), 'account-c');
    });

    test('login navigation clears identity and cancels uploads synchronously', () {
      final identity = GakujoLoginIdentity()
        ..active = 'account-a'
        ..pending = 'account-b'
        ..restored = 'account-c';
      var uploadAborted = false;
      identity.invalidateLoginNavigation(
        'https://gakujo.iess.niigata-u.ac.jp/login',
        () => uploadAborted = true,
      );
      expect(identity.active, isNull);
      // The login form posts back to a login URL; its candidate must survive.
      expect(identity.pending, 'account-b');
      expect(identity.restored, isNull);
      expect(uploadAborted, isTrue);
    });

    test('logout and timeout abandon a pending account before returning to the portal', () {
      for (final transition in ['logout', 'timeout']) {
        final identity = GakujoLoginIdentity()..submit('account-b', navigation: 3);
        identity.invalidateLoginNavigation(
          'https://gakujo.iess.niigata-u.ac.jp/campusweb/campussquare.do?_eventId=$transition',
          () {},
        );
        expect(identity.confirm(GakujoPortalAuthState.authenticated), isNull);
      }
    });

    test('a login form after the submit drops the candidate; 2FA keeps it', () {
      final identity = GakujoLoginIdentity();
      identity.submit('account-b', navigation: 3);
      identity.invalidateLoginNavigation(
        'https://gakujo.iess.niigata-u.ac.jp/campusweb/login.do',
        () {},
      );
      // A probe of the page the form was submitted from keeps the candidate.
      identity.loginFormShown(probeRevision: identity.revision, navigation: 3);
      expect(identity.pending, 'account-b');
      // A probe that began before a newer submit does not drop it either.
      identity.loginFormShown(probeRevision: identity.revision - 1, navigation: 4);
      expect(identity.pending, 'account-b');
      // The 2FA page shows no login form: it stays pending until the portal.
      identity.challenge();
      expect(identity.pending, 'account-b');
      // The login form again on a later page: the login failed.
      identity.loginFormShown(probeRevision: identity.revision, navigation: 4);
      expect(identity.pending, isNull);
      // Going back to a page still signed in as someone else promotes nothing.
      expect(identity.confirm(GakujoPortalAuthState.authenticated), isNull);
    });

    test('login fields on a generic URL invalidate an active identity', () {
      final identity = GakujoLoginIdentity()..active = 'account-a';
      final state = gakujoPortalAuthStateFromJavaScriptResult({
        'hasLoginFields': true,
        'hasTwoFactorField': false,
        'hasAuthenticatedMarker': false,
      });
      if (isGakujoAuthenticationChallenge(
        authState: state,
        urlLooksLikeLoginOrTimeout: false,
      )) {
        identity.challenge();
      }
      expect(identity.active, isNull);
    });

    test('restored identity waits for an authenticated page and is discarded on login', () {
      final identity = GakujoLoginIdentity()..restored = 'account-a';
      expect(identity.active, isNull);
      expect(identity.confirm(GakujoPortalAuthState.fieldFree), isNull);
      expect(identity.restored, 'account-a');
      expect(identity.confirm(GakujoPortalAuthState.unknown), isNull);
      expect(identity.confirm(GakujoPortalAuthState.authenticated), 'account-a');
      final login = GakujoLoginIdentity()..restored = 'account-a';
      login.challenge();
      expect(login.active, isNull);
      expect(login.confirm(GakujoPortalAuthState.authenticated), isNull);
      expect(
        gakujoPortalAuthStateFromJavaScriptResult({
          'hasLoginFields': false,
          'hasTwoFactorField': false,
          'hasAuthenticatedMarker': false,
        }),
        GakujoPortalAuthState.unknown,
      );
      expect(
        gakujoPortalAuthStateFromJavaScriptResult(null),
        GakujoPortalAuthState.unknown,
      );
    });
  });

  group('native download routing', () {
    test('uses the captured GET path with a suggested name and course estimate',
        () async {
      final requests = <GakujoDownloadRequest>[];
      final messages = <String>[];
      await handleGakujoNativeDownload(
        const GakujoWebViewDownload(
          url: 'https://gakujo.iess.niigata-u.ac.jp/download.do'
              '?fileId=42&_eventId=download',
          resultFilePath: r'C:\Users\student\Downloads\講義資料.pdf',
          mimeType: 'application/pdf',
        ),
        onDownload: requests.add,
        showSnackBar: messages.add,
      );
      final request = requests.single;
      expect(
        request.url,
        'https://gakujo.iess.niigata-u.ac.jp/download.do'
        '?fileId=42&_eventId=download',
      );
      expect(request.method, 'GET');
      expect(request.fileName, '講義資料.pdf');
      // An empty course takes the existing page/course estimation path.
      expect(request.courseName, isEmpty);
      expect(request.formFields, isEmpty);
      expect(messages, isEmpty);
    });

    test('drops the Downloads-folder " (n)" WebView2 adds to the name',
        () async {
      final directory = await Directory.systemTemp.createTemp('mbg-native-');
      addTearDown(() => directory.delete(recursive: true));
      await File('${directory.path}/02.pdf').writeAsBytes([]);
      final requests = <GakujoDownloadRequest>[];
      await handleGakujoNativeDownload(
        GakujoWebViewDownload(
          url:
              'https://gakujo.iess.niigata-u.ac.jp/download.do?_eventId=download',
          resultFilePath: '${directory.path}/02 (1).pdf',
          contentDisposition: 'attachment; filename="02.pdf"',
          mimeType: 'application/pdf',
        ),
        onDownload: requests.add,
        showSnackBar: (_) {},
      );
      expect(requests.single.fileName, '02.pdf');
    });

    test('preserves a genuine numbered name despite an unsuffixed file', () async {
      final directory = await Directory.systemTemp.createTemp('mbg-name-');
      addTearDown(() => directory.delete(recursive: true));
      await File('${directory.path}/Exam.pdf').writeAsBytes([]);
      for (final header in [null, 'attachment; filename="Exam (2026).pdf"']) {
        expect(
          gakujoNativeDownloadSuggestedName(
            '${directory.path}/Exam (2026).pdf',
            contentDisposition: header,
          ),
          'Exam (2026).pdf',
        );
      }
    });

    test('uses the original extended server name before collision renaming', () {
      expect(
        gakujoNativeDownloadSuggestedName(
          '/Downloads/Exam (2026) (1).pdf',
          contentDisposition: "attachment; filename*=UTF-8''Exam%20%282026%29.pdf",
        ),
        'Exam (2026).pdf',
      );
    });

    test('uses MIME metadata when the suggested path is unavailable', () async {
      final requests = <GakujoDownloadRequest>[];
      await handleGakujoNativeDownload(
        const GakujoWebViewDownload(
          url: 'https://gakujo.iess.niigata-u.ac.jp/campussquare.do'
              '?_EVENTID=DOWNLOAD&fileId=42',
          mimeType: 'application/pdf',
        ),
        onDownload: requests.add,
        showSnackBar: (_) => fail('A Gakujo download should be accepted'),
      );
      expect(requests.single.fileName, 'document.pdf');
    });

    for (final suffix in [
      '',
      '?',
      '?fileId=42',
      '?title=Report%20A',
      '?_eventId=confirm',
      '?_eventId=infoDownload',
      '?x_eventId=download',
      '?next=_eventId=download',
      '?_eventId=downloadLater',
      '#section?_eventId=download',
      '?fileId=42#?_eventId=download',
    ]) {
      test('leaves a non-attachment POST download ($suffix) to WebView2',
          () async {
        await handleGakujoNativeDownload(
          GakujoWebViewDownload(
            url: 'https://gakujo.iess.niigata-u.ac.jp/download.do$suffix',
          ),
          onDownload: (_) =>
              fail('A POST response must not be replayed as GET'),
          showSnackBar: (_) => fail('WebView2 displays its download UI'),
        );
      });
    }

    test('native cancellation follows the replayability guard', () {
      final source = File(
        'third_party/webview_flutter_windows/windows/webview.cc',
      ).readAsStringSync();
      final handler = source.substring(
        source.indexOf('webview24->add_DownloadStarting('),
      );
      final guard = handler.indexOf('!util::IsReplayableGakujoDownload(url)');
      expect(guard, greaterThan(0));
      final fallback = handler.indexOf('return S_OK;', guard);
      expect(handler, contains('args->put_Cancel(FALSE)'));
      expect(handler, contains('args->put_Handled(FALSE)'));
      expect(handler.indexOf('args->put_Cancel(FALSE)'), lessThan(guard));
      expect(handler.indexOf('args->put_Handled(FALSE)'), lessThan(guard));
      expect(handler.indexOf('args->put_Cancel(TRUE)'), greaterThan(fallback));
      expect(handler.indexOf('args->put_Handled(TRUE)'), greaterThan(fallback));
      expect(
          handler.indexOf('download_event_callback_('), greaterThan(fallback));
      expect(
        handler.indexOf('!download_interception_enabled_'),
        inExclusiveRange(0, guard),
      );
      expect(
        File('third_party/webview_flutter_windows/windows/webview.h')
            .readAsStringSync(),
        contains('bool download_interception_enabled_ = false;'),
      );
    });

    test('native feature updates run even when page scripts cannot run', () {
      final source = File('lib/src/gakujo_web_app.dart').readAsStringSync();
      final runtime = source.substring(
        source.indexOf('Future<void> _applyFeatureFlagRuntimeState('),
        source.indexOf('Future<void> _applyChangedRuntimeFeatureFlags('),
      );
      expect(
        runtime.indexOf('.setDownloadInterceptionEnabled(enabled)'),
        inExclusiveRange(0, runtime.indexOf('if (!_canRunPageScripts)')),
      );
      final startup = source.substring(
        source.indexOf('Future<void> _loadInitialPage()'),
        source.indexOf('Future<void> _handleDeadlineNotificationTapped('),
      );
      expect(startup, contains('downloadInterceptionEnabled: false'));
      expect(
        startup.indexOf('GakujoFeatureFlag.downloadCapture'),
        inExclusiveRange(startup.indexOf('await _loadAppSettings()'),
            startup.indexOf('await _controller.loadUrl(')),
      );
      final downloads =
          File('lib/src/gakujo_web_app_downloads.dart').readAsStringSync();
      final handler = downloads.substring(
        downloads.indexOf('Future<void> _handleNativeDownload('),
        downloads.indexOf('Future<void> _handleDownloadMessage('),
      );
      expect(
        handler.indexOf('GakujoFeatureFlag.downloadCapture'),
        inExclusiveRange(
            0, handler.indexOf('await handleGakujoNativeDownload(')),
      );
    });

    for (final url in [
      'https://example.com/file.pdf',
      'https://www.niigata-u.ac.jp/file.pdf',
      'http://gakujo.iess.niigata-u.ac.jp/file.pdf',
      'https://gakujo.iess.niigata-u.ac.jp.example.com/file.pdf',
      'https://user@gakujo.iess.niigata-u.ac.jp/file.pdf',
      'https://gakujo.iess.niigata-u.ac.jp:8443/file.pdf',
      'file:///android_asset/qa/file.pdf',
      '',
      'https://[invalid',
    ]) {
      test('blocks a native download from $url', () async {
        final messages = <String>[];
        await handleGakujoNativeDownload(
          GakujoWebViewDownload(url: url),
          onDownload: (_) => fail('Blocked downloads must not be fetched'),
          showSnackBar: messages.add,
        );
        expect(messages, ['学務情報システム以外のダウンロードをブロックしました']);
      });
    }

    for (final url in [
      'blob:https://gakujo.iess.niigata-u.ac.jp/id',
      'blob:https://example.com/id',
      'data:application/pdf;base64,JVBERg==',
    ]) {
      test('explains why $url cannot be refetched', () async {
        final messages = <String>[];
        await handleGakujoNativeDownload(
          GakujoWebViewDownload(url: url),
          onDownload: (_) => fail('Blob/data downloads cannot be refetched'),
          showSnackBar: messages.add,
        );
        expect(messages, ['このファイルは保存できませんでした']);
      });
    }
  });

  group('JavaScript channel origin guard', () {
    for (final channel in [
      GakujoDownloadCaptureScript.channelName,
      LoginAutofillAssistScript.channelName,
      GakujoUploadCompressionLibraries.channelName,
      GakujoMessageStarScript.channelName,
      DesktopPageZoomScript.channelName,
    ]) {
      test('$channel trusts the current page rather than the payload URL',
          () async {
        const payload =
            '{"url":"https://gakujo.iess.niigata-u.ac.jp/private.pdf"}';
        final handled = <String>[];
        for (final url in [
          null,
          '',
          'about:blank',
          'file:///android_asset/qa/two_factor.html',
          'https://www.niigata-u.ac.jp/',
          'https://accounts.google.com/',
          'https://docs.google.com/',
          'https://univcoop.jp/',
          'http://gakujo.iess.niigata-u.ac.jp/',
          'https://gakujo.iess.niigata-u.ac.jp:8443/',
          'https://user@gakujo.iess.niigata-u.ac.jp/',
          'https://gakujo.iess.niigata-u.ac.jp.example.com/',
        ]) {
          await handleGakujoJavaScriptMessage(
            currentUrl: url,
            channelName: channel,
            message: payload,
            onMessageReceived: handled.add,
          );
          expect(handled, isEmpty, reason: '$channel on $url');
        }
        await handleGakujoJavaScriptMessage(
          currentUrl:
              'https://gakujo.iess.niigata-u.ac.jp/campusweb/campusportal.do',
          channelName: channel,
          message: payload,
          onMessageReceived: handled.add,
        );
        expect(handled, [payload]);
      });

      test('$channel accepts an internal blank page only after Gakujo',
          () async {
        final handled = <String>[];
        for (final lastAllowed in [
          null,
          'https://example.com/',
          'http://gakujo.iess.niigata-u.ac.jp/',
          'https://gakujo.iess.niigata-u.ac.jp/campusweb/campusportal.do',
        ]) {
          await handleGakujoJavaScriptMessage(
            currentUrl: 'about:blank',
            lastAllowedUrl: lastAllowed,
            channelName: channel,
            message: 'download or zoom response',
            onMessageReceived: handled.add,
          );
        }
        expect(handled, ['download or zoom response']);
        await handleGakujoJavaScriptMessage(
          currentUrl: 'https://example.com/',
          lastAllowedUrl: 'https://gakujo.iess.niigata-u.ac.jp/',
          channelName: channel,
          message: 'untrusted response',
          onMessageReceived: handled.add,
        );
        expect(handled, ['download or zoom response']);
      });
    }
  });

  group('pending message navigation ownership', () {
    const target =
        'https://gakujo.iess.niigata-u.ac.jp/campusweb/campussquare.do';
    const other =
        'https://gakujo.iess.niigata-u.ac.jp/campusweb/report/list.do';

    test('portal iframe navigation preserves the pending message open', () {
      final navigation = GakujoMessageOpenNavigation()..record(target, 7);
      const iframe = GakujoNavigationRequest(
        url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/campusportal.do',
        isMainFrame: false,
      );
      expect(navigation.shouldCancelFor(iframe, 7), isFalse);
      expect(navigation.consume(target, 7), isTrue);
      navigation.record(target, 8);
      expect(
        navigation.shouldCancelFor(
          GakujoNavigationRequest(url: iframe.url, isMainFrame: true),
          8,
        ),
        isTrue,
      );
    });

    test('only the recorded app navigation can consume its page start', () {
      final navigation = GakujoMessageOpenNavigation()..record(target, 7);
      expect(navigation.owns(target, 7), isTrue);
      expect(navigation.consume(target, 7), isTrue);
      expect(navigation.owns(target, 7), isFalse);
      expect(navigation.consume(other, 8), isFalse);
      expect(navigation.consume(target, 8), isFalse);
    });

    test('an ordinary link invalidates an uncompleted app navigation', () {
      final navigation = GakujoMessageOpenNavigation()..record(target, 7);
      expect(navigation.owns(other, 7), isFalse);
      expect(navigation.consume(other, 7), isFalse);
      expect(navigation.consume(target, 7), isFalse);
    });

    test('reload and history revisions invalidate the old navigation', () {
      final navigation = GakujoMessageOpenNavigation()..record(target, 7);
      expect(navigation.consume(target, 8), isFalse);
    });

    test('the post-login restore records a new app navigation', () {
      final navigation = GakujoMessageOpenNavigation()..record(target, 7);
      expect(navigation.consume(target, 7), isTrue);
      navigation.record(null, 8); // The app's autofill submits the login form.
      expect(navigation.consume(other, 8), isTrue);
      expect(navigation.owns(other, 8), isFalse);
      navigation.record(target, 9);
      expect(navigation.consume(target, 9), isTrue);
      expect(navigation.consume(other, 10), isFalse);
    });
  });

  group('resource error status and recovery', () {
    void checkError(
      GakujoWebResourceError error, {
      required List<String> expectedStatuses,
      int offlineAutoReloads = 0,
      int expectedRetries = 0,
    }) {
      final statuses = <String>[];
      var retries = 0;
      handleGakujoWebResourceError(
        error,
        offlineAutoReloads: offlineAutoReloads,
        setStatus: statuses.add,
        startOfflineRetry: () => retries++,
      );
      expect(statuses, expectedStatuses);
      expect(retries, expectedRetries);
    }

    test('an offline iframe shows manual recovery without starting a retry',
        () {
      for (final reloads in [0, 3]) {
        checkError(
          const GakujoWebResourceError(
            description: 'iframe offline',
            isForMainFrame: false,
            isConnectivityError: true,
          ),
          offlineAutoReloads: reloads,
          expectedStatuses: ['オフライン'],
        );
      }
    });

    test('other sub-resource errors leave the visible status unchanged', () {
      checkError(
        const GakujoWebResourceError(
          description: 'blocked image',
          isForMainFrame: false,
        ),
        expectedStatuses: [],
      );
    });

    test('main-frame connectivity errors retain automatic recovery and cap',
        () {
      const error = GakujoWebResourceError(
        description: 'main frame offline',
        isConnectivityError: true,
      );
      checkError(
        error,
        expectedStatuses: ['オフライン · 接続後に自動で再読み込み'],
        expectedRetries: 1,
      );
      checkError(
        error,
        offlineAutoReloads: 3,
        expectedStatuses: ['オフライン'],
      );
    });

    test('other main-frame errors retain their error status', () {
      checkError(
        const GakujoWebResourceError(description: 'certificate failure'),
        expectedStatuses: ['ページを読み込めません'],
      );
    });

    test('the renderer recovery limit appears in status without offline retry',
        () {
      checkError(
        const GakujoWebResourceError(
          description: '表示が繰り返し停止しました',
          isRendererRecoveryStopped: true,
        ),
        expectedStatuses: [
          '表示が繰り返し停止しました',
        ],
      );
    });
  });

  group('message notification links', () {
    const messageUrl =
        'https://gakujo.iess.niigata-u.ac.jp/campusweb/campussquare.do'
        '?_flowId=KJW0001100-flow&keijitype=4&genrecd=406&seqNo=174198';

    test('extracts the message identity from a stable notification link', () {
      expect(
        gakujoMessageTargetFromUrl(messageUrl),
        (keijitype: '4', genrecd: '406', seqNo: '174198'),
      );
    });

    test('rejects a link without seqNo', () {
      expect(
        gakujoMessageTargetFromUrl(
            messageUrl.replaceFirst('&seqNo=174198', '')),
        isNull,
      );
    });

    for (final parameter in ['keijitype=4', 'genrecd=406', 'seqNo=174198']) {
      test('rejects non-numeric $parameter', () {
        expect(
          gakujoMessageTargetFromUrl(
            messageUrl.replaceFirst(parameter, '${parameter}x'),
          ),
          isNull,
        );
      });
    }

    test('rejects another flow', () {
      expect(
        gakujoMessageTargetFromUrl(
          messageUrl.replaceFirst('KJW0001100-flow', 'KJW0001200-flow'),
        ),
        isNull,
      );
    });

    test('rejects another host', () {
      expect(
        gakujoMessageTargetFromUrl(
          messageUrl.replaceFirst('gakujo.iess.niigata-u.ac.jp', 'example.com'),
        ),
        isNull,
      );
    });

    test('rejects another path, insecure URLs and malformed query encoding',
        () {
      for (final url in [
        messageUrl.replaceFirst('campussquare.do', 'campusportal.do'),
        messageUrl.replaceFirst('https:', 'http:'),
        messageUrl.replaceFirst('seqNo=174198', 'seqNo='),
        messageUrl.replaceFirst('seqNo=174198', 'seqNo=%FF'),
      ]) {
        expect(gakujoMessageTargetFromUrl(url), isNull, reason: url);
      }
    });
  });

  group('page-finished redirects', () {
    const portal =
        'https://gakujo.iess.niigata-u.ac.jp/campusweb/campusportal.do';
    const requested = '$portal?page=main&tabId=sd';
    const newer = '$portal?page=main&tabId=kj';

    test('adopts the committed redirect of an unfinished navigation', () {
      expect(
        shouldAdoptGakujoPageFinishedUrl(
          url: portal,
          currentUrl: requested,
          webViewUrl: portal,
          navigationRevision: 1,
          currentNavigationRevision: 1,
          pendingNavigationRevision: 1,
        ),
        isTrue,
      );
    });

    test('ignores an older finish after a newer page has started', () {
      for (final oldUrl in [portal, requested]) {
        expect(
          shouldAdoptGakujoPageFinishedUrl(
            url: oldUrl,
            currentUrl: newer,
            webViewUrl: newer,
            navigationRevision: 2,
            currentNavigationRevision: 2,
            pendingNavigationRevision: 2,
          ),
          isFalse,
          reason: oldUrl,
        );
      }
    });

    test('ignores a URL lookup superseded by a newer navigation', () {
      expect(
        shouldAdoptGakujoPageFinishedUrl(
          url: portal,
          currentUrl: newer,
          webViewUrl: portal,
          navigationRevision: 1,
          currentNavigationRevision: 2,
          pendingNavigationRevision: 2,
        ),
        isFalse,
      );
    });

    test('does not adopt after completion or before the next page starts', () {
      for (final pendingRevision in [null, 1]) {
        expect(
          shouldAdoptGakujoPageFinishedUrl(
            url: portal,
            currentUrl: requested,
            webViewUrl: portal,
            navigationRevision: 2,
            currentNavigationRevision: 2,
            pendingNavigationRevision: pendingRevision,
          ),
          isFalse,
        );
      }
    });

    test('requires a known started URL and a confirmed WebView URL', () {
      for (final urls in [
        (current: null, webView: portal),
        (current: requested, webView: null),
        (current: requested, webView: requested),
      ]) {
        expect(
          shouldAdoptGakujoPageFinishedUrl(
            url: portal,
            currentUrl: urls.current,
            webViewUrl: urls.webView,
            navigationRevision: 1,
            currentNavigationRevision: 1,
            pendingNavigationRevision: 1,
          ),
          isFalse,
        );
      }
    });

    test('leaves matching page-start and page-finish callbacks unchanged', () {
      expect(
        shouldAdoptGakujoPageFinishedUrl(
          url: portal,
          currentUrl: portal,
          webViewUrl: portal,
          navigationRevision: 2,
          currentNavigationRevision: 2,
          pendingNavigationRevision: 2,
        ),
        isFalse,
      );
    });
  });

  group('portal authentication state', () {
    test('the portal probe distinguishes fresh loads from history and cached documents', () async {
      for (final type in ['navigate', 'reload', 'back_forward', 'cached', '']) {
        final result = await _evaluateAuthProbe([], navigation: type);
        expect(result['navigationType'], switch (type) {
          'cached' => 'back_forward',
          '' => 'unknown',
          _ => type,
        });
      }
    });

    group('embedding frames', () {
      const login = [
        {'tag': 'input', 'name': 'userId'},
        {'tag': 'input', 'type': 'password'},
      ];
      const twoFactor = [
        {'tag': 'input', 'name': 'ninshoCode'},
      ];
      const logout = {'tag': 'a', 'text': 'Log out'};

      for (final visibility in ['visible', 'hidden']) {
        test('logout inside a $visibility HTML embed', () async {
          final result = await _evaluateAuthProbe([
            {
              'tag': 'embed',
              'type': 'text/html',
              'visibility': visibility,
              'children': [logout],
            },
          ]);
          expect(
            gakujoPortalAuthStateFromJavaScriptResult(result),
            visibility == 'visible'
                ? GakujoPortalAuthState.authenticated
                : GakujoPortalAuthState.unknown,
          );
        });
      }

      test('hidden login leaves the visible logout marker', () async {
        final result = await _evaluateAuthProbe([
          logout,
          {'tag': 'iframe', 'visibility': 'hidden', 'children': login},
        ]);
        expect(result['hasLoginFields'], isFalse);
        expect(gakujoPortalAuthStateFromJavaScriptResult(result),
            GakujoPortalAuthState.authenticated);
      });

      test('collapsed 2FA leaves the visible logout marker', () async {
        final result = await _evaluateAuthProbe([
          logout,
          {'tag': 'iframe', 'visibility': 'collapse', 'children': twoFactor},
        ]);
        expect(result['hasTwoFactorField'], isFalse);
        expect(gakujoPortalAuthStateFromJavaScriptResult(result),
            GakujoPortalAuthState.authenticated);
      });

      for (final nested in [false, true]) {
        test('hidden logout alone stays unknown (nested: $nested)', () async {
          final result = await _evaluateAuthProbe([
            {
              'tag': 'iframe',
              'visibility': 'hidden',
              'children': [
                if (nested)
                  {'tag': 'iframe', 'visibility': 'visible', 'children': [logout]}
                else
                  logout,
              ],
            },
          ]);
          expect(result['hasAuthenticatedMarker'], isFalse);
          expect(gakujoPortalAuthStateFromJavaScriptResult(result),
              GakujoPortalAuthState.unknown);
        });
      }

      test('selects a visible nested login beside a hidden 2FA frame', () async {
        final result = await _evaluateAuthProbe([
          logout,
          {'tag': 'iframe', 'visibility': 'hidden', 'children': twoFactor},
          {
            'tag': 'iframe',
            'children': [
              {'tag': 'iframe', 'children': login},
            ],
          },
        ]);
        expect(result['hasLoginFields'], isTrue);
        expect(result['hasAuthenticatedMarker'], isTrue);
        expect(gakujoPortalAuthStateFromJavaScriptResult(result),
            GakujoPortalAuthState.login);
      });
    });

    test('detects login fields when name and id repeat the same userId',
        () async {
      final result = await _evaluateAuthProbe([
        {
          'tag': 'input',
          'type': 'text',
          'name': 'userId',
          'id': 'userId',
        },
        {
          'tag': 'input',
          'type': 'password',
          'name': 'password',
          'id': 'password',
        },
      ]);

      expect(result['hasLoginFields'], isTrue, reason: jsonEncode(result));
      expect(
        gakujoPortalAuthStateFromJavaScriptResult(result),
        GakujoPortalAuthState.login,
      );
    });

    test('does not treat an authenticated password change form as login',
        () async {
      final result = await _evaluateAuthProbe([
        {'tag': 'input', 'type': 'text', 'name': 'userId'},
        {'tag': 'input', 'type': 'password', 'name': 'currentPassword'},
        {'tag': 'input', 'type': 'password', 'name': 'newPassword'},
        {'tag': 'button', 'type': 'submit', 'text': '変更'},
        {'tag': 'ul', 'id': 'logout', 'text': 'ログアウト'},
      ]);

      expect(result['hasLoginFields'], isFalse);
      expect(result['hasAuthenticatedMarker'], isTrue);
      expect(
        gakujoPortalAuthStateFromJavaScriptResult(result),
        GakujoPortalAuthState.authenticated,
      );
    });

    test('detects 2FA and authenticated DOM markers', () async {
      final twoFactor = await _evaluateAuthProbe([
        {
          'tag': 'input',
          'type': 'password',
          'name': 'ninshoCode',
          'id': 'ninshoCode',
        },
      ]);
      final authenticated = await _evaluateAuthProbe([
        {'tag': 'button', 'text': 'ログアウト'},
      ]);

      expect(
        gakujoPortalAuthStateFromJavaScriptResult(twoFactor),
        GakujoPortalAuthState.twoFactor,
      );
      expect(
        gakujoPortalAuthStateFromJavaScriptResult(authenticated),
        GakujoPortalAuthState.authenticated,
      );
    });

    test('detects the PC portal logout list', () async {
      // <ul id="logout"><li><img alt=""></li><li><span>ログアウト</span></li></ul>
      final portal = await _evaluateAuthProbe([
        {'tag': 'img', 'alt': ''},
        {'tag': 'ul', 'id': 'logout', 'text': 'ログアウト'},
      ]);
      final strayText = await _evaluateAuthProbe([
        {'tag': 'span', 'text': 'ログアウト'},
      ]);

      expect(
        gakujoPortalAuthStateFromJavaScriptResult(portal),
        GakujoPortalAuthState.authenticated,
      );
      expect(
        gakujoPortalAuthStateFromJavaScriptResult(strayText),
        GakujoPortalAuthState.unknown,
      );
    });

    test('ignores logout text in a text input', () async {
      final result = await _evaluateAuthProbe([
        {'tag': 'input', 'type': 'text', 'value': 'ログアウト'},
      ]);
      expect(result['hasAuthenticatedMarker'], isFalse);
    });

    test('recognizes a logout control with role=button', () async {
      final result = await _evaluateAuthProbe([
        {'tag': 'div', 'role': 'button', 'tabindex': '0', 'text': 'ログアウト'},
      ]);
      expect(result['hasAuthenticatedMarker'], isTrue);
    });

    test('ignores logout help with role=link', () async {
      final result = await _evaluateAuthProbe([
        {'tag': 'div', 'role': 'link', 'tabindex': '0', 'text': 'ログアウト方法'},
      ]);
      expect(result['hasAuthenticatedMarker'], isFalse);
    });

    test('ignores hidden authenticated controls', () async {
      final hiddenLogout = await _evaluateAuthProbe([
        {'tag': 'button', 'text': 'ログアウト', 'display': 'none'},
      ]);

      expect(hiddenLogout['hasAuthenticatedMarker'], isFalse);
      expect(
        gakujoPortalAuthStateFromJavaScriptResult(hiddenLogout),
        GakujoPortalAuthState.unknown,
      );
    });

    test('restores the protected page once after login and 2FA', () {
      const protectedUrl =
          'https://gakujo.iess.niigata-u.ac.jp/campusweb/report/list.do';
      const dynamicLoginUrl =
          'https://gakujo.iess.niigata-u.ac.jp/campusweb/campussmart.do';
      const authenticatedLandingUrl =
          'https://gakujo.iess.niigata-u.ac.jp/campusweb/campusportal.do';

      String? sessionRecoveryUrl = protectedUrl;
      String? pendingRestoreUrl;
      var restoreAttempted = true;
      var loadCount = 0;

      void observeChallenge(GakujoPortalAuthState authState) {
        if (shouldResetGakujoLoginRestoreAttempt(
          authState: authState,
          urlLooksLikeLoginOrTimeout: false,
          hasRecoveryUrl: sessionRecoveryUrl != null,
        )) {
          pendingRestoreUrl = sessionRecoveryUrl;
          restoreAttempted = false;
        }
      }

      // campussmart.do is also an authenticated portal URL, so the DOM probe
      // must identify the dynamically revealed login form.
      expect(dynamicLoginUrl, isNot(contains('login')));
      observeChallenge(GakujoPortalAuthState.login);
      expect(sessionRecoveryUrl, protectedUrl);
      expect(pendingRestoreUrl, protectedUrl);

      observeChallenge(GakujoPortalAuthState.twoFactor);
      expect(sessionRecoveryUrl, protectedUrl);
      expect(pendingRestoreUrl, protectedUrl);

      sessionRecoveryUrl = authenticatedLandingUrl;
      if (shouldRestorePendingGakujoPage(
        authState: GakujoPortalAuthState.authenticated,
        restoreAttempted: restoreAttempted,
        hasRestoreUrl: pendingRestoreUrl != null,
        currentUrlMatchesRestoreUrl:
            pendingRestoreUrl == authenticatedLandingUrl,
      )) {
        loadCount += 1;
        restoreAttempted = true;
        pendingRestoreUrl = null;
      }
      // A duplicate/stale authenticated callback cannot load it again.
      if (shouldRestorePendingGakujoPage(
        authState: GakujoPortalAuthState.authenticated,
        restoreAttempted: restoreAttempted,
        hasRestoreUrl: pendingRestoreUrl != null,
        currentUrlMatchesRestoreUrl:
            pendingRestoreUrl == authenticatedLandingUrl,
      )) {
        loadCount += 1;
      }

      expect(loadCount, 1);
      expect(pendingRestoreUrl, isNull);
    });

    test('preserves a saved page without requiring stored credentials', () {
      const savedUrl =
          'https://gakujo.iess.niigata-u.ac.jp/campusweb/report/list.do';

      expect(
        gakujoInitialPendingRestoreUrl(
          pendingNotificationUrl: null,
          savedUrl: savedUrl,
        ),
        savedUrl,
      );
    });

    test('notification target is reserved during an existing login challenge',
        () {
      const target =
          'https://gakujo.iess.niigata-u.ac.jp/campusweb/campussquare.do?_eventId=reportList';
      expect(
        gakujoNotificationRestoreTarget(target, debugAllowed: false),
        target,
      );
      expect(
        gakujoNotificationRestoreTarget(
          'https://gakujo.iess.niigata-u.ac.jp/campusweb/login.do',
          debugAllowed: false,
        ),
        isNull,
      );
      expect(
        selectGakujoSessionRecoveryUrl(
          navigationCandidateUrl: target,
          authenticatedUrl:
              'https://gakujo.iess.niigata-u.ac.jp/campusweb/campusportal.do',
          pendingRestoreUrl: target,
        ),
        target,
      );
      expect(
        selectGakujoSessionRecoveryUrl(
          navigationCandidateUrl: null,
          authenticatedUrl:
              'https://gakujo.iess.niigata-u.ac.jp/campusweb/message/list.do',
          pendingRestoreUrl: target,
        ),
        target,
        reason: 'a same-URL login challenge must not discard notification B',
      );
    });

    test('consumes a pending target already reached by authentication', () {
      const target =
          'https://gakujo.iess.niigata-u.ac.jp/campusweb/report/list.do';

      expect(
        shouldConsumePendingGakujoPage(
          authState: GakujoPortalAuthState.authenticated,
          currentUrl: target,
          restoreUrl: target,
        ),
        isTrue,
      );
      expect(
        shouldConsumePendingGakujoPage(
          authState: GakujoPortalAuthState.login,
          currentUrl: target,
          restoreUrl: target,
        ),
        isFalse,
      );
    });

    test('freezes protected navigation B ahead of login shell redirects', () {
      const authenticatedA =
          'https://gakujo.iess.niigata-u.ac.jp/campusweb/message/list.do';
      const requestedB =
          'https://gakujo.iess.niigata-u.ac.jp/campusweb/report/list.do';
      const sharedLoginShell =
          'https://gakujo.iess.niigata-u.ac.jp/campusweb/campussmart.do';

      expect(
        isGakujoNavigationRecoveryCandidateUrl(
          requestedB,
          debugAllowed: false,
        ),
        isTrue,
      );
      expect(
        isGakujoNavigationRecoveryCandidateUrl(
          sharedLoginShell,
          debugAllowed: false,
        ),
        isFalse,
      );
      expect(
        selectGakujoSessionRecoveryUrl(
          navigationCandidateUrl: requestedB,
          authenticatedUrl: authenticatedA,
          pendingRestoreUrl: null,
        ),
        requestedB,
      );

      final challengeAtCandidate = usableGakujoNavigationCandidateForChallenge(
        navigationCandidateUrl: requestedB,
        challengeUrl: requestedB,
      );
      expect(challengeAtCandidate, requestedB);
      expect(
        selectGakujoSessionRecoveryUrl(
          navigationCandidateUrl: challengeAtCandidate,
          authenticatedUrl: authenticatedA,
          pendingRestoreUrl: null,
        ),
        requestedB,
      );
    });

    test('failed destinations are marked while login failures retain recovery',
        () {
      const portal =
          'https://gakujo.iess.niigata-u.ac.jp/campusweb/campusportal.do';
      const messages = '$portal?page=main&tabId=kj';
      const reports = '$portal?page=main&tabId=en';
      const schedule = '$portal?page=main&tabId=sch';
      const connectivityError = GakujoWebResourceError(
        description: 'timeout',
        isConnectivityError: true,
      );
      final candidate = captureGakujoNavigationRecoveryCandidate(
        url: reports,
        currentUrl: messages,
        authenticatedUrl: messages,
        navigationCandidateUrl: null,
      );
      expect(candidate, reports);
      final afterFailure = gakujoNavigationRecoveryCandidateAfterError(
        connectivityError,
        navigationCandidateUrl: candidate,
        navigationUrl: reports,
      );
      expect(afterFailure, isTrue);
      // The failed page may already be visible when a new link is followed.
      expect(
        captureGakujoNavigationRecoveryCandidate(
          url: schedule,
          currentUrl: reports,
          authenticatedUrl: messages,
          navigationCandidateUrl: candidate,
          navigationCandidateFailed: afterFailure,
        ),
        schedule,
      );
      for (final url in [portal, '$portal?_eventId=login']) {
        expect(
          gakujoNavigationRecoveryCandidateAfterError(
            connectivityError,
            navigationCandidateUrl: candidate,
            navigationUrl: url,
          ),
          isFalse,
        );
      }
      for (final error in [
        const GakujoWebResourceError(description: 'authentication failed'),
        const GakujoWebResourceError(
          description: 'iframe timeout',
          isForMainFrame: false,
          isConnectivityError: true,
        ),
      ]) {
        expect(
          gakujoNavigationRecoveryCandidateAfterError(
            error,
            navigationCandidateUrl: candidate,
            navigationUrl: reports,
          ),
          isFalse,
        );
      }
    });

    test('offline recovery selects a new destination or retains its retry', () {
      const portal =
          'https://gakujo.iess.niigata-u.ac.jp/campusweb/campusportal.do';
      const authenticatedA = '$portal?page=main&tabId=kj';
      const failedB = '$portal?page=main&tabId=en';
      const requestedC = '$portal?page=main&tabId=sch';
      for (final next in [requestedC, failedB]) {
        final candidate = captureGakujoNavigationRecoveryCandidate(
          url: failedB,
          currentUrl: authenticatedA,
          authenticatedUrl: authenticatedA,
          navigationCandidateUrl: null,
        );
        final failed = gakujoNavigationRecoveryCandidateAfterError(
          const GakujoWebResourceError(
            description: 'offline',
            isConnectivityError: true,
          ),
          navigationCandidateUrl: candidate,
          navigationUrl: failedB,
        );
        expect(failed, isTrue);
        final nextCandidate = captureGakujoNavigationRecoveryCandidate(
          url: next,
          currentUrl: failedB,
          authenticatedUrl: authenticatedA,
          navigationCandidateUrl: candidate,
          navigationCandidateFailed: failed,
        );
        final loginCandidate = captureGakujoNavigationRecoveryCandidate(
          url: '$portal?_eventId=login',
          currentUrl: next,
          authenticatedUrl: authenticatedA,
          navigationCandidateUrl: nextCandidate,
          navigationCandidateFailed: nextCandidate == candidate && failed,
        );
        expect(
          selectGakujoSessionRecoveryUrl(
            navigationCandidateUrl: loginCandidate,
            authenticatedUrl: authenticatedA,
            pendingRestoreUrl: null,
          ),
          next,
        );
      }
    });

    test('failed retries retain their target across matrix-parameter shells',
        () {
      const base = 'https://gakujo.iess.niigata-u.ac.jp/campusweb/';
      const messages = '${base}campusportal.do?page=main&tabId=kj';
      const reports = '${base}campusportal.do?page=main&tabId=en';
      final failed = gakujoNavigationRecoveryCandidateAfterError(
        const GakujoWebResourceError(
          description: 'offline',
          isConnectivityError: true,
        ),
        navigationCandidateUrl: reports,
        navigationUrl: reports,
      );
      expect(failed, isTrue);
      for (final shell in [
        '${base}campusportal.do;jsessionid=X',
        '${base}campusportal.do;jsessionid=X?page=main',
        '${base}campussmart.do;jsessionid=X',
      ]) {
        expect(
          captureGakujoNavigationRecoveryCandidate(
            url: shell,
            currentUrl: reports,
            authenticatedUrl: messages,
            navigationCandidateUrl: reports,
            navigationCandidateFailed: failed,
          ),
          reports,
          reason: shell,
        );
      }
      expect(
        captureGakujoNavigationRecoveryCandidate(
          url: '${base}campusportal.do;jsessionid=X?page=main&tabId=sch',
          currentUrl: reports,
          authenticatedUrl: messages,
          navigationCandidateUrl: reports,
          navigationCandidateFailed: failed,
        ),
        '${base}campusportal.do;jsessionid=X?page=main&tabId=sch',
      );
    });

    test('retains requested tabs across redirect callback patterns and 2FA',
        () {
      const portal =
          'https://gakujo.iess.niigata-u.ac.jp/campusweb/campusportal.do';
      const messages = '$portal?page=main&tabId=kj';
      const reports = '$portal?page=main&tabId=en';
      const home = '$portal?page=main';
      String? currentUrl;
      String? authenticatedUrl;
      String? candidate;
      String? pending;
      var navigationRevision = 0;
      int? pendingNavigationRevision;
      var restoreAttempted = true;
      final restored = <String>[];

      void navigationStarting(String url) {
        candidate = captureGakujoNavigationRecoveryCandidate(
          url: url,
          currentUrl: currentUrl,
          authenticatedUrl: authenticatedUrl,
          navigationCandidateUrl: candidate,
        );
      }

      void pageStarted(String url) {
        navigationStarting(url);
        navigationRevision += 1;
        pendingNavigationRevision = navigationRevision;
        currentUrl = url;
      }

      void pageFinished(String url, GakujoPortalAuthState authState) {
        if (shouldAdoptGakujoPageFinishedUrl(
          url: url,
          currentUrl: currentUrl,
          webViewUrl: url,
          navigationRevision: navigationRevision,
          currentNavigationRevision: navigationRevision,
          pendingNavigationRevision: pendingNavigationRevision,
        )) {
          currentUrl = url;
        }
        expect(currentUrl, url);
        pendingNavigationRevision = null;
        final looksLikeLogin = AllowedWebOrigins.isLoginOrTimeoutPage(url);
        if (isGakujoAuthenticationChallenge(
          authState: authState,
          urlLooksLikeLoginOrTimeout: looksLikeLogin,
        )) {
          final recovery = selectGakujoSessionRecoveryUrl(
            navigationCandidateUrl: usableGakujoNavigationCandidateForChallenge(
              navigationCandidateUrl: candidate,
              challengeUrl: url,
            ),
            authenticatedUrl: authenticatedUrl,
            pendingRestoreUrl: pending,
          );
          if (shouldResetGakujoLoginRestoreAttempt(
            authState: authState,
            urlLooksLikeLoginOrTimeout: looksLikeLogin,
            hasRecoveryUrl: recovery != null,
          )) {
            pending = recovery;
            restoreAttempted = false;
          }
        }
        if (authState == GakujoPortalAuthState.authenticated) {
          authenticatedUrl = selectGakujoSessionRecoveryUrl(
            navigationCandidateUrl: url,
            authenticatedUrl: authenticatedUrl,
            pendingRestoreUrl: null,
          );
          candidate = null;
        }
        if (shouldConsumePendingGakujoPage(
          authState: authState,
          currentUrl: url,
          restoreUrl: pending,
        )) {
          pending = null;
        } else if (shouldRestorePendingGakujoPage(
          authState: authState,
          restoreAttempted: restoreAttempted,
          hasRestoreUrl: pending != null,
          currentUrlMatchesRestoreUrl: url == pending,
        )) {
          restored.add(pending!);
          restoreAttempted = true;
          pending = null;
        }
      }

      pageStarted(messages);
      pageFinished(messages, GakujoPortalAuthState.authenticated);

      // JSESSIONID expires. NavigationStarting sees the tab's GET, but the
      // 302 means SourceChanged/onPageStarted sees only the login shell.
      navigationStarting(reports);
      expect(candidate, reports);
      pageStarted(portal);
      pageFinished(portal, GakujoPortalAuthState.login);
      expect(pending, reports);
      expect(authenticatedUrl, messages);

      // The autofill challenge message uses the same selection as the DOM
      // challenge handler, before submitting the login form.
      expect(
        selectGakujoSessionRecoveryUrl(
          navigationCandidateUrl: candidate,
          authenticatedUrl: authenticatedUrl,
          pendingRestoreUrl: pending,
        ),
        reports,
      );
      navigationStarting(portal); // Login POST, then 2FA at the same shell.
      pageFinished(portal, GakujoPortalAuthState.twoFactor);
      expect(candidate, reports);
      expect(pending, reports);
      expect(restored, isEmpty);

      navigationStarting(home); // 2FA POST result without a tab.
      pageStarted(home);
      pageFinished(home, GakujoPortalAuthState.authenticated);
      expect(authenticatedUrl, home);
      expect(candidate, isNull);
      expect(restored, [reports]);

      pageStarted(reports);
      pageFinished(reports, GakujoPortalAuthState.authenticated);
      pageFinished(reports, GakujoPortalAuthState.authenticated);
      expect(authenticatedUrl, reports);
      expect(pending, isNull);
      expect(restored, [reports]);

      // A completed authenticated page releases the candidate for the next tab.
      const schedule = '$portal?page=main&tabId=sd';
      navigationStarting(schedule);
      expect(candidate, schedule);

      // WKWebView starts at the requested tab and only finishes at the shell.
      pageStarted(schedule);
      pageFinished(portal, GakujoPortalAuthState.login);
      expect(currentUrl, portal);
      expect(candidate, schedule);
      expect(pending, schedule);
      pageFinished(portal, GakujoPortalAuthState.twoFactor);
      expect(pending, schedule);
      pageStarted(home);
      pageFinished(home, GakujoPortalAuthState.authenticated);
      expect(restored, [reports, schedule]);
      pageStarted(schedule);
      pageFinished(schedule, GakujoPortalAuthState.authenticated);
      expect(authenticatedUrl, schedule);
      expect(pending, isNull);
      expect(restored, [reports, schedule]);
    });

    test('login shells cannot be captured or replace a frozen tab', () {
      const portal =
          'https://gakujo.iess.niigata-u.ac.jp/campusweb/campusportal.do';
      const messages = '$portal?page=main&tabId=kj';
      const reports = '$portal?page=main&tabId=en';
      expect(
        captureGakujoNavigationRecoveryCandidate(
          url: '$portal?page=main&tabId=sch',
          currentUrl: messages,
          authenticatedUrl: messages,
          navigationCandidateUrl: reports,
        ),
        reports,
        reason: 'an in-flight destination must not overwrite the first request',
      );
      for (final url in [
        portal,
        '$portal?page=main',
        '$portal?locale=ja_JP',
        '$portal?page=main&tabId=',
        'https://gakujo.iess.niigata-u.ac.jp/campusweb/campussmart.do',
      ]) {
        expect(
          isGakujoNavigationRecoveryCandidateUrl(url, debugAllowed: false),
          isFalse,
          reason: url,
        );
        expect(
          usableGakujoNavigationCandidateForChallenge(
            navigationCandidateUrl: url,
            challengeUrl: url,
          ),
          isNull,
          reason: url,
        );
        expect(
          captureGakujoNavigationRecoveryCandidate(
            url: url,
            currentUrl: messages,
            authenticatedUrl: messages,
            navigationCandidateUrl: null,
          ),
          isNull,
          reason: url,
        );
        expect(
          captureGakujoNavigationRecoveryCandidate(
            url: url,
            currentUrl: messages,
            authenticatedUrl: messages,
            navigationCandidateUrl: reports,
          ),
          reports,
          reason: url,
        );
      }
    });

    test(
        'downloads and attachments never become navigation recovery candidates',
        () {
      const base = 'https://gakujo.iess.niigata-u.ac.jp/campusweb/';
      const durable = '${base}campusportal.do?page=main&tabId=en';
      for (final destination in [
        'download.do?fileId=42',
        'campussquare.do?_eventId=download&fileId=42',
        'campussquare.do?_EVENTID=%64ownload&fileId=42',
        'campussquare.do?_flowId=SDW-filerefer-flow&fileId=42',
        'campussquare.do?_FLOWID=sdw-filerefer-flow&FILEID=42',
        'campusportal.do?page=main&tabId=en&_eventId=infoDownLoad',
        for (final extension in [
          'pdf',
          'doc',
          'docx',
          'xls',
          'xlsx',
          'ppt',
          'pptx',
          'zip',
          'csv',
          'txt',
          'png',
          'jpg',
          'jpeg',
        ])
          'files/attachment.$extension?fileId=42',
        'files/attachment.PDF;jsessionid=X',
      ]) {
        final url = '$base$destination';
        expect(
          isGakujoNavigationRecoveryCandidateUrl(url, debugAllowed: false),
          isFalse,
          reason: url,
        );
        expect(
          captureGakujoNavigationRecoveryCandidate(
            url: url,
            currentUrl: durable,
            authenticatedUrl: durable,
            navigationCandidateUrl: null,
          ),
          isNull,
          reason: url,
        );
        expect(
          captureGakujoNavigationRecoveryCandidate(
            url: url,
            currentUrl: durable,
            authenticatedUrl: durable,
            navigationCandidateUrl: durable,
            navigationCandidateFailed: true,
          ),
          durable,
          reason: url,
        );
      }
      for (final destination in [
        'report/list.do',
        'campussquare.do?fileId=42',
        'campussquare.do?_flowId=SDW-filerefer-flow',
        'campussquare.do?_flowId=SDW-filerefer-flow&fileId=',
      ]) {
        expect(
          isGakujoNavigationRecoveryCandidateUrl('$base$destination',
              debugAllowed: false),
          isTrue,
          reason: destination,
        );
      }
    });

    test('flow-key pages never replace the previous durable recovery URL', () {
      const durable =
          'https://gakujo.iess.niigata-u.ac.jp/campusweb/campusportal.do'
          '?page=main&tabId=en';
      for (final query in [
        '_flowExecutionKey=e1s2',
        '_FLOWEXECUTIONKEY=e1s2&_eventId=confirm',
        '%5FflowExecutionKey=e1s2',
        '_flowExecutionKey',
      ]) {
        final flowUrl =
            'https://gakujo.iess.niigata-u.ac.jp/campusweb/campussquare.do?$query';
        expect(
          captureGakujoNavigationRecoveryCandidate(
            url: flowUrl,
            currentUrl: durable,
            authenticatedUrl: durable,
            navigationCandidateUrl: null,
          ),
          isNull,
        );
        expect(
          captureGakujoNavigationRecoveryCandidate(
            url: flowUrl,
            currentUrl: durable,
            authenticatedUrl: durable,
            navigationCandidateUrl: durable,
          ),
          durable,
        );
        expect(
          usableGakujoNavigationCandidateForChallenge(
            navigationCandidateUrl: flowUrl,
            challengeUrl: flowUrl,
          ),
          isNull,
        );
        expect(
          selectGakujoSessionRecoveryUrl(
            navigationCandidateUrl: flowUrl,
            pendingRestoreUrl: flowUrl,
            authenticatedUrl: durable,
          ),
          durable,
        );
        expect(
          selectGakujoSessionRecoveryUrl(
            navigationCandidateUrl: null,
            pendingRestoreUrl: null,
            authenticatedUrl: flowUrl,
          ),
          isNull,
        );
      }
    });

    test('captures requested tabs from a confirmed authenticated flow page',
        () {
      const base = 'https://gakujo.iess.niigata-u.ac.jp/campusweb/';
      const durable = '${base}campusportal.do?page=main&tabId=en';
      const flowUrl = '${base}campussquare.do?_flowExecutionKey=e1s2';
      const schedule = '${base}campusportal.do?page=main&tabId=sch';
      expect(
        captureGakujoNavigationRecoveryCandidate(
          url: schedule,
          currentUrl: flowUrl,
          authenticatedUrl: durable,
          navigationCandidateUrl: null,
          authenticatedPageUrl: flowUrl,
        ),
        schedule,
      );
    });

    test('unconfirmed flow pages cannot capture requested tabs', () {
      const base = 'https://gakujo.iess.niigata-u.ac.jp/campusweb/';
      const durable = '${base}campusportal.do?page=main&tabId=en';
      const flowUrl = '${base}campussquare.do?_flowExecutionKey=e1s2';
      const schedule = '${base}campusportal.do?page=main&tabId=sch';
      expect(
        captureGakujoNavigationRecoveryCandidate(
          url: schedule,
          currentUrl: flowUrl,
          authenticatedUrl: durable,
          navigationCandidateUrl: null,
        ),
        isNull,
      );
    });

    test('login, logout and timeout challenges cannot become destinations', () {
      const durable =
          'https://gakujo.iess.niigata-u.ac.jp/campusweb/report/list.do';
      for (final page in ['login.do', 'logout.do', 'timeout.do']) {
        final challenge = 'https://gakujo.iess.niigata-u.ac.jp/campusweb/$page';
        expect(
          usableGakujoNavigationCandidateForChallenge(
            navigationCandidateUrl: challenge,
            challengeUrl: challenge,
          ),
          isNull,
        );
        expect(
          selectGakujoSessionRecoveryUrl(
            navigationCandidateUrl: challenge,
            pendingRestoreUrl: challenge,
            authenticatedUrl: durable,
          ),
          durable,
        );
      }
    });

    test('autofill runtime features expose timer teardown scripts', () {
      final login = gakujoRuntimeTeardownScriptForFeature(
        GakujoFeatureFlag.loginAutofill,
      );
      final twoFactor = gakujoRuntimeTeardownScriptForFeature(
        GakujoFeatureFlag.twoFactorAutofill,
      );

      expect(login, contains('__MBG_LOGIN_AUTOFILL_DISABLED'));
      expect(login, contains('clearTimeout'));
      expect(twoFactor, contains('__MBG_2FA_AUTOFILL_DISABLED'));
      expect(twoFactor, contains('clearTimeout'));
    });

    test('authenticated reset clears session and document attempt guards',
        () async {
      expect(
        gakujoPortalAuthStateFromSignals(
          hasLoginFields: true,
          hasTwoFactorField: false,
          hasAuthenticatedMarker: false,
        ),
        GakujoPortalAuthState.login,
      );
      expect(gakujoAuthenticatedSessionResetScript, contains('removeItem'));
      expect(
        gakujoAuthenticatedSessionResetScript,
        contains('MBG_LOGIN_AUTOFILL_ERROR:'),
      );
      expect(
        gakujoAuthenticatedSessionResetScript,
        contains('MBG_LOGIN_AUTOFILL_SUBMIT_COUNT:'),
      );
      expect(
        gakujoAuthenticatedSessionResetScript,
        contains('MBG_LOGIN_AUTOFILL_LAST_CREDENTIAL:'),
      );
      expect(
        gakujoAuthenticatedSessionResetScript,
        contains('MBG_2FA_AUTOFILL_ERROR:'),
      );
      expect(
        gakujoAuthenticatedSessionResetScript,
        contains('MBG_2FA_AUTOFILL_SUBMIT_COUNT:'),
      );
      expect(gakujoAuthenticatedSessionResetScript, isNot(contains('clear()')));
      final reset = await _evaluateAuthenticatedSessionReset();
      expect(reset['hasLoginDocumentGuard'], isFalse);
      expect(reset['hasTwoFactorDocumentGuard'], isFalse);
      expect(
        reset['keys'],
        ['UNRELATED'],
        reason: jsonEncode(reset),
      );
    });
  });

  group('calendar extraction evidence', () {
    test('generic extraction must be broad but official can be nonempty', () {
      final narrow = GakujoCalendarExtraction(
        courses: _coursesForWeekdays([1, 1, 1, 1]),
        termRange: null,
      );
      final broad = GakujoCalendarExtraction(
        courses: _coursesForWeekdays([1, 2, 3, 1]),
        termRange: null,
      );

      expect(isBroadGakujoScheduleExtraction(narrow), isFalse);
      expect(
        isUsableGakujoScheduleExtraction(narrow, isOfficial: false),
        isFalse,
      );
      expect(
        isUsableGakujoScheduleExtraction(narrow, isOfficial: true),
        isTrue,
      );
      expect(
        isUsableGakujoScheduleExtraction(broad, isOfficial: false),
        isTrue,
      );
    });

    test('term range and best course list are retained independently', () {
      final range = GakujoCalendarTermRange(
        start: DateTime(2026, 6, 11),
        end: DateTime(2026, 8, 8),
      );
      final rangeWithOneCourse = GakujoCalendarExtraction(
        courses: _coursesForWeekdays([1]),
        termRange: range,
      );
      final completeWithoutRange = GakujoCalendarExtraction(
        courses: _coursesForWeekdays([1, 2, 3, 4, 5, 1, 2, 3, 4, 5]),
        termRange: null,
      );

      final merged = mergeGakujoScheduleExtractionEvidence(
        rangeWithOneCourse,
        completeWithoutRange,
      );

      expect(merged.courses, hasLength(10));
      expect(merged.termRange, same(range));
      expect(isBroadGakujoScheduleExtraction(merged), isTrue);
    });

    test('winning course evidence keeps its own term range in either order',
        () {
      final firstRange = GakujoCalendarTermRange(
        start: DateTime(2026, 4, 1),
        end: DateTime(2026, 6, 10),
      );
      final secondRange = GakujoCalendarTermRange(
        start: DateTime(2026, 6, 11),
        end: DateTime(2026, 8, 8),
      );
      final narrowFirst = GakujoCalendarExtraction(
        courses: _coursesForWeekdays([1]),
        termRange: firstRange,
      );
      final broadSecond = GakujoCalendarExtraction(
        courses: _coursesForWeekdays([1, 2, 3, 4, 5, 1, 2, 3, 4, 5]),
        termRange: secondRange,
      );

      final broadFirst = mergeGakujoScheduleExtractionEvidence(
        broadSecond,
        narrowFirst,
      );
      final broadCandidate = mergeGakujoScheduleExtractionEvidence(
        narrowFirst,
        broadSecond,
      );

      expect(broadFirst.courses, hasLength(10));
      expect(broadFirst.termRange, same(secondRange));
      expect(broadCandidate.courses, hasLength(10));
      expect(broadCandidate.termRange, same(secondRange));
    });
  });

  group('calendar integration safety', () {
    test('connector waits for restoration before capturing the page', () async {
      final finished = Completer<String?>();
      var listening = false;
      var loadedWhileListening = false;
      var revision = 0;
      int? captured;
      final pending = restoreConnectorPage(
        url: 'home',
        waitForFinish: () {
          listening = true;
          return finished.future;
        },
        load: () async {
          loadedWhileListening = listening;
          revision++;
        },
        isCurrent: () => revision == 2,
      ).then((ok) {
        if (ok) captured = revision;
      });
      await Future<void>.delayed(Duration.zero);
      expect(captured, isNull);
      expect(loadedWhileListening, isTrue);
      revision++; // WebView2 reports navigationStarting after loadUrl returns.
      finished.complete('home');
      await pending;
      expect(captured, 2);
      revision++;
      expect(captured, isNot(revision));
    });

    test('connector rejects missing, replaced and superseded returns', () async {
      for (final result in [null, 'login', 'home']) {
        expect(await restoreConnectorPage(
          url: 'home',
          waitForFinish: () async => result,
          load: () async {},
          isCurrent: () => result != 'home',
        ), isFalse);
      }
    });

    test('calendar validation advances by civil dates', () {
      final next = gakujoCalendarDateAfterDays(DateTime(2026, 10, 31), 1);
      expect(next, DateTime(2026, 11, 1));
      expect(next.hour, 0);
    });

    test('manual calendar identity survives small range corrections', () {
      final original = gakujoManualCalendarUidNamespace(
        termRange: GakujoCalendarTermRange(
          start: DateTime(2026, 6, 11),
          end: DateTime(2026, 8, 8),
        ),
      );
      final corrected = gakujoManualCalendarUidNamespace(
        termRange: GakujoCalendarTermRange(
          start: DateTime(2026, 6, 12),
          end: DateTime(2026, 8, 7),
        ),
      );
      final firstTerm = gakujoManualCalendarUidNamespace(
        termRange: GakujoCalendarTermRange(
          start: DateTime(2026, 4, 8),
          end: DateTime(2026, 6, 8),
        ),
      );

      expect(corrected, original);
      expect(firstTerm, isNot(original));
      expect(original, 'niigata-2026-第2ターム');
      expect(
        gakujoLegacyManualIcsUidNamespace(
          GakujoCalendarTermRange(
            start: DateTime(2026, 6, 11),
            end: DateTime(2026, 8, 8),
          ),
        ),
        'manual-20260611-20260808',
      );
    });

    test('accepts only canonical HTTPS Google host boundaries', () {
      expect(
        isAllowedGakujoGoogleCalendarUrl(
          'https://calendar.google.com/calendar/render',
        ),
        isTrue,
      );
      expect(
        isAllowedGakujoGoogleCalendarUrl(
          'https://calendar.google.com:443/calendar/render',
        ),
        isTrue,
      );
      for (final url in [
        'http://calendar.google.com/calendar/render',
        'https://drive.google.com/calendar/render',
        'https://google.com/calendar/render',
        'https://evilgoogle.com/calendar/render',
        'https://google.com.evil.example/calendar/render',
        'https://google.com@evil.example/calendar/render',
        'https://calendar.google.com:444/calendar/render',
      ]) {
        expect(
          isAllowedGakujoGoogleCalendarUrl(url),
          isFalse,
          reason: url,
        );
      }
    });

    test('ambiguous courses initialize from their own hints only', () {
      const withHints = GakujoCalendarCourse(
        title: '複数ターム授業',
        weekday: 1,
        period: 1,
        courseCode: '260A0001',
        termHint: '第1ターム 第3ターム',
      );
      const withoutHints = GakujoCalendarCourse(
        title: '期間不明授業',
        weekday: 2,
        period: 2,
        courseCode: '260B0001',
      );

      expect(initialGakujoAmbiguousCourseTermSelections(withHints), {1, 3});
      expect(initialGakujoAmbiguousCourseTermSelections(withoutHints), isEmpty);
    });

    test('unselected ambiguous courses are omitted instead of reappearing', () {
      const ambiguous = GakujoCalendarCourse(
        title: '期間不明授業',
        weekday: 1,
        period: 1,
        courseCode: '260A0001',
      );
      const regular = GakujoCalendarCourse(
        title: '第1ターム授業',
        weekday: 2,
        period: 2,
        courseCode: '261B0001',
      );
      final key = GakujoCalendarExport.courseIdentityKey(ambiguous);

      expect(
        applyGakujoAmbiguousCourseTermSelections(
          const [ambiguous, regular],
          const {},
        ),
        [regular],
      );
      expect(
        applyGakujoAmbiguousCourseTermSelections(
          const [ambiguous, regular],
          {key: <int>{}},
        ),
        [regular],
      );
      final selected = applyGakujoAmbiguousCourseTermSelections(
        const [ambiguous, regular],
        {
          key: {4, 2},
        },
      );
      expect(selected, hasLength(2));
      expect(selected.first.termHint, '第2ターム 第4ターム');
    });

    test('native calendar export sends ICS bytes to the iOS picker bridge',
        () async {
      const channel = MethodChannel(
        'net.yoshida.morebettergakujo/downloads',
      );
      MethodCall? capturedCall;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        capturedCall = call;
        return {
          'fileName': 'classes.ics',
          'courseName': '',
          'location': '/picked/classes.ics',
        };
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      final result = await exportGakujoCalendarWithNativePicker(
        ics: 'BEGIN:VCALENDAR\r\nEND:VCALENDAR\r\n',
        fileName: 'classes.ics',
      );

      expect(capturedCall?.method, 'exportDownloadedFile');
      final arguments = capturedCall?.arguments as Map<dynamic, dynamic>;
      expect(arguments['fileName'], 'classes.ics');
      expect(arguments['mimeType'], 'text/calendar');
      expect(arguments['bytes'], isA<Uint8List>());
      expect(
        utf8.decode(arguments['bytes'] as Uint8List),
        'BEGIN:VCALENDAR\r\nEND:VCALENDAR\r\n',
      );
      expect(result, isA<GakujoDownloadResult>());
      expect(result.location, '/picked/classes.ics');
    });
  });

  group('native file export', () {
    const channel = MethodChannel(
      'net.yoshida.morebettergakujo/downloads',
    );

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('sends JSON backup bytes and returns the picked name and location',
        () async {
      const json = '{"version":2,"favorites":[{"title":"情報リテラシー"}]}';
      const fileName = 'morebettergakujo-backup-20261024-0905.json';
      MethodCall? capturedCall;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        capturedCall = call;
        return {
          'fileName': 'my-backup.json',
          'courseName': '',
          'location': '/picked/my-backup.json',
        };
      });

      final result = await exportGakujoFileWithNativePicker(
        bytes: Uint8List.fromList(utf8.encode(json)),
        fileName: fileName,
        mimeType: 'application/json',
      );

      expect(capturedCall?.method, 'exportDownloadedFile');
      final arguments = capturedCall?.arguments as Map<dynamic, dynamic>;
      expect(arguments['fileName'], fileName);
      expect(arguments['mimeType'], 'application/json');
      expect(arguments['bytes'], isA<Uint8List>());
      expect(arguments['bytes'], utf8.encode(json));
      expect(result.fileName, 'my-backup.json');
      expect(result.location, '/picked/my-backup.json');
    });

    test('preserves native picker cancellation for the download error helper',
        () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(code: 'cancelled', message: '保存をキャンセルしました');
      });

      await expectLater(
        exportGakujoFileWithNativePicker(
          bytes: Uint8List.fromList(utf8.encode('{}')),
          fileName: 'backup.json',
          mimeType: 'application/json',
        ),
        throwsA(isA<PlatformException>().having(
          isCancelledDownloadError,
          'is cancelled',
          isTrue,
        )),
      );
    });

    test('preserves native export error codes and messages', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(code: 'export_failed', message: '保存先を開けませんでした');
      });

      await expectLater(
        exportGakujoFileWithNativePicker(
          bytes: Uint8List.fromList(utf8.encode('{}')),
          fileName: 'backup.json',
          mimeType: 'application/json',
        ),
        throwsA(isA<PlatformException>()
            .having((error) => error.code, 'code', 'export_failed')
            .having((error) => error.message, 'message', '保存先を開けませんでした')),
      );
    });
  });

  test(
    'empty default calendar window prompts for a term before reading again',
    () {
      final source = File('lib/src/gakujo_web_app_calendar.dart')
          .readAsStringSync();
      final importFlow = source.substring(
        source.indexOf(
          'final extraction = await _readCalendarScheduleForImport(',
        ),
        source.indexOf('final termRange = resolvedTerm.termRange;'),
      );
      expect(
        importFlow,
        matches(
          RegExp(
            r'if \(extractedCourses\.isEmpty &&\s*'
            r'\(preferredTerm != null \|\| extraction\.termRange != null\)\) \{\s*'
            r'await _showCalendarSourceMissingMessage\([\s\S]*?\);\s*return;\s*\}\s*'
            r'if \(extractedCourses\.isEmpty &&\s*preferredTerm == null &&\s*'
            r'extraction\.termRange == null\) \{\s*'
            r'final authState = await _readPortalAuthState\(\);\s*'
            r'if \(authState == GakujoPortalAuthState\.login \|\|\s*'
            r'authState == GakujoPortalAuthState\.twoFactor\) \{\s*'
            r'reportProblem\(\s*gakujoCalendarSourceMissingMessage\(\s*authState,\s*'
            r"fallback:\s*'取り込める授業がありません。スケジュールページで再試行してください',"
            r'\s*\),\s*\);\s*return;\s*\}\s*\}\s*'
            r'final resolvedTerm = preferredTerm \?\?\s*'
            r'await _resolveCalendarTerm\(\s*extraction: extraction,\s*'
            r'settings: settings,\s*'
            r"manualActionLabel: previewOnly == null \? '書き出し' : '内容を確認',\s*\);\s*"
            r'if \(resolvedTerm == null\) \{\s*cancelled\(\);\s*return;\s*\}\s*'
            r'if \(preferredTerm == null && extraction\.termRange == null\) \{'
            r'[\s\S]*?final rangedExtraction = await _readCalendarScheduleForImport\('
            r'\s*preferredTermRange: resolvedTerm\.termRange,\s*\);',
          ),
        ),
      );
      expect(
        importFlow,
        matches(
          RegExp(
            r'if \(rangedExtraction\.courses\.isEmpty\) \{\s*'
            r'await _showCalendarSourceMissingMessage\(\s*'
            r"'授業を読み込めません。スケジュールページで再試行してください',"
            r'\s*report: reportProblem,'
            r'\s*\);\s*return;\s*\}\s*'
            r'extractedCourses = rangedExtraction\.courses;',
          ),
        ),
      );
    },
  );

  test('calendar term resolution accepts an empty extraction to prompt', () {
    final source = File('lib/src/gakujo_web_app_calendar.dart')
        .readAsStringSync();
    final resolver = source.substring(
      source.indexOf('Future<_ResolvedCalendarTerm?> _resolveCalendarTerm('),
      source.indexOf('GakujoCalendarTermRange _calendarTermRangeForOfficial('),
    );
    expect(resolver, isNot(contains('.courses')));
    expect(
      resolver,
      matches(
        RegExp(
          r'final pageRange = extraction\?\.termRange;\s*'
          r'if \(pageRange == null && !allowManualRange\) \{\s*'
          r'return null;\s*\}\s*'
          r'final termRange = pageRange \?\?\s*await _askCalendarTermRange\(',
        ),
      ),
    );
  });

  test('official export timeout reaches the message and navigation cleanup',
      () {
    final source =
        File('lib/src/gakujo_web_app_calendar.dart').readAsStringSync();
    final fetch = source.substring(
      source.indexOf(
          'Future<_OfficialScheduleExportFetch> _runOfficialScheduleExportFetchScript('),
      source.indexOf('Future<bool> _openOfficialGoogleScheduleIntegration('),
    );
    expect(
      fetch,
      matches(RegExp(
        r'\.runJavaScriptReturningResult\([\s\S]*?'
        r'GakujoCalendarExport\.officialScheduleExportFetchScript\([\s\S]*?'
        r'\)\s*\.timeout\(const Duration\(seconds: 90\)\)',
      )),
    );
    final read = source.substring(
      source.indexOf(
          'Future<GakujoCalendarExtraction?> _readOfficialGoogleScheduleAfterActivation('),
      source.indexOf(
          'Future<GakujoCalendarExtraction?> _readOfficialScheduleExportAfterExecution('),
    );
    expect(
      read,
      matches(RegExp(
        r'on TimeoutException \{\s*_nextPageFinishedCompleter = null;\s*'
        r'rethrow;\s*\} on Object catch',
      )),
    );
    final export = source.substring(
      source.indexOf('Future<void> _exportCurrentScheduleToCalendar('),
      source.indexOf('Future<void> _showCalendarSourceMissingMessage('),
    );
    expect(
      export,
      matches(RegExp(
        r'void reportProblem\(String message\) \{\s*'
        r'if \(previewOnly != null\) throw ConnectorException\(message\);\s*'
        r'_showSnackBar\(message\);\s*\}[\s\S]*?'
        r"on TimeoutException \{\s*reportProblem\('"
        r'学情が応答しません。再試行してください'
        r"'\);\s*\} on Object catch",
      )),
    );
    final dialog = source.substring(
      source.indexOf('Future<void> _showScheduleIntegrationDialog('),
      source.indexOf('_runOfficialGoogleScheduleIntegrationScript({'),
    );
    expect(
      dialog,
      matches(
        RegExp(
          r'dialogRoute = ModalRoute\.of<_ScheduleIntegrationDialogResult>\(\s*'
          r'dialogContext,\s*\);',
        ),
      ),
    );
    expect(
      dialog,
      matches(
        RegExp(
          r'finally \{\s*await dialogRoute\?\.completed;\s*'
          r'controllerToDispose\?\.dispose\(\);\s*'
          r'await _finishPageNavigationOperation\(\);',
        ),
      ),
    );
  });

  test('calendar operation gate rejects a concurrent operation', () {
    final gate = GakujoCalendarOperationGate();

    expect(gate.tryStart(), isTrue);
    expect(gate.isRunning, isTrue);
    expect(gate.tryStart(), isFalse);
    gate.finish();
    expect(gate.tryStart(), isTrue);
  });

  testWidgets('manual term dialog keeps its controllers until route closes',
      (tester) async {
    GakujoCalendarTermRange? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: FilledButton(
              onPressed: () async {
                selected = await showGakujoCalendarTermRangeDialog(
                  context: context,
                  title: 'ターム期間を入力',
                  description: '期間を入力してください',
                  actionLabel: '書き出し',
                  initialDate: DateTime(2026, 6, 1),
                );
              },
              child: const Text('開く'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('開く'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.enterText(find.byType(TextField).at(0), '2026/06/11');
    await tester.enterText(find.byType(TextField).at(1), '2026/08/08');
    await tester.tap(find.text('書き出し'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(selected?.start, DateTime(2026, 6, 11));
    expect(selected?.end, DateTime(2026, 8, 8));
  });
}

List<GakujoCalendarCourse> _coursesForWeekdays(List<int> weekdays) {
  return [
    for (var index = 0; index < weekdays.length; index += 1)
      GakujoCalendarCourse(
        title: '授業${index + 1}',
        weekday: weekdays[index],
        period: (index % 5) + 1,
        courseCode: 'COURSE${index + 1}',
      ),
  ];
}

Future<Map<String, dynamic>> _evaluateAuthProbe(
  List<Map<String, Object>> elements, {
  String navigation = 'navigate',
}) async {
  final result = await Process.run(
      'node',
      [
        'test/support/gakujo_web_app_async_regression_auth_probe_dom_harness.cts',
        gakujoPortalAuthStateProbeScript,
        jsonEncode(elements),
        navigation,
      ],
      stdoutEncoding: utf8,
      stderrEncoding: utf8);
  expect(
    result.exitCode,
    0,
    reason: 'Node JavaScript evaluation failed: ${result.stderr}',
  );
  return jsonDecode(result.stdout as String) as Map<String, dynamic>;
}

Future<Map<String, dynamic>> _evaluateAuthenticatedSessionReset() async {
  final result = await Process.run(
      'node',
      [
        'test/support/gakujo_web_app_async_regression_authenticated_session_reset_harness.cts',
        gakujoAuthenticatedSessionResetScript,
      ],
      stdoutEncoding: utf8,
      stderrEncoding: utf8);
  expect(
    result.exitCode,
    0,
    reason: 'Node JavaScript evaluation failed: ${result.stderr}',
  );
  return jsonDecode(result.stdout as String) as Map<String, dynamic>;
}
