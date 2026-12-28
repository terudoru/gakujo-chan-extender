import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/gakujo_activity_store.dart';
import 'package:morebettergakujo_flutter/src/gakujo_local_prefs_store.dart';
import 'package:morebettergakujo_flutter/src/secure_storage_transaction.dart';
import 'package:morebettergakujo_flutter/src/star_sync/star_sync_adapters.dart';
import 'package:morebettergakujo_flutter/src/star_sync/star_sync_config.dart';
import 'package:morebettergakujo_flutter/src/star_sync/star_sync_document.dart';
import 'package:morebettergakujo_flutter/src/star_sync/star_sync_engine.dart';

import 'support/star_sync_fakes.dart';

void main() {
  late StarSyncFakeTransport remote;

  setUp(() {
    remote = StarSyncFakeTransport();
  });

  Future<
    ({
      StarSyncAppearanceCollection collection,
      StarSyncEngine engine,
      List<GakujoAppearance> published,
    })
  >
  device() async {
    final dir = await Directory.systemTemp.createTemp('mbg-appearance');
    final storage = StarSyncFakeStorage();
    final published = <GakujoAppearance>[];
    final collection = StarSyncAppearanceCollection(
      store: GakujoLocalPrefsStore(directory: dir),
      operations: StorageOperationQueue(),
      publish: published.add,
    );
    final engine = StarSyncEngine(
      loginId: () => 'student',
      activityStore: GakujoActivityStore(secureStorage: storage),
      secureStorage: storage,
      transportFactory: (_) => remote,
      collections: [collection],
    );
    addTearDown(() async {
      engine.dispose();
      await dir.delete(recursive: true);
    });
    return (collection: collection, engine: engine, published: published);
  }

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
      expect(await c.readLocal(), next.toJson());
      expect(d.published, isEmpty);
      final edited = next.withColor(0x456789);
      await c.store.saveAppearance(edited);
      final cleared = c.clearSnapshot(edited.toJson(), next.toJson());
      expect(await c.applyLocal(cleared, basedOn: edited.toJson()), isTrue);
      expect(
        d.published.single,
        defaultAppearance.withColor(0x456789, forKawaii: true),
      );
    },
  );
}
