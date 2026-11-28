import 'package:flutter/material.dart';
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
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final actions = [
        TextButton(onPressed: onOpen, child: const Text('更新内容を見る')),
        TextButton(onPressed: onDismiss, child: const Text('閉じる')),
      ];
      final wide =
          constraints.maxWidth >= MediaQuery.textScalerOf(context).scale(600);
      return MaterialBanner(
        leading: const Icon(LucideIcons.download, size: 20),
        padding: wide ? const EdgeInsetsDirectional.only(start: 16) : null,
        content: Text('アップデート $latestVersion（現在 $currentVersion）'),
        actions: wide ? [OverflowBar(spacing: 8, children: actions)] : actions,
      );
    },
  );
}
