import 'package:flutter/material.dart';

import '../theme/tokens.dart';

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
