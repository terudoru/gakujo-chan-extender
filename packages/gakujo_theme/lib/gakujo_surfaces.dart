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
    this.backdropKey,
  });

  static final _blur = ImageFilter.blur(sigmaX: 18, sigmaY: 18);

  final Widget child;
  final bool chrome;
  final BackdropKey? backdropKey;

  @override
  Widget build(BuildContext context) {
    final surfaces = GakujoSurfaceTheme.of(context);
    final enabled = chrome ? surfaces.frostedChrome : surfaces.frostedOverlays;
    if (!enabled) return child;
    return ClipRect(
      child: BackdropFilter(
        filter: _blur,
        backdropGroupKey: backdropKey,
        child: child,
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
      child: Material(color: backgroundColor, child: content.child!),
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

  @override
  Widget build(BuildContext context) {
    final frost = GakujoSurfaceTheme.of(context).frostedOverlays;
    final button = PopupMenuButton<T>(
      itemBuilder: (context) {
        final entries = itemBuilder(context);
        if (!frost) return entries;
        // Menu entries occupy non-overlapping bounds, so share one blur pass.
        final backdrop = BackdropKey();
        return [
          for (final entry in entries) _FrostedPopupEntry(entry, backdrop),
        ];
      },
      onSelected: onSelected,
      tooltip: frost ? '' : tooltip,
      icon: icon,
      iconSize: iconSize,
      enabled: enabled,
      padding: padding,
      constraints: constraints,
      clipBehavior: frost ? Clip.antiAlias : Clip.none,
      child: child,
    );
    return frost
        ? GakujoTooltip(
            message:
                tooltip ?? MaterialLocalizations.of(context).showMenuTooltip,
            child: button,
          )
        : button;
  }
}

class _FrostedPopupEntry<T> extends PopupMenuEntry<T> {
  const _FrostedPopupEntry(this.entry, this.backdrop);

  final PopupMenuEntry<T> entry;
  final BackdropKey backdrop;

  @override
  double get height => entry.height;

  @override
  bool represents(T? value) => entry.represents(value);

  @override
  State<_FrostedPopupEntry<T>> createState() => _FrostedPopupEntryState<T>();
}

class _FrostedPopupEntryState<T> extends State<_FrostedPopupEntry<T>> {
  @override
  Widget build(BuildContext context) =>
      GakujoFrostedSurface(backdropKey: widget.backdrop, child: widget.entry);
}
