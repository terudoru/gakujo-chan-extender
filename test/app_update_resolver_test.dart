import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/app_update_android.dart';
import 'package:morebettergakujo_flutter/src/app_update_ios.dart';
import 'package:morebettergakujo_flutter/src/app_update_method.dart';
import 'package:morebettergakujo_flutter/src/app_update_resolver.dart';
import 'package:morebettergakujo_flutter/src/app_update_service.dart';

AppUpdateInfo _release(String suffix, [String? url]) => AppUpdateInfo(
  currentVersion: '1.0.0',
  latestVersion: 'v2.0.0',
  releaseUrl: 'https://github.com/example/app/releases/v2.0.0',
  hasUpdate: true,
  assets: [
    AppUpdateAsset(
      name: 'Gakujo$suffix',
      downloadUrl: Uri.parse(url ?? 'https://github.com/example/Gakujo$suffix'),
      size: 500,
      sha256: 'a' * 64,
    ),
  ],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'Android resolves a verified APK with the FileProvider file name',
    () async {
      final info = _release('.apk');
      final method = await resolveAppUpdateMethod(
        info,
        TargetPlatform.android,
      ) as AppUpdateDownload;
      expect(method.asset, same(info.assets.single));
      expect(method.localFileName, 'update.apk');
      expect(method.installer, isA<AndroidAppInstaller>());
      expect(method.installer.requiresAppExit, isFalse);
      expect(
        await resolveAppUpdateMethod(_release('.ipa'), TargetPlatform.android),
        isNull,
      );
    },
  );

  for (final platform in [
    TargetPlatform.windows,
    TargetPlatform.linux,
    TargetPlatform.macOS,
    TargetPlatform.fuchsia,
  ]) {
    test('${platform.name} falls back to the release page today', () async {
      expect(await resolveAppUpdateMethod(_release('.apk'), platform), isNull);
    });
  }

  test('resolver errors fall back to the release page', () async {
    final info = _release('.ipa');
    expect(
      await resolveAppUpdateMethod(
        info,
        TargetPlatform.iOS,
        platformResolvers: {
          TargetPlatform.iOS: (release) {
            expect(release, same(info));
            throw StateError('URL probe failed');
          },
        },
      ),
      isNull,
    );
  });

  test('iOS builds each store link with its exact encoding', () async {
    const url = 'https://github.com/example/Gakujo.ipa';
    const encoded = 'https%3A%2F%2Fgithub.com%2Fexample%2FGakujo.ipa';
    final probes = <String>[];
    final method = await resolveIosUpdate(
      _release('.ipa', url),
      environment: {},
      canLaunch: (uri) async {
        probes.add(uri.toString());
        return true;
      },
    ) as AppUpdateStore;
    expect(probes, [
      'sidestore://',
      'altstore://',
      'ashell://',
      'feather://',
      'ksign://',
    ]);
    const expected = {
      'SideStore': 'sidestore://install?url=$encoded',
      'AltStore': 'altstore://install?url=$encoded',
      'BariStore（a-Shell）': 'ashell://baristore%20open%20ipa%20$encoded',
      'Feather': 'feather://install/$url',
      'Ksign': 'ksign://install/$url',
    };
    expect(method.links.map((link) => link.name), orderedEquals(expected.keys));
    for (final link in method.links) {
      expect(link.url, expected[link.name], reason: link.name);
    }
    final bariStore = method.links.firstWhere(
      (link) => link.name.startsWith('BariStore'),
    );
    expect(Uri.parse(bariStore.url).toString(), isNot(bariStore.url));
  });

  test(
    'iOS skips BariStore for a URL outside the unquoted command alphabet',
    () async {
      const url =
          'https://github.com/example/Gakujo%20App.ipa?build=1&arch=arm64';
      final probes = <String>[];
      final method = await resolveIosUpdate(
        _release('.ipa', url),
        environment: {},
        canLaunch: (uri) async {
          probes.add(uri.scheme);
          return uri.scheme == 'feather' || uri.scheme == 'sidestore';
        },
      ) as AppUpdateStore;
      expect(probes, isNot(contains('ashell')));
      expect(method.links.map((link) => link.url), [
        'sidestore://install?url=https%3A%2F%2Fgithub.com%2Fexample%2FGakujo%2520App.ipa%3Fbuild%3D1%26arch%3Darm64',
        'feather://install/$url',
      ]);
    },
  );

  test('iOS falls back when no store is installed or IPA is missing', () async {
    expect(
      await resolveIosUpdate(
        _release('.ipa'),
        environment: {},
        canLaunch: (_) async => false,
      ),
      isNull,
    );
    expect(
      await resolveIosUpdate(
        _release('.apk'),
        environment: {},
        canLaunch: (_) async => fail('Probed a store without an IPA'),
      ),
      isNull,
    );
  });

  test(
    'LiveContainer standard mode offers copying the original URL only',
    () async {
      final info = _release('.ipa');
      final method = await resolveIosUpdate(
        info,
        environment: {'LC_HOME_PATH': '/container'},
        canLaunch: (_) async => fail('Probed a store in standard mode'),
      ) as AppUpdateStore;
      expect(method.links, isEmpty);
      expect(method.copyIpaUrl, info.assets.single.downloadUrl);
    },
  );

  test(
    'LiveContainer multitask mode probes and offers only its own link',
    () async {
      final probes = <String>[];
      final method = await resolveIosUpdate(
        _release('.ipa'),
        environment: {'LC_HOME_PATH': '/container', 'LP_HOME_PATH': '/process'},
        canLaunch: (uri) async {
          probes.add(uri.toString());
          return true;
        },
      ) as AppUpdateStore;
      expect(probes, ['livecontainer://']);
      expect(method.copyIpaUrl, isNull);
      final link = method.links.single;
      expect(link.name, 'LiveContainer');
      expect(
        link.url,
        'livecontainer://install?url=https%3A%2F%2Fgithub.com%2Fexample%2FGakujo.ipa',
      );
    },
  );
}
