import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import '../theme/type.dart';
import '../ui/ccy_button.dart';
import '../ui/option_row.dart';
import '../ui/settings_shell.dart';
import 'config_loader.dart';
import 'layout_draft.dart';
import 'module_card_view.dart';
import 'module_config.dart';

/// 最小可用设计器：左侧词表 + 中间预览 + 右侧检查器。
/// 只做「增删、排序、改绑定/命令/标签、导出」，不碰样式。
class ConfigDesignerPage extends StatefulWidget {
  const ConfigDesignerPage({super.key});

  @override
  State<ConfigDesignerPage> createState() => _ConfigDesignerPageState();
}

class _ConfigDesignerPageState extends State<ConfigDesignerPage> {
  LayoutDraft? _draft;
  ModuleRuntime? _runtime;
  Timer? _ticker;
  ModuleControl? _draggingControl;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final bundle = await const ConfigLoader().load(
      capabilitiesAsset: ConfigLoader.demoCapabilitiesPath,
      layoutAsset: ConfigLoader.demoLayoutPath,
    );
    if (!mounted) return;
    final draft = LayoutDraft(
      capabilities: bundle.capabilities,
      schemaJson: bundle.schemaJson,
      layoutJson: bundle.layoutJson,
    );
    final runtime = ModuleRuntime(bundle.capabilities);
    _ticker = Timer.periodic(const Duration(milliseconds: 400), (_) {
      runtime.updateTelemetry(
        speed: 0.4,
        battery: 22.4,
        extras: {'distance': 0.86, 'current': 12.4, 'temp': 36.5},
        channelRows: const [
          {'id': 'A', 'target': '1280', 'actual': '1274', 'state': 'RUN'},
          {'id': 'B', 'target': '1280', 'actual': '1281', 'state': 'RUN'},
          {'id': 'C', 'target': '0900', 'actual': '0855', 'state': 'DERATE'},
          {'id': 'D', 'target': '—', 'actual': '—', 'state': 'STALE'},
        ],
      );
    });
    setState(() {
      _draft = draft;
      _runtime = runtime;
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final draft = _draft;
    return CcyPageShell(
      title: '布局设计器',
      tag: 'DESIGNER',
      child: draft == null
          ? const Center(child: CircularProgressIndicator())
          : ListenableBuilder(
              listenable: draft,
              builder: (context, _) => Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(width: 280, child: _palette(draft)),
                  const VerticalDivider(width: 1, color: T.hair),
                  Expanded(child: _preview(draft)),
                  const VerticalDivider(width: 1, color: T.hair),
                  SizedBox(width: 300, child: _inspector(draft)),
                ],
              ),
            ),
    );
  }

  Widget _palette(LayoutDraft draft) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('词表 / KINDS', style: mono(8.5, T.text3, ls: 1.2)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final kind in _kindOrder)
                CcyButton(label: kind, onTap: () => draft.add(kind)),
            ],
          ),
          const SizedBox(height: 16),
          Text('控件 / CONTROLS', style: mono(8.5, T.text3, ls: 1.2)),
          const SizedBox(height: 6),
          for (var i = 0; i < draft.controls.length; i++) _controlRow(draft, i),
          if (draft.controls.isEmpty)
            Text('从上面点一个词表加入', style: sans(TS.micro, T.text3)),
        ],
      ),
    );
  }

  static const List<String> _kindOrder = [
    'slider',
    'slider_bipolar',
    'vector2',
    'segmented',
    'toggle',
    'readout',
    'channels',
    'threshold',
    'action',
  ];

  Widget _controlRow(LayoutDraft draft, int index) {
    final control = draft.controls[index];
    final selected = draft.selectedIndex == index;
    return GestureDetector(
      onTap: () => draft.select(index),
      behavior: HitTestBehavior.opaque,
      child: Container(
        margin: const EdgeInsets.only(bottom: 4),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? T.raised : T.panel,
          border: Border.all(color: selected ? T.accentEdge : T.hair),
        ),
        child: Row(
          children: [
            Text(
              (index + 1).toString().padLeft(2, '0'),
              style: mono(8.5, T.text3),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(control.kind, style: mono(9.5, T.text1, ls: 0.4)),
                  Text(
                    control.action ?? control.binding ?? '未绑定',
                    style: mono(8.5, T.text3, ls: 0.4),
                  ),
                ],
              ),
            ),
            _mini('↑', () => draft.move(index, -1)),
            _mini('↓', () => draft.move(index, 1)),
            _mini('×', () => draft.removeAt(index)),
          ],
        ),
      ),
    );
  }

  Widget _mini(String label, VoidCallback onTap) => GestureDetector(
    onTap: onTap,
    child: Container(
      width: 18,
      height: 18,
      margin: const EdgeInsets.only(left: 2),
      alignment: Alignment.center,
      decoration: BoxDecoration(border: Border.all(color: T.hair)),
      child: Text(label, style: mono(9, T.text2)),
    ),
  );

  Widget _preview(LayoutDraft draft) {
    final layout = parseLayout(draft.toJson());
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      child: Center(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 64, child: _blockStrip(draft)),
            const SizedBox(width: 14),
            SizedBox(
              width: 420,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ListenableBuilder(
                    listenable: _runtime!,
                    builder: (context, _) => ModuleCardView(
                      layout: layout,
                      card: layout.cards.first,
                      capabilities: draft.capabilities,
                      runtime: _runtime!,
                      highlightIndex: draft.selectedIndex,
                    ),
                  ),
                  const SizedBox(height: 12),
                  CcySection(
                    title: '校验结果',
                    tag: draft.validation.ok ? 'PASS' : 'FAIL',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          draft.validation.ok
                              ? '通过 · L1 结构 / L2 绑定 / L3 策略'
                              : '${draft.validation.issues.length} 个问题',
                          style: sans(
                            TS.caption,
                            draft.validation.ok ? T.ok : T.danger,
                          ),
                        ),
                        for (final issue in draft.validation.issues)
                          Text(
                            '${issue.code}  ${issue.message}',
                            style: sans(TS.micro, T.text2),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerRight,
                    child: CcyButton(
                      label: '导出 JSON',
                      primary: true,
                      onTap: () => _export(draft),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 卡片左侧的块：点选高亮；拖到别的块上即时重排（预览同步）。
  Widget _blockStrip(LayoutDraft draft) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < draft.controls.length; i++)
          DragTarget<int>(
            key: ValueKey('slot-$i'),
            onWillAcceptWithDetails: (details) {
              final control = _draggingControl;
              if (control == null) return false;
              final from = draft.indexOfControl(control);
              if (from < 0 || from == i) return false;
              draft.move(from, i - from);
              return true;
            },
            builder: (context, candidates, rejected) => _block(draft, i),
          ),
      ],
    );
  }

  Widget _block(LayoutDraft draft, int index) {
    final control = draft.controls[index];
    final selected = draft.selectedIndex == index;
    final isDragging = _draggingControl == control;
    Widget face({double opacity = 1}) => Opacity(
      opacity: opacity,
      child: Container(
        height: 44,
        width: 64,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? T.accent.withValues(alpha: 0.28) : T.panel,
          border: Border.all(color: selected ? T.accent : T.hair, width: 1),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              (index + 1).toString().padLeft(2, '0'),
              style: mono(8, T.text3, ls: 0.6),
            ),
            Text(
              _shortKind(control.kind),
              style: mono(8.5, selected ? T.text1 : T.text2, ls: 0.4),
            ),
          ],
        ),
      ),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Draggable<int>(
        data: index,
        dragAnchorStrategy: pointerDragAnchorStrategy,
        onDragStarted: () => setState(() => _draggingControl = control),
        onDragEnd: (_) => setState(() => _draggingControl = null),
        onDraggableCanceled: (_, _) =>
            setState(() => _draggingControl = null),
        feedback: Material(color: Colors.transparent, child: face(opacity: 0.9)),
        childWhenDragging: face(opacity: 0.25),
        child: GestureDetector(
          onTap: () => draft.select(index),
          child: face(opacity: isDragging ? 0.25 : 1),
        ),
      ),
    );
  }

  String _shortKind(String kind) => switch (kind) {
    'slider' => 'SLD',
    'slider_bipolar' => 'BIP',
    'vector2' => 'VEC',
    'segmented' => 'SEG',
    'toggle' => 'TOG',
    'readout' => 'OUT',
    'channels' => 'CH',
    'threshold' => 'THR',
    'action' => 'ACT',
    _ => kind,
  };

  Widget _inspector(LayoutDraft draft) {
    final control = draft.selected;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('检查器 / INSPECTOR', style: mono(8.5, T.text3, ls: 1.2)),
          const SizedBox(height: 8),
          if (control == null)
            Text('先选一个控件', style: sans(TS.micro, T.text3))
          else ...[
            Text('类型 · ${control.kind}', style: mono(9.5, T.text2)),
            const SizedBox(height: 10),
            if (control.kind == 'action')
              CcyOptionRow<String>(
                label: '命令 / ACTION',
                value: control.action,
                choices: [
                  for (final a in draft.capabilities.actions.values)
                    CcyChoice(a.id, a.title),
                ],
                onChanged: draft.updateAction,
              )
            else
              CcyOptionRow<String>(
                label: '绑定 / BINDING',
                value: control.binding,
                choices: [
                  for (final b in draft.bindingsFor(control.kind))
                    CcyChoice(b, draft.capabilities.properties[b]!.title),
                ],
                onChanged: draft.updateBinding,
              ),
            const SizedBox(height: 10),
            Text('标签 / LABEL', style: mono(8.5, T.text3, ls: 1.0)),
            const SizedBox(height: 4),
            Container(
              height: 32,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(border: Border.all(color: T.hair)),
              child: TextFormField(
                // 换选中项时要重建，否则会显示上一个控件的标签
                key: ValueKey('label-${draft.selectedIndex}'),
                initialValue: control.label ?? '',
                style: sans(11.5, T.text1),
                decoration: const InputDecoration(
                  border: InputBorder.none,
                  isDense: true,
                ),
                onFieldSubmitted: draft.updateLabel,
              ),
            ),
          ],
          const SizedBox(height: 16),
          Text('提示', style: mono(8.5, T.text3, ls: 1.0)),
          const SizedBox(height: 4),
          Text(
            '词表顺序固定，样式由渲染器决定；\n这里只决定「放什么、绑什么」。',
            style: sans(TS.micro, T.text3),
          ),
        ],
      ),
    );
  }

  void _export(LayoutDraft draft) {
    final text = const JsonEncoder.withIndent('  ').convert(draft.toJson());
    showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: T.panel,
        child: SizedBox(
          width: 560,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('layout.json', style: mono(9.5, T.text3, ls: 1.0)),
                const SizedBox(height: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 420),
                  child: SingleChildScrollView(
                    child: SelectableText(text, style: mono(9.5, T.text1, ls: 0.2)),
                  ),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: CcyButton(
                    label: '关闭',
                    onTap: () => Navigator.pop(context),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
