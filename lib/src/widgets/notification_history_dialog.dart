import 'package:flutter/material.dart';
import 'package:gakujo_theme/gakujo_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../gakujo_notification_history.dart';
import 'dialog_empty_state.dart';
import 'phone_dialog.dart';

class NotificationHistoryDialog extends StatefulWidget {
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
  State<NotificationHistoryDialog> createState() =>
      _NotificationHistoryDialogState();
}

class _NotificationHistoryDialogState extends State<NotificationHistoryDialog> {
  String _query = '';
  bool _newestFirst = true;

  @override
  Widget build(BuildContext context) {
    final phone = isGakujoPhone(context);
    return PhoneDialog(
      title: const Text('通知履歴'),
      compactDesktop: false,
      appBarBottom: phone && widget.account != null
          ? PhoneListFilters(
              search: TextField(
                decoration: const InputDecoration(
                  labelText: '通知履歴を検索',
                  prefixIcon: Icon(LucideIcons.search, size: 18),
                ),
                onChanged: (value) =>
                    setState(() => _query = value.trim().toLowerCase()),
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
      content: ValueListenableBuilder(
        valueListenable: widget.activeAccount,
        builder: (context, currentAccount, child) {
          if (widget.account == null || currentAccount != widget.account) {
            const state = DialogEmptyState(
              icon: LucideIcons.logIn,
              message: '学務にログインしてください。',
            );
            if (!phone) return state;
            return Center(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    state,
                    if (widget.onLogin case final onLogin?)
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(48, 48),
                          visualDensity: VisualDensity.standard,
                        ),
                        onPressed: () {
                          Navigator.of(context).pop();
                          onLogin();
                        },
                        icon: const Icon(LucideIcons.logIn),
                        label: const Text('ログイン画面を開く'),
                      ),
                  ],
                ),
              ),
            );
          }
          return child!;
        },
        child: FutureBuilder(
          future: widget.entries,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return const DialogEmptyState(
                icon: LucideIcons.circleAlert,
                message: '通知履歴を読み込めませんでした。',
              );
            }
            final entries = snapshot.data;
            if (entries == null) {
              return const SizedBox(
                width: 280,
                child: LinearProgressIndicator(),
              );
            }
            if (entries.isEmpty) {
              return DialogEmptyState(
                icon: LucideIcons.history,
                message: '通知履歴はありません。',
              );
            }
            final items = phone
                ? entries.where((entry) {
                    return entry.title.toLowerCase().contains(_query) ||
                        entry.body.toLowerCase().contains(_query);
                  }).toList()
                : entries;
            if (phone) {
              items.sort(
                (a, b) => _newestFirst
                    ? b.postedAt.compareTo(a.postedAt)
                    : a.postedAt.compareTo(b.postedAt),
              );
            }
            if (items.isEmpty) {
              return const DialogEmptyState(
                icon: LucideIcons.search,
                message: '一致する通知はありません。',
              );
            }
            final locale = MaterialLocalizations.of(context);
            return SizedBox(
              width: 512,
              child: ListView.builder(
                shrinkWrap: !phone,
                itemCount: items.length,
                itemBuilder: (context, index) {
                  final entry = items[index];
                  final date = entry.postedAt.toLocal();
                  final time = locale.formatTimeOfDay(
                    TimeOfDay.fromDateTime(date),
                    alwaysUse24HourFormat: true,
                  );
                  final url = widget.targetUrl(entry.url);
                  return ExpansionTile(
                    key: PageStorageKey<Object>(phone ? entry : index),
                    title: Text(entry.title),
                    subtitle: Text('${locale.formatCompactDate(date)} $time'),
                    expandedAlignment: AlignmentDirectional.centerStart,
                    expandedCrossAxisAlignment: CrossAxisAlignment.start,
                    iconColor: Theme.of(context).colorScheme.onSurfaceVariant,
                    collapsedIconColor: Theme.of(context)
                        .colorScheme
                        .onSurfaceVariant,
                    childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    children: [
                      if (entry.body.isNotEmpty)
                        SelectionArea(child: Text(entry.body)),
                      if (url != null)
                        TextButton(
                          onPressed: () => Navigator.of(context).pop(url),
                          child: const Text('元のページを開く'),
                        ),
                    ],
                  );
                },
              ),
            );
          },
        ),
      ),
      actions: [
        if (!isGakujoPhone(context))
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('閉じる'),
          ),
      ],
    );
  }
}
