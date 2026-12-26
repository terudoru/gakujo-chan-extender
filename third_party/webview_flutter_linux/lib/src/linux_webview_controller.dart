import 'dart:async';
import 'dart:io';
import 'dart:ui' show Offset;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as path;
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

import 'linux_navigation_delegate.dart';
import 'linux_webview_constants.dart';
import 'linux_webview_creation_params.dart';
import 'linux_webview_download.dart';
import 'linux_webview_requests.dart';

part 'linux_webview_events.dart';

enum LinuxKeyZoomAction { zoomIn, zoomOut, reset }

// More Better Gakujo patch: omit fork-only session and scripting APIs.
Future<void> _disposeFinalizedLinuxWebView(
  _LinuxWebViewDisposal disposal,
) async {
  try {
    await disposal.dispose();
  } catch (_) {
    // The Flutter engine can already be detached when a finalizer runs.
    return;
  }
}

class LinuxWebViewController extends PlatformWebViewController {
  LinuxWebViewController(PlatformWebViewControllerCreationParams params)
    : super.implementation(
        params is LinuxWebViewControllerCreationParams
            ? params
            : LinuxWebViewControllerCreationParams.fromPlatformWebViewControllerCreationParams(
                params,
              ),
      ) {
    _startInitialization();
  }

  static final Finalizer<_LinuxWebViewDisposal> _finalizer =
      Finalizer<_LinuxWebViewDisposal>((_LinuxWebViewDisposal disposal) {
        unawaited(_disposeFinalizedLinuxWebView(disposal));
      });

  static const MethodChannel rootChannel = MethodChannel(
    linuxWebViewChannelPrefix,
  );

  /// Initializes the shared WebKitGTK environment or reuses its configuration.
  ///
  /// Configure custom directories before creating a controller or using cookie
  /// and website-data managers. With no options, an existing environment is
  /// reused; otherwise WebKitGTK's default directories are used.
  ///
  /// [userDataPath] stores persistent website data and [cachePath] stores cache
  /// files. Relative paths are resolved against the current working directory.
  /// Explicit options must match the active configuration, including omitted
  /// paths, which select platform defaults. Empty paths also select defaults.
  /// Conflicting options throw a [PlatformException] with code
  /// `environment_configuration_conflict` without replacing the environment.
  /// Existing website data is not moved when custom directories are selected.
  static Future<void> ensureEnvironment({
    String? userDataPath,
    String? cachePath,
  }) => _configureEnvironment(
    'ensureEnvironment',
    userDataPath: userDataPath,
    cachePath: cachePath,
  );

  /// Explicitly initializes the shared WebKitGTK environment.
  ///
  /// Throws `environment_already_initialized` after the environment has been
  /// initialized, even with the same options. Prefer [ensureEnvironment] when
  /// independent components may initialize the shared environment.
  static Future<void> initializeEnvironment({
    String? userDataPath,
    String? cachePath,
  }) => _configureEnvironment(
    'initializeEnvironment',
    userDataPath: userDataPath,
    cachePath: cachePath,
  );

  static Future<void> _configureEnvironment(
    String method, {
    String? userDataPath,
    String? cachePath,
  }) async {
    for (final entry in <String, String?>{
      'userDataPath': userDataPath,
      'cachePath': cachePath,
    }.entries) {
      if (entry.value?.contains('\u0000') ?? false) {
        throw ArgumentError.value(
          entry.value,
          entry.key,
          'Contains a NUL byte',
        );
      }
    }
    await rootChannel.invokeMethod<void>(method, <String, Object?>{
      'userDataPath': userDataPath,
      'cachePath': cachePath,
    });
  }

  static final RegExp _javaScriptIdentifierPattern = RegExp(
    r'^[A-Za-z_$][A-Za-z0-9_$]*$',
  );

  Future<void>? _readyFuture;
  final ValueNotifier<Object?> initializationError = ValueNotifier(null);
  Completer<void> _initializationRetry = Completer<void>();

  Future<void> get ready => _readyFuture!;

  void _startInitialization() {
    final attempt = _initialize(WeakReference<LinuxWebViewController>(this));
    _readyFuture = attempt;
    unawaited(attempt.then<void>(
      (_) {},
      onError: (Object error, StackTrace _) {
        if (!_disposed) initializationError.value = error;
      },
    ));
  }

  Future<void> retryInitialization() async {
    if (_disposed) throw StateError('This LinuxWebViewController is disposed.');
    if (initializationError.value == null) return;
    final previousRetry = _initializationRetry;
    _initializationRetry = Completer<void>();
    initializationError.value = null;
    _startInitialization();
    previousRetry.complete();
    await ready;
  }
  MethodChannel? _channel;
  EventChannel? _eventChannel;
  StreamSubscription<dynamic>? _eventSubscription;
  _LinuxWebViewDisposal? _nativeDisposal;

  LinuxNavigationDelegate? _navigationDelegate;
  final Map<String, JavaScriptChannelParams> _javaScriptChannels =
      <String, JavaScriptChannelParams>{};

  String? _currentUrl;
  String? _title;
  String? _userAgent;
  bool _canGoBack = false;
  bool _canGoForward = false;
  bool _disposed = false;
  int _frameSequence = 0;
  Future<void>? _disposeFuture;

  void Function(JavaScriptConsoleMessage consoleMessage)? _onConsoleMessage;
  void Function(ScrollPositionChange scrollPositionChange)?
  _onScrollPositionChange;
  void Function(PlatformWebViewPermissionRequest request)? _onPermissionRequest;
  Future<void> Function(JavaScriptAlertDialogRequest request)?
  _onJavaScriptAlertDialog;
  Future<bool> Function(JavaScriptConfirmDialogRequest request)?
  _onJavaScriptConfirmDialog;
  Future<String> Function(JavaScriptTextInputDialogRequest request)?
  _onJavaScriptTextInputDialog;

  // More Better Gakujo patch: route native history input through app history.
  Future<void> Function(bool back)? _onHistoryNavigationRequest;
  Future<void> Function(bool bypassCache)? onReloadRequest;

  /// A form reload is cancelled unless explicitly confirmed.
  Future<bool> Function()? onConfirmFormResubmission;
  VoidCallback? onReloadAccepted;
  VoidCallback? onPrintFailed;

  /// Handles mouse side buttons and browser history keys instead of WebKitGTK.
  /// Passing null restores navigation through the WebView's own history.
  void setOnHistoryNavigationRequest(Future<void> Function(bool back)? handler) {
    _onHistoryNavigationRequest = handler;
  }

  // More Better Gakujo patch: native wheel input cannot reach Flutter listeners.
  void Function(double dyNotches, Offset position)? _onWheelZoom;
  void Function(LinuxKeyZoomAction action)? _onKeyZoom;
  void Function(double dxNotches, double dyNotches)? _onWheelScroll;

  /// Ctrl+wheel notches and the pointer position relative to the WebKit widget.
  void setOnWheelZoom(
    void Function(double dyNotches, Offset position)? handler,
  ) {
    _onWheelZoom = handler;
  }

  /// Ctrl+=/Ctrl++/Ctrl+-/Ctrl+0 from the native WebKit widget.
  void setOnKeyZoom(void Function(LinuxKeyZoomAction action)? handler) {
    _onKeyZoom = handler;
  }

  void Function(LinuxDownloadProgress progress)? _onDownloadProgress;

  void setOnDownloadProgress(void Function(LinuxDownloadProgress)? handler) {
    _onDownloadProgress = handler;
  }

  Future<void> cancelDownload(String id) =>
      _invoke<void>('cancelDownload', <String, Object?>{'id': id});

  // More Better Gakujo patch: WebKitGTK saves undelegated downloads silently.
  void Function(String url, String path)? _onDownloadSaved;
  void Function(String url, String description)? _onDownloadFailed;

  /// A download WebKit saved by itself into the default download directory.
  void setOnDownloadSaved(void Function(String url, String path)? handler) {
    _onDownloadSaved = handler;
  }

  /// A download WebKit started by itself but could not save.
  void setOnDownloadFailed(
    void Function(String url, String description)? handler,
  ) {
    _onDownloadFailed = handler;
  }

  /// Unmodified horizontal wheel input; WebKit still scrolls the page.
  void setOnWheelScroll(
    void Function(double dxNotches, double dyNotches)? handler,
  ) {
    _onWheelScroll = handler;
  }

  void Function(String phase, double scale, Offset position)? _onPinchZoom;

  /// Touchpad pinch phases, scale relative to the start, and widget position.
  void setOnPinchZoom(
    void Function(String phase, double scale, Offset position)? handler,
  ) {
    _onPinchZoom = handler;
  }

  // More Better Gakujo patch: native find results and shortcuts for the app bar.
  void Function()? _onFindRequest;
  void Function(bool forward)? _onFindAgain;
  void Function(int matches, bool found)? _onFindResult;

  Future<void> findText(String text, {bool forward = true}) {
    return _invoke<void>('findText', <String, Object?>{
      'text': text,
      'forward': forward,
    });
  }

  /// [focusPage] gives the keyboard back to the page, as closing a find bar
  /// does in browsers.
  Future<void> finishFind({bool focusPage = false}) =>
      _invoke<void>('findFinish', <String, Object?>{'focusPage': focusPage});

  void setOnFindRequest(void Function()? handler) {
    _onFindRequest = handler;
  }

  void setOnFindAgain(void Function(bool forward)? handler) {
    _onFindAgain = handler;
  }

  void setOnFindResult(void Function(int matches, bool found)? handler) {
    _onFindResult = handler;
  }

  Future<void> _initialize(
    WeakReference<LinuxWebViewController> weakThis,
  ) async {
    final int id =
        await rootChannel.invokeMethod<int>(
          'createWebView',
          _linuxParams.incognito ? <String, Object?>{'incognito': true} : null,
        ) ??
        (throw StateError('Failed to create Linux WebView instance.'));
    _channel = MethodChannel('$linuxWebViewChannelPrefix/$id');
    _eventChannel = EventChannel('$linuxWebViewChannelPrefix/$id/events');
    _eventSubscription = _eventChannel!.receiveBroadcastStream().listen(
      (dynamic event) {
        final LinuxWebViewController? target = weakThis.target;
        if (target == null) {
          return;
        }
        try {
          target._handleEvent(event);
        } catch (error, stackTrace) {
          target._reportEventError('event callback', error, stackTrace);
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        weakThis.target?._reportEventError('event channel', error, stackTrace);
      },
      onDone: () {
        final LinuxWebViewController? target = weakThis.target;
        if (target != null && !target._disposed) {
          target._reportEventError(
            'event channel',
            StateError('The native Linux WebView event channel closed.'),
            StackTrace.current,
          );
        }
      },
    );
    final _LinuxWebViewDisposal disposal = _LinuxWebViewDisposal(
      channel: _channel!,
      eventSubscription: _eventSubscription!,
    );
    _nativeDisposal = disposal;
    _finalizer.attach(this, disposal, detach: this);
    try {
      await _applyCreationParams();
    } catch (_) {
      _finalizer.detach(this);
      await disposal.dispose();
      rethrow;
    }
  }

  LinuxWebViewControllerCreationParams get _linuxParams =>
      params as LinuxWebViewControllerCreationParams;

  Future<void> _applyCreationParams() async {
    final Map<String, Object?> settings = <String, Object?>{
      if (_linuxParams.developerExtrasEnabled case final bool value)
        'developerExtrasEnabled': value,
      if (_linuxParams.downloadsEnabled case final bool value)
        'downloadsEnabled': value,
      if (_linuxParams.javascriptCanOpenWindowsAutomatically
          case final bool value)
        'javascriptCanOpenWindowsAutomatically': value,
      if (_linuxParams.mediaPlaybackRequiresUserGesture case final bool value)
        'mediaPlaybackRequiresUserGesture': value,
      if (_linuxParams.mediaPlaybackAllowsInline case final bool value)
        'mediaPlaybackAllowsInline': value,
      if (_linuxParams.pageCacheEnabled case final bool value)
        'pageCacheEnabled': value,
      if (_linuxParams.allowFileAccessFromFileUrls case final bool value)
        'allowFileAccessFromFileUrls': value,
      if (_linuxParams.allowUniversalAccessFromFileUrls case final bool value)
        'allowUniversalAccessFromFileUrls': value,
      if (_linuxParams.zoomTextOnly case final bool value)
        'zoomTextOnly': value,
      if (_linuxParams.defaultFontSize case final int value)
        'defaultFontSize': value,
      if (_linuxParams.defaultMonospaceFontSize case final int value)
        'defaultMonospaceFontSize': value,
      if (_linuxParams.minimumFontSize case final int value)
        'minimumFontSize': value,
      if (_linuxParams.zoomFactor case final double value) 'zoomFactor': value,
    };

    if (settings.isEmpty) {
      return;
    }

    await _channel!.invokeMethod<void>('applySettings', settings);
  }

  Future<void> _ensureReady() async {
    while (!_disposed) {
      final attempt = _readyFuture!;
      final retry = _initializationRetry.future;
      try {
        await attempt;
        break;
      } on Object {
        // Keep startup configuration and the requested page queued for retry.
        if (!_disposed) await retry;
      }
    }
    if (_disposed) {
      throw StateError(
        'This LinuxWebViewController has already been disposed.',
      );
    }
  }

  Future<T?> _invoke<T>(String method, [Object? arguments]) async {
    await _ensureReady();
    return _channel!.invokeMethod<T>(method, arguments);
  }

  void _dispatchEventHandler(
    String operation,
    Future<void> Function() handler,
  ) {
    unawaited(
      handler().catchError((Object error, StackTrace stackTrace) {
        _reportEventError(operation, error, stackTrace);
      }),
    );
  }

  void _reportEventError(
    String operation,
    Object error,
    StackTrace stackTrace,
  ) {
    final String diagnostic = error.toString().replaceAll(
      RegExp(r'[\r\n]+'),
      ' ',
    );
    debugPrint('webview_all_linux: $operation failed: $diagnostic');
  }

  @override
  Future<void> loadFile(String absoluteFilePath) async {
    if (!path.isAbsolute(absoluteFilePath)) {
      throw ArgumentError.value(
        absoluteFilePath,
        'absoluteFilePath',
        'Path must be absolute.',
      );
    }
    final File file = File(absoluteFilePath);
    if (!file.existsSync()) {
      throw ArgumentError.value(
        absoluteFilePath,
        'absoluteFilePath',
        'File does not exist.',
      );
    }
    final String canonicalPath = file.resolveSymbolicLinksSync();

    await _invoke<void>('loadFile', <String, Object?>{'path': canonicalPath});
  }

  @override
  Future<void> loadFileWithParams(LoadFileParams params) {
    return loadFile(params.absoluteFilePath);
  }

  @override
  Future<void> loadFlutterAsset(String key) async {
    final String assetPath = _resolveFlutterAssetPath(key);
    final File file = File(assetPath);
    if (!file.existsSync()) {
      throw ArgumentError.value(key, 'key', 'Asset for key "$key" not found.');
    }

    final String assetRoot = Directory(
      _flutterAssetsRootPath,
    ).resolveSymbolicLinksSync();
    final String canonicalAssetPath = file.resolveSymbolicLinksSync();
    if (!path.isWithin(assetRoot, canonicalAssetPath)) {
      throw ArgumentError.value(
        key,
        'key',
        'Asset resolves outside the Flutter asset directory.',
      );
    }

    await loadFile(canonicalAssetPath);
  }

  @override
  Future<void> loadHtmlString(String html, {String? baseUrl}) {
    return _invoke<void>('loadHtmlString', <String, Object?>{
      'html': html,
      'baseUrl': baseUrl,
    });
  }

  @override
  Future<void> loadRequest(LoadRequestParams params) async {
    if (!params.uri.hasScheme) {
      throw ArgumentError(
        'LoadRequestParams#uri is required to have a scheme.',
      );
    }

    await _invoke<void>('loadRequest', <String, Object?>{
      'url': params.uri.toString(),
      'method': params.method.serialize(),
      'headers': params.headers,
      'body': params.body,
    });
  }

  @override
  Future<String?> currentUrl() async {
    await _ensureReady();
    return _currentUrl ?? await _channel!.invokeMethod<String>('currentUrl');
  }

  @override
  Future<bool> canGoBack() async {
    await _ensureReady();
    return (await _channel!.invokeMethod<bool>('canGoBack')) ?? _canGoBack;
  }

  @override
  Future<bool> canGoForward() async {
    await _ensureReady();
    return (await _channel!.invokeMethod<bool>('canGoForward')) ??
        _canGoForward;
  }

  @override
  Future<void> goBack() => _invoke<void>('goBack');

  @override
  Future<void> goForward() => _invoke<void>('goForward');

  @override
  Future<void> reload() => _invoke<void>('reload');

  Future<void> reloadBypassCache() => _invoke<void>('reloadBypassCache');

  @override
  Future<void> clearCache() => _invoke<void>('clearCache');

  @override
  Future<void> clearLocalStorage() => _invoke<void>('clearLocalStorage');

  @override
  Future<void> setPlatformNavigationDelegate(
    PlatformNavigationDelegate handler,
  ) async {
    _navigationDelegate = handler as LinuxNavigationDelegate;
  }

  @override
  Future<void> runJavaScript(String javaScript) {
    return _invoke<void>('runJavaScript', <String, Object?>{
      'script': javaScript,
    });
  }

  @override
  Future<Object> runJavaScriptReturningResult(String javaScript) async {
    final Object? result = await _invoke<Object>(
      'runJavaScriptReturningResult',
      <String, Object?>{'script': javaScript},
    );

    if (result == null) {
      throw ArgumentError(
        'The JavaScript returned `null` or `undefined`, which is unsupported.',
      );
    }

    if (result case final Map<Object?, Object?> map
        when map['__json__'] is String) {
      // More Better Gakujo patch: keep structured values as JSON for callers.
      return map['__json__']! as String;
    }

    return result;
  }

  @override
  Future<void> addJavaScriptChannel(
    JavaScriptChannelParams javaScriptChannelParams,
  ) async {
    final String name = javaScriptChannelParams.name;
    if (!_javaScriptIdentifierPattern.hasMatch(name)) {
      throw ArgumentError.value(
        name,
        'javaScriptChannelParams.name',
        'JavaScript channel names must be valid JavaScript identifiers.',
      );
    }

    if (_javaScriptChannels.containsKey(name)) {
      throw ArgumentError(
        'A JavaScriptChannel with name `$name` already exists.',
      );
    }

    _javaScriptChannels[name] = javaScriptChannelParams;
    await _invoke<void>('addJavaScriptChannel', <String, Object?>{
      'name': name,
    });
  }

  // More Better Gakujo patch: run a script in every frame at document start.
  Future<void> addUserScript(String identifier, String source) =>
      _invoke<void>('addUserScript', <String, Object?>{
        'identifier': identifier,
        'source': source,
        'mainFrameOnly': false,
      });

  @override
  Future<void> removeJavaScriptChannel(String javaScriptChannelName) async {
    _javaScriptChannels.remove(javaScriptChannelName);
    await _invoke<void>('removeJavaScriptChannel', <String, Object?>{
      'name': javaScriptChannelName,
    });
  }

  @override
  Future<String?> getTitle() async {
    await _ensureReady();
    return _title ?? await _channel!.invokeMethod<String>('getTitle');
  }

  @override
  Future<void> scrollTo(int x, int y) {
    return _invoke<void>('scrollTo', <String, Object?>{'x': x, 'y': y});
  }

  @override
  Future<void> scrollBy(int x, int y) {
    return _invoke<void>('scrollBy', <String, Object?>{'x': x, 'y': y});
  }

  @override
  Future<void> setVerticalScrollBarEnabled(bool enabled) {
    return _invoke<void>('setVerticalScrollBarEnabled', <String, Object?>{
      'enabled': enabled,
    });
  }

  @override
  Future<void> setHorizontalScrollBarEnabled(bool enabled) {
    return _invoke<void>('setHorizontalScrollBarEnabled', <String, Object?>{
      'enabled': enabled,
    });
  }

  @override
  bool supportsSetScrollBarsEnabled() => true;

  @override
  Future<Offset> getScrollPosition() async {
    final Map<Object?, Object?>? offset = await _invoke<Map<Object?, Object?>>(
      'getScrollPosition',
    );
    return Offset(
      (offset?['x'] as num?)?.toDouble() ?? 0,
      (offset?['y'] as num?)?.toDouble() ?? 0,
    );
  }

  @override
  Future<void> enableZoom(bool enabled) {
    return _invoke<void>('enableZoom', <String, Object?>{'enabled': enabled});
  }

  @override
  Future<void> setBackgroundColor(Color color) {
    return _invoke<void>('setBackgroundColor', <String, Object?>{
      'r': color.r,
      'g': color.g,
      'b': color.b,
      'a': color.a,
    });
  }

  @override
  Future<void> setJavaScriptMode(JavaScriptMode javaScriptMode) {
    return _invoke<void>('setJavaScriptMode', <String, Object?>{
      'enabled': javaScriptMode == JavaScriptMode.unrestricted,
    });
  }

  @override
  Future<void> setUserAgent(String? userAgent) async {
    _userAgent = userAgent;
    await _invoke<void>('setUserAgent', <String, Object?>{
      'userAgent': userAgent,
    });
  }

  @override
  Future<String?> getUserAgent() async {
    await _ensureReady();
    return _userAgent ?? await _channel!.invokeMethod<String>('getUserAgent');
  }

  @override
  Future<void> setOnPlatformPermissionRequest(
    void Function(PlatformWebViewPermissionRequest request) onPermissionRequest,
  ) async {
    _onPermissionRequest = onPermissionRequest;
  }

  @override
  Future<void> setOnConsoleMessage(
    void Function(JavaScriptConsoleMessage consoleMessage) onConsoleMessage,
  ) async {
    _onConsoleMessage = onConsoleMessage;
    await _invoke<void>('setOnConsoleMessage', <String, Object?>{
      'enabled': true,
    });
  }

  @override
  Future<void> setOnScrollPositionChange(
    void Function(ScrollPositionChange scrollPositionChange)?
    onScrollPositionChange,
  ) async {
    _onScrollPositionChange = onScrollPositionChange;
    await _invoke<void>('setOnScrollPositionChange', <String, Object?>{
      'enabled': onScrollPositionChange != null,
    });
  }

  @override
  Future<void> setOnJavaScriptAlertDialog(
    Future<void> Function(JavaScriptAlertDialogRequest request)
    onJavaScriptAlertDialog,
  ) async {
    _onJavaScriptAlertDialog = onJavaScriptAlertDialog;
    await _updateJavaScriptDialogCallbacksEnabled();
  }

  @override
  Future<void> setOnJavaScriptConfirmDialog(
    Future<bool> Function(JavaScriptConfirmDialogRequest request)
    onJavaScriptConfirmDialog,
  ) async {
    _onJavaScriptConfirmDialog = onJavaScriptConfirmDialog;
    await _updateJavaScriptDialogCallbacksEnabled();
  }

  @override
  Future<void> setOnJavaScriptTextInputDialog(
    Future<String> Function(JavaScriptTextInputDialogRequest request)
    onJavaScriptTextInputDialog,
  ) async {
    _onJavaScriptTextInputDialog = onJavaScriptTextInputDialog;
    await _updateJavaScriptDialogCallbacksEnabled();
  }

  Future<void> _updateJavaScriptDialogCallbacksEnabled() {
    return _invoke<void>(
      'setJavaScriptDialogCallbacksEnabled',
      <String, Object?>{
        'alert': _onJavaScriptAlertDialog != null,
        'confirm': _onJavaScriptConfirmDialog != null,
        'prompt': _onJavaScriptTextInputDialog != null,
      },
    );
  }

  @override
  Future<void> setOverScrollMode(WebViewOverScrollMode mode) async {
    await _invoke<void>('setOverScrollMode', <String, Object?>{
      'mode': switch (mode) {
        WebViewOverScrollMode.always => 'always',
        WebViewOverScrollMode.ifContentScrolls => 'ifContentScrolls',
        WebViewOverScrollMode.never => 'never',
      },
    });
  }

  Future<void> setFrame(Rect rect, {Rect? clipRect, required bool visible}) {
    final Rect effectiveClip = clipRect ?? rect;
    final int sequence = ++_frameSequence;
    return _invoke<void>('setFrame', <String, Object?>{
      'x': rect.left,
      'y': rect.top,
      'width': rect.width,
      'height': rect.height,
      'clipX': effectiveClip.left,
      'clipY': effectiveClip.top,
      'clipWidth': effectiveClip.width,
      'clipHeight': effectiveClip.height,
      'visible': visible,
      'sequence': sequence,
    });
  }

  /// Enables WebKitGTK developer extras for this WebView.
  Future<void> setDeveloperExtrasEnabled(bool enabled) {
    return _invoke<void>('setDeveloperExtrasEnabled', <String, Object?>{
      'enabled': enabled,
    });
  }

  /// Opens the WebKitGTK web inspector for this WebView.
  Future<void> openDevTools() => _invoke<void>('openDevTools');

  /// Sets whether this WebView can start downloads. Enabled by default.
  ///
  /// When disabled, new downloads are cancelled before saving a file. Downloads
  /// already in progress are not cancelled. Other WebViews are not affected.
  Future<void> setDownloadsEnabled(bool enabled) {
    return _invoke<void>('setDownloadsEnabled', <String, Object?>{
      'enabled': enabled,
    });
  }

  Future<void> clearUploadFolder() => _invoke<void>('clearUploadFolder');

  Future<void> bindPreview(Uri url) =>
      _invoke<void>('bindPreview', <String, Object?>{'url': url.toString()});

  /// Sets whether JavaScript may open windows automatically.
  Future<void> setJavaScriptCanOpenWindowsAutomatically(bool enabled) {
    return _invoke<void>(
      'setJavaScriptCanOpenWindowsAutomatically',
      <String, Object?>{'enabled': enabled},
    );
  }

  /// Sets whether media playback requires a user gesture.
  Future<void> setMediaPlaybackRequiresUserGesture(bool require) {
    return _invoke<void>(
      'setMediaPlaybackRequiresUserGesture',
      <String, Object?>{'require': require},
    );
  }

  /// Sets whether inline media playback is allowed.
  Future<void> setMediaPlaybackAllowsInline(bool allow) {
    return _invoke<void>('setMediaPlaybackAllowsInline', <String, Object?>{
      'allow': allow,
    });
  }

  /// Enables or disables WebKitGTK's page cache.
  Future<void> setPageCacheEnabled(bool enabled) {
    return _invoke<void>('setPageCacheEnabled', <String, Object?>{
      'enabled': enabled,
    });
  }

  /// Sets whether file URLs can read other file URLs.
  Future<void> setAllowFileAccessFromFileUrls(bool allow) {
    return _invoke<void>('setAllowFileAccessFromFileUrls', <String, Object?>{
      'allow': allow,
    });
  }

  /// Sets whether file URLs can access all origins.
  Future<void> setAllowUniversalAccessFromFileUrls(bool allow) {
    return _invoke<void>(
      'setAllowUniversalAccessFromFileUrls',
      <String, Object?>{'allow': allow},
    );
  }

  /// Sets whether zooming affects only text.
  Future<void> setZoomTextOnly(bool enabled) {
    return _invoke<void>('setZoomTextOnly', <String, Object?>{
      'enabled': enabled,
    });
  }

  /// Sets the default proportional font size in CSS pixels.
  Future<void> setDefaultFontSize(int fontSize) {
    return _invoke<void>('setDefaultFontSize', <String, Object?>{
      'fontSize': fontSize,
    });
  }

  /// Sets the default monospace font size in CSS pixels.
  Future<void> setDefaultMonospaceFontSize(int fontSize) {
    return _invoke<void>('setDefaultMonospaceFontSize', <String, Object?>{
      'fontSize': fontSize,
    });
  }

  /// Sets the minimum font size in CSS pixels.
  Future<void> setMinimumFontSize(int fontSize) {
    return _invoke<void>('setMinimumFontSize', <String, Object?>{
      'fontSize': fontSize,
    });
  }

  /// Returns visible pixels as PNG, or null when unavailable or timed out.
  Future<Uint8List?> takeSnapshot() => _invoke<Uint8List>('takeSnapshot');

  /// Suppresses page permission prompts while Flutter covers the page.
  Future<void> setPermissionPromptsObscured(bool obscured) {
    return _invoke<void>('setPermissionPromptsObscured', {'obscured': obscured});
  }

  // More Better Gakujo: queue the focus check and release immediately when a
  // route opens, before its first build. A view not yet created has no focus.
  Future<T?> _invokeFocus<T>(String method) async {
    if (_disposed || _channel == null) return null;
    return _channel!.invokeMethod<T>(method);
  }

  /// Whether the native page currently owns the keyboard focus.
  Future<bool> hasFocus() async => await _invokeFocus<bool>('hasFocus') ?? false;

  /// Route the page menu through the same handlers as history keys and F5.
  Future<void> setHistoryMenuState({required bool back, required bool forward}) =>
      _invoke<void>('setHistoryMenuState', {'back': back, 'forward': forward});

  /// Returns keyboard input to Flutter if this page currently owns it.
  Future<void> releaseFocus() => _invokeFocus<void>('releaseFocus');

  /// Gives the keyboard to the visible page in the active window.
  Future<void> requestFocus() => _invoke<void>('requestFocus');

  /// More Better Gakujo patch: allow user-initiated same-origin blob downloads
  /// from this HTTPS directory only. Blob navigation remains blocked.
  Future<void> setBlobDownloadScope(String scope) =>
      _invoke<void>('setBlobDownloadScope', {'scope': scope});

  /// Sets the page zoom factor.
  Future<void> setZoomFactor(double zoomFactor) {
    return _invoke<void>('setZoomFactor', <String, Object?>{
      'zoomFactor': zoomFactor,
    });
  }

  Future<void> dispose() {
    return _disposeFuture ??= _dispose();
  }

  Future<void> _dispose() async {
    _disposed = true;
    if (!_initializationRetry.isCompleted) _initializationRetry.complete();
    // More Better Gakujo patch: no fork-only download or async state.
    _finalizer.detach(this);
    Object? initializationError;
    StackTrace? initializationStackTrace;
    try {
      await _readyFuture;
    } catch (error, stackTrace) {
      initializationError = error;
      initializationStackTrace = stackTrace;
    }
    await _nativeDisposal?.dispose();
    _eventSubscription = null;
    _javaScriptChannels.clear();
    _navigationDelegate = null;
    _onConsoleMessage = null;
    _onScrollPositionChange = null;
    _onPermissionRequest = null;
    _onJavaScriptAlertDialog = null;
    _onJavaScriptConfirmDialog = null;
    _onJavaScriptTextInputDialog = null;
    _onHistoryNavigationRequest = null;
    onReloadRequest = null;
    onConfirmFormResubmission = null;
    onReloadAccepted = null;
    onPrintFailed = null;
    _onWheelZoom = null;
    _onKeyZoom = null;
    _onDownloadProgress = null;
    _onDownloadSaved = null;
    _onDownloadFailed = null;
    _onWheelScroll = null;
    _onPinchZoom = null;
    _onFindRequest = null;
    _onFindAgain = null;
    _onFindResult = null;
    this.initializationError.dispose();
    if (initializationError != null) {
      Error.throwWithStackTrace(
        initializationError,
        initializationStackTrace ?? StackTrace.current,
      );
    }
  }

  String get _flutterAssetsRootPath {
    return path.joinAll(<String>[
      path.dirname(Platform.resolvedExecutable),
      'data',
      'flutter_assets',
    ]);
  }

  String _resolveFlutterAssetPath(String key) {
    final List<String> segments = key.split('/');
    if (key.isEmpty ||
        key.startsWith('/') ||
        key.contains(r'\') ||
        segments.any(
          (String segment) =>
              segment.isEmpty || segment == '.' || segment == '..',
        )) {
      throw ArgumentError.value(
        key,
        'key',
        'Asset key must be a normalized relative path.',
      );
    }
    return path.joinAll(<String>[_flutterAssetsRootPath, ...segments]);
  }
}

class _LinuxWebViewDisposal {
  _LinuxWebViewDisposal({
    required this.channel,
    required this.eventSubscription,
  });

  final MethodChannel channel;
  final StreamSubscription<dynamic> eventSubscription;
  Future<void>? _disposeFuture;

  Future<void> dispose() {
    return _disposeFuture ??= _dispose();
  }

  Future<void> _dispose() async {
    Object? disposalError;
    StackTrace? disposalStackTrace;
    try {
      await eventSubscription.cancel();
    } catch (error, stackTrace) {
      disposalError = error;
      disposalStackTrace = stackTrace;
    }
    try {
      await channel.invokeMethod<void>('dispose');
    } catch (error, stackTrace) {
      disposalError ??= error;
      disposalStackTrace ??= stackTrace;
    }
    if (disposalError != null) {
      Error.throwWithStackTrace(
        disposalError,
        disposalStackTrace ?? StackTrace.current,
      );
    }
  }
}
