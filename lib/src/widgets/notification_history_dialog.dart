import 'package:flutter/material.dart';
import 'package:gakujo_theme/gakujo_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../gakujo_notification_history.dart';
import '../gakujo_starred_message_query.dart';
import 'dialog_empty_state.dart';
import 'phone_dialog.dart';
import 'settings_sections.dart';

class NotificationHistoryDialog extends StatelessWidget {
  const NotificationHistoryDialog({
    super.key,
    required this.account,
    required this.activeAccount,
    required this.entries,
    required this.targetUrl,
    this.onLogin,
  });

  final String? account;
  final ValueNotifier<String?> activeAccount;
  final Future<List<GakujoNotificationHistoryEntry>> entries;
  final String? Function(String?) targetUrl;
  final VoidCallback? onLogin;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: activeAccount,
    builder: (context, currentAccount, _) {
      final signedIn = account != null && currentAccount == account;
      return _HistoryDialog(
        // Dispose the query and scroll state when the account changes.
        key: ValueKey(signedIn ? account : null),
        entries: signedIn ? entries : null,
        targetUrl: targetUrl,
        onLogin: onLogin,
      );
    },
  );
}

class _HistoryDialog extends StatefulWidget {
  const _HistoryDialog({
    super.key,
    required this.entries,
    required this.targetUrl,
    required this.onLogin,
  });

  final Future<List<GakujoNotificationHistoryEntry>>? entries;
  final String? Function(String?) targetUrl;
  final VoidCallback? onLogin;

  @override
  State<_HistoryDialog> createState() => _HistoryDialogState();
}

class _HistoryDialogState extends State<_HistoryDialog> {
  final _search = TextEditingController();
  final _searchIndex = GakujoMessageSearch();
  bool _newestFirst = true;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final phone = isGakujoPhone(context);
    final signedIn = widget.entries != null;
    final query = _search.text.trim();
    final terms = GakujoMessageSearch.terms(query);
    return PhoneDialog(
      title: const Text('通知履歴'),
      compactDesktop: false,
      appBarBottom: phone && signedIn
          ? PhoneListFilters(
              search: TextField(
                controller: _search,
                decoration: InputDecoration(
                  labelText: '通知履歴を検索',
                  prefixIcon: _search.text.isEmpty
                      ? const Icon(LucideIcons.search, size: 18)
                      : null,
                  suffixIcon: _search.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: '検索をクリア',
                          icon: const Icon(LucideIcons.x, size: 18),
                          onPressed: () => setState(_search.clear),
                        ),
                ),
                onChanged: (_) => setState(() {}),
              ),
              sort: GakujoDropdownButton<bool>(
                value: _newestFirst,
                items: const [
                  DropdownMenuItem(value: true, child: Text('新しい順')),
                  DropdownMenuItem(value: false, child: Text('古い順')),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _newestFirst = value);
                },
              ),
            )
          : null,
      constraints: const BoxConstraints(minWidth: 280, maxWidth: 560),
      content: FutureBuilder(
        key: ObjectKey(widget.entries),
        future: widget.entries,
        builder: (context, snapshot) {
          if (!signedIn) {
            const state = DialogEmptyState(
              icon: LucideIcons.logIn,
              message: '学情にログインしてください。',
            );
            final prompt = SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  state,
                  if (widget.onLogin case final onLogin?)
                    FilledButton.icon(
                      style: phone
                          ? FilledButton.styleFrom(
                              minimumSize: const Size(48, 48),
                              visualDensity: VisualDensity.standard,
                            )
                          : null,
                      onPressed: () {
                        Navigator.of(context).pop();
                        onLogin();
                      },
                      icon: const Icon(LucideIcons.logIn),
                      label: const Text('ログイン画面'),
                    ),
                ],
              ),
            );
            return phone ? Center(child: prompt) : prompt;
          }
          if (snapshot.hasError) {
            return const DialogEmptyState(
              icon: LucideIcons.circleAlert,
              message: '通知履歴を読み込めませんでした。',
            );
          }
          final entries = snapshot.data;
          if (entries == null) {
            return const SizedBox(width: 280, child: LinearProgressIndicator());
          }
          if (entries.isEmpty) {
            return DialogEmptyState(
              icon: LucideIcons.history,
              message: '通知履歴はありません。',
            );
          }
          // loadHistory returns newest first on native and Flutter platforms.
          final items = phone && terms.isNotEmpty
              ? entries.where((entry) {
                  return _searchIndex.matches(
                    entry,
                    terms,
                    () => entry.title,
                    () => entry.body,
                  );
                }).toList()
              : entries;
          if (items.isEmpty) {
            return const DialogEmptyState(
              icon: LucideIcons.search,
              message: '一致する通知はありません。',
            );
          }
          final locale = MaterialLocalizations.of(context);
          return GakujoFadeIn(
            child: SizedBox(
              width: 512,
              child: ListView.builder(
                key: ValueKey((query, _newestFirst)),
                shrinkWrap: !phone,
                itemCount: items.length,
                itemBuilder: (context, index) {
                  final entry = phone && !_newestFirst
                      ? items[items.length - 1 - index]
                      : items[index];
                  final date = entry.postedAt.toLocal();
                  final time = locale.formatTimeOfDay(
                    TimeOfDay.fromDateTime(date),
                    alwaysUse24HourFormat: true,
                  );
                  final url = widget.targetUrl(entry.url);
                  final display = entry.display;
                  final kind = display.kind;
                  final theme = Theme.of(context);
                  final colors = theme.colorScheme;
                  final icon = switch (kind?.split('（').first) {
                    '連絡通知' => LucideIcons.megaphone,
                    final String label when label.endsWith('小テスト') =>
                      LucideIcons.clipboardPen,
                    final String label when label.endsWith('レポート') =>
                      LucideIcons.fileText,
                    final String label when label.endsWith('アンケート') =>
                      LucideIcons.listChecks,
                    _ => LucideIcons.bell,
                  };
                  return ExpansionTile(
                    key: PageStorageKey<Object>(phone ? entry : index),
                    leading: SettingsIconTile(icon, size: 32),
                    title: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (kind != null)
                          Text(
                            kind,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: colors.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        Text(display.headline),
                      ],
                    ),
                    subtitle: Text('${locale.formatCompactDate(date)} $time'),
                    shape: const Border(),
                    collapsedShape: const Border(),
                    expandedAlignment: AlignmentDirectional.centerStart,
                    expandedCrossAxisAlignment: CrossAxisAlignment.start,
                    iconColor: colors.onSurfaceVariant,
                    collapsedIconColor: colors.onSurfaceVariant,
                    // Aligned with the title beside the icon.
                    childrenPadding: const EdgeInsets.fromLTRB(60, 0, 16, 12),
                    children: [
                      if (display.detail.isNotEmpty)
                        SelectionArea(
                          child: Text(
                            display.detail,
                            style: const TextStyle(height: 1.6),
                          ),
                        ),
                      if (url != null)
                        TextButton(
                          onPressed: () => Navigator.of(context).pop(url),
                          child: const Text('元のページ'),
                        ),
                    ],
                  );
                },
              ),
            ),
          );
        },
      ),
      actions: [
        if (!phone)
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('閉じる'),
          ),
      ],
    );
  }
}
