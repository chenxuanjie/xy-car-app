import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:xy_car_app/src/station/vehicle_discovery.dart';

void main() {
  const valid = {
    'vehicle_id': 'car',
    'status': 'online',
    'last_seen': 1732180000,
  };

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
