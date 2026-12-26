import 'dart:io';

import 'package:url_launcher/url_launcher.dart';

import 'app_update_method.dart';
import 'app_update_service.dart';

final _bariStoreSafeUrl = RegExp(r'^[a-zA-Z0-9._:/-]+$');

Future<AppUpdateMethod?> resolveIosUpdate(
  AppUpdateInfo info, {
  Future<bool> Function(Uri) canLaunch = canLaunchUrl,
  Map<String, String>? environment,
}) async {
  final ipaUrl = info.assetForSuffix('.ipa')?.downloadUrl;
  if (ipaUrl == null) return null;
  final ipa = ipaUrl.toString();
  final encoded = Uri.encodeComponent(ipa);
  final env = environment ?? Platform.environment;
  if (env.containsKey('LC_HOME_PATH')) {
    // The normal-mode process cannot hand the pending installation to its host.
    if (!env.containsKey('LP_HOME_PATH')) {
      return AppUpdateStore.copyIpa(ipaUrl);
    }
    if (!await canLaunch(Uri.parse('livecontainer://'))) return null;
    return AppUpdateStore([
      AppUpdateStoreLink(
        'LiveContainer',
        'livecontainer://install?url=$encoded',
      ),
    ]);
  }
  final stores = [
    ('SideStore', 'sidestore', 'sidestore://install?url=$encoded'),
    ('AltStore', 'altstore', 'altstore://install?url=$encoded'),
    // a-Shell can open this command even when BariStore is unavailable.
    if (_bariStoreSafeUrl.hasMatch(ipa))
      (
        'BariStore（a-Shell）',
        'ashell',
        'ashell://baristore%20open%20ipa%20$encoded',
      ),
    ('Feather', 'feather', 'feather://install/$ipa'),
    ('Ksign', 'ksign', 'ksign://install/$ipa'),
  ];
  final links = await Future.wait(
    stores.map((store) async {
      final (name, scheme, link) = store;
      if (!await canLaunch(Uri.parse('$scheme://'))) return null;
      return AppUpdateStoreLink(name, link);
    }),
  );
  final available = links.whereType<AppUpdateStoreLink>().toList();
  return available.isEmpty ? null : AppUpdateStore(available);
}
