import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

class GakujoSurfaceTheme extends ThemeExtension<GakujoSurfaceTheme> {
  const GakujoSurfaceTheme({
    this.windowBackdrop = false,
    this.frostedChrome = false,
    this.frostedOverlays = false,
  });

  static GakujoSurfaceTheme of(BuildContext context) =>
      Theme.of(context).extension<GakujoSurfaceTheme>() ??
      const GakujoSurfaceTheme();

  final bool windowBackdrop;
  final bool frostedChrome;
  final bool frostedOverlays;

  @override
  GakujoSurfaceTheme copyWith({
    bool? windowBackdrop,
    bool? frostedChrome,
    bool? frostedOverlays,
  }) => GakujoSurfaceTheme(
    windowBackdrop: windowBackdrop ?? this.windowBackdrop,
    frostedChrome: frostedChrome ?? this.frostedChrome,
    frostedOverlays: frostedOverlays ?? this.frostedOverlays,
  );

  @override
  GakujoSurfaceTheme lerp(GakujoSurfaceTheme? other, double t) =>
      t < .5 ? this : other ?? this;
}

/// Filters just the child's bounds. The owning Material supplies tint,
/// contrast, shape and border through its theme.
class GakujoFrostedSurface extends StatelessWidget {
  const GakujoFrostedSurface({
    super.key,
    required this.child,
    this.chrome = false,
    this.color,
  });

  static final _blur = ImageFilter.blur(sigmaX: 18, sigmaY: 18);

  final Widget child;
  final bool chrome;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final surfaces = GakujoSurfaceTheme.of(context);
    final enabled = chrome ? surfaces.frostedChrome : surfaces.frostedOverlays;
    final content = color == null
        ? child
        : Material(color: color, child: child);
    if (!enabled) return content;
    return ClipRect(
      child: BackdropFilter(
        filter: _blur,
        child: content,
      ),
    );
  }
}

const gakujoAppBarBackdrop = GakujoFrostedSurface(
  chrome: true,
  child: SizedBox.expand(),
);

class GakujoSnackBar extends SnackBar {
  const GakujoSnackBar({
    super.key,
    required super.content,
    super.action,
    super.duration,
    super.persist,
    super.animation,
  });

  @override
  SnackBar withAnimation(Animation<double> newAnimation, {Key? fallbackKey}) {
    return GakujoSnackBar(
      key: key ?? fallbackKey,
      content: content,
      action: action,
      duration: duration,
      persist: persist,
      animation: newAnimation,
    );
  }

  @override
  State<SnackBar> createState() => _GakujoSnackBarState();
}

class _GakujoSnackBarState extends State<SnackBar> {
  @override
  Widget build(BuildContext context) {
    return GakujoFrostedSurface(
      child: SnackBar(
        content: widget.content,
        action: widget.action,
        duration: widget.duration,
        persist: widget.persist,
        animation: widget.animation,
      ),
    );
  }
}

class GakujoAlertDialog extends AlertDialog {
  const GakujoAlertDialog({
    super.key,
    super.icon,
    super.title,
    super.content,
    super.actions,
    super.titlePadding,
    super.contentPadding,
    super.actionsPadding,
    super.insetPadding,
    super.constraints,
    super.scrollable,
  });

  @override
  Widget build(BuildContext context) =>
      _frostDialog(context, super.build(context));
}

class GakujoSimpleDialog extends SimpleDialog {
  const GakujoSimpleDialog({super.key, super.title, super.children});

  @override
  Widget build(BuildContext context) =>
      _frostDialog(context, super.build(context));
}

Widget _frostDialog(BuildContext context, Widget content) {
  if (!GakujoSurfaceTheme.of(context).frostedOverlays ||
      content is! Dialog ||
      content.child == null) {
    return content;
  }
  final backgroundColor =
      content.backgroundColor ??
      DialogTheme.of(context).backgroundColor ??
      Theme.of(context).colorScheme.surface;
  return Dialog(
    backgroundColor: Colors.transparent,
    elevation: content.elevation,
    shadowColor: content.shadowColor,
    surfaceTintColor: Colors.transparent,
    insetPadding: content.insetPadding,
    insetAnimationDuration: content.insetAnimationDuration,
    insetAnimationCurve: content.insetAnimationCurve,
    clipBehavior: content.clipBehavior,
    shape: content.shape,
    alignment: content.alignment,
    constraints: content.constraints,
    semanticsRole: content.semanticsRole,
    child: GakujoFrostedSurface(
      color: backgroundColor,
      child: _overlayInteractionTheme(context, content.child!),
    ),
  );
}

class GakujoTooltip extends Tooltip {
  const GakujoTooltip({
    super.key,
    super.message,
    super.child,
    super.waitDuration,
    super.triggerMode,
  });

  @override
  TooltipState createState() => _GakujoTooltipState();
}

class _GakujoTooltipState extends TooltipState {
  @override
  Widget build(BuildContext context) {
    final tooltip = super.build(context);
    if (tooltip is! RawTooltip ||
        !GakujoSurfaceTheme.of(context).frostedOverlays) {
      return tooltip;
    }
    return RawTooltip(
      key: tooltip.key,
      semanticsTooltip: tooltip.semanticsTooltip,
      hoverDelay: tooltip.hoverDelay,
      touchDelay: tooltip.touchDelay,
      dismissDelay: tooltip.dismissDelay,
      enableTapToDismiss: tooltip.enableTapToDismiss,
      triggerMode: tooltip.triggerMode,
      enableFeedback: tooltip.enableFeedback,
      onTriggered: tooltip.onTriggered,
      animationStyle: tooltip.animationStyle,
      positionDelegate: tooltip.positionDelegate,
      ignorePointer: tooltip.ignorePointer,
      tooltipBuilder: (context, animation) => GakujoFrostedSurface(
        child: tooltip.tooltipBuilder(context, animation),
      ),
      child: tooltip.child,
    );
  }
}

class GakujoIconButton extends StatelessWidget {
  const GakujoIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.iconSize,
    this.constraints,
    this.padding,
    this.visualDensity,
    this.style,
    this.isSelected,
    this.selectedIcon,
  });

  final Widget icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final double? iconSize;
  final BoxConstraints? constraints;
  final EdgeInsetsGeometry? padding;
  final VisualDensity? visualDensity;
  final ButtonStyle? style;
  final bool? isSelected;
  final Widget? selectedIcon;

  @override
  Widget build(BuildContext context) {
    final frost = GakujoSurfaceTheme.of(context).frostedOverlays;
    final button = IconButton(
      icon: icon,
      tooltip: frost ? null : tooltip,
      onPressed: onPressed,
      iconSize: iconSize,
      constraints: constraints,
      padding: padding,
      visualDensity: visualDensity,
      style: style,
      isSelected: isSelected,
      selectedIcon: selectedIcon,
    );
    return frost ? GakujoTooltip(message: tooltip, child: button) : button;
  }
}

class GakujoPopupMenuButton<T> extends StatelessWidget {
  const GakujoPopupMenuButton({
    super.key,
    required this.itemBuilder,
    this.onSelected,
    this.tooltip,
    this.icon,
    this.iconSize,
    this.child,
    this.enabled = true,
    this.padding = const EdgeInsets.all(8),
    this.constraints,
    this.requestFocus,
    this.matchAnchorWidth = false,
  });

  final PopupMenuItemBuilder<T> itemBuilder;
  final PopupMenuItemSelected<T>? onSelected;
  final String? tooltip;
  final Widget? icon;
  final double? iconSize;
  final Widget? child;
  final bool enabled;
  final EdgeInsetsGeometry padding;
  final BoxConstraints? constraints;
  final bool? requestFocus;
  final bool matchAnchorWidth;

  @override
  Widget build(BuildContext context) {
    final frost = GakujoSurfaceTheme.of(context).frostedOverlays;
    final button = PopupMenuButton<T>(
      itemBuilder: (context) {
        final entries = itemBuilder(context);
        if (!frost || entries.isEmpty) return entries;
        return [
          _FrostedPopupPanel(
            entries,
            matchAnchorWidth ? context.size?.width : null,
          ),
        ];
      },
      onSelected: onSelected,
      tooltip: frost ? '' : tooltip,
      icon: icon,
      iconSize: iconSize,
      enabled: enabled,
      padding: padding,
      constraints:
          constraints ??
          (frost && matchAnchorWidth
              ? const BoxConstraints(minWidth: 112)
              : null),
      clipBehavior: frost ? Clip.antiAlias : Clip.none,
      color: frost ? Colors.transparent : null,
      surfaceTintColor: frost ? Colors.transparent : null,
      menuPadding: frost ? EdgeInsets.zero : null,
      requestFocus: requestFocus,
      child: child,
    );
    return frost && tooltip != ''
        ? GakujoTooltip(
            message:
                tooltip ?? MaterialLocalizations.of(context).showMenuTooltip,
            child: button,
          )
        : button;
  }
}

// Keep the framework's route, positioning and scrolling. Its sole entry
// paints the panel before the individual items paint sibling content and ink.
class _FrostedPopupPanel<T> extends PopupMenuEntry<T> {
  const _FrostedPopupPanel(this.entries, this.anchorWidth);

  final List<PopupMenuEntry<T>> entries;
  final double? anchorWidth;

  @override
  double get height => entries.fold(0, (sum, entry) => sum + entry.height);

  @override
  bool represents(T? value) => entries.any((entry) => entry.represents(value));

  @override
  State<_FrostedPopupPanel<T>> createState() => _FrostedPopupPanelState<T>();
}

class _FrostedPopupPanelState<T> extends State<_FrostedPopupPanel<T>> {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final menu = PopupMenuTheme.of(context);
    return GakujoFrostedSurface(
      color:
          menu.color ??
          theme.colorScheme.surfaceContainerLow.withValues(alpha: .88),
      child: _overlayInteractionTheme(
        context,
        ConstrainedBox(
          constraints: BoxConstraints(minWidth: widget.anchorWidth ?? 0),
          child: Padding(
            padding:
                menu.menuPadding ?? const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final entry in widget.entries)
                  if (entry.runtimeType == PopupMenuItem<T>)
                    _FrostedMenuItem(entry as PopupMenuItem<T>)
                  else
                    entry,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Widget _overlayInteractionTheme(BuildContext context, Widget child) {
  final theme = Theme.of(context);
  final ink = theme.colorScheme.onSurface.withValues(alpha: .07);
  return Theme(
    data: theme.copyWith(
      hoverColor: ink,
      focusColor: ink,
      highlightColor: ink,
      splashFactory: NoSplash.splashFactory,
      listTileTheme: theme.listTileTheme.copyWith(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
    child: child,
  );
}

class _FrostedMenuItem<T> extends PopupMenuItem<T> {
  _FrostedMenuItem(PopupMenuItem<T> entry)
    : super(
        key: entry.key,
        value: entry.value,
        enabled: entry.enabled,
        child: entry.child,
        height: entry.height,
        padding: entry.padding,
        onTap: entry.onTap,
        textStyle: entry.textStyle,
        labelTextStyle: entry.labelTextStyle,
        mouseCursor: entry.mouseCursor,
      );

  @override
  PopupMenuItemState<T, PopupMenuItem<T>> createState() =>
      _FrostedMenuItemState<T>();
}

class _FrostedMenuItemState<T> extends PopupMenuItemState<T, PopupMenuItem<T>> {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final states = {if (!widget.enabled) WidgetState.disabled};
    final color = theme.colorScheme.onSurface;
    final style =
        widget.labelTextStyle?.resolve(states) ??
        PopupMenuTheme.of(context).labelTextStyle?.resolve(states) ??
        theme.textTheme.labelLarge!.copyWith(
          color: widget.enabled ? color : color.withValues(alpha: .38),
        );
    final child = widget.child ?? const SizedBox.shrink();
    return MergeSemantics(
      child: buildSemantics(
        child: InkWell(
          onTap: widget.enabled ? handleTap : null,
          canRequestFocus: widget.enabled,
          mouseCursor:
              widget.mouseCursor ??
              PopupMenuTheme.of(context).mouseCursor?.resolve(states),
          borderRadius: BorderRadius.circular(10),
          child: ListTileTheme.merge(
            contentPadding: EdgeInsets.zero,
            titleTextStyle: style,
            child: AnimatedDefaultTextStyle(
              style: style,
              duration: kThemeChangeDuration,
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: widget.height),
                child: Padding(
                  padding:
                      widget.padding ??
                      const EdgeInsets.symmetric(horizontal: 12),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: widget.enabled
                        ? child
                        : IconTheme.merge(
                            data: const IconThemeData(opacity: .38),
                            child: child,
                          ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
