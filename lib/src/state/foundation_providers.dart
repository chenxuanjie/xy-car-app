import 'dart:async';

import 'package:app_identity/app_identity.dart';
import 'package:app_settings/app_settings.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart' show Locale;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app_modules.dart';
import '../station/station_assistant.dart';
import '../station/station_data.dart';
import '../station/station_vehicles.dart';
import '../station/vehicle_discovery.dart';
import '../station/vehicle_notifications.dart';
import '../video/object_detections.dart';
import '../video/video_framing.dart';
import '../video/video_profile.dart';

/// Disables Riverpod 3's default exponential-backoff auto-retry at the root
/// [ProviderScope]. Providers that perform retryable network work can opt into
/// a dedicated `retry` policy explicitly.
Duration? noProviderRetry(int retryCount, Object error) => null;

/// Root composition container injected at `ProviderScope(overrides: [...])`.
final stationModulesProvider = Provider<StationModules>(
  (ref) => throw UnimplementedError(
    'stationModulesProvider must be overridden in ProviderScope.',
  ),
);

/// Thin accessors into [StationModules] so individual dependencies can be
/// overridden in isolated unit and widget tests.
final settingsPreferencesProvider = Provider<SettingsPreferences>(
  (ref) => ref.watch(stationModulesProvider).settings.preferences,
);

final identityControllerProvider = Provider<IdentityController>(
  (ref) => ref.watch(stationModulesProvider).identity,
);

final stationDataClientProvider = Provider<StationDataClient>(
  (ref) => ref.watch(stationModulesProvider).data,
);

final stationAssistantProvider = Provider<StationAssistant>(
  (ref) => ref.watch(stationModulesProvider).assistant,
);

final vehicleDirectoryProvider = Provider<VehicleDirectory>(
  (ref) => ref.watch(stationModulesProvider).vehicleDirectory,
);

final savedVehiclesProvider = Provider<SavedVehicles>(
  (ref) => ref.watch(stationModulesProvider).savedVehicles,
);

/// Bridges `app_settings`'s [SettingsPreferences] (sync initial values + change
/// stream) into a synchronous Riverpod notifier so frame-1 builds never flash
/// a loading state.
final preferencesValuesProvider =
    NotifierProvider<PreferencesValuesNotifier, Map<String, String>>(
      PreferencesValuesNotifier.new,
    );

class PreferencesValuesNotifier extends Notifier<Map<String, String>> {
  @override
  Map<String, String> build() {
    final preferences = ref.watch(settingsPreferencesProvider);
    var disposed = false;
    final subscription = preferences.changes.listen((values) {
      if (!disposed) state = Map<String, String>.unmodifiable(values);
    });
    ref.onDispose(() {
      disposed = true;
      unawaited(subscription.cancel());
    });
    return Map<String, String>.unmodifiable(preferences.values);
  }
}

/// Fine-grained preference selector: rebuilds dependents only when [key]
/// changes value.
final preferenceProvider = Provider.family<String?, String>(
  (ref, key) =>
      ref.watch(preferencesValuesProvider.select((values) => values[key])),
);

final localeProvider = Provider<Locale>((ref) {
  final code = ref.watch(preferenceProvider(languagePreference)) ?? 'zh';
  return Locale(code);
});

final ccyThemeSelectedProvider = Provider<bool>(
  (ref) => ref.watch(preferenceProvider(wideWebThemePreference)) == 'ccy',
);

final vehicleOnlineNotificationEnabledProvider = Provider<bool>(
  (ref) =>
      ref.watch(preferenceProvider(vehicleOnlineNotificationPreference)) ==
      'on',
);

typedef StationVideoConfig = ({
  VideoProfile profile,
  bool showLatency,
  VisionMode visionMode,
  bool onlyPeople,
  VideoFit fit,
});

final videoConfigProvider = Provider<StationVideoConfig>((ref) {
  final resolution =
      ref.watch(preferenceProvider(videoResolutionPreference)) ??
      VideoResolution.p720.value;
  final frameRate =
      ref.watch(preferenceProvider(videoFrameRatePreference)) ??
      VideoFrameRate.fps25.value;
  final showLatency =
      kIsWeb && ref.watch(preferenceProvider(videoLatencyPreference)) == 'on';
  final detection =
      ref.watch(preferenceProvider(videoDetectionPreference)) ??
      VisionMode.none.name;
  final onlyPeople =
      ref.watch(preferenceProvider(videoDetectionClassesPreference)) ==
      'person';
  final fit =
      ref.watch(preferenceProvider(videoFitPreference)) ??
      VideoFit.contain.name;

  return (
    profile: VideoProfile(
      resolution: VideoResolution.fromPreference(resolution),
      frameRate: VideoFrameRate.fromPreference(frameRate),
    ),
    showLatency: showLatency,
    visionMode: VisionMode.values.byName(detection),
    onlyPeople: onlyPeople,
    fit: VideoFit.values.byName(fit),
  );
});

/// Immutable snapshot bridged from `app_identity`'s [IdentityController].
///
/// While [phase] is [IdentityStatus.restoring], [verifiedUserId] and
/// [historyUserId] keep their previous settled values so transient restores
/// never spuriously clear account missions or reset the assistant workspace.
typedef AccountSnapshot = ({
  IdentityStatus phase,
  bool isVerified,
  String? verifiedUserId,
  String? historyUserId,
});

final accountSnapshotProvider =
    NotifierProvider<AccountSnapshotNotifier, AccountSnapshot>(
      AccountSnapshotNotifier.new,
    );

class AccountSnapshotNotifier extends Notifier<AccountSnapshot> {
  @override
  AccountSnapshot build() {
    final identity = ref.watch(identityControllerProvider);
    var disposed = false;
    var current = _snapshot(identity, previous: null);
    void sync() {
      if (disposed) return;
      final next = _snapshot(identity, previous: current);
      current = next;
      state = next;
    }

    identity.addListener(sync);
    ref.onDispose(() {
      disposed = true;
      identity.removeListener(sync);
    });
    return current;
  }

  static AccountSnapshot _snapshot(
    IdentityController identity, {
    required AccountSnapshot? previous,
  }) {
    if (identity.phase == IdentityStatus.restoring) {
      return (
        phase: identity.phase,
        isVerified: identity.isVerified,
        verifiedUserId: previous?.verifiedUserId,
        historyUserId: previous?.historyUserId,
      );
    }
    final verified = identity.isVerified ? identity.user?.id : null;
    final history = identity.phase == IdentityStatus.offlineCached
        ? identity.user?.id
        : verified;
    return (
      phase: identity.phase,
      isVerified: identity.isVerified,
      verifiedUserId: verified,
      historyUserId: history,
    );
  }
}

final verifiedAccountIdProvider = Provider<String?>(
  (ref) => ref.watch(
    accountSnapshotProvider.select((snapshot) => snapshot.verifiedUserId),
  ),
);

typedef AssistantAccountScope = ({
  String? verifiedUserId,
  String? historyUserId,
});

final assistantAccountScopeProvider = Provider<AssistantAccountScope>(
  (ref) => ref.watch(
    accountSnapshotProvider.select(
      (snapshot) => (
        verifiedUserId: snapshot.verifiedUserId,
        historyUserId: snapshot.historyUserId,
      ),
    ),
  ),
);
