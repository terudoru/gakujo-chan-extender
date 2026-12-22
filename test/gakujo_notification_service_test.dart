import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/gakujo_activity_store.dart';
import 'package:morebettergakujo_flutter/src/gakujo_app_settings.dart';
import 'package:morebettergakujo_flutter/src/gakujo_notification_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('net.yoshida.morebettergakujo/notifications');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('Linux calls the notification permission channel like Windows', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'checkPermission') {
        throw MissingPluginException();
      }
      return true;
    });
    try {
      final service = GakujoNotificationService();
      expect(await service.checkPermission(), isNull);
      expect(await service.requestPermission(), isTrue);
      expect(service.permissionGranted.value, isTrue);
      expect(calls.map((call) => call.method), [
        'checkPermission',
        'requestPermission',
      ]);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  test('requestPermission returns native permission result', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'requestPermission');
      return true;
    });

    expect(await GakujoNotificationService().requestPermission(), isTrue);
  });

  test('permission checks update the state and clear a previous refusal',
      () async {
    var granted = false;
    final methods = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      methods.add(call.method);
      return granted;
    });
    final service = GakujoNotificationService();

    expect(await service.requestPermission(), isFalse);
    expect(service.permissionGranted.value, isFalse);
    expect(await service.checkPermission(), isFalse);
    expect(await service.requestPermission(), isFalse);
    granted = true;
    expect(await service.checkPermission(), isTrue);
    expect(service.permissionGranted.value, isTrue);
    expect(await service.requestPermission(), isTrue);
    granted = false;
    expect(await service.checkPermission(), isFalse);
    expect(service.permissionGranted.value, isFalse);
    expect(methods, [
      'requestPermission',
      'checkPermission',
      'checkPermission',
      'requestPermission',
      'checkPermission',
    ]);
  });

  for (final permissionResult in <bool?>[false, null]) {
    for (final unknown in <String, Exception?>{
      'null': null,
      'not implemented': MissingPluginException(),
      'platform error': PlatformException(code: 'unavailable'),
    }.entries) {
      test(
          'permission check keeps a $permissionResult refusal on ${unknown.key}',
          () async {
        var requests = 0;
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'requestPermission') {
            requests += 1;
            return permissionResult;
          }
          expect(call.method, 'checkPermission');
          final error = unknown.value;
          if (error != null) {
            throw error;
          }
          return null;
        });
        final service = GakujoNotificationService();

        expect(await service.requestPermission(), isFalse);
        expect(await service.checkPermission(), isFalse);
        expect(service.permissionGranted.value, isFalse);
        expect(await service.requestPermission(), isFalse);
        expect(requests, 1);

        final coordinator = GakujoDeadlineNotificationCoordinator(
          activityStore: GakujoActivityStore(),
          notificationService: service,
        );
        await coordinator.onAppResumed(
          notificationsEnabled: true,
          topics: const {},
          preferences: const GakujoNotificationPreferences(),
        );
        expect(service.permissionGranted.value, isFalse);
        expect(requests, 1);
      });
    }
  }

  test('an unknown check preserves a denial without blocking the first prompt',
      () async {
    bool? granted = false;
    final methods = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      methods.add(call.method);
      return call.method == 'checkPermission' ? granted : true;
    });
    final service = GakujoNotificationService();

    expect(await service.checkPermission(), isFalse);
    expect(service.permissionGranted.value, isFalse);
    granted = null;
    expect(await service.checkPermission(), isFalse);
    expect(service.permissionGranted.value, isFalse);
    expect(await service.requestPermission(), isTrue);
    expect(service.permissionGranted.value, isTrue);
    expect(
        methods, ['checkPermission', 'checkPermission', 'requestPermission']);
  });

  test('unavailable permission state stays unknown without prompting',
      () async {
    final service = GakujoNotificationService();
    expect(await service.checkPermission(), isNull);
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'checkPermission');
      return null;
    });
    expect(await service.checkPermission(), isNull);
    expect(service.permissionGranted.value, isNull);
    for (final error in [
      MissingPluginException(),
      PlatformException(code: 'unavailable'),
    ]) {
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'checkPermission');
        throw error;
      });
      expect(await service.checkPermission(), isNull);
      expect(service.permissionGranted.value, isNull);
    }
  });

  test('opens native notification settings and handles unavailable settings',
      () async {
    final service = GakujoNotificationService();
    expect(await service.openNotificationSettings(), isFalse);
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'openNotificationSettings');
      return true;
    });
    expect(await service.openNotificationSettings(), isTrue);
    messenger.setMockMethodCallHandler(channel, (call) async {
      throw PlatformException(code: 'unavailable');
    });
    expect(await service.openNotificationSettings(), isFalse);
  });

  test('notifyDeadline forwards title body and url', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'notifyDeadline');
      expect(call.arguments, {
        'title': '提出期限',
        'body': '課題A\n提出期限 2026/07/01 17:00',
        'url': 'https://gakujo.iess.niigata-u.ac.jp/campusweb/report',
      });
      return false;
    });

    final notified = await GakujoNotificationService().notifyDeadline(
      GakujoDeadlineEntry(
        title: '課題A',
        url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/report',
        dueText: '提出期限 2026/07/01 17:00',
        detectedAt: DateTime.utc(2026, 6, 26),
      ),
    );

    expect(notified, isFalse);
  });

  test('detected coursework puts kind and assignment in separate fields', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'notifyDeadline');
      expect(call.arguments, {
        'title': 'レポート',
        'body': '物理学\n課題A\n2026/07/01 17:00まで',
        'url': 'https://gakujo.iess.niigata-u.ac.jp/campusweb/report',
      });
      return true;
    });

    expect(
      await GakujoNotificationService().notifyDeadline(
        GakujoDeadlineEntry(
          title: 'レポート 物理学 課題A',
          url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/report',
          dueText: '2026/07/01 17:00まで',
          detectedAt: DateTime.utc(2026, 6, 26),
          source: 'レポート・小テスト',
          course: '物理学',
          assignment: '課題A',
        ),
      ),
      isTrue,
    );
  });

  test('detected notice removes only the first repeated headline', () async {
    final payloads = <Map>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'notifyDeadline');
      payloads.add(call.arguments as Map);
      return true;
    });

    for (final dueText in ['実験連絡　 10/30まで  実験連絡', '実験連絡']) {
      expect(
        await GakujoNotificationService().notifyDeadline(
          GakujoDeadlineEntry(
            title: '実験連絡',
            url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/report',
            dueText: dueText,
            detectedAt: DateTime.utc(2026, 6, 26),
            source: '連絡通知',
          ),
        ),
        isTrue,
      );
    }

    expect(payloads.map((payload) => payload['title']), ['連絡通知', '連絡通知']);
    expect(payloads.map((payload) => payload['body']), [
      '実験連絡\n10/30まで 実験連絡',
      '実験連絡\n実験連絡',
    ]);
  });

  test('detected coursework without a kind or course uses the source', () async {
    final payloads = <Map>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'notifyDeadline');
      payloads.add(call.arguments as Map);
      return true;
    });

    for (final source in ['スケジュール', '']) {
      expect(
        await GakujoNotificationService().notifyDeadline(
          GakujoDeadlineEntry(
            title: '課題A',
            url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/report',
            dueText: '2026/07/01 17:00まで',
            detectedAt: DateTime.utc(2026, 6, 26),
            source: source,
            assignment: '課題A',
          ),
        ),
        isTrue,
      );
    }

    expect(payloads.map((payload) => payload['title']), ['スケジュール', '提出期限']);
    expect(
      payloads.map((payload) => payload['body']),
      List.filled(2, '課題A\n2026/07/01 17:00まで'),
    );
  });

  test('execution-key deadlines notify with a durable portal or category URL',
      () async {
    const expiring = 'https://gakujo.iess.niigata-u.ac.jp/campusweb/'
        'campussquare.do?_flowExecutionKey=e1s2';
    const portal = 'https://gakujo.iess.niigata-u.ac.jp/campusweb/'
        'campusportal.do?page=main';
    final targets = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'notifyDeadline');
      targets.add((call.arguments as Map)['url'] as String);
      return true;
    });
    for (final category in ['Gakujo', 'レポート・小テスト']) {
      final expected = category == 'Gakujo' ? portal : '$portal&tabId=en';
      expect(durableGakujoLink(expiring, category), expected);
      expect(
        await GakujoNotificationService().notifyDeadline(
          GakujoDeadlineEntry(
            title: '課題A',
            url: expiring,
            dueText: '提出期限 2026/07/01 17:00',
            detectedAt: DateTime.utc(2026, 6, 26),
            source: category,
          ),
        ),
        isTrue,
      );
      expect(targets.last, expected);
      expect(
        deadlineNotificationTargetUrl(targets.last, debugAllowed: false),
        expected,
      );
    }
  });

  test('notification calls fail closed when the platform channel is missing',
      () async {
    final service = GakujoNotificationService();

    expect(await service.requestPermission(), isFalse);
    expect(
      await service.notifyDeadline(
        GakujoDeadlineEntry(
          title: '課題A',
          url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/report',
          dueText: '提出期限 2026/07/01 17:00',
          detectedAt: DateTime.utc(2026, 6, 26),
        ),
      ),
      isFalse,
    );
  });

  test('takePendingNotificationUrl consumes the native pending URL', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'takePendingNotificationUrl');
      return '  https://gakujo.iess.niigata-u.ac.jp/campusweb/report  ';
    });

    expect(
      await GakujoNotificationService().takePendingNotificationUrl(),
      'https://gakujo.iess.niigata-u.ac.jp/campusweb/report',
    );
  });

  test('routes a native notification tap to the registered handler', () async {
    final service = GakujoNotificationService();
    String? tappedUrl;
    service.setDeadlineNotificationTappedHandler((url) {
      tappedUrl = url;
    });

    const codec = StandardMethodCodec();
    final response = await messenger.handlePlatformMessage(
      channel.name,
      codec.encodeMethodCall(
        const MethodCall(
          'deadlineNotificationTapped',
          {
            'url': '  https://gakujo.iess.niigata-u.ac.jp/campusweb/report  ',
          },
        ),
      ),
      null,
    );

    expect(codec.decodeEnvelope(response!), isTrue);
    expect(
      tappedUrl,
      'https://gakujo.iess.niigata-u.ac.jp/campusweb/report',
    );
    service.setDeadlineNotificationTappedHandler(null);
  });

  group('mounted notification consumer', () {
    const target = 'https://gakujo.iess.niigata-u.ac.jp/campusweb/report';
    final service = GakujoNotificationService();
    late List<MethodCall> calls;

    Future<Object?> tap(Object args, [TestDefaultBinaryMessenger? on]) async {
      const codec = StandardMethodCodec();
      final response = await (on ?? messenger).handlePlatformMessage(
        channel.name,
        codec.encodeMethodCall(MethodCall('deadlineNotificationTapped', args)),
        null,
      );
      return response == null ? null : codec.decodeEnvelope(response);
    }

    setUp(() => calls = []);
    void receipt({String? url = target, bool loseFirst = false}) {
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        if (call.method != 'takePendingNotificationUrl') return null;
        if (loseFirst && calls.length == 1) {
          throw PlatformException(code: 'lost');
        }
        return {...call.arguments as Map, 'url': url};
      });
    }

    test('a malformed receipt is retried and an unavailable live handler reports its error', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        if (call.method != 'takePendingNotificationUrl') return null;
        return {...call.arguments as Map, if (calls.length == 2) 'url': target};
      });
      final consumer = service.bindNotificationTaps((_) {
        throw PlatformException(code: 'unhandled');
      });
      await consumer.dispatchStartup(
        (url) async => expect(url, target),
        debugAllowed: false,
      );
      expect(calls[1].arguments, calls.first.arguments);
      await expectLater(tap(target), throwsA(isA<PlatformException>()));
      consumer.dispose();
    });

    test(
      'lost take retries the same token and dispatches one startup action',
      () async {
        receipt(loseFirst: true);
        final consumer = service.bindNotificationTaps((_) => false);
        final loads = <String?>[];
        await consumer.dispatchStartup(
          (url) async => loads.add(url),
          debugAllowed: false,
        );
        await consumer.dispatchStartup(
          (url) async => loads.add(url),
          debugAllowed: false,
        );
        consumer.dispose();
        expect(loads, [target]);
        expect(calls.map((c) => c.method), [
          'takePendingNotificationUrl',
          'takePendingNotificationUrl',
          'finishPendingNotification',
          'endNotificationConsumer',
        ]);
        expect(calls[0].arguments, calls[1].arguments);
        expect(calls[2].arguments['accepted'], isTrue);
      },
    );

    test('persistent channel errors release the uncertain receipt before default startup', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        if (call.method == 'takePendingNotificationUrl') {
          throw PlatformException(code: 'lost');
        }
        return null;
      });
      final consumer = service.bindNotificationTaps((_) => false);
      await consumer.dispatchStartup((url) async {
        expect(url, isNull);
        expect(calls.last.arguments['accepted'], isFalse);
      }, debugAllowed: false);
      consumer.dispose();
      expect(
        calls.where((c) => c.method == 'takePendingNotificationUrl'),
        hasLength(2),
      );
      expect(calls.map((c) => c.arguments['consumer']).toSet(), hasLength(1));
    });

    test(
      'navigation failure releases claim and rejected URL is terminal',
      () async {
        for (final url in [target, 'https://outside.invalid/']) {
          calls.clear();
          receipt(url: url);
          final consumer = service.bindNotificationTaps((_) => true);
          await expectLater(
            consumer.dispatchStartup((value) async {
              expect(value, url == target ? target : null);
              throw StateError('load failed');
            }, debugAllowed: false),
            throwsStateError,
          );
          consumer.dispose();
          expect(
            calls
                .singleWhere((c) => c.method == 'finishPendingNotification')
                .arguments['accepted'],
            url != target,
          );
        }
      },
    );

    test(
      'late disposal cannot remove replacement or settle its accepted work',
      () async {
        receipt();
        final old = service.bindNotificationTaps((_) => true);
        final oldLoad = Completer<void>();
        final started = Completer<void>();
        final loading = old.dispatchStartup((_) {
          started.complete();
          return oldLoad.future;
        }, debugAllowed: false);
        await started.future;
        final oldToken = calls.first.arguments['consumer'];
        final current = service.bindNotificationTaps((url) => url == target);
        old.dispose();
        await current.dispatchStartup((_) async {}, debugAllowed: false);
        final token = calls.last.arguments['consumer'];
        expect(token, isNot(oldToken));
        expect(await tap({'consumer': oldToken, 'url': target}), isFalse);
        expect(await tap({'consumer': token, 'url': ' $target '}), isTrue);
        expect(await tap('  '), isFalse);
        expect(await tap('unhandled'), isFalse);
        oldLoad.complete();
        await loading;
        expect(calls.last.arguments, {
          'version': 1,
          'consumer': oldToken,
          'accepted': true,
        });
        current.dispose();
        expect(await tap(target), isNull);
      },
    );

    test(
      'messenger replacement fences an old binding with a delayed take',
      () async {
        final delayed = Completer<Object?>();
        messenger.setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return call.method == 'takePendingNotificationUrl'
              ? delayed.future
              : null;
        });
        final old = service.bindNotificationTaps((_) => fail('old handler'));
        final startup = old.dispatchStartup(
          (_) async => fail('late old startup'),
          debugAllowed: false,
        );
        final other = TestDefaultBinaryMessenger(messenger.delegate);
        other.setMockMethodCallHandler(
          channel,
          (_) async => target,
        ); // Legacy bridge.
        final newConsumer = service.bindNotificationTaps(
          (_) => true,
          messenger: other,
        );
        await newConsumer.dispatchStartup(
          (url) async => expect(url, target),
          debugAllowed: false,
        );
        old.dispose();
        delayed.complete({...calls.first.arguments as Map, 'url': target});
        await startup;
        expect(await tap(target), isNull);
        expect(await tap(target, other), isTrue);
        newConsumer.dispose();
        other.setMockMethodCallHandler(channel, null);
      },
    );
  });

  group('deadlineNotificationTargetUrl', () {
    const baseUrl = 'https://gakujo.iess.niigata-u.ac.jp/campusweb/';

    test('accepts an allowed Gakujo URL', () {
      expect(
        deadlineNotificationTargetUrl(
          'https://gakujo.iess.niigata-u.ac.jp/campusweb/report',
          debugAllowed: false,
        ),
        'https://gakujo.iess.niigata-u.ac.jp/campusweb/report',
      );
    });

    test('accepts portal tabs and stable message notification links', () {
      for (final target in [
        'campusportal.do?page=main&tabId=kj',
        'campusportal.do?page=main&tabId=en',
        'campusportal.do?page=main&tabId=sch',
        'campusportal.do?page=main&tabId=si',
        'campussquare.do?_flowId=KJW0001100-flow'
            '&keijitype=1&genrecd=40&seqNo=507795',
        'reportList.do',
      ]) {
        final url = '$baseUrl$target';
        expect(
          deadlineNotificationTargetUrl(url, debugAllowed: false),
          url,
          reason: target,
        );
      }
    });

    test('rejects action and flow execution parameter names', () {
      for (final query in [
        '_eventId=delete',
        '_eventId=',
        '_eventId',
        '_flowExecutionKey=e1s1',
        '_flowExecutionKey=',
        '_eventId_xxx=delete',
        '_eventId_=delete',
        '_EvEnTiD=delete',
        '_FlOwExEcUtIoNkEy=e1s1',
        '_EvEnTiD_XxX=delete',
        '%5Fevent%49d=delete',
        '%5FflowExecution%4Bey=e1s1',
        '%5FeventId%5Fxxx=delete',
        'page=main&_eventId=delete',
        'page=main&page=other&_eventId=delete',
      ]) {
        expect(
          deadlineNotificationTargetUrl(
            '${baseUrl}campussquare.do?$query',
            debugAllowed: false,
          ),
          isNull,
          reason: query,
        );
      }
    });

    test('rejects literal controls anywhere and encoded ones in names', () {
      for (final code in [...List.generate(33, (index) => index), 0x7f]) {
        final literal = String.fromCharCode(code);
        final encoded = '%${code.toRadixString(16).padLeft(2, '0')}';
        // Browsers delete raw tabs and line breaks anywhere in a URL.
        for (final target in [
          '${literal}campusportal.do',
          'campusportal.do$literal',
          'campussquare.do?_even${literal}tId=logout',
          'campus${literal}portal.do?page=main',
          'campusportal.do?keyword=a${literal}b',
          'campusportal.do#section${literal}name',
        ]) {
          expect(
            deadlineNotificationTargetUrl('$baseUrl$target',
                debugAllowed: false),
            isNull,
            reason: 'literal $code in $target',
          );
        }
        // An encoded control stays encoded in values and paths, but a
        // parameter name containing one is never genuine.
        expect(
          deadlineNotificationTargetUrl(
            '${baseUrl}campussquare.do?_even${encoded}tId=logout',
            debugAllowed: false,
          ),
          isNull,
          reason: 'encoded $code in a parameter name',
        );
      }
    });

    test('rejects surrounding whitespace before URL normalization', () {
      for (final url in [
        ' $baseUrl',
        '$baseUrl ',
        '\t$baseUrl',
        '$baseUrl\n'
      ]) {
        expect(
          deadlineNotificationTargetUrl(url, debugAllowed: false),
          isNull,
        );
      }
    });

    test('checks query names without treating values or fragments as names',
        () {
      for (final target in [
        'campusportal.do?title=Report%20A',
        'campusportal.do?title=Report+A',
        'campusportal.do?title=Report%2520A',
        'campusportal.do?title=Report%09A',
        'campusportal.do?keyword=_eventId',
        'campusportal.do?keyword=%26_eventId%3Ddelete',
        'campusportal.do?keyword=%E9%80%A3%E7%B5%A1',
        'campusportal.do?keyword=連絡',
        'campusportal.do?_eventIdentity=example',
        'campusportal.do#?_eventId=delete',
        'campusportal.do?page=main#?_eventId=delete',
      ]) {
        final url = '$baseUrl$target';
        expect(
          deadlineNotificationTargetUrl(url, debugAllowed: false),
          url,
          reason: target,
        );
      }
    });

    test('rejects malformed query encoding', () {
      for (final query in [
        '%FF=value',
        'keyword=%FF',
        'keyword=%E3%81',
        'keyword=%',
        'keyword=%2',
        'keyword=%GG',
        '%GG=value',
        '=%FF',
      ]) {
        expect(
          deadlineNotificationTargetUrl(
            '${baseUrl}campusportal.do?$query',
            debugAllowed: false,
          ),
          isNull,
          reason: query,
        );
      }
    });

    test('keeps debug fixtures gated and rejects their action links', () {
      const fixtureUrl = 'file:///android_asset/qa/two_factor.html';
      expect(
        deadlineNotificationTargetUrl(fixtureUrl, debugAllowed: true),
        fixtureUrl,
      );
      expect(
        deadlineNotificationTargetUrl(fixtureUrl, debugAllowed: false),
        isNull,
      );
      expect(
        deadlineNotificationTargetUrl(
          '$fixtureUrl?_eventId=delete',
          debugAllowed: true,
        ),
        isNull,
      );
    });

    test('rejects external and malformed URLs', () {
      expect(
        deadlineNotificationTargetUrl(
          'https://www.niigata-u.ac.jp/',
          debugAllowed: false,
        ),
        isNull,
      );
      expect(
        deadlineNotificationTargetUrl('not a url', debugAllowed: false),
        isNull,
      );
    });

    test('rejects null and empty URLs', () {
      expect(
        deadlineNotificationTargetUrl(null, debugAllowed: false),
        isNull,
      );
      expect(
        deadlineNotificationTargetUrl('  ', debugAllowed: false),
        isNull,
      );
    });
  });

  test('concurrent scans notify each deadline only once', () async {
    final activityStore = _NotificationRaceActivityStore();
    final notificationService = _BlockingNotificationService();
    final coordinator = GakujoDeadlineNotificationCoordinator(
      activityStore: activityStore,
      notificationService: notificationService,
    );

    final first = coordinator.notifyPendingDeadlines(
      notificationsEnabled: true,
    );
    final second = coordinator.notifyPendingDeadlines(
      notificationsEnabled: true,
    );

    await notificationService.firstNotificationStarted.future;
    await Future<void>.delayed(Duration.zero);
    expect(notificationService.notifyCalls, 1);

    notificationService.releaseFirstNotification.complete();
    await Future.wait([first, second]);

    expect(notificationService.notifyCalls, 1);
    expect(activityStore.notifiedKeys, {activityStore.deadline.key});
  });
}

class _NotificationRaceActivityStore extends GakujoActivityStore {
  final Set<String> notifiedKeys = {};

  final GakujoDeadlineEntry deadline = GakujoDeadlineEntry(
    title: '課題A',
    url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/report',
    dueText: '提出期限 2099/07/31 17:00',
    detectedAt: DateTime(2026, 7, 22),
  );

  @override
  Future<List<GakujoDeadlineEntry>> loadDeadlines() async => [deadline];

  @override
  Future<Set<String>> loadNotifiedDeadlineKeys() async {
    return Set<String>.from(notifiedKeys);
  }

  @override
  Future<Set<String>> loadNotifiedDeadlineKeysForNotifications() async {
    return Set<String>.from(notifiedKeys);
  }

  @override
  Future<void> addNotifiedDeadlineKeys(Iterable<String> deadlineKeys) async {
    notifiedKeys.addAll(deadlineKeys);
  }
}

class _BlockingNotificationService extends GakujoNotificationService {
  final Completer<void> firstNotificationStarted = Completer<void>();
  final Completer<void> releaseFirstNotification = Completer<void>();
  int notifyCalls = 0;

  @override
  Future<bool> requestPermission() async => true;

  @override
  Future<bool> notifyDeadline(GakujoDeadlineEntry entry) async {
    notifyCalls += 1;
    if (!firstNotificationStarted.isCompleted) {
      firstNotificationStarted.complete();
    }
    await releaseFirstNotification.future;
    return true;
  }
}
