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
    this.enabled = true,
    this.onRelease,
  });

  final String label;
  final int holdMs;
  final VoidCallback onPressed;
  final bool danger;
  final bool enabled;
  final VoidCallback? onRelease;

  @override
  State<CcyHoldAction> createState() => _CcyHoldActionState();
}

class _CcyHoldActionState extends State<CcyHoldAction>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  int? _pointer;
  bool _fired = false;
  void _cancel() {
    _pointer = null;
    _controller.reset();
    if (_fired) {
      _fired = false;
      widget.onRelease?.call();
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _cancel();
  }

  @override
  void didUpdateWidget(CcyHoldAction oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled || widget.label != oldWidget.label) _cancel();
  }

  late final AnimationController _controller =
      AnimationController(
        vsync: this,
        duration: Duration(milliseconds: widget.holdMs),
      )..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          if (_pointer == null || !widget.enabled) return;
          _fired = true;
          widget.onPressed();
          _controller.reset();
        }
      });

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = !widget.enabled
        ? T.text3
        : widget.danger
        ? T.danger
        : T.accent;
    return Listener(
      onPointerDown: (e) {
        if (!widget.enabled || _pointer != null || e.buttons != 1) return;
        _pointer = e.pointer;
        _controller.forward(from: 0);
      },
      onPointerMove: (e) {
        if (e.pointer == _pointer &&
            !(Offset.zero & context.size!).contains(e.localPosition)) {
          _cancel();
        }
      },
      onPointerUp: (e) {
        if (e.pointer == _pointer) _cancel();
      },
      onPointerCancel: (e) {
        if (e.pointer == _pointer) _cancel();
      },
      child: MouseRegion(
        cursor: widget.enabled
            ? SystemMouseCursors.click
            : SystemMouseCursors.forbidden,
        child: Container(
          height: 38,
          decoration: BoxDecoration(border: Border.all(color: color, width: 1)),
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
