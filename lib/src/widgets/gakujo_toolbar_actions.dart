import 'package:flutter/material.dart';
import 'package:gakujo_theme/gakujo_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../gakujo_quick_jump_destination.dart';
import '../gakujo_keyboard_shortcuts.dart';
import 'gakujo_gpa_taunt.dart';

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
    'notificationHistory' => LucideIcons.history,
    'copyCoursePlanner' || 'copyUrl' => LucideIcons.copy,
    'registrationAssist' => LucideIcons.calendarPlus,
    'addFavorite' => LucideIcons.bookmarkPlus,
    'openExternal' => LucideIcons.externalLink,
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
      width: width,
      children: [
        GakujoIconButton(
          tooltip: GakujoKeyboardAction.back.tooltip('前のページ'),
          onPressed: canGoBack ? onBack : null,
          icon: const Icon(LucideIcons.arrowLeftDir),
          iconSize: iconSize,
          visualDensity: VisualDensity.compact,
          constraints: const BoxConstraints.tightFor(
            width: _toolbarButtonExtent,
            height: _toolbarButtonExtent,
          ),
        ),
        GakujoIconButton(
          tooltip: GakujoKeyboardAction.forward.tooltip('次のページ'),
          onPressed: canGoForward ? onForward : null,
          icon: const Icon(LucideIcons.arrowRightDir),
          iconSize: iconSize,
          visualDensity: VisualDensity.compact,
          constraints: const BoxConstraints.tightFor(
            width: _toolbarButtonExtent,
            height: _toolbarButtonExtent,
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
      iconSize: _toolbarIconSize,
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints.tightFor(
        width: _toolbarButtonExtent,
        height: _toolbarButtonExtent,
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
      GakujoNavigationActions.width + _resetWidth(context);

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
          iconSize: iconSize,
          visualDensity: VisualDensity.compact,
          constraints: const BoxConstraints.tightFor(
            width: _toolbarButtonExtent,
            height: _toolbarButtonExtent,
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
                visualDensity: VisualDensity.compact,
                fixedSize: Size(resetWidth, _toolbarButtonExtent),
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
          iconSize: iconSize,
          visualDensity: VisualDensity.compact,
          constraints: const BoxConstraints.tightFor(
            width: _toolbarButtonExtent,
            height: _toolbarButtonExtent,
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
    height: _toolbarButtonExtent,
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
class GakujoCustomToolbar extends StatelessWidget {
  const GakujoCustomToolbar({
    super.key,
    required this.items,
    required this.widthOf,
    required this.itemBuilder,
    this.gpa,
  });
  final List<String> items;
  final double Function(String) widthOf;
  final Widget Function(String) itemBuilder;
  final double? gpa;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final active = items
          .where((id) => id != 'gpa' || shouldShowGakujoGpaTaunt(gpa))
          .toList();
      final hasGpa = active.contains('gpa');
      final gpaInset = active.firstOrNull == 'gpa' ? 12.0 : 0.0;
      final total =
          active.fold<double>(0, (sum, id) => sum + widthOf(id)) + gpaInset;
      final overflow = total > constraints.maxWidth;
      final visible = overflow
          ? active.where((id) => id != 'menu').toList()
          : active;
      final menuWidth = overflow ? 40.0 : 0.0;
      final viewport = (constraints.maxWidth - menuWidth).clamp(
        0.0,
        double.infinity,
      );
      final natural =
          visible.fold<double>(0, (sum, id) => sum + widthOf(id)) + gpaInset;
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
                      if (id == 'gpa')
                        Expanded(
                          child: Padding(
                            padding: EdgeInsets.only(left: gpaInset),
                            child: itemBuilder(id),
                          ),
                        )
                      else if (id == 'spacer')
                        // GPA consumes the spare width just like the old title.
                        // Without GPA, the spacer still separates left/right items.
                        if (hasGpa) const SizedBox.shrink() else const Spacer()
                      else
                        SizedBox(width: widthOf(id), child: itemBuilder(id)),
                  ],
                ),
              ),
            ),
          ),
          if (overflow) SizedBox(width: 40, child: itemBuilder('menu')),
        ],
      );
    },
  );
}
