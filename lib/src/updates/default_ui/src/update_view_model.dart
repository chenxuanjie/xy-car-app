import 'package:flutter/foundation.dart';

import '../logic.dart';

typedef OpenUpdate = Future<void> Function(UpdateCandidate candidate);

enum UpdateCheckStatus { idle, checking, current, available, failed }

enum UpdateActionStatus { idle, opening, opened, failed }

final class UpdateViewModel extends ChangeNotifier {
  UpdateViewModel({
    required UpdateRepository repository,
    OpenUpdate? openUpdate,
    OpenUpdate? installUpdate,
  }) : assert(openUpdate == null || installUpdate == null),
       installedVersion = repository.installedVersion,
       _repository = repository,
       _openUpdate = installUpdate ?? openUpdate,
       installsArtifact = installUpdate != null;

  UpdateViewModel.versionOnly(this.installedVersion)
    : _repository = null,
      _openUpdate = null,
      installsArtifact = false;

  final InstalledAppVersion installedVersion;
  final bool installsArtifact;
  final UpdateRepository? _repository;
  final OpenUpdate? _openUpdate;

  UpdateCheckStatus _status = UpdateCheckStatus.idle;
  UpdateActionStatus _actionStatus = UpdateActionStatus.idle;
  UpdateCandidate? _candidate;
  UpdateFailureKind? _failure;
  bool _disposed = false;

  UpdateCheckStatus get status => _status;
  UpdateActionStatus get actionStatus => _actionStatus;
  UpdateCandidate? get candidate => _candidate;
  UpdateFailureKind? get failure => _failure;
  bool get canCheck => _repository != null;
  bool get canOpenUpdate =>
      _openUpdate != null &&
      _candidate != null &&
      !(installsArtifact && _actionStatus == UpdateActionStatus.opened);
  bool get isBusy =>
      _status == UpdateCheckStatus.checking ||
      _actionStatus == UpdateActionStatus.opening;

  Future<void> check() async {
    final repository = _repository;
    if (_disposed || isBusy || repository == null) return;
    _status = UpdateCheckStatus.checking;
    _actionStatus = UpdateActionStatus.idle;
    _candidate = null;
    _failure = null;
    notifyListeners();
    try {
      final candidate = await repository.check();
      if (_disposed) return;
      _candidate = candidate;
      _status = candidate == null
          ? UpdateCheckStatus.current
          : UpdateCheckStatus.available;
    } on UpdateFailure catch (error) {
      if (_disposed) return;
      _failure = error.kind;
      _status = UpdateCheckStatus.failed;
    } catch (_) {
      if (_disposed) return;
      _failure = UpdateFailureKind.sourceUnavailable;
      _status = UpdateCheckStatus.failed;
    } finally {
      if (!_disposed) {
        if (_status == UpdateCheckStatus.checking) {
          _failure = UpdateFailureKind.sourceUnavailable;
          _status = UpdateCheckStatus.failed;
        }
        notifyListeners();
      }
    }
  }

  Future<void> openUpdate({bool resume = false}) async {
    final action = _openUpdate;
    final candidate = _candidate;
    if (_disposed ||
        isBusy ||
        !canOpenUpdate ||
        action == null ||
        candidate == null) {
      return;
    }
    final retry =
        installsArtifact &&
        _actionStatus == UpdateActionStatus.failed &&
        !resume;
    _actionStatus = UpdateActionStatus.opening;
    notifyListeners();
    try {
      var selected = candidate;
      if (retry) {
        final refreshed = await _repository!.check();
        if (_disposed) return;
        _candidate = refreshed;
        _status = refreshed == null
            ? UpdateCheckStatus.current
            : UpdateCheckStatus.available;
        if (refreshed == null ||
            refreshed.manifest.versionName != candidate.manifest.versionName ||
            refreshed.manifest.buildNumber != candidate.manifest.buildNumber ||
            refreshed.artifact.sha256 != candidate.artifact.sha256) {
          _actionStatus = UpdateActionStatus.idle;
          return;
        }
        selected = refreshed;
      }
      await action(selected);
      _actionStatus = UpdateActionStatus.opened;
    } catch (_) {
      _actionStatus = UpdateActionStatus.failed;
    } finally {
      if (!_disposed) {
        if (_actionStatus == UpdateActionStatus.opening) {
          _actionStatus = UpdateActionStatus.failed;
        }
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
