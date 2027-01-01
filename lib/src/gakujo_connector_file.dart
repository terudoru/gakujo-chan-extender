import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import 'gakujo_connector.dart';
import 'gakujo_connector_attachment_text.dart';

Future<XFile?> pickConnectorFile() async {
  if (Platform.isLinux) {
    const channel = MethodChannel('net.yoshida.morebettergakujo/window');
    final path = await channel.invokeMethod<String>('pickOpenFile', {
      'allowedTypeGroups': [
        {'label': '資料', 'extensions': AgendaDocument.formats.toList()},
      ],
    });
    return path == null ? null : XFile(path);
  }
  return openFile(
    acceptedTypeGroups: [
      XTypeGroup(
        label: '資料',
        extensions: AgendaDocument.formats.toList(),
        uniformTypeIdentifiers: const ['public.data'],
        mimeTypes: const [
          'application/pdf',
          'text/plain',
          'text/markdown',
          'text/csv',
          'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
          'application/vnd.openxmlformats-officedocument.presentationml.presentation',
          'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        ],
      ),
    ],
  );
}

Future<AgendaDocument> readConnectorFile(
  XFile file,
  void Function() check,
) async {
  final ext = p.extension(file.name).toLowerCase();
  if (ext.isEmpty || !AgendaDocument.formats.contains(ext.substring(1))) {
    throw const ConnectorException('PDF、DOCX、PPTX、XLSX、TXT、MD、CSV を選んでください。');
  }
  final bytes = BytesBuilder(copy: false);
  const tooLarge = ConnectorException('ファイルは1件5 MiBまでです。');
  if (await file.length() > AgendaDocument.limit) throw tooLarge;
  check();
  await for (final chunk in file.openRead()) {
    check();
    if (bytes.length + chunk.length > AgendaDocument.limit) throw tooLarge;
    bytes.add(chunk);
  }
  return readConnectorBytes(bytes.takeBytes(), ext.substring(1), check);
}

Future<AgendaDocument> readConnectorBytes(
  Uint8List bytes,
  String format,
  void Function() check,
) async {
  check();
  try {
    final text = await extractConnectorAttachmentText(bytes, format);
    check();
    return AgendaDocument(format: format, content: text);
  } on FormatException catch (error) {
    check();
    final office = const {'docx', 'pptx', 'xlsx'}.contains(format);
    throw ConnectorException(
      error.message +
          (office ? ' マクロや別のファイルを埋め込んだ資料（グラフ付きの文書など）はPDFに変換してお試しください。' : ''),
    );
  }
}
