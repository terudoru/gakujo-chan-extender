import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/gakujo_connector_syllabus.dart';

const _row = {
  'year': '2026',
  'courseCode': '260DA201',
  'title': '早期臨床実習IIB',
  'status': '許可',
  'credits': '1',
};
const _base = 'https://syllabus.niigata-u.ac.jp/syllabusHtml/2026';
const _url = '$_base/08/08_260DA201_ja_JP.html';
const _summary = {
  'keywords': ['歯科衛生士', '社会福祉士', '業務', '実習', 'バイタル'],
  'weights': [
    {'label': '提出レポート', 'percent': '60%'},
    {'label': '実習態度', 'percent': '40%'},
  ],
};

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;

  test(
    'offline generation is current and rejects ambiguous offerings',
    () async {
      for (final args in [
        ['tool/generate_connector_syllabus.mjs', '--check'],
        ['test/support/gakujo_connector_syllabus.mjs'],
      ]) {
        final result = await Process.run('node', args);
        expect(
          result.exitCode,
          0,
          reason: '${result.stdout}\n${result.stderr}',
        );
      }
    },
  );

  test(
    'returns only the selected fields and preserves order and repeats',
    () async {
      final rows = [
        {..._row, 'title': ' 早期　臨床実習 ⅡＢ ◆◇ ', 'status': '申請中'},
        {..._row, 'courseCode': '261G7011', 'title': '英語基礎Ｌ'},
        {..._row, 'courseCode': '260H2049', 'title': '西洋言語概説', 'status': '要確認'},
        {..._row, 'courseCode': '260DS217', 'title': 'ｺﾐｭﾆｹｰｼｮﾝ論Ⅰ'},
        _row,
      ];
      for (final summaries in [false, true]) {
        for (final urls in [false, true]) {
          final result = await readConnectorSyllabi(
            rows,
            summaries: summaries,
            urls: urls,
          );
          final first = {
            if (summaries) 'syllabus': _summary,
            if (urls) 'syllabusUrl': _url,
          };
          expect(result, [
            first,
            {
              if (summaries) 'syllabus': {},
              if (urls) 'syllabusUrl': '$_base/84/84_261G7011_ja_JP.html',
            },
            {
              if (summaries)
                'syllabus': {
                  'keywords': ['History of English', 'Sociolinguistics'],
                },
              if (urls) 'syllabusUrl': '$_base/01/01_260H2049_en_US.html',
            },
            {
              if (summaries)
                'syllabus': {
                  'keywords': ['Communication in English', 'General health'],
                  'weights': [
                    {'label': 'Written examination', 'percent': '75%'},
                    {
                      'label': 'participation in class discussions',
                      'percent': '25%',
                    },
                  ],
                },
              if (urls) 'syllabusUrl': '$_base/08/08_260DS217_ja_JP.html',
            },
            first,
          ]);
        }
      }
    },
  );

  test(
    'no fallback by year, title, code, partial match or rejection',
    () async {
      final misses = [
        Map.of(_row)..remove('year'),
        Map.of(_row)..remove('courseCode'),
        Map.of(_row)..remove('title'),
        {..._row, 'year': '2025'},
        {..._row, 'courseCode': '260DA999'},
        {..._row, 'courseCode': '260DA202'},
        {..._row, 'courseCode': '260DA201?query'},
        {..._row, 'title': '早期臨床実習II'},
        {..._row, 'title': '早期臨床実習IIb'},
        {..._row, 'title': '◆早期臨床実習IIB'},
        {..._row, 'status': '不許可'},
      ];
      final result = await readConnectorSyllabi(
        [...misses, _row],
        summaries: true,
        urls: true,
      );
      expect(result, [
        for (final _ in misses) {'syllabus': {}},
        {'syllabus': _summary, 'syllabusUrl': _url},
      ]);
      expect(await readConnectorSyllabi(misses, summaries: false, urls: true), [
        for (final _ in misses) {},
      ]);
    },
  );

  test(
    'the Flutter asset agrees with every public catalog row and pack',
    () async {
      const source = 'course_planner/src';
      final catalog = jsonDecode(
        File('$source/catalog-2026.json').readAsStringSync(),
      ) as Map;
      final packs = <String, Map>{};
      for (final file in Directory(
        '$source/archive/content/packs',
      ).listSync().whereType<File>()) {
        if (!file.uri.pathSegments.last.startsWith('2026-')) continue;
        final pack = jsonDecode(file.readAsStringSync()) as Map;
        expect(pack['year'], '2026');
        packs[pack['department'] as String] = pack['courses'] as Map;
      }
      final courses = (catalog['courses'] as List).cast<Map>();
      final teachers = await readConnectorCatalog(
        (index) => [
          for (final course in courses)
            index.classTeacher('2026', course['code'], course['title']),
        ],
      );
      expect(teachers, hasLength(courses.length));
      final result = await readConnectorSyllabi(
        [
          for (final course in courses)
            {
              ..._row,
              'courseCode': course['code'] as String,
              'title': course['title'] as String,
            },
        ],
        summaries: true,
        urls: true,
      );
      expect(result, hasLength(courses.length));
      for (final (i, course) in courses.indexed) {
        final code = course['code'];
        expect(teachers[i] == course['teacher'], isTrue, reason: '$code');
        final department = course['department'];
        final record = packs[department]![code] as Map;
        final locale = record['en'] == true ? 'en_US' : 'ja_JP';
        expect(result[i], {
          'syllabus': {
            for (final key in ['keywords', 'topics', 'methods'])
              if (record.containsKey(key)) key: record[key],
            if (record['weights'] case final List pairs)
              'weights': [
                for (final pair in pairs)
                  {'label': pair[0], 'percent': pair[1]},
              ],
          },
          'syllabusUrl':
              '$_base/$department/${department}_${code}_$locale.html',
        }, reason: '$code');
      }
    },
  );

  test('failed reads are distinct from misses and can be retried', () async {
    var reads = 0;
    ByteData? data;
    messenger.setMockMessageHandler('flutter/assets', (_) async {
      reads++;
      return data;
    });
    addTearDown(() => messenger.setMockMessageHandler('flutter/assets', null));
    expect(await readConnectorSyllabi([_row], summaries: false, urls: false), [
      {},
    ]);
    expect(
      await readConnectorSyllabi([], summaries: true, urls: true),
      isEmpty,
    );
    expect(
      await readConnectorSyllabi(
        [
          {..._row, 'year': '2025'},
        ],
        summaries: true,
        urls: true,
      ),
      [
        {'syllabus': {}},
      ],
    );
    expect(reads, 0);
    for (final bytes in [null, ByteData(5)]) {
      data = bytes;
      await expectLater(
        readConnectorSyllabi([_row], summaries: true, urls: true),
        throwsFormatException,
      );
    }
    messenger.setMockMessageHandler('flutter/assets', null);
    expect(await readConnectorSyllabi([_row], summaries: true, urls: false), [
      {'syllabus': _summary},
    ]);
  });

  test('invalid bundle fields cannot pass through to a registration', () async {
    late ByteData data;
    messenger.setMockMessageHandler('flutter/assets', (_) async => data);
    addTearDown(() => messenger.setMockMessageHandler('flutter/assets', null));

    ByteData fixture({
      String year = '2026',
      String department = '08',
      Map? summary,
      String teacher = '教員A',
    }) {
      final json = jsonEncode({
        'year': year,
        'folds': {'Ⅱ': 'II'},
        'courses': {
          '260DA201': [
            department,
            _row['title'],
            false,
            summary ?? _summary,
            teacher,
          ],
        },
      });
      return ByteData.sublistView(
        Uint8List.fromList(gzip.encode(utf8.encode(json))),
      );
    }

    ByteData field(String key, List<Object> values) =>
        fixture(summary: {key: values});

    data = fixture();
    Future<String?> teacher() => readConnectorCatalog(
      (index) => index.classTeacher('2026', '260DA201', '早期臨床実習IIB'),
    );
    expect(await teacher(), '教員A');
    expect(await readConnectorSyllabi([_row], summaries: true, urls: true), [
      {'syllabus': _summary, 'syllabusUrl': _url},
    ]);
    data = fixture(teacher: '教員\nB');
    await expectLater(teacher(), throwsFormatException);
    for (final invalid in [
      fixture(year: '2025'),
      fixture(department: '08/'),
      field('teacher', ['unknown']),
      field('keywords', List.filled(6, 'a')),
      field('topics', ['a', 'b', 'c']),
      field('methods', ['a', 'b']),
      field('topics', [' ']),
      field('keywords', ['a\u0080b']),
      field('methods', ['a' * 301]),
      field('weights', List.filled(6, {'label': 'a', 'percent': '10%'})),
      field('weights', [
        {'label': 'a', 'percent': '29.5'},
      ]),
      field('weights', [
        {'label': 'a', 'percent': '60%', 'extra': 'b'},
      ]),
    ]) {
      data = invalid;
      await expectLater(
        readConnectorSyllabi([_row], summaries: true, urls: true),
        throwsFormatException,
      );
    }
  });
}
