import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:gakujo_theme/gakujo_theme.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

const _maxPages = 20;
const _maxPhotoBytes = 12 * 1024 * 1024;
const _maxPhotoPixels = 24000000;
const _photoSize = 1800;
const _uploadLimit = 5000000;
const _defaultBaseFileName = '撮影した答案';
const _pdfExtension = '.pdf';
const _maxFileNameLength = 200;
const _maxFileNameBytes = 240;
const _directoryPrefix = 'mbg-photo-pdf-';
const _unreadablePhoto = '写真を読み込めませんでした。撮り直してください。';
const _oversizePdf = '5 MBを超えました。ページを分けてください';

typedef GakujoScannedPhoto = ({String path, int turns});
typedef _ScannerPage = ({int id, String path, int turns});

/// Normalizes a user-supplied PDF filename to a safe single-component `.pdf`
/// name, falling back to `撮影した答案.pdf` when empty or unusable.
@visibleForTesting
String normalizeGakujoPhotoPdfFileName(String raw) {
  var value = raw
      .replaceAll(
        RegExp(
          r'[\x00-\x1F\x7F\u061C\u200E\u200F\u202A-\u202E\u2066-\u2069]',
        ),
        '',
      )
      .replaceAll(RegExp(r'[\\/:*?"<>|]'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  while (value.toLowerCase().endsWith(_pdfExtension)) {
    value = value.substring(0, value.length - _pdfExtension.length).trimRight();
  }
  value = value.replaceFirst(RegExp(r'[. ]+$'), '');
  if (value.isEmpty || value == '.' || value == '..') {
    value = _defaultBaseFileName;
  }
  final firstSegment = value.split('.').first.trimRight();
  if (RegExp(
    r'^(?:CON|PRN|AUX|NUL|COM[1-9¹²³]|LPT[1-9¹²³])$',
    caseSensitive: false,
  ).hasMatch(firstSegment)) {
    value = '_$value';
  }
  final maxStemLength = _maxFileNameLength - _pdfExtension.length;
  final maxStemBytes =
      _maxFileNameBytes - utf8.encode(_pdfExtension).length;
  if (value.length > maxStemLength ||
      utf8.encode(value).length > maxStemBytes) {
    final shortened = StringBuffer();
    var bytes = 0;
    for (final rune in value.runes) {
      final char = String.fromCharCode(rune);
      final charBytes = utf8.encode(char).length;
      if (shortened.length + char.length > maxStemLength ||
          bytes + charBytes > maxStemBytes) {
        break;
      }
      shortened.write(char);
      bytes += charBytes;
    }
    value = shortened.toString().replaceFirst(RegExp(r'[. ]+$'), '');
    if (value.isEmpty || value == '.' || value == '..') {
      value = _defaultBaseFileName;
    }
  }
  return '$value$_pdfExtension';
}

/// Opens a photo-to-PDF session (camera or existing photos) and returns the
/// temporary PDF chosen by the user. The caller can discard it after
/// transferring the bytes to an upload field.
Future<XFile?> showGakujoPhotoPdfScanner(
  BuildContext context, {
  XFile? Function()? takeRecoveredPhoto,
  @visibleForTesting ImagePicker? imagePicker,
  @visibleForTesting Future<Directory> Function()? temporaryDirectory,
}) {
  unawaited(_pruneExpiredPdfs(temporaryDirectory: temporaryDirectory));
  return showGakujoDialog<XFile>(
    context: context,
    builder: (context) => _PhotoPdfScanner(
      takeRecoveredPhoto: takeRecoveredPhoto,
      imagePicker: imagePicker,
      temporaryDirectory: temporaryDirectory,
    ),
  );
}

Future<void> discardGakujoPhotoPdf(
  XFile file, {
  @visibleForTesting Future<Directory> Function()? temporaryDirectory,
}) async {
  try {
    final entity = File(file.path).absolute;
    final directory = entity.parent.absolute;
    final root = (await (temporaryDirectory ?? getTemporaryDirectory)()).absolute;
    final baseName = p.basename(entity.path);
    final entityType =
        await FileSystemEntity.type(entity.path, followLinks: false);
    if (baseName.toLowerCase().endsWith(_pdfExtension) &&
        directory.parent.path == root.path &&
        _isScanDirectory(directory) &&
        entityType != FileSystemEntityType.link &&
        await FileSystemEntity.type(directory.path, followLinks: false) ==
            FileSystemEntityType.directory) {
      await _deletePdfDirectory(directory);
    }
  } on Object {
    // The OS may already have evicted the temporary file.
  }
}

bool _isScanDirectory(Directory directory) => directory.uri.pathSegments
    .where((part) => part.isNotEmpty)
    .last
    .startsWith(_directoryPrefix);

Future<void> _pruneExpiredPdfs({
  Future<Directory> Function()? temporaryDirectory,
}) async {
  try {
    final root = await (temporaryDirectory ?? getTemporaryDirectory)();
    final cutoff = DateTime.now().subtract(const Duration(days: 1));
    await for (final entry in root.list(followLinks: false)) {
      if (entry is Directory &&
          _isScanDirectory(entry) &&
          (await entry.stat()).modified.isBefore(cutoff)) {
        await _deletePdfDirectory(entry);
      }
    }
  } on Object {
    // Cleanup is best effort. Its failure must not prevent a new scan.
  }
}

Future<void> _deletePdfDirectory(Directory directory) async {
  try {
    await for (final entry in directory.list(followLinks: false)) {
      if (entry is File &&
          await FileSystemEntity.type(entry.path, followLinks: false) ==
              FileSystemEntityType.file) {
        await _deleteTemporaryPhoto(entry.path);
      }
    }
  } on FileSystemException {
    // Another cleanup can have removed the directory already.
  }
  try {
    await directory.delete();
  } on FileSystemException {
    // Another cleanup can have removed the directory already.
  }
}

Future<void> _deleteTemporaryPhoto(String path) async {
  try {
    await File(path).delete();
  } on FileSystemException {
    // The OS may already have evicted the cached photo.
  }
}

@visibleForTesting
Future<Uint8List> buildGakujoPhotoPdf(List<GakujoScannedPhoto> pages) async {
  if (pages.isEmpty || pages.length > _maxPages) {
    throw const FormatException('撮影できるのは1〜20ページです。');
  }

  final document = pw.Document();
  // Leave room for the page dictionaries and cross-reference table.
  final imageBudget = (_uploadLimit - 65536) ~/ pages.length;
  for (final page in pages) {
    final file = await File(page.path).open();
    final Uint8List bytes;
    try {
      bytes = await file.read(_maxPhotoBytes + 1);
    } finally {
      await file.close();
    }
    if (bytes.length > _maxPhotoBytes) {
      throw const FormatException(_unreadablePhoto);
    }
    final decoder = img.findDecoderForData(bytes);
    final dimensions = decoder?.startDecode(bytes);
    if (dimensions == null ||
        dimensions.width * dimensions.height > _maxPhotoPixels) {
      throw const FormatException(_unreadablePhoto);
    }
    final decoded = decoder!.decodeFrame(0);
    if (decoded == null) throw const FormatException(_unreadablePhoto);

    // JPEG decoding applies EXIF orientation. Remove remaining metadata
    // before encoding the page, including camera location.
    decoded.exif = img.ExifData();
    final turns = page.turns % 4;
    final rotated = turns == 0
        ? decoded
        : img.copyRotate(decoded, angle: turns * 90);
    final image = pw.MemoryImage(_encodePage(rotated, imageBudget));
    final paper = rotated.width > rotated.height
        ? PdfPageFormat.a4.landscape
        : PdfPageFormat.a4;
    document.addPage(
      pw.Page(
        pageFormat: paper,
        margin: const pw.EdgeInsets.all(12),
        build: (context) =>
            pw.Center(child: pw.Image(image, fit: pw.BoxFit.contain)),
      ),
    );
  }

  final bytes = await document.save();
  if (bytes.length > _uploadLimit) {
    throw const FormatException(_oversizePdf);
  }
  return bytes;
}

Uint8List _encodePage(img.Image photo, int byteLimit) {
  final originalSize = math.max(photo.width, photo.height);
  // Several targets may resolve to the original size for recovered photos.
  final sizes = {
    for (final size in [_photoSize, 1440, 1120, 900]) math.min(originalSize, size),
  };
  for (final size in sizes) {
    final page = originalSize <= size
        ? photo
        : img.copyResize(
            photo,
            width: photo.width >= photo.height ? size : null,
            height: photo.width < photo.height ? size : null,
            interpolation: img.Interpolation.average,
          );
    for (final quality in [86, 72, 58]) {
      final jpeg = img.encodeJpg(page, quality: quality);
      if (jpeg.length <= byteLimit) return jpeg;
    }
  }
  throw const FormatException(_oversizePdf);
}

class _PhotoPdfScanner extends StatefulWidget {
  const _PhotoPdfScanner({
    this.takeRecoveredPhoto,
    this.imagePicker,
    this.temporaryDirectory,
  });

  final XFile? Function()? takeRecoveredPhoto;
  final ImagePicker? imagePicker;
  final Future<Directory> Function()? temporaryDirectory;

  @override
  State<_PhotoPdfScanner> createState() => _PhotoPdfScannerState();
}

class _PhotoPdfScannerState extends State<_PhotoPdfScanner> {
  late final _picker = widget.imagePicker ?? ImagePicker();
  final _fileNameController =
      TextEditingController(text: _defaultBaseFileName);
  final _pages = <_ScannerPage>[];
  late bool _canAddRecovered = widget.takeRecoveredPhoto != null;
  int _nextPageId = 0;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _fileNameController.dispose();
    for (final path in {for (final page in _pages) page.path}) {
      unawaited(_deleteTemporaryPhoto(path));
    }
    super.dispose();
  }

  _ScannerPage _newPage(String path) =>
      (id: _nextPageId++, path: path, turns: 0);

  Future<void> _takePhoto() async {
    if (_busy || _pages.length >= _maxPages) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final photo = await _picker.pickImage(
        source: ImageSource.camera,
        maxWidth: _photoSize.toDouble(),
        maxHeight: _photoSize.toDouble(),
        imageQuality: 92,
        requestFullMetadata: false,
      );
      if (photo == null || photo.path.isEmpty) return;
      if (mounted) {
        setState(() => _pages.add(_newPage(photo.path)));
      } else {
        await _deleteTemporaryPhoto(photo.path);
      }
    } on Object {
      if (mounted) {
        setState(() {
          _error = 'カメラの使用許可を確認してください';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickPhotos() async {
    if (_busy || _pages.length >= _maxPages) return;
    final remaining = _maxPages - _pages.length;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final picked = <XFile>[];
      if (remaining == 1) {
        final photo = await _picker.pickImage(
          source: ImageSource.gallery,
          maxWidth: _photoSize.toDouble(),
          maxHeight: _photoSize.toDouble(),
          imageQuality: 92,
          requestFullMetadata: false,
        );
        if (photo != null) picked.add(photo);
      } else {
        picked.addAll(
          await _picker.pickMultiImage(
            maxWidth: _photoSize.toDouble(),
            maxHeight: _photoSize.toDouble(),
            imageQuality: 92,
            limit: remaining,
            requestFullMetadata: false,
          ),
        );
      }
      final paths = [
        for (final photo in picked)
          if (photo.path.isNotEmpty) photo.path,
      ];
      if (paths.isEmpty) return;
      if (!mounted) {
        for (final path in paths.toSet()) {
          await _deleteTemporaryPhoto(path);
        }
        return;
      }
      final toAdd = paths.take(remaining).toList();
      final dropped = paths.skip(remaining).toList();
      final keptPaths = {
        for (final page in _pages) page.path,
        ...toAdd,
      };
      for (final path in dropped.toSet()) {
        if (!keptPaths.contains(path)) {
          unawaited(_deleteTemporaryPhoto(path));
        }
      }
      setState(() {
        for (final path in toAdd) {
          _pages.add(_newPage(path));
        }
        if (dropped.isNotEmpty) {
          _error = '最大$_maxPagesページのため、先頭${toAdd.length}枚を追加しました。';
        }
      });
    } on Object {
      if (mounted) {
        setState(() {
          _error = '写真へのアクセス許可を確認してください';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _addRecoveredPhoto() {
    if (_busy || !_canAddRecovered || _pages.length >= _maxPages) return;
    final photo = widget.takeRecoveredPhoto?.call();
    setState(() {
      _canAddRecovered = false;
      if (photo != null && photo.path.isNotEmpty) {
        _pages.add(_newPage(photo.path));
        _error = null;
      } else {
        _error = '撮影した写真が見つかりませんでした。';
      }
    });
  }

  // A second tap can arrive before the row is rebuilt after an edit.
  bool _showsPhoto(int index, int id) =>
      !_busy && index < _pages.length && _pages[index].id == id;

  void _removePhoto(int index, _ScannerPage photo) {
    if (!_showsPhoto(index, photo.id)) return;
    setState(() {
      _pages.removeAt(index);
      _error = null;
    });
    if (!_pages.any((page) => page.path == photo.path)) {
      unawaited(_deleteTemporaryPhoto(photo.path));
    }
  }

  Future<void> _createPdf() async {
    if (_busy || _pages.isEmpty) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    Directory? directory;
    var transferred = false;
    try {
      final fileName = normalizeGakujoPhotoPdfFileName(
        _fileNameController.text,
      );
      final pages = <GakujoScannedPhoto>[
        for (final page in _pages) (path: page.path, turns: page.turns),
      ];
      final bytes = await compute(buildGakujoPhotoPdf, pages);
      if (!mounted) return;
      final root = await (widget.temporaryDirectory ?? getTemporaryDirectory)();
      directory = await root.createTemp(_directoryPrefix);
      final file = File(p.join(directory.path, fileName));
      await file.writeAsBytes(bytes);
      if (!mounted) return;
      Navigator.of(context).pop(
        XFile(file.path, name: fileName, mimeType: 'application/pdf'),
      );
      transferred = true;
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on Object {
      if (mounted) {
        setState(() => _error = '写真を確認してPDFを作り直してください');
      }
    } finally {
      if (!transferred && directory != null) {
        await _deletePdfDirectory(directory);
      }
      if (!transferred && mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final canAdd = !_busy && _pages.length < _maxPages;
    return PopScope(
      canPop: !_busy,
      child: Dialog.fullscreen(
        child: Scaffold(
          appBar: AppBar(
            leading: GakujoIconButton(
              onPressed: _busy ? null : () => Navigator.of(context).pop(),
              tooltip: 'キャンセル',
              iconSize: 20,
              icon: const Icon(LucideIcons.x),
            ),
            title: const Text('写真をPDFにする'),
          ),
          body: SafeArea(
            top: false,
            child: Column(
              children: [
                if (_busy) const LinearProgressIndicator(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: TextField(
                    controller: _fileNameController,
                    enabled: !_busy,
                    maxLines: 1,
                    textInputAction: TextInputAction.done,
                    onTapOutside: (_) =>
                        FocusManager.instance.primaryFocus?.unfocus(),
                    decoration: const InputDecoration(
                      labelText: 'PDFファイル名',
                      hintText: _defaultBaseFileName,
                      suffixText: _pdfExtension,
                      isDense: true,
                    ),
                  ),
                ),
                if (_error case final error?)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      error,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                Expanded(
                  child: _pages.isEmpty
                      ? const Center(
                          child: Text('答案を撮影するか、写真を選んでください。'),
                        )
                      : ReorderableListView.builder(
                          buildDefaultDragHandles: false,
                          itemCount: _pages.length,
                          onReorderItem: (oldIndex, newIndex) {
                            if (_busy) return;
                            setState(() {
                              _pages.insert(
                                newIndex,
                                _pages.removeAt(oldIndex),
                              );
                            });
                          },
                          itemBuilder: (context, index) => _buildPage(index),
                        ),
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (_canAddRecovered)
                        TextButton(
                          onPressed: canAdd ? _addRecoveredPhoto : null,
                          child: const Text('直前に撮った写真を追加'),
                        ),
                      OutlinedButton.icon(
                        onPressed: canAdd ? _takePhoto : null,
                        icon: const Icon(LucideIcons.camera),
                        label: Text(_pages.isEmpty ? '写真を撮る' : '続けて撮る'),
                      ),
                      OutlinedButton.icon(
                        onPressed: canAdd ? _pickPhotos : null,
                        icon: const Icon(LucideIcons.images),
                        label: const Text('写真を選ぶ'),
                      ),
                      FilledButton(
                        onPressed: _busy || _pages.isEmpty ? null : _createPdf,
                        child: Text('PDFを添付（${_pages.length}ページ）'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPage(int index) {
    final photo = _pages[index];
    return ListTile(
      key: ValueKey(photo.id),
      leading: SizedBox.square(
        dimension: 52,
        child: RotatedBox(
          quarterTurns: photo.turns,
          child: Image.file(
            File(photo.path),
            fit: BoxFit.contain,
            cacheWidth: 144,
            errorBuilder: (context, error, stackTrace) =>
                const Icon(LucideIcons.imageOff),
          ),
        ),
      ),
      title: Text('${index + 1}ページ'),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          GakujoIconButton(
            tooltip: '${index + 1}ページを右に回転',
            onPressed: _busy
                ? null
                : () {
                    if (!_showsPhoto(index, photo.id)) return;
                    setState(() {
                      _pages[index] = (
                        id: photo.id,
                        path: photo.path,
                        turns: (_pages[index].turns + 1) % 4,
                      );
                    });
                  },
            icon: const Icon(LucideIcons.rotateCw),
          ),
          GakujoIconButton(
            tooltip: '${index + 1}ページを削除',
            onPressed: _busy ? null : () => _removePhoto(index, photo),
            icon: Icon(
              LucideIcons.trash2,
              color: _busy ? null : Theme.of(context).colorScheme.error,
            ),
          ),
          if (!_busy)
            ReorderableDragStartListener(
              index: index,
              child: const Padding(
                padding: EdgeInsets.all(12),
                child: Icon(LucideIcons.gripHorizontal),
              ),
            ),
        ],
      ),
    );
  }
}
