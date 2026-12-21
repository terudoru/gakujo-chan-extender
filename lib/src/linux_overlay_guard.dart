import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

final _selectionToolbars = <Object>{};
final _selectionToolbarObscured = ValueNotifier<bool>(false);

/// Tracks selection toolbars, which use overlay entries rather than routes.
class LinuxTextSelectionToolbar extends StatefulWidget {
  const LinuxTextSelectionToolbar({super.key, required this.child});

  static bool get isShown => _selectionToolbars.isNotEmpty;

  final Widget child;

  @override
  State<LinuxTextSelectionToolbar> createState() =>
      _LinuxTextSelectionToolbarState();
}

class _LinuxTextSelectionToolbarState extends State<LinuxTextSelectionToolbar> {
  void _updateAfterFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _selectionToolbarObscured.value = _selectionToolbars.isNotEmpty;
    });
  }

  @override
  void initState() {
    super.initState();
    _selectionToolbars.add(this);
    _updateAfterFrame();
  }

  @override
  void dispose() {
    _selectionToolbars.remove(this);
    _updateAfterFrame();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Tracks routes above the main page until their exit animations finish.
class LinuxOverlayObserver extends NavigatorObserver {
  final ValueNotifier<bool> obscured = ValueNotifier<bool>(false);
  final Set<Route<dynamic>> _routes = {};
  bool _disposed = false;

  void _add(Route<dynamic> route) {
    _routes.add(route);
    _update();
  }

  void _remove(Route<dynamic> route) {
    _routes.remove(route);
    _update();
  }

  void _update() {
    if (!_disposed) obscured.value = _routes.isNotEmpty;
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute != null) _add(route);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is TransitionRoute<dynamic>) {
      unawaited(route.completed.then((_) => _remove(route)));
    } else {
      _remove(route);
    }
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _remove(route);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (oldRoute != null && _routes.remove(oldRoute) && newRoute != null) {
      _routes.add(newRoute);
    }
    _update();
  }

  void dispose() {
    _disposed = true;
    obscured.dispose();
  }
}

/// Replaces GTK's native view with visible page pixels while an overlay is up.
class LinuxOverlayGuard extends StatefulWidget {
  const LinuxOverlayGuard({
    super.key,
    required this.obscured,
    required this.child,
    this.forceObscured = false,
    this.navigation,
    this.takeSnapshot,
    this.hasNativeFocus,
    this.releaseNativeFocus,
    this.restoreNativeFocus,
    this.onObscuredChanged,
  });

  final ValueListenable<bool>? obscured;
  final bool forceObscured;
  final ValueListenable<int>? navigation;
  final Future<Uint8List?> Function()? takeSnapshot;
  final Future<bool> Function()? hasNativeFocus;
  final Future<void> Function()? releaseNativeFocus;
  final Future<void> Function()? restoreNativeFocus;
  final ValueChanged<bool>? onObscuredChanged;
  final Widget child;

  @override
  State<LinuxOverlayGuard> createState() => LinuxOverlayGuardState();
}

class LinuxOverlayGuardState extends State<LinuxOverlayGuard> {
  MemoryImage? _snapshot;
  bool _nativeHidden = false;
  bool _capturing = false;
  bool _wasObscured = false;
  bool? _reportedObscured;
  Timer? _hideTimer;
  Completer<void>? _visibleReady;
  Future<bool> _hadNativeFocus = Future<bool>.value(false);
  int _request = 0;
  Future<void> _snapshotReady = Future<void>.value();

  Future<void> get snapshotReady => _snapshotReady;
  Future<void> get overlayReady =>
      _visibleReady?.future ?? Future<void>.value();

  bool get _obscured =>
      widget.forceObscured ||
      (widget.obscured?.value ?? false) ||
      _selectionToolbarObscured.value;

  @override
  void initState() {
    super.initState();
    GestureBinding.instance.pointerRouter.addGlobalRoute(_handlePointer);
    widget.obscured?.addListener(_update);
    _selectionToolbarObscured.addListener(_update);
    widget.navigation?.addListener(_navigationChanged);
    _update();
  }

  @override
  void didUpdateWidget(LinuxOverlayGuard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.onObscuredChanged != widget.onObscuredChanged) {
      _reportedObscured = null;
    }
    if (oldWidget.obscured != widget.obscured) {
      oldWidget.obscured?.removeListener(_update);
      widget.obscured?.addListener(_update);
    }
    if (oldWidget.navigation != widget.navigation) {
      oldWidget.navigation?.removeListener(_navigationChanged);
      widget.navigation?.addListener(_navigationChanged);
      _navigationChanged();
    }
    _update();
  }

  void _discardSnapshot() {
    final provider = _snapshot;
    _snapshot = null;
    if (provider != null) unawaited(provider.evict());
  }

  void _navigationChanged() {
    ++_request;
    _capturing = false;
    _finishWaiting();
    _hadNativeFocus = Future<bool>.value(false);
    _discardSnapshot();
    setState(() => _nativeHidden = _obscured);
  }

  bool _isCurrent(int request) =>
      mounted && _capturing && request == _request && _obscured;

  Future<MemoryImage?> _loadSnapshot(
    int request,
    Future<Uint8List?> Function() takeSnapshot,
  ) async {
    final bytes = await takeSnapshot();
    if (!mounted || bytes == null || bytes.isEmpty || !_isCurrent(request)) {
      return null;
    }
    final provider = MemoryImage(
      bytes,
      scale: MediaQuery.devicePixelRatioOf(context),
    );
    var failed = false;
    await precacheImage(
      provider,
      context,
      onError: (error, stackTrace) {
        failed = true;
      },
    );
    if (failed || !_isCurrent(request)) {
      unawaited(provider.evict());
      return null;
    }
    return provider;
  }

  Future<void> _capture(
    int request,
    Future<Uint8List?> Function() takeSnapshot,
  ) async {
    MemoryImage? provider;
    try {
      provider = await _loadSnapshot(request, takeSnapshot);
    } on Object {
      // A hidden, disposed or busy renderer can legitimately have no snapshot.
    }
    if (!_isCurrent(request)) return;
    _finishWaiting();
    setState(() {
      _snapshot = provider;
      _capturing = false;
      _nativeHidden = true;
    });
  }

  void _finishWaiting() {
    _hideTimer?.cancel();
    _hideTimer = null;
    final ready = _visibleReady;
    if (ready != null && !ready.isCompleted) ready.complete();
  }

  bool get _flutterFieldFocused {
    final focusContext = FocusManager.instance.primaryFocus?.context;
    return focusContext?.widget is EditableText ||
        focusContext?.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  void _handlePointer(PointerEvent event) {
    if (event is! PointerDownEvent || _obscured || !mounted) return;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return;
    if (!box.size.contains(box.globalToLocal(event.position))) {
      unawaited(_releaseFocus());
    }
  }

  Future<void> _releaseFocus() async {
    try {
      await widget.releaseNativeFocus?.call();
    } on Object {
      // The page may already be closing.
    }
  }

  Future<void> _restoreFocus(int request) async {
    try {
      if (!await _hadNativeFocus) return;
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted ||
          _obscured ||
          request != _request ||
          _flutterFieldFocused) {
        return;
      }
      await widget.restoreNativeFocus?.call();
    } on Object {
      // Closing a window or replacing its renderer can invalidate the view.
    }
  }

  void _update() {
    if (_reportedObscured != _obscured) {
      _reportedObscured = _obscured;
      widget.onObscuredChanged?.call(_obscured);
    }
    if (!_obscured) {
      final restore = _wasObscured;
      _wasObscured = false;
      final request = ++_request;
      _capturing = false;
      _finishWaiting();
      _discardSnapshot();
      setState(() => _nativeHidden = false);
      if (restore) unawaited(_restoreFocus(request));
      return;
    }
    if (!_wasObscured) {
      _wasObscured = true;
      _hadNativeFocus = Future<bool>.sync(
        () => widget.hasNativeFocus?.call() ?? false,
      ).catchError((Object _) => false);
      // The same method channel processes these in order. Hand the keyboard
      // to Flutter before snapshot capture can delay hiding the native view.
      unawaited(_releaseFocus());
    }
    if (_nativeHidden || _capturing) return;
    final takeSnapshot = widget.takeSnapshot;
    if (takeSnapshot == null) {
      setState(() => _nativeHidden = true);
      return;
    }
    _capturing = true;
    _visibleReady = Completer<void>();
    final request = ++_request;
    _hideTimer = Timer(const Duration(milliseconds: 300), () {
      if (!_isCurrent(request)) return;
      setState(() => _nativeHidden = true);
      _finishWaiting();
    });
    unawaited(_snapshotReady = _capture(request, takeSnapshot));
  }

  @override
  void dispose() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_handlePointer);
    widget.obscured?.removeListener(_update);
    _selectionToolbarObscured.removeListener(_update);
    widget.navigation?.removeListener(_navigationChanged);
    ++_request;
    _capturing = false;
    _finishWaiting();
    _discardSnapshot();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_nativeHidden) return widget.child;
    final provider = _snapshot;
    if (provider == null) return const SizedBox.expand();
    // Keep text at the captured scale if the window is resized behind a modal.
    return ColoredBox(
      color: Theme.of(context).colorScheme.surface,
      child: SizedBox.expand(
        child: Image.memory(
          provider.bytes,
          scale: provider.scale,
          fit: BoxFit.none,
          alignment: Alignment.topLeft,
          gaplessPlayback: true,
          filterQuality: FilterQuality.none,
          excludeFromSemantics: true,
        ),
      ),
    );
  }
}
