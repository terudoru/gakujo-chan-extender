import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

/// A single, explicitly saved copy, scoped to the signed-in session.
/// No path, persistent storage, download URL or automatic form submission.
class EditedAttachment {
  EditedAttachment._(this.name, this.mime, this.bytes);

  final String name;
  final String mime;
  final Uint8List bytes;
  static const maxBytes = 64 * 1024 * 1024;
  static const _formats = {
    'docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'pptx': 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    'pdf': 'application/pdf',
    'jpg': 'image/jpeg',
    'jpeg': 'image/jpeg',
    'png': 'image/png',
    'webp': 'image/webp',
    'txt': 'text/plain',
    'csv': 'text/csv',
    'tsv': 'text/tab-separated-values',
    'md': 'text/markdown',
    'markdown': 'text/markdown',
    'log': 'text/plain',
    'json': 'application/json',
    'xml': 'application/xml',
    'yml': 'application/yaml',
    'yaml': 'application/yaml',
    'mp4': 'video/mp4',
    'm4v': 'video/mp4',
    'webm': 'video/webm',
    'wav': 'audio/wav',
    'm4a': 'audio/mp4',
    'ogg': 'audio/ogg',
    'opus': 'audio/ogg',
    'mp3': 'audio/mpeg',
  };

  static String? mimeForName(String name) {
    if (name.length > 250 ||
        name.lastIndexOf('.') < 1 ||
        name.trim() != name ||
        RegExp(r'[\x00-\x1f\x7f/\\:\u202a-\u202e\u2066-\u2069]')
            .hasMatch(name)) {
      return null;
    }
    return _formats[name.split('.').last.toLowerCase()];
  }

  static EditedAttachment? parse(Uint8List payload) {
    final split = payload.indexOf(10);
    if (split < 1 ||
        split > 1024 ||
        split + 1 >= payload.length ||
        payload.length - split - 1 > maxBytes) {
      return null;
    }
    final String name;
    try {
      name = utf8.decode(Uint8List.sublistView(payload, 0, split));
    } on FormatException {
      return null;
    }
    final mime = mimeForName(name);
    if (mime == null) return null;
    return EditedAttachment._(
      name,
      mime,
      Uint8List.sublistView(payload, split + 1),
    );
  }
}

class EditedAttachmentSlot {
  EditedAttachmentSlot(this.onChange, {this.onExpired});
  final void Function() onChange;
  final void Function()? onExpired;
  String? _account;
  EditedAttachment? _value;
  EditedAttachment? forAccount(String? account) =>
      account != null && account == _account ? _value : null;
  Timer? _expiry;

  void keep(String account, EditedAttachment copy) {
    _expiry?.cancel();
    _account = account;
    _value = copy;
    _expiry = Timer(const Duration(minutes: 30), () {
      clear();
      onExpired?.call();
    });
    onChange();
  }

  bool clear() {
    if (_value == null) return false;
    dispose();
    onChange();
    return true;
  }

  void dispose() {
    _expiry?.cancel();
    _account = null;
    _value = null;
  }
}
