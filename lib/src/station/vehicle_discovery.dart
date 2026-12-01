import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

enum VehicleRoute { lan, remote, hotspot }

typedef VehicleRouteTarget = ({VehicleRoute route, Uri endpoint});

final class VehicleSelection {
  const VehicleSelection({
    required this.vehicleId,
    required this.routes,
    this.refreshLan,
  });

  final String? vehicleId;
  final List<VehicleRouteTarget> routes;
  final Future<VehicleRouteTarget?> Function()? refreshLan;
}

const vehicleGatewayPort = 9090;
const vehicleHotspotHost = '192.168.88.1';
const vehicleBoardWebPort = 8089;

Uri vehicleSocket(String host) =>
    Uri(scheme: 'ws', host: host, port: vehicleGatewayPort, path: '/ws');

final class DiscoveredVehicle {
  const DiscoveredVehicle({
    required this.id,
    required this.online,
    required this.networkMode,
    required this.lanIp,
    required this.lastSeen,
  });

  final String id;
  final bool online;
  final String? networkMode;
  final String? lanIp;
  final DateTime lastSeen;

  factory DiscoveredVehicle.fromJson(Map<String, dynamic> vehicle) =>
      DiscoveredVehicle(
        id: vehicle['vehicle_id'] as String,
        online: vehicle['status'] == 'online',
        networkMode: vehicle['network_mode'] as String?,
        lanIp: vehicle['lan_ip'] as String?,
        lastSeen: DateTime.fromMillisecondsSinceEpoch(
          (vehicle['last_seen'] as int) * 1000,
        ),
      );
}

final class VehicleDirectory {
  VehicleDirectory(this.origin, {http.Client? client})
    : _client = client ?? http.Client();

  static const _requestTimeout = Duration(seconds: 4);
  final Uri origin;
  final http.Client _client;
  Future<List<DiscoveredVehicle>>? _pendingLoad;

  Uri get listEndpoint => origin.resolve('/api/v1/vehicles');

  Uri remoteSocket(String vehicleId) => origin.replace(
    scheme: origin.scheme == 'https' ? 'wss' : 'ws',
    path: '/api/v1/client/ws',
    queryParameters: {'vehicle_id': vehicleId},
  );

  VehicleSelection select(
    DiscoveredVehicle vehicle, {
    bool remoteOnly = false,
  }) {
    final id = vehicle.id;
    final lan = remoteOnly ? null : _lanTarget(vehicle.lanIp);
    return VehicleSelection(
      vehicleId: id,
      routes: [?lan, (route: VehicleRoute.remote, endpoint: remoteSocket(id))],
      refreshLan: remoteOnly ? null : () => _refreshLan(id),
    );
  }

  Future<VehicleRouteTarget?> _refreshLan(String vehicleId) async {
    final vehicles = await load();
    final vehicle = vehicles.where((item) => item.id == vehicleId).firstOrNull;
    return _lanTarget(vehicle?.lanIp);
  }

  VehicleRouteTarget? _lanTarget(String? ip) => ip == null || ip.isEmpty
      ? null
      : (route: VehicleRoute.lan, endpoint: vehicleSocket(ip));

  Future<List<DiscoveredVehicle>> load() =>
      _pendingLoad ??= _load().whenComplete(() => _pendingLoad = null);

  Future<List<DiscoveredVehicle>> _load() async {
    final abort = Completer<void>();
    final timeout = Timer(_requestTimeout, abort.complete);
    try {
      final request = http.AbortableRequest(
        'GET',
        listEndpoint,
        abortTrigger: abort.future,
      );
      final response = await http.Response.fromStream(
        await _client.send(request),
      );
      if (response.statusCode != 200) {
        throw http.ClientException('Vehicle list HTTP ${response.statusCode}');
      }
      final body =
          jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      return [
        for (final item in body['vehicles'] as List<dynamic>)
          DiscoveredVehicle.fromJson(item as Map<String, dynamic>),
      ];
    } finally {
      timeout.cancel();
    }
  }

  void close() => _client.close();
}
