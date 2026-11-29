import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'phone_dialog.dart';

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
    final phone = isGakujoPhone(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final labelStyle = phone
        ? theme.textTheme.bodyMedium
        : theme.textTheme.bodySmall;
    final buttonStyle = TextButton.styleFrom(
      visualDensity: VisualDensity.compact,
      minimumSize: const Size(0, 28),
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
                      style: labelStyle?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                  if (phone) ...[
                    FilledButton.tonal(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(48, 48),
                        visualDensity: VisualDensity.standard,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        backgroundColor: theme.brightness == Brightness.dark
                            ? colors.primaryContainer
                            : Color.alphaBlend(
                                colors.primary.withValues(alpha: .14),
                                colors.surface,
                              ),
                        foregroundColor: theme.brightness == Brightness.dark
                            ? colors.onPrimaryContainer
                            : colors.onSurface,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                      ),
                      onPressed: onOpen,
                      child: const Text('詳細'),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      tooltip: '閉じる',
                      style: IconButton.styleFrom(
                        fixedSize: const Size.square(48),
                        visualDensity: VisualDensity.standard,
                        foregroundColor: colors.onSurface,
                      ),
                      onPressed: onDismiss,
                      icon: const Icon(LucideIcons.x),
                    ),
                  ] else ...[
                    TextButton(
                      style: buttonStyle,
                      onPressed: onOpen,
                      child: const Text('更新内容を見る'),
                    ),
                    TextButton(
                      style: buttonStyle,
                      onPressed: onDismiss,
                      child: const Text('閉じる'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
