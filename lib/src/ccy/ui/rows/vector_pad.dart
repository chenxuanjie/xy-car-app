import 'package:flutter/material.dart';
import '../../theme/tokens.dart';
import '../ccy_button.dart';

/// 二维向量（S2）：方形操作区 + 方形游标 + 右侧读数。
class CcyVectorPad extends StatelessWidget {
  const CcyVectorPad({
    super.key,
    required this.x,
    required this.y,
    required this.onChanged,
    this.size = 132,
  });

  final double x;
  final double y;
  final void Function(double x, double y) onChanged;
  final double size;

  @override
  Widget build(BuildContext context) {
    Widget readout(String label, double v) => Row(
      children: [
        Expanded(child: Text(label, style: sans(9.5, T.text3))),
        Text(
          '${v >= 0 ? '+' : ''}${v.toStringAsFixed(2)}',
          style: mono(11, T.text1, ls: 0.4),
        ),
      ],
    );

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => _set(d.localPosition),
          onPanUpdate: (d) => _set(d.localPosition),
          child: MouseRegion(
            cursor: SystemMouseCursors.precise,
            child: Container(
              width: size,
              height: size,
              color: T.raised,
              child: CustomPaint(
                painter: _PadPainter(),
                child: Stack(
                  children: [
                    Positioned(
                      left: (size / 2) * (1 + x) - 5,
                      top: (size / 2) * (1 - y) - 5,
                      child: Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: T.accent,
                          border: Border.all(color: T.text1, width: 1),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            children: [
              readout('X / 横向', x),
              const SizedBox(height: 6),
              readout('Y / 纵向', y),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: CcyButton(
                  label: '回中',
                  onTap: () => onChanged(0, 0),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  void _set(Offset local) {
    final nx = ((local.dx / size) * 2 - 1).clamp(-1.0, 1.0);
    final ny = (1 - (local.dy / size) * 2).clamp(-1.0, 1.0);
    onChanged(nx, ny);
  }
}

class _PadPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = T.hair
      ..strokeWidth = 1;
    canvas.drawLine(Offset(size.width / 2, 0), Offset(size.width / 2, size.height), p);
    canvas.drawLine(Offset(0, size.height / 2), Offset(size.width, size.height / 2), p);
    canvas.drawRect(Offset.zero & size, p..color = T.hairSoft);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
