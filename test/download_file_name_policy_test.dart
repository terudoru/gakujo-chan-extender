import 'dart:convert';

import 'package:morebettergakujo_flutter/src/download_file_name_policy.dart';
import 'package:test/test.dart';

void main() {
  test('bounds UTF-8 names without splitting emoji', () {
    final japanese = DownloadFileNamePolicy.boundedName('${'あ' * 86}.pdf');
    expect(utf8.encode(japanese).length, lessThanOrEqualTo(240));
    expect(japanese, endsWith('.pdf'));
    final emoji = DownloadFileNamePolicy.boundedName('${'あ' * 78}😀.pdf');
    expect(emoji, '${'あ' * 78}.pdf');
    expect(utf8.encode(emoji).length, lessThanOrEqualTo(240));
    expect(DownloadFileNamePolicy.boundedName('report.pdf'), 'report.pdf');
    expect(DownloadFileNamePolicy.boundedName('講義資料.pdf'), '講義資料.pdf');
    final folder = DownloadFileNamePolicy.safeFolderName('講' * 90);
    expect(utf8.encode(folder).length, lessThanOrEqualTo(240));
    expect(folder, '講' * 80);
    final unique = DownloadFileNamePolicy.uniqueName(japanese, {japanese});
    expect(utf8.encode(unique).length, lessThanOrEqualTo(255));
    expect(unique, endsWith(' (1).pdf'));
    final unbounded = '${'あ' * 100}.pdf';
    final numbered = DownloadFileNamePolicy.uniqueName(unbounded, {unbounded});
    expect(utf8.encode(numbered).length, lessThanOrEqualTo(255));
    expect(numbered, endsWith(' (1).pdf'));
  });
  test('removes bidirectional controls while keeping visible names', () {
    expect(
      DownloadFileNamePolicy.safeFileName(preferredName: 'report\u202Efdp.exe'),
      'reportfdp.exe',
    );
    expect(
      DownloadFileNamePolicy.safeFileName(preferredName: '授業資料.pdf'),
      '授業資料.pdf',
    );
  });
  test(
      'does not keep campussquare.do when a button name is available elsewhere',
      () {
    final name = DownloadFileNamePolicy.safeFileName(
      preferredName: '授業資料',
      url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/campussquare.do',
      mimeType: 'application/pdf',
    );

    expect(name, '授業資料.pdf');
  });

  test('bounds very long names and keeps the extension', () {
    final name = DownloadFileNamePolicy.safeFileName(
      preferredName: 'あ' * 252,
      url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/campussquare.do',
      mimeType: 'application/pdf',
    );
    expect(name.length, lessThanOrEqualTo(200));
    expect(name, endsWith('.pdf'));
    expect(DownloadFileNamePolicy.uniqueName(name, {name}).length,
        lessThanOrEqualTo(255));

    // Cutting a long dotted tail does not leave a fake extension behind.
    final dotted =
        DownloadFileNamePolicy.boundedName('${'a' * 195}.abcdefghijklmnop');
    expect(dotted, 'a' * 195);
    expect(
      DownloadFileNamePolicy.safeFileName(
        preferredName: dotted,
        mimeType: 'application/pdf',
      ),
      '${'a' * 195}.pdf',
    );

    // An emoji (surrogate pair) at the cut point is not split.
    final emoji = DownloadFileNamePolicy.boundedName('${'a' * 195}😀😀😀.pdf');
    expect(emoji.length, lessThanOrEqualTo(200));
    expect(emoji, endsWith('.pdf'));
    expect(emoji.runes.every((rune) => rune < 0xD800 || rune > 0xDFFF), isTrue);
  });

  test('prefers the frontend display name over a different server name', () {
    final name = DownloadFileNamePolicy.safeFileName(
      preferredName: '画面表示の第1回講義資料',
      contentDispositionName: 'internal_004281.pdf',
      url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/campussquare.do',
      mimeType: 'application/octet-stream',
    );

    expect(name, '画面表示の第1回講義資料.pdf');
  });

  test('adds a disposition extension to a display name ending in digits', () {
    expect(
      DownloadFileNamePolicy.safeFileName(
        preferredName: 'Lecture 1.2',
        contentDispositionName: 'notes.pdf',
      ),
      'Lecture 1.2.pdf',
    );
  });

  test('does not use generic button text as a filename fallback', () {
    expect(
      DownloadFileNamePolicy.safeFileName(
        preferredName: '一括ダウンロード',
        url: 'https://gakujo.iess.niigata-u.ac.jp/files/course-files.zip',
      ),
      'course-files.zip',
    );
    expect(
      DownloadFileNamePolicy.safeFileName(
        preferredName: '一括ダウンロード',
        url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/campussquare.do',
        mimeType: 'application/zip',
      ),
      'document.zip',
    );
  });

  test('keeps meaningful display names ahead of a different URL filename', () {
    for (final name in [
      '保存版の講義資料.pdf',
      '一括ダウンロードの手順.pdf',
      '講義資料(3件).pdf',
    ]) {
      expect(
        DownloadFileNamePolicy.safeFileName(
          preferredName: name,
          url: 'https://gakujo.iess.niigata-u.ac.jp/files/internal.pdf',
        ),
        name,
      );
    }
  });

  test('uses the server name for bulk action labels with or without counts', () {
    for (final label in [
      '一括ダウンロード',
      'ダウンロード',
      '一括保存',
      '保存',
      'まとめてダウンロードする',
      '選択したファイルを保存',
      'Download',
      'Download all files',
      'Bulk download',
      'Save file',
    ]) {
      for (final counted in [
        label,
        '$label (3件)',
        '$label（３件）',
        '(3件) $label',
      ]) {
        expect(
          DownloadFileNamePolicy.safeFileName(
            preferredName: counted,
            contentDispositionName: '一括資料11.zip',
            mimeType: 'application/zip',
          ),
          '一括資料11.zip',
          reason: counted,
        );
      }
    }
  });

  test('keeps a display name ending in digits without extension metadata', () {
    expect(
      DownloadFileNamePolicy.safeFileName(preferredName: 'Lecture 1.2'),
      'Lecture 1.2',
    );
  });

  test('uses the server attachment name when the page only has an action label',
      () {
    final name = DownloadFileNamePolicy.safeFileName(
      preferredName: 'ダウンロード',
      contentDispositionName: '第1回講義資料.pdf',
      url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/campussquare.do',
      mimeType: 'application/pdf',
    );

    expect(name, '第1回講義資料.pdf');
  });

  test('does not keep campussquare.do from the URL fallback', () {
    final name = DownloadFileNamePolicy.safeFileName(
      preferredName: '',
      url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/campussquare.do',
      mimeType: 'application/pdf',
    );

    expect(name, 'document.pdf');
  });

  test('removes forbidden filename characters', () {
    final name = DownloadFileNamePolicy.safeFileName(
      preferredName: r'講義/資料:第*1?回".pdf',
    );

    expect(name, '講義資料第1回.pdf');
  });

  test('falls back to document for empty names', () {
    final name = DownloadFileNamePolicy.safeFileName(
      preferredName: '   ',
      mimeType: 'text/plain',
    );

    expect(name, 'document.txt');
  });

  test('makes Windows device names safe for files and course folders', () {
    for (final name in ['CON', 'nul.txt', 'COM1.pdf', 'Lpt9', 'AUX.data']) {
      expect(
          DownloadFileNamePolicy.safeFileName(preferredName: name), '_$name');
      expect(DownloadFileNamePolicy.safeFolderName(name), '_$name');
    }
    expect(DownloadFileNamePolicy.safeFileName(preferredName: 'console.pdf'),
        'console.pdf');
  });

  test('removes trailing dots before extension inference or folder creation',
      () {
    expect(
        DownloadFileNamePolicy.safeFileName(
            preferredName: '資料. ', mimeType: 'application/pdf'),
        '資料.pdf');
    expect(DownloadFileNamePolicy.safeFolderName('情報数学... '), '情報数学');
    expect(DownloadFileNamePolicy.safeFolderName('...'), '未分類');
  });

  test('adds a numeric suffix when a name already exists', () {
    final name = DownloadFileNamePolicy.uniqueName(
      '資料.pdf',
      {'資料.pdf', '資料 (1).pdf'},
    );

    expect(name, '資料 (2).pdf');
  });

  test('adds a suffix for a name that differs only by case', () {
    final name = DownloadFileNamePolicy.uniqueName(
      'lecture.pdf',
      {'Lecture.PDF'},
    );

    expect(name, 'lecture (1).pdf');
  });

  test('collision suffixes fit within 255 units and keep the extension', () {
    final base = List.filled(251, 'a').join();
    final desired = '$base.pdf';
    final existing = {desired};
    for (var index = 1; index <= 12; index += 1) {
      final suffix = ' ($index)';
      final expected = '${base.substring(0, 251 - suffix.length)}$suffix.pdf';
      final allocated = DownloadFileNamePolicy.uniqueName(desired, existing);
      expect(allocated, expected);
      expect(allocated.length, 255);
      existing.add(allocated);
    }
  });

  test('truncation does not split a surrogate pair at the suffix boundary', () {
    final prefix = List.filled(246, 'a').join();
    final desired = '$prefix😀xyz.pdf';
    expect(desired.length, 255);
    final allocated = DownloadFileNamePolicy.uniqueName(desired, {desired});
    expect(allocated, '$prefix (1).pdf');
    expect(allocated.codeUnits.any((unit) => unit >= 0xd800 && unit <= 0xdfff),
        isFalse);
    final byteLimited = '${List.filled(245, 'a').join()}😀wxyz.pdf';
    expect(DownloadFileNamePolicy.uniqueName(byteLimited, {byteLimited}),
        '${List.filled(245, 'a').join()} (1).pdf');
    final intact = '${List.filled(243, 'a').join()}😀wxyz.pdf';
    expect(DownloadFileNamePolicy.uniqueName(intact, {intact}),
        '${List.filled(243, 'a').join()}😀 (1).pdf');
  });

  test('a full-length name without an extension also leaves suffix space', () {
    final desired = List.filled(255, 'a').join();
    expect(DownloadFileNamePolicy.uniqueName(desired, {desired}),
        '${desired.substring(0, 251)} (1)');
  });

  test('skips generated suffixes that differ only by case', () {
    final name = DownloadFileNamePolicy.uniqueName(
      'a.pdf',
      {'a.pdf', 'A (1).pdf'},
    );

    expect(name, 'a (2).pdf');
  });

  test('keeps exact-case numeric suffix behavior unchanged', () {
    final name = DownloadFileNamePolicy.uniqueName(
      'lecture.pdf',
      {'lecture.pdf', 'lecture (1).pdf'},
    );

    expect(name, 'lecture (2).pdf');
  });

  test('decodes RFC 5987 content disposition filenames', () {
    final name = DownloadFileNamePolicy.fileNameFromContentDisposition(
      "attachment; filename*=UTF-8''%E7%94%9F%E5%90%88%E6%88%90.pdf",
    );

    expect(name, '生合成.pdf');
  });

  test('decodes RFC 5987 filenames with a language tag', () {
    final name = DownloadFileNamePolicy.fileNameFromContentDisposition(
      "attachment; filename*=UTF-8'ja'%E7%94%9F%E5%90%88%E6%88%90.pdf",
    );

    expect(name, '生合成.pdf');
  });

  test('decodes quoted RFC 5987 filenames', () {
    final name = DownloadFileNamePolicy.fileNameFromContentDisposition(
      'attachment; filename*="UTF-8\'\'%E8%B3%87%E6%96%99.pdf"',
    );

    expect(name, '資料.pdf');
  });

  test('decodes ISO-8859-1 filenames without a plain fallback', () {
    final name = DownloadFileNamePolicy.fileNameFromContentDisposition(
      "attachment; filename*=iso-8859-1''%E9tude.pdf",
    );

    expect(name, 'étude.pdf');
  });

  test('decodes latin1 filenames and preserves a literal plus', () {
    expect(
      DownloadFileNamePolicy.fileNameFromContentDisposition(
        "attachment; filename*=latin1''%E9tude+notes.pdf",
      ),
      'étude+notes.pdf',
    );
  });

  for (final extended in [
    "Shift_JIS''%82%A0.pdf",
    "UTF-8''%E7%ZZ.pdf",
    "UTF-8''%82%A0.pdf",
    "iso-8859-1''%E9%ZZ.pdf",
    "latin1''%E",
  ]) {
    test(
      'uses the plain filename when filename* cannot be decoded: $extended',
      () {
        expect(
          DownloadFileNamePolicy.fileNameFromContentDisposition(
            'attachment; filename="lecture.pdf"; filename*=$extended',
          ),
          'lecture.pdf',
        );
      },
    );
  }

  test('reads quoted content disposition filenames', () {
    final name = DownloadFileNamePolicy.fileNameFromContentDisposition(
      'attachment; filename="lecture.pdf"',
    );

    expect(name, 'lecture.pdf');
  });

  test('keeps semicolons inside quoted attachment filenames', () {
    expect(
        DownloadFileNamePolicy.fileNameFromContentDisposition(
            'attachment; filename="lecture; part 1.pdf"; size=123'),
        'lecture; part 1.pdf');
  });

  test('accepts parameter whitespace and unescapes quoted filenames', () {
    expect(
        DownloadFileNamePolicy.fileNameFromContentDisposition(
            r'attachment; filename = "lecture \"one\".pdf"'),
        'lecture "one".pdf');
  });

  test('does not mistake another parameter for filename', () {
    expect(
        DownloadFileNamePolicy.fileNameFromContentDisposition(
            'attachment; x-filename="wrong.pdf"; filename="right.pdf"'),
        'right.pdf');
  });

  test('decodes a doubly escaped URL space exactly once', () {
    final name = DownloadFileNamePolicy.safeFileName(
      url:
          'https://gakujo.iess.niigata-u.ac.jp/files/report%2520v1.pdf',
    );

    expect(name, 'report%20v1.pdf');
  });

  test('decodes a doubly escaped URL percent sign exactly once', () {
    final name = DownloadFileNamePolicy.safeFileName(
      url: 'https://gakujo.iess.niigata-u.ac.jp/files/100%2525.pdf',
    );

    expect(name, '100%25.pdf');
  });

  test('keeps a doubly escaped URL slash as literal filename text', () {
    final name = DownloadFileNamePolicy.safeFileName(
      url: 'https://gakujo.iess.niigata-u.ac.jp/files/a%252Fb.pdf',
    );

    expect(
      name,
      'a%2Fb.pdf',
      reason: 'the sanitizer must not see a slash produced by a second decode',
    );
  });

  test('decodes a singly escaped URL space', () {
    final name = DownloadFileNamePolicy.safeFileName(
      url: 'https://gakujo.iess.niigata-u.ac.jp/files/report%20v1.pdf',
    );

    expect(name, 'report v1.pdf');
  });

  test('decodes a UTF-8 URL filename', () {
    final name = DownloadFileNamePolicy.safeFileName(
      url:
          'https://gakujo.iess.niigata-u.ac.jp/files/%E8%B3%87%E6%96%99.pdf',
    );

    expect(name, '資料.pdf');
  });

  test('decodes a singly escaped URL percent sign', () {
    final name = DownloadFileNamePolicy.safeFileName(
      url: 'https://gakujo.iess.niigata-u.ac.jp/files/100%25.pdf',
    );

    expect(name, '100%.pdf');
  });

  test('uses the URL filename when the only header hint is malformed', () {
    final dispositionName =
        DownloadFileNamePolicy.fileNameFromContentDisposition(
      "attachment; filename*=UTF-8''%E7%ZZ.pdf",
    );
    final fileName = DownloadFileNamePolicy.safeFileName(
      preferredName: '',
      contentDispositionName: dispositionName,
      url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/lecture.pdf',
      mimeType: 'application/pdf',
    );

    expect(dispositionName, isNull);
    expect(fileName, 'lecture.pdf');
  });

  test('sanitizes folder names and falls back to unclassified', () {
    expect(DownloadFileNamePolicy.safeFolderName(r'講義/資料'), '講義資料');
    expect(DownloadFileNamePolicy.safeFolderName('  '), '未分類');
    expect(
      DownloadFileNamePolicy.safeFolderName(
        List.filled(
          DownloadFileNamePolicy.maxCourseFolderNameLength + 1,
          '長',
        ).join(),
      ),
      '未分類',
      reason: 'a page dump must not become an OS directory component',
    );
  });

  test('uses the downloads folder for the generic change-list page', () {
    expect(
      DownloadFileNamePolicy.safeFolderName('リスト等の変更'),
      DownloadFileNamePolicy.downloadsFolderName,
    );
    expect(
      DownloadFileNamePolicy.courseFolderName(
        requestedCourseName: 'リスト等の変更',
        fileName: '大学等への修学支援の措置に係る学修計画書.docx',
      ),
      'ダウンロード',
    );
  });

  test('uses requested course folder when it is useful', () {
    expect(
      DownloadFileNamePolicy.courseFolderName(
        requestedCourseName: '情報数学',
        fileName: '第1回 資料.pdf',
      ),
      '情報数学',
    );
  });

  test('matches a known course in a file name when requested name is generic',
      () {
    expect(
      DownloadFileNamePolicy.courseFolderName(
        requestedCourseName: '開設一覧',
        fileName: '情報数学 - 第1回 資料.pdf',
        knownCourseNames: const ['情報数学', '情報リテラシー'],
      ),
      '情報数学',
    );
  });

  test('matches a known course before applying filename heuristics', () {
    expect(
      DownloadFileNamePolicy.courseFolderName(
        requestedCourseName: '未分類',
        fileName: '配布資料_情報数学_第1回.pdf',
        knownCourseNames: const ['情報数学'],
      ),
      '情報数学',
    );
  });

  test('infers documented course names when none match the history', () {
    for (final (name, course) in [
      ('線形代数_第3回.pdf', '線形代数'),
      ('情報数学 - 第1回 資料.pdf', '情報数学'),
      ('01_統計学_第3回.pdf', '統計学'),
    ]) {
      expect(
        DownloadFileNamePolicy.courseFolderName(
          requestedCourseName: '未分類',
          fileName: name,
          knownCourseNames: const ['別科目'],
        ),
        course,
      );
    }
  });

  test('does not invent a course from ordinary file names', () {
    for (final name in [
      '講義資料1.pdf',
      '講義資料12.pdf',
      '資料2.pdf',
      '課題3.docx',
      'レポート4.pdf',
      '講義５.pdf',
      '第３回.pdf',
      '第1回 レポート3.pdf',
      '一括ダウンロード.zip',
      '一括保存.zip',
    ]) {
      expect(
        DownloadFileNamePolicy.courseFolderName(
          requestedCourseName: '未分類',
          fileName: name,
        ),
        '未分類',
      );
    }
  });

  test('keeps an ambiguous page unclassified even with a known course hint', () {
    expect(
      DownloadFileNamePolicy.courseFolderName(
        requestedCourseName: '未分類',
        fileName: '情報数学 - 第1回 資料.pdf',
        knownCourseNames: const ['情報数学', '情報リテラシー'],
        courseNameAmbiguous: true,
      ),
      '未分類',
    );
  });

  test('does not choose between multiple known courses in a file name', () {
    expect(
      DownloadFileNamePolicy.courseFolderName(
        requestedCourseName: '未分類',
        fileName: '情報数学・情報リテラシー 第1回 資料.pdf',
        knownCourseNames: const ['情報数学', '情報リテラシー'],
      ),
      '未分類',
    );
  });

  test('falls back to unknown course folder when inference is not useful', () {
    expect(
      DownloadFileNamePolicy.courseFolderName(
        requestedCourseName: '未分類',
        fileName: 'report.pdf',
      ),
      '未分類',
    );
  });
}
