import 'dart:async';

import 'package:flutter/material.dart';

/// Handles page presses that the native WebView received instead of Flutter's
/// modal barrier. Only the current menu route can be dismissed this way.
class WebViewPopupObserver extends NavigatorObserver {
  Route<dynamic>? _top;

  @override
  void didChangeTop(Route<dynamic> topRoute, Route<dynamic>? previousTopRoute) {
    _top = topRoute;
  }

  void onPagePointerDown() {
    final route = _top;
    if (route is PopupRoute<dynamic> &&
        route is! RawDialogRoute<dynamic> &&
        route.barrierDismissible &&
        route.barrierColor == null &&
        route.isCurrent) {
      unawaited(route.navigator!.maybePop());
    }
  }
}

const webViewPopupChannel = 'MbgPagePointerDown';
const webViewPopupScript = r'''
(() => {
  if (window.__mbgPagePointerDownInstalled) return;
  window.__mbgPagePointerDownInstalled = true;
  const documents = new WeakSet();
  const frameSelector = 'iframe, frame';
  function listen(doc) {
    if (!doc || documents.has(doc)) return;
    documents.add(doc);
    doc.addEventListener('pointerdown', (event) => {
      if (event.isTrusted && event.isPrimary && event.button === 0) {
        window.MbgPagePointerDown?.postMessage('');
      }
    }, { capture: true, passive: true });
    doc.addEventListener('load', (event) => {
      if (event.target.matches?.(frameSelector)) listen(event.target.contentDocument);
    }, true);
    doc.querySelectorAll(frameSelector).forEach((frame) => listen(frame.contentDocument));
  }
  listen(document);
})();
''';
