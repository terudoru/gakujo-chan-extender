import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:pdf_cos/pdf_cos.dart';
import 'package:pdf_document/pdf_document.dart';
import 'package:pdf_graphics/pdf_graphics.dart';
import 'package:xml/xml.dart';
import 'package:xml/xml_events.dart';

import 'gakujo_academic_calendar_pdf_limits.dart';

part 'gakujo_connector_attachment_text_office.dart';

const _maxBytes = 5 * 1024 * 1024;
const _maxText = 30000;
const _formats = {'txt', 'md', 'csv', 'pdf', 'docx', 'pptx', 'xlsx'};

enum _Failure {
  invalid('ファイルを読み取れません。形式や破損、暗号化の有無を確認してください。'),
  encoding('UTF-8またはBOM付きUTF-16のファイルを選んでください。'),
  empty('読み取れる文字がありません。画像の文字は読み取れません。'),
  tooLong('抽出した本文が30,000文字を超えています。'),
  complex('ファイルの展開サイズや構造が処理できる上限を超えています。'),
  timeout('本文の読み取りに時間がかかりすぎました。');

  const _Failure(this.message);
  final String message;
}

/// Reads local attachment bytes. [format] is the lowercase extension without
/// a dot. Returns plain text with LF line breaks and no other C0/C1 controls.
///
/// * txt, md, csv: strict UTF-8 or BOM-marked UTF-16LE/BE, keeping delimiters.
/// * pdf: text from raw or Flate streams, skipping image-only XObjects.
/// * docx: body paragraphs and tables.
/// * pptx: visible slides in presentation order, excluding speaker notes.
/// * xlsx: visible cells in workbook order, using stored values and cached
///   results without applying number formats or evaluating formulas.
///
/// Extraction may differ from the rendered document. Review before sharing.
/// Throws a user-facing [FormatException] on empty, unsupported or excessive
/// input (5 MiB, 8 seconds, 30,000 UTF-16 output units). Never truncates.
Future<String> extractConnectorAttachmentText(
  Uint8List bytes,
  String format,
) async {
  if (!_formats.contains(format)) {
    throw const FormatException('このファイル形式には対応していません。');
  }
  if (bytes.length > _maxBytes) {
    throw const FormatException('5 MiB以下のファイルを選んでください。');
  }

  // A timeout on Isolate.run alone would leave the parser running.
  final port = ReceivePort();
  Isolate? worker;
  try {
    worker = await Isolate.spawn(
      _extract,
      (port.sendPort, TransferableTypedData.fromList([bytes]), format),
      onExit: port.sendPort,
      onError: port.sendPort,
    );
    final result = await port.first.timeout(const Duration(seconds: 8));
    if (result is String) return result;
    throw result is _Failure ? result : _Failure.invalid;
  } on _Failure catch (failure) {
    throw FormatException(failure.message);
  } on TimeoutException {
    throw FormatException(_Failure.timeout.message);
  } catch (_) {
    throw FormatException(_Failure.invalid.message);
  } finally {
    worker?.kill(priority: Isolate.immediate);
    port.close();
  }
}

void _extract((SendPort, TransferableTypedData, String) request) {
  final (port, data, format) = request;
  try {
    final bytes = data.materialize().asUint8List();
    final output = _Text();
    switch (format) {
      case 'txt' || 'md' || 'csv':
        try {
          final text = _decodeText(bytes);
          if (_binarySignature.hasMatch(text)) throw _Failure.invalid;
          output.add(text);
        } on FormatException {
          throw _Failure.encoding;
        }
      case 'pdf':
        _readPdf(bytes, output);
      case 'docx' || 'pptx' || 'xlsx':
        _readOffice(bytes, format, output);
    }
    final text = output.buffer.toString();
    if (text.trim().isEmpty) throw _Failure.empty;
    port.send(text);
  } on _Failure catch (failure) {
    port.send(failure);
  } catch (_) {
    // Parser errors may contain file names, source snippets or local paths.
    port.send(_Failure.invalid);
  }
}

// Test before stripping controls so a ZIP header cannot turn into plain "PK".
const _zipMagic = r'PK(?:\x03\x04|\x05\x06|\x06\x06|\x07\x08)';
final _binarySignature = RegExp(
  r'^[\s\x00-\x1f]*(?:%PDF-|' + _zipMagic + r'|GIF8[79]a|Rar!\x1a\x07|\x7fELF)',
);

String _decodeText(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  final bom = bytes.length >= 2 ? data.getUint16(0) : 0;
  if (bom != 0xfeff && bom != 0xfffe) return utf8.decode(bytes);
  if (bytes.length == 2 || bytes.length.isOdd) throw _Failure.encoding;
  // The UTF-32LE signature starts with the same two bytes as UTF-16LE.
  if (data.getUint32(0) == 0xfffe0000) throw _Failure.encoding;
  final endian = bom == 0xfeff ? Endian.big : Endian.little;
  final units = Uint16List(bytes.length ~/ 2 - 1);
  var needsLow = false;
  for (var i = 0; i < units.length; i++) {
    final unit = data.getUint16(2 + i * 2, endian);
    final isLow = unit >= 0xdc00 && unit <= 0xdfff;
    if (isLow != needsLow) throw _Failure.encoding;
    needsLow = unit >= 0xd800 && unit <= 0xdbff;
    units[i] = unit;
  }
  if (needsLow) throw _Failure.encoding;
  return String.fromCharCodes(units);
}

class _Text {
  final buffer = StringBuffer();

  void add(String text, {String separator = '\n'}) {
    final start = buffer.length;
    for (var i = 0; i < text.length; i++) {
      var code = text.codeUnitAt(i);
      if (code == 13) {
        if (i + 1 < text.length && text.codeUnitAt(i + 1) == 10) i++;
        code = 10;
      } else if (code == 9) {
        code = 32;
      } else if (code == 0x2028 || code == 0x2029) {
        code = 10;
      } else if ((code < 32 && code != 10) ||
          (code >= 0x7f && code <= 0x9f) ||
          (code >= 0x202a && code <= 0x202e) ||
          (code >= 0x2066 && code <= 0x2069) ||
          code == 0xfeff) {
        continue;
      }
      if (start > 0 && buffer.length == start) buffer.write(separator);
      buffer.writeCharCode(code);
      if (buffer.length > _maxText) throw _Failure.tooLong;
    }
  }
}

void _readPdf(Uint8List bytes, _Text output) {
  if (bytes.length < 10 ||
      String.fromCharCodes(bytes, 0, 5) != '%PDF-' ||
      !String.fromCharCodes(
        bytes,
        bytes.length > 1024 ? bytes.length - 1024 : 0,
      ).trimRight().endsWith('%%EOF')) {
    throw _Failure.invalid;
  }
  final textInput = checkConnectorAttachmentPdfLimits(
    bytes,
    maxInputBytes: _maxBytes,
  );
  final document = PdfDocument.open(textInput);
  final cos = document.cos;
  // The reader can recover a broken cross-reference table by scanning the file.
  if (cos.isEncrypted || cos.startXref <= 0) throw _Failure.invalid;
  if (document.pageCount > 200) throw _Failure.complex;
  var remaining = 16 * 1024 * 1024;
  for (var i = 0; i < document.pageCount; i++) {
    final page = document.page(i);
    if (page.dict['Contents'] == null) continue;
    final contents = cos.resolve(page.dict['Contents']);
    // Count repeated references before contentBytes joins them into one buffer.
    for (final item in contents is CosArray ? contents.items : [contents]) {
      final stream = cos.resolve(item);
      if (stream is! CosStream) throw _Failure.invalid;
      remaining -= cos.decodeStreamData(stream).length + 1;
      if (remaining < 0) throw _Failure.complex;
    }
    checkAcademicCalendarPdfOperands(page.contentBytes());
    output.add(PdfTextExtractor.extract(document, i).text);
  }
}
