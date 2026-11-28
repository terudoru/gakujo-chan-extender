// ignore_for_file: public_member_api_docs, sort_constructors_first
import 'package:flutter/material.dart';
import 'package:gakujo_theme/dialog_empty_state.dart';
import 'package:gakujo_theme/gakujo_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:pdfrx/pdfrx.dart';

import 'bounded_text_searcher.dart';
import 'preview_app.dart' show previewToolbarIconSize;

//
// Simple Text Search View
//
class TextSearchView extends StatefulWidget {
  const TextSearchView({required this.textSearcher, super.key});

  final BoundedPdfTextSearcher textSearcher;

  @override
  State<TextSearchView> createState() => _TextSearchViewState();
}

class _TextSearchViewState extends State<TextSearchView> {
  final focusNode = FocusNode();
  final searchTextController = TextEditingController();
  final scrollController = ScrollController();

  @override
  void initState() {
    widget.textSearcher.addListener(_searchResultUpdated);
    searchTextController.addListener(_searchTextUpdated);
    super.initState();
  }

  @override
  void dispose() {
    scrollController.dispose();
    widget.textSearcher.removeListener(_searchResultUpdated);
    searchTextController.removeListener(_searchTextUpdated);
    searchTextController.dispose();
    focusNode.dispose();
    super.dispose();
  }

  void _searchTextUpdated() {
    widget.textSearcher.startTextSearch(searchTextController.text);
  }

  int? _currentSearchSession;
  final _matchIndexToListIndex = <int>[];
  final _listIndexToMatchIndex = <int>[];

  void _searchResultUpdated() {
    if (_currentSearchSession != widget.textSearcher.searchSession) {
      _currentSearchSession = widget.textSearcher.searchSession;
      _matchIndexToListIndex.clear();
      _listIndexToMatchIndex.clear();
    }
    for (
      int i = _matchIndexToListIndex.length;
      i < widget.textSearcher.matches.length;
      i++
    ) {
      if (i == 0 ||
          widget.textSearcher.matches[i - 1].pageNumber !=
              widget.textSearcher.matches[i].pageNumber) {
        _listIndexToMatchIndex.add(
          -widget.textSearcher.matches[i].pageNumber,
        ); // negative index to indicate page header
      }
      _matchIndexToListIndex.add(_listIndexToMatchIndex.length);
      _listIndexToMatchIndex.add(i);
    }

    if (mounted) setState(() {});
  }

  static const double itemHeight = 50;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      children: [
        widget.textSearcher.isSearching
            ? LinearProgressIndicator(
                value: widget.textSearcher.searchProgress,
                minHeight: 2,
              )
            : const SizedBox(height: 2),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 4, 4),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  autofocus: true,
                  focusNode: focusNode,
                  controller: searchTextController,
                  decoration: InputDecoration(
                    hintText: '検索',
                    hintStyle: TextStyle(
                      color: colors.onSurface.withValues(alpha: .55),
                      backgroundColor: Colors.transparent,
                    ),
                    hintFadeDuration: Duration.zero,
                    filled: false,
                    isDense: true,
                    suffixText: widget.textSearcher.hasMatches
                        ? '${widget.textSearcher.currentIndex! + 1} / ${widget.textSearcher.matches.length}'
                        : null,
                    suffixStyle: theme.textTheme.labelMedium,
                  ),
                  textInputAction: TextInputAction.search,
                ),
              ),
              const SizedBox(width: 4),
              GakujoIconButton(
                tooltip: '次の検索結果',
                onPressed:
                    (widget.textSearcher.currentIndex ?? 0) <
                        widget.textSearcher.matches.length
                    ? () async {
                        await widget.textSearcher.goToNextMatch();
                        _conditionScrollPosition();
                      }
                    : null,
                icon: const Icon(
                  LucideIcons.chevronDown,
                  size: previewToolbarIconSize,
                ),
              ),
              GakujoIconButton(
                tooltip: '前の検索結果',
                onPressed: (widget.textSearcher.currentIndex ?? 0) > 0
                    ? () async {
                        await widget.textSearcher.goToPrevMatch();
                        _conditionScrollPosition();
                      }
                    : null,
                icon: const Icon(
                  LucideIcons.chevronUp,
                  size: previewToolbarIconSize,
                ),
              ),
              GakujoIconButton(
                tooltip: '検索語を消去',
                onPressed: searchTextController.text.isNotEmpty
                    ? () {
                        searchTextController.text = '';
                        widget.textSearcher.resetTextSearch();
                        focusNode.requestFocus();
                      }
                    : null,
                icon: const Icon(LucideIcons.x, size: previewToolbarIconSize),
              ),
            ],
          ),
        ),
        Divider(height: 1, color: colors.outlineVariant),
        if (widget.textSearcher.limited)
          const Padding(
            padding: EdgeInsets.all(8),
            child: Text('文書の制限で検索を中断'),
          ),
        if (_listIndexToMatchIndex.isEmpty &&
            !widget.textSearcher.isSearching &&
            !widget.textSearcher.limited)
          DialogEmptyState(
            icon: LucideIcons.search,
            message: searchTextController.text.isEmpty ? '検索語を入力' : '該当なし',
          ),
        Expanded(
          child: ListView.builder(
            key: Key(searchTextController.text),
            controller: scrollController,
            itemCount: _listIndexToMatchIndex.length,
            itemBuilder: (context, index) {
              final matchIndex = _listIndexToMatchIndex[index];
              if (matchIndex >= 0 &&
                  matchIndex < widget.textSearcher.matches.length) {
                final match = widget.textSearcher.matches[matchIndex];
                return SearchResultTile(
                  key: ValueKey(index),
                  match: match,
                  onTap: () async {
                    await widget.textSearcher.goToMatchOfIndex(matchIndex);
                    if (mounted) setState(() {});
                  },
                  height: itemHeight,
                  isCurrent: matchIndex == widget.textSearcher.currentIndex,
                );
              } else {
                return Container(
                  height: itemHeight,
                  alignment: Alignment.bottomLeft,
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                  child: Text(
                    '${-matchIndex}ページ',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                );
              }
            },
          ),
        ),
      ],
    );
  }

  void _conditionScrollPosition() {
    final pos = scrollController.position;
    final newPos =
        itemHeight * _matchIndexToListIndex[widget.textSearcher.currentIndex!];
    if (newPos + itemHeight > pos.pixels + pos.viewportDimension) {
      scrollController.animateTo(
        newPos + itemHeight - pos.viewportDimension,
        duration: const Duration(milliseconds: 300),
        curve: Curves.decelerate,
      );
    } else if (newPos < pos.pixels) {
      scrollController.animateTo(
        newPos,
        duration: const Duration(milliseconds: 300),
        curve: Curves.decelerate,
      );
    }

    if (mounted) setState(() {});
  }
}

class SearchResultTile extends StatefulWidget {
  const SearchResultTile({
    required this.match,
    required this.onTap,
    required this.height,
    required this.isCurrent,
    super.key,
  });

  final PdfPageTextRange match;
  final void Function() onTap;
  final double height;
  final bool isCurrent;

  @override
  State<SearchResultTile> createState() => _SearchResultTileState();
}

class _SearchResultTileState extends State<SearchResultTile> {
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final text = Text.rich(
      createTextSpanForMatch(widget.match.pageText, widget.match),
    );

    return SizedBox(
      height: widget.height,
      child: Material(
        color: widget.isCurrent
            ? colors.primaryContainer
            : colors.surfaceContainerLow,
        child: InkWell(
          onTap: () => widget.onTap(),
          child: Container(
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: colors.outlineVariant)),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: text,
          ),
        ),
      ),
    );
  }

  TextSpan createTextSpanForMatch(
    PdfPageText? pageText,
    PdfPageTextRange match, {
    TextStyle? style,
  }) {
    style ??= const TextStyle(fontSize: 14);
    final colors = Theme.of(context).colorScheme;
    if (pageText == null) {
      return TextSpan(text: match.text, style: style);
    }
    final fullText = pageText.fullText;
    int first = (match.start - 100).clamp(0, match.start);
    for (int i = match.start - 1; i >= first;) {
      if (fullText[i] == '\n') {
        first = i + 1;
        break;
      }
      i--;
    }
    int last = (match.end + 100).clamp(match.end, fullText.length);
    for (int i = match.end; i < last; i++) {
      if (fullText[i] == '\n') {
        last = i;
        break;
      }
    }

    final header = fullText.substring(first, match.start);
    final body = fullText.substring(match.start, match.end);
    final footer = fullText.substring(match.end, last);

    return TextSpan(
      children: [
        TextSpan(text: header),
        TextSpan(
          text: body,
          style: TextStyle(
            backgroundColor: colors.tertiaryContainer,
            color: colors.onTertiaryContainer,
          ),
        ),
        TextSpan(text: footer),
      ],
      style: style,
    );
  }
}
