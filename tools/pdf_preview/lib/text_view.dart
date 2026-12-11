import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:gakujo_theme/gakujo_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:flutter/services.dart';

import 'image_view.dart' show previewTitleStyle;
import 'preview_links.dart';
import 'preview_app.dart'
    show PreviewMenuLabel, PreviewZoomController, previewMaxScale, previewToolbarIconSize;

class TextPreview extends StatefulWidget {
  const TextPreview({
    super.key,
    required this.title,
    required this.text,
    this.note,
    required this.onMessage,
    this.zoomController,
    this.onOpenLink,
  });
  final String title;
  final String text;
  final String? note;
  final ValueChanged<String> onMessage;
  final PreviewZoomController? zoomController;
  final ValueChanged<Uri>? onOpenLink;

  @override
  State<TextPreview> createState() => _TextPreviewState();
}

class _TextPreviewState extends State<TextPreview> {
  static const _matchLimit = 10000;
  static const _documentPadding = EdgeInsets.all(16);
  late final List<String> _lines = widget.text.split('\n');
  late final int _longestLine = _lines.fold<int>(
    0,
    (n, line) => math.max(n, line.length),
  );
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  final _scroll = ScrollController();
  final _heights = <int, double>{};
  final _matches = <({int line, int start, int end})>[];
  final _byLine = <int, List<int>>{};
  int _current = 0, _generation = 0;
  bool _searchOpen = false, _wrap = true, _mono = false, _limited = false;
  bool _noteDismissed = false;
  static const _defaultFontSize = 16.0;
  double _fontSize = _defaultFontSize, _width = 0;

  @override
  void initState() {
    super.initState();
    widget.zoomController?.addListener(_nativeZoom);
  }

  void _nativeZoom() => _setFontSize(_fontSize * widget.zoomController!.factor);

  void _setFontSize(double size) {
    final next = size.clamp(10.0, _defaultFontSize * previewMaxScale);
    if (next == _fontSize) return;
    setState(() {
      _fontSize = next;
      _heights.clear();
    });
  }

  @override
  void didUpdateWidget(TextPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.zoomController != oldWidget.zoomController) {
      oldWidget.zoomController?.removeListener(_nativeZoom);
      widget.zoomController?.addListener(_nativeZoom);
    }
  }

  @override
  void dispose() {
    widget.zoomController?.removeListener(_nativeZoom);
    _generation++;
    _search.dispose();
    _searchFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _find(String query) async {
    final generation = ++_generation;
    setState(() {
      _matches.clear();
      _byLine.clear();
      _current = 0;
      _limited = false;
    });
    final matches = <({int line, int start, int end})>[];
    final byLine = <int, List<int>>{};
    var work = 0;
    var limited = false;
    if (query.isNotEmpty) {
      for (var line = 0; line < _lines.length; line++) {
        var from = 0;
        while (from <= _lines[line].length - query.length) {
          final found = _lines[line].indexOf(query, from);
          if (found < 0) break;
          if (matches.length == _matchLimit) {
            limited = true;
            break;
          }
          (byLine[line] ??= []).add(matches.length);
          matches.add((line: line, start: found, end: found + query.length));
          from = found + query.length;
          if (++work % 500 == 0) {
            await Future<void>.delayed(Duration.zero);
            if (!mounted || generation != _generation) return;
          }
        }
        if (limited) break;
        work += _lines[line].length + 1;
        if (work >= 32000) {
          work = 0;
          await Future<void>.delayed(Duration.zero);
          if (!mounted || generation != _generation) return;
        }
      }
    }
    if (!mounted || generation != _generation) return;
    setState(() {
      _matches
        ..clear()
        ..addAll(matches);
      _byLine
        ..clear()
        ..addAll(byLine);
      _current = 0;
      _limited = limited;
    });
    if (matches.isNotEmpty) unawaited(_scrollToCurrent());
  }

  // CanvasKit has no system fonts: keep the bundled Japanese UI font and
  // Unifont as the fallback for every glyph, including the monospace mode.
  TextStyle get _style => TextStyle(
    fontSize: _fontSize,
    height: 1.4,
    fontFamily: _mono ? 'Unifont' : 'MBGPreviewUI',
    fontFamilyFallback: const ['MBGPreviewNoto', 'Unifont'],
  );

  double _height(int index) => _heights.putIfAbsent(index, () {
    final painter = TextPainter(
      text: TextSpan(
        text: _lines[index].isEmpty ? ' ' : _lines[index],
        style: DefaultTextStyle.of(context).style.merge(_style),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: _width);
    final height = painter.height;
    painter.dispose();
    return height;
  });

  Future<void> _scrollToCurrent() async {
    if (_matches.isEmpty || !_scroll.hasClients || _width <= 0) {
      return;
    }
    final target = _matches[_current].line;
    final generation = _generation;
    var offset = 0.0;
    for (var i = 0; i < target; i++) {
      offset += _height(i);
      if (i % 500 == 499) {
        await Future<void>.delayed(Duration.zero);
        if (!mounted ||
            generation != _generation ||
            !_scroll.hasClients ||
            _matches.isEmpty ||
            _matches[_current].line != target) {
          return;
        }
      }
    }
    if (_scroll.hasClients) {
      _scroll.jumpTo(offset.clamp(0.0, _scroll.position.maxScrollExtent));
    }
  }

  void _move(int delta) {
    if (_matches.isEmpty) return;
    setState(
      () => _current = (_current + delta + _matches.length) % _matches.length,
    );
    unawaited(_scrollToCurrent());
  }

  List<TextSpan> _lineSpans(int line, ColorScheme colors) {
    final text = _lines[line];
    final indices = _byLine[line];
    if (indices == null) return [TextSpan(text: text.isEmpty ? ' ' : text)];
    final spans = <TextSpan>[];
    var offset = 0;
    for (final index in indices) {
      final match = _matches[index];
      spans.add(TextSpan(text: text.substring(offset, match.start)));
      final active = index == _current;
      spans.add(
        TextSpan(
          text: text.substring(match.start, match.end),
          style: TextStyle(
            backgroundColor: active
                ? colors.primaryContainer
                : colors.tertiaryContainer,
            color: active
                ? colors.onPrimaryContainer
                : colors.onTertiaryContainer,
          ),
        ),
      );
      offset = match.end;
    }
    spans.add(TextSpan(text: text.substring(offset)));
    return spans;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    void option(String value) => setState(() {
      if (value == 'wrap') _wrap = !_wrap;
      if (value == 'mono') _mono = !_mono;
      _heights.clear();
    });
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            widget.onMessage('mbg-preview-close'),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          appBar: AppBar(
            title: Text(
              widget.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: previewTitleStyle,
            ),
            actions: [
              GakujoIconButton(
                tooltip: '検索',
                isSelected: _searchOpen,
                onPressed: () => setState(() => _searchOpen = !_searchOpen),
                icon: const Icon(
                  LucideIcons.search,
                  size: previewToolbarIconSize,
                ),
              ),
              GakujoIconButton(
                tooltip: '縮小',
                onPressed: () => _setFontSize(_fontSize - 2),
                icon: const Icon(
                  LucideIcons.minus,
                  size: previewToolbarIconSize,
                ),
              ),
              GakujoIconButton(
                tooltip: '拡大',
                onPressed: () => _setFontSize(_fontSize + 2),
                icon: const Icon(
                  LucideIcons.plus,
                  size: previewToolbarIconSize,
                ),
              ),
              GakujoPopupMenuButton<String>(
                icon: const Icon(
                  LucideIcons.ellipsisVertical,
                  size: previewToolbarIconSize,
                ),
                tooltip: 'その他',
                onSelected: option,
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: 'wrap',
                    child: PreviewMenuLabel(
                      LucideIcons.wrapText,
                      '折り返し',
                      checked: _wrap,
                    ),
                  ),
                  PopupMenuItem(
                    value: 'mono',
                    child: PreviewMenuLabel(
                      LucideIcons.type,
                      '等幅',
                      checked: _mono,
                    ),
                  ),
                ],
              ),
              GakujoIconButton(
                tooltip: '閉じる',
                onPressed: () => widget.onMessage('mbg-preview-close'),
                icon: const Icon(LucideIcons.x, size: previewToolbarIconSize),
              ),
            ],
            bottom: _searchOpen
                ? PreferredSize(
                    preferredSize: const Size.fromHeight(58),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 4, 14),
                      child: Row(
                        children: [
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.only(right: 12),
                              child: TextField(
                                controller: _search,
                                focusNode: _searchFocus,
                                autofocus: true,
                                onChanged: _find,
                                decoration: const InputDecoration(
                                  hintText: '検索',
                                  isDense: true,
                                ),
                              ),
                            ),
                          ),
                          Text(
                            '${_matches.isEmpty ? 0 : _current + 1} / ${_matches.length}${_limited ? '+' : ''}',
                          ),
                          GakujoIconButton(
                            tooltip: '次の検索結果',
                            onPressed: () => _move(1),
                            icon: const Icon(
                              LucideIcons.chevronDown,
                              size: previewToolbarIconSize,
                            ),
                          ),
                          GakujoIconButton(
                            tooltip: '前の検索結果',
                            onPressed: () => _move(-1),
                            icon: const Icon(
                              LucideIcons.chevronUp,
                              size: previewToolbarIconSize,
                            ),
                          ),
                          GakujoIconButton(
                            tooltip: '検索語を消去',
                            onPressed: _search.text.isEmpty
                                ? null
                                : () {
                                    _search.clear();
                                    unawaited(_find(''));
                                    _searchFocus.requestFocus();
                                  },
                            icon: const Icon(
                              LucideIcons.x,
                              size: previewToolbarIconSize,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                : null,
          ),
          body: Column(
            children: [
              if (widget.note != null &&
                  widget.note!.isNotEmpty &&
                  !_noteDismissed)
                MaterialBanner(
                  content: Text(widget.note!, style: previewTitleStyle),
                  actions: [
                    TextButton(
                      onPressed: () => setState(() => _noteDismissed = true),
                      child: const Text('閉じる', style: previewTitleStyle),
                    ),
                  ],
                ),
              if (_limited) const Text('検索結果は1万件まで', style: previewTitleStyle),
              Expanded(
                child: ColoredBox(
                  color: theme.brightness == Brightness.dark
                      ? colors.surface
                      : Colors.white,
                  child: ClipRect(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final longest = _wrap ? 0 : _longestLine;
                        final width = _wrap
                            ? constraints.maxWidth
                            : math.max(
                                constraints.maxWidth,
                                math.min(20000.0, longest * _fontSize * 1.2),
                              );
                        final contentWidth = math.max(
                          1.0,
                          width - _documentPadding.horizontal,
                        );
                        if (_width != contentWidth) {
                          _width = contentWidth;
                          _heights.clear();
                        }
                        final list = SizedBox(
                          width: width,
                          child: SelectionArea(
                            child: ListView.builder(
                              controller: _scroll,
                              padding: _documentPadding,
                              itemCount: _lines.length,
                              itemExtentBuilder: (index, dimensions) =>
                                  _height(index),
                              itemBuilder: (context, index) => _PreviewTextLine(
                                text: _lines[index],
                                spans: _lineSpans(index, colors),
                                style: _style.copyWith(color: colors.onSurface),
                                onOpen: widget.onOpenLink,
                              ),
                            ),
                          ),
                        );
                        return _wrap
                            ? list
                            : SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: list,
                              );
                      },
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PreviewTextLine extends StatefulWidget {
  const _PreviewTextLine({
    required this.text,
    required this.spans,
    required this.style,
    required this.onOpen,
  });

  final String text;
  final List<TextSpan> spans;
  final TextStyle style;
  final ValueChanged<Uri>? onOpen;

  @override
  State<_PreviewTextLine> createState() => _PreviewTextLineState();
}

class _PreviewTextLineState extends State<_PreviewTextLine> {
  final _recognizers = <Uri, TapGestureRecognizer>{};

  void _clearRecognizers() {
    for (final recognizer in _recognizers.values) {
      recognizer.dispose();
    }
    _recognizers.clear();
  }

  @override
  void didUpdateWidget(_PreviewTextLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) _clearRecognizers();
  }

  @override
  void dispose() {
    _clearRecognizers();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final links = widget.onOpen == null
        ? const <({int start, int end, Uri url})>[]
        : previewTextLinks(widget.text).toList();
    if (links.isEmpty) {
      return Text.rich(TextSpan(children: widget.spans), style: widget.style);
    }
    final spans = <TextSpan>[];
    var offset = 0;
    var index = 0;
    for (final span in widget.spans) {
      final text = span.text!;
      final end = offset + text.length;
      var start = offset;
      while (start < end && index < links.length) {
        final link = links[index];
        if (link.start >= end) break;
        if (start < link.start) {
          spans.add(
            TextSpan(
              text: text.substring(start - offset, link.start - offset),
              style: span.style,
            ),
          );
          start = link.start;
        }
        final stop = math.min(end, link.end);
        final recognizer = _recognizers.putIfAbsent(
          link.url,
          () =>
              TapGestureRecognizer()
                ..onTap = () => widget.onOpen?.call(link.url),
        );
        spans.add(
          TextSpan(
            text: text.substring(start - offset, stop - offset),
            style: (span.style ?? const TextStyle()).copyWith(
              decoration: TextDecoration.underline,
              color: span.style?.color ?? const Color(0xff276749),
            ),
            recognizer: recognizer,
            mouseCursor: SystemMouseCursors.click,
          ),
        );
        start = stop;
        if (stop == link.end) index++;
      }
      if (start < end) {
        spans.add(
          TextSpan(text: text.substring(start - offset), style: span.style),
        );
      }
      offset = end;
    }
    return Text.rich(TextSpan(children: spans), style: widget.style);
  }
}
