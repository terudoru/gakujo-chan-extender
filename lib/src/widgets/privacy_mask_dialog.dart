import 'package:flutter/material.dart';
import 'package:gakujo_theme/gakujo_theme.dart';

/// Returns the words to hide, or null when cancelled.
Future<List<String>?> showPrivacyMaskDialog(
  BuildContext context, {
  List<String> words = const [],
}) => showGakujoDialog<List<String>>(
  context: context,
  builder: (_) => _PrivacyMaskDialog(words: words),
);

@visibleForTesting
List<String> parsePrivacyMaskWords(String input) => input
    .split(RegExp(r'[、,，\n]'))
    .map((word) => word.trim())
    .where((word) => word.length >= 2)
    .toSet()
    .toList();

class _PrivacyMaskDialog extends StatefulWidget {
  const _PrivacyMaskDialog({required this.words});

  final List<String> words;

  @override
  State<_PrivacyMaskDialog> createState() => _PrivacyMaskDialogState();
}

class _PrivacyMaskDialogState extends State<_PrivacyMaskDialog> {
  late final _controller = TextEditingController(text: widget.words.join('、'));

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() =>
      Navigator.of(context).pop(parsePrivacyMaskWords(_controller.text));

  @override
  Widget build(BuildContext context) => GakujoAlertDialog(
    title: const Text('個人情報を隠す'),
    scrollable: true,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('氏名・学籍番号・連絡先を自動で隠します。成績とPDFの中身は隠れません。撮影前に画面を確認してください。'),
        const SizedBox(height: 16),
        TextField(
          controller: _controller,
          autocorrect: false,
          enableSuggestions: false,
          decoration: const InputDecoration(
            labelText: '必ず隠す文字（氏名など）',
            hintText: '「、」で区切る',
          ),
          onSubmitted: (_) => _submit(),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('キャンセル'),
      ),
      FilledButton(onPressed: _submit, child: const Text('隠す')),
    ],
  );
}
