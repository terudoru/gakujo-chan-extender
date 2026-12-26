import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:gakujo_theme/gakujo_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../gakujo_quick_jump_destination.dart';
import '../gakujo_keyboard_shortcuts.dart';
import 'gakujo_gpa_taunt.dart';

bool gakujoTouchToolbar(BuildContext context) =>
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS) &&
    // A host can explicitly embed these controls in a compact app bar.
    (context.findAncestorWidgetOfExactType<AppBar>()?.toolbarHeight ?? 48) >=
        48;
double gakujoToolbarExtent(BuildContext context) =>
    gakujoTouchToolbar(context) ? 48 : 40;
const _toolbarButtonExtent = 40.0;
const _toolbarIconSize = 20.0;
const _toolbarGroupInset = 4.0;
const _toolbarGroupVerticalInset = 4.0;
const _zoomResetButtonWidth = 56.0;

IconData gakujoLayoutItemIcon(
  String id, {
  GakujoQuickJumpDestination? destination,
}) => switch (destination) {
  GakujoQuickJumpDestination.grades => LucideIcons.graduationCap,
  GakujoQuickJumpDestination.reports => LucideIcons.clipboardList,
  GakujoQuickJumpDestination.messages => LucideIcons.messagesSquare,
  GakujoQuickJumpDestination.downloads => LucideIcons.download,
  GakujoQuickJumpDestination.syllabus => LucideIcons.bookOpen,
  GakujoQuickJumpDestination.schedule => LucideIcons.calendarDays,
  null => switch (id) {
    'gpa' => LucideIcons.chartColumn,
    'navigation' => LucideIcons.arrowLeftRight,
    'zoom' => LucideIcons.zoomIn,
    'spacer' => LucideIcons.space,
    'divider' => LucideIcons.minus,
    'reload' => LucideIcons.refreshCw,
    'home' => LucideIcons.house,
    'messageStars' => LucideIcons.star,
    'akiko' => LucideIcons.doorOpen,
    'settings' => LucideIcons.settings,
    'menu' => LucideIcons.ellipsisVertical,
    'hostedPlanner' => LucideIcons.notebookTabs,
    'coursePlanner' => LucideIcons.externalLink,
    'notificationHistory' => LucideIcons.bell,
    'copyCoursePlanner' || 'copyUrl' => LucideIcons.copy,
    'registrationAssist' => LucideIcons.calendarPlus,
    'addFavorite' => LucideIcons.bookmarkPlus,
    'openExternal' => LucideIcons.externalLink,
    'hidePersonalInfo' => LucideIcons.eyeOff,
    'showPersonalInfo' => LucideIcons.eye,
    'discussions' => LucideIcons.messageCircle,
    _ => LucideIcons.link,
  },
};

class GakujoNavigationActions extends StatelessWidget {
  const GakujoNavigationActions({
    super.key,
    required this.canGoBack,
    required this.canGoForward,
    required this.onBack,
    required this.onForward,
    this.iconSize = _toolbarIconSize,
  });

  static const width = 2 * (_toolbarButtonExtent + _toolbarGroupInset);

  final bool canGoBack;
  final bool canGoForward;
  final VoidCallback onBack;
  final VoidCallback onForward;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    return _ToolbarButtonGroup(
      width: gakujoTouchToolbar(context) ? 104 : width,
      children: [
        GakujoIconButton(
          tooltip: GakujoKeyboardAction.back.tooltip('前のページ'),
          onPressed: canGoBack ? onBack : null,
          icon: const Icon(LucideIcons.arrowLeftDir),
          iconSize: gakujoTouchToolbar(context) ? 22 : iconSize,
          visualDensity: gakujoTouchToolbar(context)
              ? VisualDensity.standard
              : VisualDensity.compact,
          constraints: BoxConstraints.tightFor(
            width: gakujoToolbarExtent(context),
            height: gakujoToolbarExtent(context),
          ),
        ),
        GakujoIconButton(
          tooltip: GakujoKeyboardAction.forward.tooltip('次のページ'),
          onPressed: canGoForward ? onForward : null,
          icon: const Icon(LucideIcons.arrowRightDir),
          iconSize: gakujoTouchToolbar(context) ? 22 : iconSize,
          visualDensity: gakujoTouchToolbar(context)
              ? VisualDensity.standard
              : VisualDensity.compact,
          constraints: BoxConstraints.tightFor(
            width: gakujoToolbarExtent(context),
            height: gakujoToolbarExtent(context),
          ),
        ),
      ],
    );
  }
}

class GakujoReloadAction extends StatelessWidget {
  const GakujoReloadAction({
    super.key,
    required this.enabled,
    required this.onReload,
  });

  final bool enabled;
  final VoidCallback onReload;

  @override
  Widget build(BuildContext context) {
    return GakujoIconButton(
      tooltip: GakujoKeyboardAction.reload.tooltip('再読み込み'),
      onPressed: enabled ? onReload : null,
      icon: Icon(gakujoLayoutItemIcon('reload')),
      iconSize: gakujoTouchToolbar(context) ? 22 : _toolbarIconSize,
      visualDensity: gakujoTouchToolbar(context)
          ? VisualDensity.standard
          : VisualDensity.compact,
      constraints: BoxConstraints.tightFor(
        width: gakujoToolbarExtent(context),
        height: gakujoToolbarExtent(context),
      ),
    );
  }
}

class GakujoZoomActions extends StatelessWidget {
  const GakujoZoomActions({
    super.key,
    required this.zoomPercent,
    required this.canZoomOut,
    required this.canZoomIn,
    required this.onZoomOut,
    this.onReset,
    required this.onZoomIn,
    this.iconSize = _toolbarIconSize,
    this.showShortcutHints = true,
  });

  static double widthOf(BuildContext context) =>
      (gakujoTouchToolbar(context) ? 104 : GakujoNavigationActions.width) +
      _resetWidth(context);

  static double _resetWidth(BuildContext context) =>
      _zoomResetButtonWidth * MediaQuery.textScalerOf(context).scale(14) / 14;

  final int zoomPercent;
  final bool canZoomOut;
  final bool canZoomIn;
  final VoidCallback onZoomOut;
  final VoidCallback? onReset;
  final VoidCallback onZoomIn;
  final double iconSize;
  final bool showShortcutHints;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final resetWidth = _resetWidth(context);
    return _ToolbarButtonGroup(
      width: widthOf(context),
      children: [
        GakujoIconButton(
          tooltip: _tooltip(GakujoKeyboardAction.zoomOut, '縮小'),
          onPressed: canZoomOut ? onZoomOut : null,
          icon: const Icon(LucideIcons.minus),
          iconSize: gakujoTouchToolbar(context) ? 22 : iconSize,
          visualDensity: gakujoTouchToolbar(context)
              ? VisualDensity.standard
              : VisualDensity.compact,
          constraints: BoxConstraints.tightFor(
            width: gakujoToolbarExtent(context),
            height: gakujoToolbarExtent(context),
          ),
        ),
        if (onReset == null)
          SizedBox(
            width: resetWidth,
            child: Center(
              child: Text(
                '$zoomPercent%',
                style: TextStyle(color: colors.onSurfaceVariant),
              ),
            ),
          )
        else
          GakujoTooltip(
            message: _tooltip(GakujoKeyboardAction.zoomReset, '100%に戻す'),
            child: TextButton(
              onPressed: onReset,
              style: TextButton.styleFrom(
                visualDensity: gakujoTouchToolbar(context)
                    ? VisualDensity.standard
                    : VisualDensity.compact,
                fixedSize: Size(resetWidth, gakujoToolbarExtent(context)),
                padding: const EdgeInsets.symmetric(horizontal: 6),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                '$zoomPercent%',
                style: TextStyle(color: colors.onSurfaceVariant),
                maxLines: 1,
                overflow: TextOverflow.clip,
              ),
            ),
          ),
        GakujoIconButton(
          tooltip: _tooltip(GakujoKeyboardAction.zoomIn, '拡大'),
          onPressed: canZoomIn ? onZoomIn : null,
          icon: const Icon(LucideIcons.plus),
          iconSize: gakujoTouchToolbar(context) ? 22 : iconSize,
          visualDensity: gakujoTouchToolbar(context)
              ? VisualDensity.standard
              : VisualDensity.compact,
          constraints: BoxConstraints.tightFor(
            width: gakujoToolbarExtent(context),
            height: gakujoToolbarExtent(context),
          ),
        ),
      ],
    );
  }

  String _tooltip(GakujoKeyboardAction action, String label) =>
      showShortcutHints ? action.tooltip(label) : label;
}

class _ToolbarButtonGroup extends StatelessWidget {
  const _ToolbarButtonGroup({required this.width, required this.children});

  final double width;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    height: gakujoToolbarExtent(context),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: _toolbarGroupInset),
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Inset the paint while keeping the full-height button targets.
          Positioned.fill(
            top: _toolbarGroupVerticalInset,
            bottom: _toolbarGroupVerticalInset,
            child: DecoratedBox(
              decoration: ShapeDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHigh,
                shape: const StadiumBorder(),
              ),
            ),
          ),
          Material(
            type: MaterialType.transparency,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: children,
            ),
          ),
        ],
      ),
    ),
  );
}

/// Keeps the menu reachable while the remaining items scroll at narrow widths.
class GakujoCustomToolbar extends StatefulWidget {
  const GakujoCustomToolbar({
    super.key,
    required this.items,
    required this.widthOf,
    required this.itemBuilder,
    this.gpa,
    this.visibleItems,
    this.onReorder,
  });
  final Future<bool> Function(List<String>)? onReorder;
  final List<String>? visibleItems;
  final List<String> items;
  final double Function(String) widthOf;
  final Widget Function(String) itemBuilder;
  final double? gpa;
  @override
  State<GakujoCustomToolbar> createState() => _CustomToolbarState();
}

class _CustomToolbarState extends State<GakujoCustomToolbar> {
  bool editing = false;
  bool saving = false;
  late List<String> draft;
  List<String> get items => widget.items;
  double Function(String) get widthOf => widget.widthOf;
  Widget Function(String) get itemBuilder => widget.itemBuilder;
  double? get gpa => widget.gpa;
  void edit() {
    if (widget.onReorder == null) return;
    setState(() {
      draft = [...items];
      editing = true;
    });
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    onLongPress: edit,
    onSecondaryTapDown: gakujoTouchToolbar(context) || widget.onReorder == null
        ? null
        : (details) async {
            final choice = await showMenu<bool>(
              context: context,
              popUpAnimationStyle: MediaQuery.disableAnimationsOf(context)
                  ? AnimationStyle.noAnimation
                  : null,
              position: RelativeRect.fromLTRB(
                details.globalPosition.dx,
                details.globalPosition.dy,
                0,
                0,
              ),
              items: const [
                PopupMenuItem(value: true, child: Text('ツールバーを編集')),
              ],
            );
            if (choice == true && mounted) edit();
          },
    child: editing
        ? SizedBox(
            height: gakujoToolbarExtent(context),
            child: Row(
              children: [
                Expanded(
                  child: ReorderableListView.builder(
                    scrollDirection: Axis.horizontal,
                    buildDefaultDragHandles: false,
                    itemCount: draft.length,
                    onReorderItem: (oldIndex, newIndex) => setState(
                      () => draft.insert(newIndex, draft.removeAt(oldIndex)),
                    ),
                    itemBuilder: (context, index) =>
                        ReorderableDragStartListener(
                          key: ValueKey(index),
                          index: index,
                          child: Tooltip(
                            message: draft[index] == 'spacer'
                                ? '伸縮スペース'
                                : 'ドラッグして移動',
                            child: SizedBox(
                              width: draft[index] == 'spacer'
                                  ? 64
                                  : widthOf(draft[index]).clamp(40, 160),
                              child: Center(
                                child: Icon(gakujoLayoutItemIcon(draft[index])),
                              ),
                            ),
                          ),
                        ),
                  ),
                ),
                IconButton(
                  tooltip: '伸縮スペースを追加',
                  onPressed: saving
                      ? null
                      : () => setState(() => draft.add('spacer')),
                  icon: const Icon(LucideIcons.plus),
                ),
                IconButton(
                  tooltip: '伸縮スペースを削除',
                  onPressed: saving || !draft.contains('spacer')
                      ? null
                      : () => setState(() => draft.remove('spacer')),
                  icon: const Icon(LucideIcons.minus),
                ),
                TextButton(
                  onPressed: saving
                      ? null
                      : () async {
                          setState(() => saving = true);
                          var saved = false;
                          try {
                            saved = await widget.onReorder!(draft);
                          } on Object {
                            /* Keep edits for retry. */
                          }
                          if (!mounted) return;
                          setState(() {
                            saving = false;
                            if (saved) editing = false;
                          });
                          if (!saved && context.mounted) {
                            ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                              const SnackBar(content: Text('保存できませんでした')),
                            );
                          }
                        },
                  child: const Text('完了'),
                ),
              ],
            ),
          )
        : LayoutBuilder(
            builder: (context, constraints) {
              final active = (widget.visibleItems ?? items)
                  .where((id) => id != 'gpa' || shouldShowGakujoGpaTaunt(gpa))
                  .toList();
              final flexibleGpa =
                  active.contains('gpa') &&
                  active.where((id) => id == 'spacer').length <= 1;
              final gpaInset = active.firstOrNull == 'gpa' ? 12.0 : 0.0;
              final total =
                  active.fold<double>(0, (sum, id) => sum + widthOf(id)) +
                  gpaInset;
              final overflow = total > constraints.maxWidth;
              final visible = overflow
                  ? active.where((id) => id != 'menu').toList()
                  : active;
              final menuWidth = overflow ? gakujoToolbarExtent(context) : 0.0;
              final viewport = (constraints.maxWidth - menuWidth).clamp(
                0.0,
                double.infinity,
              );
              final natural =
                  visible.fold<double>(0, (sum, id) => sum + widthOf(id)) +
                  gpaInset;
              return Row(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: SizedBox(
                        width: natural > viewport ? natural : viewport,
                        child: Row(
                          children: [
                            for (final id in visible)
                              if (id == 'gpa' && flexibleGpa)
                                Expanded(
                                  child: Padding(
                                    padding: EdgeInsets.only(left: gpaInset),
                                    child: itemBuilder(id),
                                  ),
                                )
                              else if (id == 'gpa')
                                SizedBox(
                                  width: widthOf(id) + gpaInset,
                                  child: Padding(
                                    padding: EdgeInsets.only(left: gpaInset),
                                    child: itemBuilder(id),
                                  ),
                                )
                              else if (id == 'spacer')
                                if (flexibleGpa)
                                  const SizedBox.shrink()
                                else
                                  const Spacer()
                              else
                                SizedBox(
                                  width: widthOf(id),
                                  child: itemBuilder(id),
                                ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (overflow)
                    SizedBox(
                      width: gakujoToolbarExtent(context),
                      child: itemBuilder('menu'),
                    ),
                ],
              );
            },
          ),
  );
}
