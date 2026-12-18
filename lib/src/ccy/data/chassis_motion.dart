import 'dart:math' as math;

/// Axes are right, forward and counter-clockwise. Firmware limits wheel RPM.
class ChassisMotion {
  const ChassisMotion._(this.x, this.y, this.yaw);
  static const zero = ChassisMotion._(0, 0, 0);

  factory ChassisMotion(double x, double y, double yaw) {
    int axis(double v) => v.abs() < 0.08 ? 0 : (v.clamp(-1, 1) * 1000).round();
    return ChassisMotion._(axis(x), axis(y), axis(yaw));
  }

  // Match the measured 78 mm wheels, 140 mm wheelbase and 350 mm track.
  static const metresPerSecondPerRpm = math.pi * 0.078 / 60;
  static const radiansPerSecondPerRpm =
      metresPerSecondPerRpm / ((0.140 + 0.350) / 2);

  /// Keep the MCU wheel limit constant throughout a press. Scale only the
  /// requested axes, including when a diagonal key pair has length > 1.
  ChassisMotion limited(int rpm, int linearRpm, int turnRpm) {
    if (linearRpm == rpm && turnRpm == rpm) return this;
    final length = math.sqrt(x * x + y * y);
    final scale = linearRpm / rpm * 1000 / math.max(1000.0, length);
    return ChassisMotion._(
      (x * scale).truncate(),
      (y * scale).truncate(),
      yaw * turnRpm ~/ rpm,
    );
  }

  final int x, y, yaw;
  bool get stopped => x == 0 && y == 0 && yaw == 0;
  Map<String, int> toJson() => {'x': x, 'y': y, 'yaw': yaw};
}
