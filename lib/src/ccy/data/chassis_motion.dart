/// Axes are right, forward and counter-clockwise. Firmware limits wheel RPM.
class ChassisMotion {
  const ChassisMotion._(this.x, this.y, this.yaw);
  static const zero = ChassisMotion._(0, 0, 0);

  factory ChassisMotion(double x, double y, double yaw) {
    int axis(double v) => v.abs() < 0.08 ? 0 : (v.clamp(-1, 1) * 1000).round();
    return ChassisMotion._(axis(x), axis(y), axis(yaw));
  }

  final int x, y, yaw;
  bool get stopped => x == 0 && y == 0 && yaw == 0;
  Map<String, int> toJson() => {'x': x, 'y': y, 'yaw': yaw};
}
