import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/gakujo_activity_store.dart';
import 'package:morebettergakujo_flutter/src/gakujo_local_prefs_store.dart';
import 'package:morebettergakujo_flutter/src/secure_storage_transaction.dart';
import 'package:morebettergakujo_flutter/src/star_sync/star_sync_adapters.dart';
import 'package:morebettergakujo_flutter/src/star_sync/star_sync_config.dart';
import 'package:morebettergakujo_flutter/src/star_sync/star_sync_document.dart';
import 'package:morebettergakujo_flutter/src/star_sync/star_sync_engine.dart';
import 'package:morebettergakujo_flutter/src/star_sync/star_sync_transport.dart';

import 'support/star_sync_fakes.dart';

class _Transport extends StarSyncFakeTransport {
  void Function()? onAppearanceList;

  @override
  Future<List<StarSyncRemoteEntry>> list(String directory) {
    if (directory == 'sync/appearance') onAppearanceList?.call();
    return super.list(directory);
  }
}

void main() {
  late _Transport remote;

  setUp(() {
    remote = _Transport();
  });

  Future<
    ({
      StarSyncAppearanceCollection collection,
      StarSyncEngine engine,
      StarSyncFakeStorage storage,
      Directory dir,
      List<GakujoAppearance> published,
    })
  >
  device({
    Directory? existing,
    StarSyncFakeStorage? saved,
    String? Function()? loginId,
  }) async {
    final dir =
        existing ?? await Directory.systemTemp.createTemp('mbg-appearance');
    final storage = saved ?? StarSyncFakeStorage();
    final published = <GakujoAppearance>[];
    final collection = StarSyncAppearanceCollection(
      store: GakujoLocalPrefsStore(directory: dir),
      operations: StorageOperationQueue(),
      publish: published.add,
    );
    final engine = StarSyncEngine(
      loginId: loginId ?? () => 'student',
      activityStore: GakujoActivityStore(secureStorage: storage),
      secureStorage: storage,
      transportFactory: (_) => remote,
      collections: [collection],
    );
    addTearDown(() async {
      engine.dispose();
      if (existing == null) await dir.delete(recursive: true);
    });
    return (
      collection: collection,
      engine: engine,
      storage: storage,
      dir: dir,
      published: published,
    );
  }

  final pink = defaultAppearance.select(kawaii: true).withColor(0x84cafe);
  const config = StarSyncConfig();
  const pinkFields = {'kawaii': true, 'kawaiiColor': 0x84cafe};

  for (final siteOnly in [true, false]) {
    test(
      'merges independent first edits after an empty sync, siteOnly=$siteOnly',
      () async {
        final a = await device();
        final b = await device();
        await a.engine.setUpWithDrive(config);
        await b.engine.setUpWithDrive(config);
        await b.collection.store.saveAppearance(pink);
        await b.engine.syncNow();
        await a.collection.store.saveAppearance(
          siteOnly
              ? defaultAppearance.select(matchSite: false)
              : defaultAppearance.withColor(0x254588),
        );
        final fields = siteOnly
            ? {'matchSite': false}
            : {'standardColor': 0x254588};
        expect(await a.collection.readLocal(), fields);
        await a.engine.syncNow();
        await b.engine.syncNow();
        final expected = siteOnly
            ? pink.select(matchSite: false)
            : pink.withColor(0x254588, forKawaii: false);
        for (final d in [a, b]) {
          expect((await d.collection.store.load())!.appearance, expected);
          expect(await d.collection.readLocal(), {...pinkFields, ...fields});
          expect(d.published.last, expected);
        }
      },
    );
  }

  test(
    'an edit after losing prefs preserves unrelated keys from the last sync',
    () async {
      final a = await device();
      await a.collection.store.saveAppearance(pink);
      await a.engine.setUpWithDrive(config);
      await a.collection.store.clear();
      await a.collection.store.saveAppearance(
        defaultAppearance.select(matchSite: false),
      );
      await a.engine.syncNow();
      expect(await a.collection.readLocal(), {
        ...pinkFields,
        'matchSite': false,
      });
      expect(a.published.single, pink.select(matchSite: false));
    },
  );

  test(
    'a color reset only claims that color, even if the file disappeared',
    () async {
      final a = await device();
      await a.collection.store.saveAppearance(pink);
      await a.engine.setUpWithDrive(config);
      await a.collection.store.clear();
      await a.collection.store.saveAppearance(
        pink.withColor(null),
        previous: pink,
      );
      expect(await a.collection.readLocal(), {'kawaiiColor': null});
      await a.engine.syncNow();
      expect(await a.collection.readLocal(), {
        'kawaii': true,
        'kawaiiColor': null,
      });
      expect(a.published.single, pink.withColor(null));
    },
  );

  test(
    'a committed theme reaches the UI before reporting a lost account',
    () async {
      final a = await device();
      var checks = 0;
      await expectLater(
        a.collection.applyLocal(
          pinkFields,
          basedOn: {},
          stillCurrent: () => checks++ == 0,
        ),
        throwsA(isA<StarSyncAccountMismatchException>()),
      );
      expect(a.published, [pink]);
      final saved = await a.collection.readLocal();
      expect(saved, pinkFields);
      expect(await a.collection.applyLocal(saved, basedOn: saved), isTrue);
      expect(a.published, [pink]);
    },
  );

  test(
    'an untouched first device does not override a first local choice',
    () async {
      final a = await device();
      final b = await device();
      await a.collection.store.saveLastGpa(3.5);
      await a.engine.setUpWithDrive(config);
      await b.collection.store.saveAppearance(pink);
      await b.engine.setUpWithDrive(config);
      expect(await b.collection.readLocal(), pinkFields);
      await a.engine.syncNow();
      expect(a.published.single, pink);
      expect((await a.collection.store.load())!.lastGpa, 3.5);
    },
  );

  for (final damage in ['missing', 'invalid JSON', 'invalid color']) {
    test(
      'recovers $damage from sync without resetting other devices',
      () async {
        final a = await device();
        final b = await device();
        await a.collection.store.saveAppearance(pink);
        await a.engine.setUpWithDrive(config);
        await b.engine.setUpWithDrive(config);
        expect(b.published.single, pink);
        final file = File('${b.dir.path}/${GakujoLocalPrefsStore.fileName}');
        if (damage == 'missing') {
          await file.delete();
        } else if (damage == 'invalid JSON') {
          await file.writeAsString('{');
        } else {
          await file.writeAsString(
            jsonEncode({
              'appearance': {...pink.toJson(), 'kawaiiColor': -1},
            }),
          );
        }
        final restarted = await device(existing: b.dir, saved: b.storage);
        await restarted.engine.load();
        await restarted.engine.syncNow();
        await a.engine.syncNow();
        expect(await a.collection.readLocal(), pinkFields);
        expect(await restarted.collection.readLocal(), pinkFields);
        expect(restarted.published.single, pink);
      },
    );
  }

  test('the last sync snapshot can restore a sole device', () async {
    final a = await device();
    await a.collection.store.saveAppearance(pink);
    await a.engine.setUpWithDrive(config);
    await a.collection.store.clear();
    await a.collection.store.saveLastGpa(3.1);
    await a.engine.syncNow();
    expect(await a.collection.readLocal(), pinkFields);
    expect((await a.collection.store.load())!.lastGpa, 3.1);
  });

  test(
    'an explicit reset survives other local writes and reaches a new device',
    () async {
      final a = await device();
      await a.collection.store.saveAppearance(pink);
      await a.engine.setUpWithDrive(config);
      await a.collection.store.saveAppearance(defaultAppearance);
      await a.collection.store.saveLastGpa(3.5);
      await a.engine.syncNow();
      final b = await device();
      await b.collection.store.saveAppearance(pink);
      await b.engine.setUpWithDrive(config);
      expect(await b.collection.readLocal(), {
        'kawaii': false,
        'kawaiiColor': null,
      });
      expect((await b.collection.store.load())!.appearance, defaultAppearance);
      expect(b.published.single, defaultAppearance);
    },
  );

  test('restart at any durable point in an unchanged sync keeps appearance enabled', () async {
    final a = await device();
    await a.collection.store.saveAppearance(pink);
    await a.engine.setUpWithDrive(config);
    final snapshots = <String>{};
    a.storage.onWriteValue = (key, value) {
      if (key == starSyncStateKey && value != null) snapshots.add(value);
    };
    await a.engine.syncNow();
    a.storage.onWriteValue = null;
    expect(snapshots, isNotEmpty);
    for (final snapshot in snapshots) {
      final storage = StarSyncFakeStorage();
      storage.values.addAll(a.storage.values);
      storage.values[starSyncStateKey] = snapshot;
      final restarted = await device(existing: a.dir, saved: storage);
      await restarted.engine.load();
      await restarted.engine.syncNow();
      expect(restarted.engine.collectionEnabled('appearance'), isTrue);
      expect(await restarted.collection.readLocal(), pinkFields);
    }
  });

  test('losing the account during sync does not disable the theme', () async {
    String? login = 'student';
    final a = await device(loginId: () => login);
    await a.collection.store.saveAppearance(pink);
    await a.engine.setUpWithDrive(config);
    remote.onAppearanceList = () {
      a.storage.onWriteValue = (key, value) {
        if (key == starSyncStateKey) login = null;
      };
    };
    await a.engine.syncNow();
    expect(login, isNull);
    remote.onAppearanceList = null;
    a.storage.onWriteValue = null;
    login = 'student';
    await a.engine.syncNow();
    expect(a.engine.collectionEnabled('appearance'), isTrue);
    expect(await a.collection.readLocal(), pinkFields);
  });

  test(
    'a reset made after reading unset data wins over a stale apply',
    () async {
      final a = await device();
      final pending = await a.collection.readLocal();
      expect(pending, isEmpty);
      await a.collection.store.saveAppearance(defaultAppearance);
      expect(
        await a.collection.applyLocal(pink.toJson(), basedOn: pending),
        isFalse,
      );
      expect(await a.collection.readLocal(), defaultAppearance.toJson());
      expect(a.published, isEmpty);
    },
  );

  test(
    'two devices converge on theme, separate colors, site toggle and reset',
    () async {
      final a = await device();
      final b = await device();
      final initial = defaultAppearance
          .withColor(0x254588)
          .select(kawaii: true, matchSite: false)
          .withColor(0x84cafe);
      await a.collection.store.saveAppearance(initial);
      await a.engine.setUpWithDrive(const StarSyncConfig());
      await b.collection.store.saveLastGpa(3.5);
      await b.engine.setUpWithDrive(const StarSyncConfig());
      expect(b.published.last, initial);
      expect((await b.collection.store.load())!.lastGpa, 3.5);

      await b.collection.store.saveAppearance(initial.withColor(null));
      await a.collection.store.saveAppearance(initial.select(matchSite: true));
      await a.engine.syncNow();
      await b.engine.syncNow();
      await a.engine.syncNow();
      final reset = initial.withColor(null).select(matchSite: true);
      expect(a.published.last, reset);
      expect(b.published.last, reset);
      expect(await a.collection.readLocal(), reset.toJson());
      await b.engine.setCollectionEnabled('appearance', false);
      await a.collection.store.saveAppearance(defaultAppearance);
      await a.engine.syncNow();
      await b.engine.syncNow();
      expect(await b.collection.readLocal(), reset.toJson());
      await b.engine.setCollectionEnabled('appearance', true);
      await b.engine.syncNow();
      expect(b.published.last, defaultAppearance);
      expect((await b.collection.store.load())!.lastGpa, 3.5);
    },
  );

  test(
    'rejects malformed colors, stale snapshots and account changes',
    () async {
      final d = await device();
      final c = d.collection;
      final old = await c.readLocal();
      final next = defaultAppearance.select(kawaii: true);
      await expectLater(
        c.applyLocal({...old, 'kawaiiColor': -1}, basedOn: old),
        throwsA(isA<StarSyncFormatException>()),
      );
      expect(
        await c.applyLocal(
          next.toJson(),
          basedOn: old,
          stillCurrent: () => false,
        ),
        isFalse,
      );
      await c.store.saveAppearance(next);
      expect(await c.applyLocal(old, basedOn: old), isFalse);
      expect(await c.readLocal(), {'kawaii': true});
      expect((await c.store.load())!.appearance, next);
      expect(d.published, isEmpty);
      final edited = next.withColor(0x456789);
      await c.store.saveAppearance(edited);
      final beforeClear = await c.readLocal();
      expect(beforeClear, {'kawaii': true, 'kawaiiColor': 0x456789});
      final cleared = c.clearSnapshot(beforeClear, {'kawaii': true});
      expect(await c.applyLocal(cleared, basedOn: beforeClear), isTrue);
      expect(await c.readLocal(), {'kawaiiColor': 0x456789});
      expect(
        d.published.single,
        defaultAppearance.withColor(0x456789, forKawaii: true),
      );
    },
  );
}
