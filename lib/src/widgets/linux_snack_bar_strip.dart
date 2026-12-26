import 'dart:async';

import 'package:flutter/material.dart';
import 'package:gakujo_theme/gakujo_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Route-local messages must occupy space outside the GTK view.
class LinuxSnackBarHost extends StatefulWidget {
  const LinuxSnackBarHost({super.key});

  @override
  State<LinuxSnackBarHost> createState() => LinuxSnackBarHostState();
}

class LinuxSnackBarHostState extends State<LinuxSnackBarHost> {
  SnackBar? _message;

  void show(SnackBar message) => setState(() => _message = message);

  @override
  Widget build(BuildContext context) => _message == null
      ? const SizedBox.shrink()
      : LinuxSnackBarStrip(
          snackBar: _message!,
          onDismiss: () => setState(() => _message = null),
        );
}

class LinuxSnackBarStrip extends StatefulWidget {
  const LinuxSnackBarStrip({
    super.key,
    required this.snackBar,
    required this.onDismiss,
  });

  final SnackBar snackBar;
  final VoidCallback onDismiss;

  @override
  State<LinuxSnackBarStrip> createState() => _LinuxSnackBarStripState();
}

class _LinuxSnackBarStripState extends State<LinuxSnackBarStrip> {
  Timer? _timer;
  bool _dismissed = false;

  @override
  void initState() {
    super.initState();
    _startTimer();
  }

  @override
  void didUpdateWidget(covariant LinuxSnackBarStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.snackBar, widget.snackBar)) _startTimer();
  }

  void _startTimer() {
    _timer?.cancel();
    _dismissed = false;
    _timer = Timer(widget.snackBar.duration, _dismiss);
  }

  void _dismiss() {
    if (_dismissed) return;
    _dismissed = true;
    _timer?.cancel();
    widget.onDismiss();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final action = widget.snackBar.action;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final bar = theme.snackBarTheme;
    return GakujoFadeIn(
      key: ObjectKey(widget.snackBar),
      child: Align(
        alignment: Alignment.center,
        heightFactor: 1,
        child: Padding(
          padding: const EdgeInsets.all(gakujoSnackBarMargin),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: gakujoSnackBarMaxWidth),
            child: Material(
              color: bar.backgroundColor ?? colors.surfaceContainerLow,
              shape: bar.shape,
              child: DefaultTextStyle(
                style: theme.textTheme.bodyMedium!.copyWith(
                  color: colors.onSurface,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        child: widget.snackBar.content,
                      ),
                    ),
                    if (action != null)
                      TextButton(
                        onPressed: () {
                          if (_dismissed) return;
                          _dismiss();
                          action.onPressed();
                        },
                        style: TextButton.styleFrom(
                          foregroundColor: action.textColor ?? colors.primary,
                          backgroundColor: action.backgroundColor,
                        ),
                        child: Text(action.label),
                      ),
                    IconButton(
                      tooltip: '閉じる',
                      onPressed: _dismiss,
                      color: colors.onSurface,
                      icon: const Icon(LucideIcons.x),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
