import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:gakujo_theme/gakujo_theme.dart';

import 'gakujo_local_prefs_store.dart';
import 'generated/site_theme.g.dart';

class GakujoSiteTheme {
  final _session = DateTime.now().microsecondsSinceEpoch.toString();
  int _revision = 0;
  bool _wasEnabled = false;
  // A page restored by Back may still have an earlier theme.
  bool get wasEnabled => _wasEnabled;
  ({bool kawaii, int? accent, Brightness brightness})? _key;
  Map<String, Object?>? _palette;

  Map<String, Object?> _colors(
    GakujoAppearance appearance,
    Brightness brightness,
  ) {
    final key = (
      kawaii: appearance.kawaii,
      accent: appearance.accent,
      brightness: brightness,
    );
    if (_key == key) return _palette!;
    final dark = brightness == Brightness.dark;
    final colors = (dark ? gakujoDarkTheme : gakujoTheme)(
      platform: defaultTargetPlatform,
      kawaii: key.kawaii,
      accent: key.accent == null ? null : Color(0xff000000 | key.accent!),
    ).colorScheme;
    String css(Color color) =>
        '#${color.toARGB32().toRadixString(16).substring(2)}';
    _key = key;
    return _palette = {
      'dark': dark,
      'font': key.kawaii ? 'Mochiy Pop One' : 'LINE Seed JP',
      'background': css(colors.surface),
      'card': css(
        dark ? colors.surfaceContainer : colors.surfaceContainerLowest,
      ),
      'text': css(colors.onSurface),
      'tint': css(colors.primaryContainer),
      'onTint': css(colors.onPrimaryContainer),
      'accent': css(colors.primary),
      'onAccent': css(colors.onPrimary),
      'line': css(colors.outlineVariant),
      'error': css(colors.error),
    };
  }

  // Document-start scripts are registered once per WebView. Later palette
  // changes are remembered by this tab until a new controller takes over.
  Map<String, Object?> _settings(
    GakujoAppearance appearance,
    Brightness brightness,
  ) {
    _wasEnabled |= appearance.matchSite;
    return {
      'session': _session,
      'palette': appearance.matchSite ? _colors(appearance, brightness) : null,
    };
  }

  String documentStart({
    required GakujoAppearance appearance,
    required Brightness brightness,
  }) => gakujoSiteThemeJs({
    'early': true,
    'revision': 0,
    ..._settings(appearance, brightness),
  });

  Future<void> apply({
    required GakujoAppearance appearance,
    required Brightness brightness,
    required Future<Object?> Function(String) evaluate,
    required bool Function() isCurrent,
  }) async {
    final revision = ++_revision;
    bool current() => revision == _revision && isCurrent();
    if (!current() || (!appearance.matchSite && !_wasEnabled)) return;
    Future<bool> send(Map<String, Object?> config) async {
      final result = await evaluate(
        gakujoSiteThemeJs({'revision': revision, ...config}),
      );
      return result == true || result == 'true' || result == 1;
    }

    try {
      final needsFont = await send(_settings(appearance, brightness));
      if (!current() || !needsFont || !appearance.matchSite) return;
      // Reuse the app asset. Keep each platform channel message small and
      // stop immediately if the page or user preference changes mid-transfer.
      final file = appearance.kawaii
          ? 'MochiyPopOne-Regular'
          : 'LINESeedJP-Regular';
      final font = await rootBundle.load('assets/fonts/$file.ttf');
      const chunkSize = 192 * 1024;
      for (var i = 0; i < font.lengthInBytes && current(); i += chunkSize) {
        final end = math.min(i + chunkSize, font.lengthInBytes);
        if (!await send({
          'size': font.lengthInBytes,
          'offset': i,
          'data': base64Encode(Uint8List.sublistView(font, i, end)),
        })) {
          return;
        }
      }
    } on Object catch (error) {
      if (current()) {
        developer.log(
          'Could not apply portal theme (${error.runtimeType})',
          name: 'MoreBetterGakujo',
        );
      }
    }
  }
}
