import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'gakujo_motion.dart';

class GakujoSurfaceTheme extends ThemeExtension<GakujoSurfaceTheme> {
  const GakujoSurfaceTheme({
    this.kawaii = false,
    this.windowBackdrop = false,
    this.frostedChrome = false,
    this.frostedOverlays = false,
  });

  static GakujoSurfaceTheme of(BuildContext context) =>
      Theme.of(context).extension<GakujoSurfaceTheme>() ??
      const GakujoSurfaceTheme();

  final bool kawaii;
  final bool windowBackdrop;
  final bool frostedChrome;
  final bool frostedOverlays;

  @override
  GakujoSurfaceTheme copyWith({
    bool? kawaii,
    bool? windowBackdrop,
    bool? frostedChrome,
    bool? frostedOverlays,
  }) => GakujoSurfaceTheme(
    kawaii: kawaii ?? this.kawaii,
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
      child: BackdropFilter(filter: _blur, child: content),
    );
  }
}

const gakujoAppBarBackdrop = GakujoFrostedSurface(
  chrome: true,
  child: SizedBox.expand(),
);

const gakujoControlRadius = 10.0;
const gakujoSnackBarMargin = 16.0;
const gakujoSnackBarMaxWidth = 560.0;

/// Draws an outline around a control without adding another tab stop.
class GakujoFocusOutline extends StatefulWidget {
  const GakujoFocusOutline({
    super.key,
    this.radius = gakujoControlRadius,
    required this.child,
  });

  final double radius;
  final Widget child;

  @override
  State<GakujoFocusOutline> createState() => _GakujoFocusOutlineState();
}

class _GakujoFocusOutlineState extends State<GakujoFocusOutline> {
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addHighlightModeListener(_highlightChanged);
  }

  void _highlightChanged(FocusHighlightMode _) {
    if (_focused) setState(() {});
  }

  @override
  void dispose() {
    FocusManager.instance.removeHighlightModeListener(_highlightChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final highlight =
        _focused &&
        FocusManager.instance.highlightMode == FocusHighlightMode.traditional;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      includeSemantics: false,
      onFocusChange: (value) => setState(() => _focused = value),
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(widget.radius),
          border: highlight
              ? Border.all(
                  color: Theme.of(context).colorScheme.primary,
                  width: 2,
                )
              : null,
        ),
        child: widget.child,
      ),
    );
  }
}

ButtonStyle gakujoDestructiveStyle(
  BuildContext context, {
  bool filled = false,
}) {
  final error = Theme.of(context).colorScheme.error;
  Color? enabledColor(Set<WidgetState> states) =>
      states.contains(WidgetState.disabled) ? null : error;
  return ButtonStyle(
    foregroundColor: WidgetStateProperty.resolveWith(enabledColor),
    iconColor: WidgetStateProperty.resolveWith(enabledColor),
    backgroundColor: filled
        ? WidgetStateProperty.resolveWith(
            (states) => enabledColor(states)?.withValues(alpha: .12),
          )
        : null,
  );
}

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
    final behavior =
        SnackBarTheme.of(context).behavior ?? SnackBarBehavior.fixed;
    return Align(
      alignment: Alignment.bottomCenter,
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: gakujoSnackBarMaxWidth + 2 * gakujoSnackBarMargin,
        ),
        child: Padding(
          padding: const EdgeInsets.all(gakujoSnackBarMargin),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(gakujoControlRadius),
            child: GakujoFrostedSurface(
              child: SnackBar(
                behavior: behavior,
                margin: behavior == SnackBarBehavior.floating
                    ? EdgeInsets.zero
                    : null,
                elevation: 0,
                content: widget.content,
                action: widget.action,
                duration: widget.duration,
                persist: widget.persist,
                animation: widget.animation,
              ),
            ),
          ),
        ),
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
    return frost
        ? MergeSemantics(
            child: GakujoTooltip(message: tooltip, child: button),
          )
        : button;
  }
}

class GakujoPopupMenuButton<T> extends StatefulWidget {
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
    this.rowHeight = 40,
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
  final double rowHeight;

  @override
  State<GakujoPopupMenuButton<T>> createState() =>
      _GakujoPopupMenuButtonState<T>();
}

class _GakujoPopupMenuButtonState<T> extends State<GakujoPopupMenuButton<T>> {
  static const _minWidth = 200.0;
  // The SDK popup route keeps an 8 dp margin around the viewport.
  static const _screenMargin = 8.0;
  static const _gap = 4.0;
  bool _expanded = false;
  bool _pointerActivation = false;

  Future<void> _open() async {
    if (_expanded) return;
    final items = widget.itemBuilder(context);
    if (items.isEmpty) return;
    final anchor = context.findRenderObject()! as RenderBox;
    final overlay =
        Navigator.of(context).overlay!.context.findRenderObject()! as RenderBox;
    final rect =
        anchor.localToGlobal(Offset.zero, ancestor: overlay) & anchor.size;
    final media = MediaQuery.of(context);
    final availableWidth =
        overlay.size.width - media.padding.horizontal - 2 * _screenMargin;
    final availableBelow =
        overlay.size.height -
        math.max(media.padding.bottom, media.viewInsets.bottom) -
        _screenMargin -
        rect.bottom -
        _gap;
    final availableAbove = rect.top - media.padding.top - _screenMargin - _gap;
    final entryHeights = [
      for (final item in items)
        item.runtimeType == (PopupMenuItem<T>) ? widget.rowHeight : item.height,
    ];
    final totalHeight = entryHeights.fold(8.0, (total, row) => total + row);
    final preferredHeight = math.min(
      widget.constraints?.maxHeight ?? double.infinity,
      totalHeight,
    );
    final openAbove =
        availableBelow < preferredHeight && availableAbove > availableBelow;
    final maxHeight = math.min(
      preferredHeight,
      openAbove ? availableAbove : availableBelow,
    );
    if (maxHeight <= 0 || availableWidth <= 0) return;
    final maxWidth = math.min(
      availableWidth,
      widget.constraints?.maxWidth ?? availableWidth,
    );
    final width = math.min(
      maxWidth,
      math.max(
        anchor.size.width,
        math.max(_minWidth, widget.constraints?.minWidth ?? 0),
      ),
    );
    var contentHeight = 8.0;
    var wholeRowHeight = 0.0;
    for (var index = 0; index < items.length; index++) {
      contentHeight += entryHeights[index];
      if (contentHeight <= maxHeight && items[index] is! PopupMenuDivider) {
        wholeRowHeight = contentHeight;
      }
    }
    final height = contentHeight <= maxHeight
        ? contentHeight
        : wholeRowHeight > 0
        ? wholeRowHeight
        : maxHeight;
    final origin = openAbove ? rect.top - _gap - height : rect.bottom + _gap;
    final frost = GakujoSurfaceTheme.of(context).frostedOverlays;
    setState(() => _expanded = true);
    // Keep a native popup route for focus, dismissal and the Linux WebView guard.
    final selected = await showMenu<T>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromLTRB(rect.left, origin, rect.right, origin),
        Offset.zero & overlay.size,
      ),
      constraints: BoxConstraints(
        minWidth: width,
        maxWidth: width,
        maxHeight: height,
      ),
      requestFocus: widget.requestFocus,
      // The panel draws the surface, so it can move together with its rows.
      shape: const RoundedRectangleBorder(),
      color: Colors.transparent,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      menuPadding: EdgeInsets.zero,
      popUpAnimationStyle: MediaQuery.disableAnimationsOf(context)
          ? AnimationStyle.noAnimation
          : const AnimationStyle(
              duration: gakujoMotionDuration,
              // Skips the SDK motion, which grows an empty box first.
              curve: Threshold(0),
              reverseCurve: Threshold(0),
            ),
      items: [
        _PopupPanel<T>(
          items,
          frosted: frost,
          // Grows out of the corner next to the button.
          origin: Alignment(
            rect.left > overlay.size.width - rect.right ? 1 : -1,
            openAbove ? 1 : -1,
          ),
          viewportHeight: height,
          rowHeight: widget.rowHeight,
          pointerOpened: _pointerActivation,
          autofocus:
              !_pointerActivation &&
              (widget.requestFocus ??
                  Navigator.of(context).widget.requestFocus) &&
              FocusManager.instance.highlightMode ==
                  FocusHighlightMode.traditional,
        ),
      ],
    );
    if (!mounted) return;
    setState(() => _expanded = false);
    if (selected != null) widget.onSelected?.call(selected);
  }

  @override
  Widget build(BuildContext context) {
    final theme = PopupMenuTheme.of(context);
    final onPressed = widget.enabled ? _open : null;
    final button = widget.child != null
        ? InkWell(
            onTap: onPressed,
            canRequestFocus: widget.enabled,
            borderRadius: BorderRadius.circular(10),
            child: widget.child,
          )
        : IconButton(
            icon: widget.icon ?? Icon(Icons.adaptive.more),
            iconSize: widget.iconSize ?? theme.iconSize,
            padding: widget.padding,
            color: theme.iconColor,
            onPressed: onPressed,
          );
    final tooltip =
        widget.tooltip ?? MaterialLocalizations.of(context).showMenuTooltip;
    return MergeSemantics(
      child: Semantics(
        expanded: _expanded,
        button: true,
        child: Listener(
          onPointerUp: (_) {
            // Flutter's traditional highlight mode can persist after a mouse click.
            // Mark the activation only while this pointer-up event is dispatched.
            _pointerActivation = true;
            scheduleMicrotask(() => _pointerActivation = false);
          },
          child: tooltip.isEmpty
              ? GakujoFocusOutline(child: button)
              : GakujoTooltip(
                  message: tooltip,
                  child: widget.child == null
                      ? button
                      : GakujoFocusOutline(child: button),
                ),
        ),
      ),
    );
  }
}

/// One backdrop across the menu, with SDK popup entries handling selection.
class _PopupPanel<T> extends PopupMenuEntry<T> {
  const _PopupPanel(
    this.entries, {
    required this.frosted,
    required this.origin,
    required this.viewportHeight,
    required this.rowHeight,
    required this.pointerOpened,
    required this.autofocus,
  });

  final List<PopupMenuEntry<T>> entries;
  final bool frosted;
  final Alignment origin;
  final double viewportHeight;
  final double rowHeight;
  final bool pointerOpened;
  final bool autofocus;

  @override
  double get height => viewportHeight;

  @override
  bool represents(T? value) => entries.any((entry) => entry.represents(value));

  @override
  State<_PopupPanel<T>> createState() => _PopupPanelState<T>();
}

class _PopupPanelState<T> extends State<_PopupPanel<T>>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: gakujoMotionDuration,
  );
  late final _motion = CurvedAnimation(
    parent: _controller,
    curve: gakujoMotionCurve,
    reverseCurve: gakujoMotionCurve.flipped,
  );
  late final _scale = Tween(begin: .92, end: 1.0).animate(_motion);
  Animation<double>? _route;
  final _scrollController = ScrollController();
  final _rowsFocus = FocusNode(canRequestFocus: false, skipTraversal: true);
  late bool _showFocusHighlight = !widget.pointerOpened;

  @override
  void initState() {
    super.initState();
    if (widget.pointerOpened) {
      FocusManager.instance.addEarlyKeyEventHandler(_handleKeyEvent);
    }
    if (widget.autofocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _rowsFocus.traversalDescendants.firstOrNull?.requestFocus();
        }
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_route != null) return;
    _route = ModalRoute.of(context)!.animation!
      ..addStatusListener(_followRoute);
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else {
      _controller.forward();
    }
  }

  void _followRoute(AnimationStatus status) {
    if (status == AnimationStatus.reverse) _controller.reverse();
  }

  KeyEventResult _handleKeyEvent(KeyEvent event) {
    if (!_showFocusHighlight &&
        event is KeyDownEvent &&
        FocusManager.instance.highlightMode == FocusHighlightMode.traditional &&
        ModalRoute.of(context)?.isCurrent == true) {
      setState(() => _showFocusHighlight = true);
    }
    return KeyEventResult.ignored;
  }

  @override
  void dispose() {
    if (widget.pointerOpened) {
      FocusManager.instance.removeEarlyKeyEventHandler(_handleKeyEvent);
    }
    _route?.removeStatusListener(_followRoute);
    _motion.dispose();
    _controller.dispose();
    _rowsFocus.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final menu = PopupMenuTheme.of(context);
    final rows = Focus(
      focusNode: _rowsFocus,
      child: _overlayInteractionTheme(
        context,
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final entry in widget.entries)
                if (entry.runtimeType == PopupMenuItem<T>)
                  _FrostedMenuItem(entry as PopupMenuItem<T>, widget.rowHeight)
                else
                  entry,
            ],
          ),
        ),
        showFocusHighlight: _showFocusHighlight,
      ),
    );
    final viewport = ConstrainedBox(
      constraints: BoxConstraints(maxHeight: widget.viewportHeight),
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
        child: Scrollbar(
          controller: _scrollController,
          thumbVisibility: true,
          child: SingleChildScrollView(
            controller: _scrollController,
            child: rows,
          ),
        ),
      ),
    );
    final panel = Material(
      type: MaterialType.card,
      clipBehavior: Clip.antiAlias,
      shape:
          menu.shape ??
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      color: widget.frosted
          ? Colors.transparent
          : menu.color ?? theme.colorScheme.surfaceContainer,
      // The backdrop would sample a shadow of the transparent surface.
      elevation: widget.frosted ? 0 : menu.elevation ?? 3,
      shadowColor: menu.shadowColor ?? theme.colorScheme.shadow,
      surfaceTintColor: Colors.transparent,
      child: widget.frosted
          ? GakujoFrostedSurface(
              color:
                  menu.color ??
                  theme.colorScheme.surfaceContainerLow.withValues(alpha: .88),
              child: viewport,
            )
          : viewport,
    );
    return FadeTransition(
      opacity: _motion,
      child: ScaleTransition(
        scale: _scale,
        alignment: widget.origin,
        child: panel,
      ),
    );
  }
}

Widget _overlayInteractionTheme(
  BuildContext context,
  Widget child, {
  bool showFocusHighlight = true,
}) {
  final theme = Theme.of(context);
  final ink = theme.colorScheme.onSurface.withValues(alpha: .07);
  return Theme(
    data: theme.copyWith(
      hoverColor: ink,
      focusColor: showFocusHighlight ? ink : Colors.transparent,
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
  _FrostedMenuItem(PopupMenuItem<T> entry, double rowHeight)
    : super(
        key: entry.key,
        value: entry.value,
        enabled: entry.enabled,
        child: entry.child,
        height: rowHeight,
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
          color: widget.enabled ? color : theme.disabledColor,
        );
    final child = widget.child ?? const SizedBox.shrink();
    return MergeSemantics(
      child: buildSemantics(
        child: GakujoFocusOutline(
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
      ),
    );
  }
}
