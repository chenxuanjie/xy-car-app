import 'package:flutter_test/flutter_test.dart';
import 'package:xy_car_app/src/ccy/data/store.dart';
import 'package:xy_car_app/src/ccy/data/web_socket_transport.dart';
import 'package:xy_car_app/src/station/vehicle_discovery.dart';

void main() {
  const host = String.fromEnvironment('XY_HOST');
  test('Read the connected STM32 through the LAN gateway', () async {
    final store = Store(newTransport: WebSocketTransport.new);
    addTearDown(store.dispose);
    await store.connectVehicle(
      VehicleSelection(
        vehicleId: null,
        routes: [(route: VehicleRoute.lan, endpoint: vehicleSocket(host))],
      ),
      retryUnverified: false,
    );
    for (
      var attempt = 0;
      attempt < 50 && store.link == Link.connecting;
      attempt++
    ) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    expect(store.link, Link.connected, reason: store.linkError);
    for (var i = 0; i < 50 && store.modules.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    final drive = store.modules.singleWhere((m) => m.role == 'chassis_drive');
    expect(drive.identity, 'stm32:can1:chassis');
    expect(drive.runtime.transport, 'CAN');
    expect(store.lastModulesAt, isNotNull);
    final result = await store.readChassis();
    expect(drive.values['detected_count'], (result['detected'] as List).length);
    if (drive.hasActuator) {
      expect(drive.description?['properties']['track']['type'], 'vector2');
      expect(drive.values['bound_count'], 4);
    }
    expect(result['vehicle_id'], store.connectedVehicleId);
    expect(result['ports'], hasLength(6));
    store.disconnect();
    expect(store.modules, isEmpty);
    expect(store.lastModulesAt, isNull);
    expect(store.selected, isNull);
    await expectLater(
      store.readChassis(),
      throwsA(isA<GatewayRequestException>()),
    );
  }, skip: host.isEmpty);
}
