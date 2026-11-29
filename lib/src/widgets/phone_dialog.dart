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
    this.appBarBottom,
  });

  final PreferredSizeWidget? appBarBottom;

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
          bottom: appBarBottom,
        ),
        body: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: body,
        ),
        bottomNavigationBar: actions?.isEmpty ?? true
            ? null
            : SafeArea(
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

class PhoneListFilters extends StatelessWidget implements PreferredSizeWidget {
  const PhoneListFilters({super.key, required this.search, required this.sort});

  final Widget search;
  final Widget sort;

  @override
  Size get preferredSize => const Size.fromHeight(64);

  @override
  Widget build(BuildContext context) => SizedBox(
    height: preferredSize.height,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          Expanded(child: search),
          const SizedBox(width: 12),
          sort,
        ],
      ),
    ),
  );
}
