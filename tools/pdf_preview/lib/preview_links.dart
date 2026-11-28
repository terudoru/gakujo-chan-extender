final _candidate = RegExp(
  r'''https?://[^\s<>"'、。，．！？；：）」』】〉》〕］｝…]+''',
  caseSensitive: false,
);
final _authority = RegExp(r'^https?://([^/?#]+)', caseSensitive: false);
final _invalid = RegExp(r'[\x00-\x20\x7f\\]');
final _trailing = RegExp(r'[.,!?;:]+$');

Uri? previewHttpUrl(String value) {
  final authority = _authority.firstMatch(value);
  if (authority == null ||
      authority.group(1)!.contains('@') ||
      _invalid.hasMatch(value)) {
    return null;
  }
  final uri = Uri.tryParse(value);
  return uri != null && uri.host.isNotEmpty ? uri : null;
}

Iterable<({int start, int end, Uri url})> previewTextLinks(String text) sync* {
  for (final match in _candidate.allMatches(text)) {
    var value = match[0]!.replaceFirst(_trailing, '');
    var parentheses = 0;
    var brackets = 0;
    for (final character in value.codeUnits) {
      if (character == 40) parentheses++;
      if (character == 41) parentheses--;
      if (character == 91) brackets++;
      if (character == 93) brackets--;
    }
    while ((parentheses < 0 && value.endsWith(')')) ||
        (brackets < 0 && value.endsWith(']'))) {
      if (value.endsWith(')')) {
        parentheses++;
      } else {
        brackets++;
      }
      value = value.substring(0, value.length - 1).replaceFirst(_trailing, '');
    }
    final url = previewHttpUrl(value);
    if (url != null) {
      yield (start: match.start, end: match.start + value.length, url: url);
    }
  }
}
