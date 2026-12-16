import 'package:flutter/material.dart';

import '../data/store.dart';
import '../theme/tokens.dart';

class ChassisCard extends StatelessWidget {
  const ChassisCard({super.key, required this.store});
  final Store store;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final id = store.connectedVehicleId;
      if (store.isDemo || id == null) return const SizedBox.shrink();
      return _Snapshot(
        key: ValueKey((store, id, store.vehicleSelectionRevision)),
        store: store,
      );
    },
  );
}

class _Snapshot extends StatefulWidget {
  const _Snapshot({super.key, required this.store});
  final Store store;
  @override
  State<_Snapshot> createState() => _SnapshotState();
}

class _SnapshotState extends State<_Snapshot> {
  static const positions = ['左前', '左后', '右前', '右后', '前中', '后中'];
  bool busy = false;
  String? error;
  String status = '';
  List<String> bindings = [];

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    setState(() {
      busy = true;
      error = null;
      bindings = [];
    });
    try {
      final config = await widget.store.readChassis();
      if (!mounted) return;
      final ports = config['ports'] as List;
      if (ports.length != positions.length) throw const FormatException();
      final rows = <String>[];
      for (final (i, port) in ports.indexed) {
        final id = port['can_id'] as int?;
        final direction = port['direction'] as int;
        if (port['port_id'] != 'P0${i + 1}' || direction.abs() > 1) {
          throw const FormatException();
        }
        final sign = switch (direction) {
          1 => '正向',
          -1 => '反向',
          _ => '未标定',
        };
        rows.add(
          id == null ? '未绑定' : 'ID ${id.toString().padLeft(2, "0")}   $sign',
        );
      }
      final phase = switch (config) {
        {'pending': true} => '更新中',
        {'state': 'bus_error'} => '总线异常',
        {'conflict': List ids} when ids.isNotEmpty => 'ID 冲突',
        {'ready': true, 'mecanum4': true} => '四轮麦克纳姆 · 配置就绪',
        {'ready': true} => '配置就绪',
        _ => '配置未就绪',
      };
      status = '$phase  ·  V${config["revision"] as int}';
      bindings = rows;
    } on GatewayRequestException catch (e) {
      error = switch (e.code) {
        'vehicle_mismatch' => '车辆不匹配，请重新连接',
        'mcu_unavailable' || 'mcu_timeout' => '下位机未响应，请检查串口',
        'chassis_unavailable' => '底盘服务未连接',
        _ => '读取失败，请检查连接后重试',
      };
    } on FormatException {
      error = '配置格式异常';
    } on TypeError {
      error = '配置格式异常';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    margin: const EdgeInsets.only(bottom: 10),
    decoration: BoxDecoration(
      color: T.panel,
      border: Border.all(color: T.hair),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text('底盘配置', style: sans(14, T.text1))),
            TextButton(
              onPressed: busy ? null : _refresh,
              child: Text(busy ? '读取中…' : '读取配置', style: sans(12, T.accent)),
            ),
          ],
        ),
        if (!busy)
          Text(
            error ?? status,
            style: sans(12, error == null ? T.text2 : T.danger),
          ),
        for (final (i, binding) in bindings.indexed) ...[
          const Divider(height: 16, color: T.hair),
          Row(
            children: [
              Text('P0${i + 1}', style: mono(12, T.accent)),
              const SizedBox(width: 12),
              Expanded(child: Text(positions[i], style: sans(12, T.text2))),
              Text(
                binding,
                style: sans(12, binding == '未绑定' ? T.text3 : T.text1),
              ),
            ],
          ),
        ],
      ],
    ),
  );
}
