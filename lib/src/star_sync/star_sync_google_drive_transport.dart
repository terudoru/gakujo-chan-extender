import 'dart:convert';
import 'dart:io';
import 'dart:math';

import '../drive_planner_handoff.dart';
import 'star_sync_quota_meter.dart';
import 'star_sync_transport.dart';

typedef StarSyncAccessTokenProvider = Future<String> Function({
  bool forceRefresh,
});

class StarSyncGoogleDriveTransport implements StarSyncTransport {
  StarSyncGoogleDriveTransport({
    required this.accessToken,
    HttpClient Function()? httpClientFactory,
    Uri? apiBase,
    Future<void> Function(Duration)? delay,
    Random? random,
    StarSyncQuotaMeter? quotaMeter,
    this.automatic = false,
    this.checkCurrent,
  }) : _client = (httpClientFactory ?? HttpClient.new)(),
       _apiBase = apiBase ?? Uri.parse('https://www.googleapis.com'),
       _delay = delay ?? Future<void>.delayed,
       _random = random ?? Random(),
       _quotaMeter = quotaMeter ?? StarSyncQuotaMeter.shared {
    validateStarSyncEndpoint(_apiBase);
  }

  final StarSyncAccessTokenProvider accessToken;
  final void Function()? checkCurrent;
  bool automatic;
  final StarSyncQuotaMeter _quotaMeter;
  final HttpClient _client;
  final Uri _apiBase;
  final Future<void> Function(Duration) _delay;
  final Map<String, List<_DriveFile>> _files = {};
  final Map<String, _DriveFile> _plannerReads = {};
  final Random _random;
  bool _loaded = false;

  Uri _uri(String path, [Map<String, String> query = const {}]) {
    final base = _apiBase.path.replaceFirst(RegExp(r'/+$'), '');
    return _apiBase.replace(path: '$base$path', queryParameters: query);
  }

  Future<StarSyncHttpResponse> _request(
    String method,
    Uri uri, {
    Map<String, String> headers = const {},
    List<int> body = const [],
    int maxBytes = starSyncDefaultMaxBytes,
    void Function()? beforeSend,
    Future<void> Function()? beforeAttempt,
  }) async {
    checkCurrent?.call();
    beforeSend?.call();
    var token = await accessToken();
    var refreshed = false;
    var retries = 0;
    while (true) {
      // A guarded upload can be cancelled during token, quota or retry waits.
      beforeSend?.call();
      final cost = method != 'GET'
          ? 50
          : uri.path.endsWith('/files')
          ? 100
          : uri.queryParameters['alt'] == 'media'
          ? 200
          : 5;
      await _quotaMeter.charge(cost, automatic: automatic);
      if (beforeAttempt != null) await beforeAttempt();
      final response = await starSyncRequest(
        _client,
        method,
        uri,
        headers: {...headers, 'authorization': 'Bearer $token'},
        body: body,
        maxBytes: maxBytes,
        beforeSend: () {
          checkCurrent?.call();
          beforeSend?.call();
        },
      );
      if (response.statusCode == 401 && !refreshed) {
        token = await accessToken(forceRefresh: true);
        refreshed = true;
        continue;
      }
      final retryable =
          response.statusCode == 429 ||
          response.statusCode >= 500 && response.statusCode < 600 ||
          isGoogleDriveRateLimit(response);
      if (retryable) {
        if (retries == 3) {
          throw StarSyncTransportException(
            StarSyncTransportErrorKind.server,
            'HTTP request failed (${response.statusCode})',
            statusCode: response.statusCode,
          );
        }
        await _delay(
          Duration(seconds: 1 << retries, milliseconds: _random.nextInt(1001)),
        );
        retries++;
        continue;
      }
      if (response.statusCode == 403 &&
          googleDriveErrorReason(response) == 'storageQuotaExceeded') {
        throw const StarSyncTransportException(
          StarSyncTransportErrorKind.storageFull,
          'Google Drive storage is full',
          statusCode: 403,
        );
      }
      if (response.statusCode == 403) {
        final reason = googleDriveErrorReason(response);
        if (reason == 'dailyLimitExceeded' || reason == 'domainPolicy') {
          throw StarSyncTransportException(
            reason == 'domainPolicy'
                ? StarSyncTransportErrorKind.driveDisabled
                : StarSyncTransportErrorKind.server,
            'Google Drive request rejected ($reason)',
            statusCode: 403,
          );
        }
      }
      return response;
    }
  }

  Future<void> _refresh({String? plannerName}) async {
    final found = <String, List<_DriveFile>>{};
    final seen = <String>{};
    String? token;
    do {
      final response = await _request(
        'GET',
        _uri('/drive/v3/files', {
          'spaces': 'appDataFolder',
          'q': plannerName == null ? 'trashed=false' : "trashed=false and name='$plannerName'",
          'pageSize': '1000',
          'fields': 'nextPageToken,incompleteSearch,files(id,name,version,md5Checksum,modifiedTime,size,createdTime,spaces)',
          'pageToken': ?token,
        }),
      );
      checkStarSyncStatus(response.statusCode);
      try {
        final data =
            jsonDecode(utf8.decode(response.bytes)) as Map<String, dynamic>;
        if (data['incompleteSearch'] == true) throw const FormatException();
        final items = data['files'] as List;
        for (final item in items) {
          final file = _DriveFile.fromJson(item as Map<String, dynamic>);
          if (plannerName != null && file.name != plannerName) continue;
          if (isPlannerInquiryName(file.name) &&
              !(item['spaces'] is List &&
                  (item['spaces'] as List).contains('appDataFolder'))) {
            continue;
          }
          found.putIfAbsent(file.name, () => []).add(file);
        }
        token = data['nextPageToken'] as String?;
        if (token != null && (token.isEmpty || !seen.add(token))) {
          throw const FormatException();
        }
      } on FormatException {
        throw const StarSyncTransportException(
          StarSyncTransportErrorKind.invalidResponse,
          'Invalid Google Drive response',
        );
      } on TypeError {
        throw const StarSyncTransportException(
          StarSyncTransportErrorKind.invalidResponse,
          'Invalid Google Drive response',
        );
      }
    } while (token != null);
    for (final files in found.values) {
      files.sort((a, b) {
        final byTime = isPlannerInquiryName(a.name)
            ? (b.modified ?? b.created).compareTo(a.modified ?? a.created)
            : a.created.compareTo(b.created);
        return byTime == 0 ? a.id.compareTo(b.id) : byTime;
      });
    }
    if (plannerName == null) {
      _files
        ..clear()
        ..addAll(found);
      _loaded = true;
    } else {
      _files[plannerName] = found[plannerName] ?? [];
    }
  }

  Future<List<_DriveFile>> _lookup(String path) async {
    if (!_loaded) await _refresh();
    return _files[path] ?? [];
  }

  @override
  Future<void> ensureDirectory(String path) async {
    validateStarSyncPath(path);
  }

  @override
  Future<List<StarSyncRemoteEntry>> list(String directory) async {
    validateStarSyncPath(directory);
    if (!_loaded) await _refresh();
    final prefix = '$directory/';
    final result = <StarSyncRemoteEntry>[];
    for (final entry in _files.entries) {
      if (!entry.key.startsWith(prefix)) continue;
      final leaf = entry.key.substring(prefix.length);
      if (leaf.isEmpty || leaf.contains('/')) continue;
      try {
        validateStarSyncPath(leaf);
      } on ArgumentError {
        continue;
      }
      final file = entry.value.first;
      result.add(
        StarSyncRemoteEntry(
          path: file.name,
          etag: file.etag,
          lastModified: file.modified,
          size: file.size,
        ),
      );
    }
    return result;
  }

  @override
  Future<StarSyncRemoteObject?> get(
    String path, {
    int maxBytes = starSyncDefaultMaxBytes,
  }) async {
    validateStarSyncPath(path);
    final planner = isPlannerInquiryName(path);
    if (planner) {
      _plannerReads.remove(path);
      await _refresh(plannerName: path);
    }
    final files = planner ? _files[path]! : await _lookup(path);
    if (files.isEmpty) return null;
    final file = files.first;
    final response = await _request(
      'GET',
      _uri('/drive/v3/files/${Uri.encodeComponent(file.id)}', {'alt': 'media'}),
      maxBytes: maxBytes,
    );
    if (response.statusCode == 404) {
      _files.remove(path);
      return null;
    }
    checkStarSyncStatus(response.statusCode);
    if (planner) _plannerReads[path] = file;
    return StarSyncRemoteObject(bytes: response.bytes, etag: file.etag);
  }

  @override
  Future<void> put(
    String path,
    List<int> bytes, {
    bool createOnly = false,
    void Function()? beforeSend,
  }) async {
    validateStarSyncPath(path);
    final planner = isPlannerInquiryName(path);
    if (createOnly) await _refresh(plannerName: planner ? path : null);
    final read = _plannerReads[path];
    if (planner && !createOnly && read?.etag == null) throw const PlannerDriveConflict();
    final files = planner
        ? (createOnly ? _files[path]! : [read!])
        : await _lookup(path);
    if (files.isNotEmpty) {
      if (createOnly) {
        if (planner) throw const PlannerDriveConflict();
        throw const StarSyncTransportException(
          StarSyncTransportErrorKind.alreadyExists,
          'File already exists',
        );
      }
      final response = await _request(
        'PATCH',
        _uri('/upload/drive/v3/files/${Uri.encodeComponent(files.first.id)}', {
          'uploadType': 'media',
          'fields': 'id,name,version,md5Checksum,modifiedTime,size,createdTime',
        }),
        headers: {
          'content-type': isPlannerInquiryName(path)
              ? 'application/json'
              : 'application/octet-stream',
        },
        body: bytes,
        beforeSend: beforeSend,
        beforeAttempt: planner ? () async {
          // Compare the Drive revision again after token/quota waits and on a retry.
          await _refresh(plannerName: path);
          if (_files[path]!.firstOrNull?.etag != read!.etag) {
            throw const PlannerDriveConflict();
          }
        } : null,
      );
      checkStarSyncStatus(response.statusCode);
      _files[path]![0] = _updatedFile(response, path, files.first);
      if (planner) _plannerReads.remove(path);
      return;
    }
    final id = await _generateFileId(beforeSend);
    final random = Random.secure();
    final boundary =
        'star_sync_${List.generate(24, (_) => random.nextInt(16).toRadixString(16)).join()}';
    final metadata = jsonEncode({
      'id': id,
      'name': path,
      'parents': ['appDataFolder'],
      if (isPlannerInquiryName(path)) 'mimeType': 'application/json',
    });
    final mediaType = isPlannerInquiryName(path)
        ? 'application/json'
        : 'application/octet-stream';
    final body = <int>[
      ...utf8.encode(
        '--$boundary\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n'
        '$metadata\r\n--$boundary\r\nContent-Type: $mediaType\r\n\r\n',
      ),
      ...bytes,
      ...utf8.encode('\r\n--$boundary--\r\n'),
    ];
    const fields = 'id,name,version,md5Checksum,modifiedTime,size,createdTime';
    var response = await _request(
      'POST',
      _uri('/upload/drive/v3/files', {
        'uploadType': 'multipart',
        'fields': fields,
      }),
      headers: {'content-type': 'multipart/related; boundary=$boundary'},
      body: body,
      beforeSend: beforeSend,
      beforeAttempt: planner && createOnly
          ? () async {
              await _refresh(plannerName: path);
              // An earlier attempt may already have created this file.
              if (_files[path]!.any((file) => file.id != id)) {
                throw const PlannerDriveConflict();
              }
            }
          : null,
    );
    if (response.statusCode == 409) {
      response = await _request(
        'GET',
        _uri('/drive/v3/files/${Uri.encodeComponent(id)}', {'fields': fields}),
      );
    }
    checkStarSyncStatus(response.statusCode);
    try {
      final data = jsonDecode(utf8.decode(response.bytes));
      if (data is! Map || data['id'] != id || data['name'] != path) {
        throw const FormatException();
      }
    } on FormatException {
      throw const StarSyncTransportException(
        StarSyncTransportErrorKind.invalidResponse,
        'Invalid Google Drive response',
      );
    }
    _files[path] = [_updatedFile(response, path, null)];
    if (createOnly) {
      await _refresh(plannerName: planner ? path : null);
      final current = _files[path];
      if (current == null || current.isEmpty) {
        throw const StarSyncTransportException(
          StarSyncTransportErrorKind.invalidResponse,
          'Created file missing from Google Drive listing',
        );
      }
      if (current.first.id != id) {
        if (planner) throw const PlannerDriveConflict();
        await _deleteId(id);
        _files[path]?.removeWhere((file) => file.id == id);
        throw const StarSyncTransportException(
          StarSyncTransportErrorKind.alreadyExists,
          'File already exists',
        );
      }
    }
  }

  Future<String> _generateFileId(void Function()? beforeSend) async {
    final response = await _request(
      'GET',
      _uri('/drive/v3/files/generateIds', {
        'count': '1',
        'space': 'appDataFolder',
      }),
      beforeSend: beforeSend,
    );
    checkStarSyncStatus(response.statusCode);
    try {
      if (jsonDecode(utf8.decode(response.bytes))
          case {'ids': [final String id]} when id.isNotEmpty) {
        return id;
      }
    } on FormatException {
      // Report malformed JSON and missing IDs the same way.
    }
    throw const StarSyncTransportException(
      StarSyncTransportErrorKind.invalidResponse,
      'Invalid Google Drive response',
    );
  }

  _DriveFile _updatedFile(
    StarSyncHttpResponse response,
    String path,
    _DriveFile? previous,
  ) {
    try {
      final json =
          jsonDecode(utf8.decode(response.bytes)) as Map<String, dynamic>;
      return _DriveFile.fromJson({
        'id': json['id'] ?? previous?.id,
        'name': path,
        'createdTime':
            json['createdTime'] ??
            previous?.created.toUtc().toIso8601String() ??
            DateTime.now().toUtc().toIso8601String(),
        'modifiedTime': json['modifiedTime'],
        'size': json['size'],
        'version': json['version'],
        'md5Checksum': json['md5Checksum'],
      });
    } on Object {
      throw const StarSyncTransportException(
        StarSyncTransportErrorKind.invalidResponse,
        'Invalid Google Drive response',
      );
    }
  }

  Future<void> _deleteId(String id) async {
    final response = await _request(
      'DELETE',
      _uri('/drive/v3/files/${Uri.encodeComponent(id)}'),
    );
    if (response.statusCode != 404) checkStarSyncStatus(response.statusCode);
  }

  @override
  Future<void> delete(String path) async {
    validateStarSyncPath(path);
    await _lookup(path);
    for (final file in _files[path] ?? <_DriveFile>[]) {
      await _deleteId(file.id);
    }
    _files.remove(path);
  }

  @override
  void close() => _client.close(force: true);
}

class _DriveFile {
  _DriveFile.fromJson(Map<String, dynamic> json)
    : id = json['id'] as String,
      name = json['name'] as String,
      created = DateTime.parse(json['createdTime'] as String),
      modified = DateTime.tryParse(json['modifiedTime'] as String? ?? ''),
      size = int.tryParse(json['size'] as String? ?? ''),
      _revision = (json['version'] ?? json['md5Checksum']) as String?;

  final String id;
  final String name;
  final DateTime created;
  final DateTime? modified;
  final int? size;
  final String? _revision;

  String? get etag => _revision == null ? null : '$id:$_revision';
}
