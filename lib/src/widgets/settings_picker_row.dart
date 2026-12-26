import 'package:flutter/material.dart';

import 'phone_dialog.dart';
import 'settings_card.dart';
import 'settings_search.dart';

class SettingsPickerRow extends StatelessWidget {
  const SettingsPickerRow({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.onPressed,
    this.searchAlias = '',
  });

  final IconData icon;
  final String label;
  final String? value;
  final VoidCallback? onPressed;
  final String searchAlias;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final current = value;
    return InkWell(
      onTap: onPressed,
      excludeFromSemantics: true,
      canRequestFocus: false,
      borderRadius: BorderRadius.circular(10),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: settingsRowHeight(context)),
        child: Row(
          children: [
            // Lines the label up with the rows that have an icon tile.
            SizedBox(
              width: 28,
              child: Icon(icon, size: 18, color: colors.onSurfaceVariant),
            ),
            SizedBox(width: isGakujoPhone(context) ? 14 : 10),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final title = SettingsSearchLabel(
                    label,
                    style: theme.textTheme.bodyMedium,
                  );
                  final stacked =
                      constraints.maxWidth <
                      MediaQuery.textScalerOf(context).scale(240);
                  final display = current != null
                      ? _PickerValue(current, stacked: stacked)
                      : Badge(
                          backgroundColor: colors.surfaceContainerHighest,
                          textColor: colors.onSurfaceVariant,
                          label: const Text('未設定'),
                        );
                  if (current == null) {
                    return Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 4,
                      children: [title, display],
                    );
                  }
                  if (stacked) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 2,
                        children: [title, display],
                      ),
                    );
                  }
                  return Row(
                    children: [
                      Expanded(flex: 2, child: title),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 3,
                        child: Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: display,
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
            const SizedBox(width: 8),
            TextButton(
              onPressed: onPressed,
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 32),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: Text(value == null ? '選択' : '変更'),
            ),
          ],
        ),
      ),
    );
  }
}

class _PickerValue extends StatelessWidget {
  const _PickerValue(this.value, {required this.stacked});

  final bool stacked;

  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final alignment = stacked ? TextAlign.start : TextAlign.end;
    final style = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    if (MediaQuery.textScalerOf(context).scale(14) > 14) {
      return Text(value, style: style, textAlign: alignment);
    }
    return Tooltip(
      message: value,
      excludeFromSemantics: true,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final painter = TextPainter(
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
            locale: Localizations.maybeLocaleOf(context),
          );
          try {
            bool fits(String text) {
              painter.text = TextSpan(text: text, style: style);
              painter.layout();
              return painter.width <= constraints.maxWidth;
            }

            final singleLineValue = value.replaceAll('\n', ' · ');
            var display = singleLineValue;
            if (!fits(singleLineValue)) {
              final characters = singleLineValue.characters.toList();
              var low = 0;
              var high = characters.length - 1;
              display = '…';
              while (low <= high) {
                final count = (low + high) ~/ 2;
                final start = characters.take((count + 1) ~/ 2).join();
                final end = characters
                    .skip(characters.length - count ~/ 2)
                    .join();
                final candidate = '$start…$end';
                if (fits(candidate)) {
                  display = candidate;
                  low = count + 1;
                } else {
                  high = count - 1;
                }
              }
            }
            return Text(
              display,
              semanticsLabel: value,
              style: style,
              textAlign: alignment,
              maxLines: 1,
              overflow: TextOverflow.clip,
            );
          } finally {
            painter.dispose();
          }
        },
      ),
    );
  }
}
