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

/// Stacked notices that fade in and out while the others make room.
class GakujoNoticeColumn<T extends Object> extends StatefulWidget {
  const GakujoNoticeColumn({
    super.key,
    required this.items,
    required this.itemBuilder,
    required this.frameBuilder,
    this.animateSize = true,
  });

  final List<T> items;
  final Widget Function(BuildContext context, T item) itemBuilder;

  /// Wraps the column while it has anything to show.
  final Widget Function(BuildContext context, Widget column) frameBuilder;

  /// Turn off next to a WebView, which must not be resized per frame.
  final bool animateSize;

  @override
  State<GakujoNoticeColumn<T>> createState() => _GakujoNoticeColumnState<T>();
}

class _GakujoNotice<T extends Object> {
  _GakujoNotice(this.item, this.controller)
    : animation = CurvedAnimation(
        parent: controller,
        curve: gakujoMotionCurve,
        reverseCurve: gakujoMotionCurve.flipped,
      );

  final T item;
  final AnimationController controller;
  final CurvedAnimation animation;
  bool leaving = false;

  void dispose() {
    animation.dispose();
    controller.dispose();
  }
}

class _GakujoNoticeColumnState<T extends Object>
    extends State<GakujoNoticeColumn<T>>
    with TickerProviderStateMixin {
  late List<_GakujoNotice<T>> _notices = [
    for (final item in widget.items) _create(item, 1),
  ];

  _GakujoNotice<T> _create(T item, double value) {
    final notice = _GakujoNotice(
      item,
      AnimationController(
        vsync: this,
        duration: gakujoMotionDuration,
        value: value,
      ),
    );
    notice.controller.addStatusListener((status) {
      if (status != AnimationStatus.dismissed || !notice.leaving) return;
      setState(() => _notices.remove(notice));
      notice.dispose();
    });
    return notice;
  }

  @override
  void didUpdateWidget(GakujoNoticeColumn<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    final still = MediaQuery.disableAnimationsOf(context);
    final previous = _notices;
    final next = <_GakujoNotice<T>>[];
    for (final item in widget.items) {
      var notice = previous
          .where((notice) => !notice.leaving && notice.item == item)
          .firstOrNull;
      if (notice == null) {
        notice = _create(item, still ? 1 : 0);
        if (!still) notice.controller.forward();
      }
      next.add(notice);
    }
    for (final (index, notice) in previous.indexed) {
      if (next.contains(notice)) continue;
      if (still || notice.controller.value == 0) {
        notice.dispose();
        continue;
      }
      // Leaves from below the notice it was under.
      next.insert(
        index == 0 ? 0 : next.indexOf(previous[index - 1]) + 1,
        notice,
      );
      if (!notice.leaving) {
        notice.leaving = true;
        notice.controller.reverse();
      }
    }
    _notices = next;
  }

  @override
  void dispose() {
    for (final notice in _notices) {
      notice.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _notices.isEmpty
      ? const SizedBox.shrink()
      : widget.frameBuilder(
          context,
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final notice in _notices)
                AnimatedBuilder(
                  key: ObjectKey(notice),
                  animation: notice.animation,
                  builder: (context, child) => Align(
                    alignment: Alignment.topCenter,
                    heightFactor: widget.animateSize
                        ? notice.animation.value
                        : 1,
                    child: Transform.translate(
                      offset: Offset(0, -12 * (1 - notice.animation.value)),
                      child: child,
                    ),
                  ),
                  child: IgnorePointer(
                    ignoring: notice.leaving,
                    child: ExcludeSemantics(
                      excluding: notice.leaving,
                      child: FadeTransition(
                        opacity: notice.animation,
                        child: widget.itemBuilder(context, notice.item),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
}
