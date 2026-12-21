import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'gakujo_pdf_preview_server.dart';

/// Pull one bounded piece at a time from the current portal document.
/// Do not let a stale action finish in another document or login session.
class GakujoLinuxPreview {
  static const _piece = 1024 * 1024;
  static const _timeout = Duration(seconds: 15);
  static const channel = 'MbgPreviewAction';
  String? _id;

  void cancel() => _id = null;

  // A login change may leave the same document visible, even while the
  // system mail program is open. Release only this action in that document.
  Future<void> accountChanged(Future<void> Function(String) evaluate) async {
    final id = _id;
    cancel();
    if (id == null) return;
    try {
      await evaluate('window.__MBG_PREVIEW_ACTION?.finish("$id",false)');
    } on Object {
      // The old document may already have gone away.
    }
  }

  Future<void> handle(
    String message, {
    required GakujoPdfPreviewServer server,
    required bool Function() current,
    required Future<String> Function(String script) evaluate,
  }) async {
    if (message.length > 2048 || !current()) return;
    final dynamic request;
    try {
      request = jsonDecode(message);
    } on FormatException {
      return;
    }
    if (request is! Map<String, dynamic>) return;
    final id = request['id'];
    if (id is! String || !RegExp(r'^[a-f0-9]{32}$').hasMatch(id)) return;
    if (request['cancel'] == true) {
      if (_id == id) cancel();
      return;
    }
    if (_id == id) return;
    final started = _id == null;
    if (started) _id = id;
    bool active() => _id == id && current();
    var ok = false;
    try {
      final action = request['action'];
      final name = request['name'];
      final size = request['size'];
      if (!started || action is! String || name is! String || size is! int) {
        return;
      }
      ok = await server.linuxAction(
        action,
        name,
        _read(id, size, active, evaluate),
        size,
        active,
      );
    } on Object {
      // Closed web process, invalid data or native action failure.
    } finally {
      if (started && _id == id) _id = null;
      if (current()) {
        try {
          await evaluate('window.__MBG_PREVIEW_ACTION?.finish("$id",$ok)');
        } on Object {
          // The page may have gone away.
        }
      }
    }
  }

  Stream<Uint8List> _read(
    String id,
    int size,
    bool Function() active,
    Future<String> Function(String) evaluate,
  ) async* {
    for (int i = 0, offset = 0; offset < size; i++) {
      final elapsed = Stopwatch()..start();
      while (true) {
        if (!active() || elapsed.elapsed >= _timeout) {
          throw StateError('Closed preview');
        }
        final result = await evaluate(
          'window===window.top && location.origin==="https://gakujo.iess.niigata-u.ac.jp"'
          ' && window.__MBG_PREVIEW_ACTION?.read("$id",$i)',
        ).timeout(_timeout - elapsed.elapsed);
        if (!active()) throw StateError('Closed preview');
        if (result == 'pending') {
          await Future<void>.delayed(const Duration(milliseconds: 12));
          continue;
        }
        final prefix = '$id:$i:';
        final length = (size - offset).clamp(1, _piece);
        if (!result.startsWith(prefix) ||
            result.length != prefix.length + ((length + 2) ~/ 3) * 4) {
          throw const FormatException('Invalid preview piece');
        }
        final bytes = base64Decode(result.substring(prefix.length));
        if (bytes.length != length) {
          throw const FormatException('Incomplete preview piece');
        }
        offset += bytes.length;
        yield bytes;
        break;
      }
    }
  }
}
