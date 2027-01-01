part of 'gakujo_connector_attachment_text.dart';

const _manifest = '[Content_Types].xml';
const _contentTypesNamespace =
    'http://schemas.openxmlformats.org/package/2006/content-types';
const _mainParts = {
  'docx': ('/word/document.xml', 'wordprocessingml.document'),
  'pptx': ('/ppt/presentation.xml', 'presentationml.presentation'),
  'xlsx': ('/xl/workbook.xml', 'spreadsheetml.sheet'),
};
final _forbiddenPart = RegExp(
  r'(^|/)(vbaproject[^/]*|vbadata\.xml|macrosheets/)|'
  r'\.(zip|doc[xm]|dot[xm]|ppt[xm]|pps[xm]|pot[xm]|xls[xmb]|xlt[xm]|xlam)$',
  caseSensitive: false,
);
final _nestedZip = RegExp('^$_zipMagic');

// Inspect the directory incrementally, before inflating any member. Read each
// selected part once, even if relationships point at it multiple times.
class _Office {
  _Office(Uint8List bytes, String format) {
    if (bytes.length < 4 ||
        ByteData.sublistView(bytes).getUint32(0, Endian.little) !=
            ZipFile.zipSignature) {
      throw _Failure.invalid;
    }
    final directory = ZipDirectory();
    var remainingInput = bytes.length;
    var remainingOutput = 24 * 1024 * 1024;
    for (final entry in directory.headers(
      InputMemoryStream(bytes),
      verify: true,
    )) {
      final name = entry.filename;
      if (_parts.length >= 1024 ||
          name.length > 512 ||
          entry.compressedSize < 0 ||
          entry.compressedSize > remainingInput ||
          entry.uncompressedSize < 0 ||
          entry.uncompressedSize > 8 * 1024 * 1024 ||
          entry.uncompressedSize > remainingOutput) {
        throw _Failure.complex;
      }
      if (entry.generalPurposeBitFlag & 1 != 0 ||
          entry.diskNumberStart != 0 ||
          name.startsWith('/') ||
          name.contains('\\') ||
          name.split('/').contains('..') ||
          _forbiddenPart.hasMatch(name) ||
          _parts.containsKey(name)) {
        throw _Failure.invalid;
      }
      remainingInput -= entry.compressedSize;
      remainingOutput -= entry.uncompressedSize;
      _parts[name] = entry;
    }
    if (_parts.isEmpty ||
        directory.numberOfThisDisk != 0 ||
        directory.totalCentralDirectoryEntries != _parts.length) {
      throw _Failure.invalid;
    }
    _checkManifest(format);
  }

  final _parts = <String, ZipFileHeader>{};

  void _checkManifest(String format) {
    final (path, kind) = _mainParts[format]!;
    final expected =
        'application/vnd.openxmlformats-officedocument.$kind.main+xml';
    final manifest = read(_manifest, 'Types');
    if (manifest.name.namespaceUri != _contentTypesNamespace) {
      throw _Failure.invalid;
    }
    var found = false;
    for (final entry in manifest.childElements) {
      if (entry.name.namespaceUri != _contentTypesNamespace ||
          !const {'Override', 'Default'}.contains(entry.name.local)) {
        throw _Failure.invalid;
      }
      final type = entry.getAttribute('ContentType')!.toLowerCase();
      final part = entry.getAttribute('PartName');
      if (type.contains('macro') ||
          type.contains('vba') ||
          type == 'application/zip' ||
          type == 'application/x-zip-compressed' ||
          (part != null && _forbiddenPart.hasMatch(part))) {
        throw _Failure.invalid;
      }
      if (part == path || type.endsWith('.main+xml')) {
        if (found ||
            entry.name.local != 'Override' ||
            part != path ||
            type != expected) {
          throw _Failure.invalid;
        }
        found = true;
      }
    }
    if (!found) throw _Failure.invalid;
  }

  void _decode(ZipFileHeader header, BytesBuilder? output) {
    final method = switch (header.compressionMethod) {
      ZipFile.zipCompressionStore => CompressionType.none,
      ZipFile.zipCompressionDeflate => CompressionType.deflate,
      _ => throw _Failure.invalid,
    };
    final file = header.file!;
    if (file.flags & 1 != 0 ||
        file.compressedSize != header.compressedSize ||
        file.uncompressedSize != header.uncompressedSize ||
        file.unsupportedMethod != null ||
        file.compressionMethod != method) {
      throw _Failure.invalid;
    }
    // archive 4.7.1 limits inflation to uncompressedSize as bytes are
    // produced. Both flags are required to reject a size or CRC mismatch.
    file
      ..verify = true
      ..throwOnError = true;
    final sink = SinkOutputStream(_PartSink(output));
    file.decompress(sink);
    sink.flush();
  }

  void checkUnusedParts() {
    for (final header in _parts.values) {
      _decode(header, null);
    }
  }

  XmlElement read(String path, String root) {
    final header = _parts.remove(path);
    if (header == null) throw _Failure.invalid;
    if (header.uncompressedSize > 4 * 1024 * 1024) throw _Failure.complex;
    final output = BytesBuilder(copy: false);
    _decode(header, output);
    final xml = utf8.decode(output.takeBytes());
    if (xml.contains('<!DOCTYPE')) throw _Failure.invalid;

    final events = <XmlEvent>[];
    var depth = 0;
    var nodes = 0;
    for (final event in parseEvents(
      xml,
      validateNesting: true,
      validateDocument: true,
      withNamespace: path == _manifest,
      validateNamespace: path == _manifest,
    )) {
      if (event is XmlStartElementEvent) {
        if (event.attributes.length > 128 || depth >= 64) {
          throw _Failure.complex;
        }
        nodes += event.attributes.length;
        if (!event.isSelfClosing) depth++;
      } else if (event is XmlEndElementEvent) {
        depth--;
      }
      if (++nodes > 100000) throw _Failure.complex;
      events.add(event);
    }
    final element = const XmlNodeDecoder()
        .convert(events)
        .whereType<XmlElement>()
        .single;
    if (element.name.local != root) throw _Failure.invalid;
    return element;
  }

  // Only internal slides and worksheets named by the main document are
  // eligible. Never resolve arbitrary paths, URLs, notes or embedded objects.
  Iterable<XmlElement> pages({required bool slides}) sync* {
    final folder = slides ? 'ppt' : 'xl';
    final root = slides ? 'presentation' : 'workbook';
    final main = read('$folder/$root.xml', root);
    final rels = read('$folder/_rels/$root.xml.rels', 'Relationships');
    final targets = <String, String>{};
    for (final rel in rels.named('Relationship')) {
      final id = rel.getAttribute('Id')!;
      if (targets.containsKey(id)) throw _Failure.invalid;
      if ((rel.getAttribute('TargetMode') ?? 'Internal') != 'Internal') {
        continue;
      }
      targets[id] = rel.getAttribute('Target')!;
    }

    final allowed = slides
        ? RegExp(r'^ppt/slides/slide[0-9]+\.xml$')
        : RegExp(r'^xl/worksheets/sheet[0-9]+\.xml$');
    final list = main.named(slides ? 'sldIdLst' : 'sheets').single;
    for (final item in list.named(slides ? 'sldId' : 'sheet')) {
      if (!slides && (item.getAttribute('state') ?? 'visible') != 'visible') {
        continue;
      }
      // p:sldId has both a numeric id and the relationship's r:id.
      final id = item.attributes
          .singleWhere((a) => a.name.local == 'id' && a.name.prefix != null)
          .value;
      final target = targets[id]!;
      final path = target.startsWith('/')
          ? target.substring(1)
          : '$folder/$target';
      if (!allowed.hasMatch(path)) throw _Failure.invalid;
      final page = read(path, slides ? 'sld' : 'worksheet');
      if (!slides || _on(page.getAttribute('show') ?? '1')) yield page;
    }
  }
}

// Check magic even on renamed members. Stop at a nested ZIP's first chunk:
// its own entries are never opened. Discard unselected content as it arrives.
class _PartSink implements Sink<List<int>> {
  _PartSink(this.output);
  final BytesBuilder? output;
  final _prefix = <int>[];

  @override
  void add(List<int> chunk) {
    if (_prefix.length < 4) {
      _prefix.addAll(chunk.take(4 - _prefix.length));
      if (_nestedZip.hasMatch(String.fromCharCodes(_prefix))) {
        throw _Failure.invalid;
      }
    }
    output?.add(chunk);
  }

  @override
  void close() {}
}

extension on XmlElement {
  Iterable<XmlElement> named(String name) =>
      findElements(name, namespaceUri: '*');
  XmlElement? child(String name) => named(name).firstOrNull;
}

bool _off(String? value) => const {'0', 'false', 'off'}.contains(value);
bool _on(String? value) => const {'1', 'true', 'on'}.contains(value);

void _readOffice(Uint8List bytes, String format, _Text output) {
  final office = _Office(bytes, format);
  switch (format) {
    case 'docx':
      final body = office
          .read('word/document.xml', 'document')
          .named('body')
          .single;
      _paragraphs(body, output);
    case 'pptx':
      for (final slide in office.pages(slides: true)) {
        final shapes = slide.named('cSld').single.named('spTree').single;
        _paragraphs(shapes, output);
      }
    case 'xlsx':
      final shared = office._parts.containsKey('xl/sharedStrings.xml')
          ? office
                .read('xl/sharedStrings.xml', 'sst')
                .named('si')
                .map(_richText)
                .toList()
          : const <String>[];
      for (final sheet in office.pages(slides: false)) {
        _readSheet(sheet, shared, output);
      }
  }
  office.checkUnusedParts();
}

// Word paragraphs and DrawingML text bodies both contain runs. Traverse only
// content containers so comments, deleted runs and shape metadata stay out.
void _paragraphs(XmlElement parent, _Text output) {
  for (final node in parent.childElements) {
    switch (node.name.local) {
      case 'p':
        final line = StringBuffer();
        _runs(node, line);
        output.add(line.toString());
      case 'sp' || 'grpSp' || 'cxnSp' || 'graphicFrame':
        final hidden = node.childElements
            .where((e) => e.name.local.startsWith('nv'))
            .any((e) => _on(e.child('cNvPr')?.getAttribute('hidden')));
        if (!hidden) _paragraphs(node, output);
      case 'tbl' ||
          'tr' ||
          'tc' ||
          'sdt' ||
          'sdtContent' ||
          'customXml' ||
          'ins' ||
          'moveTo' ||
          'graphic' ||
          'graphicData' ||
          'txBody':
        _paragraphs(node, output);
    }
  }
}

void _runs(XmlElement parent, StringBuffer line) {
  for (final node in parent.childElements) {
    switch (node.name.local) {
      case 'r' || 'fld':
        final props = node.child('rPr');
        final hidden =
            props != null &&
            props.childElements.any(
              (e) =>
                  const {
                    'vanish',
                    'webHidden',
                    'specVanish',
                  }.contains(e.name.local) &&
                  !_off(e.getAttribute('val', namespaceUri: '*')),
            );
        if (!hidden) _runs(node, line);
      case 'hyperlink' ||
          'smartTag' ||
          'sdt' ||
          'sdtContent' ||
          'customXml' ||
          'ins' ||
          'moveTo' ||
          'fldSimple':
        _runs(node, line);
      case 't':
        line.write(node.innerText);
      case 'tab':
        line.write(' ');
      case 'br' || 'cr':
        line.writeln();
    }
  }
}

// Shared strings and inline strings can include a second phonetic spelling.
// Only take direct text and rich-text runs, omitting phonetics and properties.
String _richText(XmlElement item) {
  final text = StringBuffer();
  for (final child in item.childElements) {
    if (child.name.local == 't') text.write(child.innerText);
    if (child.name.local == 'r') text.write(child.child('t')?.innerText ?? '');
  }
  return text.toString();
}

void _readSheet(XmlElement sheet, List<String> shared, _Text output) {
  final hidden = Uint8List(16385); // Excel columns are numbered 1..16384.
  for (final cols in sheet.named('cols')) {
    for (final col in cols.named('col')) {
      if (_on(col.getAttribute('hidden')) ||
          double.tryParse(col.getAttribute('width') ?? '') == 0) {
        final first = int.parse(col.getAttribute('min')!);
        final last = int.parse(col.getAttribute('max')!);
        hidden.fillRange(first, last + 1, 1);
      }
    }
  }
  final defaultHidden = _on(
    sheet.child('sheetFormatPr')?.getAttribute('zeroHeight'),
  );
  for (final row in sheet.named('sheetData').single.named('row')) {
    final rowHidden = row.getAttribute('hidden');
    if (_on(rowHidden) ||
        (defaultHidden && rowHidden == null) ||
        double.tryParse(row.getAttribute('ht') ?? '') == 0) {
      continue;
    }
    var column = 0;
    var separator = '\n';
    for (final cell in row.named('c')) {
      final address = cell.getAttribute('r');
      column = address == null ? column + 1 : _column(address);
      if (hidden[column] != 0) continue;
      // Only stored values, including cached results. Never read <f> formulas.
      final value = cell.child('v')?.innerText ?? '';
      final text = switch (cell.getAttribute('t')) {
        'inlineStr' => _richText(cell.child('is')!),
        's' => shared[int.parse(value)],
        'b' when value.isNotEmpty => value == '1' ? 'TRUE' : 'FALSE',
        _ => value,
      };
      if (text.isEmpty) continue;
      output.add(text, separator: separator);
      separator = ' ';
    }
  }
}

int _column(String address) {
  var result = 0;
  for (final code in address.codeUnits) {
    if (code < 65 || code > 90) break;
    result = result * 26 + code - 64;
    if (result > 16384) throw _Failure.invalid;
  }
  if (result == 0) throw _Failure.invalid;
  return result;
}
