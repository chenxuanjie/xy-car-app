import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import '../theme/type.dart';
import '../ui/control_rows.dart';
import '../ui/kit.dart';
import 'module_config.dart';

/// 把一份 layout 渲染成 CCY 卡片。
/// 视觉全部来自 control_rows（与生产卡共用），这里只做 kind → 组件的分派。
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
          for (final control in card.controls) _control(control),
        ],
      ),
    );
  }

  Widget _control(ModuleControl control) {
    final label = control.label ?? '';
    switch (control.kind) {
      case 'slider':
        final cap = capabilities.properties[control.binding]!;
        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CcyValueRow(
                label: label.isEmpty ? cap.title : label,
                value: _fmt(runtime.number(cap.id)),
                unit: cap.unit,
              ),
              const SizedBox(height: 6),
              CcySlider(
                value: runtime.number(cap.id),
                min: cap.minimum ?? 0,
                max: cap.maximum ?? 1,
                onChanged: (v) => runtime.setNumber(cap.id, v),
              ),
            ],
          ),
        );
      case 'toggle':
        final cap = capabilities.properties[control.binding]!;
        return SizedBox(
          height: 38,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label.isEmpty ? cap.title : label,
                    style: sans(11.5, T.text1),
                  ),
                ),
                CcyPillSwitch(
                  on: runtime.flag(cap.id),
                  onChanged: (v) => runtime.setFlag(cap.id, v),
                ),
              ],
            ),
          ),
        );
      case 'segmented':
        final cap = capabilities.properties[control.binding]!;
        final names = [
          for (var i = 0; i < cap.enumValues.length; i++)
            i < cap.enumNames.length ? cap.enumNames[i] : cap.enumValues[i],
        ];
        final current = cap.enumValues.indexOf(runtime.text(cap.id));
        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: CcySegmentedRow(
            label: label.isEmpty ? cap.title : label,
            options: names,
            selectedIndex: current,
            onChanged: (i) => runtime.setText(cap.id, cap.enumValues[i]),
          ),
        );
      case 'readout':
        final cap = capabilities.properties[control.binding]!;
        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 7, 12, 7),
          child: CcyValueRow(
            label: label.isEmpty ? cap.title : label,
            value: _fmt(runtime.number(cap.id)),
            unit: cap.unit,
            tone: T.ok,
          ),
        );
      case 'action':
        final action = capabilities.actions[control.action];
        if (action == null) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
          child: CcyActionButton(
            label: label.isEmpty ? action.title : label,
            hint: action.danger ? 'DESTRUCTIVE' : 'PRESS',
            danger: action.danger,
            onTap: () => runtime.run(action.id),
          ),
        );
      default:
        return const SizedBox.shrink();
    }
  }

  static String _fmt(double value) {
    final fixed = value.toStringAsFixed(2);
    return fixed.endsWith('0') ? fixed.substring(0, fixed.length - 1) : fixed;
  }
}
