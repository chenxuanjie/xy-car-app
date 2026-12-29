import 'dart:async';
import '../data/chassis_motion.dart';
import '../data/store.dart' show GatewayRequestException;
import 'store_card_runtime.dart';

enum MotionSource { track, keyboard }

/// Each press owns one bounded session. Only fresh replies advance the MCU echo.
class DriveCardRuntime extends StoreCardRuntime {
  DriveCardRuntime(
    super.store,
    this.revision,
    this.ids, {
    this.newTimer = Stopwatch.new,
    this.onTopologyLost,
    this.readOnly = false,
    this.inventoryValues = const {},
  }) : super(listen: false) {
    _connection = store.connectionRevision;
    if (readOnly) return;
    store.driveEmergency = emergency;
    _poll = Timer.periodic(_period, (_) => _step());
    _step();
  }

  final void Function()? onTopologyLost;
  int? _lastTick;
  int _missed = 0;
  bool _invalidated = false;

  void _invalidate() {
    if (_invalidated || onTopologyLost == null) return;
    _invalidated = true;
    _pendingAction = null;
    _stop();
    scheduleMicrotask(() {
      if (!_closed) onTopologyLost!();
    });
  }

  final Map<String, dynamic> inventoryValues;
  bool canRead(String id) =>
      const {
        'uptime_s',
        'rtt_ms',
        'errors',
        'disable_failures',
        'revision',
      }.contains(id) ||
      inventoryValues[id] is num;
  final int revision;
  final List<String> ids;
  final bool readOnly;
  static const _period = Duration(milliseconds: 85);
  Timer? _poll, _continuation;
  bool _checkingIdle = false;
  String? _trip;

  final Stopwatch Function() newTimer;
  late final _age = newTimer();
  late final _duration = newTimer();
  Map<String, dynamic>? _sample;
  String _direction = 'forward';
  String? _error, _clearError;
  static const minRpm = 1, maxRpm = 30, defaultRpm = 10;
  int _rpm = defaultRpm;
  int get rpm => _rpm;
  int? _linear, _turn;
  int get linearRpm => _linear ?? rpm;
  int get turnRpm => _turn ?? rpm;
  bool get linked => _linear == null && _turn == null;
  double get linearSpeed => linearRpm * ChassisMotion.metresPerSecondPerRpm;
  double get angularSpeed => turnRpm * ChassisMotion.radiansPerSecondPerRpm;

  void setAxisRpm(double value, {required bool turn}) {
    if (!canSetRpm || !value.isFinite) return;
    final next = value.clamp(minRpm, rpm).round();
    if (turn) {
      _turn = next;
    } else {
      _linear = next;
    }
    notifyListeners();
  }

  void linkSpeeds() {
    if (!canSetRpm) return;
    _linear = _turn = null;
    notifyListeners();
  }

  int get _buttonRpm =>
      _direction == 'ccw' || _direction == 'cw' ? turnRpm : linearRpm;

  bool get canSetRpm => idle && !_held && !_tracking && (latched || permitted);

  void setRpm(double value) {
    if (!canSetRpm || !value.isFinite) return;
    final next = value.clamp(minRpm, maxRpm).round();
    if (next == _rpm) return;
    // Raising the ceiling must not undo an explicitly reduced speed.
    if (linearRpm > next && _linear != null) _linear = next;
    if (turnRpm > next && _turn != null) _turn = next;
    _rpm = next;
    notifyListeners();
  }

  int _generation = 0;
  bool _waiting = false;
  bool _held = false;
  MotionSource? _source;
  ChassisMotion _motion = ChassisMotion.zero;
  bool get _tracking => _source != null;
  bool owns(MotionSource input) => _source == input;
  String? _pendingAction;
  late final int _connection;
  bool _disposed = false;
  bool get sessionActive => !_closed && !_invalidated;
  bool get _closed => _disposed || _connection != store.connectionRevision;

  bool get fresh =>
      !_closed &&
      !_invalidated &&
      !_checkingIdle &&
      _sample != null &&
      _age.elapsedMilliseconds < 200;
  bool get latched => _sample?['estop'] == true;
  bool get idle =>
      fresh && _sample?['phase'] == 'disarmed' && _sample?['active'] == false;
  bool get permitted => _sample?['permitted'] == true;
  bool get canBegin =>
      !_invalidated &&
      idle &&
      permitted &&
      !latched &&
      _sample?['ready'] == true &&
      _sample?['revision'] == revision &&
      _sample?['missing'] == 0 &&
      _sample?['guard'] == 5 &&
      _sample?['errors'] == 0 &&
      _sample?['disable_failures'] == 0 &&
      _sample?['guard_missing'] == 0;

  String get status {
    if (!fresh) return _error ?? '正在读取驱动状态';
    final s = _sample!;
    if (latched) {
      if (!idle || s['missing'] != 0) return '急停锁存 · 等待失能';
      if (s['revision'] != revision) return '急停锁存 · 请重新读取配置';
      if (s['errors'] != 0) return '急停锁存 · 总线异常';
      return _clearError ?? _trip ?? '已急停 · 长按 800 ms 解除';
    }
    if (s['revision'] != revision) return '配置变更 · 请重新读取';
    if (s['errors'] != 0 || s['guard'] == 6) return '保护异常 · 禁止起步';
    if (s['phase'] == 'stopping') return '停车中 · 等待失能回执';
    if (s['active'] == true && s['mine'] != true) return '其他终端控制中';
    if (s['phase'] == 'running') return '运行中 · 松开停止';
    if (!idle) return '正在检查四轮并使能';
    if (s['ready'] != true) return '配置未就绪';
    if (s['reason'] is int && s['reason'] > 1) {
      return '保护停机 · 原因 ${s['reason']}';
    }
    if (!permitted) return '无控制权 · 急停后重新解除';
    return '键盘和拖动可持续 · 按钮限 1.5 秒';
  }

  // Clearing input never resumes a hold or pending unlock on return.
  void cancelInput() {
    _pendingAction = null;
    _stop();
  }

  // Keep the emergency callback installed while the modal owns the CAN session.
  void pauseForSetup() {
    _continuation?.cancel();
    _poll?.cancel();
    cancelInput();
  }

  void _tripRemote(String reason) {
    store.log('ERR', 'WAN 急停 · $reason', bad: true);
    emergency(true);
    _trip = '已急停 · $reason';
  }

  void _step() {
    if (_closed) {
      _poll?.cancel();
      _continuation?.cancel();
      return;
    }
    if (store.remoteDrive && _held && !fresh) {
      _tripRemote('反馈已过期 ${_age.elapsedMilliseconds} ms');
      return;
    }
    if (_held &&
        (!fresh || (!_tracking && _duration.elapsedMilliseconds >= 1500))) {
      _stop();
      return;
    }
    if (_waiting) return;
    _exchange(_held ? 'maintain' : 'status');
  }

  Future<void> _exchange(String op) async {
    if (readOnly || _closed) return;
    _continuation?.cancel();
    final generation = ++_generation;
    _waiting = true;
    final elapsed = newTimer()..start();
    try {
      final moving = op == 'begin' || op == 'maintain';
      final track = _tracking && moving;
      final reply = await store
          .driveRequest(
            op,
            revision,
            _sample?['tick'] as int? ?? 0,
            track ? 'motion' : _direction,
            motion: track ? _motion.limited(rpm, linearRpm, turnRpm) : null,
            rpm: moving ? (track ? rpm : _buttonRpm) : null,
          )
          .timeout(const Duration(milliseconds: 220));
      if (_closed || generation != _generation) return;
      if (elapsed.elapsedMilliseconds >= 200) throw TimeoutException('late');
      final tick = reply['tick'] as int;
      final rebooted = _lastTick != null && tick < _lastTick!;
      _lastTick = tick;
      _checkingIdle = false;
      _missed = 0;
      if (rebooted || reply['revision'] != revision || reply['ready'] != true) {
        _invalidate();
        if (_invalidated) return;
      }
      if (!latched && reply['estop'] == true) {
        _rpm = defaultRpm;
        _linear = _turn = null;
      }
      _sample = reply;
      _age
        ..reset()
        ..start();
      store.updateDriveLatch(latched);
      if (_tracking && !_held && !canBegin) _center();
      if (!latched) {
        _clearError = null;
        _trip = null;
      }
      if (op == 'clear' && latched) _clearError = '解除未获确认 · 请重试';
      _error = null;
      final action = _pendingAction;
      _pendingAction = null;
      if (action == 'begin' &&
          _held &&
          canBegin &&
          _duration.elapsedMilliseconds < 200) {
        _exchange('begin');
        return;
      }
      if (action == 'clear' && available('clear_latch')) {
        _exchange('clear');
        return;
      }
      if (action == 'begin' && _held) {
        _stop();
        return;
      }
      if (_held &&
          (reply['accepted'] != true ||
              !permitted ||
              latched ||
              (op != 'status' && reply['mine'] != true) ||
              reply['revision'] != revision)) {
        _stop();
      }
    } catch (error) {
      if (_closed || generation != _generation) return;
      // Only retry an idle read after confirmed disable. No pending input,
      // no reuse of the old sample, and no retry of any command.
      final targets = _sample?['targets'];
      if (store.remoteDrive &&
          error is TimeoutException &&
          op == 'status' &&
          !_checkingIdle &&
          !_held &&
          !_tracking &&
          _pendingAction == null &&
          permitted &&
          _sample?['phase'] == 'disarmed' &&
          _sample?['active'] == false &&
          _sample?['missing'] == 0 &&
          targets is List &&
          targets.length == 4 &&
          targets.every((value) => value == 0)) {
        _checkingIdle = true;
        _error = '状态延迟 · 暂停起步并复核';
        store.log('WAN', '失能状态查询超时 ${elapsed.elapsedMilliseconds} ms，等待复核');
        return;
      }
      if (store.remoteDrive &&
          (op == 'clear' || _held || permitted) &&
          op != 'estop') {
        final stage = switch (op) {
          'clear' => '解锁',
          'begin' => '起步',
          'maintain' => '续控',
          'stop' => '停车',
          _ => '状态',
        };
        final reason = error is TimeoutException
            ? '$stage超时 ${elapsed.elapsedMilliseconds} ms'
            : error is GatewayRequestException
            ? '$stage失败 ${error.code}'
            : '$stage回执异常';
        _tripRemote(reason);
        return;
      }
      if (++_missed >= 4 && !store.remoteDrive) _invalidate();
      if (op == 'clear') _clearError = '解除失败 · 检查控制端后重试';
      _error = '状态超时 · 停止控制';
      _sample = null;
      _center();
      _pendingAction = null;
      if (_held) _stop();
    } finally {
      if (!_closed && generation == _generation) {
        _waiting = false;
        notifyListeners();
        // If a periodic poll was skipped while waiting, avoid another full
        // period of delay. The next exchange cancels this one-shot timer.
        if (store.remoteDrive &&
            !_closed &&
            generation == _generation &&
            _held &&
            (op == 'begin' || op == 'maintain')) {
          final remaining = _period - elapsed.elapsed;
          if (remaining <= Duration.zero) {
            _step();
          } else {
            _continuation = Timer(remaining, _step);
          }
        }
      }
    }
  }

  bool get canEditLayout =>
      idle &&
      !_held &&
      latched &&
      _sample?['permitted'] == false &&
      _sample?['revision'] == revision &&
      _sample?['ready'] == true;

  @override
  double number(String id) {
    if (readOnly) {
      final value = switch (id) {
        'revision' => revision,
        'rtt_ms' => store.rttMs,
        _ => inventoryValues[id],
      };
      return value is num ? value.toDouble() : double.nan;
    }
    if (!fresh) return double.nan;
    final value = switch (id) {
      'uptime_s' => (_sample!['tick'] as int) ~/ 1000,
      'rtt_ms' => store.rttMs,
      'errors' || 'disable_failures' || 'revision' => _sample?[id],
      _ => inventoryValues[id],
    };
    return value is num ? value.toDouble() : double.nan;
  }

  @override
  String text(String id) => id == 'direction' ? _direction : super.text(id);

  @override
  void setText(String id, String value) {
    if (id != 'direction' || _held || !idle) return;
    _direction = value;
    notifyListeners();
  }

  @override
  bool visible(String id) => readOnly
      ? false
      : id == 'clear_latch'
      ? latched
      : id != 'drive_hold' || !latched;

  @override
  bool available(String id) =>
      !readOnly &&
      switch (id) {
        'track' =>
          owns(MotionSource.track) || (!_tracking && !_held && canBegin),
        'drive_hold' => !_tracking && (_held || canBegin),
        'direction' => idle && !_held && !_tracking && !latched,
        'clear_latch' =>
          idle &&
              latched &&
              _sample?['challenge'] is String &&
              _sample?['guard'] == 5 &&
              _sample?['guard_missing'] == 0 &&
              _sample?['disable_failures'] == 0 &&
              _sample?['revision'] == revision &&
              _sample?['missing'] == 0 &&
              _sample?['errors'] == 0,
        'stop_now' => true,
        _ => false,
      };

  @override
  List<Map<String, Object?>> channels(String id) {
    String value(String field, int i) {
      final values = _sample?[field];
      if (!fresh ||
          values is! List ||
          values.length != 4 ||
          values[i] is! num) {
        return '—';
      }
      return (values[i] as num).toStringAsFixed(1);
    }

    return [
      for (var i = 0; i < 4; i++)
        {
          'id': ids[i],
          'target': value('targets', i),
          'actual': value('actual', i),
          'state': readOnly
              ? '—'
              : !fresh
              ? 'STALE'
              : idle
              ? 'OFF'
              : value('actual', i) == '—'
              ? 'WAIT'
              : 'RUN',
        },
    ];
  }

  @override
  void run(String actionId) {
    if (actionId == 'track') {
      beginMotion(MotionSource.track);
    } else if (actionId == 'drive_hold' && canBegin && !_held && !_tracking) {
      _startHold();
    } else if (actionId == 'stop_now') {
      emergency(true);
    } else if (actionId == 'clear_latch' && available(actionId)) {
      emergency(false);
    }
  }

  void _startHold() {
    _held = true;
    _duration
      ..reset()
      ..start();
    _pendingAction = 'begin';
    if (!_waiting) _exchange('status');
  }

  @override
  bool holdVector(String id) => id == 'track';

  @override
  Map<String, double> vector(String id) => {
    'x': _motion.x / 1000,
    'y': _motion.y / 1000,
  };

  @override
  void setVector(String id, double x, double y) {
    if (id == 'track') updateMotion(MotionSource.track, ChassisMotion(x, y, 0));
  }

  bool beginMotion(MotionSource input) {
    if (!canBegin || _held || _tracking) return false;
    _source = input;
    return true;
  }

  void updateMotion(MotionSource input, ChassisMotion motion) {
    if (_closed || !owns(input)) return;
    _motion = motion;
    if (!_held && canBegin && !motion.stopped) _startHold();
    notifyListeners();
  }

  void endMotion(MotionSource input) {
    if (owns(input)) _stop();
  }

  void _center() {
    _source = null;
    _motion = ChassisMotion.zero;
  }

  void emergency(bool latch) {
    if (_closed || (!latch && !available('clear_latch'))) return;
    _center();
    _held = false;
    _clearError = null;
    _trip = null;
    _pendingAction = latch ? null : 'clear';
    if (latch) {
      _exchange('estop');
    } else if (!_waiting) {
      _exchange('status');
    }
  }

  @override
  void release(String id) {
    if (id != 'drive_hold' && id != 'track') return;
    if (id == 'track' ? !owns(MotionSource.track) : _tracking) return;
    _stop();
  }

  void _stop() {
    _center();
    if (!_held) return;
    _held = false;
    _pendingAction = null;
    _exchange('stop');
  }

  @override
  void dispose() {
    _continuation?.cancel();
    _poll?.cancel();
    _stop();
    _disposed = true;
    if (store.driveEmergency == emergency) store.driveEmergency = null;
    super.dispose();
  }
}
