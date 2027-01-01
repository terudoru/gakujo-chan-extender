import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:image/image.dart' as img;
import 'package:morebettergakujo_flutter/src/gakujo_academic_calendar_pdf_limits.dart';
import 'package:morebettergakujo_flutter/src/gakujo_connector_attachment_text.dart';
import 'package:pdf_cos/pdf_cos.dart';
import 'package:test/test.dart';

void main() {
  const extract = extractConnectorAttachmentText;

  for (final format in ['txt', 'md', 'csv']) {
    test(
      '$format reads strict UTF-8 and normalizes line breaks and controls',
      () async {
        final bytes = utf8.encode(
          '\ufeff# 本文\r\nあ,い\rA\tB\x00\x1b\x7f\u0080\u202e\n',
        );
        expect(await extract(bytes, format), '# 本文\nあ,い\nA B\n');
        await _reject(Uint8List.fromList([0xff, 0xfe]), format, 'UTF-8');
        await _reject(Uint8List.fromList([0xc0, 0xaf]), format, 'UTF-8');
        await _reject(
          Uint8List.fromList([0xff, 0xfe, 0, 0, 65, 0, 0, 0]),
          format,
          'UTF-16',
        );
      },
    );

    test(
      '$format reads only well-formed BOM-marked UTF-16 in either order',
      () async {
        for (final endian in [Endian.little, Endian.big]) {
          final bytes = _utf16('本文,😀\r\n次\x07'.codeUnits, endian);
          expect(await extract(bytes, format), '本文,😀\n次');
          await _reject(
            Uint8List.sublistView(bytes, 0, bytes.length - 1),
            format,
            'UTF-16',
          );
          for (final units in [
            [0x41, 0xd800],
            [0x41, 0xdc00],
            [0xd800, 0x41],
            [0xd800, 0xd800, 0xdc00],
          ]) {
            await _reject(_utf16(units, endian), format, 'UTF-16');
          }
        }
      },
    );

    test('$format rejects disguised document and archive signatures', () async {
      for (final signature in [
        '%PDF-1.7',
        'PK\x03\x04',
        'PK\x05\x06',
        'PK\x07\x08',
        'GIF89a',
      ]) {
        await _reject(utf8.encode('$signature private'), format);
        await _reject(utf8.encode('\ufeff$signature private'), format);
        await _reject(
          _utf16('$signature private'.codeUnits, Endian.big),
          format,
        );
      }
      expect(
        await extract(utf8.encode('本文中の%PDF-とPK'), format),
        '本文中の%PDF-とPK',
      );
    });
  }

  test(
    'only the exact extension is accepted and errors contain no source',
    () async {
      for (final format in [
        'PDF',
        '.txt',
        'doc',
        'xlsm',
        'private/file.txt',
        '',
      ]) {
        await _reject(utf8.encode('private'), format, '形式');
      }
      for (final format in ['pdf', 'docx', 'pptx', 'xlsx']) {
        await _reject(utf8.encode('private'), format);
      }
      await _reject(utf8.encode(' \n\x00'), 'txt', '文字');
    },
  );

  test('5 MiB is accepted and the next byte fails before parsing', () async {
    const limit = 5 * 1024 * 1024;
    final bytes = Uint8List(limit + 1)..[limit - 1] = 65;
    expect(await extract(Uint8List.sublistView(bytes, 0, limit), 'txt'), 'A');
    await _reject(bytes, 'txt', '5 MiB');
    await _reject(bytes, 'pdf', '5 MiB');
  });

  test('an expired parser deadline returns a safe error', () async {
    // Trigger the deadline before the isolate can reply, without a slow input.
    await runZoned(
      () => _reject(_zip(_docx()), 'docx', '時間'),
      zoneSpecification: ZoneSpecification(
        createTimer: (self, parent, zone, delay, callback) {
          final timer = parent.createTimer(zone, delay, callback);
          if (delay == const Duration(seconds: 8)) {
            timer.cancel();
            parent.scheduleMicrotask(zone, callback);
          }
          return timer;
        },
      ),
    );
    expect(await extract(utf8.encode('次'), 'txt'), '次');
  });

  test(
    'the 30,000 limit counts normalized UTF-16 units without truncation',
    () async {
      final text = '😀' * 14999;
      expect(await extract(utf8.encode('$text\r\n字'), 'txt'), '$text\n字');
      await _reject(utf8.encode('$text\r\n字a'), 'md', '30,000');
      await _reject(
        _utf16('$text\r\n字a'.codeUnits, Endian.little),
        'csv',
        '30,000',
      );
    },
  );

  test(
    'PDF reads pages in order, including Unicode, without document information',
    () async {
      final bytes = _pdf(['BT /F 12 Tf (Test) Tj ET', 'BT /F 12 Tf (A) Tj ET']);
      expect(await extract(bytes, 'pdf'), 'Test\n学');
    },
  );

  const flate = CosName('FlateDecode');
  const ascii85 = CosName('ASCII85Decode');
  const dct = CosName('DCTDecode');
  const textPage = 'BT /F 12 Tf (A) Tj ET';
  CosStream grayImage(
    Uint8List compressed, {
    int width = 1,
    int height = 1,
    Map<String, CosObject> options = const {},
  }) => _pdfStream(compressed, flate, {
    'Type': const CosName('XObject'),
    'Subtype': const CosName('Image'),
    'Width': CosInteger(width),
    'Height': CosInteger(height),
    'ColorSpace': const CosName('DeviceGray'),
    'BitsPerComponent': const CosInteger(8),
    ...options,
  });

  void calendarRejects(Uint8List bytes) {
    expect(
      () => checkAcademicCalendarPdfLimits(bytes, maxInputBytes: bytes.length),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          'Unsupported calendar PDF stream',
        ),
      ),
    );
  }

  test(
    'PDF connector reads text alongside over 64 MiB of Flate images',
    () async {
      final data = const ZLibEncoder().encodeBytes(Uint8List(4096 * 4097));
      final image = grayImage(data, width: 4096, height: 4097);
      final bytes = _pdf(
        ['q /I0 Do /I1 Do /I2 Do /I3 Do Q $textPage'],
        images: List.filled(4, image),
        indirectImages: true,
      );
      expect(
        () =>
            checkAcademicCalendarPdfLimits(bytes, maxInputBytes: bytes.length),
        throwsFormatException,
      );
      final original = Uint8List.fromList(bytes);
      final checked = checkConnectorAttachmentPdfLimits(
        bytes,
        maxInputBytes: bytes.length,
      );
      expect(bytes, original);
      expect(checked.length, bytes.length);
      expect(CosDocument.open(checked).getObject(1, 0), CosNull.instance);
      expect(await extract(bytes, 'pdf'), '学');
      await _reject(
        _pdf([textPage], images: [image], shareContents: true),
        'pdf',
        '上限',
      );
      // The image-only validation work also has a document-wide bound.
      final oversized = _pdf([textPage], images: List.filled(16, image));
      expect(
        () => checkConnectorAttachmentPdfLimits(
          oversized,
          maxInputBytes: oversized.length,
        ),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            'Calendar PDF exceeds processing limits',
          ),
        ),
      );
    },
  );

  test(
    'PDF connector accepts default prediction with XRef Predictor 12',
    () async {
      CosStream image(int columns) => grayImage(
        const ZLibEncoder().encodeBytes(ascii.encode('abc')),
        width: 3,
        options: {
          'DecodeParms': CosDictionary({
            'Columns': CosInteger(columns),
            'Colors': const CosInteger(1),
            'BitsPerComponent': const CosInteger(8),
          }),
        },
      );
      final bytes = _predictXref(
        _pdf(
          ['q /I0 Do /I1 Do Q $textPage'],
          images: [image(1), image(3)],
          objectStreams: true,
        ),
      );
      calendarRejects(bytes);
      checkConnectorAttachmentPdfLimits(bytes, maxInputBytes: bytes.length);
      expect(await extract(bytes, 'pdf'), '学');
    },
  );

  test('PDF connector allows a Flate image with PNG prediction', () async {
    final image = grayImage(
      const ZLibEncoder().encodeBytes(Uint8List.fromList([2, 42])),
      options: {
        'DecodeParms': CosDictionary({
          'Predictor': const CosInteger(15),
          'Colors': const CosInteger(1),
          'Columns': const CosInteger(1),
          'BitsPerComponent': const CosInteger(8),
        }),
      },
    );
    final bytes = _pdf(['q /I0 Do Q $textPage'], images: [image]);
    calendarRejects(bytes);
    checkConnectorAttachmentPdfLimits(bytes, maxInputBytes: bytes.length);
    expect(await extract(bytes, 'pdf'), '学');
  });

  test('PDF connector bounds dual-use images even in object streams', () async {
    final range = ascii.encode(
      'beginbfrange\n<0000> <FFFF> <0001>\nendbfrange',
    );
    final image = grayImage(
      const ZLibEncoder().encodeBytes(range),
      width: range.length,
      options: {
        'DecodeParms': CosDictionary({'Predictor': const CosInteger(1)}),
      },
    );
    for (final compressed in [false, true]) {
      final bytes = _pdf(
        ['q /I0 Do Q $textPage'],
        images: [image],
        shareCMap: true,
        objectStreams: compressed,
        indirectImages: compressed,
      );
      // One mapping from the original CMap and 65,536 from the image.
      expect(
        () => checkConnectorAttachmentPdfLimits(
          bytes,
          maxInputBytes: bytes.length,
        ),
        throwsFormatException,
      );
      await _reject(bytes, 'pdf');
    }
  });

  test(
    'PDF connector keeps shared image text and counts its operands',
    () async {
      Uint8List shared(String text) {
        final content = ascii.encode(text);
        final image = grayImage(
          const ZLibEncoder().encodeBytes(content),
          width: content.length,
        );
        return _pdf(
          [textPage],
          images: [image],
          shareContents: true,
          objectStreams: true,
        );
      }

      expect(await extract(shared('BT /F 12 Tf (B) Tj ET'), 'pdf'), 'B');
      await _reject(shared('$textPage ${'1 ' * 1025}Tj'), 'pdf');
    },
  );

  test(
    'PDF connector rejects damaged, encrypted or unsupported images',
    () async {
      final data = const ZLibEncoder().encodeBytes(ascii.encode('x'));
      final corrupted = Uint8List.fromList(data);
      corrupted.last ^= 1;
      final predictor = CosDictionary({'Predictor': const CosInteger(1)});
      for (final (index, image) in [
        grayImage(corrupted),
        grayImage(Uint8List.sublistView(data, 0, data.length - 2)),
        grayImage(data, height: 2),
        grayImage(data, height: 65536, width: 65536),
        grayImage(data, options: {'Encrypt': CosDictionary()}),
        grayImage(data, options: {'Length': const CosInteger(1)}),
        grayImage(data, options: {'DecodeParms': predictor, 'DP': predictor}),
        grayImage(
          data,
          options: {
            'DecodeParms': CosArray([predictor]),
          },
        ),
        for (final values in [
          {'Unknown': const CosInteger(1)},
          {'Predictor': const CosInteger(9)},
          {'Predictor': const CosName('1')},
          {'Columns': const CosInteger(0)},
          {'Columns': const CosInteger(1 << 55)},
          {'Colors': const CosInteger(3)},
          {'BitsPerComponent': const CosInteger(0)},
        ])
          grayImage(data, options: {'DecodeParms': CosDictionary(values)}),
        grayImage(
          const ZLibEncoder().encodeBytes(Uint8List.fromList([0, 42, 5, 42])),
          height: 2,
          options: {
            'DP': CosDictionary({'Predictor': const CosInteger(15)}),
          },
        ),
      ].indexed) {
        final bytes = _pdf(['q /I0 Do Q $textPage'], images: [image]);
        expect(
          () => checkConnectorAttachmentPdfLimits(
            bytes,
            maxInputBytes: bytes.length,
          ),
          throwsA(isA<Exception>()),
          reason: 'Invalid image $index',
        );
        await _reject(bytes, 'pdf');
      }
    },
  );

  test(
    'PDF connector counts image streams even when discarding pixels',
    () async {
      final data = const ZLibEncoder().encodeBytes(ascii.encode('x'));
      // Three ordinary streams accompany the extra images.
      expect(
        await extract(
          _pdf([textPage], images: List.filled(997, grayImage(data))),
          'pdf',
        ),
        '学',
      );
      await _reject(
        _pdf([textPage], images: List.filled(998, grayImage(data))),
        'pdf',
      );
    },
  );

  for (final filters in [
    CosArray([flate]),
    CosArray([ascii85, flate]),
  ]) {
    test('PDF accepts $filters for connector text and CMaps only', () async {
      final bytes = _pdf([textPage], textFilter: filters);
      calendarRejects(bytes);
      expect(await extract(bytes, 'pdf'), '学');
    });
  }

  for (final filter in [
    dct,
    CosArray([dct]),
    CosArray([ascii85, dct]),
  ]) {
    test(
      'PDF skips a JPEG with $filter while extracting connector text',
      () async {
        final bytes = _pdf(['q /Image Do Q $textPage'], imageFilter: filter);
        calendarRejects(bytes);
        expect(await extract(bytes, 'pdf'), '学');
        await _reject(
          _pdf(['q /Image Do Q'], imageFilter: filter),
          'pdf',
          '文字',
        );
      },
    );

    test('PDF includes $filter images in the document CMap limit', () async {
      final image = img.Image(width: 1, height: 1);
      image.exif.imageIfd.imageDescription =
          '1 beginbfchar\n<01> <0041>\nendbfchar';
      final jpeg = _pdfStream(img.encodeJpg(image), filter, {
        'Type': const CosName('XObject'),
        'Subtype': const CosName('Image'),
      });
      // The font and the JPEG description contribute one mapping each.
      Uint8List fixture(String last) {
        final range = ascii.encode(
          '1 beginbfrange\n<0000> <$last> <0000>\nendbfrange',
        );
        return _pdf(
          [textPage],
          extra: [
            jpeg,
            _pdfStream(const ZLibEncoder().encodeBytes(range), flate),
          ],
        );
      }

      final atLimit = fixture('FFFD'); // 65,534 + 2
      calendarRejects(atLimit);
      expect(await extract(atLimit, 'pdf'), '学');
      final overLimit = fixture('FFFE'); // 65,535 + 2
      expect(
        () => checkConnectorAttachmentPdfLimits(
          overLimit,
          maxInputBytes: overLimit.length,
        ),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            'Calendar PDF exceeds processing limits',
          ),
        ),
      );
      await _reject(overLimit, 'pdf');
    });
  }

  test(
    'PDF rejects unapproved filters and parameters even if unused',
    () async {
      final data = const ZLibEncoder().encodeBytes(ascii.encode('private'));
      final jpeg = img.encodeJpg(img.Image(width: 1, height: 1));
      final malformed = _pdfStream(data, CosArray([ascii85, flate]));
      malformed.rawBytes.last = 0x21; // Change the ASCII85 terminator to ~!
      for (final extra in [
        malformed,
        for (final filter in [
          CosArray([]),
          CosArray([flate, flate]),
          CosArray([flate, ascii85]),
          CosArray([ascii85, flate, dct]),
          CosArray([const CosName('Unknown')]),
          CosArray([CosNull.instance, flate]),
          CosArray([ascii85]),
        ])
          _pdfStream(data, filter),
        _pdfStream(jpeg, dct),
        _pdfStream(Uint8List.sublistView(jpeg, 0, jpeg.length - 2), dct, {
          'Subtype': const CosName('Image'),
        }),
        _pdfStream(jpeg, CosArray([ascii85, dct]), {
          'Subtype': const CosName('Form'),
        }),
        _pdfStream(jpeg, dct, {
          'Subtype': const CosName('Image'),
          'Type': const CosName('ObjStm'),
        }),
        _pdfStream(jpeg, dct, {
          'Subtype': const CosName('Image'),
          'DP': CosDictionary(),
        }),
        _pdfStream(data, CosArray([flate]), {'DecodeParms': CosDictionary()}),
        _pdfStream(data, CosArray([ascii85, flate]), {
          'Encrypt': CosDictionary(),
        }),
      ]) {
        await _reject(_pdf([textPage], extra: [extra]), 'pdf');
      }
    },
  );

  test(
    'PDF array filters preserve operand, CMap and cumulative expansion limits',
    () async {
      final filters = CosArray([ascii85, flate]);
      await _reject(
        _pdf(['$textPage ${'1 ' * 1025}Tj'], textFilter: filters),
        'pdf',
      );
      final cmap = _pdfStream(
        const ZLibEncoder().encodeBytes(
          ascii.encode('beginbfrange\n<0000> <FFFFFF> <0001>\nendbfrange'),
        ),
        filters,
      );
      final compressed = const ZLibEncoder().encodeBytes(
        Uint8List(33 * 1024 * 1024),
      );
      for (final extra in [
        [cmap],
        [
          _pdfStream(compressed, CosArray([flate])),
          _pdfStream(compressed, filters),
        ],
      ]) {
        final bytes = _pdf([textPage], extra: extra);
        expect(
          () => checkConnectorAttachmentPdfLimits(
            bytes,
            maxInputBytes: bytes.length,
          ),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'message',
              'Calendar PDF exceeds processing limits',
            ),
          ),
        );
        await _reject(bytes, 'pdf');
      }
    },
  );

  test('PDF rejects image-only, truncated, recovered and encrypted inputs', () async {
    await _reject(_pdf(['q /Image Do Q']), 'pdf', '文字');
    final bytes = _pdf(['BT /F 12 Tf (Test) Tj ET']);
    await _reject(Uint8List.sublistView(bytes, 0, bytes.length - 6), 'pdf');
    final source = latin1.decode(bytes);
    final recovered = source.replaceFirst(
      RegExp(r'startxref\s+\d+'),
      'startxref\n0',
    );
    expect(recovered, isNot(source));
    await _reject(latin1.encode(recovered), 'pdf');
    // The preflight must reject an encryption marker before trying a password.
    final encrypted = source.replaceFirst('/Size', '/Encrypt 1 0 R /Size');
    expect(encrypted, isNot(source));
    await _reject(latin1.encode(encrypted), 'pdf');
  });

  test(
    'PDF applies operand limits even on a page containing valid text',
    () async {
      await _reject(_pdf(['BT /F 12 Tf (Test) Tj ${'1 ' * 1025}Tj ET']), 'pdf');
    },
  );

  test(
    'PDF rejects too many pages instead of returning a partial document',
    () async {
      await _reject(
        _pdf(List.filled(201, 'BT /F 12 Tf (Test) Tj ET')),
        'pdf',
        '上限',
      );
    },
  );

  test('DOCX keeps body runs, line breaks and table cells only', () async {
    final bytes = _zip({
      _manifest: _types('/word/document.xml', _wordMime),
      'word/document.xml': _word('''
        <w:p>
          <w:r><w:t>見出し&amp;</w:t></w:r>
          <w:hyperlink><w:r><w:t>本文</w:t><w:br/><w:t>次</w:t></w:r></w:hyperlink>
          <w:r><w:instrText>private</w:instrText></w:r>
          <w:r><w:rPr><w:vanish/></w:rPr><w:t>private</w:t></w:r>
          <w:del><w:r><w:t>private</w:t></w:r></w:del>
        </w:p>
        <w:tbl><w:tr><w:tc><w:p><w:r><w:t>表</w:t></w:r></w:p></w:tc></w:tr></w:tbl>
      '''),
      'docProps/core.xml': '<author>private</author>',
      'word/comments.xml': '<w:t>private</w:t>',
      'word/footnotes.xml': '<w:t>private</w:t>',
      'word/header1.xml': '<w:t>private</w:t>',
    });
    expect(await extract(bytes, 'docx'), '見出し&本文\n次\n表');
    await _reject(bytes, 'xlsx');
  });

  test(
    'PPTX uses presentation order and excludes notes, hidden and orphan slides',
    () async {
      final bytes = _zip(_slides());
      expect(await extract(bytes, 'pptx'), '先頭\n末尾');
    },
  );

  test('PPTX rejects external targets, paths outside slides and missing relationships', () async {
    for (final target in [
      'https://private.invalid/slide3.xml',
      'slides/../notesSlides/notesSlide1.xml',
      'slides/slide3.xml" TargetMode="External',
      'slides/slide99.xml',
    ]) {
      await _reject(_zip(_slides(firstTarget: target)), 'pptx');
    }
    await _reject(
      _zip(_slides()..remove('ppt/_rels/presentation.xml.rels')),
      'pptx',
    );
  });

  test('XLSX resolves visible cells in workbook order and reads only cached results', () async {
    final bytes = _zip(
      _book('''
      <row r="1">
        <c r="A1" t="s"><v>1</v></c>
        <c r="B1" t="s"><v>0</v></c>
        <c r="C1" t="inlineStr"><is><t>次</t></is></c>
        <c r="D1"><f>private()</f><v>42</v></c>
        <c r="E1"><f>private()</f></c>
        <c r="F1" t="s"><v>0</v></c>
        <c r="AA1" t="s"><v>0</v></c>
      </row>
      <row r="2" hidden="true"><c r="A2" t="s"><v>0</v></c></row>
      <row r="3"><c t="b"><v>1</v></c></row>
      <row r="4" ht="0.0"><c r="A4" t="s"><v>0</v></c></row>
    '''),
    );
    expect(await extract(bytes, 'xlsx'), '表題 次 42\nTRUE\n末尾');
  });

  test(
    'XLSX rejects a missing shared string and excessive reused text',
    () async {
      await _reject(_zip(_book('<row><c t="s"><v>9</v></c></row>')), 'xlsx');
      final cells = [
        'A1',
        'C1',
        'D1',
      ].map((r) => '<c r="$r" t="s"><v>1</v></c>').join();
      final parts = _book('<row>$cells</row>');
      parts['xl/sharedStrings.xml'] =
          '<sst><si/><si><t>${'字' * 10000}</t></si></sst>';
      await _reject(_zip(parts), 'xlsx', '30,000');
    },
  );

  test(
    'OOXML rejects DTDs, malformed or deep XML, traversal and encryption',
    () async {
      for (final xml in [
        '<!DOCTYPE document SYSTEM "file:///private">$document',
        '<w:document>private',
        _word('${'<w:p>' * 65}private${'</w:p>' * 65}'),
      ]) {
        await _reject(_zip(_docx()..['word/document.xml'] = xml), 'docx');
      }
      await _reject(_zip({..._docx(), '../private': ''}), 'docx');
      await _reject(_zip(_docx(), encrypted: true), 'docx');
    },
  );

  test('OOXML requires a ZIP local header at byte zero', () async {
    final zip = _zip(_docx());
    expect(await extract(zip, 'docx'), '本文');
    await _reject(
      Uint8List.fromList([...ascii.encode('prefix'), ...zip]),
      'docx',
    );
  });

  for (final (format, parts, path, mainType, macroType) in [
    ('docx', _docx(), '/word/document.xml', _wordMime, 'word.document'),
    (
      'pptx',
      _slides(),
      '/ppt/presentation.xml',
      _slideMime,
      'powerpoint.presentation',
    ),
    ('xlsx', _book(''), '/xl/workbook.xml', _bookMime, 'excel.sheet'),
  ]) {
    test(
      '$format requires exactly one matching main part and content type',
      () async {
        await _reject(_zip({...parts}..remove(_manifest)), format);
        for (final manifest in [
          _types('/private.xml', mainType),
          _types(path, format == 'docx' ? _slideMime : _wordMime),
          _types(path, 'application/xml'),
          _types(path, mainType).replaceFirst(_typesNamespace, 'urn:private'),
          _types(
            path,
            mainType,
            extra: '<Override PartName="$path" ContentType="$mainType"/>',
          ),
          _types(
            path,
            mainType,
            extra:
                '<Override PartName="/private.xml" ContentType="$_bookMime"/>',
          ),
        ]) {
          await _reject(_zip({...parts, _manifest: manifest}), format);
        }
      },
    );
    test('$format rejects macro-enabled types and VBA parts', () async {
      final macro = 'application/vnd.ms-$macroType.macroEnabled.main+xml';
      await _reject(_zip({...parts, _manifest: _types(path, macro)}), format);
      final withVba = _types(
        path,
        mainType,
        extra: '<Default Extension="bin" ContentType="application/vnd.ms-office.vbaProject"/>',
      );
      await _reject(_zip({...parts, _manifest: withVba}), format);
      final folder = path.split('/')[1];
      await _reject(
        _zip({...parts, '$folder/vbaProject.bin': 'private'}),
        format,
      );
    });
  }

  test('OOXML keeps ordinary binary members out of the text', () async {
    for (final method in [CompressionType.none, CompressionType.deflate]) {
      final bytes = Uint8List(100000)
        ..setAll(0, ascii.encode('private PK\x03\x04'));
      final file = ArchiveFile.bytes('word/media/private.bin', bytes)
        ..compression = method;
      expect(await extract(_zip(_docx(), extra: file), 'docx'), '本文');
    }
  });

  test(
    'OOXML rejects nested archives including renamed and compressed members',
    () async {
      final nested = _zip(_docx());
      for (final name in [
        'word/embeddings/private.ZIP',
        'word/embeddings/private.xlsx',
        'word/media/private.bin',
      ]) {
        for (final method in [CompressionType.none, CompressionType.deflate]) {
          final file = ArchiveFile.bytes(name, nested)..compression = method;
          await _reject(_zip(_docx(), extra: file), 'docx');
        }
      }
      await _reject(_zip({..._docx(), 'unused.zip': 'private'}), 'docx');
      await _reject(
        _zip({
          ..._docx(),
          _manifest: _types(
            '/word/document.xml',
            _wordMime,
            extra: '<Override PartName="/private.bin" ContentType="application/zip"/>',
          ),
        }),
        'docx',
      );
    },
  );

  test(
    'ZIP checks member count and expanded sizes even on unselected members',
    () async {
      final many = _zip({
        ..._docx(),
        for (var i = 0; i < 1024; i++) 'ignore/$i': '',
      });
      await _reject(many, 'docx', '上限');
      final big = _zip({..._docx(), 'unused': 'x' * (8 * 1024 * 1024 + 1)});
      expect(big.length, lessThan(5 * 1024 * 1024));
      await _reject(big, 'docx', '上限');
      final total = _zip({
        ..._docx(),
        for (var i = 0; i < 3; i++) 'unused/$i': '',
      });
      _editHeaders(total, (data, offset) {
        data.setUint32(offset + 24, 8 * 1024 * 1024, Endian.little);
      });
      await _reject(total, 'docx', '上限');
    },
  );

  for (final (field, name) in [
    (24, 'understated deflate size'),
    (16, 'bad CRC'),
  ]) {
    test('ZIP rejects $name without leaking paths', () async {
      final bytes = _zip(_docx());
      _editHeaders(bytes, (data, offset) {
        data.setUint32(offset + field, 1, Endian.little);
      }, only: 'word/document.xml');
      await _reject(bytes, 'docx');
    });
  }
}

Future<void> _reject(Uint8List bytes, String format, [String? message]) async {
  await expectLater(
    extractConnectorAttachmentText(bytes, format),
    throwsA(
      isA<FormatException>()
          .having((e) => e.source, 'source', isNull)
          .having((e) => e.offset, 'offset', isNull)
          .having(
            (e) => e.message,
            'safe Japanese message',
            allOf([
              matches(RegExp('[ぁ-んァ-ヶ一-龠]')),
              isNot(contains('private')),
              isNot(contains('word/')),
              isNot(contains('ppt/')),
              if (message != null) contains(message),
            ]),
          ),
    ),
  );
}

Uint8List _utf16(List<int> units, Endian endian) {
  final data = ByteData((units.length + 1) * 2)..setUint16(0, 0xfeff, endian);
  for (final (index, unit) in units.indexed) {
    data.setUint16((index + 1) * 2, unit, endian);
  }
  return data.buffer.asUint8List();
}

const _manifest = '[Content_Types].xml';
const _typesNamespace =
    'http://schemas.openxmlformats.org/package/2006/content-types';
const _wordMime =
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml';
const _slideMime =
    'application/vnd.openxmlformats-officedocument.presentationml.presentation.main+xml';
const _bookMime =
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml';

String _types(String part, String type, {String extra = ''}) =>
    '''
  <Types xmlns="$_typesNamespace">
    <Default Extension="xml" ContentType="application/xml"/>
    <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
    <Override PartName="$part" ContentType="$type"/>
    $extra
  </Types>''';

Map<String, String> _docx() => {
  _manifest: _types('/word/document.xml', _wordMime),
  'word/document.xml': document,
};

Uint8List _zip(
  Map<String, String> parts, {
  bool encrypted = false,
  ArchiveFile? extra,
}) {
  final archive = Archive();
  parts.forEach(
    (name, value) => archive.addFile(ArchiveFile.string(name, value)),
  );
  if (extra != null) archive.addFile(extra);
  return ZipEncoder(password: encrypted ? 'fixture' : null)
      .encodeBytes(archive);
}

void _editHeaders(
  Uint8List zip,
  void Function(ByteData, int) edit, {
  String? only,
}) {
  final data = ByteData.sublistView(zip);
  final directory = ZipDirectory()..read(InputMemoryStream(zip));
  var offset = directory.centralDirectoryOffset;
  for (final entry in directory.fileHeaders) {
    expect(data.getUint32(offset, Endian.little), ZipFileHeader.signature);
    if (only == null || entry.filename == only) edit(data, offset);
    offset += 46 + entry.filename.length + (entry.extraField?.length ?? 0);
  }
}

String _word(String body) =>
    '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
    '<w:body>$body</w:body></w:document>';
final document = _word('<w:p><w:r><w:t>本文</w:t></w:r></w:p>');

Map<String, String> _slides({String firstTarget = 'slides/slide3.xml'}) {
  String slide(String text, {String show = '1'}) =>
      '''
    <p:sld xmlns:p="urn:p" xmlns:a="urn:a" show="$show">
      <p:cSld><p:spTree>
        <p:sp><p:txBody><a:p><a:r><a:t>$text</a:t></a:r></a:p></p:txBody></p:sp>
        <p:sp>
          <p:nvSpPr><p:cNvPr hidden="1"/></p:nvSpPr>
          <p:txBody><a:p><a:r><a:t>private</a:t></a:r></a:p></p:txBody>
        </p:sp>
      </p:spTree></p:cSld>
    </p:sld>''';
  return {
    _manifest: _types('/ppt/presentation.xml', _slideMime),
    'ppt/presentation.xml': '''
      <p:presentation xmlns:p="urn:p" xmlns:r="urn:r"><p:sldIdLst>
        <p:sldId id="256" r:id="a"/><p:sldId id="257" r:id="b"/>
        <p:sldId id="258" r:id="c"/>
      </p:sldIdLst></p:presentation>''',
    'ppt/_rels/presentation.xml.rels':
        '''
      <Relationships>
        <Relationship Id="b" Target="slides/slide2.xml"/>
        <Relationship Id="c" Target="/ppt/slides/slide1.xml"/>
        <Relationship Id="a" Target="$firstTarget"/>
      </Relationships>''',
    'ppt/slides/slide1.xml': slide('末尾'),
    'ppt/slides/slide2.xml': slide('private', show: 'false'),
    'ppt/slides/slide3.xml': slide('先頭'),
    'ppt/slides/slide4.xml': slide('private'),
    'ppt/notesSlides/notesSlide1.xml': slide('private'),
  };
}

Map<String, String> _book(String rows) => {
  _manifest: _types('/xl/workbook.xml', _bookMime),
  'xl/workbook.xml': '''
    <workbook xmlns:r="urn:r"><sheets>
      <sheet name="private" r:id="b"/><sheet r:id="c" state="hidden"/>
      <sheet r:id="d" state="veryHidden"/><sheet r:id="a" state="visible"/>
    </sheets></workbook>''',
  'xl/_rels/workbook.xml.rels': '''
    <Relationships>
      <Relationship Id="a" Target="worksheets/sheet1.xml"/>
      <Relationship Id="b" Target="/xl/worksheets/sheet2.xml"/>
      <Relationship Id="c" Target="worksheets/sheet3.xml"/>
      <Relationship Id="d" Target="worksheets/sheet4.xml"/>
    </Relationships>''',
  'xl/sharedStrings.xml': '''
    <sst>
      <si><t>private</t></si>
      <si><r><t>表</t></r><r><t>題</t></r><rPh><t>private</t></rPh></si>
    </sst>''',
  'xl/worksheets/sheet1.xml': '''
    <worksheet><sheetData><row><c t="str"><v>末尾</v></c></row></sheetData></worksheet>''',
  'xl/worksheets/sheet2.xml':
      '''
    <worksheet>
      <cols>
        <col min="2" max="2" hidden="1"/><col min="27" max="27" hidden="true"/>
        <col min="6" max="6" width="0"/>
      </cols>
      <sheetData>$rows</sheetData>
    </worksheet>''',
  for (var i = 3; i <= 5; i++) 'xl/worksheets/sheet$i.xml': '<worksheet><sheetData><row><c t="str"><v>private</v></c></row></sheetData></worksheet>',
  'xl/comments1.xml': '<t>private</t>',
};

Uint8List _ascii85(Uint8List data) {
  final encoded = BytesBuilder();
  for (var start = 0; start < data.length; start += 4) {
    final count = (data.length - start).clamp(1, 4);
    var value = 0;
    for (var i = 0; i < 4; i++) {
      value = (value << 8) | (i < count ? data[start + i] : 0);
    }
    final digits = Uint8List(5);
    for (var i = 4; i >= 0; i--) {
      digits[i] = 33 + value % 85;
      value ~/= 85;
    }
    encoded.add(digits.take(count + 1).toList());
  }
  encoded.add(ascii.encode('~>'));
  return encoded.takeBytes();
}

CosStream _pdfStream(
  Uint8List data,
  CosObject filter, [
  Map<String, CosObject>? extra,
]) {
  final encoded =
      filter is CosArray &&
          filter.items.firstOrNull == const CosName('ASCII85Decode')
      ? _ascii85(data)
      : data;
  return CosStream(
    CosDictionary({
      'Length': CosInteger(encoded.length),
      'Filter': filter,
      ...?extra,
    }),
    encoded,
  );
}

Uint8List _pdf(
  List<String> content, {
  CosObject textFilter = const CosName('FlateDecode'),
  CosObject? imageFilter,
  List<CosStream> images = const [],
  bool shareCMap = false,
  bool shareContents = false,
  bool indirectImages = false,
  bool objectStreams = false,
  List<CosStream> extra = const [],
}) {
  final doc = CosDocumentBuilder();
  CosReference stream(String data) {
    final compressed = const ZLibEncoder().encodeBytes(ascii.encode(data));
    return doc.add(_pdfStream(compressed, textFilter));
  }

  final imageRefs = [for (final stream in images) doc.add(stream)];
  final cmap = stream('1 beginbfchar\n<41> <5b66>\nendbfchar');
  final font = doc.add(
    CosDictionary({
      'Type': const CosName('Font'),
      'Subtype': const CosName('Type1'),
      'BaseFont': const CosName('Helvetica'),
      'ToUnicode': shareCMap ? imageRefs.first : cmap,
    }),
  );
  final image = doc.add(
    _pdfStream(
      imageFilter == null
          ? const ZLibEncoder().encodeBytes(ascii.encode('x'))
          : img.encodeJpg(img.Image(width: 1, height: 1)),
      imageFilter ?? const CosName('FlateDecode'),
      {
        'Type': const CosName('XObject'),
        'Subtype': const CosName('Image'),
        'Width': const CosInteger(1),
        'Height': const CosInteger(1),
        'ColorSpace': CosName(imageFilter == null ? 'DeviceGray' : 'DeviceRGB'),
        'BitsPerComponent': const CosInteger(8),
      },
    ),
  );
  final xObjects = CosDictionary({
    'Image': image,
    for (var i = 0; i < imageRefs.length; i++) 'I$i': imageRefs[i],
  });
  for (final object in extra) {
    doc.add(object);
  }
  final pages = CosDictionary({
    'Type': const CosName('Pages'),
    'Count': CosInteger(content.length),
  });
  final parent = doc.add(pages);
  pages['Kids'] = CosArray([
    for (final page in content)
      doc.add(
        CosDictionary({
          'Type': const CosName('Page'),
          'Parent': parent,
          'MediaBox': CosArray(const [
            CosInteger(0),
            CosInteger(0),
            CosInteger(595),
            CosInteger(842),
          ]),
          'Resources': CosDictionary({
            'Font': CosDictionary({'F': font}),
            'XObject': indirectImages ? doc.add(xObjects) : xObjects,
          }),
          'Contents': shareContents
              ? CosArray([imageRefs.first])
              : stream(page),
        }),
      ),
  ]);
  final root = doc.add(
    CosDictionary({'Type': const CosName('Catalog'), 'Pages': parent}),
  );
  return doc.build(
    root: root,
    objectStreams: objectStreams,
    info: doc.add(
      CosDictionary({'Author': CosString(ascii.encode('private'))}),
    ),
  );
}

Uint8List _predictXref(Uint8List bytes) {
  final offset = CosXrefReader(bytes).findStartXref();
  final indirect = CosParser(bytes, offset: offset).parseIndirectObject();
  final stream = indirect.object as CosStream;
  final rows = decodeStream(stream);
  const width = 7; // CosDocumentBuilder writes /W [1 4 2].
  final predicted = BytesBuilder();
  for (var i = 0; i < rows.length; i += width) {
    predicted.addByte(2);
    for (var j = i; j < i + width; j++) {
      predicted.addByte((rows[j] - (i == 0 ? 0 : rows[j - width])) & 255);
    }
  }
  final data = const ZLibEncoder().encodeBytes(predicted.takeBytes());
  final dict = stream.dictionary
    ..['Length'] = CosInteger(data.length)
    ..['DecodeParms'] = CosDictionary({
      'Predictor': const CosInteger(12),
      'Columns': const CosInteger(width),
    });
  final out = BytesBuilder()..add(Uint8List.sublistView(bytes, 0, offset));
  CosSerializer(out).writeIndirectObject(
    CosIndirectObject(indirect.objectNumber, 0, CosStream(dict, data)),
  );
  out.add(ascii.encode('startxref\n$offset\n%%EOF\n'));
  return out.takeBytes();
}
