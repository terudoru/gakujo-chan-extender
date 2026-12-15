import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gakujo_theme/gakujo_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'gakujo_toolbar_actions.dart';
import 'settings_picker_row.dart';
import 'settings_search.dart';
import 'phone_dialog.dart';

import '../gakujo_app_settings.dart';

const List<GakujoFeatureFlag> settingsLoginFeatureFlags = [
  GakujoFeatureFlag.loginAutofill,
  GakujoFeatureFlag.twoFactorAutofill,
  GakujoFeatureFlag.sessionExtender,
];

const List<GakujoFeatureFlag> settingsReportFeatureFlags = [
  GakujoFeatureFlag.uploadCompression,
];

const List<GakujoFeatureFlag> settingsDownloadFeatureFlags = [
  GakujoFeatureFlag.downloadCapture,
];

const List<GakujoFeatureFlag> settingsNotificationFeatureFlags = [
  GakujoFeatureFlag.deadlineNotifications,
];

const List<GakujoFeatureFlag> settingsBackupFeatureFlags = [
  GakujoFeatureFlag.autoBackup,
];

const List<GakujoFeatureFlag> settingsAppFeatureFlags = [
  GakujoFeatureFlag.updateNotice,
];

const List<List<GakujoFeatureFlag>> settingsFeatureFlagGroups = [
  settingsLoginFeatureFlags,
  settingsReportFeatureFlags,
  settingsDownloadFeatureFlags,
  settingsNotificationFeatureFlags,
  settingsBackupFeatureFlags,
  settingsAppFeatureFlags,
];

const settingsGroupGap = SizedBox(height: 24);
const settingsGroupDivider = Divider(height: 24, thickness: 1);

class SettingsSubheading extends StatelessWidget {
  const SettingsSubheading(
    this.title, {
    super.key,
    this.status,
    this.positiveStatus = false,
    this.help,
    this.searchAlias = '',
  });

  final String title;
  final String? status;
  final bool positiveStatus;
  final String? help;
  final String searchAlias;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final phone = isGakujoPhone(context);
    final mutedText = phone && theme.brightness == Brightness.dark
        ? colors.onSurface
        : colors.onSurfaceVariant;
    final heading = Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        SettingsSearchLabel(
          title,
          style: theme.textTheme.titleSmall?.copyWith(color: colors.primary),
        ),
        if (status case final label?)
          Badge(
            backgroundColor: positiveStatus
                ? colors.primary.withValues(alpha: .12)
                : colors.surfaceContainerHighest,
            textColor: positiveStatus ? colors.primary : mutedText,
            label: Text(label),
          ),
        if (help case final message?)
          GakujoTooltip(
            message: message,
            triggerMode: TooltipTriggerMode.tap,
            child: SizedBox(
              width: phone ? 48 : null,
              height: phone ? 48 : null,
              child: Icon(
                LucideIcons.info,
                size: 16,
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
    return SettingsSearchScope.maybeOf(context)?.showAll == false
        ? Padding(padding: const EdgeInsets.only(top: 24), child: heading)
        : heading;
  }
}

class _SecretTextField extends StatefulWidget {
  const _SecretTextField({
    required this.controller,
    required this.label,
    required this.onChanged,
    this.autofillHints,
  });

  final TextEditingController? controller;
  final String label;
  final ValueChanged<String> onChanged;
  final Iterable<String>? autofillHints;

  @override
  State<_SecretTextField> createState() => _SecretTextFieldState();
}

class _SecretTextFieldState extends State<_SecretTextField>
    with WidgetsBindingObserver {
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_visible && state != AppLifecycleState.resumed) {
      setState(() => _visible = false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final phone = isGakujoPhone(context);
    return TextField(
      controller: widget.controller,
      decoration: InputDecoration(
        label: SettingsSearchLabel(widget.label),
        suffixIcon: phone
            ? IconButton(
                tooltip: _visible ? '非表示' : '表示',
                style: IconButton.styleFrom(
                  minimumSize: const Size.square(48),
                  visualDensity: VisualDensity.standard,
                ),
                onPressed: () => setState(() => _visible = !_visible),
                icon: Icon(_visible ? LucideIcons.eyeOff : LucideIcons.eye),
              )
            : null,
      ),
      autofillHints: widget.autofillHints,
      obscureText: !phone || !_visible,
      enableSuggestions: false,
      autocorrect: false,
      textInputAction: TextInputAction.done,
      onChanged: widget.onChanged,
    );
  }
}

ButtonStyle? _credentialSaveStyle(BuildContext context) {
  if (!isGakujoPhone(context)) return null;
  final colors = Theme.of(context).colorScheme;
  return FilledButton.styleFrom(
    minimumSize: const Size.square(48),
    visualDensity: VisualDensity.standard,
    disabledForegroundColor: colors.onSurfaceVariant,
    disabledBackgroundColor: Colors.transparent,
  ).copyWith(
    side: WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.disabled)
          ? BorderSide(color: colors.outlineVariant)
          : null,
    ),
  );
}

TextStyle? _credentialHelpStyle(BuildContext context) =>
    isGakujoPhone(context) ? const TextStyle(fontSize: 14) : null;

class TwoFactorSecretSection extends StatelessWidget {
  const TwoFactorSecretSection({
    super.key,
    required this.canSave,
    required this.onChanged,
    this.onClear,
    this.onSave,
    this.controller,
  });

  final TextEditingController? controller;
  final bool canSave;
  final ValueChanged<String> onChanged;
  final Future<void> Function()? onClear;
  final Future<void> Function()? onSave;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SettingsSubheading('2FA秘密鍵', help: 'QRコード横のBase32を使用（6桁コード不可）'),
        const SizedBox(height: 8),
        Text('共用端末には保存しない', style: _credentialHelpStyle(context)),
        const SizedBox(height: 12),
        _SecretTextField(
          controller: controller,
          label: isGakujoPhone(context)
              ? '2FA秘密鍵（Base32）'
              : '2FA秘密鍵（長いBase32文字列）',
          onChanged: onChanged,
        ),
        if (onSave != null || onClear != null) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                style: _credentialSaveStyle(context),
                onPressed: canSave && onSave != null
                    ? () => unawaited(onSave!())
                    : null,
                icon: const Icon(LucideIcons.keyRound),
                label: const SettingsSearchLabel('保存'),
              ),
              if (onClear case final clear?)
                TextButton.icon(
                  style: gakujoDestructiveStyle(context),
                  onPressed: () => unawaited(clear()),
                  icon: const Icon(LucideIcons.trash2),
                  label: const Text('秘密鍵を削除'),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class SecretProtectionSection extends StatelessWidget {
  const SecretProtectionSection({
    super.key,
    required this.enabled,
    required this.isAndroid,
    required this.onChanged,
  });

  final bool enabled;
  final bool isAndroid;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => GakujoFocusOutline(
    child: SettingsSwitchTile(
      label: '自動ログイン前の本人確認',
      subtitle: Text(
        isAndroid ? 'Android 11以降。キャンセルで自動ログインを一時停止' : 'キャンセルした回は自動ログインしません',
      ),
      value: enabled,
      onChanged: onChanged,
    ),
  );
}

class LoginCredentialsSection extends StatelessWidget {
  const LoginCredentialsSection({
    super.key,
    required this.isConfigured,
    required this.canSave,
    required this.onLoginIdChanged,
    required this.onPasswordChanged,
    this.onClear,
    this.onSave,
    this.loginIdController,
    this.passwordController,
  });

  final TextEditingController? loginIdController;
  final TextEditingController? passwordController;
  final bool isConfigured;
  final bool canSave;
  final ValueChanged<String> onLoginIdChanged;
  final ValueChanged<String> onPasswordChanged;
  final Future<void> Function()? onClear;
  final Future<void> Function()? onSave;

  @override
  Widget build(BuildContext context) {
    final status = isConfigured ? '保存済み' : '未設定';

    return AutofillGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingsSubheading(
            'ログイン自動入力',
            status: status,
            positiveStatus: isConfigured,
          ),
          const SizedBox(height: 8),
          Text('端末内に保存', style: _credentialHelpStyle(context)),
          const SizedBox(height: 12),
          TextField(
            controller: loginIdController,
            decoration: const InputDecoration(
              label: SettingsSearchLabel('ログインID'),
            ),
            autofillHints: const [AutofillHints.username, AutofillHints.email],
            keyboardType: TextInputType.emailAddress,
            enableSuggestions: false,
            autocorrect: false,
            textInputAction: TextInputAction.next,
            onChanged: onLoginIdChanged,
          ),
          const SizedBox(height: 8),
          _SecretTextField(
            controller: passwordController,
            label: 'パスワード',
            autofillHints: const [AutofillHints.password],
            onChanged: onPasswordChanged,
          ),
          if (onSave != null || onClear != null) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  style: _credentialSaveStyle(context),
                  onPressed: canSave && onSave != null
                      ? () => unawaited(onSave!())
                      : null,
                  icon: const Icon(LucideIcons.logIn),
                  label: const SettingsSearchLabel('保存'),
                ),
                if (onClear case final clear?)
                  TextButton.icon(
                    style: gakujoDestructiveStyle(context),
                    onPressed: () => unawaited(clear()),
                    icon: const Icon(LucideIcons.trash2),
                    label: const Text('ログイン情報を削除'),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class DownloadDestinationSection extends StatelessWidget {
  const DownloadDestinationSection({
    super.key,
    required this.rootLabel,
    required this.isConfigured,
    required this.saveMode,
    required this.helperText,
    required this.onSaveModeChanged,
    required this.onPick,
    required this.onClear,
  });

  final String rootLabel;
  final bool isConfigured;
  final DownloadSaveMode saveMode;
  final String? helperText;
  final ValueChanged<DownloadSaveMode?> onSaveModeChanged;
  final Future<void> Function() onPick;
  final Future<void> Function() onClear;

  @override
  Widget build(BuildContext context) {
    return SettingsSearchColumn(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsRadioGroup<DownloadSaveMode>(
          groupValue: saveMode,
          values: DownloadSaveMode.values,
          labelFor: (mode) => mode.label,
          onChanged: onSaveModeChanged,
          heading: 'ファイル保存モード',
          searchAlias: '保存方法と保存先',
        ),
        if (saveMode.needsConfiguredRoot) ...[
          const SizedBox(height: 8),
          SettingsPickerRow(
            icon: LucideIcons.folderOpen,
            label: '保存先フォルダ',
            value: isConfigured ? rootLabel : null,
            onPressed: onPick,
            searchAlias: 'フォルダを選択',
          ),
          if (isConfigured)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: onClear,
                icon: const Icon(LucideIcons.unlink),
                label: const SettingsSearchLabel('解除'),
              ),
            ),
        ],
        if (helperText != null) ...[
          const SizedBox(height: 8),
          Text(helperText!, style: Theme.of(context).textTheme.bodySmall),
        ],
      ],
    );
  }
}

class SettingsRadioGroup<T> extends StatelessWidget {
  const SettingsRadioGroup({
    super.key,
    required this.groupValue,
    required this.values,
    required this.labelFor,
    required this.onChanged,
    required this.heading,
    this.searchAlias = '',
  });

  final T groupValue;
  final Iterable<T> values;
  final String Function(T value) labelFor;
  final ValueChanged<T?> onChanged;
  final String heading;
  final String searchAlias;

  @override
  Widget build(BuildContext context) {
    return RadioGroup<T>(
      groupValue: groupValue,
      onChanged: onChanged,
      child: SettingsSearchColumn(
        mainAxisSize: MainAxisSize.min,
        heading: SettingsSubheading(heading, searchAlias: searchAlias),
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final value in values)
                GakujoFocusOutline(
                  child: RadioListTile<T>(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: value,
                    title: SettingsSearchLabel(labelFor(value)),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

const settingsExpansionDuration = Duration(milliseconds: 200);

class SettingsNavigationRow extends StatelessWidget {
  const SettingsNavigationRow({
    super.key,
    required this.label,
    required this.icon,
    required this.onTap,
    this.showDivider = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tile = GakujoFocusOutline(
      child: ListTile(
        minTileHeight: 40,
        contentPadding: EdgeInsets.zero,
        leading: Icon(icon, size: 18),
        title: SettingsSearchLabel(label),
        trailing: Icon(
          LucideIcons.chevronRight,
          size: 18,
          color: onTap == null
              ? theme.disabledColor
              : theme.colorScheme.onSurfaceVariant,
        ),
        enabled: onTap != null,
        onTap: onTap,
      ),
    );
    if (!showDivider) return tile;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        tile,
        Divider(
          height: 1,
          thickness: 1,
          color: theme.colorScheme.outlineVariant,
        ),
      ],
    );
  }
}

class SettingsExpansionSection extends StatefulWidget {
  const SettingsExpansionSection({
    super.key,
    required this.title,
    required this.icon,
    required this.child,
    this.initiallyExpanded = false,
    this.focusNodeOnExpand,
    this.onExpansionChanged,
    this.controller,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final IconData icon;
  final Widget child;
  final bool initiallyExpanded;
  final FocusNode? focusNodeOnExpand;
  final ValueChanged<bool>? onExpansionChanged;
  final ExpansibleController? controller;

  @override
  State<SettingsExpansionSection> createState() =>
      _SettingsExpansionSectionState();
}

class _SettingsExpansionSectionState extends State<SettingsExpansionSection> {
  final _localController = ExpansibleController();
  bool? _expandedBeforeSearch;
  bool _adjustingExpansion = false;
  ExpansibleController get _controller => widget.controller ?? _localController;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final searching =
        SettingsSearchScope.maybeOf(context)?.terms.isNotEmpty ?? false;
    if (searching == (_expandedBeforeSearch != null)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final expandedBeforeSearch = _expandedBeforeSearch;
      final inSearch =
          context
              .getInheritedWidgetOfExactType<SettingsSearchScope>()
              ?.terms
              .isNotEmpty ??
          false;
      if (inSearch == (expandedBeforeSearch != null)) return;
      _adjustingExpansion = true;
      if (inSearch) {
        _expandedBeforeSearch = _controller.isExpanded;
        _controller.expand();
      } else {
        _expandedBeforeSearch = null;
        if (expandedBeforeSearch == false) _controller.collapse();
        if (expandedBeforeSearch == true) _controller.expand();
      }
      _adjustingExpansion = false;
    });
  }

  @override
  void dispose() {
    _localController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GakujoFocusOutline(
      child: ExpansionTile(
        controller: _controller,
        leading: Icon(widget.icon, size: 18),
        title: SettingsSearchLabel(widget.title),
        subtitle: widget.subtitle == null
            ? null
            : SettingsSearchLabel(widget.subtitle!),
        initiallyExpanded: widget.initiallyExpanded,
        expansionAnimationStyle: MediaQuery.disableAnimationsOf(context)
            ? AnimationStyle.noAnimation
            : const AnimationStyle(duration: settingsExpansionDuration),
        maintainState: true,
        tilePadding: EdgeInsets.zero,
        shape: const Border(),
        collapsedShape: const Border(),
        childrenPadding: const EdgeInsets.only(bottom: 16),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        onExpansionChanged: (expanded) {
          if (_adjustingExpansion) return;
          widget.onExpansionChanged?.call(expanded);
          final focusNodeOnExpand = widget.focusNodeOnExpand;
          final focusNode = focusNodeOnExpand;
          if (!expanded || focusNode == null) {
            return;
          }
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (context.mounted && focusNode.canRequestFocus) {
              focusNode.requestFocus();
            }
          });
        },
        children: [widget.child],
      ),
    );
  }
}

class GakujoPageModeSection extends StatelessWidget {
  const GakujoPageModeSection({
    super.key,
    required this.pageMode,
    required this.onChanged,
  });

  final GakujoPageMode pageMode;
  final ValueChanged<GakujoPageMode?> onChanged;

  @override
  Widget build(BuildContext context) {
    return SettingsRadioGroup<GakujoPageMode>(
      groupValue: pageMode,
      values: GakujoPageMode.values,
      labelFor: (mode) => mode.label,
      onChanged: onChanged,
      heading: '開く画面',
      searchAlias: '表示版',
    );
  }
}

class GakujoStartupPageSection extends StatelessWidget {
  const GakujoStartupPageSection({
    super.key,
    required this.page,
    required this.onChanged,
  });
  final GakujoStartupPage page;
  final ValueChanged<GakujoStartupPage?> onChanged;
  @override
  Widget build(BuildContext context) => SettingsRadioGroup<GakujoStartupPage>(
    groupValue: page,
    values: GakujoStartupPage.values,
    labelFor: (value) => value.label,
    onChanged: onChanged,
    heading: '起動時に開くページ',
  );
}

class GakujoDesktopZoomSection extends StatelessWidget {
  const GakujoDesktopZoomSection({
    super.key,
    required this.settings,
    required this.onStartupChanged,
    required this.onFixedPercentChanged,
    required this.onStepChanged,
  });
  final GakujoDesktopZoomSettings settings;
  final ValueChanged<GakujoStartupZoom> onStartupChanged;
  final ValueChanged<int> onFixedPercentChanged;
  final ValueChanged<int> onStepChanged;
  @override
  Widget build(BuildContext context) => SettingsSearchColumn(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SettingsRadioGroup<GakujoStartupZoom>(
        groupValue: settings.startup,
        values: GakujoStartupZoom.values,
        labelFor: (value) =>
            value == GakujoStartupZoom.previous ? '前回の倍率を引き継ぐ' : '固定値',
        onChanged: (value) {
          if (value != null) onStartupChanged(value);
        },
        heading: '起動時の表示倍率',
      ),
      if (settings.startup == GakujoStartupZoom.fixed)
        Padding(
          padding: const EdgeInsets.only(top: 24),
          child: SettingsSearchColumn(
            heading: const SettingsSubheading('固定の表示倍率'),
            children: [
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: GakujoFixedZoomStepper(
                  value: settings.fixedPercent,
                  onChanged: onFixedPercentChanged,
                ),
              ),
            ],
          ),
        ),
      settingsGroupGap,
      SettingsRadioGroup<int>(
        groupValue: settings.stepPercent,
        values: GakujoDesktopZoomSettings.steps,
        labelFor: (value) => '$value%',
        onChanged: (value) {
          if (value != null) onStepChanged(value);
        },
        heading: '拡大・縮小の刻み',
      ),
    ],
  );
}

class GakujoFixedZoomStepper extends StatelessWidget {
  const GakujoFixedZoomStepper({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final int value;
  final ValueChanged<int> onChanged;

  void _step(int direction) {
    final next = (value + direction).clamp(
      (GakujoDesktopZoomSettings.minimum * 100).round(),
      (GakujoDesktopZoomSettings.maximum * 100).round(),
    );
    if (next != value) onChanged(next);
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _step(-1),
      const SingleActivator(LogicalKeyboardKey.arrowDown): () => _step(-1),
      const SingleActivator(LogicalKeyboardKey.arrowRight): () => _step(1),
      const SingleActivator(LogicalKeyboardKey.arrowUp): () => _step(1),
    },
    child: Focus(
      child: GakujoZoomActions(
        zoomPercent: value,
        showShortcutHints: false,
        canZoomOut: value > GakujoDesktopZoomSettings.minimum * 100,
        canZoomIn: value < GakujoDesktopZoomSettings.maximum * 100,
        onZoomOut: () => _step(-1),
        onZoomIn: () => _step(1),
      ),
    ),
  );
}

class GakujoAutoBackupSection extends StatelessWidget {
  const GakujoAutoBackupSection({
    super.key,
    required this.settings,
    required this.onIntervalChanged,
    required this.onGenerationsChanged,
  });
  final GakujoAutoBackupSettings settings;
  final ValueChanged<int?> onIntervalChanged;
  final ValueChanged<int?> onGenerationsChanged;
  @override
  Widget build(BuildContext context) => SettingsSearchColumn(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SettingsRadioGroup<int>(
        groupValue: settings.intervalHours,
        values: GakujoAutoBackupSettings.intervals,
        labelFor: (value) => '$value時間',
        onChanged: onIntervalChanged,
        heading: '自動バックアップの間隔',
      ),
      settingsGroupGap,
      SettingsRadioGroup<int>(
        groupValue: settings.generations,
        values: GakujoAutoBackupSettings.generationCounts,
        labelFor: (value) => '$value世代',
        onChanged: onGenerationsChanged,
        heading: '残す世代数',
      ),
    ],
  );
}

class GakujoReportInitialSortSection extends StatelessWidget {
  const GakujoReportInitialSortSection({
    super.key,
    required this.sort,
    required this.onChanged,
  });
  final GakujoReportInitialSort sort;
  final ValueChanged<GakujoReportInitialSort?> onChanged;
  @override
  Widget build(BuildContext context) =>
      SettingsRadioGroup<GakujoReportInitialSort>(
        groupValue: sort,
        values: GakujoReportInitialSort.values,
        labelFor: (value) => value.label,
        onChanged: onChanged,
        heading: '課題一覧の初期並び順',
      );
}

class SettingsSwitchTile extends StatelessWidget {
  const SettingsSwitchTile({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.subtitle,
    this.dense,
    this.contentPadding,
  });

  final String label;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final Widget? subtitle;
  final bool? dense;
  final EdgeInsetsGeometry? contentPadding;

  @override
  Widget build(BuildContext context) {
    final phone = isGakujoPhone(context);
    return SwitchListTile(
      title: SettingsSearchLabel(
        label,
        style: phone ? Theme.of(context).textTheme.bodyMedium : null,
      ),
      subtitle: subtitle,
      dense: phone ? false : dense,
      minTileHeight: phone ? 48 : null,
      visualDensity: phone ? VisualDensity.standard : null,
      contentPadding: contentPadding,
      value: value,
      onChanged: onChanged,
    );
  }
}

class FeatureFlagsSection extends StatelessWidget {
  const FeatureFlagsSection({
    super.key,
    required this.settings,
    required this.onChanged,
    this.flags = GakujoFeatureFlag.values,
    this.title = '機能のオン/オフ',
  });

  final List<GakujoFeatureFlag> flags;
  final String? title;
  final GakujoAppSettings settings;
  final void Function(GakujoFeatureFlag flag, bool enabled) onChanged;

  @override
  Widget build(BuildContext context) {
    return SettingsSearchColumn(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      heading: title == null ? null : SettingsSubheading(title!),
      children: [
        for (final flag in flags)
          GakujoFocusOutline(
            child: SettingsSwitchTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              label: flag.label,
              subtitle: switch (flag) {
                GakujoFeatureFlag.updateNotice => const SettingsSearchLabel(
                  'GitHub で1日1回確認',
                ),
                _ => null,
              },
              value: settings.isFeatureEnabled(flag),
              onChanged: (value) => onChanged(flag, value),
            ),
          ),
      ],
    );
  }
}

typedef NotificationPreferencesUpdate = GakujoNotificationPreferences Function(
  GakujoNotificationPreferences preferences,
);

typedef MessageNotificationUpdate = GakujoMessageNotificationSettings Function(
  GakujoMessageNotificationSettings messages,
);

class NotificationTopicsSection extends StatelessWidget {
  const NotificationTopicsSection({
    super.key,
    required this.topics,
    required this.messages,
    required this.notificationsEnabled,
    required this.onChanged,
    required this.onMessagesChanged,
    required this.keywordController,
    required this.canAddKeyword,
    required this.onKeywordInputChanged,
    required this.preferences,
    required this.onPreferencesChanged,
    this.remindersOnlyWhileOpen = false,
    this.notificationPermission,
    this.onOpenNotificationSettings,
  });

  final GakujoNotificationPreferences preferences;
  final Future<void> Function(NotificationPreferencesUpdate update)
  onPreferencesChanged;

  /// The OS cannot book reminders ahead here; they come from the open app.
  final bool remindersOnlyWhileOpen;
  final ValueListenable<bool?>? notificationPermission;
  final VoidCallback? onOpenNotificationSettings;

  final Set<GakujoNotificationTopic> topics;
  final GakujoMessageNotificationSettings messages;
  final bool notificationsEnabled;
  final void Function(GakujoNotificationTopic topic, bool enabled) onChanged;
  final Future<bool> Function(MessageNotificationUpdate update)
  onMessagesChanged;
  final TextEditingController keywordController;
  final bool canAddKeyword;
  final ValueChanged<String> onKeywordInputChanged;

  Future<void> _addKeyword() async {
    final keyword = keywordController.text;
    final saved = await onMessagesChanged(
      (current) => current.copyWith(
        keywords: normalizeMessageExcludeKeywords([
          ...current.keywords,
          keyword,
        ]),
      ),
    );
    if (!saved) return;
    keywordController.clear();
    onKeywordInputChanged('');
  }

  @override
  Widget build(BuildContext context) {
    return SettingsSearchColumn(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsSearchColumn(
          heading: const SettingsSubheading('通知する提出期限'),
          children: [
            if (!notificationsEnabled) const Text('「提出期限の通知」がオフです。'),
            if (notificationsEnabled && notificationPermission != null)
              ValueListenableBuilder<bool?>(
                valueListenable: notificationPermission!,
                builder: (context, granted, _) => granted == false
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('端末の設定で通知が許可されていません'),
                          if (onOpenNotificationSettings != null)
                            TextButton(
                              onPressed: onOpenNotificationSettings,
                              child: const Text('端末の通知設定を開く'),
                            ),
                        ],
                      )
                    : const SizedBox.shrink(),
              ),
            for (final topic in GakujoNotificationTopic.values)
              GakujoFocusOutline(
                child: CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: SettingsSearchLabel(topic.label),
                  value: topics.contains(topic),
                  onChanged: notificationsEnabled
                      ? (value) => onChanged(topic, value ?? false)
                      : null,
                ),
              ),
            GakujoFocusOutline(
              child: SettingsSwitchTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                label: '提出済みの課題は通知しない',
                value: preferences.skipSubmitted,
                onChanged: notificationsEnabled
                    ? (value) => unawaited(
                        onPreferencesChanged(
                          (current) => current.copyWith(skipSubmitted: value),
                        ),
                      )
                    : null,
              ),
            ),
          ],
        ),
        settingsGroupGap,
        SettingsSearchColumn(
          heading: SettingsSubheading(
            '締切前のリマインド',
            help: remindersOnlyWhileOpen ? '休止中の締切は次回起動時に通知' : '終了中も通知',
          ),
          children: [
            if (remindersOnlyWhileOpen) const Text('起動中のみ通知'),
            Wrap(
              spacing: 8,
              children: settingsSearchRows([
                for (final offset in GakujoReminderOffset.values)
                  GakujoFocusOutline(
                    child: FilterChip(
                      label: SettingsSearchLabel(offset.label),
                      selected: preferences.reminderOffsets.contains(offset),
                      onSelected: notificationsEnabled
                          ? (selected) => unawaited(
                              onPreferencesChanged(
                                (current) => current.copyWith(
                                  reminderOffsets: {
                                    for (final value in current.reminderOffsets)
                                      if (value != offset) value,
                                    if (selected) offset,
                                  },
                                ),
                              ),
                            )
                          : null,
                    ),
                  ),
              ]),
            ),
          ],
        ),
        settingsGroupGap,
        SettingsSearchColumn(
          heading: const SettingsSubheading('連絡通知', help: '設定後の通知が対象'),
          children: [
            RadioGroup<GakujoMessageNotificationMode>(
              groupValue: messages.mode,
              onChanged: (mode) {
                if (notificationsEnabled && mode != null) {
                  unawaited(
                    onMessagesChanged(
                      (current) => current.copyWith(mode: mode),
                    ),
                  );
                }
              },
              child: Column(
                children: [
                  for (final mode in GakujoMessageNotificationMode.values)
                    GakujoFocusOutline(
                      child: RadioListTile<GakujoMessageNotificationMode>(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: SettingsSearchLabel(mode.label),
                        value: mode,
                        enabled: notificationsEnabled,
                      ),
                    ),
                ],
              ),
            ),
            if (messages.mode == GakujoMessageNotificationMode.keywords) ...[
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextField(
                      controller: keywordController,
                      enabled: notificationsEnabled,
                      decoration: const InputDecoration(
                        label: SettingsSearchLabel('通知するキーワード'),
                        hintText: '例: 授業連絡、休講、締切',
                      ),
                      textInputAction: TextInputAction.done,
                      onChanged: onKeywordInputChanged,
                      onSubmitted: canAddKeyword
                          ? (_) {
                              unawaited(_addKeyword());
                            }
                          : null,
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    style: isGakujoPhone(context)
                        ? FilledButton.styleFrom(
                            minimumSize: const Size(48, 48),
                            disabledForegroundColor: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant,
                          )
                        : null,
                    onPressed: notificationsEnabled && canAddKeyword
                        ? () => unawaited(_addKeyword())
                        : null,
                    icon: const Icon(LucideIcons.plus),
                    label: const SettingsSearchLabel('追加'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (messages.keywords.isEmpty)
                const Text('キーワード未設定では通知しません')
              else
                const Text('表題・ジャンル・差出人などを照合します。'),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final keyword in messages.keywords)
                    InputChip(
                      label: SettingsSearchLabel(keyword),
                      onDeleted: notificationsEnabled
                          ? () => unawaited(
                              onMessagesChanged(
                                (current) => current.copyWith(
                                  keywords: [
                                    for (final value in current.keywords)
                                      if (value != keyword) value,
                                  ],
                                ),
                              ),
                            )
                          : null,
                    ),
                ],
              ),
            ],
          ],
        ),
      ],
    );
  }
}

class MessageExcludeKeywordsSection extends StatelessWidget {
  const MessageExcludeKeywordsSection({
    super.key,
    required this.keywords,
    required this.controller,
    required this.canAdd,
    required this.onChanged,
    required this.onAdd,
    required this.onRemove,
    this.focusNode,
  });

  final List<String> keywords;
  final TextEditingController controller;
  final bool canAdd;
  final ValueChanged<String> onChanged;
  final Future<void> Function() onAdd;
  final Future<void> Function(String keyword) onRemove;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextField(
                controller: controller,
                focusNode: focusNode,
                decoration: const InputDecoration(
                  label: SettingsSearchLabel('キーワード'),
                  hintText: '例: アンケート',
                ),
                textInputAction: TextInputAction.done,
                onChanged: onChanged,
                onSubmitted: canAdd
                    ? (_) {
                        unawaited(onAdd());
                      }
                    : null,
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
              style: isGakujoPhone(context)
                  ? FilledButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      disabledForegroundColor: Theme.of(context)
                          .colorScheme
                          .onSurfaceVariant,
                    )
                  : null,
              onPressed: canAdd ? () => unawaited(onAdd()) : null,
              icon: const Icon(LucideIcons.plus),
              label: const SettingsSearchLabel('追加'),
            ),
          ],
        ),
        const SizedBox(height: 12),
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
                  onDeleted: () => unawaited(onRemove(keyword)),
                ),
            ],
          ),
      ],
    );
  }
}

class DriveDownloadSwitch extends StatelessWidget {
  const DriveDownloadSwitch({
    super.key,
    required this.value,
    required this.signingIn,
    required this.enabled,
    required this.onChanged,
    this.subtitle,
    this.onCancel,
  });

  final bool value;
  final bool signingIn;
  final bool enabled;
  final String? subtitle;
  final ValueChanged<bool> onChanged;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) => GakujoFocusOutline(
    child: SettingsSwitchTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      label: 'Google ドライブにも保存',
      subtitle: signingIn
          ? Row(
              children: [
                const Expanded(child: LinearProgressIndicator()),
                if (onCancel != null)
                  TextButton(onPressed: onCancel, child: const Text('キャンセル')),
              ],
            )
          : subtitle == null
          ? null
          : Text(subtitle!),
      value: value,
      onChanged: signingIn || !enabled ? null : onChanged,
    ),
  );
}

class DriveSaveFolderTile extends StatelessWidget {
  const DriveSaveFolderTile({
    super.key,
    required this.name,
    required this.onChange,
  });

  final String? name;
  final VoidCallback onChange;

  @override
  Widget build(BuildContext context) => SettingsPickerRow(
    icon: LucideIcons.folderOpen,
    label: 'Google ドライブの保存先',
    value: name ?? '既定（マイドライブ / More Better Gakujo）',
    onPressed: onChange,
  );
}
