import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'chassis_motion.dart';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../../station/vehicle_discovery.dart';
import '../../video/object_detections.dart';
import '../../video/video_profile.dart';

import 'envelope.dart';
import 'models.dart';
import 'state.dart';
import 'transport.dart';

enum Link { disconnected, connecting, connected }

final class GatewayRequestException implements Exception {
  const GatewayRequestException(this.code);

  final String code;
}

class AlertVm {
  AlertVm(this.severity, this.code, this.message, this.moduleId, this.at);
  final String severity;
  final String code;
  final String message;
  final String? moduleId;
  final DateTime at;
}

class LogVm {
  LogVm(this.dir, this.text, {this.bad = false, this.vehicleId});
  final String dir;
  final String text;
  final bool bad;
  final String? vehicleId;
  final DateTime at = DateTime.now();
}

class PendingCmd {
  PendingCmd(this.id, this.cmd, [this.payload = const {}]);
  final String id;
  final String cmd;
  final Map<String, dynamic> payload;
  final DateTime at = DateTime.now();
  String? error;
  bool get done => error != null;
}

/// 单一数据源：所有 UI 只读它，所有命令从它发出。
/// 前端绝不推断状态，只渲染后端给的值。
class Store extends ChangeNotifier {
  Store({required Transport Function() newTransport, this.isDemo = false})
    : _newTransport = newTransport;

  static const _demoEndpoint = 'ws://127.0.0.1:9090/ws';
  static const _probeInterval = Duration(seconds: 1);
  static const _probeTimeout = Duration(seconds: 3);
  static const _lanSelectionTimeout = Duration(milliseconds: 1500);
  static const _connectionTimeout = Duration(seconds: 5);
  // A cold WSS handshake through a proxy can outlast a local connection.
  static const _relayHandshakeTimeout = Duration(seconds: 12);
  static const _retryDelay = Duration(milliseconds: 1500);
  static const _retryRouteTimeout = Duration(seconds: 3);
  static const _deviceTemperatureTimeout = Duration(seconds: 15);
  static const _protocolVersion = 1;

  final Transport Function() _newTransport;
  final bool isDemo;
  final _detections = StreamController<VideoDetectionFrame?>.broadcast();
  final _poses = StreamController<VideoDetectionFrame?>.broadcast();
  Stream<VideoDetectionFrame?> get detectionFrames => _detections.stream;
  Stream<VideoDetectionFrame?> get poseFrames => _poses.stream;

  Link link = Link.disconnected;
  VehicleRouteTarget? get activeTarget =>
      link == Link.connected && !isDemo ? _routes[_routeIndex] : null;
  VehicleRoute? get activeRoute => activeTarget?.route;
  String? get connectedVehicleId => link == Link.connected ? _vehicleId : null;
  CameraCaptureMode? get captureMode => _captureMode;
  int get vehicleSelectionRevision => _vehicleSelectionRevision;
  // Unlike vehicleSelectionRevision, this changes even on same-car reconnects.
  int _connectionRevision = 0;
  int get connectionRevision => _connectionRevision;
  String? linkError;
  Future<String?> Function(String vehicle)? requestDriverKey;
  void Function(String message)? onDriverDenied;
  bool _authorizing = false;
  Hmac? _driveMac;
  int _driveSeq = 0;
  bool _signedDrive = false;
  bool get remoteDrive => _signedDrive && activeRoute == VehicleRoute.remote;

  bool dataStale = true;

  List<ModuleVm> _modules = const [];
  List<ModuleVm> get modules => _modules;
  MotionState motion = MotionState.empty;
  LinkState linkState = LinkState.empty;
  List<AlertVm> _alerts = const [];
  List<AlertVm> get alerts => _alerts;
  // Publish one immutable snapshot per change, even across multiple scopes.
  final List<LogVm> _logs = [];
  List<LogVm>? _logSnapshot;
  List<LogVm> get logs => _logSnapshot ??= List.unmodifiable(_logs);
  final List<PendingCmd> pending = [];

  Timer? _inventoryRetry;
  String? selectedId;
  int seqGaps = 0;
  int rxCount = 0;
  int txCount = 0;

  String? liveTx;
  DateTime? liveTxAt;

  DateTime? lastRxAt;
  DateTime? lastTelemetryAt;
  DateTime? lastMotionAt;
  DateTime? lastModulesAt;

  int get motionAgeMs => lastMotionAt == null
      ? 999999
      : DateTime.now().difference(lastMotionAt!).inMilliseconds;

  int get modulesAgeMs => lastModulesAt == null
      ? 999999
      : DateTime.now().difference(lastModulesAt!).inMilliseconds;

  int? get rttMs => isDemo ? linkState.rttMs : _rttMs;
  double? get deviceTemperature => _deviceTemperature;
  bool get canSendVehicleCommands => isDemo && link == Link.connected;
  double get loss => linkState.loss;

  ModuleVm? get selected {
    for (final m in modules) {
      if (m.identity == selectedId) return m;
    }
    return modules.isEmpty ? null : modules.first;
  }

  Transport? _t;
  StreamSubscription<String>? _sub;
  Timer? _retry;
  Timer? _ticker;
  Timer? _probeTimer;
  Timer? _probeDeadline;
  Timer? _connectionDeadline;
  Timer? _deviceTemperatureDeadline;
  late List<VehicleRouteTarget> _routes = [
    if (isDemo) (route: VehicleRoute.lan, endpoint: Uri.parse(_demoEndpoint)),
  ];
  int _routeIndex = 0;
  bool _retryOnLoss = true;
  String? _vehicleId;
  Future<VehicleRouteTarget?> Function()? _refreshLan;
  Stopwatch? _activeProbe;
  int _probeSequence = 0;
  int _requestSequence = 0;
  final _videoLeaseRandom = Random.secure();
  int _vehicleSelectionRevision = 0;
  final _requests = <String, Completer<Map<String, dynamic>>>{};
  ({String vehicleId, String? accountId, String operationId})?
  _wifiConfirmation;
  int? _rttMs;
  CameraCaptureMode? _captureMode;
  double? _deviceTemperature;
  int _cmdSeq = 0;
  bool _disposed = false;
  final Map<String, int> _lastSeq = {};

  void select(String id) {
    selectedId = id;
    notifyListeners();
  }

  /// 模块窗自己维护选中态，这里只同步全局上下文（不触发重建）
  void syncSelection(String? id) {
    if (id != null && id != selectedId) selectedId = id;
  }

  void log(String dir, String text, {bool bad = false}) {
    _logSnapshot = null;
    _logs.insert(0, LogVm(dir, text, bad: bad, vehicleId: _vehicleId));
    if (_logs.length > 200) _logs.removeLast();
  }

  bool isPending(String cmd, {String? identity, String? key}) {
    for (final p in pending) {
      if (p.done || p.cmd != cmd) continue;
      if (identity != null && p.payload['module_identity'] != identity) {
        continue;
      }
      if (key != null && p.payload['key'] != key) continue;
      return true;
    }
    return false;
  }

  PendingCmd? pendingById(String? id) {
    if (id == null) return null;
    for (final p in pending) {
      if (p.id == id) return p;
    }
    return null;
  }

  Future<void> connect() async {
    if (!_disposed && _routes.isNotEmpty && link != Link.connecting) {
      await _startConnection();
    }
  }

  Future<void> connectVehicle(
    VehicleSelection selection, {
    bool retryUnverified = true,
  }) async {
    if (_disposed || selection.routes.isEmpty) return;
    _vehicleSelectionRevision++;
    if (selection.vehicleId != _vehicleId) _clearVehicleDiagnostics();
    _routes = selection.routes;
    _vehicleId = selection.vehicleId;
    _refreshLan = selection.refreshLan;
    _retryOnLoss = retryUnverified;
    await _startConnection();
  }

  Future<void> _startConnection() {
    _retry?.cancel();
    _routeIndex = 0;
    return _openRoute();
  }

  Future<void> _openRoute() async {
    _closeTransport();
    final candidate = _routes[_routeIndex];
    final t = _newTransport();
    _t = t;
    link = Link.connecting;
    linkError = null;
    final timeout = switch (candidate.route) {
      VehicleRoute.remote => _relayHandshakeTimeout,
      VehicleRoute.lan when _routes.length > 1 => _lanSelectionTimeout,
      _ => _connectionTimeout,
    };
    _connectionDeadline = Timer(timeout, () {
      if (!identical(_t, t)) return;
      linkError = '连接或首个延迟探测超时';
      _onClosed(t);
    });
    notifyListeners();
    try {
      await t.open(candidate.endpoint).timeout(timeout);
      if (!identical(_t, t)) return;
      _sub = t.stream.listen(
        (message) {
          if (identical(_t, t)) _onRaw(message);
        },
        onDone: () => _onClosed(t),
        onError: (Object e) {
          if (!identical(_t, t)) return;
          linkError = e.toString();
          _onClosed(t);
        },
      );
      if (isDemo) {
        _markConnected(t);
      } else {
        _sendProbe(t);
      }
    } catch (e) {
      if (!identical(_t, t)) return;
      linkError = e.toString();
      log('ERR', 'connect failed: $e', bad: true);
      _onClosed(t);
      return;
    }
  }

  void _markConnected(Transport transport) {
    _connectionDeadline?.cancel();
    _retryOnLoss = true;
    link = Link.connected;
    log('SYS', 'connected ${_routes[_routeIndex].endpoint}');
    _startTicker();
    if (!isDemo && (activeRoute == VehicleRoute.lan || remoteDrive)) {
      unawaited(_lockOnConnect(transport));
    } else if (!isDemo && activeRoute == VehicleRoute.remote) {
      unawaited(_discover(transport));
    }
    if (!isDemo) {
      _probeTimer = Timer.periodic(
        _probeInterval,
        (_) => _sendProbe(transport),
      );
    }
    notifyListeners();
  }

  /// 用户主动断开：不回退重连
  void disconnect() {
    _vehicleSelectionRevision++;
    _retry?.cancel();
    _closeTransport();
    link = Link.disconnected;
    _clearVehicleDiagnostics();
    log('SYS', 'disconnected by user');
    notifyListeners();
  }

  void _onClosed(Transport transport) {
    if (!identical(_t, transport)) return;
    final canTryNext =
        link == Link.connecting && _routeIndex + 1 < _routes.length;
    _closeTransport();
    if (canTryNext) {
      _routeIndex++;
      unawaited(_openRoute());
      return;
    }
    if (link != Link.disconnected) log('SYS', 'link closed', bad: true);
    link = Link.disconnected;
    final revision = _vehicleSelectionRevision;
    notifyListeners();
    if (!_disposed &&
        revision == _vehicleSelectionRevision &&
        link == Link.disconnected &&
        _retryOnLoss) {
      _scheduleRetry();
    }
  }

  void _closeTransport() {
    _connectionRevision++;
    _ticker?.cancel();
    _inventoryRead = null;
    _inventoryBackoff = 2;
    _inventoryRetry?.cancel();
    _driveEmergency = null;
    driveLatched = false;
    _driveKey = _challenge = null;
    final transport = _t;
    _t = null;
    _sub?.cancel().ignore();
    _sub = null;
    transport?.close().ignore();
    _probeTimer?.cancel();
    _probeDeadline?.cancel();
    _connectionDeadline?.cancel();
    _deviceTemperatureDeadline?.cancel();
    _activeProbe = null;
    _authorizing = false;
    _signedDrive = false;
    _driveMac = null;
    _driveSeq = 0;
    _rttMs = null;
    _deviceTemperature = null;
    _captureMode = null;
    _detections.add(null);
    _poses.add(null);
    dataStale = true;
    motion = MotionState.empty;
    linkState = LinkState.empty;
    _chassisSnapshot = null;
    _modules = const [];
    _alerts = const [];
    selectedId = null;
    liveTx = null;
    liveTxAt = null;
    lastRxAt = null;
    lastTelemetryAt = null;
    lastMotionAt = null;
    lastModulesAt = null;
    _lastSeq.clear();
    _finishPendingCommands();
    for (final request in _requests.values) {
      request.completeError(const GatewayRequestException('not_connected'));
    }
    _requests.clear();
  }

  void _clearVehicleDiagnostics() {
    _finishPendingCommands();
    pending.clear();
    rxCount = 0;
    txCount = 0;
    seqGaps = 0;
  }

  void _finishPendingCommands() {
    for (final command in pending) {
      command.error ??= 'LINK_LOST';
    }
  }

  Future<Map<String, dynamic>> requestWifi(
    String command, [
    Map<String, Object?> payload = const {},
  ]) => _request('wifi.request', {'cmd': command, 'payload': payload});

  bool get canConfigureWifi =>
      activeRoute == VehicleRoute.lan || activeRoute == VehicleRoute.hotspot;

  String? pendingWifiConfirmation(String? accountId) {
    final confirmation = _wifiConfirmation;
    if (confirmation == null ||
        confirmation.vehicleId != connectedVehicleId ||
        confirmation.accountId != accountId) {
      return null;
    }
    return confirmation.operationId;
  }

  Future<void> applyWifiConfiguration(
    Map<String, Object?> payload, {
    required String? accountId,
  }) async {
    final vehicleId = _requireLocalWifi();
    final revision = _vehicleSelectionRevision;
    final reply = await requestWifi('apply', payload);
    final operationId = reply['operation_id'];
    if (operationId is! String || operationId.isEmpty) {
      throw const GatewayRequestException('invalid_response');
    }
    if (_disposed || revision != _vehicleSelectionRevision) {
      throw const GatewayRequestException('not_connected');
    }
    _wifiConfirmation = (
      vehicleId: vehicleId,
      accountId: accountId,
      operationId: operationId,
    );
  }

  Future<void> confirmWifiConfiguration(
    String operationId, {
    required String? accountId,
  }) async {
    _requireLocalWifi();
    if (pendingWifiConfirmation(accountId) != operationId) {
      throw const GatewayRequestException('no_pending_confirmation');
    }
    final confirmation = _wifiConfirmation;
    await requestWifi('confirm', {'operation_id': operationId});
    if (_wifiConfirmation == confirmation) _wifiConfirmation = null;
  }

  void observeWifiOperation(String? operationId, String? phase) {
    final confirmation = _wifiConfirmation;
    if (confirmation != null &&
        confirmation.vehicleId == connectedVehicleId &&
        confirmation.operationId == operationId &&
        const {'applied', 'failed', 'rolled_back'}.contains(phase)) {
      _wifiConfirmation = null;
    }
  }

  String _requireLocalWifi() {
    final vehicleId = connectedVehicleId;
    if (vehicleId == null) {
      throw const GatewayRequestException('not_connected');
    }
    if (!canConfigureWifi) {
      throw const GatewayRequestException('local_wifi_required');
    }
    return vehicleId;
  }

  void _observeCaptureMode(CameraCaptureMode? mode) {
    if (mode == _captureMode) return;
    _captureMode = mode;
    _detections.add(null);
    _poses.add(null);
    notifyListeners();
  }

  Future<void> readCaptureMode() async {
    final reply = await _request('camera.mode.get', const {});
    final mode = CameraCaptureMode.fromId(reply['mode']);
    if (mode == null) throw const GatewayRequestException('invalid_response');
    _observeCaptureMode(mode);
  }

  Future<void> changeCaptureMode(CameraCaptureMode target) async {
    final revision = _vehicleSelectionRevision;
    final vehicle = connectedVehicleId;
    await _request('camera.mode.set', {
      'payload': {'mode': target.id},
    });
    final elapsed = Stopwatch()..start();
    while (elapsed.elapsed < const Duration(seconds: 9)) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      if (revision != _vehicleSelectionRevision ||
          vehicle == null ||
          connectedVehicleId != vehicle) {
        throw const GatewayRequestException('not_connected');
      }
      final reply = await _request('camera.mode.get', const {});
      final current = CameraCaptureMode.fromId(reply['mode']);
      if (current == null) {
        throw const GatewayRequestException('invalid_response');
      }
      _observeCaptureMode(current);
      if (reply['phase'] != 'switching' && current == target) return;
      if (reply['phase'] == 'failed' && reply['target'] == target.id) {
        throw const GatewayRequestException('camera_mode_failed');
      }
    }
    throw const GatewayRequestException('camera_mode_unconfirmed');
  }

  String newVideoLease() =>
      'video-${base64Url.encode(List.generate(12, (_) => _videoLeaseRandom.nextInt(256)))}';

  Future<Map<String, dynamic>> requestVideoClock() =>
      _request('clock.request', const {});

  Future<Map<String, dynamic>> requestVideoKeyframe(String profile) =>
      _request('video.keyframe', {
        'payload': {'profile': profile},
      });

  Future<Map<String, dynamic>> requestVideo(
    String lease, {
    String? profile,
    String? playbackId,
    bool visible = true,
    bool local = false,
  }) => _request(
    profile == null
        ? 'video.stop'
        : local
        ? 'video.visibility'
        : 'video.start',
    {
      'payload': {
        'lease': lease,
        'profile': ?profile,
        if (profile != null) 'visible': visible,
        'playback_id': ?playbackId,
      },
    },
  );

  void Function(bool latch)? _driveEmergency;
  void Function(bool latch)? get driveEmergency => _driveEmergency;
  set driveEmergency(void Function(bool latch)? handler) {
    if (_driveEmergency == handler) return;
    _driveEmergency = handler;
    // Cards can mount or unmount during a widget build.
    scheduleMicrotask(() {
      if (!_disposed && _driveEmergency == handler) notifyListeners();
    });
  }

  String? _driveKey, _challenge;
  bool driveLatched = false;

  Future<void> _lockOnConnect(Transport transport) async {
    try {
      final reply = await driveRequest('estop', 0, 0, 'idle');
      if (identical(_t, transport) && reply['estop'] == true) {
        updateDriveLatch(true);
      }
    } catch (_) {
      if (identical(_t, transport)) log('ERR', '连接急停未确认', bad: true);
    }
    if (_chassisSnapshot == null) await _discover(transport);
  }

  Future<void> _discover(Transport transport) async {
    if (_disposed || !identical(_t, transport)) return;
    try {
      await readChassis();
    } catch (_) {
      if (_disposed || !identical(_t, transport)) return;
      if (activeRoute == VehicleRoute.remote) {
        log('SYS', '远程连接未返回模块清单');
        return;
      }
      _inventoryRetry?.cancel();
      _inventoryRetry = Timer(
        Duration(seconds: _inventoryBackoff),
        () => _discover(transport),
      );
      _inventoryBackoff = min(30, _inventoryBackoff * 2);
    }
  }

  void updateDriveLatch(bool value) {
    if (driveLatched == value) return;
    driveLatched = value;
    notifyListeners();
  }

  Future<Map<String, dynamic>> driveRequest(
    String op,
    int revision,
    int tick,
    String direction, {
    ChassisMotion? motion,
    int? rpm,
  }) async {
    final id = connectedVehicleId;
    if (id == null ||
        isDemo ||
        (activeRoute == VehicleRoute.remote && !remoteDrive)) {
      throw const GatewayRequestException('local_vehicle_required');
    }
    final transport = _t;
    if (op == 'estop') _driveKey = _challenge = null;
    final fields = <String, Object?>{
      if (motion != null) ...motion.toJson(),
      'rpm': ?rpm,
      if (_driveKey != null) 'key': _driveKey,
      if (op == 'clear') 'challenge': _challenge,
      'vehicle_id': id,
      'op': op,
      'revision': revision,
      'tick': tick,
      'direction': direction,
    };
    final seq = ++_driveSeq;
    final Map<String, dynamic> response;
    if (remoteDrive) {
      final mac = _driveMac!;
      final body = jsonEncode({...fields, 'type': 'drive.request', 'seq': seq});
      final frame = await _request('drive.signed', {
        'body': body,
        'proof': mac.convert(utf8.encode('request|$body')).toString(),
      });
      final encoded = frame['body'];
      if (encoded is! String ||
          mac.convert(utf8.encode('reply|$encoded')).toString() !=
              frame['proof']) {
        throw const GatewayRequestException('invalid_signature');
      }
      response = jsonDecode(encoded) as Map<String, dynamic>;
      if (response['seq'] != seq) {
        throw const GatewayRequestException('stale_reply');
      }
    } else {
      response = await _request('drive.request', fields);
    }
    if (!identical(transport, _t) ||
        id != connectedVehicleId ||
        response['vehicle_id'] != id) {
      throw const GatewayRequestException('vehicle_mismatch');
    }
    // A late LAN reply must not replace a newer stop/clear result.
    if (seq != _driveSeq) throw const GatewayRequestException('stale_reply');
    if (response['estop'] == true) _driveKey = null;
    _challenge = response['challenge'] as String?;
    if (op == 'clear') _driveKey = response['key'] as String?;
    return response;
  }

  Future<Map<String, dynamic>> wheelSetup(
    String op,
    int revision, {
    String? token,
    String? port,
    List<dynamic>? confirm,
  }) async {
    final id = connectedVehicleId;
    final connection = connectionRevision;
    if (id == null || isDemo || activeRoute != VehicleRoute.lan) {
      throw const GatewayRequestException('local_vehicle_required');
    }
    final result = await _request('wheel.request', {
      'vehicle_id': id,
      'op': op,
      'revision': revision,
      'token': ?token,
      'port': ?port,
      'confirm': ?confirm,
    });
    if (result['vehicle_id'] != id ||
        id != connectedVehicleId ||
        connection != connectionRevision) {
      throw const GatewayRequestException('vehicle_mismatch');
    }
    return result;
  }

  int _inventoryBackoff = 2;
  Future<Map<String, dynamic>>? _inventoryRead;
  Map<String, dynamic>? _chassisSnapshot;
  Map<String, dynamic>? get chassisSnapshot => _chassisSnapshot;

  // Discovery, manual refresh and card initialization share one in-flight RPC.
  Future<Map<String, dynamic>> readChassis() {
    final pending = _inventoryRead;
    if (pending != null) return pending;
    final revision = connectionRevision;
    _chassisSnapshot = null;
    return _inventoryRead = _readChassis().whenComplete(() {
      if (revision == connectionRevision) _inventoryRead = null;
    });
  }

  Future<Map<String, dynamic>> _readChassis() async {
    final id = connectedVehicleId;
    if (id == null || isDemo) {
      throw const GatewayRequestException('not_connected');
    }
    final transport = _t;
    final result = await _request('chassis.get', {'vehicle_id': id});
    if (!identical(_t, transport) ||
        result['vehicle_id'] != id ||
        connectedVehicleId != id) {
      throw const GatewayRequestException('vehicle_mismatch');
    }
    final inventory = result['modules'];
    if (inventory is! List) throw const FormatException('缺少模块清单');
    final ids = <String>{};
    var drives = 0;
    for (final row in inventory) {
      if (row is! Map<String, dynamic>) throw const FormatException('模块格式异常');
      final name = row['module_identity'];
      if (name is! String || name.isEmpty || !ids.add(name)) {
        throw const FormatException('模块标识异常');
      }
      if (row['module_role'] == 'chassis_drive') drives++;
    }
    if (drives > 1) throw const FormatException('底盘角色冲突');
    _applyModules(result);
    _inventoryRetry?.cancel();
    _inventoryBackoff = 2;
    _chassisSnapshot = result;
    lastModulesAt = DateTime.now();
    notifyListeners();
    return result;
  }

  Future<Map<String, dynamic>> _request(
    String type,
    Map<String, Object?> fields,
  ) async {
    final transport = _t;
    if (transport == null || link != Link.connected || isDemo) {
      throw const GatewayRequestException('not_connected');
    }
    final id = '$type-${++_requestSequence}';
    final request = Completer<Map<String, dynamic>>();
    _requests[id] = request;
    try {
      transport.send(
        jsonEncode({'v': _protocolVersion, 'type': type, 'id': id, ...fields}),
      );
      txCount++;
      return await request.future.timeout(
        const Duration(seconds: 4),
        onTimeout: () => throw const GatewayRequestException('request_timeout'),
      );
    } on StateError {
      throw const GatewayRequestException('not_connected');
    } finally {
      _requests.remove(id);
    }
  }

  String get _probeId => 'rtt-$_probeSequence';

  void _sendProbe(Transport transport) {
    if (!identical(_t, transport) || _activeProbe != null) return;
    _probeSequence++;
    _activeProbe = Stopwatch()..start();
    _probeDeadline = Timer(_probeTimeout, () => _probeTimedOut(transport));
    try {
      transport.send(
        jsonEncode({'v': _protocolVersion, 'type': 'ping', 'id': _probeId}),
      );
      txCount++;
    } on StateError catch (error) {
      linkError = error.message;
      _onClosed(transport);
    }
  }

  void _probeTimedOut(Transport transport) {
    if (!identical(_t, transport)) return;
    linkError = '网关未回应延迟探测';
    _onClosed(transport);
  }

  void _acceptPong(Envelope envelope) {
    final probe = _activeProbe;
    if (probe == null ||
        envelope.version != _protocolVersion ||
        envelope.id != _probeId) {
      return;
    }
    final vehicleId = envelope.vehicleId;
    if (vehicleId == null ||
        vehicleId.isEmpty ||
        (_vehicleId != null && vehicleId != _vehicleId)) {
      linkError = '网关车辆 ID 不匹配';
      _onClosed(_t!);
      return;
    }
    _vehicleId = vehicleId;
    probe.stop();
    if (probe.elapsed >= _probeTimeout) {
      _probeTimedOut(_t!);
      return;
    }
    _probeDeadline?.cancel();
    _activeProbe = null;
    _rttMs = (probe.elapsedMicroseconds / 1000).round();
    if (link == Link.connecting) {
      _signedDrive = envelope.remoteDrive && _driveMac != null;
      _markConnected(_t!);
    } else {
      notifyListeners();
    }
  }

  void _scheduleRetry() {
    _retry?.cancel();
    final revision = _vehicleSelectionRevision;
    final refreshLan = _refreshLan;
    // Overlap discovery with the reconnect delay.
    final refreshed = refreshLan == null ? null : _loadRetryLan(refreshLan);
    _retry = Timer(
      _retryDelay,
      () => unawaited(_retryConnection(revision, refreshed)),
    );
  }

  Future<VehicleRouteTarget?> _loadRetryLan(
    Future<VehicleRouteTarget?> Function() refreshLan,
  ) async {
    try {
      return await refreshLan().timeout(_retryRouteTimeout);
    } catch (_) {
      return null;
    }
  }

  Future<void> _retryConnection(
    int revision,
    Future<VehicleRouteTarget?>? refreshed,
  ) async {
    if (_disposed ||
        revision != _vehicleSelectionRevision ||
        link != Link.disconnected) {
      return;
    }
    if (refreshed != null) {
      link = Link.connecting;
      linkError = null;
      notifyListeners();
      final lan = await refreshed;
      if (_disposed || revision != _vehicleSelectionRevision) return;
      if (lan != null) {
        _routes = [
          lan,
          ..._routes.where((target) => target.route != VehicleRoute.lan),
        ];
      }
    }
    await _startConnection();
  }

  void _startTicker() {
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (_disposed) return;
      final lt = liveTxAt;
      if (liveTx != null &&
          lt != null &&
          DateTime.now().difference(lt).inMilliseconds > 600) {
        liveTx = null;
        liveTxAt = null;
        notifyListeners();
      }
      final last = lastTelemetryAt;
      final stale =
          last == null ||
          DateTime.now().difference(last) > const Duration(milliseconds: 1000);
      if (stale != dataStale) {
        dataStale = stale;
        notifyListeners();
      }
    });
  }

  /// [track] 连续量（拖动中的速度）不建 pending；
  /// [logTx] 连续量也不逐条写日志，只在顶部显示一条随动流。
  String? send(
    String cmd,
    Map<String, dynamic> payload, {
    bool track = true,
    bool logTx = true,
  }) {
    final t = _t;
    if (t == null || !canSendVehicleCommands) return null;
    _cmdSeq++;
    final id = 'c-$_cmdSeq';
    if (track) {
      final p = PendingCmd(id, cmd, payload);
      pending.add(p);
      Timer(const Duration(milliseconds: 500), () {
        if (_disposed || p.done) return;
        p.error = 'TIMEOUT';
        log('ERR', '$cmd #$id TIMEOUT', bad: true);
        notifyListeners();
      });
    }
    t.send(
      jsonEncode({
        'v': 1,
        'type': 'command',
        'cmd': cmd,
        'id': id,
        'ts': DateTime.now().millisecondsSinceEpoch,
        'payload': payload,
      }),
    );
    txCount++;
    if (logTx) {
      log('TX', '$cmd ${jsonEncode(payload)}');
    } else {
      liveTx = '$cmd ${jsonEncode(payload)}';
      liveTxAt = DateTime.now();
    }
    notifyListeners();
    return id;
  }

  void eStop() {
    if (isDemo) {
      send('estop', const {});
    } else {
      driveEmergency?.call(true);
    }
  }

  void clearEStop() {
    if (isDemo) {
      send('clear_estop', const {});
    } else {
      driveEmergency?.call(false);
    }
  }

  void _denyDriver(String message) {
    linkError = message;
    disconnect();
    onDriverDenied?.call(message);
  }

  Future<void> _authenticateDriver(Envelope e, Transport transport) async {
    final vehicle = connectedVehicleId ?? _vehicleId;
    final nonce = e.payload['nonce'];
    if (_authorizing ||
        vehicle == null ||
        e.vehicleId != vehicle ||
        nonce is! String ||
        !RegExp(r'^[0-9a-f]{64}$').hasMatch(nonce)) {
      _denyDriver('车辆凭证请求无效');
      return;
    }
    _authorizing = true;
    _connectionDeadline?.cancel();
    _probeDeadline?.cancel();
    _activeProbe = null;
    _connectionDeadline = Timer(const Duration(seconds: 60), () {
      if (identical(_t, transport)) _denyDriver('驾驶凭证输入超时，请重新连接');
    });
    String? key;
    try {
      key = (await requestDriverKey?.call(vehicle))?.trim();
    } catch (_) {
      if (!_disposed && identical(_t, transport)) _denyDriver('无法打开驾驶凭证窗口');
      return;
    }
    if (_disposed || !identical(_t, transport)) return;
    _connectionDeadline?.cancel();
    if (key == null || !RegExp(r'^[0-9a-f]{64}$').hasMatch(key)) {
      _denyDriver(key == null ? '已取消连接' : '驾驶凭证格式错误');
      return;
    }
    final session = Hmac(
      sha256,
      utf8.encode(key),
    ).convert(utf8.encode('xy-drive-v1|$vehicle|$nonce')).toString();
    _driveMac = Hmac(sha256, utf8.encode(session));
    final proof = Hmac(
      sha256,
      utf8.encode(key),
    ).convert(utf8.encode('xy-driver-v1|$vehicle|$nonce')).toString();
    _activeProbe = Stopwatch()..start();
    _probeDeadline = Timer(_probeTimeout, () => _probeTimedOut(transport));
    try {
      transport.send(
        jsonEncode({
          'v': _protocolVersion,
          'type': 'ping',
          'id': _probeId,
          'proof': proof,
        }),
      );
      txCount++;
    } on StateError {
      _onClosed(transport);
    }
  }

  void _onRaw(String raw) {
    rxCount++;
    lastRxAt = DateTime.now();
    final e = Envelope.parse(raw);
    if (e == null) {
      log('ERR', 'bad frame', bad: true);
      return;
    }
    if (!isDemo && e.version == _protocolVersion && e.type == 'driver.denied') {
      if (_routes[_routeIndex].route != VehicleRoute.remote ||
          (e.vehicleId != null && e.vehicleId != _vehicleId) ||
          (link == Link.connecting && e.id != null && e.id != _probeId)) {
        return;
      }
      _denyDriver(
        e.error == 'vehicle_busy' ? '车辆已被占用，请等当前用户断开后再连接' : '驾驶凭证无效或已过期，请重新连接',
      );
      return;
    }
    if (!isDemo &&
        e.version == _protocolVersion &&
        e.type == 'driver.challenge' &&
        link == Link.connecting &&
        _routes[_routeIndex].route == VehicleRoute.remote &&
        e.id == _probeId &&
        _t != null) {
      unawaited(_authenticateDriver(e, _t!));
      return;
    }
    if (e.type == 'pong') {
      _acceptPong(e);
      return;
    }
    if (!isDemo && link != Link.connected) return;
    if (!isDemo && e.vehicleId != null && e.vehicleId != connectedVehicleId) {
      log('ERR', 'frame vehicle mismatch', bad: true);
      return;
    }
    if (e.type == 'ai.detections' || e.type == 'ai.poses') {
      final pose = e.type == 'ai.poses';
      final stream = pose ? _poses : _detections;
      if (stream.hasListener &&
          e.version == _protocolVersion &&
          connectedVehicleId != null &&
          e.vehicleId == connectedVehicleId &&
          _captureMode == CameraCaptureMode.fullHd) {
        final frame = VideoDetectionFrame.parse(e.payload, pose: pose);
        if (frame != null) stream.add(frame);
      }
      return;
    }
    if (e.type == 'device.status') {
      if (e.version == _protocolVersion &&
          connectedVehicleId != null &&
          e.vehicleId == connectedVehicleId) {
        _observeCaptureMode(
          CameraCaptureMode.fromId(e.payload['capture_mode']),
        );
        final value = e.payload['temperature_c'];
        if (value == null || value is num && value.isFinite) {
          _updateDeviceTemperature(value as num?);
        } else {
          _logBadPayload(e);
        }
      }
      return;
    }
    if ((e.type == 'drive.result' ||
            e.type == 'chassis.result' ||
            e.type == 'wheel.result' ||
            e.type == 'wifi.result' ||
            e.type == 'video.status' ||
            e.type == 'camera.mode.result' ||
            e.type == 'clock.result') &&
        e.version == _protocolVersion) {
      final request = _requests.remove(e.id);
      if (e.ok == true) {
        request?.complete(e.payload);
      } else {
        request?.completeError(
          GatewayRequestException(e.error ?? 'invalid_response'),
        );
      }
      return;
    }
    try {
      _applyPayload(e);
    } on TypeError {
      _logBadPayload(e);
      return;
    } on FormatException {
      _logBadPayload(e);
      return;
    } on UnsupportedError {
      _logBadPayload(e);
      return;
    }
    final topic = e.topic;
    if (topic != null && topic.isNotEmpty && e.seq > 0) {
      final prev = _lastSeq[topic];
      if (prev != null && e.seq != prev + 1) seqGaps += (e.seq - prev - 1);
      _lastSeq[topic] = e.seq;
    }

    if (e.type == 'telemetry') {
      final now = DateTime.now();
      lastTelemetryAt = now;
      // 首帧立刻解除陈旧，不必等 250ms 的定时器
      if (dataStale) dataStale = false;
      if (topic == 'motion/state') lastMotionAt = now;
      if (topic == 'modules') lastModulesAt = now;
    }
    notifyListeners();
  }

  void _logBadPayload(Envelope e) =>
      log('ERR', 'bad payload: ${e.topic ?? e.type}', bad: true);

  void _applyPayload(Envelope e) {
    switch (e.type) {
      case 'telemetry':
        switch (e.topic) {
          case 'modules':
            _applyModules(e.payload);
            _chassisSnapshot = null;
          case 'motion/state':
            motion = MotionState.fromJson(e.payload);
          case 'system/link':
            linkState = LinkState.fromJson(e.payload);
        }
        break;
      case 'event':
        final a = AlertVm(
          e.payload['severity'] as String? ?? 'ack',
          e.payload['code'] as String? ?? '?',
          e.payload['message'] as String? ?? '',
          e.payload['module_identity'] as String?,
          DateTime.now(),
        );
        _alerts = List.unmodifiable([a, ..._alerts.take(19)]);
        log('EVT', '${a.code} ${a.message}');
        break;
      case 'config':
        log('CFG', 'rev ${e.payload['rev']?.toString() ?? '?'}');
        break;
      case 'command_result':
        final id = e.id;
        if (id == null) break;
        PendingCmd? hit;
        for (final q in pending) {
          if (q.id == id && !q.done) {
            hit = q;
            break;
          }
        }
        if (hit != null) {
          final ms = DateTime.now().difference(hit.at).inMilliseconds;
          if (e.ok == true) {
            pending.remove(hit);
            log('ACK', '#$id ${hit.cmd} ${ms}ms');
          } else {
            hit.error = e.error ?? 'FAILED';
            log('ERR', '#$id ${hit.cmd} ${hit.error!}', bad: true);
          }
        }
        break;
    }
  }

  void _updateDeviceTemperature(num? value) {
    _deviceTemperatureDeadline?.cancel();
    final previous = _deviceTemperature;
    _deviceTemperature = value?.toDouble();
    if (_deviceTemperature != null) {
      _deviceTemperatureDeadline = Timer(_deviceTemperatureTimeout, () {
        _deviceTemperature = null;
        notifyListeners();
      });
    }
    if (_deviceTemperature != previous) notifyListeners();
  }

  void _applyModules(Map<String, dynamic> p) {
    final next = [
      for (final raw in p['modules'] as List)
        ModuleVm.fromJson(raw as Map<String, dynamic>),
    ];
    if (!listEquals(next, _modules)) _modules = List.unmodifiable(next);
    if (selected == null) {
      selectedId = modules.firstOrNull?.identity;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _retry?.cancel();
    _ticker?.cancel();
    _closeTransport();
    _detections.close();
    _poses.close();
    super.dispose();
  }
}
