import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../station/station_data.dart';
import 'station_providers.dart' show stationMissionProvider;
import 'foundation_providers.dart' show stationDataClientProvider;

final class MissionArchiveState {
  const MissionArchiveState({
    this.names = const [],
    this.nextCursor,
    this.listed = false,
    this.loadingMore = false,
    this.loadingMission = false,
    this.saving = false,
    this.actionError,
  });

  final List<String> names;
  final String? nextCursor;
  final bool listed;
  final bool loadingMore;
  final bool loadingMission;
  final bool saving;
  final Object? actionError;

  bool get busy => loadingMore || loadingMission || saving;

  MissionArchiveState copyWith({
    List<String>? names,
    String? nextCursor,
    bool clearNextCursor = false,
    bool? listed,
    bool? loadingMore,
    bool? loadingMission,
    bool? saving,
    Object? actionError,
    bool clearActionError = false,
  }) => MissionArchiveState(
    names: names == null ? this.names : List<String>.unmodifiable(names),
    nextCursor: clearNextCursor ? null : (nextCursor ?? this.nextCursor),
    listed: listed ?? this.listed,
    loadingMore: loadingMore ?? this.loadingMore,
    loadingMission: loadingMission ?? this.loadingMission,
    saving: saving ?? this.saving,
    actionError: clearActionError ? null : (actionError ?? this.actionError),
  );

  @override
  bool operator ==(Object other) =>
      other is MissionArchiveState &&
      other.nextCursor == nextCursor &&
      other.listed == listed &&
      other.loadingMore == loadingMore &&
      other.loadingMission == loadingMission &&
      other.saving == saving &&
      other.actionError == actionError &&
      listEquals(other.names, names);

  @override
  int get hashCode => Object.hash(
    nextCursor,
    listed,
    loadingMore,
    loadingMission,
    saving,
    actionError,
    Object.hashAll(names),
  );
}

final missionAccountGenerationProvider = Provider<int>(
  (ref) => ref.watch(stationMissionProvider.select((s) => s.accountGeneration)),
);

/// Auto-disposed async controller for the Saved Missions dialog.
///
/// Reference pattern for paginated async list + mutations in Riverpod 3:
/// - initial fetch lives in `Future<T> build()`
/// - mutations preserve already-loaded list data on failure
/// - `ref.mounted` guards every post-`await` state write
final missionArchiveProvider = AsyncNotifierProvider.autoDispose
    .family<MissionArchiveNotifier, MissionArchiveState, int>(
      MissionArchiveNotifier.new,
    );

class MissionArchiveNotifier extends AsyncNotifier<MissionArchiveState> {
  MissionArchiveNotifier(this.generation);
  final int generation;

  bool get _active =>
      ref.mounted && ref.read(missionAccountGenerationProvider) == generation;

  @override
  Future<MissionArchiveState> build() async {
    if (ref.watch(missionAccountGenerationProvider) != generation) {
      return const MissionArchiveState();
    }
    final client = ref.watch(stationDataClientProvider);
    final page = await client.listMissions();
    return MissionArchiveState(
      names: List<String>.unmodifiable(page.names),
      nextCursor: page.next,
      listed: true,
    );
  }

  void reload() {
    if (!_active || state.isLoading || (state.value?.busy ?? false)) return;
    ref.invalidateSelf();
  }

  Future<void> loadMore() async {
    if (!_active) return;
    final current = state.value;
    if (state.isLoading ||
        current == null ||
        current.busy ||
        current.nextCursor == null) {
      return;
    }
    state = AsyncData(
      current.copyWith(loadingMore: true, clearActionError: true),
    );
    try {
      final page = await ref
          .read(stationDataClientProvider)
          .listMissions(after: current.nextCursor);
      if (!_active) return;
      state = AsyncData(
        current.copyWith(
          names: [...current.names, ...page.names],
          nextCursor: page.next,
          clearNextCursor: page.next == null,
          listed: true,
          loadingMore: false,
          clearActionError: true,
        ),
      );
    } catch (error) {
      if (!_active) return;
      state = AsyncData(
        current.copyWith(loadingMore: false, actionError: error),
      );
    }
  }

  Future<StationMission?> readMission(String name) async {
    if (!_active) return null;
    final current = state.value;
    if (state.isLoading || current == null || current.busy) return null;
    state = AsyncData(
      current.copyWith(loadingMission: true, clearActionError: true),
    );
    try {
      final mission = await ref
          .read(stationDataClientProvider)
          .readMission(name);
      if (!_active) return null;
      state = AsyncData(
        current.copyWith(loadingMission: false, clearActionError: true),
      );
      return mission;
    } catch (error) {
      if (!_active) return null;
      state = AsyncData(
        current.copyWith(loadingMission: false, actionError: error),
      );
      return null;
    }
  }

  Future<StationMission?> saveMission(StationMission mission) async {
    if (!_active || state.isLoading) return null;
    final current = state.value ?? const MissionArchiveState();
    if (current.busy) return null;
    state = AsyncData(current.copyWith(saving: true, clearActionError: true));
    try {
      final saved = await ref
          .read(stationDataClientProvider)
          .saveMission(mission);
      if (!_active) return null;
      state = AsyncData(
        current.copyWith(saving: false, clearActionError: true),
      );
      return saved;
    } catch (error) {
      if (!_active) return null;
      state = AsyncData(current.copyWith(saving: false, actionError: error));
      return null;
    }
  }
}
