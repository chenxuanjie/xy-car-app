import 'package:flutter/material.dart';
import '../../theme/tokens.dart';

/// 滑块手柄：设计稿是空心圆环，这里按需求改成方块，边长 21（= 旧 14 的 1.5 倍）。
const double kSliderThumb = 21;

/// 极坐标滑杆（S1）。标签与读数在上，轨道在下。
class CcySlider extends StatelessWidget {
  const CcySlider({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.enabled = true,
    this.onCommit,
  });

  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;
  final ValueChanged<double>? onCommit;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final color = enabled ? T.accent : T.text3;
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth;
        final span = max - min;
        final ratio = span <= 0 ? 0.0 : ((value - min) / span).clamp(0.0, 1.0);
        void update(Offset local) {
          final t = (local.dx / width).clamp(0.0, 1.0);
          onChanged(min + span * t);
        }

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: enabled ? (d) => update(d.localPosition) : null,
          onHorizontalDragUpdate: enabled ? (d) => update(d.localPosition) : null,
          onHorizontalDragEnd: enabled && onCommit != null
              ? (_) => onCommit!(value)
              : null,
          child: MouseRegion(
            cursor: enabled
                ? SystemMouseCursors.resizeLeftRight
                : SystemMouseCursors.basic,
            child: SizedBox(
              height: 26,
              child: Stack(
                alignment: Alignment.centerLeft,
                children: [
                  Container(height: 3, color: T.grid),
                  Container(height: 3, width: width * ratio, color: color),
                  Positioned(
                    left: (width * ratio - kSliderThumb / 2)
                        .clamp(0.0, width - kSliderThumb),
                    child: Container(
                      width: kSliderThumb,
                      height: kSliderThumb,
                      decoration: BoxDecoration(
                        color: T.panel,
                        border: Border.all(color: color, width: 2),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 一行的「标签 + 读数 + 单位」（S1 / S6 共用）。
class CcyValueRow extends StatelessWidget {
  const CcyValueRow({
    super.key,
    required this.label,
    required this.value,
    this.unit,
    this.tone,
    this.stale,
  });

  final String label;
  final String value;
  final String? unit;
  final Color? tone;
  final String? stale;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        if (tone != null) ...[
          Container(width: 4, height: 4, color: tone),
          const SizedBox(width: 6),
        ],
        Expanded(
          child: Text(label, style: sans(11.5, T.text1)),
        ),
        if (stale != null && stale!.isNotEmpty) ...[
          Text(stale!, style: mono(8.5, T.warn, ls: 0.8)),
          const SizedBox(width: 8),
        ],
        Text(value, style: mono(15, T.text1, ls: 0.2)),
        if (unit != null && unit!.isNotEmpty) ...[
          const SizedBox(width: 3),
          Text(unit!, style: mono(8.5, T.text3, ls: 1.0)),
        ],
      ],
    );
  }
}

/// 双极标量（S1b）：以 0 为中心，左右两侧分别填充。
class CcyBipolarSlider extends StatelessWidget {
  const CcyBipolarSlider({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.enabled = true,
  });

  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final color = enabled ? T.accent : T.text3;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, box) {
            final width = box.maxWidth;
            final span = max - min;
            final ratio = span <= 0 ? 0.0 : ((value - min) / span).clamp(0.0, 1.0);
            final center = span == 0 ? 0.5 : (0 - min) / span;
            final left = width * (ratio < center ? ratio : center);
            final right = width * (ratio > center ? ratio : center);
            void update(Offset local) {
              final t = (local.dx / width).clamp(0.0, 1.0);
              onChanged(min + span * t);
            }
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: enabled ? (d) => update(d.localPosition) : null,
              onHorizontalDragUpdate:
                  enabled ? (d) => update(d.localPosition) : null,
              child: MouseRegion(
                cursor: enabled
                    ? SystemMouseCursors.resizeLeftRight
                    : SystemMouseCursors.basic,
                child: SizedBox(
                  height: 26,
                  child: Stack(
                    alignment: Alignment.centerLeft,
                    children: [
                      Container(height: 3, color: T.grid),
                      Positioned(
                        left: left,
                        child: Container(height: 3, width: right - left, color: color),
                      ),
                      Positioned(
                        left: width * center - 0.5,
                        child: Container(height: 9, width: 1, color: T.hair),
                      ),
                      Positioned(
                        left: (width * ratio - kSliderThumb / 2)
                            .clamp(0.0, width - kSliderThumb),
                        child: Container(
                          width: kSliderThumb,
                          height: kSliderThumb,
                          decoration: BoxDecoration(
                            color: T.panel,
                            border: Border.all(color: color, width: 2),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 2),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(min.toStringAsFixed(1), style: mono(8, T.text3, ls: 0.6)),
            Text('0', style: mono(8, T.text3, ls: 0.6)),
            Text(max.toStringAsFixed(1), style: mono(8, T.text3, ls: 0.6)),
          ],
        ),
      ],
    );
  }
}
