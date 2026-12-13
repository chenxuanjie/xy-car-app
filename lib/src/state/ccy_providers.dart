import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../ccy/data/models.dart';
import '../ccy/data/state.dart';
import '../ccy/data/store.dart';
import 'foundation_providers.dart' show noProviderRetry;
import 'station_providers.dart' show VehicleLinkStatusSnapshot;

/// Scoped [Store] for the CCY HUD subtree (live vehicle store or demo store).
///
/// Must be overridden by [CcyStoreScope] or a test `ProviderScope`.
final ccyStoreProvider = Provider<Store>(
  (ref) => throw UnimplementedError(
    'ccyStoreProvider must be overridden via CcyStoreScope or ProviderScope.',
  ),
);

/// Binds [store] to [ccyStoreProvider] for its subtree, reusing an identical
/// ancestor scope when already present (so standalone CCY widgets and
/// `AppShell` both work cleanly without nesting duplicate scopes).
class CcyStoreScope extends StatelessWidget {
  const CcyStoreScope({super.key, required this.store, required this.child});

  final Store store;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final ancestor = context
        .findAncestorWidgetOfExactType<_CcyStoreScopeMarker>();
    if (ancestor != null && identical(ancestor.store, store)) {
      return child;
    }
    return _CcyStoreScopeMarker(
      store: store,
      child: ProviderScope(
        key: ObjectKey(store),
        retry: noProviderRetry,
        overrides: [ccyStoreProvider.overrideWithValue(store)],
        child: child,
      ),
    );
  }
}

class _CcyStoreScopeMarker extends StatelessWidget {
  const _CcyStoreScopeMarker({required this.store, required this.child});

  final Store store;
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

abstract class _CcyStoreSliceNotifier<T> extends Notifier<T> {
  T readSlice(Store store);

  /// Override to avoid allocating a fresh snapshot when backing collections
  /// inside [store] have not changed.
  bool shouldUpdate(Store store, T current) => true;

  @override
  T build() {
    final store = ref.watch(ccyStoreProvider);
    var disposed = false;
    void sync() {
      if (disposed || !shouldUpdate(store, state)) return;
      state = readSlice(store);
    }

    store.addListener(sync);
    ref.onDispose(() {
      disposed = true;
      store.removeListener(sync);
    });
    return readSlice(store);
  }
}

final ccyLinkStatusProvider =
    NotifierProvider<CcyLinkStatusNotifier, VehicleLinkStatusSnapshot>(
      CcyLinkStatusNotifier.new,
      dependencies: [ccyStoreProvider],
    );

class CcyLinkStatusNotifier
    extends _CcyStoreSliceNotifier<VehicleLinkStatusSnapshot> {
  @override
  VehicleLinkStatusSnapshot readSlice(Store store) => (
    link: store.link,
    rttMs: store.rttMs,
    linkError: store.linkError,
    activeRoute: store.activeRoute,
  );
}

final ccyDeviceTemperatureProvider =
    NotifierProvider<CcyDeviceTemperatureNotifier, double?>(
      CcyDeviceTemperatureNotifier.new,
      dependencies: [ccyStoreProvider],
    );

class CcyDeviceTemperatureNotifier extends _CcyStoreSliceNotifier<double?> {
  @override
  double? readSlice(Store store) => store.deviceTemperature;
}

final ccyDataStaleProvider = NotifierProvider<CcyDataStaleNotifier, bool>(
  CcyDataStaleNotifier.new,
  dependencies: [ccyStoreProvider],
);

class CcyDataStaleNotifier extends _CcyStoreSliceNotifier<bool> {
  @override
  bool readSlice(Store store) => store.dataStale;
}

typedef CcyMotionSnapshot = ({MotionState motion, bool stale});

final ccyMotionProvider =
    NotifierProvider<CcyMotionNotifier, CcyMotionSnapshot>(
      CcyMotionNotifier.new,
      dependencies: [ccyStoreProvider],
    );

class CcyMotionNotifier extends _CcyStoreSliceNotifier<CcyMotionSnapshot> {
  @override
  CcyMotionSnapshot readSlice(Store store) =>
      (motion: store.motion, stale: store.dataStale || store.motionAgeMs > 100);
}

typedef CcyEStopSnapshot = ({bool enabled, bool latched, bool pending});

final ccyEStopStateProvider =
    NotifierProvider<CcyEStopStateNotifier, CcyEStopSnapshot>(
      CcyEStopStateNotifier.new,
      dependencies: [ccyStoreProvider],
    );

class CcyEStopStateNotifier extends _CcyStoreSliceNotifier<CcyEStopSnapshot> {
  @override
  CcyEStopSnapshot readSlice(Store store) => (
    enabled: store.canSendVehicleCommands,
    latched: store.motion.estop,
    pending: store.isPending('estop') || store.isPending('clear_estop'),
  );
}

final class CcyAlertsSnapshot {
  const CcyAlertsSnapshot._({
    required this.alerts,
    required this.activeCount,
    required this.topThreeCount,
  });

  factory CcyAlertsSnapshot.from(List<AlertVm> source) {
    final copy = List<AlertVm>.unmodifiable(source);
    var active = 0;
    for (final alert in copy) {
      if (alert.severity != 'ack') active++;
    }
    return CcyAlertsSnapshot._(
      alerts: copy,
      activeCount: active,
      topThreeCount: copy.length > 3 ? 3 : copy.length,
    );
  }

  final List<AlertVm> alerts;
  final int activeCount;
  final int topThreeCount;

  @override
  bool operator ==(Object other) =>
      other is CcyAlertsSnapshot &&
      other.activeCount == activeCount &&
      other.topThreeCount == topThreeCount &&
      listEquals(other.alerts, alerts);

  @override
  int get hashCode =>
      Object.hash(activeCount, topThreeCount, Object.hashAll(alerts));
}

final ccyAlertsProvider =
    NotifierProvider<CcyAlertsNotifier, CcyAlertsSnapshot>(
      CcyAlertsNotifier.new,
      dependencies: [ccyStoreProvider],
    );

class CcyAlertsNotifier extends _CcyStoreSliceNotifier<CcyAlertsSnapshot> {
  @override
  bool shouldUpdate(Store store, CcyAlertsSnapshot current) =>
      !listEquals(current.alerts, store.alerts);

  @override
  CcyAlertsSnapshot readSlice(Store store) =>
      CcyAlertsSnapshot.from(store.alerts);
}

typedef CcyGenNowSnapshot = ({
  String? selectedIdentity,
  String? selectedBindState,
  int rxCount,
  int txCount,
  int seqGaps,
  int pendingCount,
  int? connectedRttMs,
});

final ccyGenNowProvider =
    NotifierProvider<CcyGenNowNotifier, CcyGenNowSnapshot>(
      CcyGenNowNotifier.new,
      dependencies: [ccyStoreProvider],
    );

class CcyGenNowNotifier extends _CcyStoreSliceNotifier<CcyGenNowSnapshot> {
  @override
  CcyGenNowSnapshot readSlice(Store store) {
    final selected = store.selected;
    return (
      selectedIdentity: selected?.identity,
      selectedBindState: selected?.runtime.bindState,
      rxCount: store.rxCount,
      txCount: store.txCount,
      seqGaps: store.seqGaps,
      pendingCount: store.pending.length,
      connectedRttMs: store.link == Link.connected ? store.rttMs : null,
    );
  }
}

final class CcyGenLogsSnapshot {
  const CcyGenLogsSnapshot._({required this.liveTx, required this.logs});

  factory CcyGenLogsSnapshot.from(Store store) => CcyGenLogsSnapshot._(
    liveTx: store.liveTx,
    logs: List<LogVm>.unmodifiable(store.logs),
  );

  final String? liveTx;
  final List<LogVm> logs;

  @override
  bool operator ==(Object other) =>
      other is CcyGenLogsSnapshot &&
      other.liveTx == liveTx &&
      listEquals(other.logs, logs);

  @override
  int get hashCode => Object.hash(liveTx, Object.hashAll(logs));
}

final ccyGenLogsProvider =
    NotifierProvider<CcyGenLogsNotifier, CcyGenLogsSnapshot>(
      CcyGenLogsNotifier.new,
      dependencies: [ccyStoreProvider],
    );

class CcyGenLogsNotifier extends _CcyStoreSliceNotifier<CcyGenLogsSnapshot> {
  @override
  bool shouldUpdate(Store store, CcyGenLogsSnapshot current) =>
      current.liveTx != store.liveTx || !listEquals(current.logs, store.logs);

  @override
  CcyGenLogsSnapshot readSlice(Store store) => CcyGenLogsSnapshot.from(store);
}

final ccyModulesProvider = NotifierProvider<CcyModulesNotifier, List<ModuleVm>>(
  CcyModulesNotifier.new,
  dependencies: [ccyStoreProvider],
);

class CcyModulesNotifier extends _CcyStoreSliceNotifier<List<ModuleVm>> {
  @override
  bool shouldUpdate(Store store, List<ModuleVm> current) =>
      !listEquals(current, store.modules);

  @override
  List<ModuleVm> readSlice(Store store) =>
      List<ModuleVm>.unmodifiable(store.modules);
}
