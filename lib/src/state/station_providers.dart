import 'dart:ui' show Offset;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app_modules.dart' show isBoardWeb, videoFitPreference;
import '../ccy/data/store.dart';
import '../ccy/data/transport.dart';
import '../ccy/data/web_socket_transport.dart';
import '../station/station_data.dart';
import '../station/station_vehicles.dart';
import '../station/vehicle_discovery.dart';
import '../station/vehicle_notifications.dart';
import '../video/video_framing.dart';
import '../video/video_profile.dart';
import 'foundation_providers.dart';

/// Factory used to create vehicle WebSocket transports. Overridden in tests
/// via `ProviderScope(overrides: [...])`.
final vehicleTransportFactoryProvider = Provider<Transport Function()>(
  (ref) => WebSocketTransport.new,
);

/// Owns the live vehicle protocol [Store] lifecycle.
///
/// The transport/RPC/reconnection engine stays inside [Store]; UI widgets
/// subscribe to fine-grained slice providers below instead of rebuilding on
/// every raw telemetry frame.
final vehicleStoreProvider = Provider<Store>((ref) {
  final store = Store(newTransport: ref.watch(vehicleTransportFactoryProvider));
  ref.onDispose(store.dispose);
  return store;
});

abstract class StoreSliceNotifier<T> extends Notifier<T> {
  Provider<Store> get source => vehicleStoreProvider;
  T readSlice(Store store);
  bool shouldUpdate(Store store, T current) => true;

  @override
  T build() {
    final store = ref.watch(source);
    var disposed = false;
    void sync() {
      if (disposed || !shouldUpdate(store, state)) return;
      final next = readSlice(store);
      if (next != state) state = next;
    }

    store.addListener(sync);
    ref.onDispose(() {
      disposed = true;
      store.removeListener(sync);
    });
    return readSlice(store);
  }
}

typedef VehicleLinkStatusSnapshot = ({
  Link link,
  int? rttMs,
  String? linkError,
  VehicleRoute? activeRoute,
});

final vehicleLinkStatusProvider =
    NotifierProvider<VehicleLinkStatusNotifier, VehicleLinkStatusSnapshot>(
      VehicleLinkStatusNotifier.new,
    );

class VehicleLinkStatusNotifier
    extends StoreSliceNotifier<VehicleLinkStatusSnapshot> {
  @override
  VehicleLinkStatusSnapshot readSlice(Store store) => (
    link: store.link,
    rttMs: store.rttMs,
    linkError: store.linkError,
    activeRoute: store.activeRoute,
  );
}

final deviceTemperatureProvider =
    NotifierProvider<DeviceTemperatureNotifier, double?>(
      DeviceTemperatureNotifier.new,
    );

class DeviceTemperatureNotifier extends StoreSliceNotifier<double?> {
  @override
  double? readSlice(Store store) => store.deviceTemperature;
}

final cameraCaptureModeProvider =
    NotifierProvider<CameraCaptureModeNotifier, CameraCaptureMode?>(
      CameraCaptureModeNotifier.new,
    );

class CameraCaptureModeNotifier extends StoreSliceNotifier<CameraCaptureMode?> {
  @override
  CameraCaptureMode? readSlice(Store store) => store.captureMode;
}

final vehicleSelectionRevisionProvider =
    NotifierProvider<VehicleSelectionRevisionNotifier, int>(
      VehicleSelectionRevisionNotifier.new,
    );

class VehicleSelectionRevisionNotifier extends StoreSliceNotifier<int> {
  @override
  int readSlice(Store store) => store.vehicleSelectionRevision;
}

final stationVehiclesProvider = Provider<StationVehicles>((ref) {
  final vehicles = StationVehicles(
    directory: ref.watch(vehicleDirectoryProvider),
    link: ref.watch(vehicleStoreProvider),
    saved: ref.watch(savedVehiclesProvider),
    autoConnectOnStartup: !isBoardWeb,
    onlineMonitor: VehicleNotifications.supported
        ? VehicleOnlineMonitor(
            (id) => VehicleNotifications.showOnline(
              id,
              english: ref.read(localeProvider).languageCode == 'en',
            ),
          )
        : null,
  );
  ref.onDispose(vehicles.dispose);
  return vehicles;
});

/// Owns video zoom state and automatically resets it when either the selected
/// vehicle or the video framing mode changes.
final videoZoomProvider = Provider<VideoZoom>((ref) {
  final zoom = VideoZoom();
  ref.listen(vehicleSelectionRevisionProvider, (previous, next) {
    if (previous != null && previous != next) zoom.reset();
  });
  ref.listen(
    preferencesValuesProvider.select((values) => values[videoFitPreference]),
    (previous, next) {
      if (previous != null && previous != next) zoom.reset();
    },
  );
  ref.onDispose(zoom.dispose);
  return zoom;
});

final class StationMissionState {
  const StationMissionState({
    this.name = '',
    this.waypoints = const [],
    this.fromAccount = false,
    this.accountGeneration = 0,
  });

  final String name;
  final List<Offset> waypoints;
  final bool fromAccount;
  final int accountGeneration;

  StationMission get snapshot => (name: name, waypoints: waypoints);

  StationMissionState copyWith({
    String? name,
    List<Offset>? waypoints,
    bool? fromAccount,
    int? accountGeneration,
  }) => StationMissionState(
    name: name ?? this.name,
    waypoints: waypoints == null
        ? this.waypoints
        : List<Offset>.unmodifiable(waypoints),
    fromAccount: fromAccount ?? this.fromAccount,
    accountGeneration: accountGeneration ?? this.accountGeneration,
  );

  @override
  bool operator ==(Object other) =>
      other is StationMissionState &&
      other.name == name &&
      other.fromAccount == fromAccount &&
      other.accountGeneration == accountGeneration &&
      listEquals(other.waypoints, waypoints);

  @override
  int get hashCode => Object.hash(
    name,
    fromAccount,
    accountGeneration,
    Object.hashAll(waypoints),
  );
}

/// Manages active mission waypoints and automatically clears account-loaded
/// missions (and resets [StationDataClient]) whenever the verified account
/// changes.
final stationMissionProvider =
    NotifierProvider<StationMissionNotifier, StationMissionState>(
      StationMissionNotifier.new,
    );

class StationMissionNotifier extends Notifier<StationMissionState> {
  StationMissionState? _previous;

  @override
  StationMissionState build() {
    ref.watch(verifiedAccountIdProvider);
    listenSelf((_, next) => _previous = next);

    final previous = _previous;
    if (previous == null) {
      return const StationMissionState();
    }
    ref.read(stationDataClientProvider).reset();
    return StationMissionState(
      name: previous.fromAccount ? '' : previous.name,
      waypoints: previous.fromAccount ? const [] : previous.waypoints,
      fromAccount: false,
      accountGeneration: previous.accountGeneration + 1,
    );
  }

  void addWaypoint(Offset point) {
    state = state.copyWith(waypoints: [...state.waypoints, point]);
  }

  void removeWaypointAt(int index) {
    final next = List<Offset>.of(state.waypoints)..removeAt(index);
    state = state.copyWith(waypoints: next);
  }

  void clearWaypoints() {
    if (state.waypoints.isEmpty) return;
    state = state.copyWith(waypoints: const []);
  }

  bool applyAccountMission(
    StationMission mission, {
    required int expectedGeneration,
  }) {
    if (expectedGeneration != state.accountGeneration) return false;
    state = state.copyWith(
      name: mission.name,
      waypoints: mission.waypoints,
      fromAccount: true,
    );
    return true;
  }
}
