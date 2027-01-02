import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:math';
import 'dart:ui' show SemanticsRole;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gakujo_theme/gakujo_theme.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_linux/webview_flutter_linux.dart';
import 'package:webview_flutter_windows/webview_flutter_windows.dart'
    as windows;
// The public API has no user scripts, so use the bindings it is built on.
// ignore: implementation_imports
import 'package:webview_flutter_wkwebview/src/common/platform_webview.dart'
    as wk_view;
// ignore: implementation_imports
import 'package:webview_flutter_wkwebview/src/common/web_kit.g.dart'
    as wk_native;
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart' as wk;

import 'generated/channel_bridge.g.dart';
import 'generated/channel_guard.g.dart';
import 'generated/document_title.g.dart';

import 'allowed_web_origins.dart';
import 'gakujo_photo_pdf_scan.dart';
import 'macos_input_focus_service.dart';

enum GakujoNavigationDecision {
  navigate,
  prevent,
}

class GakujoNavigationRequest {
  const GakujoNavigationRequest({
    required this.url,
    this.isMainFrame = true,
    this.isFormResubmission = false,
  });

  factory GakujoNavigationRequest.fromWebViewFlutter(
      NavigationRequest request) {
    return GakujoNavigationRequest(
      url: request.url,
      isMainFrame: request.isMainFrame,
      isFormResubmission:
          request is LinuxNavigationRequest && request.isFormResubmission,
    );
  }

  final String url;
  final bool isMainFrame;
  final bool isFormResubmission;
}

class GakujoWebResourceError {
  const GakujoWebResourceError({
    required this.description,
    this.url,
    this.isForMainFrame = true,
    this.isConnectivityError = false,
    this.isRendererRecoveryStopped = false,
  });

  factory GakujoWebResourceError.fromWebViewFlutter(WebResourceError error) {
    final isConnectivityError = switch (error.errorType) {
      WebResourceErrorType.hostLookup ||
      WebResourceErrorType.connect ||
      WebResourceErrorType.timeout ||
      WebResourceErrorType.io =>
        true,
      WebResourceErrorType.unknown || null => const {
            -1009, // notConnectedToInternet
            -1004, // cannotConnectToHost
            -1003, // cannotFindHost
            -1001, // timedOut
            -1005, // networkConnectionLost
            -1020, // dataNotAllowed
            -1018, // internationalRoamingOff
          }.contains(error.errorCode) ||
          RegExp(
            r'ERR_(INTERNET_DISCONNECTED|NAME_NOT_RESOLVED|NETWORK_CHANGED|CONNECTION_[A-Z_]+|ADDRESS_UNREACHABLE)',
            caseSensitive: false,
          ).hasMatch(error.description),
      _ => false,
    };
    return GakujoWebResourceError(
      description: error.description,
      url: error.url,
      isForMainFrame: error.isForMainFrame ?? true,
      isConnectivityError: isConnectivityError,
    );
  }

  factory GakujoWebResourceError.fromWindows(windows.WebErrorStatus error) {
    return GakujoWebResourceError(
      description: error.name,
      isConnectivityError: switch (error) {
        windows.WebErrorStatus.disconnected ||
        windows.WebErrorStatus.hostNameNotResolved ||
        windows.WebErrorStatus.cannotConnect ||
        windows.WebErrorStatus.connectionAborted ||
        windows.WebErrorStatus.connectionReset ||
        windows.WebErrorStatus.timeout ||
        windows.WebErrorStatus.serverUnreachable =>
          true,
        _ => false,
      },
    );
  }

  final String description;
  final String? url;
  final bool isForMainFrame;
  final bool isConnectivityError;
  final bool isRendererRecoveryStopped;
}

class GakujoWebViewDownload {
  const GakujoWebViewDownload({
    required this.url,
    this.resultFilePath = '',
    this.mimeType = '',
    this.contentDisposition = '',
  });

  final String url;
  final String resultFilePath;
  final String mimeType;
  final String contentDisposition;
}

Future<bool> confirmFormResubmission(BuildContext context) async {
  if (!context.mounted || ModalRoute.isCurrentOf(context) != true) return false;
  final confirmed = await showGakujoDialog<bool>(
    context: context,
    requestFocus: true,
    builder: (dialogContext) => GakujoAlertDialog(
      title: const Text('フォームを再送信しますか？'),
      content: const Text('再読み込みすると、前回と同じ内容がもう一度送信されます。提出や登録が重複するおそれがあります。'),
      actions: [
        TextButton(
          autofocus: true,
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('キャンセル'),
        ),
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('再送信'),
        ),
      ],
    ),
  );
  return confirmed == true && context.mounted;
}

class GakujoNavigationDelegate {
  const GakujoNavigationDelegate({
    this.onNavigationRequest,
    this.onConfirmFormResubmission,
    this.onReloadAccepted,
    this.onNavigationStarting,
    this.onPageStarted,
    this.onDocumentStarted,
    this.onPageFinished,
    this.onWebResourceError,
    this.onDownloadStarting,
  });

  final FutureOr<GakujoNavigationDecision> Function(GakujoNavigationRequest)?
      onNavigationRequest;
  final Future<bool> Function()? onConfirmFormResubmission;
  final VoidCallback? onReloadAccepted;

  /// Windows reports allowed, non-redirect main-frame requests before the
  /// committed URL changes. This observes intent without changing page state.
  final void Function(String url)? onNavigationStarting;
  final void Function(String url)? onPageStarted;

  /// A new main-frame document has begun loading, including a same-URL reload.
  final VoidCallback? onDocumentStarted;
  final FutureOr<void> Function(String url)? onPageFinished;
  final void Function(GakujoWebResourceError error)? onWebResourceError;
  final FutureOr<void> Function(GakujoWebViewDownload download)?
      onDownloadStarting;
}

abstract class GakujoWebViewController {
  Future<void> setJavaScriptModeUnrestricted();

  Future<void> addJavaScriptChannel(
    String name, {
    required FutureOr<void> Function(String message) onMessageReceived,
  });

  /// Runs [script] in every frame of later pages, before the page itself.
  Future<void> addDocumentStartScript(String script) async {}

  Future<void> setNavigationDelegate(GakujoNavigationDelegate delegate);

  Future<void> reload();

  Future<void> loadUrl(String url);

  Future<String?> getTitle();

  Future<void> runJavaScript(String script);

  Future<Object?> runJavaScriptReturningResult(String script);

  Future<bool> canGoBack();

  Future<bool> canGoForward();

  Future<void> goBack();

  Future<void> goForward();

  Future<String?> currentUrl();

  Future<String?> cookieHeaderForUrl(String url);

  Future<void> dispose();
}

abstract class GakujoWebViewService {
  const GakujoWebViewService();

  GakujoWebViewController createController();

  Widget buildWidget(
    GakujoWebViewController controller, {
    ValueChanged<String>? onError,
  });

  Future<void> configureController(
    GakujoWebViewController controller, {
    required bool debugAllowed,
    bool downloadInterceptionEnabled = true,
  });
}

class WebViewFlutterGakujoWebViewService extends GakujoWebViewService {
  const WebViewFlutterGakujoWebViewService();

  @override
  GakujoWebViewController createController() {
    return WebViewFlutterGakujoWebViewController(WebViewController());
  }

  @override
  Widget buildWidget(
    GakujoWebViewController controller, {
    ValueChanged<String>? onError,
  }) {
    final inner = (controller as WebViewFlutterGakujoWebViewController)._inner;
    final webView = WebViewWidget(controller: inner);
    if (defaultTargetPlatform == TargetPlatform.android) {
      return _AndroidUploadHost(
        controller: inner,
        onError: onError,
        child: webView,
      );
    }
    if (!needsFlutterJavaScriptDialogs(defaultTargetPlatform)) {
      return webView;
    }
    return _JavaScriptDialogHost(controller: inner, child: webView);
  }

  @override
  Future<void> configureController(
    GakujoWebViewController controller, {
    required bool debugAllowed,
    bool downloadInterceptionEnabled = true,
  }) async {
    final inner = (controller as WebViewFlutterGakujoWebViewController)._inner;
    await _configureAndroidController(
      inner,
      debugAllowed: debugAllowed,
    );
    await _configureAppleHistoryNavigationGestures(inner);
    await _disableAppleLinkPreview(inner);
    // Match Windows, whose WebView2 DevTools are on only when debugging.
    final platform = inner.platform;
    if (platform is LinuxWebViewController) {
      await platform.setDeveloperExtrasEnabled(debugAllowed);
    }

    if (kDebugMode) {
      developer.log(
        'Using ${inner.platform.runtimeType} via webview_flutter',
        name: 'MoreBetterGakujo',
      );
    }
  }

  Future<void> _configureAppleHistoryNavigationGestures(
    WebViewController controller,
  ) async {
    if (!supportsNativeGakujoHistoryGestures(defaultTargetPlatform)) {
      return;
    }
    try {
      await (controller.platform as dynamic)
          .setAllowsBackForwardNavigationGestures(true);
    } on Object catch (error, stackTrace) {
      developer.log(
        'Failed to enable native WebView history gestures',
        name: 'MoreBetterGakujo',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  /// Long-press (iOS) or force-click (macOS) previews fetch the link in the
  /// background. That would send requests to sites the app blocks and could
  /// advance Gakujo's server-side page flow behind the visible page.
  Future<void> _disableAppleLinkPreview(WebViewController controller) async {
    if (defaultTargetPlatform != TargetPlatform.iOS &&
        defaultTargetPlatform != TargetPlatform.macOS) {
      return;
    }
    try {
      await (controller.platform as dynamic).setAllowsLinkPreview(false);
    } on Object catch (error, stackTrace) {
      developer.log(
        'Failed to disable WebView link previews',
        name: 'MoreBetterGakujo',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  Future<void> _configureAndroidController(
    WebViewController controller, {
    required bool debugAllowed,
  }) async {
    if (defaultTargetPlatform != TargetPlatform.android) {
      return;
    }

    final platformController = controller.platform;
    try {
      await (platformController as dynamic).setAllowFileAccess(debugAllowed);
      await (platformController as dynamic).setAllowContentAccess(false);
      await (platformController as dynamic).enableZoom(true);
      await (platformController as dynamic).setUseWideViewPort(true);
      await (platformController as dynamic).setLoadWithOverviewMode(true);
      await (platformController as dynamic).setBuiltInZoomControls(true);
      await (platformController as dynamic).setDisplayZoomControls(false);
    } on Object catch (error, stackTrace) {
      developer.log(
        'Failed to configure Android WebView platform controller',
        name: 'MoreBetterGakujo',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }
}

/// Receives webview_flutter_android's `FileSelectorParams`. The parameter is
/// dynamic, like the other Android-only calls above, so this file does not
/// depend on the Android implementation package directly.
@visibleForTesting
Future<List<String>> pickAndroidUploadFiles(
  dynamic params, {
  required Future<AndroidUploadSource?> Function(
    bool acceptsPhotos,
    bool acceptsPdf,
  ) chooseSource,
  String? Function()? takeRecoveredPhoto,
  Future<XFile?> Function()? scanPdf,
  ValueChanged<String>? onError,
  ImagePicker? imagePicker,
}) async {
  try {
    final acceptTypes = [
      for (final value in params.acceptTypes as List<Object?>)
        if (value != null) value.toString(),
    ];
    // iOS offers the camera for file inputs; Android WebView does not, so
    // photographed handwritten reports need an explicit camera option.
    final acceptsPhotos = androidUploadAcceptsPhotos(acceptTypes);
    final acceptsPdf = scanPdf != null && androidUploadAcceptsPdf(acceptTypes);
    if (acceptsPhotos || acceptsPdf) {
      final source = acceptsPhotos && params.isCaptureEnabled == true
          ? AndroidUploadSource.camera
          : await chooseSource(acceptsPhotos, acceptsPdf);
      if (source == null) {
        return const [];
      }
      if (source == AndroidUploadSource.scanPdf) {
        if (scanPdf == null || !acceptsPdf) return const [];
        final pdf = await scanPdf();
        return [if (pdf != null) await androidUploadFileUri(pdf)];
      }
      if (source == AndroidUploadSource.recoveredPhoto && acceptsPhotos) {
        final path = takeRecoveredPhoto?.call();
        if (path == null || path.isEmpty) {
          throw StateError('撮影した写真が見つかりません');
        }
        return [await androidUploadFileUri(XFile(path))];
      }
      if (source == AndroidUploadSource.camera && acceptsPhotos) {
        final photo = await (imagePicker ?? ImagePicker())
            .pickImage(source: ImageSource.camera);
        return [
          if (photo != null && photo.path.isNotEmpty)
            await androidUploadFileUri(photo),
        ];
      }
    }
    final typeGroups = androidUploadTypeGroups(acceptTypes);
    final allowsMultiple = (params.mode as Enum).name == 'openMultiple';
    final files = allowsMultiple
        ? await openFiles(acceptedTypeGroups: typeGroups)
        : [
            ?await openFile(acceptedTypeGroups: typeGroups),
          ];
    return [
      for (final file in files)
        if (file.path.isNotEmpty) await androidUploadFileUri(file),
    ];
  } on Object catch (error, stackTrace) {
    developer.log(
      'Android WebView file selection failed',
      name: 'MoreBetterGakujo',
      error: error,
      stackTrace: stackTrace,
    );
    onError?.call(_androidUploadErrorMessage(error));
    // An empty result cancels the chooser so the page can be used again.
    return const [];
  }
}

String _androidUploadErrorMessage(Object error) {
  if (error is PlatformException) {
    final message = error.message?.trim();
    return message == null || message.isEmpty ? error.code : message;
  }
  return '$error';
}

/// Preserve the provider's display name when its cached path has a different
/// extension. Use a fresh directory so two selections cannot overwrite a file
/// that the WebView is still uploading.
@visibleForTesting
Future<String> androidUploadFileUri(
  XFile file, {
  Future<Directory> Function()? temporaryDirectory,
}) async {
  final cached = File(file.path);
  // Check provider/camera files even when no copy is needed.
  final reader = await cached.open();
  await reader.close();
  final name = file.name.replaceAll(RegExp(r'[\x00-\x1f\x7f<>:"/\\|?*]'), '_');
  if (name.isEmpty || name == '.' || name == '..') {
    throw const FormatException('ファイル名を確認できませんでした');
  }
  if (name == cached.uri.pathSegments.last) {
    return cached.uri.toString();
  }
  final root = await (temporaryDirectory ?? getTemporaryDirectory)();
  final directory = await root.createTemp('mbg-upload-');
  final destination = File(p.join(directory.path, name));
  await file.saveTo(destination.path);
  return destination.uri.toString();
}

@visibleForTesting
Future<String?> recoverAndroidUploadPhoto({
  ImagePicker? imagePicker,
  ValueChanged<String>? onError,
}) async {
  try {
    final response = await (imagePicker ?? ImagePicker()).retrieveLostData();
    if (response.exception case final error?) {
      throw error;
    }
    final path = response.file?.path ??
        response.files
            ?.map((file) => file.path)
            .where((path) => path.isNotEmpty)
            .firstOrNull;
    if (response.isEmpty || path == null || path.isEmpty) {
      return null;
    }
    await androidUploadFileUri(XFile(path));
    return path;
  } on Object catch (error, stackTrace) {
    developer.log(
      'Failed to recover a photo taken before the app restarted',
      name: 'MoreBetterGakujo',
      error: error,
      stackTrace: stackTrace,
    );
    onError?.call(_androidUploadErrorMessage(error));
    return null;
  }
}

@visibleForTesting
Future<void> pruneExpiredAndroidUploads({
  String? recoveredPhotoPath,
  Future<Directory> Function()? temporaryDirectory,
  DateTime? now,
}) async {
  const uuid = r'[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}';
  final pickerDirectory = RegExp('^$uuid\$');
  final cameraFile = RegExp('^$uuid' r'[0-9]+\.jpg$');
  try {
    final root = await (temporaryDirectory ?? getTemporaryDirectory)();
    final cutoff = (now ?? DateTime.now()).subtract(const Duration(days: 1));
    await for (final entry in root.list(followLinks: false)) {
      try {
        final name = p.basename(entry.path);
        final matches = switch (entry) {
          Directory() =>
            name.startsWith('mbg-upload-') || pickerDirectory.hasMatch(name),
          File() => cameraFile.hasMatch(name),
          _ => false,
        };
        if (!matches) continue;
        if (recoveredPhotoPath != null &&
            (p.equals(entry.path, recoveredPhotoPath) ||
                (entry is Directory &&
                    p.isWithin(entry.path, recoveredPhotoPath)))) {
          continue;
        }
        if ((await entry.stat()).modified.isBefore(cutoff)) {
          await entry.delete(recursive: entry is Directory);
        }
      } on Object {
        // A failed entry must not prevent cleanup of the others.
      }
    }
  } on Object {
    // Cache cleanup is best effort.
  }
}

enum AndroidUploadSource { recoveredPhoto, camera, scanPdf, files }

/// Whether an input with this `accept` list can take a camera photo (JPEG).
@visibleForTesting
bool androidUploadAcceptsPhotos(List<String> acceptTypes) {
  final groups = androidUploadTypeGroups(acceptTypes);
  if (groups.isEmpty) {
    return true;
  }
  final group = groups.single;
  return (group.mimeTypes ?? const <String>[])
          .any((type) => type == 'image/*' || type == 'image/jpeg') ||
      (group.extensions ?? const <String>[])
          .any((extension) => extension == 'jpg' || extension == 'jpeg');
}

@visibleForTesting
bool androidUploadAcceptsPdf(List<String> acceptTypes) {
  final groups = androidUploadTypeGroups(acceptTypes);
  if (groups.isEmpty) return true;
  final group = groups.single;
  return (group.mimeTypes?.any(
            (type) => type == 'application/pdf' || type == 'application/*',
          ) ??
          false) ||
      (group.extensions?.contains('pdf') ?? false);
}

/// Registers the Android file chooser with a BuildContext so it can offer
/// the camera alongside the file picker.
class _AndroidUploadHost extends StatefulWidget {
  const _AndroidUploadHost({
    required this.controller,
    required this.child,
    this.onError,
  });

  final WebViewController controller;
  final Widget child;
  final ValueChanged<String>? onError;

  @override
  State<_AndroidUploadHost> createState() => _AndroidUploadHostState();
}

class _AndroidUploadHostState extends State<_AndroidUploadHost> {
  /// A photo taken just before Android ended the app while the camera was
  /// open. The page that asked for it is gone, so offer it on the next pick.
  /// Static because this widget is rebuilt whenever the settings dialog
  /// temporarily removes the WebView.
  static String? _recoveredPhotoPath;
  static bool _didPruneUploads = false;

  @override
  void initState() {
    super.initState();
    unawaited(_register(widget.controller));
    unawaited(_recoverLostPhoto());
  }

  Future<void> _recoverLostPhoto() async {
    final path = await recoverAndroidUploadPhoto(onError: _onError);
    if (!_didPruneUploads) {
      _didPruneUploads = true;
      unawaited(pruneExpiredAndroidUploads(recoveredPhotoPath: path));
    }
    if (path == null || !mounted) {
      return;
    }
    _recoveredPhotoPath = path;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      GakujoSnackBar(
        content: Text(
          'カメラの使用中にアプリが再起動しました。'
          '撮影した写真は、次にファイルを選ぶときに使えます。',
        ),
      ),
    );
  }

  void _onError(String message) {
    if (mounted) {
      widget.onError?.call(message);
    }
  }

  String? _takeRecoveredPhoto() {
    final path = _recoveredPhotoPath;
    _recoveredPhotoPath = null;
    return path;
  }

  @override
  void didUpdateWidget(_AndroidUploadHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      unawaited(_register(widget.controller));
    }
  }

  Future<void> _register(WebViewController controller) async {
    try {
      // Without this callback Android WebView ignores <input type="file">,
      // so assignment attachments cannot be chosen.
      await (controller.platform as dynamic).setOnShowFileSelector(
        (dynamic params) => _selectFiles(controller, params),
      );
    } on Object catch (error, stackTrace) {
      developer.log(
        'Failed to register the Android file chooser',
        name: 'MoreBetterGakujo',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  Future<List<String>> _selectFiles(
    WebViewController controller,
    dynamic params,
  ) async {
    final pageUrl = await controller.currentUrl().catchError((Object _) => null);
    final canScan = AllowedWebOrigins.canLoad(pageUrl, debugAllowed: kDebugMode);
    return pickAndroidUploadFiles(
      params,
      chooseSource: _chooseSource,
      takeRecoveredPhoto: _takeRecoveredPhoto,
      scanPdf: canScan ? () => _scanPdf(controller, pageUrl) : null,
      onError: _onError,
    );
  }

  Future<XFile?> _scanPdf(WebViewController controller, String? pageUrl) async {
    if (!mounted || !identical(controller, widget.controller)) return null;
    final file = await showGakujoPhotoPdfScanner(
      context,
      takeRecoveredPhoto: _recoveredPhotoPath == null
          ? null
          : () {
              final path = _takeRecoveredPhoto();
              return path == null ? null : XFile(path);
            },
    );
    if (file == null) return null;

    var handingOff = false;
    try {
      handingOff = await controller.currentUrl() == pageUrl &&
          mounted &&
          identical(controller, widget.controller);
      return handingOff ? file : null;
    } finally {
      if (!handingOff) await discardGakujoPhotoPdf(file);
    }
  }

  Future<AndroidUploadSource?> _chooseSource(
    bool acceptsPhotos,
    bool acceptsPdf,
  ) async {
    if (!mounted) {
      return null;
    }
    return showModalBottomSheet<AndroidUploadSource>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (acceptsPhotos && _recoveredPhotoPath != null)
              ListTile(
                leading: const Icon(LucideIcons.archiveRestore, size: 18),
                title: const Text('直前に撮った写真を使う'),
                onTap: () => Navigator.of(sheetContext)
                    .pop(AndroidUploadSource.recoveredPhoto),
              ),
            if (acceptsPdf)
              ListTile(
                leading: const Icon(LucideIcons.scanText, size: 18),
                title: const Text('写真をPDFにする'),
                onTap: () =>
                    Navigator.of(sheetContext).pop(AndroidUploadSource.scanPdf),
              ),
            if (acceptsPhotos)
              ListTile(
                leading: const Icon(LucideIcons.camera, size: 18),
                title: const Text('写真を撮る'),
                onTap: () =>
                    Navigator.of(sheetContext).pop(AndroidUploadSource.camera),
              ),
            ListTile(
              leading: const Icon(LucideIcons.folderOpen, size: 18),
              title: const Text('写真やファイルを選ぶ'),
              onTap: () =>
                  Navigator.of(sheetContext).pop(AndroidUploadSource.files),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Converts an HTML `accept` list such as `.pdf,image/*` into file_selector
/// type groups. Unsupported or empty filters allow any file.
@visibleForTesting
List<XTypeGroup> androidUploadTypeGroups(List<String> acceptTypes) {
  final extensions = <String>{};
  final mimeTypes = <String>{};
  for (final rawGroup in acceptTypes) {
    for (final raw in rawGroup.split(',')) {
      final value = raw.trim().toLowerCase();
      if (value.isEmpty || value == '*/*') {
        // Any explicit wildcard makes the whole filter permissive.
        return const [];
      }
      if (value.startsWith('.') && value.length > 1) {
        extensions.add(value.substring(1));
      } else if (value.contains('/')) {
        mimeTypes.add(value);
      }
    }
  }
  if (extensions.isEmpty && mimeTypes.isEmpty) {
    return const [];
  }
  return [
    XTypeGroup(
      label: 'accepted',
      extensions: extensions.isEmpty ? null : extensions.toList(),
      mimeTypes: mimeTypes.isEmpty ? null : mimeTypes.toList(),
    ),
  ];
}

/// A channel exposed by Android's JavaScript interface is visible in every
/// frame. Authenticate messages with a capability held only by the top-frame
/// wrapper instead of trusting the current top-level URL as the sender.
@visibleForTesting
class GakujoJavaScriptChannelGuard {
  GakujoJavaScriptChannelGuard({String? token}) : _token = token ?? _newToken();

  final Map<String, String> _names = {};
  String _token;

  static String _newToken() {
    final random = Random.secure();
    return base64Url.encode(List<int>.generate(32, (_) => random.nextInt(256)));
  }

  String register(String name) => _names.putIfAbsent(
        name,
        () => 'MbgNative${_newToken().replaceAll(RegExp(r'[^A-Za-z0-9]'), '')}',
      );

  void rotate() => _token = _newToken();

  String? unwrap(String raw) {
    try {
      final value = jsonDecode(raw);
      if (value is List && value.length == 2 && value[0] == _token && value[1] is String) {
        return value[1] as String;
      }
    } on FormatException {
      // Treat malformed or unauthenticated frames as untrusted.
    }
    return null;
  }

  String installScript() =>
      gakujoChannelGuardJs({'mappings': _names, 'capability': _token});
}

class WebViewFlutterGakujoWebViewController implements GakujoWebViewController {
  WebViewFlutterGakujoWebViewController(this._inner);

  /// Called by dedicated hosted screens after checking their document URL.
  Future<void> installTrustedChannels() => _inner.runJavaScript(_channelGuard.installScript());

  final WebViewController _inner;
  final GakujoJavaScriptChannelGuard _channelGuard = GakujoJavaScriptChannelGuard();
  final Stopwatch _contentProcessRecoveryClock = Stopwatch()..start();
  final List<Duration> _contentProcessRecoveries = [];
  bool _disposed = false;
  ValueChanged<String>? onLinuxPageRetained;

  Future<void> clearLinuxUploadFolder() async {
    final platform = _inner.platform;
    if (!_disposed && platform is LinuxWebViewController) {
      await platform.clearUploadFolder();
    }
  }

  Future<void> bindLinuxPreview(Uri url) async {
    final platform = _inner.platform;
    if (platform is LinuxWebViewController) await platform.bindPreview(url);
  }

  set onMouseHistoryNavigation(
    Future<void> Function(MouseHistoryNavigation)? handler,
  ) {
    final platform = _inner.platform;
    if (platform is LinuxWebViewController) {
      platform.setOnHistoryNavigationRequest(
        handler == null
            ? null
            : (back) => handler(
                  back
                      ? MouseHistoryNavigation.back
                      : MouseHistoryNavigation.forward,
                ),
      );
    }
  }

  set onWheelZoom(void Function(double dyNotches, Offset position)? handler) {
    final platform = _inner.platform;
    if (platform is LinuxWebViewController) {
      platform.setOnWheelZoom(handler);
    }
  }

  set onKeyZoom(void Function(LinuxKeyZoomAction action)? handler) {
    final platform = _inner.platform;
    if (platform is LinuxWebViewController) {
      platform.setOnKeyZoom(handler);
    }
  }

  set onDownloadProgress(void Function(LinuxDownloadProgress)? handler) {
    final platform = _inner.platform;
    if (platform is LinuxWebViewController) {
      platform.setOnDownloadProgress(handler);
    }
  }

  Future<void> setLinuxBlobDownloadScope(String scope) async {
    final platform = _inner.platform;
    if (platform is LinuxWebViewController) {
      await platform.setBlobDownloadScope(scope);
    }
  }

  Future<void> cancelLinuxDownload(String id) async {
    final platform = _inner.platform;
    if (platform is LinuxWebViewController) await platform.cancelDownload(id);
  }

  set onDownloadSaved(void Function(String url, String path)? handler) {
    final platform = _inner.platform;
    if (platform is LinuxWebViewController) {
      platform.setOnDownloadSaved(handler);
    }
  }

  set onPrintFailed(VoidCallback? handler) {
    final platform = _inner.platform;
    if (platform is LinuxWebViewController) platform.onPrintFailed = handler;
  }

  set onDownloadFailed(
    void Function(String url, String description)? handler,
  ) {
    final platform = _inner.platform;
    if (platform is LinuxWebViewController) {
      platform.setOnDownloadFailed(handler);
    }
  }

  set onWheelScroll(
    void Function(double dxNotches, double dyNotches)? handler,
  ) {
    final platform = _inner.platform;
    if (platform is LinuxWebViewController) {
      platform.setOnWheelScroll(handler);
    }
  }

  set onPinchZoom(
    void Function(String phase, double scale, Offset position)? handler,
  ) {
    final platform = _inner.platform;
    if (platform is LinuxWebViewController) {
      platform.setOnPinchZoom(handler);
    }
  }

  Future<Uint8List?> takeLinuxSnapshot() async {
    final platform = _inner.platform;
    return platform is LinuxWebViewController ? platform.takeSnapshot() : null;
  }

  (bool, bool)? _historyMenuState;

  void setLinuxHistoryMenuState({required bool back, required bool forward}) {
    final platform = _inner.platform;
    final state = (back, forward);
    if (platform is! LinuxWebViewController || _historyMenuState == state) return;
    _historyMenuState = state;
    unawaited(platform.setHistoryMenuState(back: back, forward: forward).catchError(
      (Object error, StackTrace stackTrace) {
        if (_historyMenuState == state) _historyMenuState = null;
        developer.log('Failed to update Linux history menu',
            name: 'MoreBetterGakujo', error: error, stackTrace: stackTrace);
      },
    ));
  }

  void setLinuxPageObscured(bool obscured) {
    final platform = _inner.platform;
    if (platform is LinuxWebViewController) {
      unawaited(platform.setPermissionPromptsObscured(obscured).catchError(
        (Object error, StackTrace stackTrace) {
          developer.log('Failed to update Linux permission prompt visibility',
              name: 'MoreBetterGakujo', error: error, stackTrace: stackTrace);
        },
      ));
    }
  }

  Future<bool> hasLinuxFocus() async {
    final platform = _inner.platform;
    return platform is LinuxWebViewController && await platform.hasFocus();
  }

  Future<void> setLinuxZoomFactor(double zoom) async {
    final platform = _inner.platform;
    if (platform is LinuxWebViewController) await platform.setZoomFactor(zoom);
  }

  Future<void> releaseLinuxFocus() async {
    final platform = _inner.platform;
    if (platform is LinuxWebViewController) await platform.releaseFocus();
  }

  Future<void> restoreLinuxFocus() async {
    final platform = _inner.platform;
    if (platform is LinuxWebViewController) await platform.requestFocus();
  }

  Future<void> findText(String text, {bool forward = true}) async {
    final platform = _inner.platform;
    if (platform is LinuxWebViewController) {
      await platform.findText(text, forward: forward);
    }
  }

  Future<void> finishFind({bool focusPage = false}) async {
    final platform = _inner.platform;
    if (platform is LinuxWebViewController) {
      await platform.finishFind(focusPage: focusPage);
    }
  }

  set onLinuxReloadRequest(Future<void> Function(bool bypassCache)? handler) {
    final platform = _inner.platform;
    if (platform is LinuxWebViewController) platform.onReloadRequest = handler;
  }

  Future<void> reloadBypassCache() {
    final platform = _inner.platform;
    return platform is LinuxWebViewController
        ? platform.reloadBypassCache()
        : reload();
  }

  set onFindRequest(void Function()? handler) {
    final platform = _inner.platform;
    if (platform is LinuxWebViewController) {
      platform.setOnFindRequest(handler);
    }
  }

  set onFindAgain(void Function(bool forward)? handler) {
    final platform = _inner.platform;
    if (platform is LinuxWebViewController) {
      platform.setOnFindAgain(handler);
    }
  }

  set onFindResult(void Function(int matches, bool found)? handler) {
    final platform = _inner.platform;
    if (platform is LinuxWebViewController) {
      platform.setOnFindResult(handler);
    }
  }

  @override
  Future<void> setJavaScriptModeUnrestricted() async {
    await _inner.setJavaScriptMode(JavaScriptMode.unrestricted);
  }

  @override
  Future<void> addJavaScriptChannel(
    String name, {
    required FutureOr<void> Function(String message) onMessageReceived,
  }) async {
    final nativeName = _channelGuard.register(name);
    await _inner.addJavaScriptChannel(
      nativeName,
      onMessageReceived: (message) {
        final verified = _channelGuard.unwrap(message.message);
        if (verified == null) return;
        unawaited(
          Future.sync(() => onMessageReceived(verified)).catchError(
            (Object error, StackTrace stackTrace) {
              developer.log(
                'WebView JavaScript channel handler failed',
                name: 'MoreBetterGakujo',
                error: error,
                stackTrace: stackTrace,
              );
            },
          ),
        );
      },
    );
  }

  @override
  Future<void> addDocumentStartScript(String script) async {
    final platform = _inner.platform;
    if (platform is LinuxWebViewController) {
      await platform.addUserScript('mbgDocumentStart', script);
    } else if (defaultTargetPlatform == TargetPlatform.android) {
      await const MethodChannel('net.yoshida.morebettergakujo/document_start')
          .invokeMethod<void>('add', {
        'webView': (platform as dynamic).webViewIdentifier,
        'script': script,
      });
    } else if (platform is wk.WebKitWebViewController) {
      final native = wk_native.PigeonInstanceManager.instance
          .getInstanceWithWeakReference<wk_native.WKWebView>(
              platform.webViewIdentifier)!;
      final content = await wk_view.PlatformWebView.fromNativeWebView(native)
          .configuration
          .getUserContentController();
      await content.addUserScript(wk_native.WKUserScript(
        source: script,
        injectionTime: wk_native.UserScriptInjectionTime.atDocumentStart,
        isForMainFrameOnly: false,
      ));
    }
  }

  @override
  Future<void> setNavigationDelegate(GakujoNavigationDelegate delegate) async {
    final platform = _inner.platform;
    if (platform is LinuxWebViewController) {
      platform.onConfirmFormResubmission = delegate.onConfirmFormResubmission;
      platform.onReloadAccepted = delegate.onReloadAccepted;
    }
    var mainFrameLoadFailed = false;
    String? committedLinuxUrl;
    String? failedLinuxUrl;
    await _inner.setNavigationDelegate(
      NavigationDelegate(
        onNavigationRequest: (request) async {
          final decision = await delegate.onNavigationRequest?.call(
            GakujoNavigationRequest.fromWebViewFlutter(request),
          );
          return decision == GakujoNavigationDecision.prevent
              ? NavigationDecision.prevent
              : NavigationDecision.navigate;
        },
        onPageStarted: (url) {
          _channelGuard.rotate();
          mainFrameLoadFailed = false;
          if (!_disposed) delegate.onDocumentStarted?.call();
          delegate.onPageStarted?.call(url);
        },
        onPageFinished: (url) async {
          // Error documents also finish loading; preserve failed-load status.
          final retained = mainFrameLoadFailed &&
              onLinuxPageRetained != null &&
              url == committedLinuxUrl &&
              url != failedLinuxUrl;
          if (!mainFrameLoadFailed || retained) {
            if (retained) {
              // WebKit kept the committed page. Its channel guard was rotated
              // at load start, but the old document must not run startup again.
              onLinuxPageRetained?.call(url);
            } else if (_inner.platform is LinuxWebViewController) {
              committedLinuxUrl = url;
            }
            if (AllowedWebOrigins.canLoad(url, debugAllowed: kDebugMode)) {
              try {
                if (await _inner.currentUrl() == url) {
                  await _inner.runJavaScript(_channelGuard.installScript());
                }
              } on Object catch (error, stackTrace) {
                developer.log('Could not install authenticated WebView channels',
                    name: 'MoreBetterGakujo', error: error, stackTrace: stackTrace);
              }
            }
            if (retained) return;
            try {
              await delegate.onPageFinished?.call(url);
            } on Object catch (error, stackTrace) {
              developer.log(
                'WebView page-finished handler failed',
                name: 'MoreBetterGakujo',
                error: error,
                stackTrace: stackTrace,
              );
            }
          }
        },
        onWebResourceError: (error) {
          if (error.errorType ==
              WebResourceErrorType.webContentProcessTerminated) {
            committedLinuxUrl = null;
            if (consumeContentProcessRecoveryAttempt(
              _contentProcessRecoveries,
              _contentProcessRecoveryClock.elapsed,
            )) {
              unawaited(_recoverFromTerminatedContentProcess());
            } else {
              mainFrameLoadFailed = true;
              delegate.onWebResourceError?.call(
                const GakujoWebResourceError(
                  description: '表示が繰り返し停止しました',
                  isRendererRecoveryStopped: true,
                ),
              );
              return;
            }
          }
          final mapped = GakujoWebResourceError.fromWebViewFlutter(error);
          if (mapped.isForMainFrame &&
              (mapped.isConnectivityError ||
                  _inner.platform is LinuxWebViewController)) {
            mainFrameLoadFailed = true;
            failedLinuxUrl = mapped.url;
          }
          delegate.onWebResourceError?.call(mapped);
        },
      ),
    );
  }

  /// WKWebView leaves a blank page after the system ends its content process
  /// (often while another app such as the camera is open). Load the page
  /// again with GET; reload() could resubmit a POSTed report form.
  Future<void> _recoverFromTerminatedContentProcess() async {
    try {
      final target = contentProcessRecoveryUrl(await _inner.currentUrl());
      await _inner.loadRequest(Uri.parse(target));
    } on Object catch (error, stackTrace) {
      developer.log(
        'Failed to reload after the WebView content process ended',
        name: 'MoreBetterGakujo',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  @override
  Future<void> reload() => _inner.reload();

  @override
  Future<void> loadUrl(String url) {
    return _inner.loadRequest(Uri.parse(url));
  }

  @override
  Future<String?> getTitle() => _inner.getTitle();

  @override
  Future<void> runJavaScript(String script) => _inner.runJavaScript(script);

  @override
  Future<Object?> runJavaScriptReturningResult(String script) {
    return _inner.runJavaScriptReturningResult(script);
  }

  @override
  Future<bool> canGoBack() => _inner.canGoBack();

  @override
  Future<bool> canGoForward() => _inner.canGoForward();

  @override
  Future<void> goBack() => _inner.goBack();

  @override
  Future<void> goForward() => _inner.goForward();

  @override
  Future<String?> currentUrl() => _inner.currentUrl();

  @override
  Future<String?> cookieHeaderForUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.host.isEmpty) {
      return null;
    }

    try {
      final cookies = await WebViewCookieManager().getCookies(
        domain: cookieQueryUri(uri),
      );
      final requestPath = uri.path.isEmpty ? '/' : uri.path;
      final pairs = <String>[];
      for (final cookie in cookies) {
        final name = cookie.name.trim();
        if (name.isEmpty || !cookiePathMatches(requestPath, cookie.path)) {
          continue;
        }
        pairs.add('$name=${cookie.value}');
      }
      return pairs.isEmpty ? null : pairs.join('; ');
    } on Object catch (error, stackTrace) {
      developer.log(
        'Failed to read WebView cookie store',
        name: 'MoreBetterGakujo',
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
  }
}

/// Reserves one of at most three automatic recoveries in a rolling minute.
@visibleForTesting
bool consumeContentProcessRecoveryAttempt(
  List<Duration> recoveries,
  Duration now,
) {
  recoveries.removeWhere(
    (recovery) => now - recovery >= const Duration(seconds: 60),
  );
  if (recoveries.length >= 3) {
    return false;
  }
  recoveries.add(now);
  return true;
}

/// The page to load after the WebView content process ended: the current
/// page when the app may show it, otherwise the Gakujo portal.
@visibleForTesting
String contentProcessRecoveryUrl(String? currentUrl) {
  final url = currentUrl?.trim();
  if (url != null && AllowedWebOrigins.canNavigate(url, debugAllowed: false)) {
    return url;
  }
  return AllowedWebOrigins.gakujoUrl;
}

bool supportsNativeGakujoHistoryGestures(TargetPlatform platform) {
  return platform == TargetPlatform.iOS || platform == TargetPlatform.macOS;
}

/// webview_flutter_wkwebview drops `alert()` and makes `confirm()` return
/// false unless Flutter handles the panels, which silently cancels confirmed
/// actions such as submissions. Android and Windows show native dialogs.
@visibleForTesting
bool needsFlutterJavaScriptDialogs(TargetPlatform platform) {
  return platform == TargetPlatform.iOS || platform == TargetPlatform.macOS;
}

class _JavaScriptDialogHost extends StatefulWidget {
  const _JavaScriptDialogHost({
    required this.controller,
    required this.child,
  });

  final WebViewController controller;
  final Widget child;

  @override
  State<_JavaScriptDialogHost> createState() => _JavaScriptDialogHostState();
}

class _JavaScriptDialogHostState extends State<_JavaScriptDialogHost> {
  @override
  void initState() {
    super.initState();
    unawaited(_register(widget.controller));
  }

  @override
  void didUpdateWidget(_JavaScriptDialogHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      unawaited(_register(widget.controller));
    }
  }

  Future<void> _register(WebViewController controller) async {
    try {
      await controller.setOnJavaScriptAlertDialog((request) async {
        await _show<void>(request.message, cancellable: false);
      });
      await controller.setOnJavaScriptConfirmDialog((request) async {
        return await _show<bool>(request.message, cancellable: true) ?? false;
      });
      await controller.setOnJavaScriptTextInputDialog((request) async {
        return await _showTextInput(request.message, request.defaultText) ?? '';
      });
    } on Object catch (error, stackTrace) {
      developer.log(
        'Failed to register WebView JavaScript dialogs',
        name: 'MoreBetterGakujo',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  /// WKWebView keeps the macOS keyboard first responder, so keys typed into a
  /// Flutter dialog would otherwise go to the page behind it.
  Future<void> _prepareKeyboardFocus() async {
    await const MacosInputFocusService().restoreFlutterFirstResponder();
  }

  Future<T?> _show<T>(String message, {required bool cancellable}) async {
    if (!mounted) {
      return null;
    }
    await _prepareKeyboardFocus();
    if (!mounted) {
      return null;
    }
    return showGakujoDialog<T>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => GakujoAlertDialog(
        content: SingleChildScrollView(child: Text(message)),
        actions: [
          if (cancellable)
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('キャンセル'),
            ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  Future<String?> _showTextInput(String message, String? defaultText) async {
    if (!mounted) {
      return null;
    }
    await _prepareKeyboardFocus();
    if (!mounted) {
      return null;
    }
    return showGakujoDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _JavaScriptTextInputDialog(
        message: message,
        defaultText: defaultText ?? '',
      ),
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Owns its text controller so the field is not disposed while the dialog's
/// closing animation still renders it.
class _JavaScriptTextInputDialog extends StatefulWidget {
  const _JavaScriptTextInputDialog({
    required this.message,
    required this.defaultText,
  });

  final String message;
  final String defaultText;

  @override
  State<_JavaScriptTextInputDialog> createState() =>
      _JavaScriptTextInputDialogState();
}

class _JavaScriptTextInputDialogState
    extends State<_JavaScriptTextInputDialog> {
  late final TextEditingController _text =
      TextEditingController(text: widget.defaultText);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GakujoAlertDialog(
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.message),
          TextField(controller: _text, autofocus: true),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('キャンセル'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(_text.text),
          child: const Text('OK'),
        ),
      ],
    );
  }
}

/// The URL to ask the WebView's cookie store with. WebKitGTK and Android filter
/// by path, so asking with the origin alone misses cookies scoped to a sub-path.
@visibleForTesting
Uri cookieQueryUri(Uri url) => Uri(
  scheme: url.scheme,
  host: url.host,
  port: url.hasPort ? url.port : null,
  path: url.path.isEmpty ? '/' : url.path,
);

@visibleForTesting
bool cookiePathMatches(String requestPath, String cookiePath) {
  final normalizedRequestPath =
      requestPath.isEmpty || !requestPath.startsWith('/') ? '/' : requestPath;
  final normalizedCookiePath =
      cookiePath.isEmpty || !cookiePath.startsWith('/') ? '/' : cookiePath;
  if (normalizedRequestPath == normalizedCookiePath) {
    return true;
  }
  if (!normalizedRequestPath.startsWith(normalizedCookiePath)) {
    return false;
  }
  if (normalizedCookiePath.endsWith('/')) {
    return true;
  }
  return normalizedRequestPath.length > normalizedCookiePath.length &&
      normalizedRequestPath.codeUnitAt(normalizedCookiePath.length) == 0x2f;
}

enum MouseHistoryNavigation { back, forward }

MouseHistoryNavigation? mouseHistoryNavigation(PointerDownEvent event) {
  if (event.kind != PointerDeviceKind.mouse) {
    return null;
  }
  if (event.buttons == kBackMouseButton) {
    return MouseHistoryNavigation.back;
  }
  if (event.buttons == kForwardMouseButton) {
    return MouseHistoryNavigation.forward;
  }
  return null;
}

const _windowsWebViewAdditionalArguments = '--enable-smooth-scrolling';

/// Remote Desktop sessions and Windows with animation effects turned off
/// disable Chromium's wheel-scroll animation, so every notch jumps the page.
Future<void> configureWindowsWebViewEnvironment({
  @visibleForTesting
  Future<void> Function({String? additionalArguments})? initializeEnvironment,
}) async {
  try {
    await (initializeEnvironment ??
        windows.WebviewController.initializeEnvironment)(
      additionalArguments: _windowsWebViewAdditionalArguments,
    );
  } catch (error) {
    debugPrint(
      'MoreBetterGakujo Windows WebView environment setup failed: $error',
    );
  }
}

class WindowsGakujoWebViewService extends GakujoWebViewService {
  const WindowsGakujoWebViewService();

  @override
  GakujoWebViewController createController() {
    return WindowsGakujoWebViewController(windows.WebviewController());
  }

  @override
  Widget buildWidget(
    GakujoWebViewController controller, {
    ValueChanged<String>? onError,
  }) {
    final windowsController = controller as WindowsGakujoWebViewController;
    // The WebView2 texture only forwards primary, secondary and middle
    // buttons, so mouse back/forward buttons would otherwise do nothing.
    return Listener(
      onPointerDown: (event) {
        final navigation = mouseHistoryNavigation(event);
        if (navigation == null) {
          return;
        }
        unawaited(
          (windowsController.onMouseHistoryNavigation?.call(navigation) ??
              (navigation == MouseHistoryNavigation.back
                  ? windowsController.goBack()
                  : windowsController.goForward()))
              .catchError((Object error, StackTrace stackTrace) {
            // For example WebView2 failed to start; the page already says so.
            developer.log(
              'Windows WebView mouse history navigation failed',
              name: 'MoreBetterGakujo',
              error: error,
              stackTrace: stackTrace,
            );
          }),
        );
      },
      child: ListenableBuilder(
        listenable: Listenable.merge([
          windowsController._inner,
          windowsController._unavailableMessage,
        ]),
        builder: (context, child) {
          final unavailable = windowsController._unavailableMessage.value;
          if (unavailable != null) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(unavailable, textAlign: TextAlign.center),
              ),
            );
          }
          if (!windowsController._inner.value.isInitialized) {
            // The platform does not report progress while creating WebView2.
            // Show a static arc without implying a completion percentage.
            return Center(
              child: Semantics(
                label: 'WebViewを準備中',
                role: SemanticsRole.loadingSpinner,
                excludeSemantics: true,
                child: const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator.adaptive(
                    strokeWidth: 2,
                    value: 0.25,
                  ),
                ),
              ),
            );
          }
          return windows.Webview(windowsController._inner);
        },
      ),
    );
  }

  @override
  Future<void> configureController(
    GakujoWebViewController controller, {
    required bool debugAllowed,
    bool downloadInterceptionEnabled = true,
  }) async {
    final windowsController = controller as WindowsGakujoWebViewController;
    await windowsController._ready;
    await windowsController.setDownloadInterceptionEnabled(
      downloadInterceptionEnabled,
    );
    await windowsController._inner.setPopupWindowPolicy(
      windows.WebviewPopupWindowPolicy.sameWindow,
    );
    // The plugin turns WebView2's context menu off, which left Windows users
    // without right-click copy while other platforms keep their native menus.
    await windowsController._inner.setDefaultContextMenusEnabled(true);
    // Match the other platforms, whose release WebViews cannot be inspected.
    await windowsController._inner.setDevToolsEnabled(debugAllowed);
    // Block disallowed sites before the request is sent; the URL listener
    // below only sees a navigation after it has started.
    await windowsController._inner.setNavigationAllowlist(
      hosts: AllowedWebOrigins.navigationHosts,
      hostSuffixes: AllowedWebOrigins.navigationHostSuffixes,
    );
  }
}

class WindowsGakujoWebViewController implements GakujoWebViewController {
  Future<void> Function(MouseHistoryNavigation)? onMouseHistoryNavigation;
  WindowsGakujoWebViewController(
    this._inner, {
    this._recoveryElapsed,
  }) {
    _ready = _inner.initialize();
    // Without this the page would show "preparing" forever when WebView2 is
    // missing or fails to start.
    unawaited(
      _ready.then<void>((_) {}, onError: (Object error, StackTrace stackTrace) {
        if (_disposed) {
          return;
        }
        _unavailableMessage.value = 'WebViewを起動できませんでした。\n'
            'Microsoft Edge WebView2 Runtime をインストールしてから、'
            'アプリを再起動してください。';
        developer.log(
          'Windows WebView initialization failed',
          name: 'MoreBetterGakujo',
          error: error,
          stackTrace: stackTrace,
        );
      }),
    );
    _subscriptions.add(_inner.url.listen((url) {
      final generation = ++_navigationGeneration;
      unawaited(
        _handleUrlChanged(url, generation).catchError(
          (Object error, StackTrace stackTrace) {
            developer.log(
              'Windows WebView URL handler failed',
              name: 'MoreBetterGakujo',
              error: error,
              stackTrace: stackTrace,
            );
          },
        ),
      );
    }));
    _subscriptions.add(_inner.navigationStarting.listen((url) {
      if (!_disposed) {
        _delegate?.onNavigationStarting?.call(url);
      }
    }));
    _subscriptions.add(_inner.title.listen((value) {
      _title = value;
    }));
    _subscriptions.add(_inner.historyChanged.listen((value) {
      _canGoBack = value.canGoBack;
      _canGoForward = value.canGoForward;
    }));
    _subscriptions.add(_inner.loadingState.listen((state) {
      if (_disposed) return;
      if (state == windows.LoadingState.loading) {
        _failedNavigationAwaitingCompletion = false;
        // WebView2 sends ContentLoading for new documents, even on reload.
        _delegate?.onDocumentStarted?.call();
      } else if (state == windows.LoadingState.navigationCompleted) {
        if (!_failedNavigationAwaitingCompletion && !_rendererRecoveryStopped) {
          unawaited(_notifyPageFinished());
        }
        _failedNavigationAwaitingCompletion = false;
      }
    }));
    _subscriptions.add(_inner.onLoadError.listen((error) {
      // The native handler sends a completion immediately after every error.
      _failedNavigationAwaitingCompletion = true;
      final mapped = GakujoWebResourceError.fromWindows(error);
      _delegate?.onWebResourceError?.call(mapped);
    }));
    _subscriptions.add(_inner.webMessage.listen(_handleWebMessage));
    _subscriptions.add(_inner.processFailed.listen(_handleProcessFailed));
    _subscriptions.add(_inner.onDownloadEvent.listen((event) {
      if (!_disposed &&
          event.kind == windows.WebviewDownloadEventKind.downloadStarted) {
        unawaited(_handleDownloadStarting(event));
      }
    }));
    _subscriptions.add(_inner.navigationBlocked.listen((url) {
      unawaited(_reportBlockedNavigation(url));
    }));
  }

  // COREWEBVIEW2_PROCESS_FAILED_KIND values.
  static const _browserProcessExited = 0;
  static const _renderProcessExited = 1;

  void _handleProcessFailed(int kind) {
    if (_disposed) {
      return;
    }
    if (kind == _browserProcessExited) {
      // The WebView2 instance cannot be used again in this run.
      _unavailableMessage.value = 'WebViewが停止しました。アプリを再起動してください。';
      return;
    }
    if (kind == _renderProcessExited) {
      final now = _recoveryElapsed?.call() ?? _recoveryClock.elapsed;
      _rendererRecoveries.removeWhere(
        (recovery) => now - recovery >= const Duration(seconds: 60),
      );
      if (_rendererRecoveries.length >= 3) {
        if (!_rendererRecoveryStopped) {
          _rendererRecoveryStopped = true;
          _delegate?.onWebResourceError?.call(
            const GakujoWebResourceError(
              description: '表示が繰り返し停止しました',
              isRendererRecoveryStopped: true,
            ),
          );
        }
        return;
      }
      _rendererRecoveries.add(now);
      // The page is blank until it is loaded again. A briefly unresponsive
      // renderer (for example while compressing a PDF) is left alone.
      unawaited(_reloadAfterRendererExit());
    }
  }

  Future<void> _reloadAfterRendererExit() async {
    try {
      // The WebView is already initialized when its renderer can exit, so
      // skip loadUrl's readiness wait but still supersede older decisions.
      _beginExplicitNavigation();
      await _inner.loadUrl(contentProcessRecoveryUrl(_currentUrl));
    } on Object catch (error, stackTrace) {
      developer.log(
        'Failed to reload after the WebView2 renderer exited',
        name: 'MoreBetterGakujo',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  Future<void> _handleDownloadStarting(
      windows.WebviewDownloadEvent event) async {
    try {
      await _delegate?.onDownloadStarting?.call(
        GakujoWebViewDownload(
          url: event.url,
          resultFilePath: event.resultFilePath,
          mimeType: event.mimeType,
          contentDisposition: event.contentDisposition,
        ),
      );
    } on Object catch (error, stackTrace) {
      developer.log(
        'Windows WebView download handler failed',
        name: 'MoreBetterGakujo',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  /// The native side already cancelled the navigation; this lets the app
  /// explain the block the same way as on other platforms.
  Future<void> _reportBlockedNavigation(String url) async {
    try {
      await _delegate?.onNavigationRequest?.call(
        GakujoNavigationRequest(url: url, isMainFrame: true),
      );
    } on Object catch (error, stackTrace) {
      developer.log(
        'Windows WebView blocked-navigation handler failed',
        name: 'MoreBetterGakujo',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  final windows.WebviewController _inner;
  final Map<String, FutureOr<void> Function(String)> _javaScriptHandlers = {};
  final List<StreamSubscription<Object?>> _subscriptions = [];
  late final Future<void> _ready;

  /// Replaces the WebView with this message when WebView2 cannot be used.
  final ValueNotifier<String?> _unavailableMessage = ValueNotifier(null);
  GakujoNavigationDelegate? _delegate;
  String? _currentUrl;
  String? _title;
  bool _canGoBack = false;
  bool _canGoForward = false;
  int _navigationGeneration = 0;
  bool _disposed = false;
  bool _failedNavigationAwaitingCompletion = false;
  bool _rendererRecoveryStopped = false;
  final Stopwatch _recoveryClock = Stopwatch()..start();
  final Duration Function()? _recoveryElapsed;
  final List<Duration> _rendererRecoveries = [];

  int _beginExplicitNavigation() {
    _rendererRecoveryStopped = false;
    return ++_navigationGeneration;
  }

  bool _isCurrentNavigation(int generation) =>
      !_disposed && generation == _navigationGeneration;

  @override
  Future<void> setJavaScriptModeUnrestricted() async {
    await _ready;
  }

  @override
  Future<void> addJavaScriptChannel(
    String name, {
    required FutureOr<void> Function(String message) onMessageReceived,
  }) async {
    _javaScriptHandlers[name] = onMessageReceived;
    await _ready;
    final bridgeScript = _channelBridgeScript(name);
    await _inner.addScriptToExecuteOnDocumentCreated(bridgeScript);
    await _tryExecuteScript(bridgeScript);
  }

  @override
  Future<void> addDocumentStartScript(String script) async {
    await _ready;
    await _inner.addScriptToExecuteOnDocumentCreated(script);
  }

  @override
  Future<void> setNavigationDelegate(GakujoNavigationDelegate delegate) async {
    _delegate = delegate;
    _inner.onConfirmFormResubmission = delegate.onConfirmFormResubmission;
    _inner.onReloadAccepted = delegate.onReloadAccepted;
  }

  Future<void> setDownloadInterceptionEnabled(bool enabled) async {
    await _ready;
    await _inner.setDownloadInterceptionEnabled(enabled);
  }

  @override
  Future<void> reload() async {
    final generation = _beginExplicitNavigation();
    await _ready;
    if (!_isCurrentNavigation(generation)) {
      return;
    }
    await _inner.reload();
  }

  @override
  Future<void> loadUrl(String url) async {
    final generation = _beginExplicitNavigation();
    await _ready;
    if (!_isCurrentNavigation(generation)) {
      return;
    }
    await _inner.loadUrl(url);
  }

  @override
  Future<String?> getTitle() async {
    await _ready;
    if (_title != null && _title!.isNotEmpty) {
      return _title;
    }
    final result = await _inner.executeScript(gakujoDocumentTitleJs);
    return WindowsJavaScriptResult.decodeString(result);
  }

  @override
  Future<void> runJavaScript(String script) async {
    await _ready;
    await _inner.executeScript(script);
  }

  @override
  Future<Object?> runJavaScriptReturningResult(String script) async {
    await _ready;
    return _inner.executeScript(script);
  }

  @override
  Future<bool> canGoBack() async {
    await _ready;
    return _canGoBack;
  }

  @override
  Future<bool> canGoForward() async {
    await _ready;
    return _canGoForward;
  }

  @override
  Future<void> goBack() async {
    final generation = _beginExplicitNavigation();
    await _ready;
    if (_isCurrentNavigation(generation) && _canGoBack) {
      await _inner.goBack();
    }
  }

  @override
  Future<void> goForward() async {
    final generation = _beginExplicitNavigation();
    await _ready;
    if (_isCurrentNavigation(generation) && _canGoForward) {
      await _inner.goForward();
    }
  }

  @override
  Future<String?> currentUrl() async {
    await _ready;
    return _currentUrl;
  }

  @override
  Future<String?> cookieHeaderForUrl(String url) async {
    return null;
  }

  @override
  Future<void> dispose() async {
    if (_disposed) {
      return;
    }
    _disposed = true;
    ++_navigationGeneration;
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    await _inner.dispose();
    _unavailableMessage.dispose();
  }

  Future<void> _handleUrlChanged(String url, int generation) async {
    if (!_isCurrentNavigation(generation)) {
      return;
    }

    final decision = await _delegate?.onNavigationRequest?.call(
      GakujoNavigationRequest(url: url, isMainFrame: true),
    );
    if (!_isCurrentNavigation(generation)) {
      return;
    }
    if (decision != GakujoNavigationDecision.prevent) {
      _currentUrl = url;
      _delegate?.onPageStarted?.call(url);
      return;
    }

    await _inner.stop();
    if (!_isCurrentNavigation(generation)) {
      return;
    }
    if (_canGoBack) {
      await _inner.goBack();
    } else if (_currentUrl != null && _currentUrl != url) {
      await _inner.loadUrl(_currentUrl!);
    } else {
      await _inner.loadUrl(AllowedWebOrigins.gakujoUrl);
    }
  }

  void _handleWebMessage(Object? raw) {
    final decoded = WindowsWebMessageBridge.decode(raw);
    if (decoded == null) {
      return;
    }
    final channel = decoded.channel;
    final message = decoded.message;
    if (channel == null || message == null) {
      return;
    }
    final handler = _javaScriptHandlers[channel];
    if (handler == null) {
      return;
    }
    unawaited(
      Future.sync(() => handler(message)).catchError(
        (Object error, StackTrace stackTrace) {
          developer.log(
            'Windows WebView JavaScript channel handler failed',
            name: 'MoreBetterGakujo',
            error: error,
            stackTrace: stackTrace,
          );
        },
      ),
    );
  }

  Future<void> _notifyPageFinished() async {
    final url = _currentUrl;
    if (url == null) {
      return;
    }
    try {
      await _delegate?.onPageFinished?.call(url);
    } on Object catch (error, stackTrace) {
      developer.log(
        'Windows WebView page-finished handler failed',
        name: 'MoreBetterGakujo',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  Future<void> _tryExecuteScript(String script) async {
    try {
      await _inner.executeScript(script);
    } on Object {
      // There may be no document yet. The document-created script handles
      // future pages.
    }
  }

  static String _channelBridgeScript(String name) =>
      gakujoChannelBridgeJs({'channelName': name});
}

@visibleForTesting
class WindowsWebMessage {
  const WindowsWebMessage({
    required this.channel,
    required this.message,
  });

  final String? channel;
  final String? message;
}

@visibleForTesting
class WindowsWebMessageBridge {
  const WindowsWebMessageBridge._();

  static WindowsWebMessage? decode(Object? raw) {
    final map = switch (raw) {
      final Map<dynamic, dynamic> value => value,
      final String value => _decodeJsonMap(value),
      _ => null,
    };
    if (map == null) {
      return null;
    }
    return WindowsWebMessage(
      channel: map['channel']?.toString(),
      message: map['message']?.toString(),
    );
  }

  static Map<dynamic, dynamic>? _decodeJsonMap(String value) {
    try {
      final decoded = jsonDecode(value);
      return decoded is Map<dynamic, dynamic> ? decoded : null;
    } on FormatException {
      return null;
    }
  }
}

@visibleForTesting
class WindowsJavaScriptResult {
  const WindowsJavaScriptResult._();

  static String? decodeString(Object? raw) {
    final value = raw?.toString();
    if (value == null) {
      return null;
    }
    if (value.length >= 2 && value.startsWith('"') && value.endsWith('"')) {
      try {
        final decoded = jsonDecode(value);
        if (decoded is String) {
          return decoded;
        }
      } on FormatException {
        return value;
      }
    }
    return value;
  }
}
