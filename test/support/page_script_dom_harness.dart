import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

Future<Map<String, dynamic>> evaluatePageScriptLifecycle({
  required String feature,
  required String buildScript,
  required String teardownScript,
  bool runOnce = false,
}) async {
  final directory = await Directory.systemTemp.createTemp('gakujo_page_script_');
  final ProcessResult result;
  try {
    // Several generated bundles can exceed Windows' command-line length.
    final scripts = File('${directory.path}/scripts.json');
    await scripts.writeAsString(jsonEncode({
      'buildScript': buildScript,
      'teardownScript': teardownScript,
    }));
    result = await Process.run(
      'node',
      [
        'test/support/page_script_dom_harness.cts',
        feature,
        '--scripts-file',
        scripts.path,
        '',
        if (runOnce) 'once',
      ],
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    );
  } finally {
    await directory.delete(recursive: true);
  }

  expect(
    result.exitCode,
    0,
    reason: 'Node JavaScript evaluation failed: ${result.stderr}',
  );
  return jsonDecode(result.stdout as String) as Map<String, dynamic>;
}

Future<Map<String, dynamic>> evaluateMessageReaderScript({
  required String buildScript,
  required List<int?> fetchStatuses,
  List<String?> fetchBodies = const [],
  bool supportsAbortController = true,
  List<bool> iframeOutcomes = const [],
  List<String> iframeDocuments = const [],
  String? inputValue,
  String? inputValueAfterArming,
  int clickCount = 1,
  String teardownScript = '',
  bool teardownDuringRead = false,
  bool teardownAfterRead = false,
  String? replaceListDocumentAt,
  List<String>? messageUrls,
  List<Map<String, String>> messageRows = const [],
  List<Map<String, String>>? messageRowsAfterArming,
  Map<String, Object?> owningDocument = const {},
}) async {
  final scenario = jsonEncode({
    'fetchStatuses': fetchStatuses,
    'fetchBodies': fetchBodies,
    'supportsAbortController': supportsAbortController,
    'iframeOutcomes': iframeOutcomes,
    'iframeDocuments': iframeDocuments,
    'inputValue': inputValue,
    'inputValueAfterArming': inputValueAfterArming,
    'clickCount': clickCount,
    'teardownDuringRead': teardownDuringRead,
    'teardownAfterRead': teardownAfterRead,
    'replaceListDocumentAt': replaceListDocumentAt,
    'messageUrls': messageUrls,
    'messageRows': messageRows,
    'messageRowsAfterArming': messageRowsAfterArming,
    'owningDocument': owningDocument,
  });
  final result = await Process.run(
      'node',
      [
        'test/support/page_script_dom_harness.cts',
        'message',
        buildScript,
        teardownScript,
        scenario,
      ],
      stdoutEncoding: utf8,
      stderrEncoding: utf8);

  expect(
    result.exitCode,
    0,
    reason: 'Node JavaScript evaluation failed: ${result.stderr}',
  );
  return jsonDecode(result.stdout as String) as Map<String, dynamic>;
}
