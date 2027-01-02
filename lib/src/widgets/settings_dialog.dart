import 'package:flutter/material.dart';
import 'package:gakujo_theme/gakujo_theme.dart';

import 'phone_dialog.dart';
import 'settings_card.dart';
import 'settings_search.dart';
import 'settings_sections.dart';

/// Match settings cards to their page background and row typography.
class SettingsDialogTheme extends StatelessWidget {
  const SettingsDialogTheme({super.key, required this.child});

  static const titlePadding = EdgeInsets.fromLTRB(16, 8, 16, 4);
  static const contentPadding = EdgeInsets.symmetric(
    horizontal: 12,
    vertical: 4,
  );
  static const actionsPadding = EdgeInsets.fromLTRB(12, 4, 12, 8);

  final Widget child;

  @override
  Widget build(BuildContext context) => DialogTheme(
    data: DialogTheme.of(context)
        .copyWith(backgroundColor: settingsBackground(context)),
    child: ListTileTheme(data: settingsListTileTheme(context), child: child),
  );
}

/// Use the same card groups as settings, with the actions outside the scroll.
class SettingsFormDialog extends StatelessWidget {
  const SettingsFormDialog({
    super.key,
    required this.title,
    required this.icon,
    required this.children,
    required this.actions,
    this.width = 456,
  });

  final String title;
  final IconData icon;
  final List<Widget> children;
  final List<Widget> actions;
  final double width;

  @override
  Widget build(BuildContext context) => SettingsDialogTheme(
    child: GakujoAlertDialog(
      constraints: BoxConstraints.tightFor(width: width),
      insetPadding: const EdgeInsets.all(16),
      titlePadding: SettingsDialogTheme.titlePadding,
      contentPadding: SettingsDialogTheme.contentPadding,
      actionsPadding: SettingsDialogTheme.actionsPadding,
      title: SettingsSubheading(title, icon: icon),
      content: SingleChildScrollView(
        child: SettingsSearchColumn.cards(children: children),
      ),
      actions: actions,
    ),
  );
}

/// Only lists that need a keyboard or a search bar take the whole phone screen.
class SettingsListDialog extends StatelessWidget {
  const SettingsListDialog({
    super.key,
    required this.title,
    required this.icon,
    required this.content,
    this.action,
    this.navigation = const [],
    this.appBarActions,
    this.appBarBottom,
    this.fullscreenOnPhone = false,
    this.compactDesktop = false,
  });

  final String title;
  final IconData icon;
  final Widget content;
  final Widget? action;
  final List<Widget> navigation;
  final List<Widget>? appBarActions;
  final PreferredSizeWidget? appBarBottom;
  final bool fullscreenOnPhone;
  final bool compactDesktop;

  @override
  Widget build(BuildContext context) {
    final phone = fullscreenOnPhone && isGakujoPhone(context);
    return SettingsDialogTheme(
      child: PhoneDialog(
        fullscreenOnPhone: fullscreenOnPhone,
        compactDesktop: compactDesktop,
        insetPadding: const EdgeInsets.all(16),
        fullscreenBackgroundColor: settingsBackground(context),
        titlePadding: SettingsDialogTheme.titlePadding,
        contentPadding: SettingsDialogTheme.contentPadding,
        actionsPadding: SettingsDialogTheme.actionsPadding,
        title: phone
            ? Text(title)
            : Row(
                children: [
                  Expanded(child: SettingsSubheading(title, icon: icon)),
                  ...navigation,
                ],
              ),
        appBarActions: phone ? [...navigation, ...?appBarActions] : null,
        appBarBottom: appBarBottom,
        content: SizedBox(
          width: 432,
          child: phone
              ? Padding(
                  padding: const EdgeInsets.only(top: 4, bottom: 12),
                  child: content,
                )
              : content,
        ),
        actions: [
          ?action,
          if (!phone)
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('閉じる'),
            ),
        ],
      ),
    );
  }
}

/// Keep one card around the viewport so long histories are still built lazily.
class SettingsRecordList extends StatelessWidget {
  const SettingsRecordList({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.physics,
  });

  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final ScrollPhysics? physics;

  static const _leadingWidth = 28.0;
  static const _titleGap = 14.0;

  /// Match ListTile's density adjustment for rows with a SettingsIconTile.
  static double titleInsetWithIcon(BuildContext context) =>
      _leadingWidth + _titleGap + Theme.of(context).visualDensity.horizontal * 2;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SettingsCard(
      child: ListTileTheme.merge(
        contentPadding: EdgeInsets.zero,
        minVerticalPadding: settingsRowVerticalPadding(context),
        minLeadingWidth: _leadingWidth,
        horizontalTitleGap: _titleGap,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(gakujoControlRadius)),
        ),
        child: ExpansionTileTheme(
          data: ExpansionTileTheme.of(context).copyWith(
            shape: const Border(),
            collapsedShape: const Border(),
            tilePadding: EdgeInsets.zero,
            iconColor: colors.onSurfaceVariant,
            collapsedIconColor: colors.onSurfaceVariant,
            textColor: colors.onSurface,
          ),
          child: ListView.separated(
            shrinkWrap: true,
            physics: physics,
            itemCount: itemCount,
            separatorBuilder: (_, _) => const SettingsHairline(),
            itemBuilder: itemBuilder,
          ),
        ),
      ),
    );
  }
}
