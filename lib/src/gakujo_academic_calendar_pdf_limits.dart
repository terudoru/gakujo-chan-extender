import 'dart:convert';
import 'dart:io';
import 'dart:math' show min;
import 'dart:typed_data';

import 'package:archive/archive.dart' show getAdler32;
import 'package:pdf_cos/pdf_cos.dart';

const _maxDecodedBytes = 64 * 1024 * 1024;
// Pixel data is validated in chunks and discarded, never buffered or passed
// to the text reader. Bound the work across all such images too.
const _maxDiscardedImageBytes = 256 * 1024 * 1024;
const _maxImageDimension = 65536;
const _maxReferences = 65536;
const _maxStreams = 1000;
const _maxMappings = 65536;
const _maxOperands = 1024;
const _limitExceeded = FormatException(
  'Calendar PDF exceeds processing limits',
);
const _unsupported = FormatException('Unsupported calendar PDF stream');

/// Checks the complete file, including unreferenced streams, before the PDF
/// reader can inflate cross-reference or object streams.
void checkAcademicCalendarPdfLimits(
  Uint8List bytes, {
  required int maxInputBytes,
}) {
  _checkPdfLimits(bytes, maxInputBytes, connector: false);
}

/// Returns the checked input for the connector's text-only reader.
/// Image-only data excluded from the decode budget is removed from its copy.
Uint8List checkConnectorAttachmentPdfLimits(
  Uint8List bytes, {
  required int maxInputBytes,
}) {
  return _checkPdfLimits(bytes, maxInputBytes, connector: true);
}

Uint8List _checkPdfLimits(
  Uint8List bytes,
  int maxInputBytes, {
  required bool connector,
}) {
  if (bytes.length > maxInputBytes) throw _limitExceeded;
  final parser = CosParser(bytes);
  final uses = connector ? _ImageReferences() : null;
  final images =
      <({CosIndirectObject object, _ImageSink sink, int start, int end})>[];
  var decodedBytes = 0;
  var streams = 0;
  var mappings = 0;
  while (parser.peekToken().type != CosTokenType.eof) {
    final token = parser.peekToken();
    if (token.isKeyword('trailer')) {
      parser.nextToken();
      final trailer = parser.parseObject();
      if (trailer is CosDictionary && trailer.containsKey('Encrypt')) {
        throw _unsupported;
      }
      uses?.visit(trailer);
      continue;
    }
    if (token.type != CosTokenType.integer ||
        parser.peekToken(1).type != CosTokenType.integer ||
        !parser.peekToken(2).isKeyword('obj')) {
      parser.nextToken();
      continue;
    }
    final indirect = parser.parseIndirectObject();
    final object = indirect.object;
    uses?.inspect(indirect.objectNumber, object);
    if (object is! CosStream) continue;
    if (++streams > _maxStreams) throw _limitExceeded;
    final filters = _checkStreamDictionary(object, connector: connector);
    if (filters.image case final image?) {
      // Later objects (including compressed font dictionaries) may reuse
      // this stream. Decide only after inspecting the whole file.
      images.add((
        object: indirect,
        sink: image,
        start: token.offset,
        end: parser.peekToken().offset,
      ));
      continue;
    }
    var decoded = object.rawBytes;
    if (filters.ascii85) {
      decoded = _decodeAscii85(decoded, _maxDecodedBytes - decodedBytes);
      // Count the intermediate bytes as well as the result of inflation.
      if (filters.flate) decodedBytes += decoded.length;
    }
    if (filters.flate) {
      final sink = _BoundedPdfSink(_maxDecodedBytes - decodedBytes);
      _inflate(decoded, sink);
      decoded = sink.bytes.takeBytes();
    }
    decodedBytes += decoded.length;
    if (decodedBytes > _maxDecodedBytes) throw _limitExceeded;
    if (filters.jpeg) {
      // Keep JPEG pixels encoded, but include the stream bytes in the same
      // document-wide CMap budget as every other stream below.
      if (decoded.length < 4 ||
          decoded[0] != 0xff ||
          decoded[1] != 0xd8 ||
          decoded[decoded.length - 2] != 0xff ||
          decoded.last != 0xd9) {
        throw _unsupported;
      }
    }
    if (object.dictionary.typeName == 'ObjStm') {
      _checkCompressedObjects(object.dictionary, decoded, uses);
    }
    mappings += _countCMapMappings(decoded, _maxMappings - mappings);
  }
  Uint8List? textInput;
  var remainingImageBytes = _maxDiscardedImageBytes;
  for (final image in images) {
    final indirect = image.object;
    final stream = indirect.object as CosStream;
    if (!uses!.imageOnly(indirect.objectNumber)) {
      // Do not let a shared or unreferenced stream avoid the normal CMap
      // and inflation checks. Nontrivial predictors are image-only.
      if (image.sink.predictor != 1) throw _unsupported;
      final sink = _BoundedPdfSink(_maxDecodedBytes - decodedBytes);
      _inflate(stream.rawBytes, sink);
      decodedBytes += sink.bytes.length;
      mappings += _countCMapMappings(
        sink.bytes.takeBytes(),
        _maxMappings - mappings,
      );
      continue;
    }
    remainingImageBytes -= image.sink.validate(
      stream.rawBytes,
      remainingImageBytes,
    );
    // Even a malformed xref must not make pdf_cos inflate excluded bytes.
    // Keep all offsets stable and never change the caller's buffer.
    textInput ??= Uint8List.fromList(bytes);
    final empty =
        '${indirect.objectNumber} ${indirect.generation} obj null endobj'
            .codeUnits;
    textInput.fillRange(image.start, image.end, 0x20);
    textInput.setRange(image.start, image.start + empty.length, empty);
  }
  return textInput ?? bytes;
}

void _inflate(Uint8List data, ByteConversionSink sink) {
  final decoder = zlib.decoder.startChunkedConversion(sink);
  const chunkSize = 4096;
  for (var start = 0; start < data.length; start += chunkSize) {
    final end = start + chunkSize;
    decoder.add(
      Uint8List.sublistView(data, start, end < data.length ? end : data.length),
    );
  }
  decoder.close();
}

Uint8List _decodeAscii85(Uint8List bytes, int remaining) {
  // A 'z' can emit four bytes. Bound the allocation before pdf_cos decodes.
  if (bytes.length > remaining ~/ 4) throw _limitExceeded;
  final end = bytes.indexOf(0x7e);
  if (end < 0 ||
      end + 1 >= bytes.length ||
      bytes[end + 1] != 0x3e ||
      !bytes.skip(end + 2).every(CosLexer.isWhitespace)) {
    throw _unsupported;
  }
  return const Ascii85Filter().decode(bytes, null);
}

({bool ascii85, bool flate, bool jpeg, _ImageSink? image})
_checkStreamDictionary(CosStream stream, {required bool connector}) {
  final dict = stream.dictionary;
  final length = dict['Length'];
  if (length is! CosInteger ||
      length.value != stream.rawBytes.length ||
      dict.containsKey('Encrypt')) {
    throw _unsupported;
  }
  var filter = dict['Filter'];
  var ascii85 = false;
  if (connector && filter is CosArray) {
    ascii85 = filter.length == 2 && filter[0] == const CosName('ASCII85Decode');
    if (!ascii85 && filter.length != 1) throw _unsupported;
    filter = filter.items.last;
  }
  final flate = filter == const CosName('FlateDecode');
  final jpeg =
      connector && filter == const CosName('DCTDecode') && _isImage(dict);
  if (filter != null && !flate && !jpeg) throw _unsupported;
  final params = dict['DecodeParms'] ?? dict['DP'];
  if (connector && dict.containsKey('DecodeParms') && dict.containsKey('DP')) {
    throw _unsupported;
  }
  _ImageSink? image;
  if (connector && flate && !ascii85 && _isImage(dict)) {
    image = _imageLayout(dict);
  } else if (params != null) {
    _checkDecodeParams(dict, params);
  }
  return (ascii85: ascii85, flate: flate, jpeg: jpeg, image: image);
}

bool _isImage(CosDictionary dict) =>
    dict['Subtype'] == const CosName('Image') &&
    (dict['Type'] == null || dict.typeName == 'XObject');

// pdf_cos resolves by object number even when generations differ. Only
// XObject resource entries and image masks can opt out of text checks.
class _ImageReferences {
  final _images = <int>{};
  final _other = <int>{};
  final _groups = <int>{};
  final _owners = <int, int>{};

  bool imageOnly(int number) {
    if (_other.contains(number) || _groups.contains(number)) return false;
    final owner = _owners[number];
    if (owner == null) return _images.contains(number);
    // An indirect resource dictionary must itself be used exclusively
    // as /XObject. Treat ambiguous or shared owners conservatively.
    return _groups.contains(owner) &&
        !_other.contains(owner) &&
        !_owners.containsKey(owner) &&
        !_images.contains(owner);
  }

  void inspect(int number, CosObject object) {
    if (object is CosStream) {
      visit(object.dictionary);
    } else {
      visit(object, owner: number);
    }
  }

  void visit(CosObject value, {bool xObjects = false, int? owner}) {
    switch (value) {
      case CosReference(:final objectNumber):
        _other.add(objectNumber);
      case CosArray(:final items):
        for (final item in items) {
          visit(item);
        }
      case CosDictionary(:final entries):
        for (final entry in entries.entries) {
          final child = entry.value;
          if (child is! CosReference) {
            visit(child, xObjects: entry.key == 'XObject');
            continue;
          }
          final target = child.objectNumber;
          if (xObjects ||
              (entry.key == 'SMask' || entry.key == 'Mask') &&
                  _isImage(value)) {
            _images.add(target);
          } else if (entry.key == 'XObject') {
            _groups.add(target);
          } else if (owner == null ||
              _owners.putIfAbsent(target, () => owner) != owner) {
            _other.add(target);
          }
        }
      case CosStream():
        throw _unsupported; // A stream must be an indirect object.
      default:
        break;
    }
    if (_images.length + _other.length + _groups.length + _owners.length >
        _maxReferences) {
      throw _limitExceeded;
    }
  }
}

_ImageSink? _imageLayout(CosDictionary dict) {
  final params = dict['DecodeParms'] ?? dict['DP'];
  const allowed = {'Predictor', 'Columns', 'Colors', 'BitsPerComponent'};
  if (params != null &&
      (params is! CosDictionary ||
          params.entries.isEmpty ||
          params.entries.keys.any((key) => !allowed.contains(key)))) {
    throw _unsupported;
  }
  final width = dict['Width'];
  final height = dict['Height'];
  final mask = dict['ImageMask'] == const CosBoolean(true);
  final bits = dict['BitsPerComponent'] ?? (mask ? const CosInteger(1) : null);
  final colors = mask
      ? 1
      : switch (dict['ColorSpace']) {
          const CosName('DeviceGray') => 1,
          const CosName('DeviceRGB') => 3,
          const CosName('DeviceCMYK') => 4,
          CosArray(:final items)
              when items.firstOrNull == const CosName('Indexed') =>
            1,
          _ => null,
        };
  if (width is! CosInteger || height is! CosInteger || bits is! CosInteger) {
    if (params != null) throw _unsupported;
    return null;
  }
  if (width.value < 1 ||
      width.value > _maxImageDimension ||
      height.value < 1 ||
      height.value > _maxImageDimension ||
      !const {1, 2, 4, 8, 16}.contains(bits.value)) {
    throw _unsupported;
  }
  var predictor = 1;
  if (params is CosDictionary) {
    final p = params['Predictor'] ?? const CosInteger(1);
    if (p is! CosInteger ||
        !const {1, 2, 10, 11, 12, 13, 14, 15}.contains(p.value) ||
        p.value == 2 && bits.value < 8) {
      throw _unsupported;
    }
    predictor = p.value;
    bool matches(String key, int? expected, int fallback) {
      final value = params[key] ?? CosInteger(fallback);
      // Predictor 1 does not use row parameters. Some writers include the
      // default values even when they differ from the actual pixel layout.
      return value is CosInteger &&
          (value.value == expected ||
              predictor == 1 && value.value == fallback);
    }

    if (!matches('Columns', width.value, 1) ||
        !matches('Colors', colors, 1) ||
        !matches('BitsPerComponent', bits.value, 8)) {
      throw _unsupported;
    }
  }
  // A named or indirect color space need not be resolved just to discard
  // pixels. With no prediction, accept only complete gray, RGB or CMYK rows.
  final components = colors == null ? const [1, 3, 4] : [colors];
  final strides = [
    for (final count in components)
      (width.value * bits.value * count + 7) ~/ 8 + (predictor >= 10 ? 1 : 0),
  ];
  return _ImageSink(predictor, strides, height.value);
}

// Validate zlib (including its checksum), exact dimensions and PNG row tags
// without retaining the pixels or reversing the predictor.
class _ImageSink extends ByteConversionSink {
  _ImageSink(this.predictor, this.strides, this.height);

  final int predictor;
  final List<int> strides;
  final int height;
  late final int _limit;
  int _length = 0;
  int _checksum = 1;

  int validate(Uint8List encoded, int remaining) {
    _limit = min(strides.last * height, min(remaining, _maxDecodedBytes));
    if (strides.first * height > _limit) throw _limitExceeded;
    if (encoded.length < 8) throw _unsupported;
    _inflate(encoded, this);
    // dart:io can finish after the final pixel with a truncated zlib trailer.
    final trailer = ByteData.sublistView(encoded, encoded.length - 4);
    if (trailer.getUint32(0) != _checksum) throw _unsupported;
    return _length;
  }

  @override
  void add(List<int> chunk) {
    if (_length + chunk.length > _limit) throw _limitExceeded;
    if (predictor >= 10) {
      final stride = strides.single;
      for (var i = (-_length) % stride; i < chunk.length; i += stride) {
        if (chunk[i] > 4) throw _unsupported;
      }
    }
    _checksum = getAdler32(chunk, _checksum);
    _length += chunk.length;
  }

  @override
  void close() {
    if (!strides.any((stride) => _length == stride * height)) {
      throw _unsupported;
    }
  }
}

void _checkDecodeParams(CosDictionary dict, CosObject params) {
  // The university's cross-reference streams use fixed-width PNG prediction.
  if (dict.typeName != 'XRef' || params is! CosDictionary) {
    throw _unsupported;
  }
  final predictor = params['Predictor'];
  final columns = params['Columns'];
  if (predictor is! CosInteger ||
      predictor.value != 12 ||
      columns is! CosInteger ||
      columns.value < 1 ||
      columns.value > 16 ||
      params.entries.length != 2) {
    throw _unsupported;
  }
}

void _checkCompressedObjects(
  CosDictionary dict,
  Uint8List decoded,
  _ImageReferences? uses,
) {
  final first = dict['First'];
  final count = dict['N'];
  if (first is! CosInteger ||
      count is! CosInteger ||
      first.value < 0 ||
      first.value > decoded.length ||
      count.value < 0 ||
      count.value > first.value ~/ 4) {
    throw _unsupported;
  }
  final header = CosParser(Uint8List.sublistView(decoded, 0, first.value));
  final parser = CosParser(decoded);
  for (var index = 0; index < count.value; index++) {
    final number = header.expectInteger();
    final offset = header.expectInteger();
    if (offset < 0 || offset >= decoded.length - first.value) {
      throw _unsupported;
    }
    parser.seek(first.value + offset);
    final object = parser.parseObject();
    if (object is CosStream) throw _unsupported;
    uses?.inspect(number, object);
  }
}

// The library eagerly expands ToUnicode ranges. Limit their size before it
// reads them, using its lexer so comments and adjacent hex strings work.
int _countCMapMappings(Uint8List data, int remaining) {
  final source = latin1.decode(data);
  final sections = RegExp(r'beginbf(?:char|range)');
  var count = 0;
  for (final section in sections.allMatches(source)) {
    final isRange = section.group(0) == 'beginbfrange';
    final parser = CosParser(data, offset: section.end);
    while (true) {
      final first = parser.nextToken();
      if (first.type != CosTokenType.hexString) break;
      if (first.bytesValue.length > 2) throw _limitExceeded;
      if (isRange) {
        final last = parser.nextToken();
        if (last.type != CosTokenType.hexString) break;
        if (last.bytesValue.length > 2) throw _limitExceeded;
        final startCode = _codeUnit(first.bytesValue);
        final endCode = _codeUnit(last.bytesValue);
        if (endCode < startCode) throw _limitExceeded;
        count += endCode - startCode + 1;
      } else {
        count++;
      }
      if (count > remaining) throw _limitExceeded;
      parser.parseObject();
    }
  }
  return count;
}

int _codeUnit(Uint8List bytes) {
  return bytes.fold(0, (code, byte) => (code << 8) | byte);
}

void checkAcademicCalendarPdfOperands(Uint8List content) {
  final lexer = CosLexer(content);
  final token = CosTokenBuffer();
  var pending = 0;
  while (lexer.nextToken(token).type != CosTokenType.eof) {
    if (token.type == CosTokenType.keyword) {
      pending = 0;
    } else if (++pending > _maxOperands) {
      throw _limitExceeded;
    }
  }
}

class _BoundedPdfSink extends ByteConversionSink {
  _BoundedPdfSink(this.limit);

  final int limit;
  final bytes = BytesBuilder(copy: false);

  @override
  void add(List<int> chunk) {
    if (bytes.length + chunk.length > limit) throw _limitExceeded;
    bytes.add(chunk);
  }

  @override
  void close() {}
}
