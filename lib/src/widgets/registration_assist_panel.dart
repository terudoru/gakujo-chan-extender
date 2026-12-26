import 'package:flutter/material.dart';
import 'package:gakujo_theme/gakujo_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../registration_handoff.dart';

class RegistrationAssistPanel extends StatelessWidget {
  const RegistrationAssistPanel({
    super.key,
    required this.status,
    this.onSkip,
    this.onNext,
    this.onCancel,
    this.onClose,
    this.onCopy,
  });

  final String status;
  final VoidCallback? onSkip;
  final VoidCallback? onNext;
  final VoidCallback? onCancel;
  final VoidCallback? onClose;
  final VoidCallback? onCopy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return GakujoFadeIn(
      child: Material(
        color: theme.colorScheme.surfaceContainerHigh,
        child: SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * .36,
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(LucideIcons.calendarPlus, size: 18),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Semantics(
                          liveRegion: true,
                          child: Text(
                            status,
                            style: theme.textTheme.titleSmall,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (onCancel != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      registrationSafetyText,
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      if (onSkip != null)
                        TextButton(onPressed: onSkip, child: const Text('飛ばす')),
                      if (onNext != null)
                        FilledButton(
                          onPressed: onNext,
                          child: const Text('次の科目'),
                        ),
                      if (onCancel != null)
                        TextButton(
                          onPressed: onCancel,
                          child: const Text('中止'),
                        ),
                      if (onClose != null)
                        TextButton(
                          onPressed: onClose,
                          child: const Text('閉じる'),
                        ),
                      if (onCopy != null)
                        TextButton(
                          onPressed: onCopy,
                          child: const Text('登録状況をコピー'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
