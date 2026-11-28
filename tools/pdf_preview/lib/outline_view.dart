//
// Just a rough implementation of the document index
//
import 'package:flutter/material.dart';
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
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Text('目次が大きすぎるか、読み取れませんでした。'),
      );
    }
    final list = _getOutlineList(outline, 0).toList();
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
    List<PdfOutlineNode>? outline,
    int level,
  ) sync* {
    if (outline == null) return;
    for (var node in outline) {
      yield (node: node, level: level);
      yield* _getOutlineList(node.children, level + 1);
    }
  }
}
