import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import 'ccy_button.dart';

/// 控件词汇表的共享视觉层：生产卡与配置卡都调这里，避免两套样式漂移。
/// 尺寸取自 ctl 设计稿（S1 标量 / S3 枚举 / S4 布尔 / S5 触发 / S6 遥测）。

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

/// 布尔（S4）：胶囊轨道 + 圆形滑块。
class CcyPillSwitch extends StatelessWidget {
  const CcyPillSwitch({
    super.key,
    required this.on,
    required this.onChanged,
    this.enabled = true,
  });

  final bool on;
  final ValueChanged<bool>? onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final interactive = enabled && onChanged != null;
    return GestureDetector(
      onTap: interactive ? () => onChanged!(!on) : null,
      child: MouseRegion(
        cursor:
            interactive ? SystemMouseCursors.click : SystemMouseCursors.basic,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 100),
          width: 38,
          height: 21,
          decoration: BoxDecoration(
            color: on ? T.accent : T.grid,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: interactive ? Colors.transparent : T.hair,
              width: 1,
            ),
          ),
          child: AnimatedAlign(
            duration: const Duration(milliseconds: 120),
            curve: Curves.easeOutCubic,
            alignment: on ? Alignment.centerRight : Alignment.centerLeft,
            child: Container(
              width: 15,
              height: 15,
              margin: const EdgeInsets.symmetric(horizontal: 3),
              decoration: BoxDecoration(
                color: on ? T.text1 : T.text2,
                shape: BoxShape.circle,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 枚举（S3）：每个选项独立成键，键间留 4px，右上角切角。
class CcySegmentedRow extends StatelessWidget {
  const CcySegmentedRow({
    super.key,
    required this.label,
    required this.options,
    required this.selectedIndex,
    required this.onChanged,
    this.enabled = true,
  });

  final String label;
  final List<String> options;
  final int selectedIndex;
  final ValueChanged<int>? onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: mono(8.5, T.text3, ls: 1.0)),
        const SizedBox(height: 6),
        Row(
          children: [
            for (var i = 0; i < options.length; i++) ...[
              if (i != 0) const SizedBox(width: 4),
              Expanded(
                child: _CutKey(
                  label: options[i],
                  selected: i == selectedIndex,
                  enabled: enabled,
                  onTap: enabled && onChanged != null
                      ? () => onChanged!(i)
                      : null,
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

/// 右上角切角的按键。
class _CutKey extends StatelessWidget {
  const _CutKey({
    required this.label,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool enabled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final fill = selected ? (enabled ? T.accent : T.text3) : Colors.transparent;
    final stroke = selected ? (enabled ? T.accent : T.text3) : T.hair;
    return GestureDetector(
      onTap: onTap,
      child: MouseRegion(
        cursor: onTap == null
            ? SystemMouseCursors.basic
            : SystemMouseCursors.click,
        child: CustomPaint(
          painter: _CutKeyPainter(fill: fill, stroke: stroke),
          child: ClipPath(
            clipper: const _CutTopRight(7),
            child: SizedBox(
              height: 28,
              child: Center(
                child: Text(
                  label,
                  style: sans(
                    11,
                    selected ? T.text1 : (enabled ? T.text2 : T.text3),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CutTopRight extends CustomClipper<Path> {
  const _CutTopRight(this.cut);
  final double cut;

  @override
  Path getClip(Size size) => Path()
    ..moveTo(0, 0)
    ..lineTo(size.width - cut, 0)
    ..lineTo(size.width, cut)
    ..lineTo(size.width, size.height)
    ..lineTo(0, size.height)
    ..close();

  @override
  bool shouldReclip(covariant _CutTopRight oldDelegate) =>
      oldDelegate.cut != cut;
}

class _CutKeyPainter extends CustomPainter {
  const _CutKeyPainter({required this.fill, required this.stroke});
  final Color fill;
  final Color stroke;

  @override
  void paint(Canvas canvas, Size size) {
    const cut = 7.0;
    Path path(double inset) {
      final l = inset, t = inset;
      final r = size.width - inset, b = size.height - inset;
      final c = cut - inset * 0.2929;
      return Path()
        ..moveTo(l, t)
        ..lineTo(r - c, t)
        ..lineTo(r, t + c)
        ..lineTo(r, b)
        ..lineTo(l, b)
        ..close();
    }

    if (fill.a > 0) {
      canvas.drawPath(path(0), Paint()..color = fill);
    }
    canvas.drawPath(
      path(0.5),
      Paint()
        ..color = stroke
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
  }

  @override
  bool shouldRepaint(covariant _CutKeyPainter old) =>
      old.fill != fill || old.stroke != stroke;
}

/// 瞬时触发（S5）：整行按钮；destructive 用红描边 + 红字。
class CcyActionButton extends StatelessWidget {
  const CcyActionButton({
    super.key,
    required this.label,
    this.hint,
    this.danger = false,
    this.onTap,
  });

  final String label;
  final String? hint;
  final bool danger;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final color = danger ? T.danger : T.text1;
    return GestureDetector(
      onTap: onTap,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        child: Container(
          height: 38,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: danger ? const Color(0x1ADE5B5B) : T.raised,
            border: Border.all(
              color: danger ? T.danger : T.hair,
              width: 1,
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: mono(11, enabled ? color : T.text3, ls: 0.6),
                ),
              ),
              if (hint != null)
                Text(
                  hint!,
                  style: mono(8.5, danger ? T.danger : T.text3, ls: 1.2),
                ),
            ],
          ),
        ),
      ),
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

/// 通道数组（S7）：表头 + 行。
class CcyChannelTable extends StatelessWidget {
  const CcyChannelTable({super.key, required this.rows});

  final List<Map<String, Object?>> rows;

  Color _stateColor(String state) => switch (state) {
    'RUN' => T.ok,
    'DERATE' => T.warn,
    'STALE' => T.text3,
    _ => T.text2,
  };

  @override
  Widget build(BuildContext context) {
    Widget cell(String text, {double flex = 2, Color? color, bool header = false}) =>
        Expanded(
          flex: (flex * 10).round(),
          child: Text(
            text,
            style: header
                ? mono(8.5, T.text3, ls: 1.0)
                : mono(11, color ?? T.text1, ls: 0.4),
            textAlign: TextAlign.left,
          ),
        );

    return Column(
      children: [
        Row(
          children: [
            cell('CH', flex: 1, header: true),
            cell('目标', header: true),
            cell('实际', header: true),
            cell('状态', header: true),
          ],
        ),
        const SizedBox(height: 4),
        for (final row in rows) ...[
          Container(height: 1, color: T.hairSoft),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              children: [
                cell('${row['id'] ?? ''}', flex: 1),
                cell('${row['target'] ?? '—'}'),
                cell('${row['actual'] ?? '—'}'),
                cell(
                  '${row['state'] ?? 'STALE'}',
                  color: _stateColor('${row['state'] ?? 'STALE'}'),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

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