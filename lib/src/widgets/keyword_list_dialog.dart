import 'dart:async';

import 'package:flutter/material.dart';

import 'phone_dialog.dart';

class KeywordListDialog extends StatefulWidget {
  const KeywordListDialog({
    super.key,
    required this.title,
    required this.hintText,
    required this.keywords,
    required this.onAdd,
    required this.onRemove,
  });

  final String title;
  final String hintText;
  final List<String> Function() keywords;
  final Future<bool> Function(String) onAdd;
  final Future<bool> Function(String) onRemove;

  @override
  State<KeywordListDialog> createState() => _KeywordListDialogState();
}

class _KeywordListDialogState extends State<KeywordListDialog> {
  final _controller = TextEditingController();
  bool _adding = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save(String keyword, {required bool adding}) async {
    if ((adding && _adding) || keyword.trim().isEmpty) return;
    if (adding) setState(() => _adding = true);
    try {
      final saved = await (adding ? widget.onAdd : widget.onRemove)(keyword);
      if (mounted && saved && adding && _controller.text == keyword) {
        _controller.clear();
      }
    } finally {
      if (mounted) {
        setState(() {
          if (adding) _adding = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final keywords = widget.keywords();
    final platform = Theme.of(context).platform;
    return PhoneDialog(
      compactDesktop: false,
      title: Text(widget.title),
      actions: [
        if (!isGakujoPhone(context))
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('閉じる'),
          ),
      ],
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              Row(
                spacing: 8,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      autofocus: {
                        TargetPlatform.linux,
                        TargetPlatform.macOS,
                        TargetPlatform.windows,
                      }.contains(platform),
                      decoration: InputDecoration(hintText: widget.hintText),
                      onSubmitted: (keyword) =>
                          unawaited(_save(keyword, adding: true)),
                    ),
                  ),
                  ValueListenableBuilder<TextEditingValue>(
                    valueListenable: _controller,
                    builder: (context, value, _) => FilledButton(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(48, 48),
                      ),
                      onPressed: _adding || value.text.trim().isEmpty
                          ? null
                          : () => unawaited(_save(value.text, adding: true)),
                      child: const Text('追加'),
                    ),
                  ),
                ],
              ),
              if (keywords.isEmpty)
                const Text('未設定')
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final keyword in keywords)
                      InputChip(
                        label: Text(keyword),
                        onDeleted: () =>
                            unawaited(_save(keyword, adding: false)),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}
