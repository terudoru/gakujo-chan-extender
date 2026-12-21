import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gakujo_theme/gakujo_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:webview_flutter_linux/webview_flutter_linux.dart'
    show LinuxDownloadProgress, LinuxKeyZoomAction;
import 'package:webview_flutter_windows/webview_flutter_windows.dart'
    as windows;

import '../gakujo_keyboard_shortcuts.dart';
import '../gakujo_startup_settings.dart';
import '../linux_overlay_guard.dart';
import '../star_sync/star_sync_google_auth.dart';
import '../web_view_service.dart';
import '../widgets/linux_download_strip.dart';
import '../widgets/linux_page_find.dart';
import '../widgets/linux_snack_bar_strip.dart';
import 'planner_broker.dart';
import 'planner_drive.dart';

/// One dedicated controller for the lifetime of this route; platform's normal
/// persistent website profile (cookies/localStorage/IndexedDB), never incognito.
class HostedPlannerPage extends StatefulWidget {
  const HostedPlannerPage({
    super.key,
    required this.service,
    required this.auth,
    required this.student,
    required this.signIn,
    required this.signOut,
    required this.onExternalLink,
    this.linuxMessagesKey,
    this.onOpenDownload,
    this.onAuthorized,
  });
  final GakujoWebViewService service;
  final StarSyncGoogleAuth auth;
  final String? Function() student;
  final Future<void> Function() signIn;
  final Future<void> Function() signOut;
  final ValueChanged<Uri> onExternalLink;
  final GlobalKey<LinuxSnackBarHostState>? linuxMessagesKey;
  final Future<void> Function(String path)? onOpenDownload;
  final VoidCallback? onAuthorized;
  @override
  State<HostedPlannerPage> createState() => _HostedPlannerPageState();
}

class _HostedPlannerPageState extends State<HostedPlannerPage> {
  static const _plannerUrl = 'https://gakujo.terudoru.com/syllabus/';
  final _downloads = <String, LinuxDownloadProgress>{};
  late final _messages =
      widget.linuxMessagesKey ?? GlobalKey<LinuxSnackBarHostState>();
  GakujoWebViewController? _controller;
  LinuxPageFind? _find;
  double _zoom = 1;
  double _pinchStart = 1;
  static const _zoomSettings = GakujoDesktopZoomSettings();
  late final NativePlannerDrive _drive;
  late final PlannerBroker _broker;
  Timer? _poll;
  int _document = 0;
  bool _configured = false;
  String? _capability;
  Uri? _bridgeDocumentUrl;
  String? _error;
  int _authReplies = 0;
  final _deferredSessions = <(Map<String, dynamic>, int)>[];
  final _channel = 'MbgPlannerNative${_random()}';
  static String _random() => List.generate(
    32,
    (_) => Random.secure().nextInt(16).toRadixString(16),
  ).join();

  @override
  void initState() {
    super.initState();
    _drive = NativePlannerDrive(widget.auth);
    _broker = PlannerBroker(
      auth: widget.auth,
      drive: _drive,
      student: widget.student,
      signIn: widget.signIn,
      signOut: widget.signOut,
      onAuthorized: widget.onAuthorized,
      onSession: (event) {
        if (_authReplies > 0) {
          _deferredSessions.add((event, _document));
        } else {
          unawaited(_emit(event, _document));
        }
      },
    );
    unawaited(_open());
  }

  Future<void> _refreshSession(int document) async {
    var delay = const Duration(milliseconds: 250);
    try {
      await _broker.refreshSession();
    } on Object {
      // Avoid repeatedly contacting Drive while it is unavailable.
      delay = const Duration(seconds: 5);
    }
    if (!mounted || document != _document) return;
    _poll = Timer(delay, () => unawaited(_refreshSession(document)));
  }

  void _invalidate() {
    _poll?.cancel();
    _poll = null;
    _document++;
    _capability = null;
    _bridgeDocumentUrl = null;
    _deferredSessions.clear();
    _broker.invalidate();
  }

  void _navigationStarted(String url) {
    // Windows also reports SourceChanged for pushState/replaceState and hashes.
    // Those retain the installed JS bridge; ContentLoading still invalidates
    // real documents (including a reload of the very same URL).
    final uri = Uri.tryParse(url);
    if (_bridgeDocumentUrl != null &&
        uri != null &&
        uri.removeFragment() == _bridgeDocumentUrl) {
      return;
    }
    _invalidate();
  }

  Future<void> _emit(Map<String, dynamic> value, int document) async {
    try {
      final controller = _controller;
      if (!mounted ||
          controller == null ||
          document != _document ||
          _capability == null) {
        return;
      }
      final capability = _capability;
      final url = await controller.currentUrl();
      if (!mounted ||
          document != _document ||
          url == null ||
          !isHostedPlanner(Uri.parse(url))) {
        return;
      }
      await controller.runJavaScript(
        'if(window === window.top && location.origin === "https://gakujo.terudoru.com" && location.pathname.startsWith("/syllabus/")) window.__mbgPlannerDeliver?.(${jsonEncode(capability)}, ${jsonEncode(value)});',
      );
    } on Object {
      /* A disappearing document has no reply target. */
    }
  }

  Future<void> _receive(String message) async {
    final document = _document;
    try {
      if (message.length > 26 * 1024 * 1024 || _capability == null) return;
      final envelope = jsonDecode(message);
      if (envelope is! List ||
          envelope.length != 2 ||
          envelope[0] != _capability) {
        return;
      }
      final controller = _controller!;
      final url = await controller.currentUrl();
      if (url == null || document != _document) return;
      final request = jsonDecode(envelope[1] as String);
      final auth =
          request is Map &&
          (request['op'] == 'signIn' || request['op'] == 'signOut');
      if (auth) _authReplies++;
      try {
        final reply = await _broker.handle(
          request,
          document: Uri.parse(url),
          topFrame: true,
        );
        await _emit(reply, document);
      } finally {
        if (auth) _authReplies--;
        if (_authReplies == 0) {
          final events = _deferredSessions.toList();
          _deferredSessions.clear();
          for (final (event, target) in events) {
            await _emit(event, target);
          }
        }
      }
    } on Object {
      /* Malformed, unauthenticated messages are ignored. */
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    _find?.close();
    _invalidate();
    setState(() => _error = message);
  }

  Future<void> _loadPage(GakujoWebViewController controller) async {
    try {
      await controller.loadUrl(_plannerUrl);
    } on Object {
      _showError('履修手帖を読み込めませんでした。');
    }
  }

  void _retry() {
    if (_error == null) return;
    setState(() => _error = null);
    final controller = _controller;
    unawaited(controller == null ? _open() : _loadPage(controller));
  }

  Future<void> _open() async {
    try {
      final native = widget.service is WindowsGakujoWebViewService
          ? windows.WebviewController()
          : null;
      final controller = _controller = native == null
          ? widget.service.createController()
          : WindowsGakujoWebViewController(native);
      await controller.setJavaScriptModeUnrestricted();
      if (!mounted) return;
      if (native != null) {
        await native.setPopupWindowPolicy(
          windows.WebviewPopupWindowPolicy.sameWindow,
        );
        // The native host guard runs before requests; path guard also runs in Dart.
        await native.setNavigationAllowlist(
          hosts: ['gakujo.terudoru.com'],
          hostSuffixes: [],
          pathPrefixes: ['/syllabus/'],
        );
      }
      await controller.addJavaScriptChannel(
        _channel,
        onMessageReceived: _receive,
      );
      await controller.setNavigationDelegate(
        GakujoNavigationDelegate(
          onNavigationStarting: _navigationStarted,
          onConfirmFormResubmission: () async {
            if (!mounted) return false;
            final document = _document;
            return await confirmFormResubmission(context) &&
                mounted &&
                document == _document;
          },
          onDocumentStarted: () {
            _find?.close();
            _invalidate();
          },
          onPageStarted: _navigationStarted,
          onNavigationRequest: (request) {
            final uri = Uri.tryParse(request.url);
            if (request.isMainFrame && uri != null && isHostedPlanner(uri)) {
              return GakujoNavigationDecision.navigate;
            }
            if (request.isMainFrame &&
                uri != null &&
                const {'http', 'https'}.contains(uri.scheme)) {
              widget.onExternalLink(uri);
            }
            return GakujoNavigationDecision.prevent;
          },
          onPageFinished: (url) async {
            final document = _document;
            bool current() =>
                mounted && document == _document && _error == null;
            try {
              if (!current() ||
                  !isHostedPlanner(Uri.parse(url)) ||
                  await controller.currentUrl() != url ||
                  !current()) {
                return;
              }
              // WebView2 also completes same-document hash navigations. Keep the
              // existing capability and bridge object until a real document starts.
              if (_bridgeDocumentUrl == Uri.parse(url).removeFragment()) return;
              if (controller is WebViewFlutterGakujoWebViewController) {
                await controller.installTrustedChannels();
              }
              if (!current()) return;
              final capability = _capability = _random();
              _bridgeDocumentUrl = Uri.parse(url).removeFragment();
              await controller.runJavaScript('''
            (() => {
              if(window !== window.top || location.origin !== 'https://gakujo.terudoru.com' || !location.pathname.startsWith('/syllabus/')) return;
              const channel = window[${jsonEncode(_channel)}];
              const capability = ${jsonEncode(capability)};
              Object.defineProperty(window, 'MbgPlannerBridge', {configurable:true, value:Object.freeze({postMessage(message) {
                channel.postMessage(JSON.stringify([capability,String(message)]));
              }})});
              Object.defineProperty(window, '__mbgPlannerDeliver', {configurable:true, value:(key, detail) => {
                if(key === capability) window.dispatchEvent(new CustomEvent('mbg:planner-bridge', {detail}));
              }});
              document.documentElement.dataset.plannerHost = 'app';
              document.addEventListener('click', e => { const a=e.target.closest?.('a[target="_blank"]'); if(a) a.target='_self'; }, true);
              window.dispatchEvent(new Event('mbg:planner-host'));
            })();
          ''');
              if (!current() || capability != _capability) return;
              // The broker emits the initial session only once per generation.
              // Wait for its recipient before starting periodic refreshes.
              await _refreshSession(document);
            } on Object {
              if (current()) _showError('履修手帖に接続できませんでした。');
            }
          },
          onWebResourceError: (error) {
            if (error.isForMainFrame == true) {
              _showError('履修手帖を読み込めませんでした。');
            }
          },
        ),
      );
      if (!mounted) return;
      if (defaultTargetPlatform == TargetPlatform.linux &&
          controller is WebViewFlutterGakujoWebViewController) {
        await controller.setLinuxBlobDownloadScope(_plannerUrl);
        if (!mounted) return;
        controller.onDownloadProgress = _updateDownload;
        controller.onDownloadSaved = (_, path) {
          final open = widget.onOpenDownload;
          final name = path.split('/').last;
          _messages.currentState?.show(
            GakujoSnackBar(
              content: Tooltip(
                message: name,
                excludeFromSemantics: true,
                child: Text('$name を保存しました'),
              ),
              action: open == null
                  ? null
                  : SnackBarAction(
                      label: '開く',
                      onPressed: () => unawaited(open(path)),
                    ),
              duration: const Duration(seconds: 12),
            ),
          );
        };
        controller.onPrintFailed = () => _downloadError('印刷できませんでした');
        controller.onDownloadFailed = (_, _) =>
            _downloadError('ファイルを保存できませんでした');
        _find = LinuxPageFind(controller, enabled: () => _canUsePage);
        controller.onKeyZoom = (action) => _zoomByKey(switch (action) {
          LinuxKeyZoomAction.zoomIn => GakujoKeyboardAction.zoomIn,
          LinuxKeyZoomAction.zoomOut => GakujoKeyboardAction.zoomOut,
          LinuxKeyZoomAction.reset => GakujoKeyboardAction.zoomReset,
        });
        controller.onWheelZoom = (dy, _) =>
            _setZoom(_zoom - dy * _zoomSettings.step);
        controller.onPinchZoom = (phase, scale, _) {
          if (phase == 'begin') _pinchStart = _zoom;
          if (phase == 'update') _setZoom(_pinchStart * scale);
        };
      }
      setState(() => _configured = true);
      await _loadPage(controller);
    } on Object {
      if (!mounted) return;
      final failed = _controller;
      _detachLinuxInput();
      _controller = null;
      _showError('履修手帖を開けませんでした。');
      if (failed != null) await failed.dispose();
    }
  }

  bool get _canUsePage =>
      mounted && _error == null && ModalRoute.isCurrentOf(context) != false;

  void _zoomByKey(GakujoKeyboardAction action) {
    _setZoom(switch (action) {
      GakujoKeyboardAction.zoomIn => _zoomSettings.changeBy(_zoom, 1),
      GakujoKeyboardAction.zoomOut => _zoomSettings.changeBy(_zoom, -1),
      GakujoKeyboardAction.zoomReset => 1.0,
      _ => _zoom,
    });
  }

  void _setZoom(double factor) {
    final page = _controller;
    if (page is! WebViewFlutterGakujoWebViewController || !_canUsePage) return;
    _zoom = GakujoDesktopZoomSettings.clamp(factor);
    unawaited(page.setLinuxZoomFactor(_zoom));
  }

  void _updateDownload(LinuxDownloadProgress progress) {
    if (!mounted) return;
    setState(() {
      if (progress.isActive) {
        _downloads[progress.id] = progress;
      } else {
        _downloads.remove(progress.id);
      }
    });
  }

  void _downloadError(String text) {
    _messages.currentState?.show(
      GakujoSnackBar(content: Text(text), duration: const Duration(seconds: 7)),
    );
  }

  Future<void> _cancelDownload(String id) async {
    final page = _controller;
    if (page is! WebViewFlutterGakujoWebViewController) return;
    try {
      await page.cancelLinuxDownload(id);
    } on Object {
      if (mounted) _downloadError('ダウンロードをキャンセルできませんでした');
    }
  }

  void _detachLinuxInput() {
    if (_find == null) return;
    _find?.dispose();
    _find = null;
    final page = _controller;
    if (page is WebViewFlutterGakujoWebViewController) {
      page.onKeyZoom = null;
      page.onWheelZoom = null;
      page.onPinchZoom = null;
      page.onDownloadProgress = null;
      page.onDownloadSaved = null;
      page.onPrintFailed = null;
      page.onDownloadFailed = null;
    }
  }

  @override
  void dispose() {
    _detachLinuxInput();
    _invalidate();
    _broker.dispose();
    _drive.close();
    final controller = _controller;
    if (controller != null) unawaited(controller.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: ModalRoute.of(context)?.impliesAppBarDismissal == true
          ? GakujoIconButton(
              icon: const Icon(LucideIcons.arrowLeftDir, size: 20),
              tooltip: MaterialLocalizations.of(context).backButtonTooltip,
              onPressed: () => Navigator.maybePop(context),
            )
          : null,
      title: const Text('履修手帖'),
    ),
    body: _body(context),
  );

  Widget _body(BuildContext context) {
    final body = _error != null
        ? Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_error!, textAlign: TextAlign.center),
                  const SizedBox(height: 8),
                  TextButton(onPressed: _retry, child: const Text('再読み込み')),
                ],
              ),
            ),
          )
        : !_configured
        ? const Center(child: CircularProgressIndicator())
        : ColoredBox(
            color: Theme.of(context).colorScheme.surface,
            child: widget.service.buildWidget(_controller!),
          );
    if (defaultTargetPlatform != TargetPlatform.linux) return body;
    final page = _controller;
    final native = page is WebViewFlutterGakujoWebViewController ? page : null;
    final visible = _configured && _error == null;
    return CallbackShortcuts(
      bindings: {
        if (visible) ...{
          ...?_find?.bindings,
          ...GakujoKeyboardAction.zoomBindings(_zoomByKey),
          const SingleActivator(LogicalKeyboardKey.f5): () => page!.reload(),
          const SingleActivator(LogicalKeyboardKey.keyR, control: true): () =>
              page!.reload(),
        },
      },
      child: LayoutBuilder(
        builder: (context, constraints) => Column(
          children: [
            if (visible) ?_find?.buildBar(),
            Expanded(
              child: !visible
                  ? body
                  : LinuxOverlayGuard(
                      obscured: null,
                      forceObscured: ModalRoute.isCurrentOf(context) == false,
                      onObscuredChanged: native?.setLinuxPageObscured,
                      takeSnapshot: native?.takeLinuxSnapshot,
                      hasNativeFocus: native?.hasLinuxFocus,
                      releaseNativeFocus: native?.releaseLinuxFocus,
                      restoreNativeFocus: native?.restoreLinuxFocus,
                      child: body,
                    ),
            ),
            LinuxDownloadArea(
              maxHeight: constraints.maxHeight * .45,
              children: [
                LinuxSnackBarHost(key: _messages),
                for (final item in _downloads.values)
                  LinuxDownloadStrip(
                    key: ValueKey(item.id),
                    progress: item,
                    onCancel: () => _cancelDownload(item.id),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
