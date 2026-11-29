import 'phone_dialog.dart';

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gakujo_theme/gakujo_theme.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../report_form.dart';

String reportPlatform(TargetPlatform platform) => switch (platform) {
  TargetPlatform.windows => 'windows',
  TargetPlatform.macOS => 'macos',
  TargetPlatform.linux => 'linux',
  TargetPlatform.android => 'android',
  TargetPlatform.iOS => 'ios',
  TargetPlatform.fuchsia => 'other',
};

class ReportDialog extends StatefulWidget {
  const ReportDialog({
    super.key,
    required this.client,
    required this.collectDiagnostics,
    required this.onOpenUrl,
    this.loadVersion,
  });

  final ReportClient client;
  final Future<String> Function() collectDiagnostics;
  final Future<void> Function(Uri) onOpenUrl;
  final Future<String> Function()? loadVersion;

  @override
  State<ReportDialog> createState() => _ReportDialogState();
}

class _ReportDialogState extends State<ReportDialog> {
  static const _titleLimit = 80;
  static const _contentLimit = 4000;

  final _formScroll = ScrollController();
  final _formKey = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _content = TextEditingController();
  final _steps = TextEditingController();
  final _expected = TextEditingController();
  final _messageFocus = FocusNode();
  var _submissionKey = createReportSubmissionKey();
  var _type = ReportType.bug;
  var _consent = false;
  var _omitDiagnostics = false;
  var _collecting = false;
  var _loadingVersion = true;
  var _sending = false;
  var _diagnosticGeneration = 0;
  var _formRevision = 0;
  var _hasAttempted = false;
  var _editedSinceAttempt = false;
  String _version = '';
  String? _diagnostic, _diagnosticError, _consentError, _message, _receipt;
  Map<String, String> _fieldErrors = {};

  @override
  void initState() {
    super.initState();
    unawaited(_loadVersion());
  }

  Future<void> _loadVersion() async {
    var version = '';
    try {
      version =
          await (widget.loadVersion?.call() ??
              PackageInfo.fromPlatform().then((info) => info.version));
    } on Object {
      // Version is optional; reporting remains available.
    }
    if (mounted) {
      setState(() {
        _version = version;
        _loadingVersion = false;
      });
    }
  }

  Future<void> _collectDiagnostics() async {
    if (_type != ReportType.bug) return;
    final generation = ++_diagnosticGeneration;
    setState(() {
      if (_hasAttempted) _editedSinceAttempt = true;
      _collecting = true;
      _diagnostic = null;
      _diagnosticError = null;
    });
    String? diagnostic, error;
    try {
      final collected = await widget.collectDiagnostics();
      if (collected.length > 20000) {
        error = '診断情報は2万文字まで';
      } else {
        diagnostic = collected;
      }
    } on Object {
      error = '診断情報を取得できません';
    }
    if (!mounted || generation != _diagnosticGeneration) return;
    setState(() {
      _collecting = false;
      _diagnostic = diagnostic;
      _diagnosticError = error;
    });
  }

  bool get _requiredFieldsReady {
    final title = cleanReportText(_title.text);
    final content = cleanReportText(_content.text);
    return title.isNotEmpty &&
        title.length <= _titleLimit &&
        content.isNotEmpty &&
        content.length <= _contentLimit &&
        _consent;
  }

  void _markEdited() {
    _formRevision++;
    if (_hasAttempted) _editedSinceAttempt = true;
  }

  void _changeType(ReportType type) {
    if (type == _type) return;
    setState(() {
      _markEdited();
      _type = type;
      _fieldErrors = {};
      _diagnosticGeneration++;
      _diagnostic = null;
      _diagnosticError = null;
      _collecting = false;
    });
  }

  void _focusMessage() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _messageFocus.requestFocus();
      if (_messageFocus.context case final messageContext?
          when isGakujoLandscapePhone(context)) {
        unawaited(Scrollable.ensureVisible(messageContext));
      }
    });
  }

  String get _diagnosticBlockMessage {
    if (_collecting) {
      return '収集完了を待つか、診断情報を省略';
    }
    if (_diagnosticError != null) {
      return '診断情報を再収集するか省略';
    }
    return '「送る内容を見る」で診断情報を確認するか省略';
  }

  String _failureMessage(ReportResult result) {
    final visibleFields = {
      'type',
      'title',
      'content',
      'consent',
      if (_type == ReportType.bug) ...[
        'steps',
        'expected',
        'diagnostic',
        'diagnosticOmitted',
      ],
    };
    const labels = {
      'version': 'アプリのバージョン',
      'platform': 'OS',
      'steps': '問題が起きるまでの手順',
      'expected': '本来どうなってほしかったか',
      'diagnostic': '診断情報',
      'diagnosticOmitted': '診断情報の省略',
    };
    return [
      result.messageFor(
        includesDiagnostics:
            _type == ReportType.bug && !_omitDiagnostics && _diagnostic != null,
      ),
      for (final entry in result.fields.entries)
        if (!visibleFields.contains(entry.key))
          '${labels[entry.key] ?? '送る情報'}：${entry.value}',
    ].join('\n');
  }

  Future<void> _submit() async {
    if (_sending || _loadingVersion) return;
    setState(() {
      _fieldErrors = {};
      _consentError = _consent ? null : '確認してチェックを入れてください。';
      _message = null;
    });
    final valid = _formKey.currentState!.validate();
    if (!valid || !_consent) {
      setState(() => _message = '入力内容と確認欄を見直してください。');
      _focusMessage();
      return;
    }
    if (_type == ReportType.bug &&
        !_omitDiagnostics &&
        !_collecting &&
        _diagnostic == null &&
        _diagnosticError == null) {
      final revision = _formRevision;
      final route = ModalRoute.of(context);
      await _collectDiagnostics();
      if (!mounted || _receipt != null || _sending) return;
      // A popped dialog stays mounted during its exit animation.
      if (route?.isActive == false) return;
      if (revision != _formRevision) {
        setState(() => _message = '内容が変わりました。確認して再送信');
        _focusMessage();
        return;
      }
    }
    if (_type == ReportType.bug &&
        !_omitDiagnostics &&
        (_collecting || _diagnostic == null)) {
      setState(() => _message = _diagnosticBlockMessage);
      _focusMessage();
      return;
    }
    if (_hasAttempted && _editedSinceAttempt) {
      _submissionKey = createReportSubmissionKey();
    }
    _hasAttempted = true;
    _editedSinceAttempt = false;
    setState(() => _sending = true);
    ReportResult result;
    try {
      result = await widget.client.submit(
        ReportSubmission(
          submissionKey: _submissionKey,
          type: _type,
          title: _title.text,
          content: _content.text,
          steps: _steps.text,
          expected: _expected.text,
          version: _version,
          platform: reportPlatform(defaultTargetPlatform),
          diagnostic: _type == ReportType.bug ? _diagnostic : null,
          diagnosticOmitted: _type == ReportType.bug && _omitDiagnostics,
        ),
      );
    } on Object {
      result = const ReportResult.failure('network');
    }
    if (!mounted) return;
    setState(() {
      _sending = false;
      _receipt = result.receipt;
      _message = result.isSuccess ? null : _failureMessage(result);
      _fieldErrors = Map.of(result.fields);
      if (result.code == 'conflict') _editedSinceAttempt = true;
    });
    if (!result.isSuccess) {
      _formKey.currentState!.validate();
      _focusMessage();
    }
  }

  void _anotherReport() {
    _title.clear();
    _content.clear();
    _steps.clear();
    _expected.clear();
    setState(() {
      _submissionKey = createReportSubmissionKey();
      _type = ReportType.bug;
      _consent = false;
      _omitDiagnostics = false;
      _consentError = null;
      _message = null;
      _receipt = null;
      _fieldErrors = {};
      _hasAttempted = false;
      _editedSinceAttempt = false;
      _diagnosticGeneration++;
      _diagnostic = null;
      _diagnosticError = null;
      _collecting = false;
    });
  }

  @override
  void dispose() {
    _formScroll.dispose();
    _title.dispose();
    _content.dispose();
    _steps.dispose();
    _expected.dispose();
    _messageFocus.dispose();
    super.dispose();
  }

  Widget _field(
    String name,
    String label,
    TextEditingController controller,
    int limit, {
    bool required = false,
    int lines = 1,
    String? hint,
  }) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: TextFormField(
      key: ValueKey('report-$name'),
      controller: controller,
      enabled: !_sending,
      autofocus: name == 'title' && !isGakujoPhone(context),
      minLines: lines,
      maxLines: lines == 1 ? 1 : lines + 3,
      maxLength: limit,
      // Validate UTF-16 units, matching the intake contract, including emoji.
      maxLengthEnforcement: .none,
      buildCounter:
          (context, {required currentLength, required isFocused, maxLength}) =>
              Text(
                '${cleanReportText(controller.text).length}/$limit',
                style: isGakujoPhone(context)
                    ? const TextStyle(fontSize: 14)
                    : null,
              ),
      decoration: InputDecoration(
        labelText: required ? '$label（必須）' : label,
        hintText: hint,
        alignLabelWithHint: true,
      ),
      validator: (value) {
        if (_fieldErrors[name] case final error?) return error;
        final text = cleanReportText(value ?? '');
        if (required && text.isEmpty) return '$labelを入力してください。';
        if (text.length > limit) return '$limit文字以内で入力してください。';
        return null;
      },
      onChanged: (_) {
        _markEdited();
        if (_fieldErrors.remove(name) != null) {
          _formKey.currentState?.validate();
        }
        if (required && isGakujoPhone(context)) setState(() {});
      },
    ),
  );

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.escape): () =>
          unawaited(Navigator.of(context).maybePop()),
    },
    child: _buildDialog(context),
  );

  Widget _submissionFeedback(String message) => Focus(
    focusNode: _messageFocus,
    child: Semantics(
      liveRegion: true,
      child: Text(
        '$message\n入力内容は残っています。',
        style: TextStyle(color: Theme.of(context).colorScheme.error),
      ),
    ),
  );

  Widget _submitAction({bool inAppBar = false}) {
    final phone = isGakujoPhone(context);
    final style = phone
        ? FilledButton.styleFrom(
            minimumSize: Size(
              inAppBar ? 48 : MediaQuery.sizeOf(context).width,
              48,
            ),
          )
        : null;
    if (_receipt != null) {
      return FilledButton(
        style: inAppBar ? style : null,
        onPressed: _anotherReport,
        child: const Text('もう1件送る'),
      );
    }
    return FilledButton(
      style: style,
      onPressed: _sending || _loadingVersion || (phone && !_requiredFieldsReady)
          ? null
          : () => unawaited(_submit()),
      child: Text(_sending ? '送信中…' : '送信'),
    );
  }

  Widget _buildDialog(BuildContext context) => PopScope(
    canPop: !_sending,
    child: PhoneDialog(
      title: Text(_receipt == null ? 'アプリから報告' : '報告受付'),
      appBarActions: isGakujoLandscapePhone(context)
          ? [
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 8),
                child: _submitAction(inAppBar: true),
              ),
            ]
          : null,
      content: SizedBox(
        width: 512,
        child: Scrollbar(
          controller: _formScroll,
          thumbVisibility: true,
          child: SingleChildScrollView(
            controller: _formScroll,
            padding: isGakujoPhone(context)
                ? const EdgeInsetsDirectional.fromSTEB(0, 16, 12, 16)
                : _receipt == null
                ? const EdgeInsets.only(top: 8, bottom: 24)
                : EdgeInsets.zero,
            child: _receipt != null
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SelectableText('受付番号：$_receipt'),
                      const SizedBox(height: 8),
                      const Text('GitHub の Issue 番号とは別です'),
                      const Text('個別返信なし。報告は公開されることがあります'),
                      TextButton(
                        onPressed: () => unawaited(
                          widget.onOpenUrl(
                            Uri.parse(
                              'https://github.com/terudoru/gakujo-chan-extender/issues',
                            ),
                          ),
                        ),
                        child: const Text('GitHub の Issue 一覧を見る'),
                      ),
                    ],
                  )
                : AbsorbPointer(
                    absorbing: _sending,
                    child: Form(
                      key: _formKey,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (isGakujoLandscapePhone(context) &&
                              _message != null) ...[
                            _submissionFeedback(_message!),
                            const SizedBox(height: 12),
                          ],
                          GakujoDropdownButtonFormField<ReportType>(
                            key: const ValueKey('report-type'),
                            initialValue: _type,
                            decoration: InputDecoration(
                              labelText: '報告の種類（必須）',
                              errorText: _fieldErrors['type'],
                            ),
                            items: [
                              for (final type in ReportType.values)
                                DropdownMenuItem(
                                  value: type,
                                  child: Text(type.label),
                                ),
                            ],
                            onChanged: _sending
                                ? null
                                : (type) => _changeType(type!),
                          ),
                          const SizedBox(height: 8),
                          _field(
                            'title',
                            '件名',
                            _title,
                            _titleLimit,
                            required: true,
                          ),
                          _field(
                            'content',
                            _type.contentLabel,
                            _content,
                            _contentLimit,
                            required: true,
                            lines: 4,
                            hint: _type.contentHint,
                          ),
                          if (_type == ReportType.bug) ...[
                            _field(
                              'steps',
                              '問題が起きるまでの手順',
                              _steps,
                              2000,
                              lines: 2,
                            ),
                            _field(
                              'expected',
                              isGakujoPhone(context)
                                  ? '期待した結果'
                                  : '本来どうなってほしかったか',
                              _expected,
                              1000,
                              lines: 2,
                            ),
                          ],
                          const SizedBox(height: 16),
                          if (_type == ReportType.bug)
                            DecoratedBox(
                              decoration: BoxDecoration(
                                border: Border.all(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .outlineVariant,
                                ),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    if (!isGakujoPhone(context))
                                      const Text('設定状況と件数のみ。名前・内容は送信しません'),
                                    if (!isGakujoPhone(context))
                                      const Text('診断情報は開発者のみ閲覧'),
                                    if (isGakujoPhone(context) &&
                                        !_omitDiagnostics)
                                      const Text(
                                        '診断情報は設定と件数のみ',
                                        style: TextStyle(fontSize: 14),
                                      ),
                                    if (_collecting) const Text('診断情報を集めています…'),
                                    if (!isGakujoPhone(context) &&
                                        !_collecting &&
                                        _diagnostic == null &&
                                        _diagnosticError == null)
                                      const Text('診断情報は未収集です。'),
                                    if (_diagnosticError case final error?)
                                      Text(
                                        error,
                                        style: TextStyle(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .error,
                                        ),
                                      ),
                                    if (_diagnosticError != null ||
                                        _diagnostic != null)
                                      Align(
                                        alignment: Alignment.centerLeft,
                                        child: TextButton(
                                          onPressed: _collecting || _sending
                                              ? null
                                              : () => unawaited(
                                                  _collectDiagnostics(),
                                                ),
                                          child: const Text('もう一度集める'),
                                        ),
                                      ),
                                    ExpansionTile(
                                      title: const Text('送る内容を見る'),
                                      tilePadding: EdgeInsets.zero,
                                      onExpansionChanged: (expanded) {
                                        if (expanded &&
                                            !_omitDiagnostics &&
                                            !_collecting &&
                                            _diagnostic == null &&
                                            _diagnosticError == null) {
                                          unawaited(_collectDiagnostics());
                                        }
                                      },
                                      children: [
                                        if (_omitDiagnostics &&
                                            !isGakujoPhone(context))
                                          const Text('診断情報は付けずに送ります。')
                                        else if (!_omitDiagnostics &&
                                            _diagnostic != null)
                                          Align(
                                            alignment: Alignment.centerLeft,
                                            child: SelectableText(_diagnostic!),
                                          ),
                                      ],
                                    ),
                                    GakujoFocusOutline(
                                      child: CheckboxListTile(
                                        key: const ValueKey('report-omit'),
                                        contentPadding: EdgeInsets.zero,
                                        controlAffinity:
                                            ListTileControlAffinity.leading,
                                        title: const Text('診断情報を付けずに送る'),
                                        value: _omitDiagnostics,
                                        onChanged: _sending
                                            ? null
                                            : (value) => setState(() {
                                                _markEdited();
                                                _omitDiagnostics = value!;
                                              }),
                                      ),
                                    ),
                                    if (_fieldErrors['diagnostic']
                                        case final error?)
                                      Text(
                                        error,
                                        style: TextStyle(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .error,
                                        ),
                                      ),
                                    if (_fieldErrors['diagnosticOmitted']
                                        case final error?)
                                      Text(
                                        error,
                                        style: TextStyle(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .error,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          const SizedBox(height: 12),
                          GakujoFocusOutline(
                            child: CheckboxListTile(
                              key: const ValueKey('report-consent'),
                              contentPadding: EdgeInsets.zero,
                              controlAffinity: ListTileControlAffinity.leading,
                              title: const Text(
                                '個人情報（氏名・学籍番号・パスワード・成績・学情の画面など）は含めていません。入力内容・アプリのバージョン・OSがGitHubで公開される場合があることに同意します（必須）',
                              ),
                              value: _consent,
                              onChanged: _sending
                                  ? null
                                  : (value) => setState(() {
                                      _markEdited();
                                      _consent = value!;
                                      _consentError = null;
                                    }),
                            ),
                          ),
                          if (_consentError case final error?)
                            Text(
                              error,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          if (_fieldErrors['consent'] case final error?)
                            Text(
                              error,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
          ),
        ),
      ),
      actions: isGakujoLandscapePhone(context)
          ? null
          : [
              SizedBox(
                width: 512,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_receipt == null) ...[
                      const Divider(height: 1, thickness: 1),
                      const SizedBox(height: 12),
                      if (!isGakujoPhone(context))
                        Text(
                          _type == ReportType.bug && !_omitDiagnostics
                              ? '入力内容・アプリのバージョン・OS・診断情報を開発者に送信'
                              : '入力内容・アプリのバージョン・OSを開発者に送信',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                              ),
                        ),
                      if (_message case final message?)
                        _submissionFeedback(message),
                      const SizedBox(height: 8),
                    ],
                    OverflowBar(
                      alignment: MainAxisAlignment.end,
                      spacing: 8,
                      overflowAlignment: OverflowBarAlignment.end,
                      children: [
                        if (!isGakujoPhone(context))
                          TextButton(
                            onPressed: _sending
                                ? null
                                : () => Navigator.of(context).pop(),
                            child: const Text('閉じる'),
                          ),
                        _submitAction(),
                      ],
                    ),
                  ],
                ),
              ),
            ],
    ),
  );
}
