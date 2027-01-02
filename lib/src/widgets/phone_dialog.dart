import 'package:flutter/material.dart';
import 'package:gakujo_theme/gakujo_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

// Use the compact dimension so rotating a phone preserves its touch layout.
bool isGakujoPhone(BuildContext context) =>
    MediaQuery.sizeOf(context).shortestSide < 600 &&
    {
      TargetPlatform.android,
      TargetPlatform.iOS,
    }.contains(Theme.of(context).platform);

bool isGakujoLandscapePhone(BuildContext context) =>
    isGakujoPhone(context) &&
    MediaQuery.orientationOf(context) == Orientation.landscape;

Future<T?> showGakujoPhoneDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) => showGakujoDialog<T>(
  context: context,
  builder: builder,
  barrierDismissible: barrierDismissible,
  useSafeArea: !isGakujoPhone(context),
);

/// Keeps the desktop dialog while giving phone forms the whole viewport.
class PhoneDialog extends GakujoAlertDialog {
  const PhoneDialog({
    super.key,
    super.title,
    super.content,
    super.actions,
    super.constraints,
    super.titlePadding,
    super.contentPadding,
    super.actionsPadding,
    super.insetPadding,
    this.fullscreenBackgroundColor,
    this.fullscreenOnPhone = true,
    this.appBarBottom,
    this.appBarActions,
    this.compactDesktop = true,
  });

  final PreferredSizeWidget? appBarBottom;
  final List<Widget>? appBarActions;
  final Color? fullscreenBackgroundColor;
  final bool fullscreenOnPhone;

  /// Preserves the full-screen layout of existing dialogs in narrow desktop
  /// windows. Dialogs migrating from a desktop alert can opt out.
  final bool compactDesktop;

  @override
  Widget build(BuildContext context) {
    final phone = isGakujoPhone(context);
    final fullscreen = phone
        ? fullscreenOnPhone
        : compactDesktop && MediaQuery.sizeOf(context).width < 600;
    if (!fullscreen) return super.build(context);
    final body = content is SizedBox ? (content! as SizedBox).child : content;
    return Dialog.fullscreen(
      child: Scaffold(
        backgroundColor: fullscreenBackgroundColor,
        appBar: AppBar(
          backgroundColor: fullscreenBackgroundColor,
          shape: fullscreenBackgroundColor == null ? null : const Border(),
          leading: IconButton(
            tooltip: '閉じる',
            icon: Icon(phone ? LucideIcons.x : Icons.close),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          title: title,
          bottom: appBarBottom,
          actions: appBarActions,
        ),
        body: SafeArea(
          top: false,
          left: phone,
          right: phone,
          bottom: phone && (actions?.isEmpty ?? true),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: body,
          ),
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

PreferredSizeWidget phoneListSearch(BuildContext context, Widget search) {
  // A 56 dp field with room for larger system text and the surrounding inset.
  final scaled = MediaQuery.textScalerOf(context).scale(16);
  final height = 80.0 + (scaled > 16 ? (scaled - 16) * 2 : 0);
  return PreferredSize(
    preferredSize: Size.fromHeight(height),
    child: SizedBox(
      height: height,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: search,
      ),
    ),
  );
}
