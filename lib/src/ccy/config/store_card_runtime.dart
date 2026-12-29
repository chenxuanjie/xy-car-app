import '../data/state.dart';
import '../data/store.dart';
import 'card_runtime.dart';

/// 把真实 Store 的遥测映射成卡片能消费的运行时。
/// id 约定与 assets/config/live.*.json 对应。
class StoreCardRuntime extends CardRuntime {
  StoreCardRuntime(this.store, {bool listen = true}) {
    if (listen) store.addListener(_onStore);
  }

  final Store store;

  MotionState get _motion => store.motion;
  LinkState get _link => store.linkState;

  void _onStore() => notifyListeners();

  @override
  void dispose() {
    store.removeListener(_onStore);
    super.dispose();
  }

  @override
  double number(String id) => switch (id) {
    'v' => _motion.v,
    'w' => _motion.w,
    'rtt' => _link.rttMs.toDouble(),
    'loss' => _link.loss,
    'uptime' => _link.uptimeS.toDouble(),
    'clients' => _link.clients.toDouble(),
    _ => 0,
  };

  @override
  bool flag(String id) => switch (id) {
    'estop' => _motion.estop,
    _ => false,
  };

  @override
  String text(String id) => switch (id) {
    'link' => store.link.name,
    'modules' => '${store.modules.length}',
    _ => '',
  };

  @override
  Map<String, double> vector(String id) => const {'x': 0, 'y': 0};

  @override
  List<Map<String, Object?>> channels(String id) {
    if (id != 'rpm') return const [];
    final rpm = _motion.rpm;
    return [
      for (var i = 0; i < rpm.length && i < 4; i++)
        {
          'id': String.fromCharCode(65 + i),
          'target': '—',
          'actual': '${rpm[i]}',
          'state': rpm[i] == 0 ? 'STALE' : 'RUN',
        },
    ];
  }

  @override
  Map<String, double> pair(String id) => const {'low': 0, 'high': 1};

  @override
  void setNumber(String id, double value) {
    store.send('set_param', {'key': id, 'value': value});
  }

  @override
  void setFlag(String id, bool value) {
    if (id == 'estop') {
      value ? store.eStop() : store.clearEStop();
      return;
    }
    store.send('set_param', {'key': id, 'value': value});
  }

  @override
  void setText(String id, String value) {}

  @override
  void setVector(String id, double x, double y) {
    store.send('set_vector', {'key': id, 'x': x, 'y': y});
  }

  @override
  void setPair(String id, double low, double high) {
    store.send('set_range', {'key': id, 'low': low, 'high': high});
  }

  @override
  void run(String actionId) {
    switch (actionId) {
      case 'estop':
        store.eStop();
      case 'clear_estop':
        store.clearEStop();
      default:
        store.send('cmd', {'action': actionId});
    }
  }
}
