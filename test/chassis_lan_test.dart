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
    final result = await store.readChassis();
    expect(result['vehicle_id'], store.connectedVehicleId);
    expect(result['ports'], hasLength(6));
    print(result);
    store.disconnect();
    await expectLater(
      store.readChassis(),
      throwsA(isA<GatewayRequestException>()),
    );
  }, skip: host.isEmpty);
}
