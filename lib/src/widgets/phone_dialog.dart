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
    this.compactDesktop = true,
  });

  final PreferredSizeWidget? appBarBottom;

  /// Preserves the full-screen layout of existing dialogs in narrow desktop
  /// windows. Dialogs migrating from a desktop alert can opt out.
  final bool compactDesktop;

  @override
  Widget build(BuildContext context) {
    final phone = isGakujoPhone(context);
    if (!phone && !(compactDesktop && MediaQuery.sizeOf(context).width < 600)) {
      return super.build(context);
    }
    final body = content is SizedBox ? (content! as SizedBox).child : content;
    return Dialog.fullscreen(
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: '閉じる',
            icon: Icon(phone ? LucideIcons.x : Icons.close),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          title: title,
          bottom: appBarBottom,
        ),
        body: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: body,
        ),
        bottomNavigationBar: phone && (actions?.isEmpty ?? true)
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
