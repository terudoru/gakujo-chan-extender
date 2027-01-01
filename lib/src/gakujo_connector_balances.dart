import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:math';

import 'course_planner_balance_pdf.dart';
import 'generated/connector_balances.g.dart';
import 'web_view_service.dart';

typedef _Balances = ({List<Map<String, String>> rows, bool complete});

/// Reads just the displayed balance table or the registration inquiry's report.
/// Neither an unreadable inquiry nor an all-blank table is an empty result.
Future<({List<Map<String, String>> rows, bool complete})> readConnectorBalances(
  GakujoWebViewController controller,
  bool Function() current,
) async {
  final random = Random.secure();
  final attempt = base64Url.encode(
    List.generate(18, (_) => random.nextInt(256)),
  );
  final owner = jsonEncode(attempt);
  final timer = Stopwatch()..start();
  void check() {
    if (!current() || timer.elapsed >= const Duration(seconds: 25)) {
      throw const FormatException();
    }
  }

  Future<Object?> evaluate(String script) => controller
      .runJavaScriptReturningResult(script)
      .timeout(const Duration(seconds: 3));

  var started = false;
  try {
    check();
    var script = gakujoConnectorBalancesJs({
      'attempt': attempt,
      'categoryPattern': _category.pattern,
    });
    started = true;
    while (true) {
      final value = await evaluate(script);
      check();
      if (value is! String || value.length > 3 * 1024 * 1024) {
        throw const FormatException();
      }
      final result = value.startsWith('"') ? jsonDecode(value) : value;
      if (result != 'pending') {
        final data = jsonDecode(result as String) as Map;
        final balances = await _read(data, check);
        check();
        return balances;
      }
      await Future<void>.delayed(const Duration(milliseconds: 150));
      check();
      script = 'window.__mbgConnectorBalances?.take($owner) ?? null';
    }
  } on Object {
    if (started) {
      try {
        await evaluate('window.__mbgConnectorBalances?.cancel($owner) ?? null');
      } on Object {
        // The page may already have been replaced.
      }
    }
    // WebView, JSON and PDF errors can include the original document.
    throw Exception('Credit inquiry failed');
  }
}

// A student name alone can look like a short Japanese label. Accept only
// category vocabulary (including the planner's subdivisions and totals).
// A shortened 科 must not compete with 科目 or 科学 when matching a label.
// Use the same grammar before the HTML bridge and after either projection.
final _category = RegExp(
  r'^(?!/)(?!.*/ *(?:/|(?:\((?:昼間|夜間)\))?$))'
  r'(?!.*(?:\d{3}|[A-Z]{5}|\d[A-Z]\d))(?=.*[一-龥])'
  r'(?:科目|区分|授業|単位|教養|教育|専門|共通|全学|一般|総合|基礎|基本|関連|展開|応用|発展|'
  r'必修|選択|自由|必選|選必|必須|指定|推奨|選修|専修|専攻|主専攻|副専攻|コア|コース|プログラム|'
  r'グローバル|理解|遠隔|外国語|初修|既修|英語|日本語|第[一二三四]|言語|文化|国際|コミュニケーション|'
  r'健康|スポーツ|体育|保健|情報|リテラシー|人文|社会|自然|科学|医歯学|数学|理学|工学|'
  r'スタディ|スキルズ|実験|実習|実技|演習|講義|研究|卒業|論文|修了|教職|資格|免許|'
  r'新潟大学|大学|学習法|個性化|独自|学部|学科|他学部|他学科|他大学|学外|学内|留学|編入|'
  r'入学前|認定|修得|履修|算入|対象|要件|必要|超過|上限|以上|以下|未満|以外|その他|'
  r'総 *単 *位 *数|総修得単位数|単位数|内訳|小計|合計|総 *計|累計|計|分|群|系|類|領域|枠|外|内|第|年次|年度|昼間|夜間|科(?![目学])|'
  r'の|に関する|を除く|うち|を含む|及び|または|と|[ 0-9A-ZⅠ-Ⅻ・、,/()（）【】\-])+$',
);
final _period = RegExp(r'（(?:昼間|夜間)）$');
final _separator = RegExp(r' */ *');
final _number = RegExp(r'^\d{1,3}(?:\.\d{1,2})?$');

_Balances _validate(List items, bool complete, {bool empty = false}) {
  if (items.length > 200 || (empty && (items.isNotEmpty || !complete))) {
    throw const FormatException();
  }
  final values = <String, String?>{};
  for (final item in items) {
    final raw = item is Map ? item['category'] : null;
    final earned = item is Map ? item['earned'] : null;
    if (raw is! String ||
        raw.length > 140 ||
        raw != raw.trim() ||
        earned is! String ||
        !_number.hasMatch(earned)) {
      complete = false;
      continue;
    }
    final label = raw.replaceAll('／', '/');
    if (!_category.hasMatch(label.replaceFirst(_period, ''))) {
      complete = false;
      continue;
    }
    // Fold spaces only around validated separators, before deduplication.
    final category = label.replaceAll(_separator, '/');
    // Even identical repetitions may belong to distinct sections. Flag the
    // missing context and never restore a label once its values conflict.
    if (values.containsKey(category)) {
      complete = false;
      final prior = values[category];
      if (prior != null && num.parse(prior) != num.parse(earned)) {
        values[category] = null;
      }
    } else {
      values[category] = earned;
    }
  }
  final rows = [
    for (final entry in values.entries)
      if (entry.value case final earned?)
        {'category': entry.key, 'earned': earned},
  ];
  if (rows.isEmpty && !empty) throw const FormatException();
  return (rows: rows, complete: complete);
}

Future<_Balances> _read(Map data, void Function() check) async {
  if (!data.containsKey('balancePdf')) {
    return _validate(
      data['rows'] as List,
      data['complete'] as bool,
      empty: data['empty'] == true,
    );
  }
  final pdf = data['balancePdf'] as String;
  if (pdf.length > ((coursePlannerBalancePdfLimit + 2) ~/ 3) * 4) {
    throw const FormatException();
  }
  final port = ReceivePort();
  Isolate? worker;
  try {
    check();
    worker = await Isolate.spawn(
      _parseReport,
      (port.sendPort, pdf),
      onExit: port.sendPort,
      onError: port.sendPort,
    );
    check();
    final result = port.first.timeout(const Duration(seconds: 8));
    while (true) {
      final parsed = await result.timeout(
        const Duration(milliseconds: 150),
        onTimeout: () => 'pending',
      );
      check();
      if (parsed == 'pending') continue;
      if (parsed is _Balances) return parsed;
      // Do not combine an HTML summary with the PDF's day/night columns.
      return _validate(data['html']['rows'] as List, false);
    }
  } finally {
    worker?.kill(priority: Isolate.immediate);
    port.close();
  }
}

void _parseReport((SendPort, String) request) {
  final (port, encoded) = request;
  try {
    final report = readCoursePlannerBalancePdf(base64Decode(encoded));
    final table = (report!['tables'] as List).single['rows'] as List;
    final items = <Map<String, String>>[];
    for (final row in table.skip(1)) {
      for (final (index, suffix) in const ['（昼間）', '（夜間）'].indexed) {
        final value = row[index + 1] as String;
        if (value.isEmpty) continue;
        items.add({'category': '${row[0]}$suffix', 'earned': value});
        if (items.length > 200) throw const FormatException();
      }
    }
    // The planner parser silently skips unparseable lines, so its projection
    // alone cannot certify that every printed row was read.
    port.send(_validate(items, false));
  } on Object {
    port.send(null);
  }
}
