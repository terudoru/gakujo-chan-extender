import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:gakujo_theme/gakujo_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../star_sync/star_sync_collections.dart';
import '../star_sync/star_sync_config.dart';
import '../star_sync/star_sync_crypto.dart';
import '../star_sync/star_sync_engine.dart';
import '../star_sync/star_sync_google_auth.dart';
import '../star_sync/star_sync_quota_meter.dart';
import '../star_sync/star_sync_transport.dart';
import 'app_data_sections.dart';
import 'dialog_empty_state.dart';
import 'settings_sections.dart';
import 'settings_card.dart';
import 'settings_search.dart';

String _units(int value) => value.toString().replaceAllMapped(
  RegExp(r'\B(?=(\d{3})+(?!\d))'),
  (_) => ',',
);

/// Whether only a new Google login can clear [error].
bool starSyncNeedsSignIn(Object error) => switch (error) {
  StarSyncGoogleAuthException(:final kind) =>
    kind == StarSyncGoogleAuthErrorKind.revoked ||
        kind == StarSyncGoogleAuthErrorKind.notSignedIn,
  StarSyncTransportException(:final kind) =>
    kind == StarSyncTransportErrorKind.auth,
  _ => false,
};

const _loginIdMissing = 'ログインIDが保存されていません';

const hiddenPersonalInfo = '●●●●●';

String starSyncErrorMessage(Object error) => _errorText(error);

/// Why a manual sync that did not throw still could not fetch every star.
String? starSyncIncompleteMessage(
  StarSyncStatusSnapshot status,
  StarSyncResult result,
) => switch (status.status) {
  StarSyncStatus.ok => result.skippedFiles > 0 ? status.lastError : null,
  StarSyncStatus.accountMismatch =>
    status.activeAccountUnknown
        ? '同期停止中。学情にログインすると再開'
        : 'ログインIDが異なるため同期停止中',
  StarSyncStatus.accountReturned => '設定から同期を再開してください',
  StarSyncStatus.needsGoogleSignIn => 'Google へのログインが切れました',
  StarSyncStatus.needsLegacyReset => '設定から同期データをリセットしてください',
  StarSyncStatus.error ||
  StarSyncStatus.disabled => status.lastError ?? '同期できませんでした',
};

String _errorText(Object error) {
  if (error is StarSyncQuotaExceeded) return starSyncGoogleQuotaMessage;
  if (error is StarSyncActiveAccountRequiredException) {
    return '学務情報システムにログイン';
  }
  if (error is StarSyncAccountRequiredException) {
    return _loginIdMissing;
  }
  if (error is StarSyncKeyringMismatchException) return '同期データの鍵が一致しません';
  if (error is FormatException || error is StarSyncFormatException) {
    return '同期データの形式が正しくありません';
  }
  if (error is StarSyncGoogleAuthException) {
    return switch (error.kind) {
      StarSyncGoogleAuthErrorKind.revoked => 'Google へのログインが切れました',
      StarSyncGoogleAuthErrorKind.permissionDenied => '同意画面で Google ドライブの利用を許可',
      StarSyncGoogleAuthErrorKind.browserUnavailable => '既定のブラウザを確認',
      StarSyncGoogleAuthErrorKind.storageUnavailable => defaultTargetPlatform == TargetPlatform.linux
          ? 'GNOME Keyring や KWallet を有効にして再ログイン'
          : '安全な保存領域がなく、Google にログインできません',
      StarSyncGoogleAuthErrorKind.network => '接続できませんでした',
      StarSyncGoogleAuthErrorKind.notSignedIn => 'Google にログインしてください',
      StarSyncGoogleAuthErrorKind.failed || StarSyncGoogleAuthErrorKind.cancelled => 'Google へのログインに失敗しました',
    };
  }
  if (error is StarSyncTransportException) {
    return switch (error.kind) {
      StarSyncTransportErrorKind.auth => '認証に失敗しました',
      StarSyncTransportErrorKind.storageFull => 'Google ドライブの空き容量が足りません',
      StarSyncTransportErrorKind.driveDisabled =>
        '組織の制限があります。別の Google アカウントを使用',
      StarSyncTransportErrorKind.server => 'サーバーエラー (HTTP ${error.statusCode})',
      _ => '接続できませんでした',
    };
  }
  return '接続できませんでした';
}

String _date(DateTime date) {
  final d = date.toLocal();
  String two(int value) => value.toString().padLeft(2, '0');
  return '${d.year}/${two(d.month)}/${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
}

class StarSyncSection extends StatefulWidget
    implements SettingsCardGroup {
  const StarSyncSection({
    super.key,
    required this.status,
    this.signingInElsewhere = false,
    this.onBusyChanged,
    this.onOpenLoginSettings,
    this.hideAccount = false,
    this.onCreateFileBackup,
    this.onImportBackupFile,
    this.onBackup,
    this.onListBackups,
    this.onRestoreBackup,
    this.collectionEnabled,
    this.onCollectionChanged,
    required this.googleAvailable,
    required this.googleEmail,
    required this.onGoogleSignIn,
    required this.onGoogleSignOut,
    this.onGoogleSetupAbandoned,
    required this.onGoogleReSignIn,
    this.onGoogleCancelSignIn,
    required this.onLocalStarCount,
    this.onLocalCollectionCounts,
    required this.onSnapshotLocalStars,
    required this.onRequireAccount,
    required this.onAccountGeneration,
    required this.onSetUpWithDrive,
    required this.onResetWithDrive,
    required this.onSyncNow,
    required this.onResumeKeepingLocal,
    required this.onResumeDiscardingLocal,
    required this.onListDevices,
    required this.onDeleteDevice,
    required this.onDisable,
  });

  final ValueListenable<StarSyncStatusSnapshot> status;
  /// A Google login started outside this section is still running.
  final bool signingInElsewhere;
  /// The Drive switch elsewhere on the screen must wait while this section
  /// signs in or sets up, or turning it off could sign out mid-setup.
  final ValueChanged<bool>? onBusyChanged;
  final VoidCallback? onOpenLoginSettings;
  final bool hideAccount;
  final Future<void> Function()? onCreateFileBackup;
  final Future<void> Function()? onImportBackupFile;
  final Future<void> Function()? onBackup;
  final Future<List<StarSyncBackupInfo>> Function()? onListBackups;
  final Future<void> Function(String)? onRestoreBackup;
  final bool Function(String)? collectionEnabled;
  final Future<void> Function(String, bool)? onCollectionChanged;
  final bool googleAvailable;
  final String? Function() googleEmail;
  /// Invoke onSignedIn before Drive setup starts, when cancellation must stop.
  final Future<StarSyncDriveSetup> Function({
    required Map<String, String> clearLocalStars,
    required String expectedAccount,
    required int expectedGeneration,
    required VoidCallback onSignedIn,
  })
  onGoogleSignIn;
  final Future<void> Function() onGoogleSignOut;
  /// Cleanup for incomplete setup, which may preserve an existing Drive session.
  final Future<void> Function()? onGoogleSetupAbandoned;
  final Future<void> Function() onGoogleReSignIn;
  final VoidCallback? onGoogleCancelSignIn;
  final Future<int> Function() onLocalStarCount;
  final Future<Map<String, int?>> Function()? onLocalCollectionCounts;
  final Future<Map<String, String>> Function() onSnapshotLocalStars;
  final String Function() onRequireAccount;
  final int Function() onAccountGeneration;
  final Future<StarSyncDriveSetup> Function({
    required bool resetExisting,
    required Map<String, String> clearLocalStars,
    required String expectedAccount,
    required int expectedGeneration,
  })
  onSetUpWithDrive;
  final Future<void> Function() onResetWithDrive;
  final Future<void> Function() onSyncNow;
  final Future<void> Function() onResumeKeepingLocal;
  final Future<void> Function() onResumeDiscardingLocal;
  final Future<List<StarSyncDeviceInfo>> Function() onListDevices;
  final Future<void> Function(String) onDeleteDevice;
  final Future<void> Function({required bool deleteOwnRemoteFile}) onDisable;

  @override
  State<StarSyncSection> createState() => _StarSyncSectionState();
}

class _StarSyncSectionState extends State<StarSyncSection> {
  bool _busyValue = false;
  bool get _busy => _busyValue || widget.signingInElsewhere;
  set _busy(bool value) {
    if (value != _busyValue) widget.onBusyChanged?.call(value);
    _busyValue = value;
  }

  bool _choosingAction = false;
  bool _googleSigningIn = false;
  bool _choosingGoogleSetup = false;
  String? _error;
  bool _needsSignIn = false;
  List<StarSyncBackupInfo>? _backups;
  int _driveRevision = 0;
  (int, String?, int)? _listedFor;

  (int, String?, int) get _driveIdentity =>
      (widget.onAccountGeneration(), widget.googleEmail(), _driveRevision);

  @override
  void initState() {
    super.initState();
    widget.status.addListener(_checkDriveAccess);
  }

  @override
  void didUpdateWidget(StarSyncSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.signingInElsewhere && !oldWidget.signingInElsewhere) {
      _error = null;
      _needsSignIn = false;
    }
    if (widget.status != oldWidget.status) {
      oldWidget.status.removeListener(_checkDriveAccess);
      widget.status.addListener(_checkDriveAccess);
      _invalidateBackups();
    }
    _checkDriveAccess();
  }

  void _invalidateBackups() {
    _driveRevision++;
    _backups = null;
    _listedFor = null;
  }

  // Observe even a disconnect and reconnect within the same frame.
  void _checkDriveAccess() {
    if (!_canUseDriveBackup(widget.status.value) ||
        (_listedFor != null && _listedFor != _driveIdentity)) {
      _invalidateBackups();
    }
  }

  void _showBackupChange() {
    setState(() {
      _invalidateBackups();
      _needsSignIn = false;
      _error = '同期の状態が変わりました。バックアップを選び直してください';
    });
  }

  @override
  void dispose() {
    widget.status.removeListener(_checkDriveAccess);
    if (_busyValue) {
      // The tree is locked here; tell the screen once this frame is done.
      final onBusyChanged = widget.onBusyChanged;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        onBusyChanged?.call(false);
      });
    }
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _needsSignIn = false;
    });
    try {
      await action();
    } on Object catch (error) {
      if (error is! StarSyncGoogleAuthException ||
          error.kind != StarSyncGoogleAuthErrorKind.cancelled) {
        if (mounted) {
          setState(() {
            _error = _errorText(error);
            _needsSignIn = starSyncNeedsSignIn(error);
          });
        }
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reSignInGoogle() => _run(() async {
    setState(() => _googleSigningIn = true);
    try {
      await widget.onGoogleReSignIn();
    } finally {
      if (mounted) setState(() => _googleSigningIn = false);
    }
  });

  Widget _errorLine(String message) {
    final text = Text(
      message,
      style: TextStyle(color: Theme.of(context).colorScheme.error),
    );
    if (message != _loginIdMissing || widget.onOpenLoginSettings == null) {
      return text;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        text,
        TextButton(
          onPressed: widget.onOpenLoginSettings,
          child: const Text('ログインIDを保存'),
        ),
      ],
    );
  }

  String _accountLabel() =>
      widget.hideAccount ? hiddenPersonalInfo : widget.googleEmail()!;

  Widget _reSignInButton() => FilledButton(
    onPressed: _busy ? null : _reSignInGoogle,
    child: const SettingsSearchLabel('Google に再ログイン'),
  );

  Widget _googleProgress() => Row(
    children: [
      const Expanded(child: LinearProgressIndicator()),
      if (_googleSigningIn && widget.onGoogleCancelSignIn != null &&
          {TargetPlatform.windows, TargetPlatform.macOS, TargetPlatform.linux}
              .contains(defaultTargetPlatform))
        TextButton(
          onPressed: () {
            // A tap can arrive before the sign-in completion is painted.
            if (_googleSigningIn) widget.onGoogleCancelSignIn?.call();
          },
          child: const Text('キャンセル'),
        ),
    ],
  );

  Future<Map<String, String>?> _chooseLocalStars() async {
    final count = await widget.onLocalStarCount();
    final counts = await widget.onLocalCollectionCounts?.call();
    if (!mounted) return null;
    String collectionCount(String name) => counts?[name]?.toString() ?? '未確認';
    Future<Map<String, String>>? snapshot;
    final clear = await showGakujoDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => GakujoAlertDialog(
        title: Text('この端末のスター（$count件）'),
        content: Text(
          'この端末に残っているお気に入り（${collectionCount('favorites')}件）、'
          '設定（${collectionCount('settings')}項目）、テーマと配色、'
          '下書き（${collectionCount('report-drafts')}件）、'
          '通知済みの締切（${collectionCount('notified-deadlines')}件）も含まれます。'
          '他のアカウントのデータと混ぜない場合は「空にして始める」',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('キャンセル'),
          ),
          TextButton(
            onPressed: () {
              snapshot = widget.onSnapshotLocalStars();
              Navigator.pop(context, true);
            },
            child: const Text('空にして始める'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('含めて同期する'),
          ),
        ],
      ),
    );
    if (clear == null) return null;
    return clear ? await snapshot! : {};
  }

  Future<void> _startGoogle() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _choosingGoogleSetup = true;
      _error = null;
      _needsSignIn = false;
    });
    var needsCleanup = false;
    try {
      final expectedAccount = widget.onRequireAccount();
      final expectedGeneration = widget.onAccountGeneration();
      // Ask before showing progress, or the bar keeps animating behind it.
      final clear = await _chooseLocalStars();
      if (clear == null || !mounted) return;
      setState(() {
        _choosingGoogleSetup = false;
        _googleSigningIn = true;
      });
      final result = await widget.onGoogleSignIn(
        clearLocalStars: clear,
        expectedAccount: expectedAccount,
        expectedGeneration: expectedGeneration,
        onSignedIn: () {
          if (mounted) setState(() => _googleSigningIn = false);
        },
      );
      if (mounted) setState(() => _googleSigningIn = false);
      needsCleanup = result == StarSyncDriveSetup.needsLegacyReset;
      if (!mounted) return;
      if (result == StarSyncDriveSetup.needsLegacyReset) {
        setState(() => _choosingGoogleSetup = true);
        final confirmed = await showGakujoDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (context) => GakujoAlertDialog(
            title: const Text('以前の同期データ'),
            content: const Text(
              '同期データを読み込めません。作り直すと古い同期データを削除します。端末内のスターは残ります。',
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('キャンセル')),
              FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('作り直す')),
            ],
          ),
        );
        if (confirmed != true || !mounted) return;
        setState(() => _choosingGoogleSetup = false);
        await widget.onSetUpWithDrive(
          resetExisting: true, clearLocalStars: clear,
          expectedAccount: expectedAccount, expectedGeneration: expectedGeneration,
        );
      }
      needsCleanup = false;
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(GakujoSnackBar(content: Text('同期を開始しました')));
      }
    } on StarSyncGoogleAuthException catch (error) {
      if (error.kind != StarSyncGoogleAuthErrorKind.cancelled && mounted) {
        setState(() => _error = _errorText(error));
      }
    } on Object catch (error) {
      if (mounted) setState(() => _error = _errorText(error));
    } finally {
      if (needsCleanup && !widget.status.value.enabled) {
        try {
          await (widget.onGoogleSetupAbandoned ?? widget.onGoogleSignOut)();
        } on Object catch (error) {
          if (mounted) setState(() => _error = _errorText(error));
        }
      }
      if (mounted) {
        setState(() {
          _busy = false;
          _googleSigningIn = false;
          _choosingGoogleSetup = false;
        });
      }
    }
  }

  Future<void> _resetDrive() async {
    final confirmed = await showGakujoDialog<bool>(
      context: context,
      builder: (context) => GakujoAlertDialog(
        title: const Text('同期データをリセット'),
        content: const Text(
          '同期先を削除し、他の端末にも適用します。端末内のスターは残ります。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('キャンセル'),
          ),
          FilledButton(
            style: gakujoDestructiveStyle(context, filled: true),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('リセット'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _run(() async {
      await widget.onResetWithDrive();
      if (mounted) {
        setState(_invalidateBackups);
        ScaffoldMessenger.of(context).showSnackBar(
          GakujoSnackBar(content: Text('他の端末にも順次適用します')),
        );
      }
    });
  }

  Future<void> _restoreBackup(StarSyncBackupInfo backup) async {
    final identity = _listedFor;
    if (_busy || identity == null || _backups?.contains(backup) != true) return;
    if (identity != _driveIdentity) {
      _showBackupChange();
      return;
    }
    final source = backup.isThisDevice ? 'この端末' : '他の端末';
    final updated = backup.lastModified;
    final confirmed = await showGakujoDialog<bool>(
      context: context,
      builder: (context) => GakujoAlertDialog(
        title: const Text('バックアップの復元'),
        content: Text(
          '$source（${updated == null ? '日時不明' : _date(updated)}）の'
          'バックアップで上書き・追加します。他の端末で後から追加した内容は残ります。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('キャンセル'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('復元する'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      if (identity != _driveIdentity || !_canUseDriveBackup(widget.status.value)) {
        _showBackupChange();
        return;
      }
      await _run(() => widget.onRestoreBackup!(backup.deviceId));
    }
  }

  Future<void> _choose(String title, List<SettingsAction> actions) async {
    if (_choosingAction || _busy) return;
    _choosingAction = true;
    try {
      final choice = await chooseSettingsAction(
        context,
        title: title,
        actions: actions,
      );
      if (mounted && !_busy) await choice?.run();
    } finally {
      _choosingAction = false;
    }
  }

  Future<void> _showDisable() => showGakujoDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _DisableDialog(
      onDisable: widget.onDisable,
      onReSignIn: widget.googleEmail() == null ? null : _reSignInGoogle,
    ),
  );

  Future<void> _showDevices() => showGakujoDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _DevicesDialog(
      onList: widget.onListDevices,
      onReSignIn: widget.googleEmail() == null ? null : _reSignInGoogle,
      onDelete: (id) async {
        try {
          await widget.onDeleteDevice(id);
        } finally {
          // Deleting the backup may succeed before collection cleanup fails.
          if (mounted) setState(_invalidateBackups);
        }
      },
    ),
  );

  Future<void> _resumeDiscardingChanges() async {
    final confirmed = await showGakujoDialog<bool>(
      context: context,
      builder: (context) => GakujoAlertDialog(
        content: const Text('停止中に付け外ししたスターを元に戻します'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('キャンセル'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('戻して再開'),
          ),
        ],
      ),
    );
    if (confirmed == true &&
        mounted &&
        widget.status.value.status == StarSyncStatus.accountReturned) {
      await _run(widget.onResumeDiscardingLocal);
    }
  }

  Future<void> _chooseResume() => _choose('同期を再開', [
    SettingsAction(
      label: '変更も同期して再開',
      icon: LucideIcons.refreshCw,
      run: () async {
        if (widget.status.value.status != StarSyncStatus.accountReturned) {
          return;
        }
        await _run(widget.onResumeKeepingLocal);
      },
    ),
    SettingsAction(
      label: '変更を取り消して再開',
      icon: LucideIcons.archiveRestore,
      run: _resumeDiscardingChanges,
    ),
  ]);

  Future<void> _chooseManagement() => _choose('同期の管理', [
    SettingsAction(
      label: '端末の一覧',
      icon: LucideIcons.monitorSmartphone,
      run: _showDevices,
    ),
    SettingsAction(
      label: '同期を無効にする',
      icon: LucideIcons.refreshCwOff,
      run: _showDisable,
    ),
    if (widget.status.value.status != StarSyncStatus.needsLegacyReset)
      SettingsAction(
        label: '同期データをリセット',
        destructive: true,
        icon: LucideIcons.rotateCcw,
        description: 'ドライブ上のデータを削除',
        run: _resetDrive,
      ),
  ]);

  bool _canUseDriveBackup(StarSyncStatusSnapshot status) =>
      status.enabled &&
      status.status != StarSyncStatus.accountMismatch &&
      status.status != StarSyncStatus.accountReturned &&
      status.status != StarSyncStatus.needsGoogleSignIn &&
      widget.onBackup != null &&
      widget.onListBackups != null &&
      widget.onRestoreBackup != null;

  Future<void> _createDriveBackup() async {
    if (!_canUseDriveBackup(widget.status.value)) return;
    await _run(() async {
      await widget.onBackup!();
      if (mounted) setState(_invalidateBackups);
    });
  }

  Future<void> _listDriveBackups() async {
    if (!_canUseDriveBackup(widget.status.value)) return;
    await _run(() async {
      setState(_invalidateBackups);
      final identity = _driveIdentity;
      final backups = await widget.onListBackups!();
      if (!mounted) return;
      if (identity != _driveIdentity || !_canUseDriveBackup(widget.status.value)) {
        _showBackupChange();
        return;
      }
      setState(() {
        _backups = backups;
        _listedFor = identity;
      });
    });
  }

  @override
  Widget build(BuildContext context) =>
      ValueListenableBuilder<StarSyncStatusSnapshot>(
        valueListenable: widget.status,
        builder: (context, status, _) {
          final drive = _canUseDriveBackup(status);
          return SettingsSearchColumn.cards(
            children: [
              const SettingsSubheading('端末間の同期', icon: LucideIcons.refreshCw),
              const SizedBox(height: 4),
              _buildSync(context, status),
              const SizedBox(height: 8),
              if (widget.onCreateFileBackup != null || drive) ...[
                settingsCardBreak,
                AppBackupSection(
                  onCreateBackup: widget.onCreateFileBackup,
                  onImportSettingsFromFile: widget.onImportBackupFile,
                  onCreateDriveBackup: drive ? _createDriveBackup : null,
                  onListDriveBackups: drive ? _listDriveBackups : null,
                  enabled: !_busy,
                ),
              ],
              if (drive)
                if (_backups case final backups?) ...[
                  if (backups.isEmpty)
                    const DialogEmptyState(
                      icon: LucideIcons.archive,
                      message: 'バックアップはありません',
                    ),
                  for (final backup in backups)
                    ListTile(
                      title: SettingsSearchLabel(
                        backup.isThisDevice ? 'この端末' : '他の端末',
                      ),
                      subtitle: SettingsSearchLabel(
                        backup.lastModified == null
                            ? '日時不明'
                            : _date(backup.lastModified!),
                      ),
                      onTap: _busy ? null : () => _restoreBackup(backup),
                    ),
                ],
            ],
          );
        },
      );

  Widget _buildSync(BuildContext context, StarSyncStatusSnapshot status) {
    if (!status.enabled) {
      if (!widget.googleAvailable) {
        return const Text('Google ドライブ同期は利用できません');
      }
      return SettingsSearchColumn(
        spacing: 8,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.googleAvailable) ...[
            const Text(
              'スターのIDと件名を暗号化して保存',
            ),
            const Text(
              '保存先は暗号鍵も含め、Google ドライブのアプリ専用領域',
            ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: _busy ? null : _startGoogle,
              child: const SettingsSearchLabel('Google ドライブで同期'),
            ),
            const SizedBox(height: 4),
          ],
          // Local data is per device, not per Gakujo account.
          const Text('同期内容は他の利用者にも表示。共用端末では同期しない'),
          if (_error != null) _errorLine(_error!),
          if (_busy && !_choosingGoogleSetup) _googleProgress(),
          if (status.lastError != null) Text(status.lastError!),
        ],
      );
    }
    if (status.status == StarSyncStatus.accountMismatch) {
      return SettingsSearchColumn(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            status.activeAccountUnknown
                ? '同期停止中。学情にログインすると再開'
                : 'ログインIDが異なるため同期停止中',
          ),
          OutlinedButton(
            onPressed: _busy ? null : _showDisable,
            child: const SettingsSearchLabel('同期を無効にする'),
          ),
        ],
      );
    }
    if (status.status == StarSyncStatus.accountReturned) {
      return SettingsSearchColumn(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('停止中にこの端末で行った変更も同期しますか？'),
          if (_error != null) _errorLine(_error!),
          if (_busy) const LinearProgressIndicator(),
          FilledButton(
            onPressed: _busy ? null : _chooseResume,
            child: const SettingsSearchLabel('同期を再開'),
          ),
          OutlinedButton(
            onPressed: _busy ? null : _showDisable,
            child: const SettingsSearchLabel('同期を無効にする'),
          ),
        ],
      );
    }
    if (status.status == StarSyncStatus.needsGoogleSignIn) {
      return SettingsSearchColumn(
        spacing: 8,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _errorLine('Google へのログインが切れました。'),
          if (_error != null && !_needsSignIn) _errorLine(_error!),
          if (widget.googleEmail() != null) ...[
            Text('同期に使うアカウント: ${_accountLabel()}'),
            _reSignInButton(),
          ],
          // Settings from before accounts were recorded can never match one.
          if (widget.googleEmail() == null)
            const Text(
              'アカウント不明。同期を無効にして再設定。端末内のスターは残ります。',
            ),
          if (_busy) _googleProgress(),
          OutlinedButton(
            onPressed: _busy ? null : _showDisable,
            child: const SettingsSearchLabel('同期を無効にする'),
          ),
        ],
      );
    }
    final warning = status.status == StarSyncStatus.ok
        ? status.lastError
        : null;
    final line = status.syncing
        ? '同期中…'
        : (warning == null ? status.lastError : null) ??
              (status.lastSyncAt == null
                  ? 'まだ同期していません'
                  : '最終同期: ${_date(status.lastSyncAt!)}');
    final cooldown = status.cooldownUntil?.toLocal();
    return SettingsSearchColumn(
      spacing: 8,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(line),
        Text(
          '直近24時間の利用量: ${_units(status.googleQuotaUsed)} / '
          '${_units(starSyncGoogleSoftLimit)}',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        if (status.googleQuotaSoftLimited)
          const Text('24時間の上限に達したため一時停止中'),
        if (warning != null)
          _errorLine(warning),
        if (cooldown != null && cooldown.isAfter(DateTime.now()))
          Text(
            '混雑のため、${cooldown.hour.toString().padLeft(2, '0')}:${cooldown.minute.toString().padLeft(2, '0')} まで同期を控えています',
          ),
        if (widget.googleEmail() != null)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(LucideIcons.circleUser, size: 18),
            minLeadingWidth: 18,
            title: SettingsSearchLabel(_accountLabel()),
            trailing: const GakujoTooltip(
              message: 'アカウント変更は同期を無効にして再設定',
              triggerMode: TooltipTriggerMode.tap,
              child: Icon(LucideIcons.info, size: 16),
            ),
          ),
        if (status.status == StarSyncStatus.needsLegacyReset) ...[
          const Text(
            '同期データを読み込めません。作り直すと古い同期データを削除します。端末内のスターは残ります。',
          ),
          OutlinedButton(
            onPressed: _busy ? null : _resetDrive,
            child: const SettingsSearchLabel('作り直す'),
          ),
        ],
        if (widget.collectionEnabled != null &&
            widget.onCollectionChanged != null) ...[
          const SizedBox(height: 8),
          const SettingsSubheading('同期する項目'),
          for (final item in starSyncCollectionLabels.entries)
            SettingsSwitchTile(
              key: ValueKey(item.key),
              label: item.value,
              value: widget.collectionEnabled!(item.key),
              onChanged: _busy || status.syncing
                  ? null
                  : (value) => _run(() async {
                      await widget.onCollectionChanged!(item.key, value);
                    }),
            ),
        ],
        if (_error != null) _errorLine(_error!),
        if (_needsSignIn && widget.googleEmail() != null) _reSignInButton(),
        if (_busy && !_choosingGoogleSetup) _googleProgress(),
        SettingsSearchColumn(
          spacing: 8,
          children: [
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton(
                onPressed: _busy || status.syncing
                    ? null
                    : () => _run(widget.onSyncNow),
                child: const SettingsSearchLabel('今すぐ同期'),
              ),
            ),
            SettingsNavigationRow(
              label: '同期の管理',
              icon: LucideIcons.settings,
              onTap: _busy ? null : _chooseManagement,
            ),
          ],
        ),
      ],
    );
  }
}

/// Closes the dialog, because the login's progress shows in the section.
Widget _reSignInAction(
  BuildContext context,
  Future<void> Function()? onReSignIn,
) => TextButton(
  onPressed: onReSignIn == null
      ? null
      : () {
          Navigator.pop(context);
          unawaited(onReSignIn());
        },
  child: const Text('Google に再ログイン'),
);

class _DisableDialog extends StatefulWidget {
  const _DisableDialog({required this.onDisable, this.onReSignIn});
  final Future<void> Function()? onReSignIn;
  final Future<void> Function({required bool deleteOwnRemoteFile}) onDisable;
  @override
  State<_DisableDialog> createState() => _DisableDialogState();
}

class _DisableDialogState extends State<_DisableDialog> {
  bool _delete = false;
  bool _busy = false;
  String? _error;
  bool _needsSignIn = false;
  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onDisable(deleteOwnRemoteFile: _delete);
      if (mounted) Navigator.pop(context);
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _error = _errorText(error);
          _needsSignIn = starSyncNeedsSignIn(error);
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => GakujoAlertDialog(
    title: const Text('同期を無効にする'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text('この端末のスターは残ります。'),
        const Text('停止中に外したスターは再開時に戻る場合があります'),
        GakujoFocusOutline(
          child: CheckboxListTile(
            value: _delete,
            onChanged: _busy
                ? null
                : (value) => setState(() => _delete = value ?? false),
            title: const Text('この端末の同期ファイルも削除'),
          ),
        ),
        if (_error != null) Text(_error!),
        if (_busy) const LinearProgressIndicator(),
      ],
    ),
    actions: [
      if (_error != null && _needsSignIn && widget.onReSignIn != null)
        _reSignInAction(context, _busy ? null : widget.onReSignIn),
      TextButton(
        onPressed: _busy ? null : () => Navigator.pop(context),
        child: const Text('キャンセル'),
      ),
      FilledButton(
        onPressed: _busy ? null : _submit,
        child: const Text('無効にする'),
      ),
    ],
  );
}

class _DevicesDialog extends StatefulWidget {
  const _DevicesDialog({
    required this.onList,
    required this.onDelete,
    this.onReSignIn,
  });
  final Future<void> Function()? onReSignIn;
  final Future<List<StarSyncDeviceInfo>> Function() onList;
  final Future<void> Function(String) onDelete;
  @override
  State<_DevicesDialog> createState() => _DevicesDialogState();
}

class _DevicesDialogState extends State<_DevicesDialog> {
  List<StarSyncDeviceInfo> _devices = [];
  bool _busy = true;
  String? _error;
  bool _needsSignIn = false;
  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final devices = await widget.onList();
      if (mounted) setState(() => _devices = devices);
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _error = _errorText(error);
          _needsSignIn = starSyncNeedsSignIn(error);
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete(StarSyncDeviceInfo device) async {
    final confirmed = await showGakujoDialog<bool>(
      context: context,
      builder: (context) => GakujoAlertDialog(
        title: const Text('端末の同期ファイルを削除'),
        content: Text('${device.deviceId} の同期ファイルとバックアップを削除しますか？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('キャンセル'),
          ),
          FilledButton(
            style: gakujoDestructiveStyle(context, filled: true),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('削除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onDelete(device.deviceId);
      if (!mounted) return;
      _devices = _devices.where((d) => d.deviceId != device.deviceId).toList();
      await _load();
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _error = _errorText(error);
          _needsSignIn = starSyncNeedsSignIn(error);
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => GakujoAlertDialog(
    title: const Text('端末の一覧'),
    content: SizedBox(
      width: 480,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_busy) const LinearProgressIndicator(),
            if (_error != null) Text(_error!),
            if (!_busy && _error == null && _devices.isEmpty)
              const DialogEmptyState(
                icon: LucideIcons.monitorSmartphone,
                message: '端末はありません',
              ),
            for (final device in _devices)
              ListTile(
                title: Text(
                  device.isThisDevice
                      ? '${device.deviceId}（この端末）'
                      : device.deviceId,
                ),
                subtitle: Text(
                  device.lastModified == null
                      ? '更新日時: 不明'
                      : '更新日時: ${_date(device.lastModified!)}',
                ),
                trailing: device.isThisDevice
                    ? null
                    : GakujoIconButton(
                        tooltip: '削除',
                        onPressed: _busy ? null : () => _delete(device),
                        icon: Icon(
                          LucideIcons.trash2,
                          size: 18,
                          color: _busy
                              ? null
                              : Theme.of(context).colorScheme.error,
                        ),
                      ),
              ),
          ],
        ),
      ),
    ),
    actions: [
      if (_error != null && _needsSignIn && widget.onReSignIn != null)
        _reSignInAction(context, _busy ? null : widget.onReSignIn),
      if (_error != null)
        TextButton(onPressed: _busy ? null : _load, child: const Text('再読み込み')),
      TextButton(
        onPressed: _busy ? null : () => Navigator.pop(context),
        child: const Text('閉じる'),
      ),
    ],
  );
}
