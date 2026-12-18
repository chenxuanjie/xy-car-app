import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import '../theme/type.dart';
import '../ui/control_rows.dart';
import '../ui/kit.dart';
import 'card_runtime.dart';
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
    this.highlightIndex,
    this.frameless = false,
  });

  final ModuleLayout layout;
  final ModuleCard card;
  final Capabilities capabilities;
  final CardRuntime runtime;

  /// 设计器用：高亮第 N 个控件的外边缘（不占布局）。
  final int? highlightIndex;

  /// true 时只出控件列表，不带切角外壳与标题（生产卡内嵌用）。
  final bool frameless;

  @override
  Widget build(BuildContext context) {
    final body = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < card.controls.length; i++)
          Container(
            foregroundDecoration: i == highlightIndex
                ? BoxDecoration(
                    border: Border.all(color: T.accent, width: 1),
                  )
                : null,
            child: _control(card.controls[i]),
          ),
      ],
    );
    if (frameless) return body;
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
          body,
        ],
      ),
    );
  }

  Widget _control(ModuleControl control) {
    final label = control.label ?? '';
    switch (control.kind) {
      case 'slider':
        final cap = capabilities.properties[control.binding]!;
        return _padded(
          Column(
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
      case 'slider_bipolar':
        final cap = capabilities.properties[control.binding]!;
        final v = runtime.number(cap.id);
        return _padded(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CcyValueRow(
                label: label.isEmpty ? cap.title : label,
                value: (v >= 0 ? '+' : '') + _fmt(v),
                unit: cap.unit,
              ),
              const SizedBox(height: 6),
              CcyBipolarSlider(
                value: v,
                min: cap.minimum ?? -1,
                max: cap.maximum ?? 1,
                onChanged: (nv) => runtime.setNumber(cap.id, nv),
              ),
            ],
          ),
        );
      case 'vector2':
        final cap = capabilities.properties[control.binding]!;
        final v = runtime.vector(cap.id);
        return _padded(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                label.isEmpty ? cap.title : label,
                style: mono(8.5, T.text3, ls: 1.0),
              ),
              const SizedBox(height: 6),
              CcyVectorPad(
                enabled: !runtime.holdVector(cap.id) || runtime.available(cap.id),
                onStart: runtime.holdVector(cap.id) ? () => runtime.run(cap.id) : null,
                onRelease: runtime.holdVector(cap.id) ? () => runtime.release(cap.id) : null,
                x: v['x']!,
                y: v['y']!,
                onChanged: (x, y) => runtime.setVector(cap.id, x, y),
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
        return _padded(
          CcySegmentedRow(
            label: label.isEmpty ? cap.title : label,
            options: names,
            selectedIndex: current,
            enabled: runtime.available(cap.id),
            onChanged: (i) => runtime.setText(cap.id, cap.enumValues[i]),
          ),
        );
      case 'readout':
        final cap = capabilities.properties[control.binding]!;
        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 7, 12, 7),
          child: CcyValueRow(
            label: label.isEmpty ? cap.title : label,
            value: _fmt(runtime.number(cap.id), integer: cap.type == 'integer'),
            unit: cap.unit,
            tone: T.ok,
          ),
        );
      case 'channels':
        final cap = capabilities.properties[control.binding]!;
        return _padded(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                label.isEmpty ? cap.title : label,
                style: mono(8.5, T.text3, ls: 1.0),
              ),
              const SizedBox(height: 6),
              CcyChannelTable(rows: runtime.channels(cap.id)),
            ],
          ),
        );
      case 'threshold':
        final cap = capabilities.properties[control.binding]!;
        final pair = runtime.pair(cap.id);
        return _padded(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                label.isEmpty ? cap.title : label,
                style: mono(8.5, T.text3, ls: 1.0),
              ),
              const SizedBox(height: 6),
              CcyThresholdBar(
                low: pair['low']!,
                high: pair['high']!,
                min: cap.minimum ?? 0,
                max: cap.maximum ?? 1,
                onChanged: (low, high) => runtime.setPair(cap.id, low, high),
              ),
            ],
          ),
        );
      case 'action':
        final action = capabilities.actions[control.action];
        if (action == null || !runtime.visible(action.id)) return const SizedBox.shrink();
        final title = label.isEmpty ? action.title : label;
        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
          child: action.hold
              ? CcyHoldAction(
                  label: title,
                  holdMs: 800,
                  enabled: runtime.available(action.id),
                  onRelease: () => runtime.release(action.id),
                  danger: action.danger,
                  onPressed: () => runtime.run(action.id),
                )
              : CcyActionButton(
                  label: title,
                  hint: action.id == 'stop_now' ? 'E-STOP' : action.danger ? 'DESTRUCTIVE' : 'PRESS',
                  danger: action.danger || action.id == 'stop_now',
                  onTap: runtime.available(action.id) ? () => runtime.run(action.id) : null,
                ),
        );
      default:
        return const SizedBox.shrink();
    }
  }

  Widget _padded(Widget child) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
    child: child,
  );

  static String _fmt(double value, {bool integer = false}) {
    if (!value.isFinite) return "—";
    if (integer) return value.toStringAsFixed(0);
    final fixed = value.toStringAsFixed(2);
    return fixed.endsWith('0') ? fixed.substring(0, fixed.length - 1) : fixed;
  }
}


/// 内嵌到生产模块卡里的控件列表（无外壳）。
class ModuleCardBody extends StatelessWidget {
  const ModuleCardBody({
    super.key,
    required this.layout,
    required this.card,
    required this.capabilities,
    required this.runtime,
  });

  final ModuleLayout layout;
  final ModuleCard card;
  final Capabilities capabilities;
  final CardRuntime runtime;

  @override
  Widget build(BuildContext context) => ModuleCardView(
    layout: layout,
    card: card,
    capabilities: capabilities,
    runtime: runtime,
    frameless: true,
  );
}
