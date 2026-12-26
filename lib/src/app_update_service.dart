import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:pub_semver/pub_semver.dart';

/// A release file the app can download itself, with the SHA-256 GitHub
/// computed when it was uploaded.
class AppUpdateAsset {
  const AppUpdateAsset({
    required this.name,
    required this.downloadUrl,
    required this.size,
    required this.sha256,
  });

  final String name;
  final Uri downloadUrl;
  final int size;

  /// Lowercase hex, 64 characters.
  final String sha256;

  /// Returns null unless the asset has an https download URL on github.com, a
  /// positive size and a `sha256:` digest, so nothing unverifiable is fetched.
  static AppUpdateAsset? tryParse(Map<dynamic, dynamic> asset) {
    final name = asset['name'];
    final url = asset['browser_download_url'];
    final size = asset['size'];
    final digest = asset['digest'];
    if (name is! String ||
        url is! String ||
        size is! int ||
        size <= 0 ||
        digest is! String) {
      return null;
    }
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https' || uri.host != 'github.com') {
      return null;
    }
    final match = RegExp(r'^sha256:([0-9a-fA-F]{64})$').firstMatch(digest);
    if (match == null) return null;
    return AppUpdateAsset(
      name: name,
      downloadUrl: uri,
      size: size,
      sha256: match.group(1)!.toLowerCase(),
    );
  }
}

class AppUpdateInfo {
  const AppUpdateInfo({
    required this.currentVersion,
    required this.latestVersion,
    required this.releaseUrl,
    required this.hasUpdate,
    this.assetNames = const [],
    this.androidApk,
  });

  final String currentVersion;
  final String latestVersion;
  final String releaseUrl;
  final bool hasUpdate;
  final List<String> assetNames;

  /// The APK the app may download and install itself; null when the release
  /// has none or GitHub gave no usable digest for it.
  final AppUpdateAsset? androidApk;

  // iOS builds are attached later, so the latest release may lack an installer.
  bool hasInstallerFor(TargetPlatform platform) {
    final suffixes = switch (platform) {
      TargetPlatform.android => ['.apk'],
      TargetPlatform.iOS => ['.ipa'],
      TargetPlatform.macOS => ['.dmg'],
      TargetPlatform.windows => ['.exe', '.zip'],
      TargetPlatform.linux => ['.tar.gz', '.deb'],
      TargetPlatform.fuchsia => <String>[],
    };
    return assetNames.any(
      (name) => suffixes.any((suffix) => name.toLowerCase().endsWith(suffix)),
    );
  }
}

/// The installed version, including the beta suffix that the platform version
/// cannot carry. Release builds receive their tag from the release workflow.
String installedAppVersion(
  String packageVersion, {
  String releaseTag = const String.fromEnvironment('RELEASE_TAG'),
}) {
  final tag = releaseTag.replaceFirst(RegExp(r'^v'), '');
  return tag.startsWith('$packageVersion-') ? tag : packageVersion;
}

const appUpdateCheckInterval = Duration(hours: 24);

bool isUpdateCheckDue(DateTime? lastCheckedAt, DateTime now) {
  return lastCheckedAt == null ||
      lastCheckedAt.isAfter(now) ||
      now.difference(lastCheckedAt) >= appUpdateCheckInterval;
}

bool shouldNotifyAboutUpdate(
  AppUpdateInfo info, {
  required TargetPlatform platform,
  String? dismissedVersion,
}) {
  return info.hasUpdate &&
      info.hasInstallerFor(platform) &&
      info.latestVersion != dismissedVersion;
}

class AppUpdateService {
  const AppUpdateService({
    this.owner = 'terudoru',
    this.repository = 'gakujo-chan-extender',
    this.httpClientFactory,
    this.requestTimeout = const Duration(seconds: 15),
  });

  final String owner;
  final String repository;
  final HttpClient Function()? httpClientFactory;
  final Duration requestTimeout;

  @visibleForTesting
  static int compareVersionsForTesting(String left, String right) {
    return const AppUpdateService()._compareVersions(left, right);
  }

  Future<AppUpdateInfo> checkLatestRelease({
    required String currentVersion,
  }) async {
    final uri = Uri.https(
      'api.github.com',
      '/repos/$owner/$repository/releases/latest',
    );
    final client = httpClientFactory?.call() ?? HttpClient();
    client.connectionTimeout = const Duration(seconds: 10);
    try {
      final body = await _readReleaseBody(client, uri).timeout(requestTimeout);
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Release response must be an object');
      }
      final tag = decoded['tag_name']?.toString() ?? '';
      final latest = _normalizeVersion(tag);
      // releases/latest already skips these; a release marked by mistake or a
      // change on GitHub's side must still not reach students as an update.
      final isPrerelease =
          decoded['prerelease'] == true ||
          decoded['draft'] == true ||
          latest.contains('-');
      final assets = decoded['assets'];
      final assetNames = assets is List
          ? assets
                .whereType<Map>()
                .where(
                  (asset) =>
                      !asset.containsKey('state') ||
                      asset['state'] == 'uploaded',
                )
                .map((asset) => asset['name'])
                .whereType<String>()
                .toList()
          : <String>[];
      final androidApk = assets is List
          ? assets
                .whereType<Map>()
                .where(
                  (asset) =>
                      !asset.containsKey('state') ||
                      asset['state'] == 'uploaded',
                )
                .where(
                  (asset) =>
                      asset['name'] is String &&
                      (asset['name'] as String).toLowerCase().endsWith('.apk'),
                )
                .map(AppUpdateAsset.tryParse)
                .whereType<AppUpdateAsset>()
                .firstOrNull
          : null;
      return AppUpdateInfo(
        assetNames: assetNames,
        androidApk: androidApk,
        currentVersion: currentVersion,
        latestVersion: tag.isEmpty ? latest : tag,
        releaseUrl:
            decoded['html_url']?.toString() ??
            'https://github.com/$owner/$repository/releases',
        hasUpdate:
            !isPrerelease &&
            _compareVersions(latest, _normalizeVersion(currentVersion)) > 0,
      );
    } finally {
      client.close(force: true);
    }
  }

  Future<String> _readReleaseBody(HttpClient client, Uri uri) async {
    final request = await client.getUrl(uri);
    request.headers.set(
      HttpHeaders.acceptHeader,
      'application/vnd.github+json',
    );
    request.headers.set(HttpHeaders.userAgentHeader, 'MoreBetterGakujo');
    final response = await request.close();
    if (response.statusCode < 200 || response.statusCode > 299) {
      throw HttpException('HTTP ${response.statusCode}', uri: uri);
    }
    return utf8.decodeStream(response);
  }

  String _normalizeVersion(String value) {
    return value.trim().replaceFirst(RegExp(r'^[vV]'), '').split('+').first;
  }

  int _compareVersions(String left, String right) =>
      _comparableVersion(left).compareTo(_comparableVersion(right));

  Version _comparableVersion(String value) {
    // A beta sorts below its final release, so beta users hear about it.
    final prerelease = RegExp(
      r'^(\d+)\.(\d+)\.(\d+)-([A-Za-z][0-9A-Za-z.-]*)$',
    ).firstMatch(_normalizeVersion(value));
    if (prerelease != null) {
      return Version(
        int.parse(prerelease[1]!),
        int.parse(prerelease[2]!),
        int.parse(prerelease[3]!),
        pre: prerelease[4],
      );
    }
    final parts = <int>[];
    final segments = _normalizeVersion(value).split(RegExp(r'[.-]'));
    for (final segment in segments) {
      final match = RegExp(r'^\d+').firstMatch(segment);
      if (match == null) {
        if (parts.isEmpty) {
          continue;
        }
        break;
      }
      parts.add(int.parse(match.group(0)!));
    }
    // Keep the historical numeric ordering for short and four-part tags.
    // pub_semver compares numeric build identifiers after the first three.
    while (parts.length < 3) {
      parts.add(0);
    }
    while (parts.length > 3 && parts.last == 0) {
      parts.removeLast();
    }
    return Version(
      parts[0],
      parts[1],
      parts[2],
      build: parts.length > 3 ? parts.skip(3).join('.') : null,
    );
  }
}
