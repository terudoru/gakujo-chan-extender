import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class AppUpdateBanner extends StatelessWidget {
  const AppUpdateBanner({
    super.key,
    required this.latestVersion,
    required this.currentVersion,
    required this.onOpen,
    required this.onDismiss,
  });

  final String latestVersion;
  final String currentVersion;
  final VoidCallback onOpen;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < 600;
    final phone =
        narrow &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final buttonStyle = TextButton.styleFrom(
      visualDensity: phone ? VisualDensity.standard : VisualDensity.compact,
      minimumSize: phone ? const Size(48, 48) : const Size(0, 28),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
    return Material(
      color: theme.brightness == Brightness.dark
          ? colors.surfaceContainerLow
          : colors.surfaceContainerHighest,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: colors.outlineVariant, width: 0),
          ),
        ),
        child: SafeArea(
          top: false,
          bottom: false,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 32),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
              child: Row(
                children: [
                  Icon(
                    LucideIcons.download,
                    size: 16,
                    color: colors.onSurfaceVariant,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      narrow
                          ? 'アップデート $latestVersion'
                          : 'アップデート $latestVersion（現在 $currentVersion）',
                      maxLines:
                          !phone &&
                              narrow &&
                              MediaQuery.textScalerOf(context).scale(14) > 14
                          ? 2
                          : 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                  TextButton(
                    style: buttonStyle,
                    onPressed: onOpen,
                    child: Text(phone ? '詳細' : '更新内容を見る'),
                  ),
                  if (phone) const SizedBox(width: 8),
                  TextButton(
                    style: buttonStyle,
                    onPressed: onDismiss,
                    child: const Text('閉じる'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
