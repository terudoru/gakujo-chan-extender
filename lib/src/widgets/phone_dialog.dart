import 'package:flutter/material.dart';
import 'package:gakujo_theme/gakujo_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

bool isGakujoPhone(BuildContext context) =>
    MediaQuery.sizeOf(context).width < 600 &&
    {
      TargetPlatform.android,
      TargetPlatform.iOS,
    }.contains(Theme.of(context).platform);

/// Keeps the desktop dialog while giving phone forms the whole viewport.
class PhoneDialog extends GakujoAlertDialog {
  const PhoneDialog({
    super.key,
    super.title,
    super.content,
    super.actions,
    super.constraints,
  });

  @override
  Widget build(BuildContext context) {
    if (!isGakujoPhone(context)) return super.build(context);
    final body = content is SizedBox ? (content! as SizedBox).child : content;
    return Dialog.fullscreen(
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: '閉じる',
            icon: const Icon(LucideIcons.x),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          title: title,
        ),
        body: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: body,
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: actions ?? const [],
            ),
          ),
        ),
      ),
    );
  }
}
