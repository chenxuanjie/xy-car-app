import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import '../theme/type.dart';
import '../ui/ccy_button.dart';
import '../ui/kit.dart';
import 'module_config.dart';

/// 把一份 layout 渲染成 CCY 卡片。运行时只认控件词表，不解释业务语义。
class ModuleCardView extends StatelessWidget {
  const ModuleCardView({
    super.key,
    required this.layout,
    required this.card,
    required this.capabilities,
    required this.runtime,
  });

  final ModuleLayout layout;
  final ModuleCard card;
  final Capabilities capabilities;
  final ModuleRuntime runtime;

  @override
  Widget build(BuildContext context) {
    return CutBox(
      cut: 14,
      fill: T.panel,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: T.hair, width: 1)),
            ),
            child: Row(
              children: [
                Container(width: 2, height: 12, color: T.accent),
                const SizedBox(width: 8),
                Text(
                  layout.title ?? capabilities.title,
                  style: sans(TS.caption, T.text1, w: FontWeight.w600),
                ),
                const Spacer(),
                Text(
                  'CFG v${layout.version}',
                  style: mono(TS.micro, T.text3, ls: 1.2),
                ),
              ],
            ),
          ),
          for (final control in card.controls) _control(context, control),
        ],
      ),
    );
  }

  Widget _control(BuildContext context, ModuleControl control) {
    final label = control.label ?? '';
    switch (control.kind) {
      case 'slider':
        final cap = capabilities.properties[control.binding]!;
        final value = runtime.number(cap.id);
        return _row(
          label: label.isEmpty ? cap.title : label,
          trailing: Text(
            '${_fmt(value)}${cap.unit == null ? '' : ' ${cap.unit}'}',
            style: mono(TS.caption, T.text1, ls: 0.4),
          ),
          child: _CcySlider(
            value: value,
            min: cap.minimum ?? 0,
            max: cap.maximum ?? 1,
            onChanged: (v) => runtime.setNumber(cap.id, v),
          ),
        );
      case 'toggle':
        final cap = capabilities.properties[control.binding]!;
        return SizedBox(
          height: 42,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label.isEmpty ? cap.title : label,
                    style: sans(TS.caption, T.text2),
                  ),
                ),
                CcySwitch(
                  on: runtime.flag(cap.id),
                  onChanged: (v) => runtime.setFlag(cap.id, v),
                ),
              ],
            ),
          ),
        );
      case 'segmented':
        final cap = capabilities.properties[control.binding]!;
        final current = runtime.text(cap.id);
        return SizedBox(
          height: 42,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label.isEmpty ? cap.title : label,
                    style: sans(TS.caption, T.text2),
                  ),
                ),
                Container(
                  height: 24,
                  decoration: BoxDecoration(
                    border: Border.all(color: T.hair, width: 1),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < cap.enumValues.length; i++)
                        GestureDetector(
                          onTap: () => runtime.setText(cap.id, cap.enumValues[i]),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            alignment: Alignment.center,
                            color: current == cap.enumValues[i]
                                ? T.accent.withValues(alpha: 0.38)
                                : Colors.transparent,
                            child: Text(
                              i < cap.enumNames.length
                                  ? cap.enumNames[i]
                                  : cap.enumValues[i],
                              style: sans(
                                TS.micro,
                                current == cap.enumValues[i]
                                    ? T.text1
                                    : T.text3,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      case 'readout':
        final cap = capabilities.properties[control.binding]!;
        return SizedBox(
          height: 34,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label.isEmpty ? cap.title : label,
                    style: sans(TS.micro, T.text3),
                  ),
                ),
                Text(
                  '${_fmt(runtime.number(cap.id))}${cap.unit == null ? '' : ' ${cap.unit}'}',
                  style: mono(TS.caption, T.text2, ls: 0.4),
                ),
              ],
            ),
          ),
        );
      case 'action':
        final action = capabilities.actions[control.action];
        if (action == null) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label.isEmpty ? action.title : label,
                  style: sans(TS.caption, T.text2),
                ),
              ),
              CcyButton(
                label: action.title,
                primary: action.danger,
                icon: action.danger ? Icons.warning_amber_rounded : null,
                onTap: () => runtime.run(action.id),
              ),
            ],
          ),
        );
      default:
        return const SizedBox.shrink();
    }
  }

  Widget _row({
    required String label,
    required Widget trailing,
    required Widget child,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(label, style: sans(TS.caption, T.text2))),
              trailing,
            ],
          ),
          const SizedBox(height: 6),
          child,
        ],
      ),
    );
  }

  static String _fmt(double value) {
    final fixed = value.toStringAsFixed(2);
    return fixed.endsWith('0') ? fixed.substring(0, fixed.length - 1) : fixed;
  }
}

class _CcySlider extends StatelessWidget {
  const _CcySlider({
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth;
        final ratio =
            max == min ? 0.0 : ((value - min) / (max - min)).clamp(0.0, 1.0);
        void update(Offset local) {
          final t = (local.dx / width).clamp(0.0, 1.0);
          onChanged(min + (max - min) * t);
        }

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => update(d.localPosition),
          onHorizontalDragUpdate: (d) => update(d.localPosition),
          child: SizedBox(
            height: 20,
            child: Stack(
              alignment: Alignment.centerLeft,
              children: [
                Container(height: 2, color: T.hair),
                Container(height: 2, width: width * ratio, color: T.accent),
                Positioned(
                  left: (width * ratio - 5).clamp(0.0, width - 10),
                  child: Container(width: 10, height: 10, color: T.accent),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
