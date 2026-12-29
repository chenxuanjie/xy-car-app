import 'package:flutter/material.dart';

import '../config/drive_card_runtime.dart';
import '../theme/tokens.dart';
import 'rows/scalar.dart';

class MotionSettings extends StatefulWidget {
  const MotionSettings(this.drive, {super.key});
  final DriveCardRuntime drive;

  @override
  State<MotionSettings> createState() => _MotionSettingsState();
}

class _MotionSettingsState extends State<MotionSettings> {
  bool expanded = false;
  DriveCardRuntime get drive => widget.drive;

  Widget _slider(int current, int max, ValueChanged<double> update) =>
      CcySlider(
        min: DriveCardRuntime.minRpm.toDouble(),
        max: max.toDouble(),
        value: current.toDouble(),
        enabled: drive.canSetRpm && max > DriveCardRuntime.minRpm,
        onChanged: update,
      );

  @override
  Widget build(BuildContext context) {
    final linear = drive.linearSpeed.toStringAsFixed(3);
    final angular = drive.angularSpeed.toStringAsFixed(3);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CcyValueRow(
            label: '单轮目标上限',
            value: drive.rpm.toString(),
            unit: 'RPM',
            tone: T.accent,
          ),
          _slider(drive.rpm, DriveCardRuntime.maxRpm, drive.setRpm),
          InkWell(
            onTap: drive.canSetRpm
                ? () => setState(() => expanded = !expanded)
                : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Text('运动参数', style: sans(11, T.accent)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      expanded ? '理论上限' : '$linear m/s  ·  $angular rad/s',
                      textAlign: TextAlign.right,
                      style: sans(10, T.text2),
                    ),
                  ),
                  Icon(
                    expanded ? Icons.expand_less : Icons.expand_more,
                    size: 16,
                    color: T.text2,
                  ),
                ],
              ),
            ),
          ),
          if (expanded) ...[
            CcyValueRow(label: '平移速度', value: linear, unit: 'm/s'),
            _slider(
              drive.linearRpm,
              drive.rpm,
              (v) => drive.setAxisRpm(v, turn: false),
            ),
            CcyValueRow(label: '旋转速度', value: angular, unit: 'rad/s'),
            _slider(
              drive.turnRpm,
              drive.rpm,
              (v) => drive.setAxisRpm(v, turn: true),
            ),
            Row(
              children: [
                Expanded(
                  child: Text(
                    drive.linked ? '两轴跟随总上限' : '已单独调速',
                    style: sans(10, T.text2),
                  ),
                ),
                TextButton(
                  onPressed: drive.canSetRpm && !drive.linked
                      ? drive.linkSpeeds
                      : null,
                  child: Text(
                    '恢复联动',
                    style: sans(
                      11,
                      drive.canSetRpm && !drive.linked ? T.accent : T.text3,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
