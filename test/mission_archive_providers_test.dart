import 'dart:async';
import 'dart:convert';

import 'package:app_client/app_client.dart';
import 'package:app_settings/app_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xy_car_app/src/account/account_session.dart';
import 'package:xy_car_app/src/app_modules.dart';
import 'package:xy_car_app/src/ccy/data/transport.dart';
import 'package:xy_car_app/src/state/foundation_providers.dart';
import 'package:xy_car_app/src/state/mission_archive_providers.dart';
import 'package:xy_car_app/src/state/station_providers.dart';
import 'package:xy_car_app/src/station/station_data.dart';
import 'package:xy_car_app/src/station/vehicle_discovery.dart';
import 'package:xy_car_app/src/video/object_detections.dart';
import 'package:xy_car_app/src/video/video_framing.dart';
import 'package:xy_car_app/src/video/video_profile.dart';
import 'package:xy_car_app/src/video/video_settings.dart';
import 'package:xy_car_app/src/video/vision_detection_settings.dart';

void main() {
  final archive = missionArchiveProvider(0);
  test(
    'old account pages, reads and saves cannot reach the next archive',
    () async {
      for (final action in ['page', 'read', 'save']) {
        final gate = Completer<http.Response>();
        var generation = 0;
        final session = await _verifiedSession((request) async {
          if (request.url.path.endsWith('/missions') &&
              !request.url.queryParameters.containsKey('after')) {
            return _jsonResponse({
              'names': ['account-$generation'],
              'next': 'more',
            });
          }
          return gate.future;
        });
        addTearDown(session.dispose);
        final container = ProviderContainer.test(
          retry: noProviderRetry,
          overrides: [
            missionAccountGenerationProvider.overrideWith((ref) => generation),
            stationDataClientProvider.overrideWithValue(
              StationDataClient(() => session),
            ),
          ],
        );
        container.listen(archive, (_, _) {});
        expect((await container.read(archive.future)).names, ['account-0']);
        final old = container.read(archive.notifier);
        final pending = switch (action) {
          'page' => old.loadMore().then<StationMission?>((_) => null),
          'read' => old.readMission('account-0'),
          _ => old.saveMission((name: 'account-0', waypoints: const [])),
        };
        await pumpEventQueue();
        generation++;
        container.invalidate(missionAccountGenerationProvider);
        expect((await container.read(archive.future)).names, isEmpty);
        final next = missionArchiveProvider(generation);
        container.listen(next, (_, _) {});
        expect((await container.read(next.future)).names, ['account-1']);
        gate.complete(
          _jsonResponse({
            'names': ['late'],
            'next': null,
            'mission': {'name': 'late', 'waypoints': []},
          }),
        );
        expect(await pending, isNull);
        expect(container.read(archive).requireValue.names, isEmpty);
        expect(container.read(next).requireValue.names, ['account-1']);
        expect(await old.readMission('late'), isNull);
      }
    },
  );

  test(
    'MissionArchiveNotifier paginates, reads, and preserves loaded list on save failure',
    () async {
      var failSave = true;
      final session = await _verifiedSession((request) async {
        final resource = request.url.path.split('/').last;
        if (resource == 'missions') {
          final after = request.url.queryParameters['after'];
          if (after == null) {
            return _jsonResponse({
              'names': ['route-a'],
              'next': 'cursor-1',
            });
          }
          expect(after, 'cursor-1');
          return _jsonResponse({
            'names': ['route-b'],
            'next': null,
          });
        }
        if (resource == 'mission' && request.method == 'GET') {
          expect(request.url.queryParameters['name'], 'route-b');
          return _jsonResponse({
            'mission': {
              'name': 'route-b',
              'waypoints': [
                {'x': 0.25, 'y': 0.75},
              ],
            },
          });
        }
        if (resource == 'mission' && request.method == 'POST') {
          if (failSave) {
            return http.Response('{"detail":"unavailable"}', 503);
          }
          return _jsonResponse({
            'mission': {
              'name': 'route-c',
              'waypoints': [
                {'x': 0.5, 'y': 0.5},
              ],
            },
          });
        }
        return http.Response('not found', 404);
      });
      addTearDown(session.dispose);

      final container = ProviderContainer.test(
        retry: noProviderRetry,
        overrides: [
          missionAccountGenerationProvider.overrideWithValue(0),
          stationDataClientProvider.overrideWithValue(
            StationDataClient(() => session),
          ),
        ],
      );
      // Keep the autoDispose provider alive across async steps.
      final sub = container.listen(archive, (_, _) {});
      addTearDown(sub.close);

      final initial = await container.read(archive.future);
      expect(initial.listed, isTrue);
      expect(initial.names, ['route-a']);
      expect(initial.nextCursor, 'cursor-1');

      await container.read(archive.notifier).loadMore();
      final afterMore = container.read(archive).requireValue;
      expect(afterMore.names, ['route-a', 'route-b']);
      expect(afterMore.nextCursor, isNull);

      final loaded = await container
          .read(archive.notifier)
          .readMission('route-b');
      expect(loaded?.name, 'route-b');
      expect(loaded?.waypoints, const [Offset(0.25, 0.75)]);

      // Failed save keeps loaded list intact and records actionError.
      final failed = await container.read(archive.notifier).saveMission((
        name: 'route-c',
        waypoints: const [Offset(0.5, 0.5)],
      ));
      expect(failed, isNull);
      final afterFailedSave = container.read(archive).requireValue;
      expect(afterFailedSave.names, ['route-a', 'route-b']);
      expect(afterFailedSave.saving, isFalse);
      expect(afterFailedSave.actionError, isA<AppClientFailure>());

      // Retry succeeds and clears actionError.
      failSave = false;
      final saved = await container.read(archive.notifier).saveMission((
        name: 'route-c',
        waypoints: const [Offset(0.5, 0.5)],
      ));
      expect(saved?.name, 'route-c');
      final afterSuccess = container.read(archive).requireValue;
      expect(afterSuccess.saving, isFalse);
      expect(afterSuccess.actionError, isNull);
    },
  );

  test(
    'MissionArchiveNotifier recovers via reload and guards autoDispose mid-flight saves',
    () async {
      var listFailures = 1;
      final saveGate = Completer<http.Response>();
      final session = await _verifiedSession((request) async {
        final resource = request.url.path.split('/').last;
        if (resource == 'missions') {
          if (listFailures > 0) {
            listFailures--;
            return http.Response('{"detail":"offline"}', 503);
          }
          return _jsonResponse({
            'names': ['recovered'],
            'next': null,
          });
        }
        if (resource == 'mission' && request.method == 'POST') {
          return saveGate.future;
        }
        return http.Response('not found', 404);
      });
      addTearDown(session.dispose);

      final container = ProviderContainer.test(
        retry: noProviderRetry,
        overrides: [
          missionAccountGenerationProvider.overrideWithValue(0),
          stationDataClientProvider.overrideWithValue(
            StationDataClient(() => session),
          ),
        ],
      );
      final sub = container.listen(archive, (_, _) {});

      await expectLater(
        container.read(archive.future),
        throwsA(isA<AppClientFailure>()),
      );
      expect(container.read(archive).hasError, isTrue);

      container.read(archive.notifier).reload();
      final recovered = await container.read(archive.future);
      expect(recovered.names, ['recovered']);

      // Start a save, dispose the autoDispose provider mid-flight, then finish.
      final pendingSave = container.read(archive.notifier).saveMission((
        name: 'late',
        waypoints: const [Offset(0.1, 0.2)],
      ));
      await pumpEventQueue();
      sub.close();
      await pumpEventQueue();

      saveGate.complete(
        _jsonResponse({
          'mission': {
            'name': 'late',
            'waypoints': [
              {'x': 0.1, 'y': 0.2},
            ],
          },
        }),
      );
      expect(await pendingSave, isNull);
    },
  );

  testWidgets(
    'CameraVideoSettings and VisionDetectionSettings work in isolation via ProviderScope',
    (tester) async {
      final preferences = await _createPreferences();
      addTearDown(preferences.close);

      late _FakeTransport transport;
      await tester.pumpWidget(
        ProviderScope(
          retry: noProviderRetry,
          overrides: [
            settingsPreferencesProvider.overrideWithValue(preferences),
            vehicleTransportFactoryProvider.overrideWithValue(() {
              transport = _FakeTransport();
              return transport;
            }),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: Column(
                  children: [CameraVideoSettings(), VisionDetectionSettings()],
                ),
              ),
            ),
          ),
        ),
      );

      final container = ProviderScope.containerOf(
        tester.element(find.byType(CameraVideoSettings)),
      );
      final store = container.read(vehicleStoreProvider);
      await store.connectVehicle(
        VehicleSelection(
          vehicleId: 'car-1',
          routes: [
            (route: VehicleRoute.lan, endpoint: Uri.parse('ws://10.0.0.2/ws')),
          ],
        ),
      );
      transport.replyPong(vehicleId: 'car-1');
      transport.emitFrame({
        'v': 1,
        'type': 'device.status',
        'vehicle_id': 'car-1',
        'payload': {'capture_mode': '1080p'},
      });
      await tester.pump();

      expect(find.text('1920×1080 / 30 fps'), findsOneWidget);
      final detectionDropdown = find.byKey(
        const ValueKey(videoDetectionPreference),
      );
      expect(
        tester.widget<DropdownButton<String>>(detectionDropdown).onChanged,
        isNotNull,
      );

      // Switch to 480p capture mode: vision detection immediately disables.
      transport.emitFrame({
        'v': 1,
        'type': 'device.status',
        'vehicle_id': 'car-1',
        'payload': {'capture_mode': '480p'},
      });
      await tester.pump();

      expect(find.text('640×480 / 30 fps'), findsOneWidget);
      expect(
        tester.widget<DropdownButton<String>>(detectionDropdown).onChanged,
        isNull,
      );
      expect(find.byTooltip('Available in 1080p and 720p'), findsWidgets);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );
}

Future<AccountSession> _verifiedSession(
  Future<http.Response> Function(http.Request request) handler,
) async {
  SharedPreferences.setMockInitialValues({});
  final origin = Uri.https('mission-archive-test.invalid');
  final claims = base64Url.encode(
    utf8.encode(
      jsonEncode({
        'sub': 'test-user',
        'app_id': 'xy_car_app',
        'exp': DateTime.now().millisecondsSinceEpoch ~/ 1000 + 300,
      }),
    ),
  );
  final session = AccountSession(
    ServiceSession(
      AppJsonClient(
        origin,
        applicationId: 'xy_car_app',
        client: MockClient((request) async {
          final resource = request.url.path.split('/').last;
          if (resource == 'bootstrap') {
            return _jsonResponse({
              'csrf_token': 'fixture',
              'authenticated': true,
            });
          }
          if (resource == 'restore') {
            return _jsonResponse({
              'app_id': 'xy_car_app',
              'user_id': 'test-user',
              'access_token': 'fixture.$claims.fixture',
            });
          }
          return handler(request);
        }),
      ),
      browser: true,
    ),
    nativeStore: null,
    preferences: SharedPreferences.getInstance,
  );
  await session.restore();
  return session;
}

http.Response _jsonResponse(Map<String, Object?> body) => http.Response(
  jsonEncode(body),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Future<SettingsPreferences> _createPreferences() async {
  final preferences = SettingsPreferences(_MemoryPreferenceStore(), [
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
