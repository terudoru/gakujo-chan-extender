//
// Just a rough implementation of the document index
//
import 'package:flutter/material.dart';
import 'package:gakujo_theme/dialog_empty_state.dart';
import 'package:gakujo_theme/gakujo_loading_indicator.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:pdfrx/pdfrx.dart';

class OutlineView extends StatelessWidget {
  const OutlineView({
    required this.outline,
    required this.controller,
    this.error = false,
    super.key,
  });

  final List<PdfOutlineNode>? outline;
  final PdfViewerController controller;
  final bool error;

  @override
  Widget build(BuildContext context) {
    if (error) {
      return const DialogEmptyState(
        icon: LucideIcons.circleAlert,
        message: '目次を表示できません',
      );
    }
    final entries = outline;
    if (entries == null) {
      return const GakujoLoadingIndicator(label: '目次を読み込み中');
    }
    if (entries.isEmpty) {
      return const DialogEmptyState(
        icon: LucideIcons.listTree,
        message: '目次なし',
      );
    }
    final list = _getOutlineList(entries, 0).toList();
    final colors = Theme.of(context).colorScheme;
    return ListView.separated(
      itemCount: list.length,
      separatorBuilder: (_, _) =>
          Divider(height: 1, color: colors.outlineVariant),
      itemBuilder: (context, index) {
        final item = list[index];
        return ListTile(
          dense: true,
          contentPadding: EdgeInsets.only(
            left: 12 + (item.level * 12.0).clamp(0.0, 84.0),
            right: 12,
          ),
          leading: const Icon(LucideIcons.fileText, size: 18),
          title: Text(
            item.node.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          onTap: () => controller.goToDest(item.node.dest),
        );
      },
    );
  }

  /// Recursively create outline indent structure
  Iterable<({PdfOutlineNode node, int level})> _getOutlineList(
    List<PdfOutlineNode> outline,
    int level,
  ) sync* {
    for (var node in outline) {
      yield (node: node, level: level);
      yield* _getOutlineList(node.children, level + 1);
    }
  }
}
