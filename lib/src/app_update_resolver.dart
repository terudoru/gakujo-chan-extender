import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';

import 'app_update_android.dart';
import 'app_update_ios.dart';
import 'app_update_linux.dart';
import 'app_update_macos.dart';
import 'app_update_method.dart';
import 'app_update_service.dart';
import 'app_update_windows.dart';

typedef AppUpdatePlatformResolver = Future<AppUpdateMethod?> Function(
  AppUpdateInfo info,
);

Future<AppUpdateMethod?> resolveAppUpdateMethod(
  AppUpdateInfo info,
  TargetPlatform platform, {
  @visibleForTesting
  Map<TargetPlatform, AppUpdatePlatformResolver> platformResolvers = const {},
}) async {
  final resolver =
      platformResolvers[platform] ??
      switch (platform) {
        TargetPlatform.android => resolveAndroidUpdate,
        TargetPlatform.iOS => resolveIosUpdate,
        TargetPlatform.windows => resolveWindowsUpdate,
        TargetPlatform.linux => resolveLinuxUpdate,
        TargetPlatform.macOS => resolveMacosUpdate,
        TargetPlatform.fuchsia => null,
      };
  try {
    return await resolver?.call(info);
  } on Object catch (error, stackTrace) {
    developer.log(
      'Failed to resolve application update for ${platform.name}',
      name: 'MoreBetterGakujo',
      error: error,
      stackTrace: stackTrace,
    );
    return null;
  }
}
