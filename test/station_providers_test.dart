import 'dart:async';
import 'dart:convert';

import 'package:app_identity/app_identity.dart';
import 'package:app_settings/app_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xy_car_app/src/app_modules.dart';
import 'package:xy_car_app/src/ccy/data/store.dart';
import 'package:xy_car_app/src/ccy/data/transport.dart';
import 'package:xy_car_app/src/state/foundation_providers.dart';
import 'package:xy_car_app/src/state/station_providers.dart';
import 'package:xy_car_app/src/station/station_data.dart';
import 'package:xy_car_app/src/station/vehicle_discovery.dart';
import 'package:xy_car_app/src/station/vehicle_notifications.dart';
import 'package:xy_car_app/src/video/object_detections.dart';
import 'package:xy_car_app/src/video/video_framing.dart';
import 'package:xy_car_app/src/video/video_profile.dart';

void main() {
  test(
    'preferences bridge delivers sync initial values and suppresses unrelated rebuilds',
    () async {
      final preferences = await _createPreferences();
      addTearDown(preferences.close);

      final container = ProviderContainer.test(
        retry: noProviderRetry,
        overrides: [settingsPreferencesProvider.overrideWithValue(preferences)],
      );

      expect(container.read(localeProvider), const Locale('zh'));
      expect(container.read(ccyThemeSelectedProvider), isFalse);
      final initialVideo = container.read(videoConfigProvider);
      expect(
        initialVideo.profile,
        const VideoProfile(
          resolution: VideoResolution.p720,
          frameRate: VideoFrameRate.fps25,
        ),
      );
      expect(initialVideo.fit, VideoFit.contain);
      expect(initialVideo.visionMode, VisionMode.none);

      var localeUpdates = 0;
      var ccyUpdates = 0;
      var videoUpdates = 0;
      container.listen(localeProvider, (_, _) => localeUpdates++);
      container.listen(ccyThemeSelectedProvider, (_, _) => ccyUpdates++);
      container.listen(videoConfigProvider, (_, _) => videoUpdates++);

      await preferences.update(videoFitPreference, VideoFit.cover.name);
      await pumpEventQueue();

      expect(videoUpdates, 1);
      expect(localeUpdates, 0);
      expect(ccyUpdates, 0);
      expect(container.read(videoConfigProvider).fit, VideoFit.cover);

      await preferences.update(languagePreference, 'en');
      await pumpEventQueue();

      expect(localeUpdates, 1);
      expect(videoUpdates, 1);
      expect(ccyUpdates, 0);
      expect(container.read(localeProvider), const Locale('en'));

      await preferences.update(wideWebThemePreference, 'ccy');
      await pumpEventQueue();

      expect(ccyUpdates, 1);
      expect(localeUpdates, 1);
      expect(videoUpdates, 1);
      expect(container.read(ccyThemeSelectedProvider), isTrue);
    },
  );

  test(
    'account snapshot preserves settled identity while restoring and cascades mission resets',
    () async {
      final gateway = _FakeIdentityGateway();
      final identity = IdentityController(gateway: gateway);
      addTearDown(() async {
        identity.dispose();
        await gateway.dispose();
      });

      final container = ProviderContainer.test(
        retry: noProviderRetry,
        overrides: [
          identityControllerProvider.overrideWithValue(identity),
          stationDataClientProvider.overrideWithValue(
            StationDataClient(() => null),
          ),
        ],
      );

      // Keep mission and assistant scope observed as in the live app.
      final assistantScopes = <AssistantAccountScope>[];
      container.listen(
        assistantAccountScopeProvider,
        (_, next) => assistantScopes.add(next),
      );

      // Local offline waypoints must survive signing in.
      container
          .read(stationMissionProvider.notifier)
          .addWaypoint(const Offset(10, 20));
      expect(container.read(stationMissionProvider).waypoints, const [
        Offset(10, 20),
      ]);
      expect(container.read(stationMissionProvider).accountGeneration, 0);

      gateway.nextSignInUser = const IdentityUser(id: 'user-1');
      await identity.signIn(account: 'demo', password: 'demo');

      expect(container.read(verifiedAccountIdProvider), 'user-1');
      final afterSignIn = container.read(stationMissionProvider);
      expect(afterSignIn.accountGeneration, 1);
      expect(afterSignIn.fromAccount, isFalse);
      expect(afterSignIn.waypoints, const [Offset(10, 20)]);

      // Stale dialog generation is rejected; matching generation is applied.
      expect(
        container.read(stationMissionProvider.notifier).applyAccountMission((
          name: 'stale',
          waypoints: const [Offset(9, 9)],
        ), expectedGeneration: 0),
        isFalse,
      );
      expect(
        container.read(stationMissionProvider.notifier).applyAccountMission((
          name: 'patrol',
          waypoints: const [Offset(1, 2)],
        ), expectedGeneration: 1),
        isTrue,
      );
      expect(container.read(stationMissionProvider).name, 'patrol');
      expect(container.read(stationMissionProvider).fromAccount, isTrue);

      // Transient restoring updates phase without clearing the active mission.
      final verifyCompleter = Completer<IdentityUser?>();
      gateway.verifyHandler = () => verifyCompleter.future;
      final restoring = identity.restore();
      await pumpEventQueue();

      expect(
        container.read(accountSnapshotProvider).phase,
        IdentityStatus.restoring,
      );
      expect(container.read(verifiedAccountIdProvider), 'user-1');
      expect(container.read(stationMissionProvider).name, 'patrol');
      expect(container.read(stationMissionProvider).accountGeneration, 1);

      verifyCompleter.complete(const IdentityUser(id: 'user-1'));
      await restoring;
      expect(container.read(stationMissionProvider).name, 'patrol');
      expect(container.read(stationMissionProvider).accountGeneration, 1);

      // Signing out bumps generation and clears account-loaded mission.
      await identity.signOut();
      expect(container.read(verifiedAccountIdProvider), isNull);
      final afterSignOut = container.read(stationMissionProvider);
      expect(afterSignOut.accountGeneration, 2);
      expect(afterSignOut.fromAccount, isFalse);
      expect(afterSignOut.name, isEmpty);
      expect(afterSignOut.waypoints, isEmpty);

      // Offline-cached restore updates assistant history scope without setting
      // a verified account.
      gateway.cachedUser = const IdentityUser(id: 'user-2');
      gateway.verifyHandler = () async =>
          throw const IdentityFailure(IdentityFailureCode.network);
      await identity.restore();
      await pumpEventQueue();
      final offline = container.read(accountSnapshotProvider);
      expect(offline.phase, IdentityStatus.offlineCached);
      expect(offline.verifiedUserId, isNull);
      expect(offline.historyUserId, 'user-2');
      expect(assistantScopes.last, (
        verifiedUserId: null,
        historyUserId: 'user-2',
      ));
    },
  );

  test(
    'store slices deduplicate unrelated telemetry frames and video zoom resets reactively',
    () async {
      final preferences = await _createPreferences();
      addTearDown(preferences.close);

      late _FakeTransport transport;
      final container = ProviderContainer.test(
        retry: noProviderRetry,
        overrides: [
          settingsPreferencesProvider.overrideWithValue(preferences),
          vehicleTransportFactoryProvider.overrideWithValue(() {
            transport = _FakeTransport();
            return transport;
          }),
        ],
      );

      var temperatureUpdates = 0;
      var captureModeUpdates = 0;
      container.listen(deviceTemperatureProvider, (_, _) {
        temperatureUpdates++;
      });
      container.listen(cameraCaptureModeProvider, (_, _) {
        captureModeUpdates++;
      });

      final store = container.read(vehicleStoreProvider);
      final zoom = container.read(videoZoomProvider);

      final selection = VehicleSelection(
        vehicleId: 'car-1',
        routes: [
          (route: VehicleRoute.lan, endpoint: Uri.parse('ws://10.0.0.2/ws')),
        ],
      );
      await store.connectVehicle(selection);
      transport.replyPong(vehicleId: 'car-1');
      await pumpEventQueue();

      final status = container.read(vehicleLinkStatusProvider);
      expect(status.link, Link.connected);
      expect(status.activeRoute, VehicleRoute.lan);
      expect(status.rttMs, isNotNull);

      transport.emitFrame({
        'v': 1,
        'type': 'device.status',
        'vehicle_id': 'car-1',
        'payload': {'temperature_c': 42.5, 'capture_mode': '480p'},
      });
      await pumpEventQueue();

      expect(container.read(deviceTemperatureProvider), 42.5);
      expect(container.read(cameraCaptureModeProvider), CameraCaptureMode.vga);
      expect(temperatureUpdates, 1);
      expect(captureModeUpdates, 1);

      // Unrelated telemetry notifications must not re-notify temperature or
      // camera capture mode listeners.
      for (var seq = 1; seq <= 3; seq++) {
        transport.emitFrame({
          'v': 1,
          'type': 'telemetry',
          'topic': 'motion/state',
          'seq': seq,
          'vehicle_id': 'car-1',
          'payload': {
            'v': seq * 0.1,
            'w': 0.0,
            'estop': false,
            'rpm': [0, 0],
          },
        });
      }
      await pumpEventQueue();

      expect(temperatureUpdates, 1);
      expect(captureModeUpdates, 1);

      // Zoom resets automatically when video fit changes.
      zoom.adjust(
        video: const Size(1280, 720),
        viewport: const Size(640, 360),
        fit: VideoFit.contain,
        anchor: const Offset(320, 180),
        factor: 2.0,
      );
      expect(zoom.isZoomed, isTrue);

      await preferences.update(videoFitPreference, VideoFit.cover.name);
      await pumpEventQueue();
      expect(zoom.isZoomed, isFalse);

      // Zoom also resets automatically when selecting another vehicle.
      zoom.adjust(
        video: const Size(1280, 720),
        viewport: const Size(640, 360),
        fit: VideoFit.cover,
        anchor: const Offset(320, 180),
        factor: 2.0,
      );
      expect(zoom.isZoomed, isTrue);

      await store.connectVehicle(
        VehicleSelection(
          vehicleId: 'car-2',
          routes: [
            (route: VehicleRoute.lan, endpoint: Uri.parse('ws://10.0.0.3/ws')),
          ],
        ),
      );
      await pumpEventQueue();
      expect(zoom.isZoomed, isFalse);
    },
  );

  testWidgets(
    'ProviderScope overrides allow isolated widget tests without StationModules',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          retry: noProviderRetry,
          overrides: [
            localeProvider.overrideWithValue(const Locale('en')),
            deviceTemperatureProvider.overrideWith(
              _FixedTemperatureNotifier.new,
            ),
          ],
          child: const MaterialApp(home: _TemperatureProbeWidget()),
        ),
      );

      expect(find.text('en: 38.4 °C'), findsOneWidget);
    },
  );
}

final class _FixedTemperatureNotifier extends DeviceTemperatureNotifier {
  @override
  double? build() => 38.4;
}

class _TemperatureProbeWidget extends ConsumerWidget {
  const _TemperatureProbeWidget();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locale = ref.watch(localeProvider);
    final temp = ref.watch(deviceTemperatureProvider);
    return Scaffold(
      body: Text('${locale.languageCode}: ${formatDeviceTemperature(temp)}'),
    );
  }
}

Future<SettingsPreferences> _createPreferences() async {
  final preferences = SettingsPreferences(_MemoryPreferenceStore(), [
    SettingsField(
      id: languagePreference,
      defaultValue: 'zh',
      choices: const ['zh', 'en'],
    ),
    SettingsField(
      id: wideWebThemePreference,
      defaultValue: 'classic',
      choices: const ['classic', 'ccy'],
    ),
    SettingsField(
      id: videoResolutionPreference,
      defaultValue: VideoResolution.p720.value,
      choices: [for (final r in VideoResolution.values) r.value],
    ),
    SettingsField(
      id: videoFrameRatePreference,
      defaultValue: VideoFrameRate.fps25.value,
      choices: [for (final f in VideoFrameRate.values) f.value],
    ),
    SettingsField(
      id: videoFitPreference,
      defaultValue: VideoFit.contain.name,
      choices: const ['contain', 'cover'],
    ),
    SettingsField(
      id: videoLatencyPreference,
      defaultValue: 'off',
      choices: const ['off', 'on'],
    ),
    SettingsField(
      id: videoDetectionPreference,
      defaultValue: VisionMode.none.name,
      choices: const ['none', 'objects', 'pose'],
    ),
    SettingsField(
      id: videoDetectionClassesPreference,
      defaultValue: 'all',
      choices: const ['person', 'all'],
    ),
    SettingsField(
      id: vehicleOnlineNotificationPreference,
      defaultValue: 'on',
      choices: const ['on', 'off'],
    ),
  ]);
  await preferences.load();
  return preferences;
}

final class _MemoryPreferenceStore implements SettingsPreferenceStore {
  Map<String, String> _stored = {};

  @override
  Future<Map<String, String>> read() async => Map.of(_stored);

  @override
  Future<void> write(Map<String, String> values) async {
    _stored = Map.of(values);
  }
}

final class _FakeIdentityGateway
    implements IdentityGateway, IdentityVerifiedSignInGateway {
  final _changes = StreamController<IdentityEvent>.broadcast();

  @override
  IdentityUser? cachedUser;

  IdentityUser nextSignInUser = const IdentityUser(id: 'demo');
  Future<IdentityUser?> Function()? verifyHandler;

  @override
  Stream<IdentityEvent> get changes => _changes.stream;

  @override
  Future<IdentityUser> signIn({
    required String account,
    required String password,
    String? otp,
  }) async {
    cachedUser = nextSignInUser;
    return nextSignInUser;
  }

  @override
  void cancelRequests() {}

  @override
  Future<IdentityUser?> verifyCurrentUser() =>
      verifyHandler?.call() ?? Future.value(cachedUser);

  @override
  Future<void> signOut() async {
    cachedUser = null;
  }

  @override
  Future<void> dispose() async {
    await _changes.close();
  }
}

final class _FakeTransport implements Transport {
  final _frames = StreamController<String>.broadcast();
  String? _lastPingId;

  @override
  Stream<String> get stream => _frames.stream;

  @override
  Future<void> open(Uri uri) async {}

  @override
  void send(String data) {
    final decoded = jsonDecode(data) as Map<String, dynamic>;
    if (decoded['type'] == 'ping') {
      _lastPingId = decoded['id'] as String?;
    }
  }

  void replyPong({required String vehicleId}) {
    emitFrame({
      'v': 1,
      'type': 'pong',
      'id': _lastPingId,
      'vehicle_id': vehicleId,
    });
  }

  void emitFrame(Map<String, Object?> frame) {
    if (!_frames.isClosed) _frames.add(jsonEncode(frame));
  }

  @override
  Future<void> close() async {
    await _frames.close();
  }
}
