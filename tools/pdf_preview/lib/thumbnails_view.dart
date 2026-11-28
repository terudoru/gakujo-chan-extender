//
// Super simple thumbnails view
//
import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';

class ThumbnailsView extends StatelessWidget {
  const ThumbnailsView({
    required this.documentRef,
    required this.controller,
    super.key,
  });

  final PdfDocumentRef? documentRef;
  final PdfViewerController? controller;

  @override
  Widget build(BuildContext context) {
    if (documentRef == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return PdfDocumentViewBuilder(
      documentRef: documentRef!,
      builder: (context, document) => ListView.separated(
        itemCount: document?.pages.length ?? 0,
        separatorBuilder: (_, _) =>
            Divider(height: 1, color: theme.colorScheme.outlineVariant),
        itemBuilder: (context, index) {
          return InkWell(
            onTap: controller == null
                ? null
                : () => controller!.goToPage(
                    pageNumber: index + 1,
                    anchor: PdfPageAnchor.top,
                  ),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                children: [
                  SizedBox(
                    key: ValueKey('thumb_${document!.hashCode}_$index'),
                    height: 220,
                    child: PdfPageView(
                      document: document,
                      pageNumber: index + 1,
                      alignment: Alignment.center,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text('${index + 1}', style: theme.textTheme.labelMedium),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
