import 'package:flutter/material.dart';
import '../../theme/tokens.dart';

/// 保压触发（S5 保压）：按住进度填满才触发。
class CcyHoldAction extends StatefulWidget {
  const CcyHoldAction({
    super.key,
    required this.label,
    required this.holdMs,
    required this.onPressed,
    this.danger = false,
  });

  final String label;
  final int holdMs;
  final VoidCallback onPressed;
  final bool danger;

  @override
  State<CcyHoldAction> createState() => _CcyHoldActionState();
}

class _CcyHoldActionState extends State<CcyHoldAction>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: widget.holdMs),
  )..addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        widget.onPressed();
        _controller.reset();
      }
    });

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.danger ? T.danger : T.accent;
    return Listener(
      onPointerDown: (_) => _controller.forward(),
      onPointerUp: (_) => _controller.stop(),
      onPointerCancel: (_) => _controller.stop(),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Container(
          height: 38,
          decoration: BoxDecoration(
            border: Border.all(color: color, width: 1),
          ),
          child: Stack(
            children: [
              AnimatedBuilder(
                animation: _controller,
                builder: (context, _) => FractionallySizedBox(
                  widthFactor: _controller.value,
                  child: Container(color: color.withValues(alpha: 0.28)),
                ),
              ),
              Positioned.fill(
                child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Text(
                        widget.label,
                        style: mono(11, T.text1, ls: 0.6),
                      ),
                    ),
                    Text(
                      'HOLD ${widget.holdMs}ms',
                      style: mono(8.5, T.text3, ls: 1.0),
                    ),
                  ],
                ),
              ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
