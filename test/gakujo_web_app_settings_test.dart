import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:morebettergakujo_flutter/src/download_destination_settings.dart';
import 'package:morebettergakujo_flutter/src/gakujo_app_settings.dart';
import 'package:morebettergakujo_flutter/src/gakujo_activity_store.dart';
import 'package:morebettergakujo_flutter/src/gakujo_backup_import.dart';
import 'package:morebettergakujo_flutter/src/gakujo_backup_restore.dart';
import 'package:morebettergakujo_flutter/src/gakujo_download_history_store.dart';
import 'package:morebettergakujo_flutter/src/gakujo_calendar_export.dart';
import 'package:morebettergakujo_flutter/src/gakujo_local_prefs_store.dart';
import 'package:morebettergakujo_flutter/src/gakujo_web_app.dart';
import 'package:morebettergakujo_flutter/src/secure_storage_factory.dart';
import 'package:morebettergakujo_flutter/src/secure_storage_transaction.dart';
import 'package:morebettergakujo_flutter/src/star_sync/star_sync_adapters.dart';
import 'package:morebettergakujo_flutter/src/star_sync/star_sync_config.dart';
import 'package:morebettergakujo_flutter/src/star_sync/star_sync_engine.dart';
import 'package:morebettergakujo_flutter/src/star_sync/star_sync_transport.dart';

import 'support/memory_secure_storage.dart';

void main() {
  testWidgets('fixed zoom increments one percent by button and arrow', (
    tester,
  ) async {
    var value = 799;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => GakujoFixedZoomStepper(
              value: value,
              onChanged: (next) => setState(() => value = next),
            ),
          ),
        ),
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(value, 800);
    expect(find.text('800%'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    expect(value, 800);
    await tester.tap(find.byTooltip('縮小'));
    await tester.pumpAndSettle();
    expect(value, 799);
  });

  group('local restore mirror', () {
    const backup = GakujoBackupImport(version: 2, messageExcludeKeywords: ['restored']);

    test('queued later edit survives the final bulk-state await and startup merge', () async {
      final app = await _LocalRestoreFixture.create();
      final paused = Completer<void>(), resume = Completer<void>();
      var writes = 0;
      app.storage.beforeWrite = (key) async {
        if (key == starSyncStateKey && ++writes == 2) {
          paused.complete();
          await resume.future;
        }
      };
      final restoring = app.restore(backup);
      await paused.future.timeout(const Duration(seconds: 5));
      await app.addKeyword('later');
      resume.complete();
      await restoring;
      expect(app.cache.messageExcludeKeywords, ['restored', 'later']);
      expect(await app.startupReconcile(), ['restored', 'later']);
    });

    for (final afterMutation in [false, true]) {
      test('final state failure cannot skip the committed mirror (afterMutation=$afterMutation)', () async {
        final app = await _LocalRestoreFixture.create();
        var writes = 0;
        Future<void> fail(String key) async {
          if (key == starSyncStateKey && ++writes == 2) throw StateError('Final state save failed');
        }
        if (afterMutation) {
          app.storage.afterWrite = fail;
        } else {
          app.storage.beforeWrite = fail;
        }
        await expectLater(app.restore(backup), throwsStateError);
        app.storage.beforeWrite = app.storage.afterWrite = null;
        expect(app.cache.messageExcludeKeywords, ['restored']);
        expect(app.settingsState['pendingBulkReplace'], true);
        await app.engine.resetInMemory();
        await app.engine.load();
        expect(await app.startupReconcile(), ['restored']);
      });

      for (final initial in [false, true]) {
        test('failure before local commit leaves cache and mirror unchanged '
            '(initial=$initial, afterMutation=$afterMutation)', () async {
          final app = await _LocalRestoreFixture.create();
          var failed = false;
          Future<void> fail(String key) async {
            if (!failed && key == (initial ? starSyncStateKey : _restoreKeywordsKey)) {
              failed = true;
              throw StateError('Restore write failed');
            }
          }
          if (afterMutation) {
            app.storage.afterWrite = fail;
          } else {
            app.storage.beforeWrite = fail;
          }
          final publications = app.publications;
          final mirrors = app.mirrors;
          await expectLater(app.restore(backup), throwsStateError);
          app.storage.beforeWrite = app.storage.afterWrite = null;
          expect(app.publications, publications);
          expect(app.mirrors, mirrors);
          expect(app.cache.messageExcludeKeywords, ['original']);
          expect(await app.startupReconcile(), ['original']);
        });
      }
    }

    test('disposal after local mutation still publishes model and mirrors', () async {
      final app = await _LocalRestoreFixture.create();
      app.storage.afterWrite = (key) async {
        if (key == _restoreKeywordsKey) app.mounted = false;
      };
      await app.restore(backup);
      expect(app.repaints, 0);
      expect(app.cache.messageExcludeKeywords, ['restored']);
      expect(await app.startupReconcile(), ['restored']);
    });

    test('edit queues behind the local restore mirror', () async {
      final app = await _LocalRestoreFixture.create();
      final paused = Completer<void>(), resume = Completer<void>();
      app.beforeMirror = () async { paused.complete(); await resume.future; };
      final restoring = app.restore(backup);
      await paused.future.timeout(const Duration(seconds: 5));
      var edited = false;
      final edit = app.addKeyword('later').then((_) => edited = true);
      await Future<void>.delayed(Duration.zero);
      expect(edited, false);
      resume.complete();
      await restoring;
      await edit;
      expect(await app.startupReconcile(), ['restored', 'later']);
    });

    test('partial restore preserves omitted values and startup placeholders', () async {
      final app = await _LocalRestoreFixture.create();
      app.placeholders.add(GakujoFeatureFlag.loginAutofill);
      app.cache = app.cache.copyWith(disabledFeatureFlags: app.placeholders);
      await app.restore(const GakujoBackupImport(
        version: 2, pageMode: GakujoPageMode.desktop, setupCompleted: true,
      ));
      expect(await app.startupReconcile(), ['original']);
      expect(app.cache.setupCompleted, true);
      expect(app.cache.pageMode, GakujoPageMode.desktop);
      expect(app.placeholders, {GakujoFeatureFlag.loginAutofill});
      expect((await app.local.load())!.appSettings!.disabledFeatureFlags, isEmpty);
      expect(app.settingsState['pendingBulkReplace'], isNull);
    });

    test('explicit restored flags cease being placeholders before mirroring', () async {
      final app = await _LocalRestoreFixture.create();
      app.placeholders.addAll({GakujoFeatureFlag.loginAutofill, GakujoFeatureFlag.twoFactorAutofill});
      app.cache = app.cache.copyWith(disabledFeatureFlags: app.placeholders);
      await app.restore(const GakujoBackupImport(
        version: 2, disabledFeatureFlags: {GakujoFeatureFlag.loginAutofill},
      ));
      expect(app.placeholders, isEmpty);
      expect((await app.local.load())!.appSettings!.disabledFeatureFlags,
        {GakujoFeatureFlag.loginAutofill});
      expect((await app.settings.load()).disabledFeatureFlags,
        {GakujoFeatureFlag.loginAutofill});
    });

    test('publication exception cannot remove committed restore intent or skip mirror', () async {
      final app = await _LocalRestoreFixture.create();
      app.failPublication = true;
      await app.restore(backup);
      expect(app.settingsState['pendingBulkReplace'], true);
      expect(await app.startupReconcile(), ['restored']);
    });

    test('mirror failure retains raw commit and restore intent for a later repair', () async {
      final app = await _LocalRestoreFixture.create();
      app.failMirror = true;
      await app.restore(backup);
      expect(app.settingsState['pendingBulkReplace'], true);
      expect((await app.settings.load()).messageExcludeKeywords, ['restored']);
      expect((await app.local.load())!.appSettings!.messageExcludeKeywords, ['original']);
      app.failMirror = false;
      await app.restore(backup);
      expect(await app.startupReconcile(), ['restored']);
    });

    test('post-restore effects can await engine work after the bulk callback', () async {
      final app = await _LocalRestoreFixture.create();
      await app.restore(backup);
      await app.engine.setCollectionEnabled('settings', false)
          .timeout(const Duration(seconds: 5));
      expect(app.engine.collectionEnabled('settings'), false);
      expect(await app.startupReconcile(), ['restored']);
    });

    test('supplied account guard still rolls back a late refusal', () async {
      final app = await _LocalRestoreFixture.create();
      var valid = true;
      app.storage.afterWrite = (key) async {
        if (key == _restoreKeywordsKey) valid = false;
      };
      await expectLater(app.restore(backup, beforeWrite: () {
        if (!valid) throw const StarSyncAccountMismatchException();
      }), throwsA(isA<StarSyncAccountMismatchException>()));
      expect(app.publications, 0);
      expect(await app.startupReconcile(), ['original']);
    });
  });

  group('synced settings publication', () {
    test('unmounted or stale requests never enter the commit runner', () async {
      const current = GakujoAppSettings(messageExcludeKeywords: ['current']);
      for (final mounted in [false, true]) {
        var commits = 0, restores = 0, publications = 0, mirrors = 0;
        final applied = await applyGakujoSyncedSettings(
          operations: StorageOperationQueue(),
          currentSettings: () => current,
          entries: const {'messageExcludeKeywords': ['incoming']},
          basedOn: exportStarSyncPortableSettings(mounted
              ? const GakujoAppSettings() : current),
          isMounted: () => mounted,
          restore: (_, _) async { restores++; },
          publish: (_, _) { publications++; },
          mirror: (_) async { mirrors++; },
          commit: (write) async { commits++; return write(); },
        );
        expect(applied, false);
        expect([commits, restores, publications, mirrors], [0, 0, 0, 0]);
      }
    });

    test('publication waits for final commit and preserves nonportable updates',
        () async {
      var current = const GakujoAppSettings(messageExcludeKeywords: ['before']);
      final basedOn = exportStarSyncPortableSettings(current);
      final started = Completer<void>(), finishCommit = Completer<void>();
      final events = <String>[];
      final applying = applyGakujoSyncedSettings(
        operations: StorageOperationQueue(),
        currentSettings: () => current,
        entries: const {'messageExcludeKeywords': ['after']},
        basedOn: basedOn, isMounted: () => true,
        restore: (_, _) async { events.add('restore'); },
        publish: (next, _) { current = next; events.add('publish'); },
        mirror: (_) async { events.add('mirror'); },
        commit: (write) async {
          final applied = await write();
          events.add('baseline');
          started.complete();
          await finishCommit.future;
          events.add('guard');
          return applied;
        },
      );
      await started.future;
      expect(current.messageExcludeKeywords, ['before']);
      expect(events, ['restore', 'baseline']);
      current = current.copyWith(setupCompleted: true);
      finishCommit.complete();
      expect(await applying, true);
      expect(current.messageExcludeKeywords, ['after']);
      expect(current.setupCompleted, true);
      expect(events, ['restore', 'baseline', 'guard', 'publish', 'mirror']);
    });
  });

  group('protected secret prompt gate', () {
    test('late form claims at most once on its navigation', () {
      final gate = ProtectedSecretPromptGate();
      expect(gate.claimLateLoad(1), isFalse);
      gate.waitingForForm(1);
      expect(gate.claimLateLoad(2), isFalse);
      expect(gate.claimLateLoad(1), isTrue);
      expect(gate.claimLateLoad(1), isFalse);
      gate.waitingForForm(2);
      expect(gate.claimInitialLoad(2), isTrue);
      expect(gate.claimLateLoad(2), isFalse);
    });

    test('cancellation survives navigation until background or explicit reset', () {
      final gate = ProtectedSecretPromptGate();
      gate.cancel();
      gate.waitingForForm(2);
      expect(gate.claimLateLoad(2), isFalse);
      gate.resume();
      expect(gate.paused, isTrue);
      gate.background();
      gate.resume();
      expect(gate.claimLateLoad(2), isTrue);
      gate.cancel();
      gate.reset();
      expect(gate.paused, isFalse);
    });

    test('read errors are reported once for the lifetime of the gate', () {
      final gate = ProtectedSecretPromptGate();
      expect(gate.reportReadError(), isTrue);
      gate.reset();
      gate.background();
      gate.resume();
      expect(gate.reportReadError(), isFalse);
    });
  });

  group('gakujoLoginAutofillStatus', () {
    const stopped = '自動ログイン停止中。ID とパスワードを入力してください';
    const missing = 'ログイン期限切れ。再ログインしてください';

    test('the first login does not imply that a session expired', () {
      for (final event in ['challenge', 'ready-no-submit']) {
        expect(gakujoLoginAutofillStatus(event, false, initialLogin: true), isNull);
      }
      expect(gakujoLoginAutofillStatus('challenge', true, initialLogin: true),
          '自動ログインしています');
      expect(gakujoLoginAutofillStatus('ready-no-submit', true, initialLogin: true),
          stopped);
    });

    test('reports whether a challenge has saved credentials', () {
      expect(gakujoLoginAutofillStatus('challenge', true),
          'ログインが切れました。自動ログインしています');
      expect(gakujoLoginAutofillStatus('challenge', false), missing);
    });

    test('reports a blocked submit', () {
      expect(gakujoLoginAutofillStatus('submit-blocked', true), stopped);
      expect(gakujoLoginAutofillStatus('submit-blocked', false), stopped);
    });

    test('reports why a ready form was not submitted', () {
      expect(gakujoLoginAutofillStatus('ready-no-submit', true), stopped);
      expect(gakujoLoginAutofillStatus('ready-no-submit', false), missing);
    });

    test('ignores unrelated events', () {
      expect(gakujoLoginAutofillStatus('start', true), isNull);
      expect(gakujoLoginAutofillStatus('submit', true), isNull);
    });
  });

  group('parseManualCalendarDate', () {
    test('normalizes full-width IME input before parsing', () {
      expect(parseCalendarDate('２０２６／０６／１１'), isNull);
      expect(
        parseManualCalendarDate('２０２６／０６／１１'),
        DateTime(2026, 6, 11),
      );
      expect(
        parseManualCalendarDate('２０２６/06/11'),
        DateTime(2026, 6, 11),
      );
      expect(
        parseManualCalendarDate('2026－06－11'),
        DateTime(2026, 6, 11),
      );
      expect(
        parseManualCalendarDate(' ２０２６－６－１１ '),
        DateTime(2026, 6, 11),
      );
    });

    test('rejects invalid full-width dates', () {
      expect(parseManualCalendarDate('２０２６／０２／３１'), isNull);
      expect(parseManualCalendarDate('２０２６／１３／０１'), isNull);
    });

    test('preserves ASCII parsing behavior', () {
      for (final raw in [
        '2026/01/02',
        ' 2026-1-2 ',
        '26/01/02',
        '2026/02/31',
        '2026/13/01',
        '2026.01.02',
        'not-a-date',
      ]) {
        expect(
          parseManualCalendarDate(raw),
          parseCalendarDate(raw),
          reason: raw,
        );
      }
    });
  });

  testWidgets('manual term dialog accepts full-width dates', (tester) async {
    GakujoCalendarTermRange? result;

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await showGakujoCalendarTermRangeDialog(
                context: context,
                title: 'Manual term',
                description: 'Enter a range',
                actionLabel: 'Apply',
                initialDate: DateTime(2026, 6, 1),
              );
            },
            child: const Text('Open'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), '２０２６／０６／１１');
    await tester.enterText(find.byType(TextField).at(1), '２０２６／０８／０８');
    await tester.tap(find.widgetWithText(FilledButton, 'Apply'));
    await tester.pumpAndSettle();

    expect(result?.start, DateTime(2026, 6, 11));
    expect(result?.end, DateTime(2026, 8, 8));
  });

  testWidgets('pending Drive warning offers both choices', (tester) async {
    bool? result;
    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (context) => TextButton(
        onPressed: () async => result = await showPendingDriveCheckConfirmation(context),
        child: const Text('open'),
      )),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('未確認のファイルを先に確認しますか？'), findsOneWidget);
    await tester.tap(find.text('確認する'));
    await tester.pumpAndSettle();
    expect(result, isTrue);
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('このまま続ける'));
    await tester.pumpAndSettle();
    expect(result, isFalse);
  });

  testWidgets('Linux and Windows show notification controls and reminders',
      (tester) async {
    final permission = ValueNotifier<bool?>(false);
    final keywords = TextEditingController();
    try {
      Future<void> show(TargetPlatform platform) async {
        debugDefaultTargetPlatformOverride = platform;
        await tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(children: [
                FeatureFlagsSection(
                  settings: const GakujoAppSettings(),
                  onChanged: (_, _) {},
                ),
                NotificationTopicsSection(
                  topics: const {},
                  messages: const GakujoMessageNotificationSettings(),
                  notificationsEnabled: true,
                  notificationPermission: permission,
                  remindersOnlyWhileOpen: platform == TargetPlatform.windows ||
                      platform == TargetPlatform.linux,
                  onOpenNotificationSettings: () {},
                  onChanged: (_, _) {},
                  onMessagesChanged: (_) async => true,
                  keywordController: keywords,
                  canAddKeyword: false,
                  onKeywordInputChanged: (_) {},
                  preferences: const GakujoNotificationPreferences(),
                  onPreferencesChanged: (_) async {},
                ),
              ]),
            ),
          ),
        ));
      }

      await show(TargetPlatform.linux);
      expect(find.text('通知する提出期限'), findsOneWidget);
      expect(find.text('端末の設定で通知が許可されていません'), findsOneWidget);
      expect(find.text('端末の通知設定を開く'), findsOneWidget);
      expect(find.text('締切前のリマインド'), findsOneWidget);
      expect(find.text('起動中のみ通知'), findsOneWidget);
      expect(tester.widget<SwitchListTile>(
        find.widgetWithText(SwitchListTile, '提出期限の通知'),
      ).onChanged, isNotNull);

      expect(find.text('科目ごとの通知'), findsNothing);

      await show(TargetPlatform.windows);
      expect(find.text('通知する提出期限'), findsOneWidget);
      expect(find.text('端末の設定で通知が許可されていません'), findsOneWidget);
      expect(find.text('締切前のリマインド'), findsOneWidget);
      expect(find.text('起動中のみ通知'), findsOneWidget);
      expect(tester.widget<SwitchListTile>(
        find.widgetWithText(SwitchListTile, '提出期限の通知'),
      ).onChanged, isNotNull);
    } finally {
      debugDefaultTargetPlatformOverride = null;
      await tester.pumpWidget(const SizedBox.shrink());
      permission.dispose();
      keywords.dispose();
    }
  });

  testWidgets('notification denial warning follows permission and app settings',
      (tester) async {
    final permission = ValueNotifier<bool?>(null);
    final keywords = TextEditingController();
    addTearDown(permission.dispose);
    addTearDown(keywords.dispose);
    var opened = 0;

    Future<void> show(
        {bool enabled = true, bool canOpenSettings = true}) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: NotificationTopicsSection(
              topics: const {},
              messages: const GakujoMessageNotificationSettings(),
              notificationsEnabled: enabled,
              notificationPermission: permission,
              onOpenNotificationSettings: canOpenSettings
                  ? () {
                      opened += 1;
                    }
                  : null,
              onChanged: (_, _) {},
              onMessagesChanged: (_) async => true,
              keywordController: keywords,
              canAddKeyword: false,
              onKeywordInputChanged: (_) {},
              preferences: const GakujoNotificationPreferences(),
              onPreferencesChanged: (_) async {},
            ),
          ),
        ),
      ));
    }

    final warning = find.text('端末の設定で通知が許可されていません');
    final button = find.text('端末の通知設定を開く');
    await show();
    expect(warning, findsNothing);
    expect(button, findsNothing);
    permission.value = false;
    await tester.pump();
    expect(warning, findsOneWidget);
    await tester.tap(button);
    expect(opened, 1);
    permission.value = true;
    await tester.pump();
    expect(warning, findsNothing);
    expect(button, findsNothing);
    permission.value = false;
    await show(enabled: false);
    expect(warning, findsNothing);
    expect(button, findsNothing);
    await show(canOpenSettings: false);
    expect(warning, findsOneWidget);
    expect(button, findsNothing);
    permission.value = null;
    await tester.pump();
    expect(warning, findsNothing);
  });

  test('setup rebases wizard fields onto settings loaded from Keychain', () {
    const mirrored = GakujoAppSettings(
      disabledFeatureFlags: {
        GakujoFeatureFlag.loginAutofill,
        GakujoFeatureFlag.updateNotice,
      },
    );
    final startup = macosStartupSettingsFromLocalPrefs(
      const GakujoLocalPrefs(appSettings: mirrored),
    );
    final wizard = startup.copyWith(
      downloadSaveMode: DownloadSaveMode.flatWithPickerEachTime,
      pageMode: GakujoPageMode.mobile,
      disabledFeatureFlags: {
        ...startup.disabledFeatureFlags,
        GakujoFeatureFlag.uploadCompression,
      },
    );
    const loaded = GakujoAppSettings(
      savedLoginId: 'student',
      disabledFeatureFlags: {GakujoFeatureFlag.downloadCapture},
      calendarImportSettings: GakujoCalendarImportSettings(
        method: GakujoCalendarImportMethod.icsFile,
      ),
      messageExcludeKeywords: ['除外'],
      notificationTopics: {GakujoNotificationTopic.other},
      messageNotification: GakujoMessageNotificationSettings(
        mode: GakujoMessageNotificationMode.keywords,
        keywords: ['アンケート'],
      ),
      notificationPreferences: GakujoNotificationPreferences(
        skipSubmitted: false,
        reminderOffsets: {GakujoReminderOffset.threeHours},
      ),
    );
    final settings = gakujoSettingsAfterInitialSetup(
      currentSettings: loaded,
      wizardSettings: wizard,
      placeholderFeatureFlags: startup.disabledFeatureFlags
          .difference(mirrored.disabledFeatureFlags),
      changedFeatureFlags: {GakujoFeatureFlag.uploadCompression},
    );

    expect(settings.savedLoginId, same(loaded.savedLoginId));
    expect(
        settings.calendarImportSettings, same(loaded.calendarImportSettings));
    expect(
        settings.messageExcludeKeywords, same(loaded.messageExcludeKeywords));
    expect(settings.notificationTopics, same(loaded.notificationTopics));
    expect(settings.messageNotification, same(loaded.messageNotification));
    expect(
        settings.notificationPreferences, same(loaded.notificationPreferences));
    expect(settings.downloadSaveMode, wizard.downloadSaveMode);
    expect(settings.pageMode, wizard.pageMode);
    expect(settings.disabledFeatureFlags, {
      GakujoFeatureFlag.loginAutofill,
      GakujoFeatureFlag.updateNotice,
      GakujoFeatureFlag.uploadCompression,
    });
    expect(settings.setupCompleted, isTrue);
  });

  test('setup keeps an autofill choice loaded while it was open', () {
    final startup = macosStartupSettingsFromLocalPrefs(null);
    final loaded = startup.copyWith(
      disabledFeatureFlags: {GakujoFeatureFlag.twoFactorAutofill},
    );

    final settings = gakujoSettingsAfterInitialSetup(
      currentSettings: loaded,
      wizardSettings: startup,
      placeholderFeatureFlags: startup.disabledFeatureFlags,
    );

    expect(settings.disabledFeatureFlags, {
      GakujoFeatureFlag.twoFactorAutofill,
    });
  });

  for (final unlocked in [false, true]) {
    for (final loginEnabled in [null, false, true]) {
      test(
          'setup keeps placeholder rules: unlocked=$unlocked, '
          'loginEnabled=$loginEnabled', () {
        final startup = macosStartupSettingsFromLocalPrefs(null);
        final placeholders = startup.disabledFeatureFlags;
        final changed = {
          if (loginEnabled != null) GakujoFeatureFlag.loginAutofill,
        };
        final wizard = startup.copyWith(
          disabledFeatureFlags: startup.disabledFeatureFlags.difference({
            if (loginEnabled == true) GakujoFeatureFlag.loginAutofill,
          }),
        );
        final remainingPlaceholders =
            unlocked ? <GakujoFeatureFlag>{} : placeholders.difference(changed);
        final settings = gakujoSettingsAfterInitialSetup(
          currentSettings: unlocked ? const GakujoAppSettings() : startup,
          wizardSettings: wizard,
          placeholderFeatureFlags:
              placeholders.difference(remainingPlaceholders),
          changedFeatureFlags: changed,
        );
        final persisted = gakujoSettingsForPersistence(
          wizard,
          placeholderFeatureFlags: placeholders,
          changedFeatureFlags: changed,
        );
        final expectedDisabled = {
          if (loginEnabled == false) GakujoFeatureFlag.loginAutofill,
        };

        expect(settings.disabledFeatureFlags,
            {...expectedDisabled, ...remainingPlaceholders});
        expect(settings.setupCompleted, isTrue);
        expect(persisted.disabledFeatureFlags, expectedDisabled);
      });
    }
  }

  for (final (error, attempted) in [
    (TimeoutException('keychain dialog unanswered'), false),
    (PlatformException(code: 'errSecUserCanceled'), true),
    (PlatformException(code: 'errSecAuthFailed'), true),
    (PlatformException(code: 'timeout'), true),
    (StateError('storage unavailable'), true),
  ]) {
    test('login storage attempt guard after $error', () {
      expect(
        gakujoLoginStorageLoadAttemptedAfterFailure(
          attempted: true,
          error: error,
        ),
        attempted,
      );
      expect(
        gakujoLoginStorageLoadAttemptedAfterFailure(
          attempted: false,
          error: error,
        ),
        isFalse,
      );
    });
  }

  for (final error in [
    TimeoutException('keychain dialog unanswered'),
    PlatformException(code: 'errSecUserCanceled'),
  ]) {
    test('macOS retains mirrored settings after ${error.runtimeType}',
        () async {
      const mirrored = GakujoAppSettings(
        downloadSaveMode: DownloadSaveMode.flatWithPickerEachTime,
        pageMode: GakujoPageMode.mobile,
        disabledFeatureFlags: {
          GakujoFeatureFlag.loginAutofill,
          GakujoFeatureFlag.uploadCompression,
          GakujoFeatureFlag.deadlineNotifications,
        },
        setupCompleted: true,
        calendarImportSettings: GakujoCalendarImportSettings(
          method: GakujoCalendarImportMethod.icsFile,
        ),
        messageExcludeKeywords: ['除外'],
        notificationTopics: {GakujoNotificationTopic.other},
        messageNotification: GakujoMessageNotificationSettings(
          mode: GakujoMessageNotificationMode.keywords,
          keywords: ['アンケート'],
        ),
        notificationPreferences: GakujoNotificationPreferences(
          skipSubmitted: false,
          reminderOffsets: {GakujoReminderOffset.threeHours},
        ),
      );
      final startup = macosStartupSettingsFromLocalPrefs(
        const GakujoLocalPrefs(appSettings: mirrored),
      );
      final placeholders = startup.disabledFeatureFlags
          .difference(mirrored.disabledFeatureFlags);
      final fallback = gakujoSettingsAfterStorageLoadFailure(
        currentSettings: startup,
        isMacOS: true,
        error: error,
      );

      expect(fallback, same(startup));
      expect(fallback.savedLoginId, isNull);
      expect(
          fallback.isFeatureEnabled(GakujoFeatureFlag.loginAutofill), isFalse);
      expect(fallback.isFeatureEnabled(GakujoFeatureFlag.twoFactorAutofill),
          isFalse);
      final directory =
          Directory.systemTemp.createTempSync('keychain_failure_prefs_');
      addTearDown(() => directory.deleteSync(recursive: true));
      final local = GakujoLocalPrefsStore(directory: directory);
      await local.saveAppSettings(gakujoSettingsForPersistence(
        fallback,
        placeholderFeatureFlags: placeholders,
      ));
      final persisted = (await local.load())!.appSettings!;
      expect(persisted.downloadSaveMode, mirrored.downloadSaveMode);
      expect(persisted.pageMode, mirrored.pageMode);
      expect(persisted.disabledFeatureFlags, mirrored.disabledFeatureFlags);
      expect(persisted.setupCompleted, isTrue);
      expect(persisted.calendarImportSettings.toJson(),
          mirrored.calendarImportSettings.toJson());
      expect(persisted.messageExcludeKeywords, mirrored.messageExcludeKeywords);
      expect(persisted.notificationTopics, mirrored.notificationTopics);
      expect(persisted.messageNotification.toJson(),
          mirrored.messageNotification.toJson());
      expect(persisted.notificationPreferences.toJson(),
          mirrored.notificationPreferences.toJson());
    });

    test('other platforms keep the default fallback after ${error.runtimeType}',
        () {
      final fallback = gakujoSettingsAfterStorageLoadFailure(
        currentSettings: const GakujoAppSettings(
          pageMode: GakujoPageMode.mobile,
          setupCompleted: true,
        ),
        isMacOS: false,
        error: error,
      );

      expect(fallback.pageMode, GakujoPageMode.desktop);
      expect(fallback.setupCompleted, isFalse);
      expect(fallback.savedLoginId, isNull);
      expect(
          fallback.disabledFeatureFlags,
          error is TimeoutException
              ? {
                  GakujoFeatureFlag.loginAutofill,
                  GakujoFeatureFlag.twoFactorAutofill,
                }
              : isEmpty);
    });
  }

  test('queued topic and preference saves preserve the latest local settings',
      () async {
    final directory =
        Directory.systemTemp.createTempSync('notification_prefs_');
    addTearDown(() => directory.deleteSync(recursive: true));
    final local = GakujoLocalPrefsStore(directory: directory);
    final operations = StorageOperationQueue();
    var settings = const GakujoAppSettings();
    final savingTopics = Completer<void>();
    final topicsStarted = Completer<void>();
    var preferencesStarted = false;
    final topicSave = saveGakujoSettingsChange(
      operations: operations,
      save: () async {
        topicsStarted.complete();
        await savingTopics.future;
      },
      currentSettings: () => settings,
      update: (latest) => latest.copyWith(
        notificationTopics: {GakujoNotificationTopic.other},
      ),
      apply: (latest) => settings = latest,
      mirror: local.saveAppSettings,
    );
    await topicsStarted.future;
    // Another kind of setting completes while the topic save is awaiting I/O.
    settings = settings.copyWith(
      disabledFeatureFlags: {GakujoFeatureFlag.uploadCompression},
    );
    await local.saveAppSettings(settings);
    final preferenceSave = operations.run(() => saveGakujoSettingsChange(
          save: () async {
            preferencesStarted = true;
            await local.saveAppSettings(settings.copyWith(
              notificationPreferences: const GakujoNotificationPreferences(
                reminderOffsets: {GakujoReminderOffset.threeHours},
              ),
            ));
          },
          currentSettings: () => settings,
          update: (latest) => latest.copyWith(
            notificationPreferences: const GakujoNotificationPreferences(
              reminderOffsets: {GakujoReminderOffset.threeHours},
            ),
          ),
          apply: (latest) => settings = latest,
          mirror: (_) async {},
        ));
    await Future<void>.delayed(Duration.zero);
    expect(preferencesStarted, isFalse);
    savingTopics.complete();
    await Future.wait([topicSave, preferenceSave]);

    final persisted = (await local.load())!.appSettings!;
    for (final actual in [settings, persisted]) {
      expect(actual.notificationTopics, {GakujoNotificationTopic.other});
      expect(
          actual.disabledFeatureFlags, {GakujoFeatureFlag.uploadCompression});
      expect(actual.notificationPreferences.reminderOffsets,
          {GakujoReminderOffset.threeHours});
    }
  });

  test('overlapping feature toggles merge before a pending mirror completes',
      () async {
    var settings = const GakujoAppSettings();
    final firstSave = Completer<void>();
    final secondSave = Completer<void>();
    final firstMirror = Completer<void>();
    final mirrorStarted = Completer<void>();
    final mirrored = <GakujoAppSettings>[];
    Future<void> toggle(GakujoFeatureFlag flag, Future<void> save) {
      return saveGakujoSettingsChange(
        save: () => save,
        currentSettings: () => settings,
        update: (latest) => latest.copyWith(
          disabledFeatureFlags: {...latest.disabledFeatureFlags, flag},
        ),
        apply: (latest) => settings = latest,
        mirror: (latest) async {
          mirrored.add(latest);
          if (mirrored.length == 1) {
            mirrorStarted.complete();
            await firstMirror.future;
          }
        },
      );
    }

    final first = toggle(GakujoFeatureFlag.downloadCapture, firstSave.future);
    final second =
        toggle(GakujoFeatureFlag.uploadCompression, secondSave.future);
    firstSave.complete();
    await mirrorStarted.future;
    secondSave.complete();
    await second;
    firstMirror.complete();
    await first;

    final expected = {
      GakujoFeatureFlag.downloadCapture,
      GakujoFeatureFlag.uploadCompression,
    };
    expect(settings.disabledFeatureFlags, expected);
    expect(mirrored.last.disabledFeatureFlags, expected);
  });

  test('failed notification preference save retains the saved settings',
      () async {
    var settings = const GakujoAppSettings(
      notificationPreferences: GakujoNotificationPreferences(
        reminderOffsets: {GakujoReminderOffset.threeHours},
      ),
    );
    final savedPreferences = settings.notificationPreferences;
    var mirrorCalls = 0;
    final failure = StateError('storage unavailable');
    await expectLater(
      saveGakujoSettingsChange(
        save: () async => throw failure,
        currentSettings: () => settings,
        update: (latest) => latest.copyWith(
          notificationPreferences: const GakujoNotificationPreferences(),
        ),
        apply: (latest) => settings = latest,
        mirror: (_) async {
          mirrorCalls++;
        },
      ),
      throwsA(same(failure)),
    );
    expect(settings.notificationPreferences, same(savedPreferences));
    expect(mirrorCalls, 0);
  });

  testWidgets(
      'deleting a keyword preserves the draft and only a saved add clears it',
      (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    var messages = const GakujoMessageNotificationSettings(
      mode: GakujoMessageNotificationMode.keywords,
      keywords: ['アンケート'],
    );
    var input = '';
    final addSave = Completer<void>();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(builder: (context, setState) {
          return SingleChildScrollView(
            child: NotificationTopicsSection(
              topics: const {},
              messages: messages,
              notificationsEnabled: true,
              onChanged: (_, _) {},
              onMessagesChanged: (update) async {
                final next = update(messages);
                if (next.keywords.contains('集中講義')) await addSave.future;
                setState(() => messages = next);
                return true;
              },
              keywordController: controller,
              canAddKeyword: input.trim().isNotEmpty,
              onKeywordInputChanged: (value) => setState(() => input = value),
              preferences: const GakujoNotificationPreferences(),
              onPreferencesChanged: (_) async {},
            ),
          );
        }),
      ),
    ));
    await tester.enterText(find.byType(TextField), '集中講義');
    await tester.pump();
    tester
        .widget<InputChip>(find.widgetWithText(InputChip, 'アンケート'))
        .onDeleted!();
    await tester.pump();
    expect(messages.keywords, isEmpty);
    expect(controller.text, '集中講義');
    expect(input, '集中講義');

    tester
        .widget<FilledButton>(find.widgetWithText(FilledButton, '追加'))
        .onPressed!();
    await tester.pump();
    expect(controller.text, '集中講義');
    addSave.complete();
    await tester.pump();
    expect(messages.keywords, ['集中講義']);
    expect(controller.text, isEmpty);
    expect(input, isEmpty);
  });

  testWidgets('queued notification keyword edits compose from the same build',
      (tester) async {
    var messages = const GakujoMessageNotificationSettings(
      mode: GakujoMessageNotificationMode.keywords,
      keywords: ['アンケート', '説明会'],
    );
    final controller = TextEditingController(text: '集中講義');
    addTearDown(controller.dispose);
    final firstSave = Completer<void>();
    final operations = StorageOperationQueue();
    final pending = <Future<void>>[];
    final saves = <GakujoMessageNotificationSettings>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: NotificationTopicsSection(
            topics: const {},
            messages: messages,
            notificationsEnabled: true,
            onChanged: (_, _) {},
            onMessagesChanged: (update) {
              final saved = operations.runExclusive(() async {
                final next = update(messages);
                saves.add(next);
                if (saves.length == 1) await firstSave.future;
                messages = next;
              });
              pending.add(saved);
              return saved.then((_) => true);
            },
            keywordController: controller,
            canAddKeyword: true,
            onKeywordInputChanged: (_) {},
            preferences: const GakujoNotificationPreferences(),
            onPreferencesChanged: (_) async {},
          ),
        ),
      ),
    ));

    tester
        .widget<InputChip>(find.widgetWithText(InputChip, 'アンケート'))
        .onDeleted!();
    tester
        .widget<InputChip>(find.widgetWithText(InputChip, '説明会'))
        .onDeleted!();
    tester
        .widget<FilledButton>(find.widgetWithText(FilledButton, '追加'))
        .onPressed!();
    tester
        .widget<RadioGroup<GakujoMessageNotificationMode>>(
          find.byType(RadioGroup<GakujoMessageNotificationMode>),
        )
        .onChanged(GakujoMessageNotificationMode.deadlines);
    await tester.pump();
    expect(saves, hasLength(1));
    expect(controller.text, '集中講義');
    controller.text = '別の入力';
    firstSave.complete();
    await tester.pump();
    await Future.wait(pending);

    expect(saves.map((saved) => saved.keywords), [
      ['説明会'],
      <String>[],
      ['集中講義'],
      ['集中講義'],
    ]);
    expect(messages.mode, GakujoMessageNotificationMode.deadlines);
    expect(messages.keywords, ['集中講義']);
    expect(controller.text, isEmpty);
  });

  testWidgets(
      'backup restore requires confirmation and cancellation does nothing',
      (tester) async {
    for (final confirm in [false, true]) {
      var restored = false;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                if (await showGakujoBackupRestoreConfirmation(context) ==
                    true) {
                  restored = true;
                }
              },
              child: const Text('読み込み'),
            ),
          ),
        ),
      ));

      await tester.tap(find.text('読み込み'));
      await tester.pumpAndSettle();
      expect(find.text('バックアップの復元'), findsOneWidget);
      expect(
        find.text('設定・スター・通知済み情報・ダウンロード履歴を上書きします'),
        findsOneWidget,
      );
      expect(restored, isFalse);
      await tester.tap(find.text(confirm ? '復元する' : 'キャンセル'));
      await tester.pumpAndSettle();
      expect(find.byWidgetPredicate((widget) => widget is AlertDialog), findsNothing);
      expect(restored, confirm);
    }
  });

  test('credential save returns the values captured before storage completes',
      () async {
    final store = _PendingLoginSettingsStore();
    var loginId = ' student-a ';
    var password = 'password-a';
    final saving = saveGakujoLoginCredentials(
      store: store,
      loginId: loginId,
      password: password,
    );
    loginId = 'student-b';
    password = 'password-b';
    expect(store.enabledFeatures, isEmpty);
    store.release.complete();
    final runtimeCredentials = await saving;

    expect(store.saved?.loginId, 'student-a');
    expect(store.saved?.password, 'password-a');
    expect(runtimeCredentials.loginId, store.saved?.loginId);
    expect(runtimeCredentials.password, store.saved?.password);
    expect(runtimeCredentials.loginId, isNot(loginId));
    expect(runtimeCredentials.password, isNot(password));
    expect(store.enabledFeatures, [GakujoFeatureFlag.loginAutofill]);
  });

  test('credential save recovers login autofill without changing 2FA',
      () async {
    FlutterSecureStorage.setMockInitialValues({});
    final store = GakujoAppSettingsStore(
      secureStorage: const FlutterSecureStorage(),
    );
    await store.saveDisabledFeatureFlags({
      GakujoFeatureFlag.loginAutofill,
      GakujoFeatureFlag.twoFactorAutofill,
      GakujoFeatureFlag.uploadCompression,
    });
    await store.saveSetupCompleted(true);

    await saveGakujoLoginCredentials(
      store: store,
      loginId: ' student ',
      password: 'password',
    );
    final settings = await store.load();

    expect(settings.savedLoginId, 'student');
    expect((await store.loadLoginCredentials())?.password, 'password');
    expect(settings.disabledFeatureFlags, {
      GakujoFeatureFlag.twoFactorAutofill,
      GakujoFeatureFlag.uploadCompression,
    });
    expect(settings.setupCompleted, isTrue);
  });

  test('failed credential save does not enable login autofill', () async {
    final store = _PendingLoginSettingsStore();
    final saving = saveGakujoLoginCredentials(
      store: store,
      loginId: 'student',
      password: 'password',
    );
    final failure = StateError('credential write failed');
    final check = expectLater(saving, throwsA(same(failure)));
    store.release.completeError(failure);
    await check;

    expect(store.enabledFeatures, isEmpty);
  });

  testWidgets('rapid reminder toggles compose while the first save is pending',
      (tester) async {
    var preferences = const GakujoNotificationPreferences();
    final firstSave = Completer<void>();
    final saves = <GakujoNotificationPreferences>[];
    final operations = StorageOperationQueue();
    final pending = <Future<void>>[];
    final keywords = TextEditingController();
    addTearDown(keywords.dispose);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: NotificationTopicsSection(
            topics: const {},
            messages: const GakujoMessageNotificationSettings(),
            notificationsEnabled: true,
            onChanged: (_, _) {},
            onMessagesChanged: (_) async => true,
            keywordController: keywords,
            canAddKeyword: false,
            onKeywordInputChanged: (_) {},
            preferences: preferences,
            onPreferencesChanged: (update) {
              preferences = update(preferences);
              final snapshot = preferences;
              final saved = operations.run(() async {
                saves.add(snapshot);
                if (saves.length == 1) await firstSave.future;
              });
              pending.add(saved);
              return saved;
            },
          ),
        ),
      ),
    ));

    // Both callbacks come from the same build, before the first save completes.
    tester
        .widget<FilterChip>(find.widgetWithText(FilterChip, '3日前'))
        .onSelected!(true);
    tester
        .widget<FilterChip>(find.widgetWithText(FilterChip, '3時間前'))
        .onSelected!(true);
    await tester.pump();
    expect(saves, hasLength(1));
    expect(preferences.reminderOffsets, GakujoReminderOffset.values.toSet());
    firstSave.complete();
    await tester.pump();
    await Future.wait(pending);
    expect(saves, hasLength(2));
    expect(saves.first.reminderOffsets,
        isNot(contains(GakujoReminderOffset.threeHours)));
    expect(saves.last.reminderOffsets, GakujoReminderOffset.values.toSet());
  });

  for (final secretOnly in [false, true]) {
    testWidgets(
        '${secretOnly ? '2FA' : 'login'} input survives lazy list disposal',
        (tester) async {
      final loginId = TextEditingController();
      final password = TextEditingController();
      final secret = TextEditingController();
      final scroll = ScrollController();
      addTearDown(() {
        loginId.dispose();
        password.dispose();
        secret.dispose();
        scroll.dispose();
      });
      var loginIdInput = '';
      var passwordInput = '';
      var secretInput = '';
      List<String>? saved;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ListView.builder(
            controller: scroll,
            // A zero cache makes scrolling dispose off-screen fields, which
            // this test needs; the replacement API is not on stable yet.
            // ignore: deprecated_member_use
            cacheExtent: 0,
            itemCount: 30,
            itemBuilder: (_, index) {
              if (index != 0) return const SizedBox(height: 200);
              if (secretOnly) {
                return TwoFactorSecretSection(
                  controller: secret,
                  canSave: true,
                  onChanged: (value) => secretInput = value,
                  onClear: () async {},
                  onSave: () async {
                    saved = [secretInput];
                  },
                );
              }
              return LoginCredentialsSection(
                loginIdController: loginId,
                passwordController: password,
                isConfigured: false,
                canSave: true,
                onLoginIdChanged: (value) => loginIdInput = value,
                onPasswordChanged: (value) => passwordInput = value,
                onClear: () async {},
                onSave: () async {
                  saved = [loginIdInput, passwordInput];
                },
              );
            },
          ),
        ),
      ));
      final expected =
          secretOnly ? ['JBSWY3DPEHPK3PXP'] : ['student-a', 'secret-a'];
      for (var i = 0; i < expected.length; i += 1) {
        await tester.enterText(find.byType(TextField).at(i), expected[i]);
      }
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      scroll.jumpTo(2500);
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      scroll.jumpTo(0);
      await tester.pumpAndSettle();
      for (var i = 0; i < expected.length; i += 1) {
        expect(
          tester
              .widget<TextField>(find.byType(TextField).at(i))
              .controller
              ?.text,
          expected[i],
        );
      }
      await tester.tap(find.widgetWithText(
          FilledButton, '保存'));
      await tester.pump();
      expect(saved, expected);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  group('parseCalendarDate', () {
    test('accepts supported valid date formats', () {
      expect(parseCalendarDate('2026/01/02'), DateTime(2026, 1, 2));
      expect(parseCalendarDate(' 2026-1-2 '), DateTime(2026, 1, 2));
    });

    test('completes two-digit years as 2000s', () {
      expect(parseCalendarDate('26/01/02'), DateTime(2026, 1, 2));
    });

    test('rejects nonexistent and out-of-range dates', () {
      expect(parseCalendarDate('2026/02/31'), isNull);
      expect(parseCalendarDate('2026/13/01'), isNull);
      expect(parseCalendarDate('2026/00/10'), isNull);
      expect(parseCalendarDate('2026/01/00'), isNull);
      expect(parseCalendarDate('2026/01/32'), isNull);
    });

    test('handles leap days', () {
      expect(parseCalendarDate('2024/02/29'), DateTime(2024, 2, 29));
      expect(parseCalendarDate('2023/02/29'), isNull);
    });

    test('rejects unsupported formats', () {
      expect(parseCalendarDate('2026.01.02'), isNull);
      expect(parseCalendarDate('2026/1'), isNull);
      expect(parseCalendarDate('not-a-date'), isNull);
    });
  });

  test('javaScriptResultAsBool accepts platform-specific boolean strings', () {
    expect(javaScriptResultAsBool(true), isTrue);
    expect(javaScriptResultAsBool('true'), isTrue);
    expect(javaScriptResultAsBool('"true"'), isTrue);
    expect(javaScriptResultAsBool('"false"'), isFalse);
    expect(javaScriptResultAsBool('not-json'), isFalse);
    expect(javaScriptResultAsBool(1), isTrue);
    expect(javaScriptResultAsBool(0), isFalse);
    expect(javaScriptResultAsBool('1'), isTrue);
    expect(javaScriptResultAsBool('0'), isFalse);
  });

  test('isCancelledDownloadError only treats picker cancellation as cancel',
      () {
    expect(
      isCancelledDownloadError(
        PlatformException(code: 'cancelled', message: '保存をキャンセルしました'),
      ),
      isTrue,
    );
    expect(
      isCancelledDownloadError(
        PlatformException(code: 'download_failed', message: 'timeout'),
      ),
      isFalse,
    );
  });

  test('isLikelyMacosKeychainUserDeniedError detects denial statuses', () {
    expect(
      isLikelyMacosKeychainUserDeniedError(
        PlatformException(code: 'errSecUserCanceled', message: 'User canceled'),
      ),
      isTrue,
    );
    expect(
      isLikelyMacosKeychainUserDeniedError(
        PlatformException(code: 'keychain_error', message: 'OSStatus -25293'),
      ),
      isTrue,
    );
    expect(
      isLikelyMacosKeychainUserDeniedError(
        PlatformException(code: 'timeout', message: 'Keychain timed out'),
      ),
      isFalse,
    );
  });

  test('isMissingKeychainEntitlementError detects iOS entitlement failures',
      () {
    expect(
      isMissingKeychainEntitlementError(
        PlatformException(
          code: '-34018',
          message: "A required entitlement isn't present.",
        ),
      ),
      isTrue,
    );
    expect(
      isMissingKeychainEntitlementError(
        PlatformException(code: 'timeout', message: 'Keychain timed out'),
      ),
      isFalse,
    );
  });

  test('iOS keychain recovery guidance never references macOS utilities', () {
    final guidance = secureStorageRecoveryGuidance(
      PlatformException(
        code: '-34018',
        message: "A required entitlement isn't present.",
      ),
      platform: TargetPlatform.iOS,
    );

    expect(guidance, contains('アプリを最新版へ更新'));
    expect(guidance, isNot(contains('キーチェーンアクセス.app')));
    expect(guidance, isNot(contains('再試行')));
    expect(guidance, isNot(contains('保存データをリセット')));
  });

  test('macOS keychain recovery guidance retains Keychain Access steps', () {
    final guidance = secureStorageRecoveryGuidance(
      PlatformException(code: 'errSecUserCanceled', message: 'User canceled'),
      platform: TargetPlatform.macOS,
    );

    expect(guidance, contains('キーチェーンアクセス.app'));
    expect(guidance, contains('再試行'));
  });

  test('Linux missing keyring guidance asks to install a service', () {
    final guidance = secureStorageRecoveryGuidance(
      PlatformException(code: 'KeyringLocked', message: 'KeyringLocked'),
      platform: TargetPlatform.linux,
      linuxSecretService: LinuxSecretServiceStatus.missing,
    );

    expect(guidance, contains('見つかりません'));
    expect(guidance, contains('再試行'));
    expect(guidance, contains('ログイン情報を保存せずに'));
    expect(guidance, isNot(contains('ロックされています')));
    expect(guidance, isNot(contains('保存データをリセット')));
  });

  for (final status in [
    LinuxSecretServiceStatus.running,
    LinuxSecretServiceStatus.activatable,
    LinuxSecretServiceStatus.unknown,
    null,
  ]) {
    test('Linux locked keyring guidance asks to unlock for $status', () {
      final guidance = secureStorageRecoveryGuidance(
        PlatformException(code: 'KeyringLocked', message: 'KeyringLocked'),
        platform: TargetPlatform.linux,
        linuxSecretService: status,
      );

      expect(guidance, contains('ロックされています'));
      expect(guidance, contains('ロックを解除'));
      expect(guidance, contains('再試行'));
      expect(guidance, isNot(contains('見つかりません')));
      expect(guidance, isNot(contains('保存データをリセット')));
    });
  }

  test('Linux secret service guidance names the keyring services', () {
    final guidance = secureStorageRecoveryGuidance(
      PlatformException(code: 'Libsecret error', message: 'no provider'),
      platform: TargetPlatform.linux,
    );

    expect(guidance, contains('GNOME Keyring'));
    expect(guidance, contains('再試行'));
    expect(guidance, contains('保存データをリセット'));
  });

  test('macOS keychain timeout guidance asks to answer the dialog first', () {
    final guidance = secureStorageRecoveryGuidance(
      TimeoutException('Future not completed'),
      platform: TargetPlatform.macOS,
    );

    expect(guidance, contains('常に許可'));
    expect(guidance, contains('再試行'));
    expect(guidance, isNot(contains('保存データをリセット')));
  });

  test('edge swipes map to browser back and forward navigation', () {
    expect(
      gakujoEdgeSwipeNavigation(
        startX: 8,
        viewportWidth: 400,
        delta: const Offset(100, 12),
      ),
      GakujoHistoryNavigation.back,
    );
    expect(
      gakujoEdgeSwipeNavigation(
        startX: 392,
        viewportWidth: 400,
        delta: const Offset(-100, 12),
      ),
      GakujoHistoryNavigation.forward,
    );
    expect(
      gakujoEdgeSwipeNavigation(
        startX: 200,
        viewportWidth: 400,
        delta: const Offset(120, 0),
      ),
      isNull,
    );
    expect(
      gakujoEdgeSwipeNavigation(
        startX: 8,
        viewportWidth: 400,
        delta: const Offset(100, 100),
      ),
      isNull,
    );
  });

  test('transient app messages time out even when they have an action', () {
    final snackBar = buildTransientGakujoSnackBar(
      '保存しました',
      action: SnackBarAction(label: '開く', onPressed: () {}),
    );

    expect(snackBar.duration, const Duration(seconds: 12));
    expect(snackBar.persist, isFalse);
    expect(
      buildTransientGakujoSnackBar('保存しました').duration,
      const Duration(seconds: 7),
    );
  });

  test('toolbar exposes every documented Gakujo quick jump', () {
    expect(
      GakujoQuickJumpDestination.values.map((destination) => destination.label),
      ['成績', 'レポート', '連絡通知', 'ダウンロード', 'シラバス', 'スケジュール'],
    );
  });

  test('toolbar quick jumps target their fixed desktop portal tabs', () {
    const tabIds = {
      GakujoQuickJumpDestination.grades: 'si',
      GakujoQuickJumpDestination.reports: 'en',
      GakujoQuickJumpDestination.messages: 'kj',
      GakujoQuickJumpDestination.downloads: 'sd',
      GakujoQuickJumpDestination.syllabus: 'sy',
      GakujoQuickJumpDestination.schedule: 'sch',
    };

    expect(GakujoQuickJumpDestination.values, tabIds.keys);
    for (final entry in tabIds.entries) {
      expect(entry.key.portalTabId, entry.value);
      expect(
        entry.key.portalUrl,
        'https://gakujo.iess.niigata-u.ac.jp/campusweb/'
        'campusportal.do?page=main&tabId=${entry.value}',
      );
    }
  });

  test('downloadRootLabel hides local path when includePath is false', () {
    const root = DownloadDestinationSettings(
      isConfigured: true,
      displayName: '授業資料',
      path: '/Users/student/Documents/Gakujo',
    );

    expect(downloadRootLabel(root, includePath: false), '授業資料');
    expect(
      downloadRootLabel(root, includePath: true),
      '授業資料\n/Users/student/Documents/Gakujo',
    );
  });

  test('downloadRootLabel avoids leaking path when no display name exists', () {
    const root = DownloadDestinationSettings(
      isConfigured: true,
      path: '/Users/student/Documents/Gakujo',
    );

    expect(downloadRootLabel(root, includePath: false), '設定済み');
    expect(
      downloadRootLabel(root, includePath: true),
      '/Users/student/Documents/Gakujo',
    );
  });

  testWidgets('navigation actions enable only available directions',
      (tester) async {
    var backCount = 0;
    var forwardCount = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(
            actions: [
              GakujoNavigationActions(
                canGoBack: true,
                canGoForward: false,
                onBack: () {
                  backCount += 1;
                },
                onForward: () {
                  forwardCount += 1;
                },
              ),
            ],
          ),
        ),
      ),
    );

    final backButton = find.widgetWithIcon(
      IconButton,
      LucideIcons.arrowLeftDir,
    );
    final forwardButton = find.widgetWithIcon(
      IconButton,
      LucideIcons.arrowRightDir,
    );

    expect(
      tester.widget<IconButton>(backButton).onPressed,
      isNotNull,
    );
    expect(
      tester.widget<IconButton>(forwardButton).onPressed,
      isNull,
    );

    await tester.tap(backButton);
    await tester.tap(forwardButton, warnIfMissed: false);
    await tester.pump();

    expect(backCount, 1);
    expect(forwardCount, 0);
  });

  testWidgets('toolbar navigation buttons keep hittable compact targets',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(
            toolbarHeight: 40,
            actions: [
              GakujoNavigationActions(
                canGoBack: true,
                canGoForward: true,
                onBack: () {},
                onForward: () {},
              ),
            ],
          ),
        ),
      ),
    );

    expect(
      tester.getSize(find.widgetWithIcon(IconButton, LucideIcons.arrowLeftDir)),
      const Size(40, 40),
    );
    expect(
      tester.getSize(
        find.widgetWithIcon(IconButton, LucideIcons.arrowRightDir),
      ),
      const Size(40, 40),
    );
  });

  testWidgets('toolbar reload button is always visible and compact',
      (tester) async {
    var reloadCount = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(
            toolbarHeight: 40,
            actions: [
              GakujoReloadAction(
                enabled: true,
                onReload: () {
                  reloadCount += 1;
                },
              ),
            ],
          ),
        ),
      ),
    );

    final reloadButton = find.widgetWithIcon(IconButton, LucideIcons.refreshCw);
    expect(tester.getSize(reloadButton), const Size(40, 40));
    expect(find.byTooltip(RegExp(r'^再読み込み(?: \(|$)')), findsOneWidget);
    await tester.tap(reloadButton);
    expect(reloadCount, 1);
  });

  testWidgets('toolbar zoom buttons keep hittable compact targets',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(
            toolbarHeight: 40,
            actions: [
              GakujoZoomActions(
                zoomPercent: 100,
                canZoomOut: true,
                canZoomIn: true,
                onZoomOut: () {},
                onReset: () {},
                onZoomIn: () {},
              ),
            ],
          ),
        ),
      ),
    );

    expect(
      tester.getSize(find.widgetWithIcon(IconButton, LucideIcons.minus)),
      const Size(40, 40),
    );
    expect(
      tester.getSize(find.widgetWithIcon(IconButton, LucideIcons.plus)),
      const Size(40, 40),
    );
    expect(
      tester.getSize(find.widgetWithText(TextButton, '100%')),
      const Size(56, 40),
    );
  });

  testWidgets('message exclude keyword section exposes add and remove actions',
      (tester) async {
    final controller = TextEditingController(text: '説明会');
    var changedText = '';
    var addCount = 0;
    var removedKeyword = '';

    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MessageExcludeKeywordsSection(
            keywords: const ['アンケート'],
            controller: controller,
            canAdd: true,
            onChanged: (value) {
              changedText = value;
            },
            onAdd: () async {
              addCount += 1;
            },
            onRemove: (keyword) async {
              removedKeyword = keyword;
            },
          ),
        ),
      ),
    );

    expect(find.text('通知キーワードに一致すれば表示'), findsNothing);
    expect(find.text('アンケート'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '集中講義');
    expect(changedText, '集中講義');

    await tester.tap(find.widgetWithText(FilledButton, '追加'));
    await tester.pump();
    expect(addCount, 1);

    tester.widget<InputChip>(find.byType(InputChip)).onDeleted!();
    await tester.pump();
    expect(removedKeyword, 'アンケート');
  });

  testWidgets('message exclude keyword input takes focus when section opens',
      (tester) async {
    final controller = TextEditingController();
    final focusNode = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focusNode.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SettingsExpansionSection(
            subtitle: 'セクションの説明',
            title: '連絡通知フィルタ',
            icon: Icons.filter_alt_outlined,
            focusNodeOnExpand: focusNode,
            child: MessageExcludeKeywordsSection(
              keywords: const [],
              controller: controller,
              focusNode: focusNode,
              canAdd: false,
              onChanged: (_) {},
              onAdd: () async {},
              onRemove: (_) async {},
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('連絡通知フィルタ'));
    await tester.pumpAndSettle();

    final editableText = tester.widget<EditableText>(find.byType(EditableText));
    expect(find.text('セクションの説明'), findsOneWidget);
    expect(editableText.focusNode.hasFocus, isTrue);

    tester.testTextInput.enterText('集中講義');
    await tester.pump();
    expect(controller.text, '集中講義');
  });

  testWidgets('settings expansion section hides and reveals its content',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SettingsExpansionSection(
            title: '表示設定',
            icon: Icons.web_asset_outlined,
            child: Text('表示版の設定内容'),
          ),
        ),
      ),
    );

    expect(find.text('表示設定'), findsOneWidget);
    expect(find.text('表示版の設定内容'), findsNothing);

    await tester.tap(find.text('表示設定'));
    await tester.pumpAndSettle();

    expect(find.text('表示版の設定内容'), findsOneWidget);
  });

  testWidgets('secret save is disabled until input is present', (tester) async {
    var saved = false;
    var cleared = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TwoFactorSecretSection(
            canSave: false,
            onChanged: (_) {},
            onClear: () async {
              cleared = true;
            },
            onSave: () async {
              saved = true;
            },
          ),
        ),
      ),
    );

    expect(find.text('2FA秘密鍵'), findsOneWidget);
    expect(find.textContaining('共用端末には保存しない'), findsOneWidget);
    await tester.tap(find.byIcon(LucideIcons.info));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('QRコード横のBase32を使用（6桁コード不可）'),
      findsOneWidget,
    );
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, '保存'),
          )
          .onPressed,
      isNull,
    );

    await tester.tap(find.widgetWithText(TextButton, '秘密鍵を削除'));
    await tester.pump();

    expect(saved, isFalse);
    expect(cleared, isTrue);
  });

  testWidgets('secret save calls only the secret save callback',
      (tester) async {
    var saved = false;
    var cleared = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TwoFactorSecretSection(
            canSave: true,
            onChanged: (_) {},
            onClear: () async {
              cleared = true;
            },
            onSave: () async {
              saved = true;
            },
          ),
        ),
      ),
    );

    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, '保存'),
          )
          .onPressed,
      isNotNull,
    );

    await tester.tap(find.widgetWithText(FilledButton, '保存'));
    await tester.pump();

    expect(saved, isTrue);
    expect(cleared, isFalse);
  });

  testWidgets(
      'login credentials save is disabled until both fields are present',
      (tester) async {
    var saved = false;
    var cleared = false;
    var loginId = '';
    var password = '';

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LoginCredentialsSection(
            isConfigured: false,
            canSave: false,
            onLoginIdChanged: (value) {
              loginId = value;
            },
            onPasswordChanged: (value) {
              password = value;
            },
            onClear: () async {
              cleared = true;
            },
            onSave: () async {
              saved = true;
            },
          ),
        ),
      ),
    );

    expect(find.text('ログイン自動入力'), findsOneWidget);
    expect(find.widgetWithText(Badge, '未設定'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, '保存'),
          )
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<TextButton>(
            find.widgetWithText(TextButton, 'ログイン情報を削除'),
          )
          .onPressed,
      isNotNull,
    );

    final loginIdField =
        tester.widget<TextField>(find.widgetWithText(TextField, 'ログインID'));
    final passwordField =
        tester.widget<TextField>(find.widgetWithText(TextField, 'パスワード'));
    expect(loginIdField.autofillHints, contains(AutofillHints.username));
    expect(loginIdField.keyboardType, TextInputType.emailAddress);
    expect(passwordField.autofillHints, contains(AutofillHints.password));

    await tester.enterText(find.widgetWithText(TextField, 'ログインID'), 'abc123');
    await tester.enterText(find.widgetWithText(TextField, 'パスワード'), 'secret');
    await tester.pump();

    expect(loginId, 'abc123');
    expect(password, 'secret');
    expect(saved, isFalse);
    expect(cleared, isFalse);
    await tester.tap(find.widgetWithText(TextButton, 'ログイン情報を削除'));
    await tester.pump();
    expect(cleared, isTrue);
  });

  testWidgets('returning to the app conceals a revealed password', (tester) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.android),
        home: Scaffold(
          body: LoginCredentialsSection(
            isConfigured: false,
            canSave: false,
            onLoginIdChanged: (_) {},
            onPasswordChanged: (_) {},
          ),
        ),
      ),
    );
    final password = find.widgetWithText(TextField, 'パスワード');
    await tester.enterText(password, 'example');
    await tester.tap(find.byTooltip('表示'));
    await tester.pump();
    expect(tester.widget<TextField>(password).obscureText, isFalse);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(tester.widget<TextField>(password).obscureText, isTrue);
    expect(tester.widget<EditableText>(find.byType(EditableText).last).controller.text, 'example');
  });

  testWidgets('login credentials section saves and clears configured state',
      (tester) async {
    var saved = false;
    var cleared = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LoginCredentialsSection(
            isConfigured: true,
            canSave: true,
            onLoginIdChanged: (_) {},
            onPasswordChanged: (_) {},
            onClear: () async {
              cleared = true;
            },
            onSave: () async {
              saved = true;
            },
          ),
        ),
      ),
    );

    expect(find.widgetWithText(Badge, '保存済み'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, '保存'),
          )
          .onPressed,
      isNotNull,
    );
    expect(
      tester
          .widget<TextButton>(
            find.widgetWithText(TextButton, 'ログイン情報を削除'),
          )
          .onPressed,
      isNotNull,
    );

    await tester.tap(find.widgetWithText(FilledButton, '保存'));
    await tester.pump();
    await tester.tap(find.widgetWithText(TextButton, 'ログイン情報を削除'));
    await tester.pump();

    expect(saved, isTrue);
    expect(cleared, isTrue);
  });

  testWidgets('maintenance section exposes settings and GitHub actions',
      (tester) async {
    var checkedUpdates = false;
    var createdBackup = false;
    Uri? supportLink;
    var importedFromFile = false;
    var checked = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: Column(children: [
          AppUpdateSection(settings: const GakujoAppSettings(), onFlagChanged: (_, _) {},
            onCheckUpdates: () async {
              checkedUpdates = true;
            },
          ),
          AppBackupSection(
            onCreateBackup: () async {
              createdBackup = true;
            },
            onImportSettingsFromFile: () async {
              importedFromFile = true;
            },
          ),
          SettingsActionGroup(actions: [SettingsAction(label: '保存先を確認', icon: Icons.health_and_safety_outlined, run: () async { checked = true; })]),
          AppSupportButton(onOpenUrl: (url) async => supportLink = url),
          ])),
        ),
      ),
    );

    expect(find.text('バックアップ'), findsOneWidget);
    expect(find.textContaining('ログイン情報・2FA秘密鍵は対象外'), findsOneWidget);
    expect(find.text('バックアップから復元'), findsOneWidget);

    await tester.ensureVisible(find.widgetWithText(OutlinedButton, '確認'));
    await tester.tap(find.widgetWithText(OutlinedButton, '確認'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.widgetWithText(OutlinedButton, 'バックアップを作成'),
    );
    await tester.tap(find.widgetWithText(OutlinedButton, 'バックアップを作成'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.widgetWithText(OutlinedButton, 'バックアップから復元'),
    );
    await tester.tap(find.widgetWithText(OutlinedButton, 'バックアップから復元'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.widgetWithText(OutlinedButton, '保存先を確認'));
    await tester.tap(find.widgetWithText(OutlinedButton, '保存先を確認'));
    await tester.pumpAndSettle();
    final report = find.byTooltip('報告・要望');
    await tester.ensureVisible(report);
    await tester.tap(report);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, '不具合を報告する'));
    await tester.pumpAndSettle();
    await tester.pump();

    expect(checkedUpdates, isTrue);
    expect(createdBackup, isTrue);
    expect(supportLink?.queryParameters, {'template': 'bug.yml'});
    expect(importedFromFile, isTrue);
    expect(checked, isTrue);
  });

  testWidgets('update check button reports progress and blocks duplicate taps',
      (tester) async {
    final pendingCheck = Completer<void>();
    var checkCount = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppUpdateSection(
            settings: const GakujoAppSettings(),
            onFlagChanged: (_, _) {},
            onCheckUpdates: () {
              checkCount += 1;
              return pendingCheck.future;
            },
          ),
        ),
      ),
    );

    await tester.tap(
      find.widgetWithText(OutlinedButton, '確認'),
    );
    await tester.pump();
    expect(find.text('確認中...'), findsOneWidget);
    expect(checkCount, 1);
    expect(
      tester
          .widget<OutlinedButton>(
            find.widgetWithText(OutlinedButton, '確認中...'),
          )
          .onPressed,
      isNull,
    );

    pendingCheck.complete();
    await tester.pumpAndSettle();
    expect(find.text('確認'), findsOneWidget);
  });

  testWidgets('data shortcuts section exposes stored data actions',
      (tester) async {
    final calls = <String>[];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              DownloadRecordsRow(
                onShowDownloadHistory: () async => calls.add('history'),
                onShowFailedDownloads: () async => calls.add('failed'),
                onShowCourseMaterials: () async => calls.add('materials'),
              ),
              AppDataShortcutsSection(
                onShowCachedReports: () async => calls.add('reports'),
                onShowDrafts: () async => calls.add('drafts'),
                onShowFavorites: () async => calls.add('favorites'),
                onShowDataManagement: () async => calls.add('data'),
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.byType(ListTile), findsNWidgets(5));
    final downloads = find.widgetWithText(ListTile, 'ダウンロード記録');
    for (final label in ['ダウンロード履歴', '失敗したダウンロード', '授業ごとの資料']) {
      await tester.tap(downloads);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, label));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.widgetWithText(ListTile, '保存済み課題一覧'));
    await tester.tap(find.widgetWithText(ListTile, '下書き'));
    await tester.tap(find.widgetWithText(ListTile, 'お気に入り'));
    await tester.tap(find.widgetWithText(ListTile, 'データ管理'));
    await tester.pump();

    expect(
      calls,
      [
        'history',
        'failed',
        'materials',
        'reports',
        'drafts',
        'favorites',
        'data',
      ],
    );
  });

  testWidgets('integration section exposes schedule integration action',
      (tester) async {
    var opened = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppIntegrationSection(
            onScheduleIntegration: () async {
              opened = true;
            },
          ),
        ),
      ),
    );

    await tester.tap(find.widgetWithText(SettingsNavigationRow, 'スケジュール連携'));
    await tester.pump();

    expect(opened, isTrue);
  });

  testWidgets('download destination controls show unset state', (tester) async {
    var pickCount = 0;
    var didClear = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DownloadDestinationSection(
            rootLabel: '未設定',
            isConfigured: false,
            saveMode: DownloadSaveMode.autoSortToConfiguredFolder,
            helperText: null,
            onSaveModeChanged: (_) {},
            onPick: () async {
              pickCount++;
            },
            onClear: () async {
              didClear = true;
            },
          ),
        ),
      ),
    );

    expect(find.text('ファイル保存モード'), findsOneWidget);
    expect(find.text('保存方法と保存先'), findsNothing);
    expect(find.text('ファイル保存モード'), findsOneWidget);
    expect(find.text('授業ごとに仕分けて指定フォルダに保存'), findsOneWidget);
    expect(find.text('仕分けずに指定フォルダに保存'), findsOneWidget);
    expect(find.text('保存のたびに場所を選ぶ'), findsOneWidget);
    expect(find.text('保存先フォルダ'), findsOneWidget);
    expect(find.widgetWithText(Badge, '未設定'), findsOneWidget);
    expect(find.widgetWithText(TextButton, '選択'), findsOneWidget);
    expect(find.widgetWithText(TextButton, '解除'), findsNothing);

    await tester.tap(find.widgetWithText(TextButton, '選択'));
    await tester.pump();
    expect(pickCount, 1);

    await tester.tap(find.text('保存先フォルダ'));
    await tester.pump();
    expect(pickCount, 2);
    expect(didClear, isFalse);
  });

  testWidgets('download destination clear is enabled after configuration', (
    tester,
  ) async {
    var didClear = false;
    final path = 'C:/${List.filled(40, '講義資料').join('/')}/Downloads';

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DownloadDestinationSection(
            rootLabel: path,
            isConfigured: true,
            saveMode: DownloadSaveMode.flatToConfiguredFolder,
            helperText: null,
            onSaveModeChanged: (_) {},
            onPick: () async {},
            onClear: () async {
              didClear = true;
            },
          ),
        ),
      ),
    );

    expect(find.byTooltip(path), findsOneWidget);
    expect(find.textContaining(RegExp(r'^C:/.*….*Downloads$')), findsOneWidget);
    expect(find.widgetWithText(TextButton, '変更'), findsOneWidget);
    expect(
      tester.widget<TextButton>(find.widgetWithText(TextButton, '解除')).enabled,
      isTrue,
    );

    await tester.tap(find.widgetWithText(TextButton, '解除'));
    await tester.pump();

    expect(didClear, isTrue);
  });

  testWidgets('download destination helper text is shown when provided',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DownloadDestinationSection(
            rootLabel: '未設定',
            isConfigured: false,
            saveMode: DownloadSaveMode.flatWithPickerEachTime,
            helperText: 'Google Drive は毎回保存モードを使います。',
            onSaveModeChanged: (_) {},
            onPick: () async {},
            onClear: () async {},
          ),
        ),
      ),
    );

    expect(find.text('Google Drive は毎回保存モードを使います。'), findsOneWidget);
  });

  testWidgets('page mode section offers mobile and desktop', (tester) async {
    GakujoPageMode? selected;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GakujoPageModeSection(
            pageMode: GakujoPageMode.mobile,
            onChanged: (mode) {
              selected = mode;
            },
          ),
        ),
      ),
    );

    expect(find.text('開く画面'), findsOneWidget);
    expect(find.text('表示版'), findsNothing);
    expect(find.text('モバイル版'), findsOneWidget);
    expect(find.text('デスクトップ版'), findsOneWidget);

    await tester.tap(find.text('デスクトップ版'));
    await tester.pump();

    expect(selected, GakujoPageMode.desktop);
  });
}

class _PendingLoginSettingsStore extends GakujoAppSettingsStore {
  final release = Completer<void>();
  final enabledFeatures = <GakujoFeatureFlag>[];
  GakujoLoginCredentials? saved;

  @override
  Future<void> saveLoginCredentials({
    required String loginId,
    required String password,
  }) async {
    await release.future;
    saved = GakujoLoginCredentials(loginId: loginId, password: password);
  }

  @override
  Future<void> saveFeatureEnabled(
    GakujoFeatureFlag flag, {
    required bool enabled,
  }) async {
    expect(saved, isNotNull);
    expect(enabled, isTrue);
    enabledFeatures.add(flag);
  }
}

const _restoreKeywordsKey = 'more_better_gakujo_message_exclude_keywords';

class _LocalRestoreStorage extends MemorySecureStorage {
  Future<void> Function(String key)? beforeWrite;
  Future<void> Function(String key)? afterWrite;

  @override
  Future<Map<String, String>> readAll({
    AppleOptions? iOptions, AndroidOptions? aOptions, LinuxOptions? lOptions,
    WebOptions? webOptions, AppleOptions? mOptions, WindowsOptions? wOptions,
  }) async => Map.of(values);

  @override
  Future<void> write({
    required String key, required String? value,
    AppleOptions? iOptions, AndroidOptions? aOptions, LinuxOptions? lOptions,
    WebOptions? webOptions, AppleOptions? mOptions, WindowsOptions? wOptions,
  }) async {
    await beforeWrite?.call(key);
    await super.write(key: key, value: value);
    await afterWrite?.call(key);
  }
}

class _LocalRestoreTransport implements StarSyncTransport {
  final files = <String, List<int>>{};
  @override
  Future<void> ensureDirectory(String path) async {}
  @override
  Future<List<StarSyncRemoteEntry>> list(String directory) async => [
    for (final entry in files.entries)
      if (entry.key.startsWith('$directory/'))
        StarSyncRemoteEntry(path: entry.key, etag: base64Encode(entry.value)),
  ];
  @override
  Future<StarSyncRemoteObject?> get(String path, {
    int maxBytes = starSyncDefaultMaxBytes,
  }) async => files.containsKey(path) ? StarSyncRemoteObject(bytes: files[path]!) : null;
  @override
  Future<void> put(String path, List<int> bytes, {bool createOnly = false}) async {
    if (createOnly && files.containsKey(path)) {
      throw const StarSyncTransportException(StarSyncTransportErrorKind.alreadyExists, 'exists');
    }
    files[path] = List.of(bytes);
  }
  @override
  Future<void> delete(String path) async { files.remove(path); }
  @override
  void close() {}
}

class _LocalRestoreFixture {
  _LocalRestoreFixture(Directory directory)
      : local = GakujoLocalPrefsStore(directory: directory) {
    settings = GakujoAppSettingsStore(secureStorage: storage);
    activity = GakujoActivityStore(secureStorage: storage);
    history = GakujoDownloadHistoryStore(secureStorage: storage);
    final remote = _LocalRestoreTransport();
    engine = StarSyncEngine(
      loginId: () => 'student', activityStore: activity,
      secureStorage: storage, transportFactory: (_) => remote,
      collections: [StarSyncSettingsCollection(
        read: () async => exportStarSyncPortableSettings(cache),
        // Setup has only this device's unchanged local values; these tests
        // exercise explicit bulk restore, not incoming sync application.
        apply: (_, {required basedOn, stillCurrent}) async => true,
      )],
    );
  }

  static Future<_LocalRestoreFixture> create() async {
    final directory = await Directory.systemTemp.createTemp('local-restore-prefs-');
    addTearDown(() => directory.delete(recursive: true));
    final app = _LocalRestoreFixture(directory);
    addTearDown(app.engine.dispose);
    await app.settings.saveMessageExcludeKeywords(['original']);
    await app.local.saveAppSettings(app.cache);
    await app.engine.setUpWithDrive(const StarSyncConfig());
    return app;
  }

  final storage = _LocalRestoreStorage();
  final operations = StorageOperationQueue();
  final GakujoLocalPrefsStore local;
  late final GakujoAppSettingsStore settings;
  late final GakujoActivityStore activity;
  late final GakujoDownloadHistoryStore history;
  late final StarSyncEngine engine;
  GakujoAppSettings cache = const GakujoAppSettings(messageExcludeKeywords: ['original']);
  final placeholders = <GakujoFeatureFlag>{};
  bool mounted = true, failPublication = false, failMirror = false;
  int publications = 0, mirrors = 0, repaints = 0;
  Future<void> Function()? beforeMirror;
  Map get settingsState => jsonDecode(storage.values[starSyncStateKey]!)['collectionStates']['settings'];

  Future<void> restore(GakujoBackupImport backup, {void Function()? beforeWrite}) {
    final collections = restoredSyncCollections(backup, starSyncPortableSettingKeys.toSet());
    return engine.withBulkReplace(() async {
    await restoreGakujoSettingsLocally(
      operations: operations, backup: backup, currentSettings: () => cache,
      restore: () => restoreGakujoBackup(
        backup: backup, settingsStore: settings, historyStore: history,
        activityStore: activity, beforeWrite: beforeWrite,
        isAllowedUrl: (_) => false, isAllowedNavigationUrl: (_) => false,
      ),
      publish: (next, flagsRestored) {
        publications++;
        if (failPublication) throw StateError('Publication failed');
        if (flagsRestored) placeholders.clear();
        cache = next;
        if (mounted) repaints++;
      },
      mirror: (next) async {
        mirrors++;
        final hook = beforeMirror;
        beforeMirror = null;
        await hook?.call();
        if (failMirror) throw StateError('Mirror unavailable');
        await local.saveAppSettings(gakujoSettingsForPersistence(
          next, placeholderFeatureFlags: placeholders,
        ));
      },
    );
    }, stars: false, collections: collections, collectionKeysAfterRestore: {
      if (collections['settings'] != null) 'settings': collections['settings']!,
    });
  }

  Future<void> addKeyword(String value) => operations.runExclusive(() async {
    final next = cache.copyWith(messageExcludeKeywords: [...cache.messageExcludeKeywords, value]);
    cache = next;
    await local.saveAppSettings(next);
    await settings.saveMessageExcludeKeywords(next.messageExcludeKeywords);
  });

  Future<List<String>> startupReconcile() async {
    final secure = await settings.load();
    final merged = mergeMacosLocalMessageFiltersWithSecureSettings(
      secureSettings: secure, localPrefs: await local.load(),
    );
    await settings.saveMessageExcludeKeywords(merged.messageExcludeKeywords);
    return (await settings.load()).messageExcludeKeywords;
  }
}
