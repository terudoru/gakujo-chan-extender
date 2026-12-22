import 'package:flutter/material.dart';

const gakujoMotionDuration = Duration(milliseconds: 200);
const gakujoMotionCurve = Curves.easeOutCubic;

/// Zero when the system asks for reduced motion.
Duration gakujoMotionOf(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context)
    ? Duration.zero
    : gakujoMotionDuration;

/// Fades newly inserted content in without animating the layout around it.
///
/// The surroundings can hold a WebView, which must not be resized per frame.
class GakujoFadeIn extends StatefulWidget {
  const GakujoFadeIn({
    super.key,
    required this.child,
    this.offset = 0,
    this.active = true,
  });

  final Widget child;

  /// How many logical pixels below its place the content starts.
  final double offset;

  /// Replays the entrance whenever this turns true.
  final bool active;

  @override
  State<GakujoFadeIn> createState() => _GakujoFadeInState();
}

class _GakujoFadeInState extends State<GakujoFadeIn>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: gakujoMotionDuration,
  );
  late final _animation = CurvedAnimation(
    parent: _controller,
    curve: gakujoMotionCurve,
  );
  bool _started = false;

  void _play() {
    if (MediaQuery.disableAnimationsOf(context) || !widget.active) {
      _controller.value = 1;
    } else {
      _controller.forward(from: 0);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _play();
  }

  @override
  void didUpdateWidget(GakujoFadeIn oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active != oldWidget.active) _play();
  }

  @override
  void dispose() {
    _animation.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: _animation,
    child: widget.offset == 0
        ? widget.child
        : AnimatedBuilder(
            animation: _animation,
            builder: (context, child) => Transform.translate(
              offset: Offset(0, widget.offset * (1 - _animation.value)),
              child: child,
            ),
            child: widget.child,
          ),
  );
}

/// Opens and closes optional content, keeping the last child while it closes.
class GakujoReveal extends StatefulWidget {
  const GakujoReveal({super.key, required this.child});

  /// Null hides the content.
  final Widget? child;

  @override
  State<GakujoReveal> createState() => _GakujoRevealState();
}

class _GakujoRevealState extends State<GakujoReveal>
    with SingleTickerProviderStateMixin {
  Widget? _shown;
  late final AnimationController _controller;
  late final CurvedAnimation _animation;

  // Not lazy: the first access could come after the child has changed.
  @override
  void initState() {
    super.initState();
    _shown = widget.child;
    _controller = AnimationController(
      vsync: this,
      duration: gakujoMotionDuration,
      value: widget.child == null ? 0 : 1,
    )..addStatusListener(_statusChanged);
    _animation = CurvedAnimation(
      parent: _controller,
      curve: gakujoMotionCurve,
      reverseCurve: Curves.easeInCubic,
    );
  }

  void _statusChanged(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && mounted) {
      setState(() => _shown = widget.child);
    }
  }

  @override
  void didUpdateWidget(GakujoReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.child != null) _shown = widget.child;
    final visible = widget.child != null;
    if (visible == (oldWidget.child != null)) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _shown = widget.child;
      _controller.value = visible ? 1 : 0;
    } else if (visible) {
      _controller.forward();
    } else {
      _controller.reverse();
    }
  }

  @override
  void dispose() {
    _animation.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final child = _shown;
    if (child == null) return const SizedBox.shrink();
    final closing = widget.child == null;
    return IgnorePointer(
      ignoring: closing,
      child: ExcludeFocus(
        excluding: closing,
        child: SizeTransition(
          sizeFactor: _animation,
          alignment: AlignmentDirectional.topStart,
          child: FadeTransition(opacity: _animation, child: child),
        ),
      ),
    );
  }
}
