import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/gakujo_app_settings.dart';
import 'package:morebettergakujo_flutter/src/gakujo_local_prefs_store.dart';
import 'package:morebettergakujo_flutter/src/gakujo_backup_import.dart';
import 'package:morebettergakujo_flutter/src/gakujo_backup_export.dart';
import 'package:morebettergakujo_flutter/src/gakujo_backup_restore.dart';
import 'package:morebettergakujo_flutter/src/gakujo_activity_store.dart';
import 'package:morebettergakujo_flutter/src/gakujo_download_history_store.dart';
import 'package:morebettergakujo_flutter/src/gakujo_auto_backup_schedule.dart';
import 'package:morebettergakujo_flutter/src/gakujo_web_app.dart';
import 'package:morebettergakujo_flutter/src/secure_storage_transaction.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'support/desktop_settings_fixture.dart';
import 'support/preference_backup_fixture.dart';
import 'support/real_io_wait.dart';

class _InterruptedBackupFile extends Fake implements File {
  _InterruptedBackupFile(this.file, this.onWrite);

  final File file;
  final void Function() onWrite;

  @override
  String get path => file.path;

  @override
  Directory get parent => file.parent;

  @override
  Future<bool> exists() => file.exists();

  @override
  Future<FileSystemEntity> delete({bool recursive = false}) => file.delete();

  @override
  Future<File> writeAsString(
    String contents, {
    FileMode mode = FileMode.write,
    Encoding encoding = utf8,
    bool flush = false,
  }) async {
    file.writeAsStringSync('{"version":');
    onWrite();
    throw const FileSystemException('Simulated interrupted backup write');
  }
}

class _BackupTestPaths extends PathProviderPlatform {
  _BackupTestPaths(this.root);

  final String root;

  @override
  Future<String?> getApplicationDocumentsPath() async => root;

  @override
  Future<String?> getApplicationSupportPath() async => root;
}

void main() {
  test(
    'missing and unknown automation preferences use current defaults',
    () async {
      for (final raw in [
        null,
        'broken',
        [],
        {},
        {'intervalHours': 2, 'generations': 20},
        {'intervalHours': 24.0, 'generations': '100'},
      ]) {
        expect(
          GakujoAutoBackupSettings.fromJson(raw).toJson(),
          const GakujoAutoBackupSettings().toJson(),
        );
      }
      expect(
        GakujoReportInitialSort.fromJson('unknown'),
        GakujoReportInitialSort.deadline,
      );
      final storage = PreferenceBackupStorage();
      var loaded = await GakujoAppSettingsStore(secureStorage: storage).load();
      expect(
        loaded.autoBackupSettings.toJson(),
        const GakujoAutoBackupSettings().toJson(),
      );
      expect(loaded.reportInitialSort, GakujoReportInitialSort.deadline);
      storage.values['more_better_gakujo_auto_backup_settings'] = 'broken';
      storage.values['more_better_gakujo_report_initial_sort'] = 'future-order';
      loaded = await GakujoAppSettingsStore(secureStorage: storage).load();
      expect(
        loaded.autoBackupSettings.toJson(),
        const GakujoAutoBackupSettings().toJson(),
      );
      expect(loaded.reportInitialSort, GakujoReportInitialSort.deadline);
      for (final data in [
        {'version': 2},
        {
          'version': 2,
          'autoBackupSettings': false,
          'reportInitialSort': 'future-order',
        },
      ]) {
        final backup = parseGakujoBackup(jsonEncode(data));
        expect(
          backup.autoBackupSettings!.toJson(),
          const GakujoAutoBackupSettings().toJson(),
        );
        expect(backup.reportInitialSort, GakujoReportInitialSort.deadline);
      }
    },
  );

  test(
    'each interval, generation count, and initial sort persists and exports',
    () async {
      final storage = PreferenceBackupStorage();
      final store = GakujoAppSettingsStore(secureStorage: storage);
      for (final hours in GakujoAutoBackupSettings.intervals) {
        for (final count in GakujoAutoBackupSettings.generationCounts) {
          for (final sort in GakujoReportInitialSort.values) {
            final settings = GakujoAutoBackupSettings(
              intervalHours: hours,
              generations: count,
            );
            await store.saveAutoBackupSettings(settings);
            await store.saveReportInitialSort(sort);
            final loaded = await GakujoAppSettingsStore(secureStorage: storage)
                .load();
            expect(loaded.autoBackupSettings.toJson(), settings.toJson());
            expect(loaded.reportInitialSort, sort);
            final backup = parseGakujoBackup(
              encodeGakujoBackupPayload(buildPreferenceBackupPayload(loaded)),
            );
            expect(backup.autoBackupSettings!.toJson(), settings.toJson());
            expect(backup.reportInitialSort, sort);
          }
        }
      }
    },
  );

  test('local mirror and transactional backup restore preserve automation preferences', () async {
    const source = GakujoAppSettings(
      autoBackupSettings: GakujoAutoBackupSettings(
        intervalHours: 24,
        generations: 100,
      ),
      reportInitialSort: GakujoReportInitialSort.original,
    );
    final directory = await Directory.systemTemp.createTemp(
      'automation-prefs-',
    );
    try {
      final mirror = GakujoLocalPrefsStore(directory: directory);
      await mirror.saveAppSettings(source);
      final local = await mirror.load();
      final merged = mergeMacosLocalMessageFiltersWithSecureSettings(
        secureSettings: const GakujoAppSettings(),
        localPrefs: local,
      );
      expect(
        merged.autoBackupSettings.toJson(),
        source.autoBackupSettings.toJson(),
      );
      expect(merged.reportInitialSort, source.reportInitialSort);
      final storage = PreferenceBackupStorage();
      final store = GakujoAppSettingsStore(secureStorage: storage);
      var runtime = const GakujoAppSettings();
      final backup = parseGakujoBackup(
        encodeGakujoBackupPayload(buildPreferenceBackupPayload(merged)),
      );
      Future<void> restore() => restoreGakujoBackup(
        backup: backup,
        settingsStore: store,
        historyStore: GakujoDownloadHistoryStore(secureStorage: storage),
        activityStore: GakujoActivityStore(secureStorage: storage),
        isAllowedUrl: (_) => true,
        isAllowedNavigationUrl: (_) => true,
      );
      await restoreGakujoSettingsLocally(
        operations: StorageOperationQueue(),
        backup: backup,
        currentSettings: () => runtime,
        restore: restore,
        publish: (value, _) => runtime = value,
        mirror: (_) async {},
      );
      expect(
        runtime.autoBackupSettings.toJson(),
        source.autoBackupSettings.toJson(),
      );
      expect(runtime.reportInitialSort, source.reportInitialSort);
      expect(
        (await store.load()).autoBackupSettings.toJson(),
        source.autoBackupSettings.toJson(),
      );
      expect((await store.load()).reportInitialSort, source.reportInitialSort);
      await store.saveAutoBackupSettings(const GakujoAutoBackupSettings());
      await store.saveReportInitialSort(GakujoReportInitialSort.title);
      final before = {...storage.values};
      storage.failOnce = 'more_better_gakujo_report_initial_sort';
      await expectLater(restore(), throwsStateError);
      expect(storage.values, before);
    } finally {
      await directory.delete(recursive: true);
    }
  });

  for (final hours in GakujoAutoBackupSettings.intervals) {
    testWidgets('automatic backup interval ${hours}h fires on schedule', (
      tester,
    ) async {
      var writes = 0;
      final schedule = GakujoAutoBackupSchedule(onBackup: () => writes++);
      addTearDown(schedule.dispose);
      schedule.schedule(
        enabled: true,
        settings: GakujoAutoBackupSettings(intervalHours: hours),
      );
      expect(writes, 1);
      await tester.pump(
        Duration(hours: hours) - const Duration(milliseconds: 1),
      );
      expect(writes, 1);
      await tester.pump(const Duration(milliseconds: 1));
      expect(writes, 2);
      schedule.dispose();
    });
  }

  testWidgets(
    'interval changes replace next timer and retain launch/debounce policy',
    (tester) async {
      var writes = 0;
      final schedule = GakujoAutoBackupSchedule(onBackup: () => writes++);
      addTearDown(schedule.dispose);
      schedule.schedule(
        enabled: true,
        settings: const GakujoAutoBackupSettings(),
      );
      await tester.pump(const Duration(hours: 2));
      expect(writes, 1);
      schedule.schedule(
        enabled: true,
        settings: const GakujoAutoBackupSettings(intervalHours: 1),
      );
      await tester.pump(const Duration(minutes: 1));
      expect(writes, 2);
      await tester.pump(const Duration(minutes: 58, seconds: 59));
      expect(writes, 2);
      await tester.pump(const Duration(seconds: 1));
      expect(writes, 3);
      await tester.pump(const Duration(hours: 3));
      expect(writes, 6); // The old six-hour timer must have been cancelled.
      schedule.schedule(
        enabled: false,
        settings: const GakujoAutoBackupSettings(),
      );
      await tester.pump(const Duration(hours: 24));
      expect(writes, 6);
      schedule.dispose();
      schedule.schedule(
        enabled: true,
        settings: const GakujoAutoBackupSettings(),
      );
      await tester.pump(const Duration(hours: 24));
      expect(writes, 6);
    },
  );

  Future<void> checkInterruptedBackup(WidgetTester tester, bool retryOnInactive) async {
    final documents = Directory.systemTemp.createTempSync('auto-backup-test-');
    addTearDown(() => documents.deleteSync(recursive: true));
    final directory = Directory.fromUri(
      documents.uri.resolve('MoreBetterGakujoBackups/'),
    )..createSync();
    for (var i = 0; i < 10; i++) {
      File.fromUri(directory.uri.resolve('auto-backup-$i.json'))
        ..writeAsStringSync('{"version":2}')
        ..setLastModifiedSync(DateTime(2026, 1, 1, 0, i));
    }
    final pathProvider = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _BackupTestPaths(documents.path);
    addTearDown(() => PathProviderPlatform.instance = pathProvider);

    const backupSettings = GakujoAutoBackupSettings(
      intervalHours: 1,
      generations: 10,
    );
    final fixture = DesktopSettingsFixture(
      tester,
      initialLocalPrefs: const GakujoLocalPrefs(
        appSettings: GakujoAppSettings(
          setupCompleted: true,
          autoBackupSettings: backupSettings,
        ),
      ),
    );
    fixture.data['more_better_gakujo_auto_backup_settings'] =
        jsonEncode(backupSettings.toJson());
    final createFile = Zone.current.bindUnaryCallback(File.new);
    File? interrupted;
    await IOOverrides.runZoned(
      () async {
        await fixture.start();
        // macOS enables automatic backups after the first portal page allows
        // secure settings to load. The WebView and storage are mocked.
        await fixture.finishPageLoad();
        await waitForRealIo(tester, () => interrupted != null, fakeSteps: 100);
        expect(
          interrupted,
          isNotNull,
          reason: 'the first scheduled backup reached the write',
        );
        final oldest = File.fromUri(
          directory.uri.resolve('auto-backup-0.json'),
        );
        expect(oldest.existsSync(), isTrue);
        if (retryOnInactive) {
          tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
          tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        } else {
          await tester.pump(backupSettings.interval);
        }
        await waitForRealIo(tester, () => !oldest.existsSync(), fakeSteps: 100);
        expect(
          oldest.existsSync(),
          isFalse,
          reason: 'next backup pruned a generation',
        );
        expect(interrupted!.existsSync(), isFalse, reason: 'no partial backup left behind');
        final generations = directory.listSync().whereType<File>().where(
          (file) => file.path.endsWith('.json'),
        );
        expect(generations, hasLength(10));
        for (final file in generations) {
          expect(
            jsonDecode(file.readAsStringSync()),
            containsPair('version', 2),
          );
        }
        expect(
          File.fromUri(directory.uri.resolve('auto-backup-1.json'))
              .existsSync(),
          isTrue,
        );
      },
      createFile: (path) {
        final file = createFile(path);
        if (interrupted != null ||
            !path
                .split(Platform.pathSeparator)
                .last
                .startsWith('auto-backup-')) {
          return file;
        }
        return _InterruptedBackupFile(file, () => interrupted = file);
      },
    );
  }

  for (final retryOnInactive in [false, true]) {
    testWidgets(
      'interrupted automatic backup preserves generations (inactive: $retryOnInactive)',
      (tester) => checkInterruptedBackup(tester, retryOnInactive),
      variant: const TargetPlatformVariant({TargetPlatform.windows}),
    );
  }

  for (final count in GakujoAutoBackupSettings.generationCounts) {
    test(
      'automatic retention $count preserves manual/legacy files and current write',
      () async {
        final directory = await Directory.systemTemp.createTemp(
          'auto-generations-',
        );
        try {
          final time = DateTime(2026, 1, 1);
          for (final name in [
            'manual-backup-old.json',
            'legacy-backup.json',
            'other.json',
            'auto-backup-note.txt',
          ]) {
            final file = File.fromUri(directory.uri.resolve(name));
            await file.writeAsString('{}');
            await file.setLastModified(
              time.subtract(const Duration(days: 100)),
            );
          }
          for (var i = 0; i < count + 2; i++) {
            final file = File.fromUri(
              directory.uri.resolve('auto-backup-$i.json'),
            );
            await file.writeAsString('{}');
            await file.setLastModified(time.add(Duration(minutes: i)));
          }
          final current = File.fromUri(
            directory.uri.resolve('auto-backup-current.json'),
          );
          await current.writeAsString('{}');
          await current.setLastModified(time.subtract(const Duration(days: 1)));
          await pruneAutomaticBackupFiles(
            directory,
            settings: GakujoAutoBackupSettings(generations: count),
            protectedFile: current,
          );
          final names = (await directory.list().toList())
              .map((file) => file.uri.pathSegments.last)
              .toSet();
          expect(
            names.where(
              (name) =>
                  name.startsWith('auto-backup-') && name.endsWith('.json'),
            ),
            hasLength(count),
          );
          expect(await current.exists(), isTrue);
          expect(
            names,
            containsAll([
              'manual-backup-old.json',
              'legacy-backup.json',
              'other.json',
              'auto-backup-note.txt',
            ]),
          );
          expect(names, isNot(contains('auto-backup-0.json')));
          expect(names, isNot(contains('auto-backup-1.json')));
          expect(names, isNot(contains('auto-backup-2.json')));
        } finally {
          await directory.delete(recursive: true);
        }
      },
    );
  }

  testWidgets('settings sections change automatic backup and report defaults', (
    tester,
  ) async {
    var settings = const GakujoAutoBackupSettings();
    var enabled = true;
    var sort = GakujoReportInitialSort.deadline;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: StatefulBuilder(
              builder: (_, setState) => Column(
                children: [
                  GakujoAutoBackupSection(
                    settings: settings,
                    enabled: enabled,
                    onEnabledChanged: (value) => setState(() => enabled = value),
                    onIntervalChanged: (value) => setState(
                      () => settings = settings.copyWith(intervalHours: value),
                    ),
                    onGenerationsChanged: (value) => setState(
                      () => settings = settings.copyWith(generations: value),
                    ),
                  ),
                  GakujoReportInitialSortSection(
                    sort: sort,
                    onChanged: (value) => setState(() => sort = value!),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    for (final label in ['1時間', '100世代']) {
      await tester.ensureVisible(find.text(label));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }
    expect(settings.intervalHours, 1);
    expect(settings.generations, 100);
    // Five choices open from a dropdown.
    final current = find.text(GakujoReportInitialSort.deadline.label);
    await tester.ensureVisible(current);
    await tester.tap(current);
    await tester.pumpAndSettle();
    await tester.tap(find.text('学情の元の順').last);
    await tester.pumpAndSettle();
    expect(sort, GakujoReportInitialSort.original);
  });
}
