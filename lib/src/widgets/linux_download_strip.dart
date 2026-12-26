import 'package:flutter/material.dart';
import 'package:gakujo_theme/gakujo_theme.dart';
import 'package:webview_flutter_linux/webview_flutter_linux.dart';

import 'linux_native_toolbar_tooltips.dart';

/// Keeps the messages below WebKit and the full file names above it.
class LinuxDownloadArea extends StatelessWidget {
  const LinuxDownloadArea({
    super.key,
    required this.maxHeight,
    required this.children,
  });

  final double maxHeight;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: BoxConstraints(maxHeight: maxHeight),
    child: LinuxNativeToolbarTooltips(
      child: SingleChildScrollView(
        primary: false,
        child: Column(mainAxisSize: MainAxisSize.min, children: children),
      ),
    ),
  );
}

class LinuxDownloadStrip extends StatefulWidget {
  const LinuxDownloadStrip({
    super.key,
    required this.progress,
    required this.onCancel,
  });

  final LinuxDownloadProgress progress;
  final Future<void> Function() onCancel;

  @override
  State<LinuxDownloadStrip> createState() => _LinuxDownloadStripState();
}

class _LinuxDownloadStripState extends State<LinuxDownloadStrip> {
  bool _cancelling = false;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final progress = widget.progress;
    final fraction = progress.fraction;
    final textStyle = Theme.of(context).textTheme.bodyMedium!
        .copyWith(color: colors.onInverseSurface);
    final amount = fraction == null
        ? _formatBytes(progress.bytesReceived)
        : '${(fraction * 100).floor()}%';
    return GakujoFadeIn(
      child: Material(
        color: colors.inverseSurface,
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    child: Tooltip(
                      message: progress.fileName,
                      excludeFromSemantics: true,
                      child: Text(
                        progress.fileName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textStyle,
                      ),
                    ),
                  ),
                ),
                Text(amount, style: textStyle),
                TextButton(
                  onPressed: _cancelling ? null : _cancel,
                  style: TextButton.styleFrom(
                    foregroundColor: colors.inversePrimary,
                  ),
                  child: const Text('キャンセル'),
                ),
              ],
            ),
            LinearProgressIndicator(value: fraction, minHeight: 2),
          ],
        ),
      ),
    );
  }

  String _formatBytes(int bytes) {
    const megabyte = 1024 * 1024;
    return bytes < megabyte
        ? '${(bytes / 1024).toStringAsFixed(1)} KB'
        : '${(bytes / megabyte).toStringAsFixed(1)} MB';
  }

  Future<void> _cancel() async {
    setState(() => _cancelling = true);
    try {
      await widget.onCancel();
    } finally {
      if (mounted) setState(() => _cancelling = false);
    }
  }
}
