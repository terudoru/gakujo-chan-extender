import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:package_info_plus/package_info_plus.dart';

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
              PackageInfo.fromPlatform().then((info) => info.version));
      if (mounted) setState(() => _version = version);
    } on Object {
      // The rest of the section remains available.
    }
  }

  Future<void> _showLicenses() => Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (context) {
        final theme = Theme.of(context);
        final divider = theme.colorScheme.outlineVariant;
        return Theme(
          data: theme.copyWith(
            // LicensePage gives its Material and Card an explicit elevation.
            colorScheme: theme.colorScheme.copyWith(shadow: Colors.transparent),
            shadowColor: Colors.transparent,
            cardColor: theme.scaffoldBackgroundColor,
            applyElevationOverlayColor: false,
            cardTheme: theme.cardTheme.copyWith(
              shadowColor: Colors.transparent,
              surfaceTintColor: Colors.transparent,
            ),
            dividerTheme: theme.dividerTheme.copyWith(
              color: divider,
              thickness: 1,
            ),
          ),
          child: LicensePage(
            applicationName: 'More Better Gakujo',
            applicationVersion: _version,
            applicationLegalese: 'MIT License\n非公式アプリ',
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
        const SettingsSubheading('More Better Gakujo'),
        Text('バージョン ${_version ?? '—'}'),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: settingsSearchRows([
            OutlinedButton.icon(
              onPressed: () => widget.onOpenUrl(Uri.parse(appPageUrl)),
              icon: const Icon(LucideIcons.externalLink),
              label: const SettingsSearchLabel('アプリの説明'),
            ),
            OutlinedButton.icon(
              onPressed: _showLicenses,
              icon: const Icon(LucideIcons.fileText),
              label: const SettingsSearchLabel('オープンソースライセンス'),
            ),
          ]),
        ),
      ],
    );
  }
}
