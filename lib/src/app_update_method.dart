import 'dart:io';

import 'package:flutter/widgets.dart';

import 'app_update_service.dart';

sealed class AppUpdateMethod {
  const AppUpdateMethod();
}

final class AppUpdateDownload extends AppUpdateMethod {
  const AppUpdateDownload({
    required this.asset,
    required this.localFileName,
    required this.installer,
  });

  final AppUpdateAsset asset;
  final String localFileName;
  final AppUpdateInstaller installer;
}

abstract class AppUpdateInstaller {
  const AppUpdateInstaller();

  bool get requiresAppExit;

  /// Returns false if the user must grant permission and retry the update.
  Future<bool> requestPermission(BuildContext context) async => true;

  /// Starts the installer. Throw [AppUpdateCancelled] when the user declines.
  Future<void> install(File file, AppUpdateAsset asset);
}

class AppUpdateCancelled implements Exception {
  const AppUpdateCancelled();
}

/// The update is installed, but the user needs to reopen the application.
class AppUpdateRestartException implements Exception {
  const AppUpdateRestartException();
}

final class AppUpdateStore extends AppUpdateMethod {
  const AppUpdateStore(this.links) : copyIpaUrl = null;
  const AppUpdateStore.copyIpa(Uri ipaUrl)
    : links = const [],
      copyIpaUrl = ipaUrl;

  final List<AppUpdateStoreLink> links;
  final Uri? copyIpaUrl;
}

class AppUpdateStoreLink {
  const AppUpdateStoreLink(this.name, this.url);

  final String name;
  // Some stores interpret the authority as a command, so casing matters.
  final String url;
}

final class AppUpdateNative extends AppUpdateMethod {
  const AppUpdateNative(this.start);

  final Future<void> Function() start;
}
