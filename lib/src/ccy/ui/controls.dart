import 'dart:async';

import 'package:flutter/material.dart';

import '../data/store.dart';
import '../theme/tokens.dart';
import 'control_rows.dart';
import '../theme/type.dart';
import 'px.dart';

/// S1 单极标量
/// - 拖动中按 [liveHz] 节流下发（连续量，不建 pending）
/// - 松手再发一次最终值（可建 pending，用于确认落地）
class ScalarControl extends StatefulWidget {
  const ScalarControl({
    super.key,
    required this.label,
    required this.unit,
    required this.value,
    required this.min,
    required this.max,
    this.enabled = true,
    this.onLive,
    this.onCommit,
    this.liveHz = 20,
  });

  final String label;
  final String unit;
  final double value;
  final double min;
  final double max;
  final bool enabled;
  final void Function(double v)? onLive;
  final void Function(double v)? onCommit;
  final int? liveHz;

  @override
  State<ScalarControl> createState() => _ScalarControlState();
}

class _ScalarControlState extends State<ScalarControl> {
  double? _local;
  DateTime _lastSent = DateTime.fromMillisecondsSinceEpoch(0);

  double get _v => (_local ?? widget.value).clamp(widget.min, widget.max);

  void _onSlide(double v) {
    setState(() => _local = v);
    final hz = widget.liveHz;
    if (hz != null && widget.onLive != null) {
      final gap = 1000 / hz;
      final now = DateTime.now();
      if (now.difference(_lastSent).inMilliseconds >= gap) {
        _lastSent = now;
        widget.onLive!(v);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.enabled;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CcyValueRow(
          label: widget.label,
          value: _v.toStringAsFixed(2),
          unit: widget.unit,
        ),
        const SizedBox(height: 8),
        CcySlider(
          value: _v,
          min: widget.min,
          max: widget.max,
          enabled: enabled,
          onChanged: (v) => _onSlide(v),
          onCommit: (v) => widget.onCommit?.call(v),
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              widget.min.toStringAsFixed(1),
              style: mono(8, T.text3, ls: 0.6),
            ),
            Text(
              widget.max.toStringAsFixed(1),
              style: mono(8, T.text3, ls: 0.6),
            ),
          ],
        ),
      ],
    );
  }
}

/// S4 布尔
/// 语义：点下立即翻转（乐观），按钮置灰锁定，回执到达后解锁；
/// 失败则回滚并闪红 300ms。
class ToggleControl extends StatefulWidget {
  const ToggleControl({
    super.key,
    required this.store,
    required this.identity,
    required this.label,
    required this.value,
    this.enabled = true,
  });

  final Store store;
  final String identity;
  final String label;
  final bool value;
  final bool enabled;

  @override
  State<ToggleControl> createState() => _ToggleControlState();
}

class _ToggleControlState extends State<ToggleControl> {
  static const pendingDelay = Duration(milliseconds: 150);
  static const pendingMinShow = Duration(milliseconds: 120);

  String? _cmdId;
  bool? _optimistic;
  bool _showPending = false;
  DateTime? _pendingShownAt;
  Timer? _pendingTimer;

  @override
  void initState() {
    super.initState();
    widget.store.addListener(_onStore);
  }

  @override
  void dispose() {
    widget.store.removeListener(_onStore);
    _pendingTimer?.cancel();
    super.dispose();
  }

  /// 结束后退掉"等待回执"的灰态；若刚出现不到 120ms，就再撑一会儿，
  /// 否则会出现"灰一下又立刻变蓝"的抽搐感。
  void _endPending() {
    if (!_showPending) return;
    final shownAt = _pendingShownAt;
    final age = shownAt == null
        ? pendingMinShow
        : DateTime.now().difference(shownAt);
    final wait = pendingMinShow - age;
    if (wait <= Duration.zero) {
      if (mounted) setState(() => _showPending = false);
    } else {
      Timer(wait, () {
        if (mounted) setState(() => _showPending = false);
      });
    }
  }

  void _onStore() {
    if (_cmdId == null) return;
    final p = widget.store.pendingById(_cmdId);
    if (p == null) {
      // 回执 ok，pending 已被移除
      setState(() {
        _optimistic = null;
        _cmdId = null;
      });
      _endPending();
    } else if (p.error != null) {
      // 失败：回滚 + 闪红
      setState(() {
        _optimistic = null;
        _cmdId = null;
      });
      _endPending();
    }
  }

  void _tap() {
    if (!widget.enabled || _cmdId != null) return;
    final next = !(_optimistic ?? widget.value);
    setState(() => _optimistic = next);
    _cmdId = widget.store.send('set_param', {
      'module_identity': widget.identity,
      'key': 'enabled',
      'value': next,
    });
    // 回执通常 80ms 就到：先不灰，超过 150ms 才认为"确实在等"
    _pendingTimer?.cancel();
    _pendingTimer = Timer(pendingDelay, () {
      if (!mounted || _cmdId == null) return;
      setState(() {
        _showPending = true;
        _pendingShownAt = DateTime.now();
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final shown = _optimistic ?? widget.value;
    // 交互锁（立即，防连点）与视觉灰（延迟 150ms，防抽搐）要分开
    final locked = !widget.enabled || _cmdId != null;
    final dimmed = !widget.enabled || _showPending;
    return SizedBox(
      height: 32,
      child: Row(
        children: [
          Expanded(
            child: Text(
              widget.label,
              style: sans(11.5, dimmed ? T.text3 : T.text1),
            ),
          ),
          MouseRegion(
            cursor: locked
                ? SystemMouseCursors.basic
                : SystemMouseCursors.click,
            child: GestureDetector(
              onTap: locked ? null : _tap,
              child: CcyPillSwitch(
                on: shown,
                enabled: !locked,
                onChanged: (_) => _tap(),
              ),
),
          ),
        ],
      ),
    );
  }
}

/// S6 只读遥测行
class TelemetryRow extends StatelessWidget {
  const TelemetryRow({
    super.key,
    required this.label,
    required this.value,
    this.unit = '',
    this.color = T.text1,
    this.dot,
    this.stale = false,
  });

  final String label;
  final String value;
  final String unit;
  final Color color;
  final Color? dot;
  final bool stale;

  @override
  Widget build(BuildContext context) {
    final vc = stale ? T.text3 : color;
    return Container(
      height: 30,
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: T.hairSoft, width: hairline()),
        ),
      ),
      child: Row(
        children: [
          if (dot != null) ...[
            Container(width: 5, height: 5, color: stale ? T.text3 : dot),
            const SizedBox(width: 6),
          ],
          Expanded(
            child: Text(
              label,
              style: sans(11.5, stale ? T.text3 : T.text2, ls: 0.2),
            ),
          ),
          Text(value, style: mono(TS.value, vc, ls: 0.2)),
          if (unit.isNotEmpty) ...[
            const SizedBox(width: 3),
            Text(unit, style: mono(8, T.text3, ls: 0.8)),
          ],
        ],
      ),
    );
  }
}