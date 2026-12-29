import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../ccy/data/store.dart';
import 'vehicle_discovery.dart';
import 'vehicle_notifications.dart';

typedef SavedVehicle = ({DateTime lastConnected, bool autoConnect});

final class SavedVehicles {
  SavedVehicles(this._preferences) {
    final stored = _preferences.get(storageKey);
    if (stored is! String) return;
    final Object? records;
    try {
      records = jsonDecode(stored);
    } on FormatException {
      return;
    }
    if (records is! Map<String, dynamic>) return;

    for (final entry in records.entries) {
      final record = entry.value;
      if (record is! Map<String, dynamic>) continue;
      final timestamp = record['last_connected_ms'];
      if (timestamp is! int ||
          timestamp < -_maxEpochMilliseconds ||
          timestamp > _maxEpochMilliseconds) {
        continue;
      }
      _vehicles[entry.key] = (
        lastConnected: DateTime.fromMillisecondsSinceEpoch(timestamp),
        autoConnect: record['auto_connect'] == true,
      );
    }
  }

  static const storageKey = 'station.savedVehicles.v1';
  // DateTime supports 100 million days in either direction from the epoch.
  static const _maxEpochMilliseconds = 8640000000000000;
  final SharedPreferences _preferences;
  Map<String, SavedVehicle> _vehicles = {};
  Future<void> _pendingWrite = Future.value();

  Map<String, SavedVehicle> get vehicles => Map.unmodifiable(_vehicles);

  Future<void> remember(String id, DateTime connectedAt) => _update(
    id,
    (previous) => (
      lastConnected: connectedAt,
      autoConnect: previous?.autoConnect ?? false,
    ),
  );

  Future<void> setAutoConnect(String id, bool enabled) => _update(
    id,
    (previous) =>
        (lastConnected: previous!.lastConnected, autoConnect: enabled),
  );

  Future<void> _update(String id, SavedVehicle Function(SavedVehicle?) change) {
    final write = _pendingWrite.then((_) async {
      final next = {..._vehicles, id: change(_vehicles[id])};
      final saved = await _preferences.setString(
        storageKey,
        jsonEncode({
          for (final vehicle in next.entries)
            vehicle.key: {
              'last_connected_ms':
                  vehicle.value.lastConnected.millisecondsSinceEpoch,
              'auto_connect': vehicle.value.autoConnect,
            },
        }),
      );
      if (!saved) throw StateError('Could not save vehicle history');
      _vehicles = next;
    });
    _pendingWrite = write.then<void>((_) {}, onError: (Object _) {});
    return write;
  }
}

final class StationVehicles extends ChangeNotifier {
  StationVehicles({
    required this.directory,
    required this.link,
    required this.saved,
    required bool autoConnectOnStartup,
    this.onlineMonitor,
  }) : _waitingForStartupConnection = autoConnectOnStartup {
    link.addListener(_observeLink);
  }

  static const refreshInterval = Duration(seconds: 5);
  final VehicleDirectory directory;
  final Store link;
  final SavedVehicles saved;
  final VehicleOnlineMonitor? onlineMonitor;
  List<DiscoveredVehicle>? discovered;
  DateTime? discoveryCheckedAt;
  bool loading = false;
  bool failed = false;
  bool historySaveFailed = false;
  bool _waitingForStartupConnection;
  bool _searchOpen = false;
  bool _monitorOnline = false;
  bool _disposed = false;
  Timer? _poller;
  String? _connectedId;
  String? _lastAutoAttempt;

  bool get _needsDiscovery =>
      _searchOpen ||
      _monitorOnline ||
      (_waitingForStartupConnection &&
          saved.vehicles.values.any((vehicle) => vehicle.autoConnect));

  void start() {
    _updatePolling();
    unawaited(refresh());
  }

  void monitorOnline(bool enabled) {
    if (enabled == _monitorOnline || onlineMonitor == null) return;
    _monitorOnline = enabled;
    onlineMonitor!.reset();
    _updatePolling(refreshNow: enabled);
  }

  void setSearchOpen(bool open) {
    _searchOpen = open;
    _updatePolling(refreshNow: open);
  }

  void _updatePolling({bool refreshNow = false}) {
    if (!_needsDiscovery) {
      _poller?.cancel();
      _poller = null;
      return;
    }
    _poller ??= Timer.periodic(refreshInterval, (_) => unawaited(refresh()));
    if (refreshNow) unawaited(refresh());
  }

  Future<void> refresh() async {
    if (_disposed || loading) return;
    loading = true;
    notifyListeners();
    final List<DiscoveredVehicle> vehicles;
    try {
      vehicles = await directory.load();
    } catch (_) {
      if (_disposed) return;
      loading = false;
      failed = true;
      notifyListeners();
      return;
    }
    if (_disposed) return;
    discovered = vehicles;
    discoveryCheckedAt = DateTime.now();
    loading = failed = false;
    if (_monitorOnline) onlineMonitor!.observe(vehicles);
    _tryStartupConnection(vehicles);
    notifyListeners();
  }

  void _tryStartupConnection(List<DiscoveredVehicle> vehicles) {
    if (!_waitingForStartupConnection || link.link != Link.disconnected) return;
    final remembered = saved.vehicles;
    final candidates =
        vehicles
            .where(
              (vehicle) =>
                  vehicle.online && remembered[vehicle.id]?.autoConnect == true,
            )
            .toList()
          ..sort((a, b) {
            final recent = remembered[b.id]!.lastConnected.compareTo(
              remembered[a.id]!.lastConnected,
            );
            return recent == 0 ? a.id.compareTo(b.id) : recent;
          });
    if (candidates.isEmpty) return;
    // If an advertised route fails, other opted-in vehicles get a turn.
    final previous = candidates.indexWhere(
      (vehicle) => vehicle.id == _lastAutoAttempt,
    );
    final selected = candidates[(previous + 1) % candidates.length];
    _lastAutoAttempt = selected.id;
    unawaited(
      link.connectVehicle(directory.select(selected), retryUnverified: false),
    );
  }

  void connect(VehicleSelection selection) {
    _stopStartupConnection();
    unawaited(link.connectVehicle(selection));
  }

  void disconnect() {
    _stopStartupConnection();
    link.disconnect();
  }

  void _stopStartupConnection() {
    _waitingForStartupConnection = false;
    _updatePolling();
  }

  void _observeLink() {
    final id = link.connectedVehicleId;
    if (id == _connectedId) return;
    _connectedId = id;
    if (id == null) return;
    _stopStartupConnection();
    unawaited(_remember(id));
  }

  Future<void> _remember(String id) async {
    try {
      await saved.remember(id, DateTime.now());
      historySaveFailed = false;
    } catch (error) {
      debugPrint('Could not remember vehicle $id: $error');
      historySaveFailed = true;
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> setAutoConnect(String id, bool enabled) async {
    await saved.setAutoConnect(id, enabled);
    if (_disposed) return;
    _updatePolling();
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _poller?.cancel();
    link.removeListener(_observeLink);
    super.dispose();
  }
}
