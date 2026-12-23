import 'dart:convert';

import 'package:app_client/app_client.dart' show AppJsonClient;
import 'package:app_core/app_core.dart';
import 'package:app_identity/app_identity.dart';
import 'package:app_settings/app_settings.dart';
import 'package:app_update/app_update.dart';
import 'package:app_update/installer.dart' show UpdateInstaller;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'account/account_session.dart';
import 'account/identity_gateway.dart';
import 'network/local_station_service.dart';
import 'network/service_config.dart';
import 'station/station_assistant.dart';
import 'station/station_navigation.dart';
import 'station/custom_ai_service.dart';
import 'station/station_data.dart';
import 'station/station_vehicles.dart';
import 'station/vehicle_discovery.dart';
import 'station/vehicle_notifications.dart';
import 'station/wifi_profiles.dart';
import 'updates/station_updates.dart';
import 'video/video_profile.dart';

const languagePreference = 'station.language';
const wideWebThemePreference = 'station.wideWebTheme';
const videoResolutionPreference = 'station.videoResolution';
const videoFrameRatePreference = 'station.videoFrameRate';
const videoFitPreference = 'station.videoFit';
const videoLatencyPreference = 'station.showVideoLatency';
const videoDetectionPreference = 'station.videoDetection';
const videoDetectionClassesPreference = 'station.videoDetectionClasses';
bool get isBoardWeb =>
    kIsWeb &&
    Uri.base.port == vehicleBoardWebPort &&
    (Uri.base.host == vehicleHotspotHost ||
        const bool.fromEnvironment('XY_CAR_BOARD_WEB'));

Uri get boardWebSocket => Uri(
  scheme: Uri.base.scheme == 'https' ? 'wss' : 'ws',
  host: Uri.base.host,
  port: Uri.base.port,
  path: '/ws',
);

String localized(BuildContext context, String zh, String en) =>
    Localizations.localeOf(context).languageCode == 'en' ? en : zh;

String formatDeviceTemperature(double? celsius) =>
    celsius == null ? '—' : '${celsius.toStringAsFixed(1)} °C';

final class StationModules {
  StationModules._(
    this.settings,
    this.settingsOptions,
    this.identity,
    this.gateway,
    this.savedLogins,
    this.data,
    this.updates,
    this.lifecycle,
    this._preferences,
    this.updateSource,
    this.vehicleDirectory,
    this.assistant,
  );

  final SettingsModule settings;
  final Map<String, SettingsOption> settingsOptions;
  final IdentityController identity;
  final StationIdentityGateway gateway;
  final IdentitySavedLogins savedLogins;
  final StationDataClient data;
  final UpdateModule updates;
  final ModuleLifecycle lifecycle;
  final SharedPreferences _preferences;
  final VehicleDirectory vehicleDirectory;
  final StationAssistant assistant;
  late final savedVehicles = SavedVehicles(_preferences);
  late final wifiProfiles = WifiProfiles(_preferences);
  final StationUpdates? updateSource;
  Future<void>? _closing;

  bool get usesCcySettings =>
      settings.preferences.values[wideWebThemePreference] == 'ccy';

  static Future<StationModules> start({
    SharedPreferences? preferences,
    PackageInfo? package,
    http.Client? vehicleDiscoveryClient,
    http.Client? assistantClient,
    http.Client? updateClient,
    UpdateInstaller? apkInstaller,
  }) async {
    final storage = preferences ?? await SharedPreferences.getInstance();
    final installed = package ?? await PackageInfo.fromPlatform();
    final options = <SettingsOption>[
      SettingsOption(
        id: languagePreference,
        segmented: true,
        title: (context) => localized(context, '语言', 'Language'),
        defaultValue: 'zh',
        choices: {'zh': (_) => '简体中文', 'en': (_) => 'English'},
      ),
      SettingsOption(
        id: videoResolutionPreference,
        title: (context) => localized(context, '视频分辨率', 'Video resolution'),
        defaultValue: VideoResolution.p720.value,
        choices: {
          for (final resolution in VideoResolution.values)
            resolution.value: (_) => resolution.value,
        },
      ),
      SettingsOption(
        id: videoFrameRatePreference,
        title: (context) => localized(context, '视频帧率', 'Video frame rate'),
        defaultValue: VideoFrameRate.fps25.value,
        choices: {
          for (final frameRate in VideoFrameRate.values)
            frameRate.value: (_) => frameRate.label,
        },
      ),
      SettingsOption(
        id: videoFitPreference,
        title: (context) => localized(context, '画面比例', 'Video framing'),
        defaultValue: 'contain',
        choices: {
          'contain': (context) => localized(context, '完整显示', 'Show full frame'),
          'cover': (context) => localized(context, '铺满画面', 'Fill video area'),
        },
      ),
      SettingsOption(
        id: videoDetectionPreference,
        title: (context) => localized(context, '识别模式', 'Detection mode'),
        defaultValue: 'none',
        choices: {
          'none': (context) => localized(context, '无', 'None'),
          'objects': (context) =>
              localized(context, '目标检测', 'Object detection'),
          'pose': (context) => localized(context, '人体关键点', 'Human pose'),
        },
      ),
      SettingsOption(
        id: videoDetectionClassesPreference,
        title: (context) => localized(context, '画框范围', 'Show boxes for'),
        defaultValue: 'all',
        choices: {
          'person': (context) => localized(context, '人', 'People'),
          'all': (context) => localized(context, '全部', 'All classes'),
        },
      ),
      SettingsOption(
        id: videoLatencyPreference,
        title: (context) => localized(context, '显示视频延迟', 'Show video latency'),
        defaultValue: 'off',
        choices: {
          'off': (context) => localized(context, '关闭', 'Off'),
          'on': (context) => localized(context, '开启', 'On'),
        },
      ),
      if (VehicleNotifications.supported)
        SettingsOption(
          id: vehicleOnlineNotificationPreference,
          title: (context) => localized(context, '小车上线', 'Vehicle online'),
          defaultValue: 'on',
          choices: {
            'on': (context) => localized(context, '开启', 'On'),
            'off': (context) => localized(context, '关闭', 'Off'),
          },
        ),
      if (kIsWeb)
        SettingsOption(
          id: wideWebThemePreference,
          segmented: true,
          title: (context) => localized(context, '宽屏主题', 'Wide-screen theme'),
          defaultValue: const bool.fromEnvironment('XY_CAR_CCY_DEFAULT')
              ? 'ccy'
              : 'classic',
          choices: {
            'classic': (context) => localized(context, '经典', 'Classic'),
            'ccy': (_) => 'CCY',
          },
        ),
    ];
    final settingsOptions = Map<String, SettingsOption>.unmodifiable({
      for (final option in options) option.id: option,
    });
    final settings = SettingsModule(
      store: _PreferenceStore(storage),
      options: settingsOptions.values,
    );
    final gateway = StationIdentityGateway(
      useLiveAccountService && !isBoardWeb
          ? AccountSession.connect(
              AppJsonClient.parseOrigin(
                kIsWeb
                    ? Uri.base.origin
                    : storage.getString(accountOriginPreference) ??
                          xyCarServiceOrigin,
              ),
            )
          : LocalStationService(
              storage,
              offline: isBoardWeb,
            ).connect(browser: kIsWeb),
      storage,
    );
    StationAssistant? pendingAssistant;
    final identity = IdentityController(
      gateway: gateway,
      requestTimeout: const Duration(seconds: 40),
      beforeSessionChange: () async =>
          await pendingAssistant?.prepareAccountChange(),
    );
    final savedLogins = IdentityLoginHistory(
      appId: xyCarAppId,
      preferences: storage,
      serviceScope: () {
        if (!useLiveAccountService) return 'preview';
        return kIsWeb
            ? Uri.base.origin
            : AppJsonClient.parseOrigin(
                storage.getString(accountOriginPreference) ??
                    xyCarServiceOrigin,
              ).origin;
      },
    );
    final data = StationDataClient(
      () => identity.isVerified ? gateway.session : null,
    );
    final build = int.tryParse(installed.buildNumber) ?? 1;
    final source = StationUpdates.forPlatform(
      installed.version,
      build,
      client: updateClient,
      apkInstaller: apkInstaller,
    );
    void navigateToUpdate(BuildContext context) =>
        StationNavigation.of(context).show(StationLocation.update);

    final updates = source == null
        ? UpdateModule.versionOnly(
            installedVersion: InstalledAppVersion(
              appId: xyCarReleaseId,
              versionName: installed.version,
              buildNumber: build,
              platform: kIsWeb ? 'web' : defaultTargetPlatform.name,
              architecture: 'any',
            ),
            navigateToUpdate: navigateToUpdate,
          )
        : UpdateModule(
            repository: source.repository,
            installUpdate: source.canInstallApk ? source.installApk : null,
            navigateToUpdate: navigateToUpdate,
          );

    final assistant = StationAssistant(
      useAccountService: useLiveAccountService && !isBoardWeb,
      historyPreferences: storage,
      transport: assistantClient,
      servicePreferences: await AiServicePreferences.restore(
        webStorage: kIsWeb ? storage : null,
      ),
      readAccount: () {
        if (!identity.isVerified || identity.user == null) return null;
        return (session: gateway.session, userId: identity.user!.id);
      },
      readHistoryAccount: () {
        final user = identity.user;
        if (user == null ||
            (!identity.isVerified &&
                identity.phase != IdentityStatus.offlineCached)) {
          return null;
        }
        return (session: gateway.session, userId: user.id);
      },
    );
    pendingAssistant = assistant;
    try {
      final lifecycle = await ModuleLifecycle.start([settings, updates]);
      return StationModules._(
        settings,
        settingsOptions,
        identity,
        gateway,
        savedLogins,
        data,
        updates,
        lifecycle,
        storage,
        source,
        VehicleDirectory(
          kIsWeb ? Uri.parse(Uri.base.origin) : Uri.parse(xyCarVehicleOrigin),
          // The loopback preview proxies HTTP only. Use the NAS for WSS.
          relayOrigin: kIsWeb &&
                  const bool.fromEnvironment('XY_CAR_PREVIEW_RELAY') &&
                  const {'localhost', '127.0.0.1', '::1'}.contains(Uri.base.host)
              ? Uri.parse(xyCarVehicleOrigin)
              : null,
          client: vehicleDiscoveryClient,
        ),
        assistant,
      );
    } catch (_) {
      await assistant.close();
      identity.dispose();
      await gateway.dispose();
      await source?.close();
      rethrow;
    }
  }

  bool get canConfigureAccount => !kIsWeb && useLiveAccountService;
  String get accountOrigin =>
      _preferences.getString(accountOriginPreference) ?? xyCarServiceOrigin;

  Future<void> configureAccount(String input) async {
    if (!canConfigureAccount ||
        identity.busy ||
        identity.user != null ||
        identity.state.localCleanupRequired) {
      throw StateError('Sign out before changing the service.');
    }
    final origin = AppJsonClient.parseOrigin(input);
    if (!await _preferences.setString(accountOriginPreference, origin.origin)) {
      throw StateError('Could not save the service address.');
    }
    gateway.selectSession(AccountSession.connect(origin));
    await identity.restore();
  }

  Future<void> checkStartupUpdate(BuildContext context) async {
    final source = updateSource;
    if (source == null || !source.canInstallApk) return;
    final locale = Localizations.localeOf(context);
    await updates.checkOnStartup(
      context,
      skipStore: StationUpdateSkipStore(_preferences),
      transferUpdates: source.transfers.map(
        (state) => source.feedback(state, locale),
      ),
    );
  }

  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    identity.dispose();
    data.reset();
    vehicleDirectory.close();
    try {
      await lifecycle.dispose();
    } finally {
      try {
        await assistant.close();
      } finally {
        try {
          await updateSource?.close();
        } finally {
          await gateway.dispose();
        }
      }
    }
  }
}

final class _PreferenceStore implements SettingsPreferenceStore {
  const _PreferenceStore(this._preferences);

  final SharedPreferences _preferences;
  static const _key = 'xy_car_app.settings';

  @override
  Future<Map<String, String>> read() async {
    final value = _preferences.getString(_key);
    if (value == null) return {};
    final Object? json;
    try {
      json = jsonDecode(value);
    } on FormatException {
      return {};
    }
    if (json is! Map<String, dynamic>) return {};
    final preferences = {
      for (final item in json.entries)
        if (item.value is String) item.key: item.value as String,
    };
    final previousResolution = preferences.remove('station.videoProfile');
    final previousFrameRate = switch (previousResolution) {
      '480p' => VideoFrameRate.fps15,
      '720p' => VideoFrameRate.fps25,
      '1080p' => VideoFrameRate.fps30,
      _ => null,
    };
    if (previousFrameRate != null) {
      preferences.putIfAbsent(
        videoResolutionPreference,
        () => previousResolution!,
      );
      preferences.putIfAbsent(
        videoFrameRatePreference,
        () => previousFrameRate.value,
      );
      await write(preferences);
    }
    return preferences;
  }

  @override
  Future<void> write(Map<String, String> values) async {
    if (!await _preferences.setString(_key, jsonEncode(values))) {
      throw StateError('Could not save preferences.');
    }
  }
}
