import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xy_car_app/src/ccy/data/store.dart';
import 'package:xy_car_app/src/ccy/data/transport.dart';
import 'package:xy_car_app/src/station/station_vehicles.dart';
import 'package:xy_car_app/src/station/vehicle_discovery.dart';

void main() {
  const valid = {
    'vehicle_id': 'car',
    'status': 'online',
    'last_seen': 1732180000,
  };

  testWidgets('cold start loads once, open search polls without connecting', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    var calls = 0;
    final directory = VehicleDirectory(
      Uri.https('station.invalid'),
      client: MockClient((_) async {
        calls++;
        return http.Response(
          jsonEncode({
            'vehicles': [valid],
          }),
          200,
        );
      }),
    );
    addTearDown(directory.close);
    final store = Store(newTransport: () => fail('search must not connect'));
    addTearDown(store.dispose);
    final station = StationVehicles(
      directory: directory,
      link: store,
      saved: SavedVehicles(prefs),
      autoConnectOnStartup: true,
    );
    addTearDown(station.dispose);
    station.start();
    await tester.pump();
    expect(station.discovered?.single.id, 'car');
    await tester.pump(StationVehicles.refreshInterval);
    expect(calls, 1);
    station.setSearchOpen(true);
    await tester.pump();
    await tester.pump(StationVehicles.refreshInterval);
    expect(calls, 3);
    station.setSearchOpen(false);
    await tester.pump(StationVehicles.refreshInterval);
    expect(calls, 3);
  });

  final lan = VehicleSelection(
    vehicleId: 'car',
    routes: [
      (route: VehicleRoute.lan, endpoint: Uri.parse('ws://192.168.1.20/ws')),
    ],
  );

  testWidgets(
    'inventory joins discovery, cancels retries after recovery and resets on reconnect',
    (tester) async {
      final first = _Lan();
      final second = _Lan();
      final transports = [first, second];
      final store = Store(newTransport: () => transports.removeAt(0));
      await store.connectVehicle(lan);
      await tester.pump();
      final revision = store.connectionRevision;
      final selection = store.vehicleSelectionRevision;
      expect(first.reads, hasLength(1));
      final read = store.readChassis();
      expect(store.readChassis(), same(read));
      expect(first.reads, hasLength(1));
      first.reply(first.reads.single, 'chassis.result', {}, ok: false);
      await expectLater(read, throwsA(isA<GatewayRequestException>()));
      final recovery = store.readChassis();
      first.inventory(1);
      await recovery;
      await tester.pump(const Duration(seconds: 3));
      expect(first.reads, hasLength(2));
      expect(store.chassisSnapshot?['revision'], 1);

      final interrupted = expectLater(
        store.readChassis(),
        throwsA(isA<GatewayRequestException>()),
      );
      await first.close();
      await tester.pump();
      await interrupted;
      expect(store.chassisSnapshot, isNull);
      expect(store.driveLatched, isFalse);
      await tester.pump(const Duration(milliseconds: 1500));
      expect(store.connectedVehicleId, 'car');
      expect(store.vehicleSelectionRevision, selection);
      expect(store.connectionRevision, isNot(revision));
      final current = store.readChassis();
      expect(second.reads, hasLength(1));
      second.inventory(2);
      expect((await current)['revision'], 2);
      store.dispose();
      await tester.pump();
    },
  );

  testWidgets('superseded LAN replies cannot undo a newer emergency response', (
    tester,
  ) async {
    final transport = _Lan();
    final store = Store(newTransport: () => transport);
    await store.connectVehicle(lan);
    await tester.pump();
    transport.inventory(1);
    await tester.pump();
    final stale = expectLater(
      store.driveRequest('status', 1, 0, 'idle'),
      throwsA(
        isA<GatewayRequestException>().having(
          (e) => e.code,
          'code',
          'stale_reply',
        ),
      ),
    );
    final statusId = transport.drive.last;
    final stop = store.driveRequest('estop', 1, 0, 'idle');
    transport.reply(transport.drive.last, 'drive.result', {'estop': true});
    await stop;
    transport.reply(statusId, 'drive.result', {'estop': false});
    await stale;
    store.dispose();
    await tester.pump();
  });

  testWidgets(
    'switching vehicles discards an outstanding authorization prompt',
    (tester) async {
      final relay = _GateRelay(false);
      final next = _Lan('other');
      final transports = [relay, next];
      final store = Store(newTransport: () => transports.removeAt(0));
      final key = Completer<String?>();
      store.requestDriverKey = (_) => key.future;
      store.onDriverDenied = (message) => fail(message);
      await store.connectVehicle(
        VehicleSelection(
          vehicleId: 'car',
          routes: [
            (
              route: VehicleRoute.remote,
              endpoint: Uri.parse('wss://station.invalid/'),
            ),
          ],
        ),
      );
      await tester.pump();
      expect(store.link, Link.connecting);
      await store.connectVehicle(
        VehicleSelection(vehicleId: 'other', routes: lan.routes),
      );
      await tester.pump();
      key.complete(null);
      await tester.pump();
      expect(store.connectedVehicleId, 'other');
      expect(relay.proofFrame, isNull);
      store.dispose();
      await tester.pump();
    },
  );

  testWidgets('slow relay handshake reads modules without taking control', (
    tester,
  ) async {
    final relay = _SlowRelay();
    final store = Store(newTransport: () => relay);
    final opening = store.connectVehicle(
      VehicleSelection(
        vehicleId: 'car',
        routes: [
          (
            route: VehicleRoute.remote,
            endpoint: Uri.parse('wss://station.invalid/'),
          ),
        ],
      ),
      retryUnverified: false,
    );
    await tester.pump(const Duration(seconds: 7));
    await opening;
    await tester.pump();
    expect(store.connectedVehicleId, 'car');
    expect(store.lastModulesAt, isNotNull);
    expect(relay.sent, ['ping', 'chassis.get']);
    store.dispose();
    await tester.pump();
  });

  for (final busy in [false, true]) {
    testWidgets('remote challenge during handshake, busy=$busy', (
      tester,
    ) async {
      final relay = _GateRelay(busy);
      final store = Store(newTransport: () => relay);
      String? denied;
      store.requestDriverKey = (id) async => 'a' * 64;
      store.onDriverDenied = (message) => denied = message;
      await store.connectVehicle(
        VehicleSelection(
          vehicleId: 'car',
          routes: [
            (
              route: VehicleRoute.remote,
              endpoint: Uri.parse('wss://station.invalid/'),
            ),
          ],
        ),
      );
      await tester.pump();
      expect(store.connectedVehicleId, busy ? null : 'car');
      expect(denied != null, busy);
      if (!busy) {
        expect(jsonDecode(relay.proofFrame!)['proof'], hasLength(64));
        expect(relay.proofFrame, isNot(contains('a' * 64)));
      }
      expect(relay.sent, busy ? ['ping'] : ['ping', 'chassis.get']);
      if (busy) {
        await tester.pump(const Duration(seconds: 10));
        expect(relay.sent, ['ping']);
      }
      store.dispose();
      await tester.pump();
    });
  }

  test('discovery skips malformed entries and keeps valid vehicles', () async {
    final directory = VehicleDirectory(
      Uri.https('station.invalid'),
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'vehicles': [
              'not an object',
              {'vehicle_id': 'missing-time', 'status': 'online'},
              {...valid, 'vehicle_id': 'bad-mode', 'network_mode': 4},
              {...valid, 'vehicle_id': 'bad-time', 'last_seen': 8640000000001},
              valid,
              {...valid, 'vehicle_id': 'other', 'status': 'offline'},
            ],
          }),
          200,
        ),
      ),
    );
    addTearDown(directory.close);

    final vehicles = await directory.load();
    expect(vehicles.map((vehicle) => vehicle.id), ['car', 'other']);
    expect(vehicles.map((vehicle) => vehicle.online), [true, false]);
    expect(vehicles.first.lastSeen.millisecondsSinceEpoch, 1732180000000);
  });

  test(
    'two vehicles keep distinct LAN and cloud routes in local preview',
    () async {
      final directory = VehicleDirectory(
        Uri.parse('http://127.0.0.1:8089'),
        relayOrigin: Uri.https('station.invalid:8090'),
        client: MockClient((request) async {
          expect(
            request.url.toString(),
            'http://127.0.0.1:8089/api/v1/vehicles',
          );
          return http.Response(
            jsonEncode({
              'vehicles': [
                {...valid, 'vehicle_id': 'xycar_01', 'lan_ip': '192.168.1.11'},
                {
                  ...valid,
                  'vehicle_id': 'xy_x5_test',
                  'lan_ip': '192.168.2.12',
                },
              ],
            }),
            200,
          );
        }),
      );
      addTearDown(directory.close);
      final rows = await directory.load();
      expect(rows.where((row) => row.online), hasLength(2));
      for (final row in rows) {
        final selection = directory.select(row);
        expect(selection.vehicleId, row.id);
        expect(selection.routes.first.endpoint.host, row.lanIp);
        final cloud = directory
            .select(row, remoteOnly: true)
            .routes
            .single
            .endpoint;
        expect(
          cloud.toString(),
          'wss://station.invalid:8090/api/v1/client/ws?vehicle_id=${row.id}',
        );
        expect(selection.routes.last.endpoint, cloud);
      }
    },
  );

  test('discovery distinguishes invalid responses and an empty list', () async {
    var body = '';
    final directory = VehicleDirectory(
      Uri.https('station.invalid'),
      client: MockClient((_) async => http.Response(body, 200)),
    );
    addTearDown(directory.close);

    for (final invalid in [
      '{',
      '[]',
      '{"vehicles":{}}',
      '{"vehicles":[{"vehicle_id":"broken","status":"online"}]}',
    ]) {
      body = invalid;
      await expectLater(directory.load(), throwsFormatException);
    }
    body = '{"vehicles":[]}';
    expect(await directory.load(), isEmpty);
  });
}

class _SlowRelay implements Transport {
  final frames = StreamController<String>();
  final sent = <String>[];

  @override
  Future<void> open(Uri uri) =>
      Future<void>.delayed(const Duration(seconds: 7));

  @override
  Stream<String> get stream => frames.stream;

  @override
  void send(String data) {
    final request = jsonDecode(data) as Map<String, dynamic>;
    sent.add(request['type'] as String);
    frames.add(
      jsonEncode({
        'v': 1,
        'id': request['id'],
        'type': request['type'] == 'ping' ? 'pong' : 'chassis.result',
        'vehicle_id': 'car',
        'ok': true,
        'payload': {'vehicle_id': 'car', 'modules': []},
      }),
    );
  }

  @override
  Future<void> close() async {
    await frames.close();
  }
}

class _GateRelay extends _SlowRelay {
  _GateRelay(this.busy);
  final bool busy;
  String? proofFrame;
  bool first = true;
  @override
  Future<void> open(Uri uri) async {}
  @override
  void send(String data) {
    final req = jsonDecode(data);
    if (!first) {
      if (req['type'] == 'ping') {
        proofFrame = data;
      }
      super.send(data);
      return;
    }
    first = false;
    if (busy) sent.add('ping');
    frames.add(
      jsonEncode({
        'v': 1,
        'id': req['id'],
        'vehicle_id': 'car',
        'type': busy ? 'driver.denied' : 'driver.challenge',
        if (busy) 'error': 'vehicle_busy',
        'payload': {'nonce': 'b' * 64},
      }),
    );
  }
}

class _Lan extends _SlowRelay {
  _Lan([this.vehicle = 'car']);
  final String vehicle;
  final reads = <String>[];
  final drive = <String>[];

  @override
  Future<void> open(Uri uri) async {}

  void reply(
    String id,
    String type,
    Map<String, dynamic> payload, {
    bool ok = true,
  }) {
    frames.add(
      jsonEncode({
        'v': 1,
        'id': id,
        'type': type,
        'vehicle_id': vehicle,
        'ok': ok,
        'payload': {'vehicle_id': vehicle, ...payload},
      }),
    );
  }

  void inventory(int revision) => reply(reads.last, 'chassis.result', {
    'revision': revision,
    'modules': [],
  });

  @override
  void send(String data) {
    final request = jsonDecode(data) as Map<String, dynamic>;
    final id = request['id'] as String;
    switch (request['type']) {
      case 'ping':
        reply(id, 'pong', {});
      case 'drive.request':
        drive.add(id);
        if (drive.length == 1) reply(id, 'drive.result', {'estop': true});
      case 'chassis.get':
        reads.add(id);
      default:
        fail('Unexpected request: ${request['type']}');
    }
  }
}
