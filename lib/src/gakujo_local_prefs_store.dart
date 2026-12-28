import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pool/pool.dart';

import 'atomic_json_file.dart';
import 'gakujo_app_settings.dart';

// Keep appearance separate from login credentials and platform settings.
typedef GakujoAppearance = ({
  bool kawaii,
  bool? siteOverride,
  int? standardColor,
  int? kawaiiColor,
});

const GakujoAppearance defaultAppearance = (
  kawaii: false,
  siteOverride: null,
  standardColor: null,
  kawaiiColor: null,
);

extension AppearanceSettings on GakujoAppearance {
  int? get accent => kawaii ? kawaiiColor : standardColor;

  // Leave the original portal alone until a theme or color is chosen.
  bool get matchSite => siteOverride ?? (kawaii || accent != null);

  GakujoAppearance select({bool? kawaii, bool? matchSite}) => (
    kawaii: kawaii ?? this.kawaii,
    siteOverride: matchSite ?? siteOverride,
    standardColor: standardColor,
    kawaiiColor: kawaiiColor,
  );

  GakujoAppearance withColor(int? rgb, {bool? forKawaii}) => (
    kawaii: kawaii,
    siteOverride: siteOverride,
    standardColor: (forKawaii ?? kawaii) ? standardColor : rgb,
    kawaiiColor: (forKawaii ?? kawaii) ? rgb : kawaiiColor,
  );

  // Explicit nulls let a reset participate in per-key sync like any edit.
  Map<String, Object?> toJson() => {
    'kawaii': kawaii,
    'matchSite': siteOverride,
    'standardColor': standardColor,
    'kawaiiColor': kawaiiColor,
  };
}

Map<String, Object?> appearanceFields(Map<String, Object?> data) => {
  for (final key in defaultAppearance.toJson().keys)
    if (data.containsKey(key)) key: data[key],
};

GakujoAppearance? decodeAppearance(Map<String, Object?> values) {
  final full = {...defaultAppearance.toJson(), ...values};
  if (full case {
    'kawaii': final bool kawaii,
    'matchSite': final bool? siteOverride,
    'standardColor': final int? standardColor,
    'kawaiiColor': final int? kawaiiColor,
  }) {
    bool valid(int? rgb) => rgb == null || (rgb >= 0 && rgb <= 0xffffff);
    if (valid(standardColor) && valid(kawaiiColor)) {
      return (
        kawaii: kawaii,
        siteOverride: siteOverride,
        standardColor: standardColor,
        kawaiiColor: kawaiiColor,
      );
    }
  }
  return null;
}

class GakujoLocalPrefs {
  const GakujoLocalPrefs({
    this.appearanceValues = const {},
    this.appSettings,
    this.appSettingsKeys,
    this.lastGpa,
    this.externalServiceNoticeDismissed = false,
    this.lastUpdateCheckAt,
    this.dismissedUpdateVersion,
  });

  // Only fields chosen here or received from sync participate in merging.
  // Missing fields use the default for display without writing that default.
  final Map<String, Object?> appearanceValues;
  GakujoAppearance get appearance =>
      decodeAppearance(appearanceValues) ?? defaultAppearance;
  final GakujoAppSettings? appSettings;
  // Null denotes a complete settings object supplied by the app.
  final Set<String>? appSettingsKeys;
  final double? lastGpa;
  // Set when the user chose not to see the external-service notice again.
  final bool externalServiceNoticeDismissed;
  final DateTime? lastUpdateCheckAt;
  final String? dismissedUpdateVersion;
}

class GakujoLocalPrefsStore {
  GakujoLocalPrefsStore({
    this._directory,
    this._atomicReplace,
  });

  static const fileName = 'local_prefs.json';

  final Directory? _directory;
  final Future<void> Function(File temporaryFile, File targetFile)?
      _atomicReplace;
  final _operations = Pool(1);

  Future<GakujoLocalPrefs?> load() =>
      _enqueue(() async => (await _read(await _file()))?.prefs);

  Future<bool> saveAppearance(
    GakujoAppearance appearance, {
    GakujoAppearance? previous,
  }) => updateAppearance((stored) {
    final before =
        (previous ?? decodeAppearance(stored) ?? defaultAppearance).toJson();
    final next = appearance.toJson();
    // A direct reset on an unconfigured device explicitly chooses all defaults.
    if (stored.isEmpty && previous == null && appearance == defaultAppearance) {
      return next;
    }
    return {
      ...stored,
      for (final entry in next.entries)
        if (entry.value != before[entry.key]) entry.key: entry.value,
    };
  });

  // Read, compare and replace in the same file operation queue. Returning
  // null from update refuses a stale sync without touching the file.
  Future<bool> updateAppearance(
    Map<String, Object?>? Function(Map<String, Object?> stored) update,
  ) async {
    var accepted = false;
    await _enqueueUpdate((current) {
      final stored = current?.appearanceValues ?? const <String, Object?>{};
      final next = update(stored);
      if (next == null) return null;
      accepted = true;
      if (identical(stored, next)) return null;
      return GakujoLocalPrefs(
        appearanceValues: next,
        appSettings: current?.appSettings,
        appSettingsKeys: current?.appSettingsKeys,
        lastGpa: current?.lastGpa,
        externalServiceNoticeDismissed:
            current?.externalServiceNoticeDismissed ?? false,
        lastUpdateCheckAt: current?.lastUpdateCheckAt,
        dismissedUpdateVersion: current?.dismissedUpdateVersion,
      );
    });
    return accepted;
  }

  Future<void> saveAppSettings(GakujoAppSettings settings) {
    return _enqueueUpdate((current) {
      return GakujoLocalPrefs(
        appearanceValues: current?.appearanceValues ?? const {},
        lastUpdateCheckAt: current?.lastUpdateCheckAt,
        dismissedUpdateVersion: current?.dismissedUpdateVersion,
        appSettings: settings.copyWith(savedLoginId: null),
        lastGpa: current?.lastGpa,
        externalServiceNoticeDismissed:
            current?.externalServiceNoticeDismissed ?? false,
      );
    });
  }

  Future<void> saveLastGpa(double? gpa) {
    return _enqueueUpdate((current) {
      return GakujoLocalPrefs(
        appearanceValues: current?.appearanceValues ?? const {},
        lastUpdateCheckAt: current?.lastUpdateCheckAt,
        dismissedUpdateVersion: current?.dismissedUpdateVersion,
        appSettings: current?.appSettings,
        appSettingsKeys: current?.appSettingsKeys,
        lastGpa: gpa,
        externalServiceNoticeDismissed:
            current?.externalServiceNoticeDismissed ?? false,
      );
    });
  }

  Future<void> saveExternalServiceNoticeDismissed(bool dismissed) {
    return _enqueueUpdate((current) {
      return GakujoLocalPrefs(
        appearanceValues: current?.appearanceValues ?? const {},
        lastUpdateCheckAt: current?.lastUpdateCheckAt,
        dismissedUpdateVersion: current?.dismissedUpdateVersion,
        appSettings: current?.appSettings,
        appSettingsKeys: current?.appSettingsKeys,
        lastGpa: current?.lastGpa,
        externalServiceNoticeDismissed: dismissed,
      );
    });
  }

  Future<void> saveUpdateCheck({
    DateTime? checkedAt,
    String? dismissedVersion,
  }) {
    return _enqueueUpdate((current) {
      return GakujoLocalPrefs(
        appearanceValues: current?.appearanceValues ?? const {},
        appSettings: current?.appSettings,
        appSettingsKeys: current?.appSettingsKeys,
        lastGpa: current?.lastGpa,
        externalServiceNoticeDismissed:
            current?.externalServiceNoticeDismissed ?? false,
        lastUpdateCheckAt: checkedAt ?? current?.lastUpdateCheckAt,
        dismissedUpdateVersion:
            dismissedVersion ?? current?.dismissedUpdateVersion,
      );
    });
  }

  Future<void> clear() {
    return _enqueue(() async {
      final file = await _file();
      if (await file.exists()) {
        await file.delete();
      }
      // A write cut short by a crash leaves its temporary copy behind.
      final directory = file.parent;
      if (!await directory.exists()) return;
      final prefix = '${file.uri.pathSegments.last}.';
      await for (final entry in directory.list(followLinks: false)) {
        final name = entry.uri.pathSegments.last;
        // A copy that cannot be deleted fails the clear, so the caller does
        // not report the settings as removed.
        if (entry is File && name.startsWith(prefix) && name.endsWith('.tmp')) {
          await entry.delete();
        }
      }
    });
  }

  Future<void> _enqueueUpdate(
    GakujoLocalPrefs? Function(GakujoLocalPrefs? current) update,
  ) {
    return _enqueue(() async {
      final file = await _file();
      final current = await _read(file);
      final next = update(current?.prefs);
      if (next == null) return;
      final text = jsonEncode(_encodePrefs(next));
      if (text == current?.text) return;
      await writeAtomicJsonText(file, text, atomicReplace: _atomicReplace);
    });
  }

  Future<T> _enqueue<T>(Future<T> Function() operation) {
    final result = _operations.withResource(operation);
    // A caller that does not wait for a write cannot interrupt later work.
    result.ignore();
    return result;
  }

  Future<({String text, GakujoLocalPrefs prefs})?> _read(File file) async {
    if (!await file.exists()) {
      return null;
    }

    try {
      var text = await file.readAsString();
      final decoded = jsonDecode(text);
      if (decoded is! Map<String, dynamic>) {
        return null;
      }
      if (decoded.containsKey('lastPageUrl')) {
        // Remove the old plaintext navigation URL while preserving settings
        // and GPA. All reads and writes are serialized through _enqueue.
        decoded.remove('lastPageUrl');
        text = jsonEncode(decoded);
        await writeAtomicJsonText(file, text, atomicReplace: _atomicReplace);
      }
      return (text: text, prefs: _decodePrefs(decoded));
    } on FormatException {
      return null;
    }
  }

  Future<File> _file() async {
    final directory = _directory ?? await getApplicationSupportDirectory();
    return File(p.join(directory.path, fileName));
  }

  static Map<String, Object?> _encodePrefs(GakujoLocalPrefs prefs) {
    final settings = prefs.appSettings;
    final encoded = <String, Object?>{
      'version': 1,
      if (settings != null) ...{
        'downloadSaveMode': settings.downloadSaveMode.storageValue,
        'pageMode': settings.pageMode.storageValue,
        'startupPage': settings.startupPage.name,
        'autoBackupSettings': settings.autoBackupSettings.toJson(),
        'reportInitialSort': settings.reportInitialSort.name,
        'desktopZoomSettings': settings.desktopZoomSettings.toJson(),
        'disabledFeatureFlags': settings.disabledFeatureFlags
            .map((flag) => flag.storageValue)
            .toList(),
        'setupCompleted': settings.setupCompleted,
        'calendarImportSettings': settings.calendarImportSettings.toJson(),
        'messageExcludeKeywords':
            normalizeMessageExcludeKeywords(settings.messageExcludeKeywords),
        'notificationTopics':
            encodeNotificationTopics(settings.notificationTopics),
        'messageNotification': settings.messageNotification.toJson(),
        'notificationPreferences': settings.notificationPreferences.toJson(),
      },
      if (prefs.lastGpa != null) 'lastGpa': prefs.lastGpa,
      if (prefs.lastUpdateCheckAt != null)
        'lastUpdateCheckAtMillis':
            prefs.lastUpdateCheckAt!.millisecondsSinceEpoch,
      if (prefs.dismissedUpdateVersion != null)
        'dismissedUpdateVersion': prefs.dismissedUpdateVersion,
      if (prefs.externalServiceNoticeDismissed)
        'externalServiceNoticeDismissed': true,
    };
    final keys = prefs.appSettingsKeys;
    if (keys != null) {
      encoded.removeWhere((key, _) =>
          key != 'version' &&
          key != 'lastGpa' &&
          key != 'lastUpdateCheckAtMillis' &&
          key != 'dismissedUpdateVersion' &&
          key != 'externalServiceNoticeDismissed' &&
          !keys.contains(key));
    }
    if (prefs.appearanceValues.isNotEmpty) {
      encoded['appearance'] = prefs.appearanceValues;
    }
    return encoded;
  }

  static GakujoLocalPrefs _decodePrefs(Map<String, dynamic> raw) {
    const settingsKeys = {
      'downloadSaveMode',
      'pageMode',
      'startupPage',
      'autoBackupSettings',
      'reportInitialSort',
      'desktopZoomSettings',
      'disabledFeatureFlags',
      'setupCompleted',
      'calendarImportSettings',
      'messageExcludeKeywords',
      'notificationTopics',
      'messageNotification',
      'notificationPreferences',
    };
    final hasSettings = settingsKeys.any(raw.containsKey);
    final disabledFeatureFlags = switch (raw['disabledFeatureFlags']) {
      final List<dynamic> values => values
          .map((value) => GakujoFeatureFlagLabels.fromStorageValue(
                value.toString(),
              ))
          .whereType<GakujoFeatureFlag>()
          .toSet(),
      _ => <GakujoFeatureFlag>{},
    };
    final messageExcludeKeywords = switch (raw['messageExcludeKeywords']) {
      final List<dynamic> values => normalizeMessageExcludeKeywords(
          values.map((value) => value.toString()),
        ),
      _ => const <String>[],
    };
    final lastGpa = raw['lastGpa'];
    final checkedAtMillis = raw['lastUpdateCheckAtMillis'];
    final dismissedVersion = raw['dismissedUpdateVersion'];
    final appearance = raw['appearance'];
    return GakujoLocalPrefs(
      appearanceValues: appearance is Map<String, Object?> &&
              decodeAppearance(appearance) != null
          ? appearanceFields(appearance)
          : const {},
      appSettingsKeys: settingsKeys.where(raw.containsKey).toSet(),
      appSettings: hasSettings
          ? GakujoAppSettings(
              downloadSaveMode: DownloadSaveModeLabels.fromStorageValue(
                raw['downloadSaveMode']?.toString(),
              ),
              pageMode: GakujoPageModeLabels.fromStorageValue(
                raw['pageMode']?.toString(),
              ),
              startupPage: GakujoStartupPage.fromJson(raw['startupPage']),
              autoBackupSettings: GakujoAutoBackupSettings.fromJson(raw['autoBackupSettings']),
              reportInitialSort: GakujoReportInitialSort.fromJson(raw['reportInitialSort']),
              desktopZoomSettings: GakujoDesktopZoomSettings.fromJson(
                raw['desktopZoomSettings'],
              ),
              disabledFeatureFlags: disabledFeatureFlags,
              setupCompleted: raw['setupCompleted'] == true,
              calendarImportSettings: GakujoCalendarImportSettings.fromJson(
                raw['calendarImportSettings'],
              ),
              messageExcludeKeywords: messageExcludeKeywords,
              notificationTopics: GakujoNotificationTopicLabels.decode(
                raw['notificationTopics'],
              ),
              messageNotification: GakujoMessageNotificationSettings.fromJson(
                raw['messageNotification'],
                legacyTopics: raw['notificationTopics'],
              ),
              notificationPreferences: GakujoNotificationPreferences.fromJson(
                raw['notificationPreferences'],
              ),
            )
          : null,
      lastUpdateCheckAt: checkedAtMillis is int &&
              checkedAtMillis >= -8640000000000000 &&
              checkedAtMillis <= 8640000000000000
          ? DateTime.fromMillisecondsSinceEpoch(checkedAtMillis)
          : null,
      dismissedUpdateVersion:
          dismissedVersion is String ? dismissedVersion : null,
      lastGpa:
          lastGpa is num && lastGpa.isFinite && lastGpa >= 0 && lastGpa <= 5
              ? lastGpa.toDouble()
              : null,
      externalServiceNoticeDismissed:
          raw['externalServiceNoticeDismissed'] == true,
    );
  }
}

GakujoAppSettings macosStartupSettingsFromLocalPrefs(
  GakujoLocalPrefs? prefs,
) {
  final settings = prefs?.appSettings ?? const GakujoAppSettings();
  return settings.copyWith(
    savedLoginId: null,
    disabledFeatureFlags: {
      ...settings.disabledFeatureFlags,
      GakujoFeatureFlag.loginAutofill,
      GakujoFeatureFlag.twoFactorAutofill,
    },
  );
}

GakujoAppSettings gakujoSettingsForPersistence(
  GakujoAppSettings settings, {
  required Set<GakujoFeatureFlag> placeholderFeatureFlags,
  Set<GakujoFeatureFlag> changedFeatureFlags = const {},
}) {
  return settings.copyWith(
    disabledFeatureFlags: {
      for (final flag in settings.disabledFeatureFlags)
        if (!placeholderFeatureFlags.contains(flag) ||
            changedFeatureFlags.contains(flag))
          flag,
    },
  );
}

GakujoAppSettings mergeMacosLocalMessageFiltersWithSecureSettings({
  required GakujoAppSettings secureSettings,
  required GakujoLocalPrefs? localPrefs,
}) {
  final localSettings = localPrefs?.appSettings;
  if (localSettings == null) {
    return secureSettings;
  }
  final keys = localPrefs!.appSettingsKeys;
  bool has(String key) => keys == null || keys.contains(key);

  return secureSettings.copyWith(
    startupPage: has('startupPage') ? localSettings.startupPage : null,
    autoBackupSettings: has('autoBackupSettings') ? localSettings.autoBackupSettings : null,
    reportInitialSort: has('reportInitialSort') ? localSettings.reportInitialSort : null,
    desktopZoomSettings: has('desktopZoomSettings')
        ? localSettings.desktopZoomSettings : null,
    messageExcludeKeywords: has('messageExcludeKeywords')
        ? localSettings.messageExcludeKeywords
        : null,
    notificationTopics:
        has('notificationTopics') ? localSettings.notificationTopics : null,
    messageNotification:
        has('messageNotification') ? localSettings.messageNotification : null,
    notificationPreferences: has('notificationPreferences')
        ? localSettings.notificationPreferences
        : null,
  );
}
