import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter/services.dart';
import 'package:morebettergakujo_flutter/src/gakujo_download_history_store.dart';
import 'package:morebettergakujo_flutter/src/gakujo_download_request.dart';
import 'package:morebettergakujo_flutter/src/gakujo_download_service.dart';
import 'package:test/test.dart';

import 'support/delayed_memory_secure_storage.dart';

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  test('normal storage ignores backup retention overrides and malformed records',
      () async {
    final now = DateTime.now().toIso8601String();
    FlutterSecureStorage.setMockInitialValues({
      'more_better_gakujo_download_history': jsonEncode([
        {'fileName': 'invalid.pdf', 'savedAt': 'not a date'},
        {'fileName': 'kept.pdf', 'savedAt': now},
      ]),
      'more_better_gakujo_failed_downloads': jsonEncode([
        {'id': 'unusable', 'request': [], 'failedAt': now},
        {
          'id': 'kept',
          'request': {'url': 'https://example.invalid/download'},
          'failedAt': now,
        },
        false,
      ]),
    });
    final store = _ExcludeEveryBackupEntryStore();
    await store.compact();
    expect((await store.load()).single.fileName, 'kept.pdf');
    expect((await store.loadFailedDownloads()).single.id, 'kept');
  });

  for (final course in ['', ' \t ']) {
    final label = course.isEmpty ? 'empty' : 'whitespace';
    test('blank-course retries match after reload ($label)', () async {
      final request = GakujoDownloadRequest(
        url: 'https://gakujo.iess.niigata-u.ac.jp/download',
        method: 'POST',
        courseName: course,
        fileName: 'notes.pdf',
        formFields: const {'id': '42'},
      );
      await GakujoDownloadHistoryStore().addFailedDownload(
        request: request,
        errorMessage: 'first failure',
      );

      final reloadedStore = GakujoDownloadHistoryStore();
      final restored = (await reloadedStore.loadFailedDownloads()).single;
      expect(restored.request.courseName, '未分類');
      await reloadedStore.addFailedDownload(
        request: request,
        errorMessage: 'retry failure',
      );
      final entries = await GakujoDownloadHistoryStore().loadFailedDownloads();
      expect(entries, hasLength(1));
      expect(entries.single.errorMessage, 'retry failure');
      expect(entries.single.request.formFields, request.formFields);

      await reloadedStore.addFailedDownload(
        request: restored.request,
        errorMessage: 'restored retry failure',
      );
      final retried = await GakujoDownloadHistoryStore().loadFailedDownloads();
      expect(retried, hasLength(1));
      expect(retried.single.errorMessage, 'restored retry failure');
    });
  }

  for (final name in ['授業:資料.pdf', '講義資料', 'ダウンロード', '  notes.pdf  ']) {
    test('retry identity survives stored file name normalization: $name', () async {
      final request = GakujoDownloadRequest(
        url: 'https://example.invalid/handout.pdf',
        method: 'GET',
        fileName: name,
        courseName: 'A',
        formFields: const {},
      );
      final store = GakujoDownloadHistoryStore();
      await store.addFailedDownload(request: request, errorMessage: 'first');
      await store.addFailedDownload(request: request, errorMessage: 'again');
      expect((await store.loadFailedDownloads()).single.errorMessage, 'again');
      await store.removeRetryableFailuresForRequest(request);
      expect(await store.loadFailedDownloads(), isEmpty);
    });
  }

  test('missing retry and discarded history do not rewrite storage', () async {
    final storage = _CountingStorage();
    final store = GakujoDownloadHistoryStore(secureStorage: storage);
    await store.removeFailedDownload('already removed');
    expect(storage.writes, 0);
    final now = DateTime.now();
    await store.replaceHistory([
      for (var i = 0; i < 100; i++)
        GakujoDownloadHistoryEntry(
          fileName: '$i.pdf', courseName: 'B', savedAt: now.subtract(Duration(minutes: i)),
        ),
    ]);
    await store.add(GakujoDownloadHistoryEntry(
      fileName: 'late.pdf', courseName: 'B', savedAt: now.subtract(const Duration(days: 1)),
    ));
    await store.add(GakujoDownloadHistoryEntry(fileName: '', courseName: 'B', savedAt: now));
    expect(storage.writes, 1);
    expect((await store.load()).last.fileName, '99.pdf');
  });

  test('failed retries retain repeated values and distinguish their order', () async {
    final store = GakujoDownloadHistoryStore();
    GakujoDownloadRequest request(List<List<String>> pairs) => GakujoDownloadRequest(
      url: 'https://gakujo.iess.niigata-u.ac.jp/download',
      method: 'POST', courseName: 'Physics', fileName: 'notes.pdf',
      formFields: const {'id': 'B'}, formFieldPairs: pairs,
    );
    const pairs = [['id', 'A'], ['id', 'B']];
    await store.addFailedDownload(request: request(pairs), errorMessage: 'first');
    await store.addFailedDownload(request: request(pairs), errorMessage: 'retry');
    await store.addFailedDownload(
      request: request(const [['id', 'B'], ['id', 'A']]), errorMessage: 'other');
    final entries = await store.loadFailedDownloads();
    expect(entries, hasLength(2));
    expect(entries.singleWhere((entry) => entry.errorMessage == 'retry')
        .request.orderedFormFields, pairs);
    for (final entry in entries) {
      final exported = entry.toExternalJson();
      expect((exported['request'] as Map), isNot(contains('formFieldPairs')));
      expect(GakujoFailedDownloadEntry.fromExternalJson(entry.toJson())
          .request.orderedFormFields, isEmpty);
    }
  });

  test('download history entries round-trip through json', () {
    final savedAt = DateTime.utc(2026, 6, 26, 12, 30);
    final entry = GakujoDownloadHistoryEntry(
      fileName: '資料.pdf',
      courseName: '',
      savedAt: savedAt,
      location: '/Downloads/資料.pdf',
    );

    final restored = GakujoDownloadHistoryEntry.fromJson(entry.toJson());

    expect(restored.fileName, '資料.pdf');
    expect(restored.displayCourseName, '未分類');
    expect(restored.savedAt, savedAt);
    expect(restored.location, '/Downloads/資料.pdf');
  });

  test('download history normalizes blank locations', () {
    final restored = GakujoDownloadHistoryEntry.fromJson({
      'fileName': '資料.pdf',
      'courseName': '情報リテラシー',
      'savedAt': '2026-06-26T12:30:00.000Z',
      'location': '   ',
    });

    expect(restored.location, isNull);
  });

  test('replaceHistory drops empty file names before writing', () async {
    final store = GakujoDownloadHistoryStore();

    await store.replaceHistory([
      GakujoDownloadHistoryEntry(
        fileName: '',
        courseName: '情報リテラシー',
        savedAt: DateTime.now(),
      ),
      GakujoDownloadHistoryEntry(
        fileName: '資料.pdf',
        courseName: '情報リテラシー',
        savedAt: DateTime.now(),
      ),
    ]);

    final entries = await store.load();
    expect(entries, hasLength(1));
    expect(entries.single.fileName, '資料.pdf');
  });

  test('load drops stale download history entries', () async {
    final store = GakujoDownloadHistoryStore();

    await store.replaceHistory([
      GakujoDownloadHistoryEntry(
        fileName: '古い資料.pdf',
        courseName: '情報リテラシー',
        savedAt: DateTime.now().subtract(const Duration(days: 220)),
      ),
      GakujoDownloadHistoryEntry(
        fileName: '最近の資料.pdf',
        courseName: '情報リテラシー',
        savedAt: DateTime.now().subtract(const Duration(days: 20)),
      ),
    ]);

    final entries = await store.load();
    expect(entries, hasLength(1));
    expect(entries.single.fileName, '最近の資料.pdf');
  });

  test('replaceHistory keeps newest entries when imported old-first', () async {
    final store = GakujoDownloadHistoryStore();
    final base = DateTime.now().subtract(const Duration(days: 1));

    await store.replaceHistory([
      for (var i = 0; i < 105; i += 1)
        GakujoDownloadHistoryEntry(
          fileName: '資料-$i.pdf',
          courseName: '情報リテラシー',
          savedAt: base.add(Duration(minutes: i)),
        ),
    ]);

    final entries = await store.load();
    expect(entries, hasLength(100));
    expect(entries.first.fileName, '資料-104.pdf');
    expect(entries.last.fileName, '資料-5.pdf');
  });

  test('late or invalid additions cannot evict a newer download', () async {
    final store = GakujoDownloadHistoryStore();
    final now = DateTime.now();
    await store.replaceHistory([
      for (var i = 0; i < 100; i++)
        GakujoDownloadHistoryEntry(
          fileName: '$i.pdf',
          courseName: '',
          savedAt: now.subtract(Duration(minutes: i)),
        ),
    ]);
    for (final name in ['late.pdf', ' ']) {
      await store.add(GakujoDownloadHistoryEntry(
        fileName: name,
        courseName: '',
        savedAt: name.trim().isEmpty ? now : now.subtract(const Duration(days: 1)),
      ));
      final entries = await store.load();
      expect(entries, hasLength(100));
      expect(entries.last.fileName, '99.pdf');
    }
  });

  test('startup compaction skips unchanged and absent keys', () async {
    final storage = _CountingStorage();
    final store = GakujoDownloadHistoryStore(secureStorage: storage);
    await store.compact();
    expect(storage.writes, 0);
    await store.add(GakujoDownloadHistoryEntry(
      fileName: 'a.pdf',
      courseName: 'A',
      savedAt: DateTime.now(),
    ));
    await store.addFailedDownload(
      request: GakujoDownloadRequest(
        url: 'https://example.invalid/download',
        method: 'GET',
        fileName: 'b.pdf',
        formFields: const {},
        courseName: 'B',
      ),
      errorMessage: 'timeout',
    );
    expect(storage.writes, 2);
    await store.compact();
    expect(storage.writes, 2);
  });

  test('compact removes stale stored history and keeps newest first', () async {
    const storage = FlutterSecureStorage();
    await storage.write(
      key: 'more_better_gakujo_download_history',
      value: jsonEncode([
        {
          'fileName': '古い資料.pdf',
          'courseName': '情報リテラシー',
          'savedAt': DateTime.now()
              .subtract(const Duration(days: 220))
              .toIso8601String(),
        },
        {
          'fileName': '新しい資料.pdf',
          'courseName': '情報リテラシー',
          'savedAt': DateTime.now()
              .subtract(const Duration(days: 1))
              .toIso8601String(),
        },
        {
          'fileName': '少し前の資料.pdf',
          'courseName': '情報リテラシー',
          'savedAt': DateTime.now()
              .subtract(const Duration(days: 20))
              .toIso8601String(),
        },
      ]),
    );

    final store = GakujoDownloadHistoryStore();
    await store.compact();

    final entries = await store.load();
    expect(entries.map((entry) => entry.fileName), ['新しい資料.pdf', '少し前の資料.pdf']);
    final raw = await storage.read(key: 'more_better_gakujo_download_history');
    expect(raw, isNot(contains('古い資料.pdf')));
  });

  test('download result reads optional saved location', () {
    final result = GakujoDownloadResult.fromMap({
      'fileName': 'report.pdf',
      'courseName': '情報リテラシー',
      'location': 'content://downloads/report.pdf',
    });

    expect(result.fileName, 'report.pdf');
    expect(result.courseName, '情報リテラシー');
    expect(result.location, 'content://downloads/report.pdf');
  });

  test('failed compaction holds the queue until its history write settles',
      () async {
    final storage = _FailingCompactionStorage();
    final store = GakujoDownloadHistoryStore(secureStorage: storage);
    final original = GakujoDownloadHistoryEntry(
      fileName: 'original.pdf',
      courseName: '',
      savedAt: DateTime.now(),
    );
    storage.values['more_better_gakujo_download_history'] =
        // Include a malformed record so compaction needs a real write.
        jsonEncode([original.toJson(), false]);
    var compactSettled = false;
    final compact = store.compact().whenComplete(() => compactSettled = true);
    final failure = expectLater(compact, throwsStateError);
    await storage.historyWriteStarted.future;
    await Future<void>.delayed(Duration.zero);
    var addSettled = false;
    final addition = store
        .add(GakujoDownloadHistoryEntry(
          fileName: 'later.pdf',
          courseName: '',
          savedAt: DateTime.now(),
        ))
        .whenComplete(() => addSettled = true);
    await Future<void>.delayed(Duration.zero);
    final releasedEarly = compactSettled || addSettled;
    storage.releaseHistoryWrite.complete();
    await failure;
    await addition;
    expect(storage.values['more_better_gakujo_download_history'],
        isNot(contains('false')));

    expect(releasedEarly, isFalse);
    expect((await store.load()).map((entry) => entry.fileName),
        containsAll(['original.pdf', 'later.pdf']));
  });

  test('download result treats null native response as cancellation', () {
    expect(
      () => GakujoDownloadResult.fromMap(null),
      throwsA(
        isA<PlatformException>()
            .having((error) => error.code, 'code', 'cancelled'),
      ),
    );
  });

  test('download result treats empty file name as cancellation', () {
    expect(
      () => GakujoDownloadResult.fromMap({'fileName': ''}),
      throwsA(
        isA<PlatformException>()
            .having((error) => error.code, 'code', 'cancelled'),
      ),
    );
  });

  test('failed download entries round-trip through json', () {
    final failedAt = DateTime.utc(2026, 6, 26, 13);
    final entry = GakujoFailedDownloadEntry(
      id: '1',
      request: const GakujoDownloadRequest(
        url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/download',
        method: 'POST',
        courseName: '情報リテラシー',
        fileName: '資料.pdf',
        formFields: {'id': '42'},
      ),
      failedAt: failedAt,
      errorMessage: 'timeout',
    );

    final restored = GakujoFailedDownloadEntry.fromJson(entry.toJson());

    expect(restored.id, '1');
    expect(restored.request.method, 'POST');
    expect(restored.request.courseName, '情報リテラシー');
    expect(restored.request.formFields, {'id': '42'});
    expect(restored.failedAt, failedAt);
    expect(restored.errorMessage, 'timeout');
  });

  test('failed download queue keeps only the newest matching request',
      () async {
    final store = GakujoDownloadHistoryStore();
    const request = GakujoDownloadRequest(
      url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/download',
      method: 'POST',
      courseName: '情報リテラシー',
      fileName: '資料.pdf',
      formFields: {'id': '42', 'token': 'abc'},
    );

    await store.addFailedDownload(
      request: request,
      errorMessage: 'timeout',
    );
    await store.addFailedDownload(
      request: request,
      errorMessage: 'network error',
    );

    final entries = await store.loadFailedDownloads();
    expect(entries, hasLength(1));
    expect(entries.single.errorMessage, 'network error');
  });

  test('failed download queue preserves and deduplicates unresolved names',
      () async {
    final store = GakujoDownloadHistoryStore();
    const request = GakujoDownloadRequest(
      url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/campussquare.do',
      method: 'POST',
      courseName: 'x',
      fileName: '',
      formFields: {},
    );

    await store.addFailedDownload(
      request: request,
      errorMessage: 'timeout',
    );
    await store.addFailedDownload(
      request: request,
      errorMessage: 'network error',
    );

    final entries = await store.loadFailedDownloads();
    expect(entries, hasLength(1));
    expect(entries.single.request.fileName, isEmpty);
    expect(entries.single.errorMessage, 'network error');
  });

  test('failed download queue treats different form fields separately',
      () async {
    final store = GakujoDownloadHistoryStore();
    const first = GakujoDownloadRequest(
      url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/download',
      method: 'POST',
      courseName: '情報リテラシー',
      fileName: '資料.pdf',
      formFields: {'id': '42'},
    );
    const second = GakujoDownloadRequest(
      url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/download',
      method: 'POST',
      courseName: '情報リテラシー',
      fileName: '資料.pdf',
      formFields: {'id': '43'},
    );

    await store.addFailedDownload(request: first, errorMessage: 'first');
    await store.addFailedDownload(request: second, errorMessage: 'second');

    expect(await store.loadFailedDownloads(), hasLength(2));
  });

  test('failed download queue distinguishes separator characters in fields',
      () async {
    final store = GakujoDownloadHistoryStore();
    const first = GakujoDownloadRequest(
      url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/download',
      method: 'POST',
      courseName: 'course',
      fileName: 'material.pdf',
      formFields: {'a': 'x', 'b': 'y'},
    );
    const second = GakujoDownloadRequest(
      url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/download',
      method: 'POST',
      courseName: 'course',
      fileName: 'material.pdf',
      formFields: {'a': 'x\u001eb\u001f=y'},
    );

    await store.addFailedDownload(request: first, errorMessage: 'first');
    await store.addFailedDownload(request: second, errorMessage: 'second');

    final entries = await store.loadFailedDownloads();
    expect(entries, hasLength(2));
    expect(entries.map((entry) => entry.request.formFields),
        containsAll([first.formFields, second.formFields]));
  });

  test('failed download queue ignores form field insertion order', () async {
    final store = GakujoDownloadHistoryStore();
    const first = GakujoDownloadRequest(
      url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/download',
      method: 'POST',
      courseName: 'course',
      fileName: 'material.pdf',
      formFields: {'a': 'x', 'b': 'y'},
    );
    const reordered = GakujoDownloadRequest(
      url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/download',
      method: 'POST',
      courseName: 'course',
      fileName: 'material.pdf',
      formFields: {'b': 'y', 'a': 'x'},
    );

    await store.addFailedDownload(request: first, errorMessage: 'first');
    await store.addFailedDownload(
      request: reordered,
      errorMessage: 'reordered',
    );

    final entries = await store.loadFailedDownloads();
    expect(entries, hasLength(1));
    expect(entries.single.errorMessage, 'reordered');
  });

  test('failed download queue distinguishes ambiguous course names', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final store = GakujoDownloadHistoryStore();
    for (final ambiguous in [false, true]) {
      await store.addFailedDownload(
        request: GakujoDownloadRequest(
          url: 'https://gakujo.iess.niigata-u.ac.jp/file',
          method: 'GET',
          fileName: 'notes.pdf',
          courseName: 'Course',
          courseNameAmbiguous: ambiguous,
          formFields: const {},
        ),
        errorMessage: 'failed',
      );
    }
    expect(
      (await store.loadFailedDownloads()).map(
        (entry) => entry.request.courseNameAmbiguous,
      ),
      unorderedEquals([false, true]),
    );
  });

  test('failed download queue ignores method case', () async {
    final store = GakujoDownloadHistoryStore();
    const lowerCase = GakujoDownloadRequest(
      url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/download',
      method: 'post',
      courseName: 'course',
      fileName: 'material.pdf',
      formFields: {'a': 'x'},
    );
    const upperCase = GakujoDownloadRequest(
      url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/download',
      method: 'POST',
      courseName: 'course',
      fileName: 'material.pdf',
      formFields: {'a': 'x'},
    );

    await store.addFailedDownload(
      request: lowerCase,
      errorMessage: 'lowercase',
    );
    await store.addFailedDownload(
      request: upperCase,
      errorMessage: 'uppercase',
    );

    final entries = await store.loadFailedDownloads();
    expect(entries, hasLength(1));
    expect(entries.single.errorMessage, 'uppercase');
  });

  test('replaceFailedDownloads drops unusable imported entries', () async {
    final store = GakujoDownloadHistoryStore();

    await store.replaceFailedDownloads([
      GakujoFailedDownloadEntry(
        id: '',
        request: const GakujoDownloadRequest(
          url: 'https://gakujo.iess.niigata-u.ac.jp/a.pdf',
          method: 'GET',
          courseName: '',
          fileName: 'a.pdf',
          formFields: {},
        ),
        failedAt: DateTime.now(),
        errorMessage: 'missing id',
      ),
      GakujoFailedDownloadEntry(
        id: 'missing-url',
        request: const GakujoDownloadRequest(
          url: '',
          method: 'GET',
          courseName: '',
          fileName: 'b.pdf',
          formFields: {},
        ),
        failedAt: DateTime.now(),
        errorMessage: 'missing url',
      ),
      GakujoFailedDownloadEntry(
        id: 'valid',
        request: const GakujoDownloadRequest(
          url: 'https://gakujo.iess.niigata-u.ac.jp/b.pdf',
          method: 'GET',
          courseName: '',
          fileName: 'b.pdf',
          formFields: {},
        ),
        failedAt: DateTime.now(),
        errorMessage: 'network',
      ),
    ]);

    final entries = await store.loadFailedDownloads();
    expect(entries, hasLength(1));
    expect(entries.single.id, 'valid');
  });

  test('replaceFailedDownloads keeps newest entries when imported old-first',
      () async {
    final store = GakujoDownloadHistoryStore();
    final base = DateTime.now().subtract(const Duration(days: 1));

    await store.replaceFailedDownloads([
      for (var i = 0; i < 35; i += 1)
        GakujoFailedDownloadEntry(
          id: 'failed-$i',
          request: GakujoDownloadRequest(
            url: 'https://gakujo.iess.niigata-u.ac.jp/$i.pdf',
            method: 'GET',
            courseName: '',
            fileName: '$i.pdf',
            formFields: const {},
          ),
          failedAt: base.add(Duration(minutes: i)),
          errorMessage: 'network',
        ),
    ]);

    final entries = await store.loadFailedDownloads();
    expect(entries, hasLength(30));
    expect(entries.first.id, 'failed-34');
    expect(entries.last.id, 'failed-5');
  });

  test('loadFailedDownloads drops stale failed entries', () async {
    final store = GakujoDownloadHistoryStore();

    await store.replaceFailedDownloads([
      GakujoFailedDownloadEntry(
        id: 'old',
        request: const GakujoDownloadRequest(
          url: 'https://gakujo.iess.niigata-u.ac.jp/old.pdf',
          method: 'GET',
          courseName: '',
          fileName: 'old.pdf',
          formFields: {},
        ),
        failedAt: DateTime.now().subtract(const Duration(days: 45)),
        errorMessage: 'timeout',
      ),
      GakujoFailedDownloadEntry(
        id: 'recent',
        request: const GakujoDownloadRequest(
          url: 'https://gakujo.iess.niigata-u.ac.jp/recent.pdf',
          method: 'GET',
          courseName: '',
          fileName: 'recent.pdf',
          formFields: {},
        ),
        failedAt: DateTime.now().subtract(const Duration(days: 10)),
        errorMessage: 'network',
      ),
    ]);

    final entries = await store.loadFailedDownloads();
    expect(entries, hasLength(1));
    expect(entries.single.id, 'recent');
  });

  test('concurrent history additions keep both downloads', () async {
    final storage = DelayedMemorySecureStorage(
      readDelay: const Duration(milliseconds: 20),
    );
    final store = GakujoDownloadHistoryStore(secureStorage: storage);
    final savedAt = DateTime.now();

    await Future.wait([
      store.add(
        GakujoDownloadHistoryEntry(
          fileName: '資料A.pdf',
          courseName: '科目A',
          savedAt: savedAt,
        ),
      ),
      store.add(
        GakujoDownloadHistoryEntry(
          fileName: '資料B.pdf',
          courseName: '科目B',
          savedAt: savedAt.add(const Duration(milliseconds: 1)),
        ),
      ),
    ]);

    final entries = await store.load();
    expect(entries.map((entry) => entry.fileName), {'資料A.pdf', '資料B.pdf'});
  });
}

class _ExcludeEveryBackupEntryStore extends GakujoDownloadHistoryStore {
  @override
  bool retainsBackupEntry(Object entry) => false;
}

class _CountingStorage extends DelayedMemorySecureStorage {
  _CountingStorage() : super(readDelay: Duration.zero);

  int writes = 0;

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) {
    writes++;
    return super.write(key: key, value: value);
  }
}

class _FailingCompactionStorage extends DelayedMemorySecureStorage {
  _FailingCompactionStorage() : super(readDelay: Duration.zero);

  final historyWriteStarted = Completer<void>();
  final releaseHistoryWrite = Completer<void>();

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (key == 'more_better_gakujo_failed_downloads') {
      await historyWriteStarted.future;
      throw StateError('failed-download read failed');
    }
    return super.read(key: key);
  }

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (key == 'more_better_gakujo_download_history' &&
        !historyWriteStarted.isCompleted) {
      historyWriteStarted.complete();
      await releaseHistoryWrite.future;
    }
    await super.write(key: key, value: value);
  }
}
