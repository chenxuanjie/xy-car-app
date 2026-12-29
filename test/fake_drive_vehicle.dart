import 'dart:async';
import 'package:xy_car_app/src/ccy/data/chassis_motion.dart';
import 'package:xy_car_app/src/ccy/data/store.dart';

class FakeDriveVehicle extends Store {
  FakeDriveVehicle() : super(newTransport: () => throw UnimplementedError());
  String vehicle = 'first';
  @override
  String get connectedVehicleId => vehicle;
  final ops = <String>[];
  final speeds = <int?>[];
  final unexpectedRpm = <int>[];
  final rotations = <int>[];
  final vectors = <(int?, int?)>[];
  var time = 0;
  bool active = false;
  bool latched = false;
  bool wan = false;
  @override
  bool get remoteDrive => wan;
  bool permitted = true;
  Completer<void>? delay, delayedMaintain;
  @override
  Future<Map<String, dynamic>> driveRequest(
    String op,
    int revision,
    int tick,
    String direction, {
    ChassisMotion? motion,
    int? rpm,
  }) async {
    ops.add(op);
    if (op == 'begin' || op == 'maintain') {
      speeds.add(rpm);
    } else if (rpm != null) {
      unexpectedRpm.add(rpm);
    }
    if (direction == 'motion') {
      vectors.add((motion!.x, motion.y));
      rotations.add(motion.yaw);
    }
    if (op == 'maintain' && delayedMaintain != null) {
      await delayedMaintain!.future;
    }
    if (op == 'status' && delay != null) await delay!.future;
    if (op == 'estop') latched = true;
    if (op == 'clear') {
      latched = false;
      permitted = true;
    }
    if (op == 'begin') active = true;
    if (op == 'stop' || op == 'estop') active = false;
    return {
      'revision': 2,
      'ready': true,
      'accepted': true,
      'permitted': permitted && !latched,
      if (latched) 'challenge': 'test',
      'disable_failures': 0,
      'tick': ++time,
      'active': active,
      'mine': active,
      'phase': active ? 'running' : 'disarmed',
      'missing': 0,
      'guard': 5,
      'guard_missing': 0,
      'errors': 0,
      'estop': latched,
      'targets': [0, 0, 0, 0],
      'actual': [0, null, null, null],
    };
  }
}
