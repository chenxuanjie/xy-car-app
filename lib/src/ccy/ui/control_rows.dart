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

/// 枚举（S3）：整组描边、等分格子、选中格填强调色。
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
        Container(
          height: 28,
          decoration: BoxDecoration(
            border: Border.all(color: T.hair, width: 1),
          ),
          child: Row(
            children: [
              for (var i = 0; i < options.length; i++)
                Expanded(
                  child: GestureDetector(
                    onTap: enabled && onChanged != null
                        ? () => onChanged!(i)
                        : null,
                    child: Container(
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: i == selectedIndex
                            ? (enabled ? T.accent : T.text3)
                            : Colors.transparent,
                        border: i == 0
                            ? null
                            : const Border(
                                left: BorderSide(color: T.hair, width: 1),
                              ),
                      ),
                      child: Text(
                        options[i],
                        style: sans(
                          11,
                          i == selectedIndex ? T.text1 : T.text2,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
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

/// 阈值对（S8）：双方形手柄，中间区间高亮。
class CcyThresholdBar extends StatelessWidget {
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
  Widget build(BuildContext context) {
    const handle = 12.0;
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth;
        final span = max - min;
        double r(double v) => span <= 0 ? 0 : ((v - min) / span).clamp(0.0, 1.0);

        Widget h(double v, Color c) => Positioned(
          left: (width * r(v) - handle / 2).clamp(0.0, width - handle),
          child: Container(
            width: handle,
            height: 16,
            decoration: BoxDecoration(color: T.panel, border: Border.all(color: c, width: 2)),
          ),
        );

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 22,
              child: Stack(
                alignment: Alignment.centerLeft,
                children: [
                  Container(height: 3, color: T.grid),
                  Positioned(
                    left: width * r(low),
                    child: Container(width: width * (r(high) - r(low)), height: 3, color: T.warn),
                  ),
                  h(low, T.text1),
                  h(high, T.danger),
                ],
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(min.toStringAsFixed(0), style: mono(8, T.text3, ls: 0.6)),
                Text('告警 ${low.toStringAsFixed(1)}', style: mono(8, T.warn, ls: 0.6)),
                Text('停机 ${high.toStringAsFixed(1)}', style: mono(8, T.danger, ls: 0.6)),
                Text(max.toStringAsFixed(0), style: mono(8, T.text3, ls: 0.6)),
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
    return GestureDetector(
      onTapDown: (_) => _controller.forward(),
      onTapUp: (_) => _controller.stop(),
      onTapCancel: () => _controller.stop(),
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
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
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
            ],
          ),
        ),
      ),
    );
  }
}
