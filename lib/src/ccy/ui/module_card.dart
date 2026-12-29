import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/store.dart';
import '../theme/tokens.dart';
import '../theme/type.dart';
import 'rows/scalar.dart';
import 'px.dart';

String roleLabel(ModuleVm m) {
  final title = m.description?['title'];
  if (title is String && title.isNotEmpty) return title;
  if (m.runtime.manualChannel) return '自定义通道';
  switch (m.role) {
    case 'chassis_drive':
      return m.model == '-' || m.runtime.transport != 'CAN'
          ? '麦轮驱动x4'
          : m.model;
    case 'imu':
      return 'IMU 姿态';
    case 'lidar_proxy':
      return '激光雷达';
    case 'gimbal':
      return '云台';
  }
  return '自定义模块';
}

/// 单张模块卡：无状态，只吃 props 和回调
class ModuleCard extends StatelessWidget {
  const ModuleCard({
    super.key,
    required this.store,
    required this.m,
    required this.index,
    required this.open,
    required this.selected,
    required this.onToggle,
    required this.onSelect,
    this.liveBody,
  });

  final Widget? liveBody;
  final Store store;
  final ModuleVm m;
  final int index;
  final bool open;
  final bool selected;
  final VoidCallback onToggle;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final stale = liveBody == null && store.dataStale;
    final died = m.runtime.bindState == 'OFFLINE';
    // 蓝条：只有"选中且展开"的卡才有，覆盖整张卡（含窗头）
    final hl = open && selected;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onSelect,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(
          color: died ? T.slot : (open ? T.raised2 : T.raised),
          border: Border.all(
            width: hairline(),
            color: died ? T.hairSoft : (open ? T.accentEdge : T.hairSoft),
          ),
        ),
        // Keep the child tree mounted when the selection border changes.
        foregroundDecoration: hl
            ? BoxDecoration(
                border: Border(
                  left: BorderSide(width: 2, color: stale ? T.text3 : T.accent),
                ),
              )
            : const BoxDecoration(),
        child: Column(
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onToggle,
              child: SizedBox(
                height: 38,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    children: [
                      _indexChip(m, index, died || stale),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          roleLabel(m),
                          overflow: TextOverflow.ellipsis,
                          style: sans(TS.value, died ? T.text3 : T.text1),
                        ),
                      ),
                      Icon(
                        open ? Icons.expand_less : Icons.expand_more,
                        size: 14,
                        color: T.text3,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (liveBody != null) liveBody! else if (open) _reportedValues(),
          ],
        ),
      ),
    );
  }

  // New sensor roles can display a snapshot without acquiring a drive runtime.
  Widget _reportedValues() {
    final props = m.description?['properties'];
    final rows = <Widget>[];
    if (props is Map) {
      for (final entry in props.entries) {
        final spec = entry.value;
        final value = m.values[entry.key];
        if (spec is! Map ||
            spec['readOnly'] != true ||
            value is! num ||
            !const ['integer', 'number'].contains(spec['type'])) {
          continue;
        }
        rows.add(
          Padding(
            padding: const EdgeInsets.all(8),
            child: CcyValueRow(
              label: (spec['title'] ?? entry.key).toString(),
              value: value.toString(),
              unit: spec['unit']?.toString(),
            ),
          ),
        );
      }
    }
    return Column(
      children: [
        Text(rows.isEmpty ? '暂无可读数据' : '发现时快照', style: sans(11, T.text3)),
        ...rows,
      ],
    );
  }

  Widget _indexChip(ModuleVm m, int index, bool faded) {
    final health = m.runtime.health;
    final c = switch (health) {
      'ok' => const Color(0xFF4FB6FF),
      'warn' || 'degraded' => const Color(0xFFFFB020),
      'fault' => const Color(0xFFFF4D5F),
      _ => const Color(0xFF5C6671),
    };
    final weak = health == 'degraded';
    final alphaBorder = faded ? 0.22 : (weak ? 0.45 : 0.8);
    final alphaFill = faded ? 0.03 : (weak ? 0.06 : 0.12);
    return Container(
      width: 30,
      height: 18,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: c.withValues(alpha: alphaFill),
        border: Border.all(color: c.withValues(alpha: alphaBorder)),
      ),
      child: Text(
        m.runtime.manualChannel ? 'CH' : 'M${index.toString().padLeft(2, '0')}',
        style: mono(TS.micro, faded ? T.text3 : c, ls: 0.9),
      ),
    );
  }
}
