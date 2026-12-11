import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:gakujo_theme/dialog_empty_state.dart';
import 'package:gakujo_theme/gakujo_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart' as pdfrx_material;

const previewMaxScale = 16.0;
const previewToolbarIconSize = 20.0;
const previewMenuIconSize = 18.0;

class PdfLoadFailure extends StatelessWidget {
  const PdfLoadFailure({super.key});

  @override
  Widget build(BuildContext context) => const Center(
    child: DialogEmptyState(
      icon: LucideIcons.circleAlert,
      message: 'PDFを開けません',
    ),
  );
}

/// Zoom input intercepted by a native host, delivered once to the viewer.
class PreviewZoomController extends ChangeNotifier {
  double factor = 1;

  void zoomBy(double value) {
    if (!value.isFinite || value <= 0) return;
    factor = value.clamp(.75, 1.33);
    notifyListeners();
  }
}

class PreviewMenuLabel extends StatelessWidget {
  const PreviewMenuLabel(this.icon, this.label, {this.checked, super.key});

  final IconData icon;
  final String label;
  final bool? checked;

  @override
  Widget build(BuildContext context) => Semantics(
    checked: checked,
    child: Row(
      children: [
        Icon(icon, size: previewMenuIconSize),
        const SizedBox(width: 12),
        Expanded(child: Text(label)),
        if (checked == true)
          const Icon(LucideIcons.check, size: previewMenuIconSize),
      ],
    ),
  );
}

/// Shared by every preview type so selection menus, localization and failure
/// feedback use the same Material widget family.
class PreviewApp extends StatelessWidget {
  const PreviewApp({super.key, required this.home, this.scaffoldMessengerKey});

  final Widget home;
  final GlobalKey<ScaffoldMessengerState>? scaffoldMessengerKey;

  ThemeData _theme({required bool dark}) {
    final theme = (dark ? gakujoDarkTheme : gakujoTheme)(
      platform: defaultTargetPlatform,
      previewChrome: true,
      fontFamily: 'MBGPreviewUI',
      fontFamilyFallback: const ['MBGPreviewNoto', 'Unifont'],
    );
    return theme.copyWith(
      scaffoldBackgroundColor: theme.colorScheme.surfaceContainerLow,
      appBarTheme: theme.appBarTheme.copyWith(
        backgroundColor: theme.colorScheme.surfaceContainerLow,
        toolbarHeight: switch (defaultTargetPlatform) {
          TargetPlatform.android || TargetPlatform.iOS => 48,
          _ => 40,
        },
      ),
      textTheme: theme.textTheme.apply(
        fontFamilyFallback: const ['MBGPreviewNoto', 'Unifont'],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      builder: gakujoMotionBuilder,
      scaffoldMessengerKey: scaffoldMessengerKey,
      debugShowCheckedModeBanner: false,
      title: 'PDFプレビュー',
      locale: const Locale('ja'),
      supportedLocales: const [Locale('ja')],
      localizationsDelegates: const [
        ...GlobalMaterialLocalizations.delegates,
        // pdfrx 2.10.1 still looks up the material_ui delegate.
        pdfrx_material.GlobalMaterialLocalizations.delegate,
      ],
      theme: _theme(dark: false),
      darkTheme: _theme(dark: true),
      themeMode: ThemeMode.system,
      home: home,
    );
  }
}
