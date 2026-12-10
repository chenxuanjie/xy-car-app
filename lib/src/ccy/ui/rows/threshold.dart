import 'package:flutter/material.dart';
import '../../theme/tokens.dart';

/// 阈值对（S8）：两个方形手柄，可分别拖动；中间区间高亮。
class CcyThresholdBar extends StatefulWidget {
  const CcyThresholdBar({
    super.key,
    required this.low,
    required this.high,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  final double low;
  final double high;
  final double min;
  final double max;
  final void Function(double low, double high) onChanged;

  @override
  State<CcyThresholdBar> createState() => _CcyThresholdBarState();
}

class _CcyThresholdBarState extends State<CcyThresholdBar> {
  int? _active;
  double _width = 0;

  double _ratio(double v) {
    final span = widget.max - widget.min;
    return span <= 0 ? 0 : ((v - widget.min) / span).clamp(0.0, 1.0);
  }

  void _start(Offset local) {
    final t = (local.dx / _width).clamp(0.0, 1.0);
    final dl = (t - _ratio(widget.low)).abs();
    final dh = (t - _ratio(widget.high)).abs();
    setState(() => _active = dl <= dh ? 0 : 1);
    _move(t);
  }

  void _move(double t) {
    final span = widget.max - widget.min;
    final value = widget.min + span * t;
    final gap = span * 0.02;
    if (_active == 0) {
      final next = value.clamp(widget.min, widget.high - gap);
      widget.onChanged(next, widget.high);
    } else if (_active == 1) {
      final next = value.clamp(widget.low + gap, widget.max);
      widget.onChanged(widget.low, next);
    }
  }

  @override
  Widget build(BuildContext context) {
    const handle = 12.0;
    return LayoutBuilder(
      builder: (context, box) {
        _width = box.maxWidth;
        final width = _width;
        final lowX = width * _ratio(widget.low);
        final highX = width * _ratio(widget.high);

        Widget h(double x, Color c) => Positioned(
          left: (x - handle / 2).clamp(0.0, width - handle),
          child: Container(
            width: handle,
            height: 16,
            decoration: BoxDecoration(
              color: T.panel,
              border: Border.all(color: c, width: 2),
            ),
          ),
        );

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (d) => _start(d.localPosition),
              onHorizontalDragStart: (d) => _start(d.localPosition),
              onHorizontalDragUpdate: (d) =>
                  _move((d.localPosition.dx / width).clamp(0.0, 1.0)),
              onHorizontalDragEnd: (_) => setState(() => _active = null),
              child: MouseRegion(
                cursor: SystemMouseCursors.resizeLeftRight,
                child: SizedBox(
                  height: 24,
                  child: Stack(
                    alignment: Alignment.centerLeft,
                    children: [
                      Container(height: 3, color: T.grid),
                      Positioned(
                        left: lowX,
                        child: Container(
                          width: (highX - lowX).clamp(0.0, width),
                          height: 3,
                          color: T.warn,
                        ),
                      ),
                      h(lowX, T.text1),
                      h(highX, T.danger),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 2),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(widget.min.toStringAsFixed(0), style: mono(8, T.text3, ls: 0.6)),
                Text('告警 ${widget.low.toStringAsFixed(1)}', style: mono(8, T.warn, ls: 0.6)),
                Text('停机 ${widget.high.toStringAsFixed(1)}', style: mono(8, T.danger, ls: 0.6)),
                Text(widget.max.toStringAsFixed(0), style: mono(8, T.text3, ls: 0.6)),
              ],
            ),
          ],
        );
      },
    );
  }
}
