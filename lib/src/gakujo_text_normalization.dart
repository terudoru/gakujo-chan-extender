// Fold the ASCII and katakana width variants handled by the list's NFKC
// search. Dart has no built-in Unicode normalization.
String normalizeGakujoTextWidth(String value) {
  const halfwidthKana =
      '。「」、・ヲァィゥェォャュョッーアイウエオ'
      'カキクケコサシスセソタチツテトナニヌネノハヒフヘホマミムメモ'
      'ヤユヨラリルレロワン\u3099\u309a';
  const voicedBase = 'ウカキクケコサシスセソタチツテトハヒフヘホワヰヱヲ';
  const voiced = 'ヴガギグゲゴザジズゼゾダヂヅデドバビブベボヷヸヹヺ';
  const semiVoicedBase = 'ハヒフヘホ';
  const semiVoiced = 'パピプペポ';
  return value
      .replaceAllMapped(RegExp(r'[\uff01-\uff9f\uffe5]'), (match) {
        final char = match[0]!;
        final code = char.codeUnitAt(0);
        if (code <= 0xff5e) return String.fromCharCode(code - 0xfee0);
        if (code >= 0xff61 && code <= 0xff9f) {
          return halfwidthKana[code - 0xff61];
        }
        return code == 0xffe5 ? '¥' : char;
      })
      .replaceAllMapped(RegExp(r'([ァ-ヲ])([\u3099\u309a])'), (match) {
        final isVoiced = match[2] == '\u3099';
        final index = (isVoiced ? voicedBase : semiVoicedBase).indexOf(
          match[1]!,
        );
        return index < 0 ? match[0]! : (isVoiced ? voiced : semiVoiced)[index];
      });
}

final _space = RegExp(r'\s+');
final _remoteSuffix = RegExp(r'[◆◇]+$');
final _romanNumeral = RegExp(r'[Ⅰ-Ⅻⅰ-ⅻ]');

String _expandRomanNumeral(Match match) {
  const digits = [
    'I', 'II', 'III', 'IV', 'V', 'VI', 'VII', 'VIII', 'IX', 'X', 'XI', 'XII'
  ];
  final code = match[0]!.codeUnitAt(0);
  return code >= 0x2170
      ? digits[code - 0x2170].toLowerCase()
      : digits[code - 0x2160];
}

/// Compare whole titles without folding case or removing course qualifiers.
/// The catalog has its own generated decomposition table. Calendar imports
/// can match common variants synchronously without loading the catalog.
String gakujoCourseTitleKey(String title, {Map? folds}) {
  final folded = folds == null
      ? normalizeGakujoTextWidth(title)
          .replaceAllMapped(_romanNumeral, _expandRomanNumeral)
      : title.split('').map((ch) => folds[ch] as String? ?? ch).join();
  return folded.replaceAll(_space, '').replaceFirst(_remoteSuffix, '');
}
