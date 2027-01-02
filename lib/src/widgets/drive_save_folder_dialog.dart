import 'dart:async';

import 'package:flutter/material.dart';
import 'package:gakujo_theme/gakujo_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../gakujo_app_settings.dart';
import '../google_drive_file_saver.dart';
import '../star_sync/star_sync_google_auth.dart';
import '../star_sync/star_sync_quota_meter.dart';
import '../star_sync/star_sync_transport.dart';
import 'settings_card.dart';
import 'settings_dialog.dart';
import 'settings_picker_row.dart';
import 'settings_search.dart';
import 'settings_sections.dart';
import 'star_sync_section.dart';

typedef DriveFolderCommit = Future<void> Function(
  Future<void> Function() write,
);

class DriveSaveFolderDialog extends StatefulWidget {
  const DriveSaveFolderDialog({
    super.key,
    required this.load,
    required this.pick,
    this.parentId,
    this.pickParent,
    required this.create,
    required this.save,
    required this.currentId,
  });

  final Future<List<GoogleDriveFolder>> Function() load;
  final Future<GoogleDriveFolder?> Function() pick;
  final Future<String?> Function(String)? parentId;
  final Future<GoogleDriveFolder?> Function(String)? pickParent;
  final Future<GoogleDriveFolder> Function(String) create;
  final Future<void> Function(String?, DriveFolderCommit) save;
  final String? currentId;

  @override
  State<DriveSaveFolderDialog> createState() => _DriveSaveFolderDialogState();
}

enum _Action { load, pick, parent, create, save }

class _NoParent implements Exception {}

class _FolderCommitGuard extends PopEntry<void> {
  @override
  final canPopNotifier = const AlwaysStoppedAnimation<bool>(false);
}

class _DriveSaveFolderDialogState extends State<DriveSaveFolderDialog> {
  final _name = TextEditingController();
  final _search = TextEditingController();
  final _searchPaths = Expando<String>();
  List<GoogleDriveFolder> _folders = [];
  List<GoogleDriveFolder> _visible = [];
  String _query = '';

  void _filterFolders() {
    _query = normalizeGakujoSearchText(_search.text);
    final terms = _query.split(' ');
    _visible = _query.isEmpty
        ? _folders
        : _folders.where((folder) {
            final path = _searchPaths[folder] ??= normalizeGakujoSearchText(folder.path);
            return terms.every(path.contains);
          }).toList();
  }

  String? _selectedId;
  String? _parentId;
  int _parentRevision = 0;
  _Action? _action;
  bool _committing = false;
  String? _loadError;
  String? _error;

  @override
  void initState() {
    super.initState();
    _selectedId = widget.currentId;
    unawaited(_run(_Action.load));
  }

  Future<void> _run(_Action action) async {
    if (_action != null ||
        (action != _Action.load && ModalRoute.of(context)?.isCurrent != true)) {
      return;
    }
    setState(() {
      _action = action;
      _error = null;
      if (action == _Action.load) _loadError = null;
    });
    try {
      switch (action) {
        case _Action.load:
          final folders = await widget.load();
          if (!mounted) return;
          // A just-picked folder may not have appeared in files.list yet.
          final byId = {
            for (final f in _folders) f.id: f,
            for (final f in folders) f.id: f,
          };
          _folders = byId.values.toList()
            ..sort((a, b) => a.path.compareTo(b.path));
        case _Action.pick:
        case _Action.parent:
        case _Action.create:
          GoogleDriveFolder? folder;
          if (action == _Action.parent) {
            final parent = await widget.parentId!(_selectedId!);
            if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
            if (parent == null) throw _NoParent();
            folder = await widget.pickParent!(parent);
          } else {
            folder = action == _Action.pick
                ? await widget.pick()
                : await widget.create(_name.text);
          }
          if (!mounted || folder == null) return;
          final chosen = folder;
          _folders = [..._folders.where((f) => f.id != chosen.id), chosen]
            ..sort((a, b) => a.path.compareTo(b.path));
          _selectedId = folder.id;
          _search.clear();
          if (action == _Action.create) _name.clear();
        case _Action.save:
          await widget.save(_selectedId, _commit);
          if (mounted && ModalRoute.of(context)?.isCurrent == true) {
            Navigator.pop(context);
          }
          return;
      }
      _filterFolders();
      unawaited(_refreshParent());
    } catch (error) {
      if (!mounted) return;
      final message = _message(error, action);
      if (action == _Action.load) {
        _loadError = message;
      } else {
        _error = message;
      }
    } finally {
      if (mounted) setState(() => _action = null);
    }
  }

  // The parent shortcut is optional. Saving still validates the chosen folder.
  Future<void> _refreshParent() async {
    final revision = ++_parentRevision;
    _parentId = null;
    final selected = _selectedId;
    if (selected == null || widget.parentId == null || widget.pickParent == null) {
      return;
    }
    try {
      final parent = await widget.parentId!(selected);
      if (mounted && revision == _parentRevision && parent != null) {
        setState(() => _parentId = parent);
      }
    } catch (_) {
      // Keep the selection usable without the shortcut.
    }
  }

  Future<void> _commit(Future<void> Function() write) async {
    if (!mounted) return;
    final route = ModalRoute.of(context);
    if (route == null || !route.isCurrent) return;
    // The save can leave the queue between frames. Guard Back synchronously
    // when the storage write starts, including before the button rebuilds.
    final guard = _FolderCommitGuard();
    route.registerPopEntry(guard);
    setState(() => _committing = true);
    try {
      await write();
    } finally {
      route.unregisterPopEntry(guard);
      if (mounted) setState(() => _committing = false);
    }
  }

  String _message(Object error, _Action action) => switch (error) {
    _NoParent() => '上のフォルダがありません',
    GoogleDriveSaveFolderShared() => '自分の共有していないフォルダを選択',
    GoogleDriveSaveFolderMissing() => '現在のアカウントでは確認できません。保存先を再選択',
    GoogleDriveDisabled() => '組織が Google ドライブを制限中',
    GoogleDriveStorageFull() => 'Google ドライブの空き容量が足りません',
    StarSyncGoogleAuthException(
      kind: StarSyncGoogleAuthErrorKind.notSignedIn,
    ) =>
      'ログインが変わりました。設定を開き直してください',
    StarSyncTransportException(kind: StarSyncTransportErrorKind.auth) =>
      'アクセス権限がありません。保存先のアカウントで再選択',
    StarSyncGoogleAuthException(kind: != StarSyncGoogleAuthErrorKind.failed) ||
    StarSyncTransportException() ||
    StarSyncQuotaExceeded() => starSyncErrorMessage(error),
    _ => switch (action) {
      _Action.load => 'フォルダの一覧を読み込めませんでした',
      _Action.parent => '上のフォルダを選べません',
      _Action.pick => 'フォルダを選べません',
      _Action.create => 'フォルダを作成できませんでした',
      _Action.save => '保存先を変更できませんでした',
    },
  };

  @override
  void dispose() {
    _name.dispose();
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final idle = _action == null;
    final selected = _folders.where((f) => f.id == _selectedId).firstOrNull;
    final knownSelection = _selectedId == null || selected != null;
    final theme = Theme.of(context);
    final dialog = GakujoAlertDialog(
      titlePadding: SettingsDialogTheme.titlePadding,
      contentPadding: SettingsDialogTheme.contentPadding,
      actionsPadding: SettingsDialogTheme.actionsPadding,
      insetPadding: MediaQuery.sizeOf(context).width < 400
          ? const EdgeInsets.all(16)
          : null,
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const SettingsSubheading('保存先フォルダ', icon: LucideIcons.folderOpen),
          if (_error != null)
            Text(
              _error!,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
        ],
      ),
      content: SizedBox(
        width: 432,
        child: RadioGroup<String>(
          groupValue: _selectedId ?? '',
          onChanged: (value) {
            if (_action != null) return;
            setState(() {
              _selectedId = value == null || value.isEmpty ? null : value;
              _error = null;
              _parentId = null;
            });
            unawaited(_refreshParent());
          },
          child: SettingsCard(
            child: CustomScrollView(
              shrinkWrap: true,
              slivers: [
                SliverList.list(children: [
                  const Text('自分の共有していないフォルダを選択。'),
                  const SizedBox(height: 12),
                  SettingsPickerRow(
                    icon: LucideIcons.folderOpen,
                    label: 'Google ドライブ',
                    value: _selectedId == null
                        ? '既定（More Better Gakujo）'
                        : selected?.path,
                    onPressed: idle ? () => _run(_Action.pick) : null,
                  ),
                  const SizedBox(height: 8),
                  if (_selectedId != null &&
                      _parentId != null &&
                      widget.pickParent != null)
                    OutlinedButton(
                      onPressed: idle ? () => _run(_Action.parent) : null,
                      child: const Text('1つ上のフォルダを選ぶ'),
                    ),
                  if (!idle) const LinearProgressIndicator(),
                  GakujoFocusOutline(
                    child: RadioListTile<String>(
                      title: const Text('既定（More Better Gakujo）'),
                      enabled: idle,
                      value: '',
                    ),
                  ),
                  if (_loadError != null) ...[
                    Text(_loadError!),
                    TextButton(
                      onPressed: idle ? () => _run(_Action.load) : null,
                      child: const Text('一覧を再読み込み'),
                    ),
                  ] else if (idle && !knownSelection)
                    const Text('前回のフォルダを確認できません。保存先を再選択'),
                  if (_folders.length > 10)
                    TextField(
                      controller: _search,
                      enabled: idle,
                      onChanged: (_) => setState(_filterFolders),
                      decoration: settingsSearchDecoration(
                        context,
                        label: 'フォルダを検索',
                        onClear: _search.text.isEmpty || !idle
                            ? null
                            : () => setState(() {
                                _search.clear();
                                _filterFolders();
                              }),
                      ).copyWith(fillColor: settingsBackground(context)),
                    ),
                  if (_query.isNotEmpty && _visible.isEmpty)
                    const Padding(
                      padding: EdgeInsets.only(top: 12),
                      child: Text('該当するフォルダがありません'),
                    ),
                ]),
                SliverList.builder(
                  itemCount: _visible.length,
                  itemBuilder: (context, index) {
                    final folder = _visible[index];
                    return GakujoFocusOutline(
                      key: ValueKey(folder.id),
                      child: RadioListTile<String>(
                        title: Text(folder.path),
                        enabled: idle,
                        value: folder.id,
                      ),
                    );
                  },
                ),
                SliverPadding(
                  padding: const EdgeInsets.only(top: 12),
                  sliver: SliverToBoxAdapter(
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _name,
                            enabled: idle,
                            onSubmitted: (value) {
                              if (value.trim().isNotEmpty) {
                                unawaited(_run(_Action.create));
                              }
                            },
                            decoration: const InputDecoration(labelText: 'フォルダ名'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ValueListenableBuilder(
                          valueListenable: _name,
                          builder: (context, value, _) => FilledButton(
                            onPressed: idle && value.text.trim().isNotEmpty
                                ? () => _run(_Action.create)
                                : null,
                            child: const Text('作成'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _committing
              ? null
              : () {
                  if (!_committing &&
                      ModalRoute.of(context)?.isCurrent == true) {
                    Navigator.pop(context);
                  }
                },
          child: const Text('キャンセル'),
        ),
        FilledButton(
          onPressed: idle && knownSelection ? () => _run(_Action.save) : null,
          child: const Text('保存'),
        ),
      ],
    );
    return SettingsDialogTheme(child: dialog);
  }
}
