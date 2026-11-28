import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/material.dart';
import 'package:gakujo_theme/gakujo_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../gakujo_app_settings.dart';
import '../report_form.dart';
import 'gakujo_toolbar_actions.dart';
import 'report_dialog.dart';
import 'settings_sections.dart';
import 'settings_search.dart';

class SettingsAction {
  const SettingsAction({
    required this.label,
    required this.icon,
    required this._run,
    this.description,
    this.destructive = false,
  }) : choices = const [];

  const SettingsAction.chooser({
    required this.label,
    required this.icon,
    required this.choices,
  }) : _run = null,
       description = null,
       destructive = false;

  final String label;
  final IconData icon;
  final Future<void> Function()? _run;
  final String? description;
  final bool destructive;
  final List<SettingsAction> choices;

  Future<void> run() => _run!();
}

Future<SettingsAction?> chooseSettingsAction(
  BuildContext context, {
  required String title,
  required List<SettingsAction> actions,
}) async {
  final owner = ModalRoute.of(context);
  final choice = await showGakujoDialog<SettingsAction>(
    context: context,
    builder: (context) => GakujoSimpleDialog(
      title: Text(title),
      children: [
        for (final action in actions)
          ListTile(
            textColor: action.destructive
                ? Theme.of(context).colorScheme.error
                : null,
            iconColor: action.destructive
                ? Theme.of(context).colorScheme.error
                : null,
            leading: Icon(action.icon, size: 18),
            title: Text(action.label),
            subtitle: action.description == null
                ? null
                : Text(action.description!),
            onTap: () => Navigator.of(context).pop(action),
          ),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('キャンセル'),
          ),
        ),
      ],
    ),
  );
  return context.mounted && owner?.isCurrent != false ? choice : null;
}

class SettingsActionGroup extends StatefulWidget {
  const SettingsActionGroup({
    super.key,
    required this.actions,
    this.chooser,
    this.chooserIconOnly = false,
    this.enabled = true,
  }) : assert(!chooserIconOnly || chooser != null);
  final List<SettingsAction> actions;
  final bool enabled;
  final ({String label, IconData icon})? chooser;
  final bool chooserIconOnly;
  @override
  State<SettingsActionGroup> createState() => _SettingsActionGroupState();
}

class _SettingsActionGroupState extends State<SettingsActionGroup> {
  String? _activeDataAction;
  bool _choosing = false;

  Future<void> _choose(String label, List<SettingsAction> actions) async {
    if (!widget.enabled || _choosing || _activeDataAction != null) return;
    _choosing = true;
    try {
      final action = await chooseSettingsAction(
        context,
        title: label,
        actions: actions,
      );
      if (mounted && widget.enabled && action != null) {
        await _runDataAction(action.label, action.run);
      }
    } finally {
      _choosing = false;
    }
  }

  VoidCallback? _dataAction(SettingsAction action) {
    if (!widget.enabled || _activeDataAction != null) return null;
    return () {
      if (_choosing) return;
      if (action.choices.isNotEmpty) {
        unawaited(_choose(action.label, action.choices));
      } else {
        unawaited(_runDataAction(action.label, action.run));
      }
    };
  }

  Widget _actionButton(BuildContext context, SettingsAction action) =>
      OutlinedButton.icon(
        onPressed: _dataAction(action),
        style: action.destructive ? gakujoDestructiveStyle(context) : null,
        icon: Icon(action.icon),
        label: SettingsSearchLabel(action.label),
      );

  Future<void> _runDataAction(
    String label,
    Future<void> Function() action,
  ) async {
    if (_activeDataAction != null) return;
    setState(() => _activeDataAction = label);
    try {
      await action();
    } on Object catch (error, stackTrace) {
      developer.log(
        'Maintenance action failed: $label',
        name: 'MoreBetterGakujo',
        error: error,
        stackTrace: stackTrace,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          GakujoSnackBar(content: Text('「$label」に失敗しました')),
        );
      }
    } finally {
      if (mounted) setState(() => _activeDataAction = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final chooser = widget.chooser;
    final destructiveChooser =
        widget.actions.isNotEmpty &&
        widget.actions.every((action) => action.destructive);
    final onChoose =
        chooser != null && widget.enabled && _activeDataAction == null
        ? () => unawaited(_choose(chooser.label, widget.actions))
        : null;
    if (widget.chooserIconOnly && chooser != null) {
      return GakujoIconButton(
        tooltip: chooser.label,
        iconSize: 20,
        onPressed: onChoose,
        icon: _activeDataAction == null
            ? Icon(chooser.icon)
            : SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  semanticsLabel: '「$_activeDataAction」を処理しています',
                ),
              ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (chooser == null &&
            widget.actions.any((action) => action.choices.isNotEmpty))
          SettingsSearchColumn(
            children: [
              for (final (index, action) in widget.actions.indexed)
                if (action.choices.isNotEmpty)
                  SettingsNavigationRow(
                    label: action.label,
                    icon: action.icon,
                    onTap: _dataAction(action),
                    showDivider:
                        index + 1 < widget.actions.length &&
                        widget.actions[index + 1].choices.isNotEmpty,
                  )
                else
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: _actionButton(context, action),
                  ),
            ],
          )
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: settingsSearchRows([
              if (chooser != null)
                OutlinedButton.icon(
                  onPressed: onChoose,
                  style: destructiveChooser
                      ? gakujoDestructiveStyle(context)
                      : null,
                  icon: Icon(chooser.icon),
                  label: SettingsSearchLabel(chooser.label),
                )
              else
                for (final action in widget.actions)
                  _actionButton(context, action),
            ]),
          ),
        if (_activeDataAction != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Row(
              children: [
                const SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 8),
                Expanded(child: Text('「$_activeDataAction」を処理しています...')),
              ],
            ),
          ),
      ],
    );
  }
}

class AppBackupSection extends StatelessWidget {
  const AppBackupSection({
    super.key,
    this.onCreateBackup,
    this.onImportSettingsFromFile,
    this.onCreateDriveBackup,
    this.onListDriveBackups,
    this.enabled = true,
  });
  final Future<void> Function()? onCreateBackup,
      onImportSettingsFromFile,
      onCreateDriveBackup,
      onListDriveBackups;
  final bool enabled;

  SettingsAction _backupAction(
    String label,
    IconData icon,
    List<SettingsAction> choices,
  ) => choices.length == 1
      ? SettingsAction(label: label, icon: icon, run: choices.single.run)
      : SettingsAction.chooser(label: label, icon: icon, choices: choices);

  @override
  Widget build(BuildContext context) {
    final create = [
      if (onCreateBackup case final run?)
        SettingsAction(
          label: 'ファイルに保存',
          icon: LucideIcons.download,
          run: run,
          description: '端末設定・ダウンロード履歴などをJSONで保存',
        ),
      if (onCreateDriveBackup case final run?)
        SettingsAction(
          label: 'Google ドライブに保存',
          icon: LucideIcons.cloudUpload,
          run: run,
          description: '同期データを暗号化',
        ),
    ];
    final restore = [
      if (onImportSettingsFromFile case final run?)
        SettingsAction(
          label: 'ファイルから読み込み',
          icon: LucideIcons.fileInput,
          run: run,
          description: '端末設定・ダウンロード履歴などを復元',
        ),
      if (onListDriveBackups case final run?)
        SettingsAction(
          label: 'Google ドライブから復元',
          icon: LucideIcons.cloudDownload,
          run: run,
          description: '同期データのみ復元',
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SettingsSubheading('バックアップ'),
        const SizedBox(height: 8),
        const Text('ログイン情報・2FA秘密鍵は対象外'),
        const SizedBox(height: 8),
        SettingsActionGroup(
          enabled: enabled,
          actions: [
            if (create.isNotEmpty)
              _backupAction('バックアップを作成', LucideIcons.archive, create),
            if (restore.isNotEmpty)
              _backupAction('バックアップから復元', LucideIcons.fileInput, restore),
          ],
        ),
      ],
    );
  }
}

class AppUpdateSection extends StatefulWidget {
  const AppUpdateSection({
    super.key,
    required this.settings,
    required this.onFlagChanged,
    required this.onCheckUpdates,
  });
  final GakujoAppSettings settings;
  final void Function(GakujoFeatureFlag, bool) onFlagChanged;
  final Future<void> Function() onCheckUpdates;
  @override
  State<AppUpdateSection> createState() => _AppUpdateSectionState();
}

class _AppUpdateSectionState extends State<AppUpdateSection> {
  bool _isCheckingForUpdates = false;
  Future<void> _checkForUpdates() async {
    if (_isCheckingForUpdates) {
      return;
    }
    setState(() {
      _isCheckingForUpdates = true;
    });
    try {
      await widget.onCheckUpdates();
    } finally {
      if (mounted) {
        setState(() {
          _isCheckingForUpdates = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => SettingsSearchColumn(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    heading: const SettingsSubheading('アップデート'),
    children: [
      Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          onPressed: _isCheckingForUpdates
              ? null
              : () => unawaited(_checkForUpdates()),
          icon: _isCheckingForUpdates
              ? const SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(LucideIcons.download),
          label: SettingsSearchLabel(_isCheckingForUpdates ? '確認中...' : '確認'),
        ),
      ),
      FeatureFlagsSection(
        settings: widget.settings,
        onChanged: widget.onFlagChanged,
        title: null,
        flags: settingsAppFeatureFlags,
      ),
    ],
  );
}

class AppSupportButton extends StatelessWidget {
  const AppSupportButton({
    super.key,
    required this.onCreateErrorReport,
    required this.onOpenUrl,
    this.reportEndpoint,
    this.collectDiagnostics,
    this.reportClient,
    this.loadVersion,
  });
  final Future<void> Function() onCreateErrorReport;
  final Future<void> Function(Uri) onOpenUrl;
  final Uri? reportEndpoint;
  final Future<String> Function()? collectDiagnostics;
  final ReportClient? reportClient;
  final Future<String> Function()? loadVersion;
  @override
  Widget build(BuildContext context) => SettingsActionGroup(
    chooser: (label: '不具合・要望を報告', icon: LucideIcons.bug),
    chooserIconOnly: true,
    actions: [
      if (reportEndpoint case final endpoint?)
        SettingsAction(
          label: 'アプリから報告する',
          icon: LucideIcons.messageSquareWarning,
          description: 'GitHub アカウント不要',
          run: () async {
            unawaited(
              showGakujoDialog<void>(
                context: context,
                barrierDismissible: false,
                builder: (_) => ReportDialog(
                  client: reportClient ?? ReportClient(endpoint: endpoint),
                  collectDiagnostics:
                      collectDiagnostics ??
                      () async => throw StateError('Diagnostics unavailable'),
                  onOpenUrl: onOpenUrl,
                  loadVersion: loadVersion,
                ),
              ),
            );
          },
        ),
      SettingsAction(
        label: 'エラー報告パッケージ作成',
        icon: LucideIcons.packageOpen,
        run: onCreateErrorReport,
      ),
      SettingsAction(
        label: 'GitHub で報告（アカウントが必要）',
        icon: gakujoLayoutItemIcon('openExternal'),
        description: '即時公開。氏名・学籍番号・ログイン情報・学情の画面は載せない',
        run: () => onOpenUrl(
          Uri.parse(
            'https://github.com/terudoru/gakujo-chan-extender/issues/new',
          ),
        ),
      ),
    ],
  );
}

class AppDataShortcutsSection extends StatelessWidget {
  const AppDataShortcutsSection({
    super.key,
    required this.onShowDownloadHistory,
    required this.onShowFailedDownloads,
    required this.onShowCourseMaterials,
    required this.onShowCachedReports,
    required this.onShowDrafts,
    required this.onShowFavorites,
    required this.onShowDataManagement,
  });

  final Future<void> Function() onShowDownloadHistory;
  final Future<void> Function() onShowFailedDownloads;
  final Future<void> Function() onShowCourseMaterials;
  final Future<void> Function() onShowCachedReports;
  final Future<void> Function() onShowDrafts;
  final Future<void> Function() onShowFavorites;
  final Future<void> Function() onShowDataManagement;

  @override
  Widget build(BuildContext context) => SettingsSearchColumn(
    children: [
      SettingsNavigationRow(
        label: 'ダウンロード記録',
        icon: LucideIcons.history,
        showDivider: true,
        onTap: () async {
          final choice = await chooseSettingsAction(
            context,
            title: 'ダウンロード記録',
            actions: [
              SettingsAction(
                label: 'ダウンロード履歴',
                icon: LucideIcons.history,
                run: onShowDownloadHistory,
              ),
              SettingsAction(
                label: '失敗したダウンロード',
                icon: LucideIcons.circleAlert,
                run: onShowFailedDownloads,
              ),
              SettingsAction(
                label: '授業ごとの資料',
                icon: LucideIcons.folders,
                run: onShowCourseMaterials,
              ),
            ],
          );
          await choice?.run();
        },
      ),
      SettingsNavigationRow(
        label: '保存済み課題一覧',
        icon: LucideIcons.clipboardList,
        onTap: () => unawaited(onShowCachedReports()),
        showDivider: true,
      ),
      SettingsNavigationRow(
        label: '下書き',
        icon: LucideIcons.filePenLine,
        onTap: () => unawaited(onShowDrafts()),
        showDivider: true,
      ),
      SettingsNavigationRow(
        label: 'お気に入り',
        icon: LucideIcons.bookmark,
        onTap: () => unawaited(onShowFavorites()),
        showDivider: true,
      ),
      SettingsNavigationRow(
        label: 'データ管理',
        icon: LucideIcons.database,
        onTap: () => unawaited(onShowDataManagement()),
      ),
    ],
  );
}

class AppIntegrationSection extends StatelessWidget {
  const AppIntegrationSection({
    super.key,
    required this.onScheduleIntegration,
  });

  final Future<void> Function() onScheduleIntegration;

  @override
  Widget build(BuildContext context) {
    return SettingsSearchColumn(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      heading: const SettingsSubheading('カレンダー'),
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: () => unawaited(onScheduleIntegration()),
            icon: const Icon(LucideIcons.calendarCheck),
            label: const SettingsSearchLabel('スケジュール連携'),
          ),
        ),
      ],
    );
  }
}
