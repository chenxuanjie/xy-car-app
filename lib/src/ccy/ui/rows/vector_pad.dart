import 'dart:async';
import 'package:flutter/gestures.dart';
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
    this.enabled = true,
    this.onStart,
    this.onRelease,
  });

  final double x;
  final double y;
  final void Function(double x, double y) onChanged;
  final double size;
  final bool enabled;
  final VoidCallback? onStart, onRelease;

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

    final surface = MouseRegion(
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
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (onRelease != null)
          _HeldPad(pad: this, child: surface)
        else
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) => _set(d.localPosition),
            onPanUpdate: (d) => _set(d.localPosition),
            child: surface,
          ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            children: [
              readout('X / 横向', x),
              const SizedBox(height: 6),
              readout('Y / 纵向', y),
              if (onRelease != null) ...[
                const SizedBox(height: 7),
                Text('按住 350 ms\n松手即停', style: sans(9, T.text3)),
              ],
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: CcyButton(
                  label: '回中',
                  onTap: !enabled ? null : onRelease ?? () => onChanged(0, 0),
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

class _HeldPad extends StatefulWidget {
  const _HeldPad({required this.pad, required this.child});
  final CcyVectorPad pad;
  final Widget child;

  @override
  State<_HeldPad> createState() => _HeldPadState();
}

class _HeldPadState extends State<_HeldPad> with WidgetsBindingObserver {
  int? pointer;
  Timer? timer;
  bool started = false;
  Offset position = Offset.zero;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  void stop() {
    timer?.cancel();
    pointer = null;
    if (started) widget.pad.onRelease!();
    started = false;
  }

  @override
  void didUpdateWidget(_HeldPad oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.pad.enabled) stop();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) stop();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (e) {
      if (!widget.pad.enabled || pointer != null || e.buttons != 1) return;
      pointer = e.pointer;
      position = e.localPosition;
      timer = Timer(const Duration(milliseconds: 350), () {
        if (!mounted || pointer == null || !widget.pad.enabled) return;
        started = true;
        widget.pad.onStart!();
        widget.pad._set(position);
      });
    },
    onPointerMove: (e) {
      if (pointer != e.pointer) return;
      position = e.localPosition;
      if (e.buttons != 1 || !(Offset.zero & context.size!).contains(position)) {
        stop();
      } else if (started) {
        widget.pad._set(position);
      }
    },
    onPointerUp: (e) {
      if (pointer == e.pointer) stop();
    },
    onPointerCancel: (e) {
      if (pointer == e.pointer) stop();
    },
    onPointerSignal: (_) => stop(),
    child: RawGestureDetector(
      gestures: {
        if (widget.pad.enabled)
          EagerGestureRecognizer:
              GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
                EagerGestureRecognizer.new,
                (_) {},
              ),
      },
      child: widget.child,
    ),
  );
}

class _PadPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = T.hair
      ..strokeWidth = 1;
    canvas.drawLine(
      Offset(size.width / 2, 0),
      Offset(size.width / 2, size.height),
      p,
    );
    canvas.drawLine(
      Offset(0, size.height / 2),
      Offset(size.width, size.height / 2),
      p,
    );
    canvas.drawRect(Offset.zero & size, p..color = T.hairSoft);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
