import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gakujo_theme/gakujo_theme.dart';

import '../web_view_service.dart';
import 'linux_find_bar.dart';
import 'linux_native_toolbar_tooltips.dart';

/// One find session per WebKit view, shared by the portal and the planner.
class LinuxPageFind extends ChangeNotifier {
  LinuxPageFind(this._page, {required this.enabled}) {
    _page.onFindRequest = _open;
    _page.onFindAgain = _repeat;
    _page.onFindResult = (matches, found) {
      if (!_visible) return;
      _matches = matches;
      _found = found;
      notifyListeners();
    };
  }

  final WebViewFlutterGakujoWebViewController _page;
  final bool Function() enabled;
  final _query = TextEditingController();
  final _focus = FocusNode();
  bool _visible = false;
  int _matches = 0;
  bool? _found;

  Map<ShortcutActivator, VoidCallback> get bindings => {
    const SingleActivator(LogicalKeyboardKey.keyF, control: true): _open,
    ...LinuxFindBar.repeatShortcuts(_repeat),
  };

  void _open({bool forward = true}) {
    if (!enabled()) return;
    final wasOpen = _visible;
    _visible = true;
    notifyListeners();
    if (!wasOpen && _query.text.isNotEmpty) {
      _search(_query.text, forward: forward);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_visible || !enabled()) return;
      _focus.requestFocus();
      _query.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _query.text.length,
      );
    });
  }

  void _search(String text, {bool forward = true}) {
    if (!_visible || !enabled()) return;
    if (_found != null) {
      _found = null;
      notifyListeners();
    }
    unawaited(_page.findText(text, forward: forward));
  }

  void _repeat(bool forward) {
    if (!_visible) {
      _open(forward: forward);
    } else if (_query.text.isNotEmpty) {
      _search(_query.text, forward: forward);
    }
  }

  void close({bool focusPage = false}) {
    if (!_visible) return;
    _visible = false;
    _matches = 0;
    _found = null;
    notifyListeners();
    unawaited(_page.finishFind(focusPage: focusPage));
  }

  Widget buildBar() => ListenableBuilder(
    listenable: this,
    builder: (context, _) => !_visible
        ? const SizedBox.shrink()
        : LinuxNativeToolbarTooltips(
            child: GakujoFadeIn(
              child: LinuxFindBar(
                controller: _query,
                focusNode: _focus,
                matches: _matches,
                found: _found,
                onRequestKeyboard: () => unawaited(_page.releaseLinuxFocus()),
                onFind: _search,
                onClose: () => close(focusPage: true),
              ),
            ),
          ),
  );

  @override
  void dispose() {
    _visible = false;
    _page.onFindRequest = null;
    _page.onFindAgain = null;
    _page.onFindResult = null;
    _query.dispose();
    _focus.dispose();
    super.dispose();
  }
}
