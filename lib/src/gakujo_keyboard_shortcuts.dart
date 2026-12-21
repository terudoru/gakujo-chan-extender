import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

enum GakujoKeyboardAction {
  reload,
  back,
  forward,
  home,
  settings,
  zoomIn,
  zoomOut,
  zoomReset;

  static bool get supported => switch (defaultTargetPlatform) {
    TargetPlatform.windows ||
    TargetPlatform.linux ||
    TargetPlatform.macOS => true,
    _ => false,
  };

  static bool get _mac => defaultTargetPlatform == TargetPlatform.macOS;
  static String get _primaryLabel => _mac ? 'Cmd' : 'Ctrl';

  String get hint => switch (this) {
    reload => '$_primaryLabel+R',
    back => _mac ? 'Cmd+[' : 'Alt+←',
    forward => _mac ? 'Cmd+]' : 'Alt+→',
    home => _mac ? 'Cmd+Shift+H' : 'Alt+Home',
    settings => '$_primaryLabel+,',
    zoomIn => '$_primaryLabel++',
    zoomOut => '$_primaryLabel+−',
    zoomReset => '$_primaryLabel+0',
  };

  String tooltip(String label) => supported ? '$label ($hint)' : label;

  static GakujoKeyboardAction? forLayoutItem(String id) => switch (id) {
    'reload' => reload,
    'home' => home,
    'settings' => settings,
    _ => null,
  };

  static GakujoKeyboardAction? fromPageMessage(String message) =>
      switch (message) {
        'in' => zoomIn,
        'out' => zoomOut,
        'reset' => zoomReset,
        _ =>
          _pageBindings.values
              .where((action) => action.name == message)
              .firstOrNull,
      };

  static SingleActivator _primary(
    LogicalKeyboardKey key, {
    bool shift = false,
  }) => SingleActivator(
    key,
    control: !_mac,
    meta: _mac,
    shift: shift,
    includeRepeats: false,
  );

  static Map<SingleActivator, GakujoKeyboardAction> get _pageBindings => {
    _primary(LogicalKeyboardKey.keyR): reload,
    if (!_mac)
      const SingleActivator(LogicalKeyboardKey.f5, includeRepeats: false):
          reload,
    if (_mac) ...{
      _primary(LogicalKeyboardKey.bracketLeft): back,
      _primary(LogicalKeyboardKey.bracketRight): forward,
      _primary(LogicalKeyboardKey.keyH, shift: true): home,
    } else ...{
      const SingleActivator(
        LogicalKeyboardKey.arrowLeft,
        alt: true,
        includeRepeats: false,
      ): back,
      const SingleActivator(
        LogicalKeyboardKey.arrowRight,
        alt: true,
        includeRepeats: false,
      ): forward,
      const SingleActivator(
        LogicalKeyboardKey.home,
        alt: true,
        includeRepeats: false,
      ): home,
    },
    _primary(LogicalKeyboardKey.comma): settings,
  };

  static List<Map<String, Object>> get pageBindings => [
    for (final MapEntry(:key, :value) in _pageBindings.entries)
      {
        'key': switch (key.trigger) {
          LogicalKeyboardKey.arrowLeft => 'ArrowLeft',
          LogicalKeyboardKey.arrowRight => 'ArrowRight',
          LogicalKeyboardKey.f5 => 'F5',
          LogicalKeyboardKey.home => 'Home',
          _ => key.trigger.keyLabel.toLowerCase(),
        },
        'ctrl': key.control,
        'meta': key.meta,
        'alt': key.alt,
        'shift': key.shift,
        'action': value.name,
      },
  ];

  static Map<ShortcutActivator, VoidCallback> bindings(
    ValueChanged<GakujoKeyboardAction> invoke,
  ) => {
    for (final MapEntry(:key, :value) in _pageBindings.entries)
      key: () => invoke(value),
    ...zoomBindings(invoke),
  };

  static Map<ShortcutActivator, VoidCallback> zoomBindings(
    ValueChanged<GakujoKeyboardAction> invoke,
  ) => {
    for (final meta in [false, true])
      for (final shift in [false, true])
        for (final (key, action) in const [
          (LogicalKeyboardKey.equal, zoomIn),
          (LogicalKeyboardKey.add, zoomIn),
          (LogicalKeyboardKey.numpadAdd, zoomIn),
          (LogicalKeyboardKey.minus, zoomOut),
          (LogicalKeyboardKey.underscore, zoomOut),
          (LogicalKeyboardKey.numpadSubtract, zoomOut),
        ])
          SingleActivator(key, control: !meta, meta: meta, shift: shift): () =>
              invoke(action),
    for (final meta in [false, true])
      for (final key in [LogicalKeyboardKey.digit0, LogicalKeyboardKey.numpad0])
        SingleActivator(key, control: !meta, meta: meta): () =>
            invoke(zoomReset),
  };
}
