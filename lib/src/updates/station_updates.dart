import 'dart:async';
import 'dart:ui' show Locale;

import 'package:app_client/app_client.dart' show AppJsonClient;
import 'package:app_client/updates.dart';
import 'package:app_update/app_update.dart';
import 'package:app_update/installer.dart' as native;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../network/service_config.dart';
import '../network/service_http_client.dart';
import 'target_architecture.dart';

typedef StationUpdateTransfer = ({
  UpdateTransferPhase? phase,
  double? fraction,
  native.RemoteUpdateFailureCode? failure,
});

final class StationUpdates {
  StationUpdates._(this.version, this._http, this._apkInstaller);

  final InstalledAppVersion version;
  final http.Client _http;
  final native.UpdateInstaller? _apkInstaller;
  final _transfers = StreamController<StationUpdateTransfer?>.broadcast();
  StationUpdateTransfer? _transfer;
  UpdateManifest? _checkedRelease;
  native.RemoteUpdater? _updater;
  native.UpdateCancellationToken? _downloadCancellation;
  Future<void>? _installation;
  bool _closed = false;

  late final _source = PublicReleaseSource(
    appId: version.appId,
    origin: AppJsonClient.parseOrigin(
      xyCarReleaseOrigin.isEmpty ? xyCarServiceOrigin : xyCarReleaseOrigin,
    ),
    client: _http,
    active: () => !_closed,
  );
  late final repository = UpdateRepository(
    installedVersion: version,
    loadManifest: _manifest,
  );

  bool get canInstallApk => _apkInstaller != null;
  StationUpdateTransfer? get transfer => _transfer;
  Stream<StationUpdateTransfer?> get transfers => _transfers.stream;

  static StationUpdates? forPlatform(
    String name,
    int build, {
    http.Client? client,
    native.UpdateInstaller? apkInstaller,
  }) {
    if (kIsWeb) return null;
    final platform = switch (defaultTargetPlatform) {
      TargetPlatform.android => 'android',
      TargetPlatform.windows => 'windows',
      _ => null,
    };
    if (platform == null) return null;
    return StationUpdates._(
      InstalledAppVersion(
        appId: xyCarReleaseId,
        versionName: name,
        buildNumber: build,
        platform: platform,
        architecture: platform == 'android' ? androidArchitecture : 'x64',
      ),
      client ?? createServiceHttpClient(),
      platform == 'android'
          ? apkInstaller ??
                native.AndroidUpdateInstaller(
                  permissionHandler: const _ApkInstallPermission(),
                )
          : null,
    );
  }

  Future<UpdateManifest> _manifest() async {
    _checkedRelease = null;
    _setTransfer(null);
    return _checkedRelease = await _source.fetchManifest(
      native.UpdateRequest(
        appId: version.appId,
        channel: version.channel,
        platform: version.platform,
        architecture: version.architecture,
      ),
    );
  }

  Future<void> installApk(UpdateCandidate candidate) async {
    if (_closed || _installation != null || _apkInstaller == null) {
      throw StateError('APK installation is unavailable.');
    }
    final operation = _installation = _installApk(candidate);
    try {
      await operation;
    } finally {
      _installation = null;
    }
  }

  Future<void> _installApk(UpdateCandidate candidate) async {
    final checked = _checkedRelease;
    if (checked == null || !identical(checked, candidate.manifest)) {
      throw StateError('Check for updates before installing.');
    }
    _setTransfer(null);
    final configured = _updater ??= await native.RemoteUpdater.create(
      source: _source,
      installer: _apkInstaller,
      directoryName: 'xy_car_updates',
    );
    if (_closed) return;
    final cancellation = _downloadCancellation =
        native.UpdateCancellationToken();
    final subscription = configured.states.listen(_onTransfer);
    try {
      final file = await configured.download(
        candidate,
        cancellationToken: cancellation,
      );
      cancellation.throwIfCancelled();
      await configured.install(file);
    } finally {
      _downloadCancellation = null;
      await subscription.cancel();
    }
  }

  void _onTransfer(native.RemoteUpdateState state) {
    final phase = switch (state) {
      native.UpdateDownloading() => UpdateTransferPhase.downloading,
      native.UpdateVerifying() => UpdateTransferPhase.verifying,
      native.UpdateReadyToInstall() => UpdateTransferPhase.preparing,
      native.UpdateInstalling() => UpdateTransferPhase.installing,
      native.UpdateFailed() => _transfer?.phase,
      _ => null,
    };
    final fraction = switch (state) {
      native.UpdateDownloading() => state.progress,
      native.UpdateFailed() => _transfer?.fraction,
      _ => null,
    };
    _setTransfer((
      phase: phase,
      fraction: fraction,
      failure: state is native.UpdateFailed ? state.error.code : null,
    ));
  }

  void _setTransfer(StationUpdateTransfer? transfer) {
    if (_closed) return;
    _transfer = transfer;
    _transfers.add(transfer);
  }

  UpdateTransferFeedback? feedback(
    StationUpdateTransfer? state,
    Locale locale,
  ) {
    if (state == null) return null;
    final paused = state.failure == native.RemoteUpdateFailureCode.cancelled;
    final english = locale.languageCode == 'en';
    return UpdateTransferFeedback(
      phase: state.phase,
      fraction: state.fraction,
      paused: paused,
      failed: state.failure != null && !paused,
      onPause:
          state.phase == UpdateTransferPhase.downloading &&
              state.failure == null
          ? _pauseDownload
          : null,
      message: switch (state.failure) {
        native.RemoteUpdateFailureCode.cancelled =>
          english ? 'Download paused.' : '下载已暂停。',
        native.RemoteUpdateFailureCode.installPermissionRequired =>
          english
              ? 'Allow XY-CAR to install unknown apps in Android settings, then retry.'
              : '请在 Android 设置中允许 XY-CAR 安装未知应用，然后重试。',
        native.RemoteUpdateFailureCode.sizeMismatch ||
        native.RemoteUpdateFailureCode.checksumMismatch =>
          english
              ? 'The APK failed verification. Download it again.'
              : '安装包校验失败，请重新下载。',
        null => null,
        _ => UpdateLocalizations(locale).installFailed,
      },
    );
  }

  void _pauseDownload() => _downloadCancellation?.cancel();

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _pauseDownload();
    _http.close();
    try {
      await _installation;
    } on Exception {
      // Closing may cancel the download or interrupt its request.
    } finally {
      await _updater?.close();
      await _transfers.close();
    }
  }
}

final class StationUpdateSkipStore implements UpdateSkipStore {
  const StationUpdateSkipStore(this._preferences);

  final SharedPreferences _preferences;

  @override
  Future<String?> read(String key) async => _preferences.getString(key);

  @override
  Future<void> save(String key, String value) async {
    if (!await _preferences.setString(key, value)) {
      throw StateError('Could not save the skipped update.');
    }
  }
}

final class _ApkInstallPermission
    implements native.AndroidInstallPermissionHandler {
  const _ApkInstallPermission();

  static const _channel = MethodChannel('xy_car/install_permission');

  @override
  Future<native.AndroidInstallPermissionResult> ensurePermission() async {
    final granted = await _channel.invokeMethod<bool>(
      'ensureInstallPermission',
    );
    return native.AndroidInstallPermissionResult(
      status: granted == true
          ? native.AndroidInstallPermissionStatus.granted
          : native.AndroidInstallPermissionStatus.denied,
      message: granted == true
          ? 'Android installation permission granted.'
          : 'Allow installation from this app in Android settings.',
    );
  }
}
