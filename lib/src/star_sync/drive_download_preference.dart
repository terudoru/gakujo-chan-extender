import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../secure_storage_factory.dart';

class DriveDownloadPreference {
  DriveDownloadPreference({FlutterSecureStorage? storage})
    : _storage = storage ?? SecureStorageFactory.create();

  static const key = 'drive_downloads_preference';
  final FlutterSecureStorage _storage;
  bool enabled = false;
  String? boundAccount;
  String? boundGoogleEmail;
  String? folderId;
  String? folderName;
  String? folderEmail;

  Future<void> load(File legacyFile) async {
    // A reload after storage recovery may find a different account or no
    // preference at all. Never reuse an old binding while it is unresolved.
    _reset();
    final raw = await _storage.read(key: key);
    if (raw != null) {
      final data = jsonDecode(raw) as Map<String, dynamic>;
      try {
        boundAccount = data['boundAccount'] as String?;
        boundGoogleEmail = data['boundGoogleEmail'] as String?;
        folderId = data['folderId'] as String?;
        folderName = data['folderName'] as String?;
        folderEmail = data['folderEmail'] as String?;
        enabled = data['enabled'] == true;
      } on TypeError {
        _reset();
        rethrow;
      }
    } else if (await legacyFile.exists()) {
      // The old toggle has no account identity, so it cannot be trusted on.
      final legacyEnabled = await legacyFile.readAsString() == 'true';
      await save(legacyEnabled, null);
    }
    if (await legacyFile.exists()) await legacyFile.delete();
  }

  Future<void> save(bool value, String? account, [String? googleEmail]) async {
    await _storage.write(
      key: key,
      value: jsonEncode({
        'enabled': value,
        'boundAccount': account,
        'boundGoogleEmail': googleEmail,
        'folderId': folderId,
        'folderName': folderName,
        'folderEmail': folderEmail,
      }),
    );
    enabled = value;
    boundAccount = account;
    boundGoogleEmail = googleEmail;
  }

  Future<void> saveFolder(String? id, String? name, String? email) async {
    await _storage.write(
      key: key,
      value: jsonEncode({
        'enabled': enabled,
        'boundAccount': boundAccount,
        'boundGoogleEmail': boundGoogleEmail,
        'folderId': id,
        'folderName': id == null ? null : name,
        'folderEmail': id == null ? null : email,
      }),
    );
    folderId = id;
    folderName = id == null ? null : name;
    folderEmail = id == null ? null : email;
  }

  String? folderIdFor(String? email) =>
      email != null && folderEmail == email ? folderId : null;

  String? folderNameFor(String? email) =>
      email != null && folderEmail == email ? folderName : null;

  Future<void> clear() async {
    await _storage.delete(key: key);
    _reset();
  }

  void _reset() {
    enabled = false;
    boundAccount = null;
    boundGoogleEmail = null;
    folderId = null;
    folderName = null;
    folderEmail = null;
  }

  bool matches(String? account, [String? googleEmail]) =>
      enabled &&
      account != null &&
      account == boundAccount &&
      googleEmail != null &&
      googleEmail == boundGoogleEmail;

  bool matchesUpload(
    String? account,
    String? googleEmail,
    String? originAccount,
    String? originGoogleEmail,
  ) =>
      matches(account, googleEmail) &&
      matches(originAccount, originGoogleEmail);
}

class DriveDownloadQueue {
  final _jobs = Queue<_DriveDownloadJob>();
  bool _running = false;
  int _generation = 0;

  int get generation => _generation;
  bool isCurrent(int generation) => generation == _generation;

  void cancel() {
    _generation++;
    while (_jobs.isNotEmpty) {
      unawaited(_cleanUp(_jobs.removeFirst()));
    }
  }

  void add(Future<void> Function(int) job, {Future<void> Function()? cleanUp}) {
    final generation = _generation;
    _jobs.add(_DriveDownloadJob(() => job(generation), cleanUp));
    if (!_running) unawaited(_drain());
  }

  Future<void> _drain() async {
    _running = true;
    try {
      while (_jobs.isNotEmpty) {
        final job = _jobs.removeFirst();
        try {
          await job.run();
        } on Object catch (error, stackTrace) {
          // One failed job must not leave later snapshots waiting indefinitely.
          developer.log('Drive upload job failed: ${error.runtimeType}',
              name: 'MoreBetterGakujo', stackTrace: stackTrace);
        } finally {
          await _cleanUp(job);
        }
      }
    } finally {
      _running = false;
    }
  }

  Future<void> _cleanUp(_DriveDownloadJob job) async {
    try {
      await job.cleanUp?.call();
    } on Object catch (error, stackTrace) {
      developer.log('Failed to remove a Google Drive upload snapshot',
          name: 'MoreBetterGakujo', error: error, stackTrace: stackTrace);
    }
  }
}

class _DriveDownloadJob {
  const _DriveDownloadJob(this.run, this.cleanUp);

  final Future<void> Function() run;
  final Future<void> Function()? cleanUp;
}
