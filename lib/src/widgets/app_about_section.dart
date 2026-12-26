import 'dart:async';

import 'package:flutter/material.dart';
import 'package:gakujo_theme/gakujo_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../app_update_service.dart';
import 'settings_sections.dart';
import 'settings_search.dart';

const appPageUrl = 'https://terudoru.com/apps/more-better-gakujo-flutter';

class AppAboutSection extends StatefulWidget {
  const AppAboutSection({super.key, required this.onOpenUrl, this.loadVersion});

  final void Function(Uri) onOpenUrl;
  final Future<String> Function()? loadVersion;

  @override
  State<AppAboutSection> createState() => _AppAboutSectionState();
}

class _AppAboutSectionState extends State<AppAboutSection> {
  String? _version;

  @override
  void initState() {
    super.initState();
    unawaited(_loadVersion());
  }

  Future<void> _loadVersion() async {
    try {
      final version =
          await (widget.loadVersion?.call() ??
              PackageInfo.fromPlatform().then((info) => installedAppVersion(info.version)));
      if (mounted) setState(() => _version = version);
    } on Object {
      // The rest of the section remains available.
    }
  }

  Future<void> _showLicenses() => Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (context) {
        final theme = Theme.of(context);
        final colors = theme.colorScheme;
        return Theme(
          data: theme.copyWith(
            // LicensePage gives its Material and Card an explicit elevation.
            colorScheme: theme.colorScheme.copyWith(shadow: Colors.transparent),
            shadowColor: Colors.transparent,
            cardColor: colors.surfaceContainerLow,
            scaffoldBackgroundColor: colors.surfaceContainerLow,
            highlightColor: Colors.transparent,
            listTileTheme: theme.listTileTheme.copyWith(
              selectedTileColor: colors.onSurface.withValues(alpha: .08),
              shape: const _InsetLicenseTileShape(),
              contentPadding: const EdgeInsets.symmetric(horizontal: 20),
            ),
            applyElevationOverlayColor: false,
            cardTheme: theme.cardTheme.copyWith(
              shadowColor: Colors.transparent,
              surfaceTintColor: Colors.transparent,
            ),
            appBarTheme: theme.appBarTheme.copyWith(
              backgroundColor: colors.surfaceContainerLow,
              shape: MediaQuery.sizeOf(context).width >= 840
                  ? const Border()
                  : Border(bottom: BorderSide(color: colors.outlineVariant)),
            ),
            dividerTheme: theme.dividerTheme.copyWith(
              color: colors.outlineVariant,
              thickness: 1,
            ),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) => Stack(
              fit: StackFit.expand,
              children: [
                LicensePage(
                  applicationName: 'More Better Gakujo',
                  applicationVersion: _version,
                  applicationLegalese: 'MIT License\n非公式アプリ',
                ),
                // Match Flutter LicensePage's wide layout breakpoint and
                // master panel width. The wide app bar has an extra bottom
                // slot for actions, so draw its toolbar divider here.
                if (constraints.maxWidth >= 840) ...[
                  Positioned(
                    top: MediaQuery.paddingOf(context).top + kToolbarHeight - 1,
                    left: 0,
                    right: 0,
                    height: 1,
                    child: IgnorePointer(
                      child: ColoredBox(color: colors.outlineVariant),
                    ),
                  ),
                  PositionedDirectional(
                    top: MediaQuery.paddingOf(context).top + kToolbarHeight,
                    bottom: 0,
                    start: 320,
                    width: 1,
                    child: IgnorePointer(
                      child: ColoredBox(color: colors.outlineVariant),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SettingsSubheading(
          'More Better Gakujo',
          icon: LucideIcons.graduationCap,
        ),
        const SizedBox(height: 4),
        Text('バージョン ${_version ?? '—'}'),
        const SizedBox(height: 8),
        SettingsSearchColumn.rows(
          children: [
            SettingsNavigationRow(
              label: 'アプリの説明',
              icon: LucideIcons.externalLink,
              onTap: () => widget.onOpenUrl(Uri.parse(appPageUrl)),
            ),
            SettingsNavigationRow(
              label: 'オープンソースライセンス',
              icon: LucideIcons.fileText,
              onTap: _showLicenses,
            ),
          ],
        ),
      ],
    );
  }
}

// The stock list paints both its selected tile and an outer Ink background.
// A local inset shape keeps the selectedTileColor inside the sidebar gutter.
class _InsetLicenseTileShape extends ShapeBorder {
  const _InsetLicenseTileShape();

  Rect _inset(Rect rect) => Rect.fromLTRB(
    rect.left + 12,
    rect.top + 2,
    rect.right - 12,
    rect.bottom - 2,
  );

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  ShapeBorder scale(double t) => this;

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {}

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      Path()..addRRect(
        const BorderRadius.all(Radius.circular(gakujoControlRadius))
            .toRRect(_inset(rect)),
      );

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      getOuterPath(rect, textDirection: textDirection);
}
