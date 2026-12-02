import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import '../theme/type.dart';

/// 下拉框方向：
///   popup  —— 右侧小切角块，点开浮层菜单
///   inline —— 整个控件原地展开成选项列表
enum CcySelectStyle { popup, inline }

const String _styleName = String.fromEnvironment(
  'CCY_SELECT_STYLE',
  defaultValue: 'popup',
);

CcySelectStyle get ccySelectStyle => _styleName == 'inline'
    ? CcySelectStyle.inline
    : CcySelectStyle.popup;

class CcyChoice<V> {
  const CcyChoice(this.value, this.label);
  final V value;
  final String label;
}

/// 一行「标签 + 下拉值」，替换 Material 的 ListTile + DropdownButton 组合。
class CcyOptionRow<V> extends StatefulWidget {
  const CcyOptionRow({
    super.key,
    required this.label,
    required this.value,
    required this.choices,
    required this.onChanged,
    this.hint,
  });

  final String label;
  final V? value;
  final List<CcyChoice<V>> choices;
  final ValueChanged<V>? onChanged;
  final String? hint;

  @override
  State<CcyOptionRow<V>> createState() => _CcyOptionRowState<V>();
}

class _CcyOptionRowState<V> extends State<CcyOptionRow<V>> {
  bool _open = false;

  String get _current {
    for (final c in widget.choices) {
      if (c.value == widget.value) return c.label;
    }
    return widget.hint ?? '—';
  }

  bool get _enabled => widget.onChanged != null;

  @override
  Widget build(BuildContext context) {
    final inline = ccySelectStyle == CcySelectStyle.inline;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: !_enabled
              ? null
              : () {
                  if (inline) {
                    setState(() => _open = !_open);
                  } else {
                    _popup(context);
                  }
                },
          child: SizedBox(
            height: 42,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.label,
                      style: sans(TS.caption, _enabled ? T.text2 : T.text3),
                    ),
                  ),
                  if (inline)
                    Row(
                      children: [
                        Text(_current, style: sans(TS.caption, _enabled ? T.text1 : T.text3)),
                        const SizedBox(width: 4),
                        Icon(
                          _open ? Icons.expand_less : Icons.expand_more,
                          size: 14,
                          color: T.text3,
                        ),
                      ],
                    )
                  else
                    _button(),
                ],
              ),
            ),
          ),
        ),
        if (inline && _open)
          Padding(
            padding: const EdgeInsets.only(left: 12, right: 12, bottom: 8),
            child: Column(children: [for (final c in widget.choices) _cell(c)]),
          ),
      ],
    );
  }

  Widget _button() {
    return Container(
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: T.slot,
        border: Border.all(color: _enabled ? T.hair : T.slot, width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 150),
            child: Text(
              _current,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: sans(TS.caption, _enabled ? T.text1 : T.text3),
            ),
          ),
          const SizedBox(width: 6),
          Icon(Icons.arrow_drop_down, size: 14, color: T.text3),
        ],
      ),
    );
  }

  Widget _cell(CcyChoice<V> c) {
    final selected = c.value == widget.value;
    return GestureDetector(
      onTap: () {
        widget.onChanged?.call(c.value);
        setState(() => _open = false);
      },
      child: Container(
        height: 28,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        color: selected ? T.accent.withValues(alpha: 0.28) : T.slot,
        child: Row(
          children: [
            Expanded(
              child: Text(
                c.label,
                style: sans(TS.caption, selected ? T.text1 : T.text2),
              ),
            ),
            if (selected) Text('✓', style: mono(TS.micro, T.accent)),
          ],
        ),
      ),
    );
  }

  Future<void> _popup(BuildContext context) async {
    final box = context.findRenderObject() as RenderBox?;
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (box == null || overlay == null) return;
    final origin = box.localToGlobal(Offset.zero, ancestor: overlay);
    final picked = await showMenu<V>(
      context: context,
      color: T.raised,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
      position: RelativeRect.fromLTRB(
        origin.dx,
        origin.dy,
        overlay.size.width - origin.dx - box.size.width,
        0,
      ),
      items: [
        for (final c in widget.choices)
          PopupMenuItem<V>(
            value: c.value,
            height: 32,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    c.label,
                    style: sans(
                      TS.caption,
                      c.value == widget.value ? T.accent : T.text1,
                    ),
                  ),
                ),
                if (c.value == widget.value)
                  Text('✓', style: mono(TS.micro, T.accent)),
              ],
            ),
          ),
      ],
    );
    if (picked != null) widget.onChanged?.call(picked);
  }
}