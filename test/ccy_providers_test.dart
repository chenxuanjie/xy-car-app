import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xy_car_app/src/ccy/ccy_preview.dart';
import 'package:xy_car_app/src/ccy/data/store.dart';
import 'package:xy_car_app/src/ccy/data/transport.dart';
import 'package:xy_car_app/src/ccy/ui/gen_bar.dart';
import 'package:xy_car_app/src/ccy/ui/info_window.dart';
import 'package:xy_car_app/src/ccy/ui/module_card.dart';
import 'package:xy_car_app/src/state/ccy_providers.dart';
import 'package:xy_car_app/src/state/foundation_providers.dart';
import 'package:xy_car_app/src/state/station_providers.dart';
import 'package:xy_car_app/src/station/vehicle_discovery.dart';

void main() {
  test(
    'CCY slices isolate 20Hz motion telemetry from link, temp, estop, alerts, logs, and modules',
    () async {
      final transport = _FakeCcyTransport();
      final store = Store(newTransport: () => transport);

      await store.connectVehicle(
        VehicleSelection(
          vehicleId: 'car-1',
          routes: [
            (route: VehicleRoute.lan, endpoint: Uri.parse('ws://10.0.0.2/ws')),
          ],
        ),
      );
      transport.replyPong(vehicleId: 'car-1');
      await pumpEventQueue();

      final container = ProviderContainer.test(
        retry: noProviderRetry,
        overrides: [ccyStoreProvider.overrideWithValue(store)],
      );

      var linkUpdates = 0;
      var tempUpdates = 0;
      var staleUpdates = 0;
      var motionUpdates = 0;
      var estopUpdates = 0;
      var alertsUpdates = 0;
      var genNowUpdates = 0;
      var genLogsUpdates = 0;
      var modulesUpdates = 0;

      container.listen(ccyLinkStatusProvider, (_, _) => linkUpdates++);
      container.listen(ccyDeviceTemperatureProvider, (_, _) => tempUpdates++);
      container.listen(ccyDataStaleProvider, (_, _) => staleUpdates++);
      container.listen(ccyMotionProvider, (_, _) => motionUpdates++);
      container.listen(ccyEStopStateProvider, (_, _) => estopUpdates++);
      container.listen(ccyAlertsProvider, (_, _) => alertsUpdates++);
      container.listen(ccyGenNowProvider, (_, _) => genNowUpdates++);
      container.listen(ccyGenLogsProvider, (_, _) => genLogsUpdates++);
      container.listen(ccyModulesProvider, (_, _) => modulesUpdates++);

      // Five motion frames with varying speed/RPM must NOT re-notify
      // link, temperature, estop, alerts, logs, or modules.
      for (var i = 1; i <= 5; i++) {
        transport.emitFrame({
          'v': 1,
          'type': 'telemetry',
          'topic': 'motion/state',
          'seq': i,
          'vehicle_id': 'car-1',
          'payload': {
            'v': i * 0.1,
            'w': 0.0,
            'estop': false,
            'rpm': [i * 10, i * 10, i * 10, i * 10],
          },
        });
      }
      await pumpEventQueue();

      expect(motionUpdates, 5);
      expect(staleUpdates, 1); // first telemetry frame clears dataStale
      expect(genNowUpdates, 5); // rxCount changes on every frame
      expect(linkUpdates, 0);
      expect(tempUpdates, 0);
      expect(estopUpdates, 0);
      expect(alertsUpdates, 0);
      expect(genLogsUpdates, 0);
      expect(modulesUpdates, 0);

      // Identical motion values do not re-notify ccyMotionProvider.
      transport.emitFrame({
        'v': 1,
        'type': 'telemetry',
        'topic': 'motion/state',
        'seq': 6,
        'vehicle_id': 'car-1',
        'payload': {
          'v': 0.5,
          'w': 0.0,
          'estop': false,
          'rpm': [50, 50, 50, 50],
        },
      });
      await pumpEventQueue();
      expect(motionUpdates, 5);

      // A real vehicle uses the drive latch, not the generic telemetry bit.
      transport.emitFrame({
        'v': 1,
        'type': 'telemetry',
        'topic': 'motion/state',
        'seq': 7,
        'vehicle_id': 'car-1',
        'payload': {
          'v': 0.0,
          'w': 0.0,
          'estop': true,
          'rpm': [0, 0, 0, 0],
        },
      });
      await pumpEventQueue();
      expect(estopUpdates, 0);
      store.updateDriveLatch(true);
      expect(estopUpdates, 1);
      expect(container.read(ccyEStopStateProvider).latched, isTrue);

      // Event alert notifies alerts and logs only.
      transport.emitFrame({
        'v': 1,
        'type': 'event',
        'vehicle_id': 'car-1',
        'payload': {
          'severity': 'warn',
          'code': 'LOW_BATT',
          'message': 'Battery low',
        },
      });
      await pumpEventQueue();
      expect(alertsUpdates, 1);
      expect(genLogsUpdates, 1);
      expect(modulesUpdates, 0);
      expect(tempUpdates, 0);
      expect(container.read(ccyAlertsProvider).activeCount, 1);

      // Modules telemetry notifies ccyModulesProvider without touching alerts/temp.
      transport.emitFrame({
        'v': 1,
        'type': 'telemetry',
        'topic': 'modules',
        'seq': 1,
        'vehicle_id': 'car-1',
        'payload': {
          'modules': [
            {
              'module_identity': 'imu-1',
              'module_type': 'sensor',
              'module_role': 'imu',
              'runtime': {'bind_state': 'ACTIVE', 'health': 'ok'},
            },
          ],
        },
      });
      await pumpEventQueue();
      expect(modulesUpdates, 1);
      expect(alertsUpdates, 1);
      expect(tempUpdates, 0);
      expect(container.read(ccyModulesProvider).single.identity, 'imu-1');
      final logs = store.logs;
      expect(container.read(ccyGenLogsProvider).logs, same(logs));
      expect(container.read(ccyAlertsProvider).alerts, same(store.alerts));
      expect(container.read(ccyModulesProvider), same(store.modules));
      expect(logs.clear, throwsUnsupportedError);
      expect(store.modules.clear, throwsUnsupportedError);
      expect(store.alerts.clear, throwsUnsupportedError);
      for (var i = 0; i < 250; i++) {
        store.log('EVT', 'entry $i');
      }
      store.select('imu-1');
      final full = container.read(ccyGenLogsProvider).logs;
      expect(full.length, 200);
      expect(full, isNot(same(logs)));
      for (var i = 0; i < 1000; i++) {
        store.select('imu-1');
      }
      expect(store.logs, same(full));
      expect(genLogsUpdates, 2);
      expect(modulesUpdates, 1);
      expect(alertsUpdates, 1);
    },
  );

  testWidgets(
    'CcyStoreScope switches cleanly between live and demo stores inside an outer ProviderScope',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      late _FakeCcyTransport transport;
      final liveStore = Store(newTransport: () => transport);

      Future<void> connectLive() async {
        transport = _FakeCcyTransport();
        await liveStore.connectVehicle(
          VehicleSelection(
            vehicleId: 'car-1',
            routes: [
              (
                route: VehicleRoute.lan,
                endpoint: Uri.parse('ws://10.0.0.2/ws'),
              ),
            ],
          ),
        );
        transport.replyPong(vehicleId: 'car-1');
        transport.emitFrame({
          'v': 1,
          'type': 'device.status',
          'vehicle_id': 'car-1',
          'payload': {'temperature_c': 41.0},
        });
        await tester.pump();
      }

      await connectLive();

      await tester.pumpWidget(
        ProviderScope(
          retry: noProviderRetry,
          overrides: [vehicleStoreProvider.overrideWithValue(liveStore)],
          child: MaterialApp(
            home: CcyPreview(
              store: liveStore,
              video: const SizedBox.expand(),
              videoActions: const SizedBox.shrink(),
              onStationSettings: () {},
              onThemeSettings: () {},
              onVehicleSettings: () {},
              mode: 'monitor',
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Device temperature 41.0 °C'), findsOneWidget);
      expect(find.text('正在读取车体模块'), findsOneWidget);
      expect(find.byType(ModuleCard), findsNothing);

      expect(find.text('查看演示模块'), findsNothing);
      liveStore.disconnect();
      await tester.pump();
      expect(find.text('暂无模块数据'), findsOneWidget);

      // Enter demo mode: nested CcyStoreScope swaps to demo Store cleanly.
      await tester.tap(find.text('查看演示模块'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));

      expect(find.text('退出演示'), findsOneWidget);
      expect(find.byType(ModuleCard), findsNWidgets(7));

      // The live source may reconnect while the demo is still visible.
      await connectLive();
      expect(find.byType(ModuleCard), findsNWidgets(7));

      // Exit demo mode: old demo Store disposes after scope unmount with no errors.
      await tester.tap(find.text('退出演示'));
      await tester.pump();
      await tester.pump();

      expect(find.text('正在读取车体模块'), findsOneWidget);
      expect(find.byType(ModuleCard), findsNothing);
      expect(find.text('Device temperature 41.0 °C'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      liveStore.dispose();
      await tester.pump();
    },
  );

  testWidgets(
    'InfoWindow and GenBar render live slice updates independently across tabs',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final transport = _FakeCcyTransport();
      final store = Store(newTransport: () => transport);

      await store.connectVehicle(
        VehicleSelection(
          vehicleId: 'car-1',
          routes: [
            (route: VehicleRoute.lan, endpoint: Uri.parse('ws://10.0.0.2/ws')),
          ],
        ),
      );
      transport.replyPong(vehicleId: 'car-1');
      await tester.pump();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CcyStoreScope(
              store: store,
              child: Row(
                children: [
                  InfoWindow(store: store, heightOverride: 560),
                  GenBar(
                    store: store,
                    size: const Size(640, 140),
                    onResize: (_, _) {},
                    onSettings: () {},
                    videoActions: const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      transport.emitFrame({
        'v': 1,
        'type': 'telemetry',
        'topic': 'motion/state',
        'seq': 1,
        'vehicle_id': 'car-1',
        'payload': {
          'v': 0.75,
          'w': -0.25,
          'estop': false,
          'rpm': [120, 121, 122, 123],
        },
      });
      transport.emitFrame({
        'v': 1,
        'type': 'event',
        'vehicle_id': 'car-1',
        'payload': {
          'severity': 'danger',
          'code': 'OVERHEAT',
          'message': 'Motor hot',
        },
      });
      await tester.pump();

      expect(find.text('V 0.75 m/s'), findsOneWidget);
      expect(find.text('0.750'), findsOneWidget);
      expect(find.text('120'), findsOneWidget);
      expect(find.text('Motor hot'), findsOneWidget);

      await tester.tap(find.text('日志'));
      await tester.pump();
      expect(find.textContaining('OVERHEAT Motor hot'), findsOneWidget);

      expect(find.text('急停未接入'), findsOneWidget);
      final actions = <bool>[];
      store.driveEmergency = actions.add;
      await tester.pump();
      await tester.pump();
      await tester.tap(find.text('急停'));
      expect(actions, [true]);
      store.updateDriveLatch(true);
      await tester.pump();
      final hold = await tester.startGesture(
        tester.getCenter(find.text('解除急停·按住')),
      );
      await tester.pump(const Duration(milliseconds: 400));
      store.driveEmergency = null;
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await hold.up();
      expect(find.text('急停未接入'), findsOneWidget);
      expect(actions, [true]);

      await tester.pumpWidget(const SizedBox.shrink());
      store.dispose();
      await tester.pump();
    },
  );
}

final class _FakeCcyTransport implements Transport {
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
