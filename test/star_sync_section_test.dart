import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/star_sync/star_sync_config.dart';
import 'package:morebettergakujo_flutter/src/star_sync/star_sync_engine.dart';
import 'package:morebettergakujo_flutter/src/star_sync/star_sync_google_auth.dart';
import 'package:morebettergakujo_flutter/src/widgets/star_sync_section.dart';
import 'package:morebettergakujo_flutter/src/widgets/settings_sections.dart';

void main() {
  Widget section(
    ValueNotifier<StarSyncStatusSnapshot> status, {
    bool boundEmailMissing = false,
    int Function()? accountGeneration,
    Future<void> Function()? onCreateFileBackup,
    Future<void> Function()? onImportBackupFile,
    bool Function(String)? collectionEnabled,
    Future<void> Function(String, bool)? onCollectionChanged,
    bool googleAvailable = false,
    bool google = false,
    ValueChanged<bool>? onBusyChanged,
    VoidCallback? onOpenLoginSettings,
    Future<void> Function()? onBackup,
    Future<List<StarSyncBackupInfo>> Function()? onListBackups,
    Future<void> Function(String)? onRestoreBackup,
    Future<void> Function()? onResetWithDrive,
    Future<List<StarSyncDeviceInfo>> Function()? onListDevices,
    Future<void> Function(String)? onDeleteDevice,
    Future<StarSyncDriveSetup> Function({
      required Map<String, String> clearLocalStars,
      required String expectedAccount,
      required int expectedGeneration,
      required VoidCallback onSignedIn,
    })?
    onGoogleSignIn,
    Future<int> Function()? onLocalStarCount,
    Future<Map<String, int?>> Function()? onLocalCollectionCounts,
    Future<Map<String, String>> Function()? onSnapshotLocalStars,
    Future<void> Function()? onGoogleReSignIn,
    Future<void> Function()? onGoogleSignOut,
    Future<void> Function()? onGoogleSetupAbandoned,
    VoidCallback? onGoogleCancelSignIn,
    Future<void> Function()? onResumeKeepingLocal,
    Future<void> Function()? onResumeDiscardingLocal,
    Future<StarSyncDriveSetup> Function({
      required bool resetExisting,
      required Map<String, String> clearLocalStars,
      required String expectedAccount,
      required int expectedGeneration,
    })?
    onSetUpWithDrive,
  }) => MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: StarSyncSection(
          status: status,
          onBusyChanged: onBusyChanged,
          onOpenLoginSettings: onOpenLoginSettings,
          onCreateFileBackup: onCreateFileBackup,
          onImportBackupFile: onImportBackupFile,
          onBackup: onBackup,
          onListBackups: onListBackups,
          onRestoreBackup: onRestoreBackup,
          collectionEnabled: collectionEnabled,
          onCollectionChanged: onCollectionChanged,
          googleAvailable: googleAvailable,
          googleEmail: () => boundEmailMissing
              ? null
              : google
              ? 'user@example.com'
              : null,
          onGoogleSignIn:
              onGoogleSignIn ??
              ({
                required clearLocalStars,
                required expectedAccount,
                required expectedGeneration,
                required onSignedIn,
              }) async => StarSyncDriveSetup.created,
          onGoogleSignOut: onGoogleSignOut ?? () async {},
          onGoogleSetupAbandoned: onGoogleSetupAbandoned,
          onGoogleReSignIn: onGoogleReSignIn ?? () async {},
          onGoogleCancelSignIn: onGoogleCancelSignIn,
          onLocalStarCount: onLocalStarCount ?? () async => 0,
          onLocalCollectionCounts: onLocalCollectionCounts,
          onSnapshotLocalStars:
              onSnapshotLocalStars ?? () async => {'id': 'time'},
          onRequireAccount: () => 'account',
          onAccountGeneration: accountGeneration ?? () => 7,
          onSetUpWithDrive:
              onSetUpWithDrive ??
              ({
                required resetExisting,
                required clearLocalStars,
                required expectedAccount,
                required expectedGeneration,
              }) async => StarSyncDriveSetup.created,
          onResetWithDrive: onResetWithDrive ?? () async {},
          onSyncNow: () async {},
          onResumeKeepingLocal: onResumeKeepingLocal ?? () async {},
          onResumeDiscardingLocal: onResumeDiscardingLocal ?? () async {},
          onListDevices: onListDevices ?? () async => <StarSyncDeviceInfo>[],
          onDeleteDevice: onDeleteDevice ?? (_) async {},
          onDisable: ({deleteOwnRemoteFile = false}) async {},
        ),
      ),
    ),
  );

  testWidgets('backup source and destination are selected before running', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final status = ValueNotifier(const StarSyncStatusSnapshot(enabled: true));
    addTearDown(status.dispose);
    final calls = <String>[];
    await tester.pumpWidget(
      section(
        status,
        onCreateFileBackup: () async => calls.add('create file'),
        onImportBackupFile: () async => calls.add('import file'),
        onBackup: () async => calls.add('create drive'),
        onListBackups: () async {
          calls.add('list drive');
          return [];
        },
        onRestoreBackup: (_) async {},
      ),
    );
    expect(find.widgetWithText(OutlinedButton, '今すぐ同期'), findsOneWidget);
    expect(find.widgetWithText(ListTile, '同期の管理'), findsOneWidget);
    Future<void> openChoice(String label) async {
      final row = find.widgetWithText(ListTile, label);
      await tester.ensureVisible(row);
      await tester.tap(row);
      await tester.pumpAndSettle();
    }

    await openChoice('バックアップを作成');
    await tester.tap(find.text('キャンセル'));
    await tester.pumpAndSettle();
    expect(calls, isEmpty);
    for (final (group, option) in [
      ('バックアップを作成', 'ファイルに保存'),
      ('バックアップを作成', 'Google ドライブに保存'),
      ('バックアップから復元', 'ファイルから読み込み'),
      ('バックアップから復元', 'Google ドライブから復元'),
    ]) {
      await openChoice(group);
      await tester.tap(find.widgetWithText(ListTile, option));
      await tester.pumpAndSettle();
    }
    expect(calls, ['create file', 'create drive', 'import file', 'list drive']);
  });

  testWidgets('backup actions list and select backups', (tester) async {
    final status = ValueNotifier(const StarSyncStatusSnapshot(enabled: true));
    addTearDown(status.dispose);
    var uploads = 0;
    String? selected;
    await tester.pumpWidget(
      section(
        status,
        onBackup: () async {
          uploads++;
        },
        onListBackups: () async => [
          const StarSyncBackupInfo(deviceId: 'a', isThisDevice: true),
          const StarSyncBackupInfo(deviceId: 'b', isThisDevice: false),
        ],
        onRestoreBackup: (id) async {
          selected = id;
        },
      ),
    );
    await tester.ensureVisible(find.text('バックアップを作成'));
    await tester.tap(find.text('バックアップを作成'));
    await tester.pumpAndSettle();
    expect(uploads, 1);
    await tester.tap(find.text('バックアップから復元'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('他の端末'));
    expect(find.text('この端末'), findsOneWidget);
    await tester.tap(find.text('他の端末'));
    await tester.pumpAndSettle();
    expect(selected, isNull);
    expect(find.text('バックアップの復元'), findsOneWidget);
    await tester.tap(find.text('キャンセル'));
    await tester.pumpAndSettle();
    expect(selected, isNull);
    await tester.tap(find.text('他の端末'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('復元する'));
    await tester.pumpAndSettle();
    expect(selected, 'b');
  });

  for (final phase in ['load', 'confirm', 'disabled']) {
    testWidgets('backup list expires when account changes during $phase',
        (tester) async {
      const enabled = StarSyncStatusSnapshot(enabled: true);
      final status = ValueNotifier(enabled);
      addTearDown(status.dispose);
      var generation = 1;
      var restores = 0;
      final result = Completer<List<StarSyncBackupInfo>>();
      await tester.pumpWidget(section(
        status,
        accountGeneration: () => generation,
        onBackup: () async {},
        onListBackups: () => result.future,
        onRestoreBackup: (_) async => restores++,
      ));
      await tester.ensureVisible(find.text('バックアップから復元'));
      await tester.tap(find.text('バックアップから復元'));
      await tester.pump();
      if (phase == 'load') generation++;
      result.complete([
        const StarSyncBackupInfo(deviceId: 'device-a', isThisDevice: false),
      ]);
      await tester.pumpAndSettle();
      if (phase == 'confirm') {
        await tester.ensureVisible(find.text('他の端末'));
        await tester.tap(find.text('他の端末'));
        await tester.pumpAndSettle();
        generation++;
        await tester.tap(find.text('復元する'));
        await tester.pumpAndSettle();
        expect(restores, 0);
        expect(find.textContaining('バックアップを選び直してください'), findsOneWidget);
      }
      if (phase == 'disabled') {
        expect(find.text('他の端末'), findsOneWidget);
        status.value = const StarSyncStatusSnapshot();
        status.value = enabled;
        await tester.pumpAndSettle();
      }
      expect(find.text('他の端末'), findsNothing);
    });
  }

  testWidgets('device removal warns about the backup and expires its row',
      (tester) async {
    final status = ValueNotifier(const StarSyncStatusSnapshot(enabled: true));
    addTearDown(status.dispose);
    final removed = <String>[];
    var reads = 0;
    await tester.pumpWidget(section(
      status,
      onBackup: () async {},
      onListBackups: () async => [
        const StarSyncBackupInfo(deviceId: 'other', isThisDevice: false),
      ],
      onRestoreBackup: (_) async {},
      onListDevices: () async {
        if (++reads == 2) throw StateError('offline');
        return [const StarSyncDeviceInfo(deviceId: 'other', isThisDevice: false)];
      },
      onDeleteDevice: (id) async => removed.add(id),
    ));
    for (final label in ['バックアップから復元', '同期の管理', '端末の一覧']) {
      await tester.ensureVisible(find.text(label));
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.byTooltip('削除'));
    await tester.pumpAndSettle();
    expect(find.textContaining('同期ファイルとバックアップ'), findsOneWidget);
    await tester.tap(find.text('削除'));
    await tester.pumpAndSettle();
    expect(removed, ['other']);
    expect(find.byTooltip('削除'), findsNothing);
    expect(find.text('再読み込み'), findsOneWidget);
    await tester.tap(find.text('閉じる'));
    await tester.pumpAndSettle();
    expect(find.text('他の端末'), findsNothing);
  });

  testWidgets('new backup clears an old empty listing', (tester) async {
    final status = ValueNotifier(const StarSyncStatusSnapshot(enabled: true));
    addTearDown(status.dispose);
    await tester.pumpWidget(section(
      status,
      onBackup: () async {},
      onListBackups: () async => [],
      onRestoreBackup: (_) async {},
    ));
    await tester.ensureVisible(find.text('バックアップから復元'));
    await tester.tap(find.text('バックアップから復元'));
    await tester.pumpAndSettle();
    expect(find.text('バックアップはありません'), findsOneWidget);
    await tester.tap(find.text('バックアップを作成'));
    await tester.pumpAndSettle();
    expect(find.text('バックアップはありません'), findsNothing);
  });

  for (final resetFails in [false, true]) {
    testWidgets('listed backups after reset (fails: $resetFails)', (tester) async {
      final status = ValueNotifier(const StarSyncStatusSnapshot(enabled: true));
      addTearDown(status.dispose);
      var resets = 0;
      await tester.pumpWidget(
        section(
          status,
          onBackup: () async {},
          onListBackups: () async => [
            const StarSyncBackupInfo(deviceId: 'a', isThisDevice: true),
            const StarSyncBackupInfo(deviceId: 'b', isThisDevice: false),
          ],
          onRestoreBackup: (_) async {},
          onResetWithDrive: () async {
            resets++;
            if (resetFails) throw StateError('reset failed');
          },
        ),
      );
      await tester.ensureVisible(find.text('バックアップから復元'));
      await tester.tap(find.text('バックアップから復元'));
      await tester.pumpAndSettle();
      expect(find.text('この端末'), findsOneWidget);
      expect(find.text('他の端末'), findsOneWidget);
      await tester.ensureVisible(find.text('同期の管理'));
      await tester.tap(find.text('同期の管理'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('同期データをリセット'));
      await tester.pumpAndSettle();
      expect(resets, 0);
      await tester.tap(find.text('リセット'));
      await tester.pumpAndSettle();
      expect(resets, 1);
      expect(find.text('この端末'), resetFails ? findsOneWidget : findsNothing);
      expect(find.text('他の端末'), resetFails ? findsOneWidget : findsNothing);
    });
  }

  testWidgets('Drive download switch renders value and invokes callback', (tester) async {
    bool? requested;
    Widget drive(bool value) => MaterialApp(home: Scaffold(body: DriveDownloadSwitch(
      value: value, signingIn: false, enabled: true, onChanged: (value) => requested = value,
    )));
    await tester.pumpWidget(drive(false));
    await tester.tap(find.byType(SwitchListTile));
    expect(requested, isTrue);
    await tester.pumpWidget(drive(true));
    expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value, isTrue);
  });

  testWidgets('busy is set while an action runs and cleared on dispose', (
    tester,
  ) async {
    final status = ValueNotifier(
      const StarSyncStatusSnapshot(
        enabled: true,
        status: StarSyncStatus.accountReturned,
      ),
    );
    final busy = <bool>[];
    final pending = Completer<void>();
    await tester.pumpWidget(
      section(
        status,
        onBusyChanged: busy.add,
        onResumeKeepingLocal: () => pending.future,
      ),
    );
    await tester.tap(find.text('同期を再開'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('変更も同期して再開'));
    await tester.pump();
    expect(busy, [true]);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
    expect(busy, [true, false]);
    pending.complete();
    await tester.pump();
    expect(busy, [true, false]);
    status.dispose();
  });

  testWidgets('collection switches invoke the callback', (tester) async {
    final status = ValueNotifier(const StarSyncStatusSnapshot(enabled: true));
    final enabled = <String, bool>{};
    await tester.pumpWidget(
      section(
        status,
        collectionEnabled: (name) => enabled[name] ?? true,
        onCollectionChanged: (name, value) async {
          enabled[name] = value;
        },
      ),
    );
    expect(find.byKey(const ValueKey('appearance')), findsNothing);
    expect(find.text('テーマと配色'), findsNothing);
    for (final entry in const {
      'favorites': 'お気に入り',
      'settings': '設定',
      'report-drafts': 'レポート下書き',
      'notified-deadlines': '通知済みの締切',
    }.entries) {
      await tester.ensureVisible(find.byKey(ValueKey(entry.key)));
      expect(find.text(entry.value), findsOneWidget);
      await tester.tap(find.byKey(ValueKey(entry.key)));
      await tester.pumpAndSettle();
      expect(enabled[entry.key], isFalse);
    }
    status.dispose();
  });

  testWidgets('account return asks before discarding local changes', (
    tester,
  ) async {
    var kept = 0;
    var discarded = 0;
    final status = ValueNotifier(
      const StarSyncStatusSnapshot(
        enabled: true,
        status: StarSyncStatus.accountReturned,
      ),
    );
    await tester.pumpWidget(
      section(
        status,
        onResumeKeepingLocal: () async {
          kept++;
        },
        onResumeDiscardingLocal: () async {
          discarded++;
        },
      ),
    );
    expect(
      find.text('停止中にこの端末で行った変更も同期しますか？'),
      findsOneWidget,
    );
    await tester.tap(find.text('同期を再開'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('変更も同期して再開'));
    await tester.pumpAndSettle();
    expect(kept, 1);
    await tester.tap(find.text('同期を再開'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('変更を取り消して再開'));
    await tester.pumpAndSettle();
    expect(find.text('停止中に付け外ししたスターを元に戻します'), findsOneWidget);
    expect(discarded, 0);
    await tester.tap(find.text('戻して再開'));
    await tester.pumpAndSettle();
    expect(discarded, 1);
    expect(find.text('同期を無効にする'), findsOneWidget);
  });

  testWidgets('legacy sync shows a single reset entry', (tester) async {
    final status = ValueNotifier(
      const StarSyncStatusSnapshot(
        enabled: true,
        status: StarSyncStatus.needsLegacyReset,
      ),
    );
    addTearDown(status.dispose);
    await tester.pumpWidget(section(status));
    expect(find.text('作り直す'), findsOneWidget);
    await tester.tap(find.text('同期の管理'));
    await tester.pumpAndSettle();
    expect(find.text('端末の一覧'), findsOneWidget);
    expect(find.text('同期を無効にする'), findsOneWidget);
    expect(find.text('同期データをリセット'), findsNothing);
  });

  testWidgets('enabled state shows partial sync as a warning', (tester) async {
    final status = ValueNotifier(
      const StarSyncStatusSnapshot(
        enabled: true,
        status: StarSyncStatus.ok,
        lastError: '一部の端末のデータを読めませんでした（2台）',
      ),
    );
    addTearDown(status.dispose);
    await tester.pumpWidget(section(status));
    expect(find.text('まだ同期していません'), findsOneWidget);
    expect(find.text('一部の端末のデータを読めませんでした（2台）'), findsOneWidget);
    status.value = const StarSyncStatusSnapshot(
      enabled: true,
      status: StarSyncStatus.ok,
    );
    await tester.pump();
    expect(find.text('一部の端末のデータを読めませんでした（2台）'), findsNothing);
  });

  testWidgets('disabled state offers setup', (tester) async {
    final status = ValueNotifier(const StarSyncStatusSnapshot());
    addTearDown(status.dispose);
    await tester.pumpWidget(section(status));
    expect(find.text('Google ドライブで同期'), findsNothing);
    expect(find.text('Google ドライブ同期は利用できません'), findsOneWidget);
    expect(find.textContaining('共用端末'), findsNothing);
    expect(find.byType(FilledButton), findsNothing);
    await tester.pumpWidget(section(status, googleAvailable: true));
    expect(find.text('Google ドライブで同期'), findsOneWidget);
  });

  testWidgets('double setup tap while counts load starts setup once', (tester) async {
    final status = ValueNotifier(const StarSyncStatusSnapshot());
    addTearDown(status.dispose);
    final counts = Completer<int>();
    final setup = Completer<StarSyncDriveSetup>();
    final busy = <bool>[];
    var countLoads = 0;
    var setups = 0;
    await tester.pumpWidget(
      section(
        status,
        googleAvailable: true,
        onBusyChanged: busy.add,
        onLocalStarCount: () {
          countLoads++;
          return counts.future;
        },
        onGoogleSignIn: ({
          required clearLocalStars,
          required expectedAccount,
          required expectedGeneration,
          required onSignedIn,
        }) {
          setups++;
          return setup.future;
        },
      ),
    );
    final button = find.widgetWithText(FilledButton, 'Google ドライブで同期');
    await tester.tap(button);
    await tester.tap(button);
    expect(countLoads, 1);
    expect(busy, [true]);
    await tester.pump();
    expect(tester.widget<FilledButton>(button).onPressed, isNull);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    counts.complete(3);
    await tester.pumpAndSettle();
    expect(find.text('この端末のスター（3件）'), findsOneWidget);
    expect(busy, [true]);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    await tester.tap(find.text('含めて同期する'));
    await tester.pump();
    expect(setups, 1);
    expect(busy, [true]);
    expect(tester.widget<FilledButton>(button).onPressed, isNull);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    setup.complete(StarSyncDriveSetup.created);
    await tester.pumpAndSettle();
    expect(
      find.byWidgetPredicate((widget) => widget is AlertDialog),
      findsNothing,
    );
    expect(setups, 1);
    expect(busy, [true, false]);
    expect(tester.widget<FilledButton>(button).onPressed, isNotNull);
  });

  testWidgets('Google setup releases busy when loading counts fails', (tester) async {
    final status = ValueNotifier(const StarSyncStatusSnapshot());
    addTearDown(status.dispose);
    final busy = <bool>[];
    await tester.pumpWidget(
      section(
        status,
        googleAvailable: true,
        onBusyChanged: busy.add,
        onLocalCollectionCounts: () async => throw StateError('counts failed'),
      ),
    );
    await tester.tap(find.text('Google ドライブで同期'));
    await tester.pumpAndSettle();
    expect(busy, [true, false]);
    expect(find.text('接続できませんでした'), findsOneWidget);
    expect(find.byWidgetPredicate((widget) => widget is AlertDialog), findsNothing);
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNotNull);
  });

  testWidgets('Google setup shows the account requirement', (tester) async {
    var opened = 0;
    final status = ValueNotifier(const StarSyncStatusSnapshot());
    addTearDown(status.dispose);
    await tester.pumpWidget(
      section(
        status,
        googleAvailable: true,
        onGoogleSignIn: ({
          required clearLocalStars,
          required expectedAccount,
          required expectedGeneration,
          required onSignedIn,
        }) async => throw const StarSyncAccountRequiredException(),
        onOpenLoginSettings: () => opened++,
      ),
    );
    await tester.tap(find.text('Google ドライブで同期'));
    await tester.pumpAndSettle();
    // The local data choice is always asked now (settings always exist).
    await tester.tap(find.text('含めて同期する'));
    await tester.pumpAndSettle();
    expect(find.text('ログインIDが保存されていません'), findsOneWidget);
    await tester.tap(find.text('ログインIDを保存'));
    expect(opened, 1);
  });

  testWidgets('enabled state shows last sync time', (tester) async {
    final status = ValueNotifier(
      StarSyncStatusSnapshot(
        enabled: true,
        status: StarSyncStatus.ok,
        lastSyncAt: DateTime(2026, 10, 31, 12, 34),
      ),
    );
    addTearDown(status.dispose);
    await tester.pumpWidget(section(status));
    expect(find.text('最終同期: 2026/10/31 12:34'), findsOneWidget);
  });

  testWidgets('enabled state shows cooldown', (tester) async {
    final until = DateTime.now().add(const Duration(hours: 1));
    final status = ValueNotifier(
      StarSyncStatusSnapshot(enabled: true, cooldownUntil: until),
    );
    addTearDown(status.dispose);
    await tester.pumpWidget(section(status));
    final hour = until.hour.toString().padLeft(2, '0');
    final minute = until.minute.toString().padLeft(2, '0');
    expect(find.text('混雑のため、$hour:$minute まで同期を控えています'), findsOneWidget);
  });

  testWidgets('account mismatch offers only disable', (tester) async {
    final status = ValueNotifier(const StarSyncStatusSnapshot(
      enabled: true, status: StarSyncStatus.accountMismatch,
    ));
    addTearDown(status.dispose);
    await tester.pumpWidget(section(status, google: true));
    expect(find.text('ログインIDが異なるため同期停止中'), findsOneWidget);
    expect(find.text('同期を無効にする'), findsOneWidget);
    expect(find.text('今すぐ同期'), findsNothing);
    expect(find.text('同期データをリセット'), findsNothing);
  });

  testWidgets('legacy data offers recreation', (tester) async {
    final status = ValueNotifier(const StarSyncStatusSnapshot(
      enabled: true, status: StarSyncStatus.needsLegacyReset,
    ));
    addTearDown(status.dispose);
    await tester.pumpWidget(section(status, google: true));
    expect(find.textContaining('同期データを読み込めません'), findsOneWidget);
    expect(find.text('作り直す'), findsOneWidget);
  });

  testWidgets('Google account appears without an add-device action', (tester) async {
    final status = ValueNotifier(const StarSyncStatusSnapshot(enabled: true));
    addTearDown(status.dispose);
    await tester.pumpWidget(section(status, google: true));
    expect(find.textContaining('user@example.com'), findsOneWidget);
    expect(find.text('別の端末を追加'), findsNothing);
  });

  testWidgets('cancelling legacy recreation signs out', (tester) async {
    final status = ValueNotifier(const StarSyncStatusSnapshot());
    addTearDown(status.dispose);
    var signedOut = false;
    await tester.pumpWidget(section(
      status,
      googleAvailable: true,
      onGoogleSignIn: ({required clearLocalStars, required expectedAccount,
        required expectedGeneration,
        required onSignedIn,
      }) async => StarSyncDriveSetup.needsLegacyReset,
      onGoogleSignOut: () async { signedOut = true; },
    ));
    await tester.tap(find.text('Google ドライブで同期'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('含めて同期する'));
    await tester.pumpAndSettle();
    expect(find.text('以前の同期データ'), findsOneWidget);
    await tester.tap(find.text('キャンセル'));
    await tester.pumpAndSettle();
    expect(signedOut, isTrue);
  });

  for (final failRecreation in [false, true]) {
    testWidgets(failRecreation
        ? 'failed legacy recreation uses setup abandonment cleanup'
        : 'cancelling legacy recreation uses setup abandonment cleanup', (tester) async {
      final status = ValueNotifier(const StarSyncStatusSnapshot());
      addTearDown(status.dispose);
      var abandoned = 0;
      var signedOut = 0;
      var resets = 0;
      final busy = <bool>[];
      await tester.pumpWidget(section(
        status,
        googleAvailable: true,
        onBusyChanged: busy.add,
        onGoogleSignIn: ({required clearLocalStars, required expectedAccount,
          required expectedGeneration,
          required onSignedIn,
        }) async => StarSyncDriveSetup.needsLegacyReset,
        onGoogleSignOut: () async { signedOut++; },
        onGoogleSetupAbandoned: () async { abandoned++; },
        onSetUpWithDrive: ({required resetExisting, required clearLocalStars,
          required expectedAccount, required expectedGeneration}) async {
          resets++;
          throw StateError('setup failed');
        },
      ));
      await tester.tap(find.text('Google ドライブで同期'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('含めて同期する'));
      await tester.pumpAndSettle();
      expect(find.text('以前の同期データ'), findsOneWidget);
      expect(abandoned, 0);
      await tester.tap(find.text(failRecreation ? '作り直す' : 'キャンセル'));
      await tester.pumpAndSettle();
      expect(abandoned, 1);
      expect(signedOut, 0);
      expect(resets, failRecreation ? 1 : 0);
      expect(busy, [true, false]);
      expect(find.text('接続できませんでした'), failRecreation ? findsOneWidget : findsNothing);
    });
  }

  testWidgets('shows collection counts even with no stars', (tester) async {
    final status = ValueNotifier(const StarSyncStatusSnapshot());
    addTearDown(status.dispose);
    await tester.pumpWidget(
      section(
        status,
        googleAvailable: true,
        onLocalCollectionCounts: () async => {
          'favorites': 2,
          'settings': 6,
          'report-drafts': null,
          'notified-deadlines': 4,
        },
      ),
    );
    await tester.tap(find.text('Google ドライブで同期'));
    await tester.pumpAndSettle();
    expect(find.textContaining('お気に入り（2件）'), findsOneWidget);
    expect(find.textContaining('テーマと配色'), findsNothing);
    expect(find.textContaining('下書き（未確認件）'), findsOneWidget);
    expect(find.text('空にして始める'), findsOneWidget);
  });

  for (final choice in ['キャンセル', '空にして始める', '含めて同期する']) {
    testWidgets('local stars choice: $choice', (tester) async {
      final status = ValueNotifier(const StarSyncStatusSnapshot());
      addTearDown(status.dispose);
      Map<String, String>? selected;
      var captures = 0;
      final busy = <bool>[];
      await tester.pumpWidget(
        section(
          status,
          googleAvailable: true,
          onBusyChanged: busy.add,
          onLocalStarCount: () async => 3,
          onSnapshotLocalStars: () async {
            captures++;
            return {'id': 'time'};
          },
          onGoogleSignIn:
              ({
                required clearLocalStars,
                required expectedAccount,
                required expectedGeneration,
                required onSignedIn,
              }) async {
                selected = clearLocalStars;
                expect(expectedAccount, 'account');
                expect(expectedGeneration, 7);
                return StarSyncDriveSetup.created;
              },
        ),
      );
      await tester.tap(find.text('Google ドライブで同期'));
      await tester.pumpAndSettle();
      expect(find.text('この端末のスター（3件）'), findsOneWidget);
      expect(captures, 0);
      expect(busy, [true]);
      await tester.tap(find.text(choice));
      await tester.pumpAndSettle();
      expect(busy, [true, false]);
      expect(captures, choice == '空にして始める' ? 1 : 0);
      expect(
        selected,
        choice == 'キャンセル'
            ? null
            : choice == '空にして始める'
            ? {'id': 'time'}
            : isEmpty,
      );
    });
  }

  testWidgets('join reset requires confirmation and keeps local choice', (
    tester,
  ) async {
    final status = ValueNotifier(const StarSyncStatusSnapshot());
    addTearDown(status.dispose);
    var resets = 0;
    var abandoned = 0;
    final pending = Completer<StarSyncDriveSetup>();
    final busy = <bool>[];
    Map<String, String>? cleared;
    await tester.pumpWidget(
      section(
        status,
        googleAvailable: true,
        onBusyChanged: busy.add,
        onLocalStarCount: () async => 1,
        onGoogleSetupAbandoned: () async { abandoned++; },
        onGoogleSignIn: ({
          required clearLocalStars,
          required expectedAccount,
          required expectedGeneration,
          required onSignedIn,
        }) async => StarSyncDriveSetup.needsLegacyReset,
        onSetUpWithDrive:
            ({
              required resetExisting,
              required clearLocalStars,
              required expectedAccount,
              required expectedGeneration,
            }) async {
              expect(expectedAccount, 'account');
              expect(expectedGeneration, 7);
              expect(resetExisting, isTrue);
              cleared = clearLocalStars;
              resets++;
              return pending.future;
            },
      ),
    );
    await tester.tap(find.text('Google ドライブで同期'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('空にして始める'));
    await tester.pumpAndSettle();
    expect(find.text('以前の同期データ'), findsOneWidget);
    expect(resets, 0);
    expect(busy, [true]);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    await tester.tap(find.text('作り直す'));
    await tester.pump();
    expect(resets, 1);
    expect(cleared, {'id': 'time'});
    expect(busy, [true]);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    pending.complete(StarSyncDriveSetup.created);
    await tester.pumpAndSettle();
    expect(busy, [true, false]);
    expect(abandoned, 0);
  });

  testWidgets('desktop initial sign-in can be cancelled', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
    final status = ValueNotifier(const StarSyncStatusSnapshot(enabled: false));
    addTearDown(status.dispose);
    final pending = Completer<StarSyncDriveSetup>();
    var cancelled = false;
    await tester.pumpWidget(section(status, googleAvailable: true,
      onGoogleSignIn: ({required clearLocalStars, required expectedAccount,
          required expectedGeneration,
          required onSignedIn,
        }) => pending.future,
      onGoogleCancelSignIn: () {
        cancelled = true;
        pending.completeError(const StarSyncGoogleAuthException(
          StarSyncGoogleAuthErrorKind.cancelled));
      },
    ));
    await tester.tap(find.text('Google ドライブで同期'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('含めて同期する'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('キャンセル'), findsOneWidget);
    await tester.tap(find.text('キャンセル'));
    await tester.pump();
    expect(cancelled, isTrue);
    expect(find.text('Google へのログインに失敗しました'), findsNothing);
    } finally {
      try {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    }
  });

  testWidgets('desktop Cancel stops being offered when Drive setup starts', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      final status = ValueNotifier(const StarSyncStatusSnapshot());
      addTearDown(status.dispose);
      final setup = Completer<StarSyncDriveSetup>();
      late VoidCallback finishSignIn;
      var cancellations = 0;
      final busy = <bool>[];
      await tester.pumpWidget(
        section(
          status,
          googleAvailable: true,
          onBusyChanged: busy.add,
          onGoogleSignIn:
              ({
                required clearLocalStars,
                required expectedAccount,
                required expectedGeneration,
                required onSignedIn,
              }) {
                finishSignIn = onSignedIn;
                return setup.future;
              },
          onGoogleCancelSignIn: () => cancellations++,
        ),
      );
      await tester.tap(find.text('Google ドライブで同期'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('空にして始める'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('キャンセル'), findsOneWidget);

      finishSignIn();
      // The previous frame still shows Cancel while setup is already running.
      await tester.tap(find.text('キャンセル'));
      expect(cancellations, 0);
      await tester.pump();
      expect(find.text('キャンセル'), findsNothing);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(find.text('同期を開始しました'), findsNothing);
      expect(busy, [true]);

      setup.complete(StarSyncDriveSetup.created);
      await tester.pumpAndSettle();
      expect(find.text('同期を開始しました'), findsOneWidget);
      expect(busy, [true, false]);
    } finally {
      try {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    }
  });

  testWidgets('desktop re-sign-in can be cancelled', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
    final status = ValueNotifier(const StarSyncStatusSnapshot(
      enabled: true, status: StarSyncStatus.needsGoogleSignIn));
    addTearDown(status.dispose);
    final pending = Completer<void>();
    var cancelled = false;
    await tester.pumpWidget(section(status, google: true,
      onGoogleReSignIn: () => pending.future,
      onGoogleCancelSignIn: () {
        cancelled = true;
        pending.completeError(const StarSyncGoogleAuthException(
          StarSyncGoogleAuthErrorKind.cancelled));
      },
    ));
    await tester.tap(find.text('Google に再ログイン'));
    await tester.pump();
    expect(find.text('キャンセル'), findsOneWidget);
    await tester.tap(find.text('キャンセル'));
    await tester.pump();
    expect(cancelled, isTrue);
    expect(find.text('キャンセル'), findsNothing);
    expect(find.text('Google へのログインに失敗しました'), findsNothing);
    } finally {
      try {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    }
  });

  testWidgets('desktop Drive download permission can be cancelled', (tester) async {
    var cancelled = false;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: DriveDownloadSwitch(
      value: false, signingIn: true, enabled: true, onChanged: (_) {},
      onCancel: () => cancelled = true,
    ))));
    expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile)).onChanged, isNull);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    await tester.tap(find.text('キャンセル'));
    expect(cancelled, isTrue);
  });

  testWidgets('Google permission error is shown', (tester) async {
    final status = ValueNotifier(const StarSyncStatusSnapshot(
      enabled: true, status: StarSyncStatus.needsGoogleSignIn));
    addTearDown(status.dispose);
    await tester.pumpWidget(section(status, google: true,
      onGoogleReSignIn: () async => throw const StarSyncGoogleAuthException(
        StarSyncGoogleAuthErrorKind.permissionDenied),
    ));
    await tester.tap(find.text('Google に再ログイン'));
    await tester.pump();
    expect(find.text('同意画面で Google ドライブの利用を許可'), findsOneWidget);
  });

  for (final platform in [TargetPlatform.linux, TargetPlatform.windows]) {
    testWidgets('Google storage error is shown on $platform', (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      try {
        final status = ValueNotifier(const StarSyncStatusSnapshot(
          enabled: true, status: StarSyncStatus.needsGoogleSignIn));
        addTearDown(status.dispose);
        await tester.pumpWidget(section(status, google: true,
          onGoogleReSignIn: () async => throw const StarSyncGoogleAuthException(
            StarSyncGoogleAuthErrorKind.storageUnavailable),
        ));
        await tester.tap(find.text('Google に再ログイン'));
        await tester.pump();
        expect(find.text(platform == TargetPlatform.linux
          ? 'GNOME Keyring や KWallet を有効にして再ログイン'
          : '安全な保存領域がなく、Google にログインできません'), findsOneWidget);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }

  testWidgets('a login lost during a backup offers re-login beside the error', (
    tester,
  ) async {
    final status = ValueNotifier(const StarSyncStatusSnapshot(
      enabled: true, status: StarSyncStatus.ok));
    addTearDown(status.dispose);
    var calls = 0;
    await tester.pumpWidget(section(status, google: true,
      onBackup: () async {},
      onRestoreBackup: (_) async {},
      onListBackups: () async => throw const StarSyncGoogleAuthException(
        StarSyncGoogleAuthErrorKind.revoked),
      onGoogleReSignIn: () async => calls++,
    ));
    expect(find.text('Google に再ログイン'), findsNothing);
    final list = find.text('バックアップから復元');
    await tester.ensureVisible(list);
    await tester.tap(list);
    await tester.pumpAndSettle();
    final error = find.text('Google へのログインが切れました');
    final button = find.widgetWithText(FilledButton, 'Google に再ログイン');
    expect(tester.getTopLeft(button).dy - tester.getBottomLeft(error).dy,
        inInclusiveRange(0, 16));
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(error, findsNothing);
    expect(button, findsNothing);
  });

  testWidgets('a device list that needs a login offers re-login', (tester) async {
    final status = ValueNotifier(const StarSyncStatusSnapshot(
      enabled: true, status: StarSyncStatus.ok));
    addTearDown(status.dispose);
    var calls = 0;
    await tester.pumpWidget(section(status, google: true,
      onListDevices: () async => throw const StarSyncGoogleAuthException(
        StarSyncGoogleAuthErrorKind.notSignedIn),
      onGoogleReSignIn: () async => calls++,
    ));
    await tester.ensureVisible(find.text('同期の管理'));
    await tester.tap(find.text('同期の管理'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('端末の一覧'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Google に再ログイン'));
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(find.text('端末の一覧'), findsNothing);
  });

  testWidgets('lost Google sign in names the account sync uses', (tester) async {
    final status = ValueNotifier(
      const StarSyncStatusSnapshot(
        enabled: true,
        status: StarSyncStatus.needsGoogleSignIn,
      ),
    );
    addTearDown(status.dispose);
    await tester.pumpWidget(section(status, google: true));
    expect(find.text('同期に使うアカウント: user@example.com'), findsOneWidget);
  });

  testWidgets('settings with no recorded account send the student to re-setup', (tester) async {
    final status = ValueNotifier(
      const StarSyncStatusSnapshot(
        enabled: true,
        status: StarSyncStatus.needsGoogleSignIn,
      ),
    );
    addTearDown(status.dispose);
    await tester.pumpWidget(section(status, google: true, boundEmailMissing: true));
    expect(find.textContaining('アカウント不明'), findsOneWidget);
    expect(find.text('Google に再ログイン'), findsNothing);
    expect(find.text('同期を無効にする'), findsOneWidget);
  });

  testWidgets('sync screen says how to change the account', (tester) async {
    final status = ValueNotifier(const StarSyncStatusSnapshot(enabled: true));
    addTearDown(status.dispose);
    await tester.pumpWidget(section(status, google: true));
    expect(find.byTooltip('アカウント変更は同期を無効にして再設定'), findsOneWidget);
  });

  testWidgets('lost Google sign in offers re-login', (tester) async {
    final status = ValueNotifier(
      const StarSyncStatusSnapshot(
        enabled: true,
        status: StarSyncStatus.needsGoogleSignIn,
      ),
    );
    addTearDown(status.dispose);
    var calls = 0;
    await tester.pumpWidget(
      section(
        status,
        google: true,
        onGoogleReSignIn: () async {
          calls++;
        },
      ),
    );
    expect(find.text('Google へのログインが切れました。'), findsOneWidget);
    await tester.tap(find.text('Google に再ログイン'));
    await tester.pump();
    expect(calls, 1);
    expect(find.text('同期を無効にする'), findsOneWidget);
  });


}
