import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/app_update_method.dart';
import 'package:morebettergakujo_flutter/src/app_update_resolver.dart';
import 'package:morebettergakujo_flutter/src/app_update_service.dart';

AppUpdateInfo _release({bool appcast = true, bool dmg = true}) => AppUpdateInfo(
  currentVersion: '1.0.0',
  latestVersion: 'v2.0.0',
  releaseUrl: 'https://github.com/example/app/releases/tag/v2.0.0',
  hasUpdate: true,
  assetNames: [if (dmg) 'Gakujo.dmg', if (appcast) 'appcast.xml'],
  assets: [
    if (dmg)
      AppUpdateAsset(
        name: 'Gakujo.dmg',
        downloadUrl: Uri.parse(
          'https://github.com/example/app/releases/download/v2.0.0/Gakujo.dmg',
        ),
        size: 500,
        sha256: 'a' * 64,
      ),
  ],
);

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('net.yoshida.morebettergakujo/app_update');
  final messenger = binding.defaultBinaryMessenger;

  Future<AppUpdateMethod?> resolve(AppUpdateInfo info) =>
      resolveAppUpdateMethod(info, TargetPlatform.macOS);

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('the macOS resolver probes Sparkle and starts it on demand', () async {
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return true;
    });
    final method = await resolve(_release()) as AppUpdateNative;
    expect(calls, ['available']);
    await method.start();
    expect(calls, ['available', 'start']);
  });

  test('releases without an appcast or DMG stay on the manual path', () async {
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return true;
    });
    expect(await resolve(_release(appcast: false)), isNull);
    expect(await resolve(_release(dmg: false)), isNull);
    expect(calls, isEmpty);
  });

  test('unavailable, missing or failing bridges fall back', () async {
    expect(await resolve(_release()), isNull);
    messenger.setMockMethodCallHandler(channel, (_) async => false);
    expect(await resolve(_release()), isNull);
    messenger.setMockMethodCallHandler(channel, (_) async {
      throw PlatformException(code: 'unavailable');
    });
    expect(await resolve(_release()), isNull);
  });

  test('a refused start reaches the update failure handler', () async {
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'available',
    );
    final method = await resolve(_release()) as AppUpdateNative;
    await expectLater(method.start(), throwsStateError);
  });
}
