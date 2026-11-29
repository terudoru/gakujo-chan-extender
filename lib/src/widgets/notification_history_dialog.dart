import 'package:flutter/material.dart';
import 'package:gakujo_theme/gakujo_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../gakujo_notification_history.dart';
import 'dialog_empty_state.dart';
import 'phone_dialog.dart';

class NotificationHistoryDialog extends StatelessWidget {
  const NotificationHistoryDialog({
    super.key,
    required this.account,
    required this.activeAccount,
    required this.entries,
    required this.targetUrl,
  });

  final String? account;
  final ValueNotifier<String?> activeAccount;
  final Future<List<GakujoNotificationHistoryEntry>> entries;
  final String? Function(String?) targetUrl;

  @override
  Widget build(BuildContext context) {
    return PhoneDialog(
      title: const Text('通知履歴'),
      constraints: const BoxConstraints(minWidth: 280, maxWidth: 560),
      content: ValueListenableBuilder(
        valueListenable: activeAccount,
        builder: (context, currentAccount, child) {
          if (account == null || currentAccount != account) {
            return const DialogEmptyState(
              icon: LucideIcons.logIn,
              message: '学務にログインしてください。',
            );
          }
          return child!;
        },
        child: FutureBuilder(
          future: entries,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return const DialogEmptyState(
                icon: LucideIcons.circleAlert,
                message: '通知履歴を読み込めませんでした。',
              );
            }
            final items = snapshot.data;
            if (items == null) {
              return const SizedBox(
                width: 280,
                child: LinearProgressIndicator(),
              );
            }
            if (items.isEmpty) {
              return DialogEmptyState(
                icon: LucideIcons.history,
                message: '通知履歴はありません。',
              );
            }
            final locale = MaterialLocalizations.of(context);
            return SizedBox(
              width: 512,
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: items.length,
                itemBuilder: (context, index) {
                  final entry = items[index];
                  final date = entry.postedAt.toLocal();
                  final time = locale.formatTimeOfDay(
                    TimeOfDay.fromDateTime(date),
                    alwaysUse24HourFormat: true,
                  );
                  final url = targetUrl(entry.url);
                  return ExpansionTile(
                    key: PageStorageKey(index),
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
