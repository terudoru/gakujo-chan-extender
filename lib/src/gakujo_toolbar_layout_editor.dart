part of 'gakujo_web_app.dart';

class GakujoToolbarLayoutEditor extends StatefulWidget {
  const GakujoToolbarLayoutEditor({
    super.key,
    required this.initialLayout,
    required this.onSave,
  });
  final GakujoToolbarLayout initialLayout;
  final Future<bool> Function(GakujoToolbarLayout) onSave;
  @override
  State<GakujoToolbarLayoutEditor> createState() => _LayoutEditorState();
}

class _LayoutEditorState extends State<GakujoToolbarLayoutEditor> {
  late List<String> _toolbar = [...widget.initialLayout.toolbar];
  late List<String> _menu = [...widget.initialLayout.menu];
  late Map<String, GakujoToolbarLink> _links = {...widget.initialLayout.links};
  final _toolbarScroll = ScrollController();
  final _menuScroll = ScrollController();
  bool get _phone => isGakujoPhone(context);
  bool get _landscapePhone => isGakujoLandscapePhone(context);
  bool get _compact => _phone || MediaQuery.sizeOf(context).width < 600;
  bool _saving = false;
  String? _error;
  GakujoToolbarLayout get _layout =>
      GakujoToolbarLayout(toolbar: _toolbar, menu: _menu, links: _links);

  @override
  void dispose() {
    _toolbarScroll.dispose();
    _menuScroll.dispose();
    super.dispose();
  }

  Future<void> _editLink([String? id]) async {
    final link = await showGakujoDialog<GakujoToolbarLink>(
      context: context,
      builder: (_) => _ToolbarLinkFields(original: _links[id]),
    );
    if (!mounted || link == null) return;
    setState(() {
      if (id != null) {
        _links[id] = link;
      } else {
        final key = 'link:${DateTime.now().microsecondsSinceEpoch}';
        _links[key] = link;
        _menu.add(key);
      }
    });
  }

  Future<void> _save() async {
    final layout = _layout;
    if (layout.validationError case final error?) {
      setState(() => _error = error);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    var saved = false;
    try {
      saved = await widget.onSave(layout);
    } on Object {
      /* Preserve edits. */
    }
    if (!mounted) return;
    if (saved) {
      Navigator.pop(context);
    } else {
      setState(() {
        _saving = false;
        _error = '保存できませんでした。編集内容を残しています。';
      });
    }
  }

  Widget _section(String title, List<String> items, bool bar) {
    final controller = _phone ? (bar ? _toolbarScroll : _menuScroll) : null;
    Widget listViewport(Widget list) => Expanded(
      child: controller == null
          ? list
          : Scrollbar(controller: controller, thumbVisibility: true, child: list),
    );

    final indices = [
      for (var index = 0; index < items.length; index++)
        if (!_phone || (items[index] != 'spacer' && items[index] != 'zoom'))
          index,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 8, end: 4),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
              ),
              SizedBox.square(
                dimension: _compact ? 48 : 40,
                child: GakujoPopupMenuButton<String>(
                  enabled: !_saving,
                  tooltip: '追加',
                  icon: const Icon(LucideIcons.plus),
                  iconSize: 18,
                  constraints: const BoxConstraints(
                    minWidth: 300,
                    maxWidth: 336,
                  ),
                  onSelected: (id) => setState(() => items.add(id)),
                  itemBuilder: (_) => [
                    for (final id in [
                      ...GakujoToolbarLayout.labels.keys,
                      ..._links.keys,
                      if (bar && !_phone) 'spacer' else if (!bar) 'divider',
                    ])
                      if ((!_phone || id != 'zoom') &&
                          (bar || id != 'menu') &&
                          (id == 'divider' ||
                              id == 'spacer' ||
                              !items.contains(id)))
                        PopupMenuItem(
                          value: id,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                gakujoLayoutItemIcon(
                                  id,
                                  destination: _links[id]?.destination,
                                ),
                                size: 18,
                              ),
                              const SizedBox(width: 8),
                              Expanded(child: Text(_layout.label(id))),
                            ],
                          ),
                        ),
                  ],
                ),
              ),
            ],
          ),
        ),
        listViewport(
          ReorderableListView.builder(
            scrollController: controller,
            primary: false,
            padding: const EdgeInsets.only(bottom: 8),
            buildDefaultDragHandles: false,
            itemCount: indices.length,
            onReorderItem: (oldIndex, newIndex) {
              if (!_saving) {
                setState(() {
                  if (oldIndex == newIndex) return;
                  items.insert(
                    indices[newIndex],
                    items.removeAt(indices[oldIndex]),
                  );
                });
              }
            },
            itemBuilder: (_, visibleIndex) {
              final index = indices[visibleIndex];
              final id = items[index];
              final label = _layout.label(id);
              return ListTile(
                key: ValueKey(title + index.toString() + id),
                dense: true,
                minTileHeight: _compact ? 48 : 40,
                minVerticalPadding: _phone ? 6 : 0,
                minLeadingWidth: 18,
                horizontalTitleGap: 12,
                contentPadding: const EdgeInsetsDirectional.only(
                  start: 8,
                  end: 4,
                ),
                onTap: !_saving && _links.containsKey(id)
                    ? () => unawaited(_editLink(id))
                    : null,
                leading: Icon(
                  gakujoLayoutItemIcon(
                    id,
                    destination: _links[id]?.destination,
                  ),
                  size: 18,
                ),
                title: Text(
                  _phone && id == 'akiko' ? 'AKIKO（空き講義室検索）' : label,
                  maxLines: _phone ? 2 : 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox.square(
                      dimension: _compact ? 48 : 40,
                      child: GakujoPopupMenuButton<String>(
                        enabled: !_saving,
                        tooltip: '$title: $labelの操作',
                        icon: Icon(gakujoLayoutItemIcon('menu')),
                        iconSize: 18,
                        onSelected: (choice) {
                          if (choice == 'edit') {
                            unawaited(_editLink(id));
                            return;
                          }
                          setState(() {
                            if (choice == 'delete') {
                              _links.remove(id);
                              _toolbar.removeWhere((v) => v == id);
                              _menu.removeWhere((v) => v == id);
                            } else {
                              final value = items.removeAt(index);
                              if (choice == 'up') {
                                items.insert(indices[visibleIndex - 1], value);
                              } else if (choice == 'down') {
                                items.insert(indices[visibleIndex + 1], value);
                              }
                            }
                          });
                        },
                        itemBuilder: (_) => [
                          if (visibleIndex > 0)
                            const PopupMenuItem(
                              value: 'up',
                              child: Text('上へ移動'),
                            ),
                          if (visibleIndex + 1 < indices.length)
                            const PopupMenuItem(
                              value: 'down',
                              child: Text('下へ移動'),
                            ),
                          if (_links.containsKey(id))
                            const PopupMenuItem(
                              value: 'edit',
                              child: Text('リンクを編集'),
                            ),
                          PopupMenuItem(
                            value: 'remove',
                            child: Text(
                              '配置から削除',
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          ),
                          if (_links.containsKey(id))
                            PopupMenuItem(
                              value: 'delete',
                              child: Text(
                                'リンクを削除',
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.error,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (_phone) const SizedBox(width: 16),
                    ReorderableDragStartListener(
                      index: visibleIndex,
                      enabled: !_saving,
                      child: SizedBox.square(
                        dimension: _compact ? 48 : 36,
                        child: Icon(
                          LucideIcons.gripVertical,
                          size: 18,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  void _resetLayout() {
    setState(() {
      final defaults = GakujoToolbarLayout.defaults();
      _toolbar = [...defaults.toolbar];
      _menu = [...defaults.menu];
      _links = {...defaults.links};
      _error = null;
    });
  }

  Future<void> _confirmReset() async {
    final confirmed = await showGakujoDialog<bool>(
      context: context,
      builder: (dialogContext) => GakujoAlertDialog(
        title: const Text('初期状態に戻しますか？'),
        content: const Text('追加したリンクと配置を初期状態に戻します。'),
        actions: [
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('キャンセル'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('戻す'),
          ),
        ],
      ),
    );
    if (mounted && confirmed == true) _resetLayout();
  }

  Widget _saveButton() => FilledButton(
    style: _phone
        ? FilledButton.styleFrom(
            minimumSize: Size(_landscapePhone ? 48 : 120, 48),
          )
        : null,
    onPressed: _saving ? null : _save,
    child: Text(_saving ? '保存中…' : '保存'),
  );

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: PhoneDialog(
      title: _phone
          ? Text('配置を編集', style: Theme.of(context).textTheme.titleMedium)
          : const Text('ツールバーとメニューを編集'),
      appBarActions: _phone
          ? [
              if (_landscapePhone) ...[
                IconButton(
                  tooltip: 'リンクを追加',
                  style: IconButton.styleFrom(
                    fixedSize: const Size.square(48),
                    visualDensity: VisualDensity.standard,
                  ),
                  onPressed: _saving ? null : () => unawaited(_editLink()),
                  icon: const Icon(LucideIcons.plus),
                ),
                _saveButton(),
              ],
              SizedBox.square(
                dimension: 48,
                child: PopupMenuButton<String>(
                  enabled: !_saving,
                  tooltip: '編集メニュー',
                  icon: const Icon(LucideIcons.ellipsisVertical),
                  onSelected: (_) => unawaited(_confirmReset()),
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'reset', child: Text('初期状態に戻す')),
                  ],
                ),
              ),
            ]
          : null,
      content: SizedBox(
        width: 560,
        height: 494,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_error case final error?) Text(error),
            if (_phone && MediaQuery.sizeOf(context).width >= 600)
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: _section('ツールバー', _toolbar, true)),
                    const VerticalDivider(width: 14),
                    Expanded(child: _section('メニュー', _menu, false)),
                  ],
                ),
              )
            else ...[
              Expanded(child: _section('ツールバー', _toolbar, true)),
              const Divider(height: 14),
              Expanded(child: _section('メニュー', _menu, false)),
            ],
          ],
        ),
      ),
      actions: _landscapePhone
          ? null
          : [
              SizedBox(
                width: double.infinity,
                child: OverflowBar(
                  alignment: MainAxisAlignment.spaceBetween,
                  overflowAlignment: OverflowBarAlignment.start,
                  spacing: 8,
                  overflowSpacing: 4,
                  children: [
                    if (_phone)
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(48, 48),
                          visualDensity: VisualDensity.standard,
                        ),
                        onPressed: _saving
                            ? null
                            : () => unawaited(_editLink()),
                        icon: const Icon(LucideIcons.plus),
                        label: const Text('リンクを追加'),
                      )
                    else
                      Wrap(
                        spacing: 4,
                        children: [
                          TextButton(
                            onPressed: _saving
                                ? null
                                : () => unawaited(_editLink()),
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                            ),
                            child: const Text('リンクを追加'),
                          ),
                          TextButton(
                            onPressed: _saving ? null : _resetLayout,
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                            ),
                            child: const Text('初期状態に戻す'),
                          ),
                        ],
                      ),
                    Wrap(
                      spacing: 8,
                      children: [
                        if (!_phone)
                          TextButton(
                            onPressed: _saving
                                ? null
                                : () => Navigator.pop(context),
                            child: const Text('キャンセル'),
                          ),
                        _saveButton(),
                      ],
                    ),
                  ],
                ),
              ),
            ],
    ),
  );
}
