import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;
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

  // DateTime supports 100 million days either side of the epoch.
  static const _maxEpochSeconds = 8640000000000;

  factory DiscoveredVehicle.fromJson(Object? value) {
    if (value is! Map<String, dynamic>) {
      throw const FormatException('Vehicle entry is not an object');
    }
    final id = value['vehicle_id'];
    final status = value['status'];
    final mode = value['network_mode'];
    final ip = value['lan_ip'];
    final lastSeen = value['last_seen'];
    if (id is! String ||
        id.trim().isEmpty ||
        status is! String ||
        mode is! String? ||
        ip is! String? ||
        lastSeen is! int ||
        lastSeen < -_maxEpochSeconds ||
        lastSeen > _maxEpochSeconds) {
      throw const FormatException('Invalid vehicle entry fields');
    }
    return DiscoveredVehicle(
      id: id,
      online: status == 'online',
      networkMode: mode,
      lanIp: ip,
      lastSeen: DateTime.fromMillisecondsSinceEpoch(lastSeen * 1000),
    );
  }
}

final class VehicleDirectory {
  VehicleDirectory(this.origin, {http.Client? client, Uri? relayOrigin})
    : _relayOrigin = relayOrigin ?? origin,
      _client = client ?? http.Client();

  static const _requestTimeout = Duration(seconds: 4);
  final Uri origin;
  final Uri _relayOrigin;
  final http.Client _client;
  Future<List<DiscoveredVehicle>>? _pendingLoad;

  Uri get listEndpoint => origin.resolve('/api/v1/vehicles');

  Uri remoteSocket(String vehicleId) => _relayOrigin.replace(
    scheme: _relayOrigin.scheme == 'https' ? 'wss' : 'ws',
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
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (body case {'vehicles': final List<dynamic> entries}) {
        final vehicles = <DiscoveredVehicle>[];
        var skipped = 0;
        int? firstInvalidIndex;
        for (var index = 0; index < entries.length; index++) {
          try {
            vehicles.add(DiscoveredVehicle.fromJson(entries[index]));
          } on FormatException {
            firstInvalidIndex ??= index;
            skipped++;
          }
        }
        if (firstInvalidIndex != null) {
          debugPrint(
            'Vehicle discovery skipped $skipped of ${entries.length} malformed records '
            '(first at index $firstInvalidIndex)',
          );
          if (vehicles.isEmpty) {
            throw const FormatException('No valid records in vehicle list');
          }
        }
        return vehicles;
      }
      throw const FormatException('Invalid vehicle list response');
    } finally {
      timeout.cancel();
    }
  }

  void close() => _client.close();
}
