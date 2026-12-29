import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../data/store.dart';
import '../theme/tokens.dart';

/// No write is made until the four observations have been reviewed.
/// A second confirmation is required to persist the verified RAM map.
class WheelSetupDialog extends StatefulWidget {
  const WheelSetupDialog({
    super.key,
    required this.store,
    required this.config,
  });
  final Store store;
  final Map<String, dynamic> config;
  @override
  State<WheelSetupDialog> createState() => _WheelSetupDialogState();
}

class _WheelSetupDialogState extends State<WheelSetupDialog> {
  static const names = ['左前', '左后', '右前', '右后'];
  late final vehicle = widget.store.connectedVehicleId;
  late final selection = widget.store.vehicleSelectionRevision;
  late int revision = widget.config['revision'] as int;
  List<dynamic> draft = [];
  String? token, failure;
  String hint = '';
  bool busy = false, closing = false, applied = false, saved = false;
  bool get sameVehicle =>
      vehicle != null &&
      vehicle == widget.store.connectedVehicleId &&
      selection == widget.store.vehicleSelectionRevision;
  String port(int i) => 'P0${i + 1}';
  String id(Object? n) => n == null ? '—' : n.toString().padLeft(2, '0');
  String binding(dynamic p) => p['can_id'] == null
      ? '未绑定'
      : 'ID ${id(p["can_id"])} ${switch (p["direction"]) {
          1 => '正向',
          -1 => '反向',
          _ => '待定',
        }}';

  @override
  void initState() {
    super.initState();
    widget.store.addListener(_checkConnection);
    _checkConnection();
  }

  void _checkConnection() {
    if (!sameVehicle && failure == null) {
      setState(() => failure = '连接已变更，请退出后重新读取。');
    }
  }

  Future<Map<String, dynamic>> _request(String op, {String? target}) async {
    if (!mounted || closing || !sameVehicle || failure != null) {
      throw const GatewayRequestException('vehicle_mismatch');
    }
    final reply = await widget.store.wheelSetup(
      op,
      revision,
      token: token,
      port: target,
      confirm: op == 'apply' || op == 'save' ? draft : null,
    );
    if (!mounted || closing || !sameVehicle || failure != null) {
      if (op == 'open' && sameVehicle) {
        token = reply['token'] as String?;
        unawaited(_cancel());
      }
      throw const GatewayRequestException('vehicle_mismatch');
    }
    return reply;
  }

  Future<void> _sample() async {
    if (token == null) {
      final opened = await _request('open');
      token = opened['token'] as String;
    }
    final i = draft.length;
    await _request('start', target: port(i));
    for (int n = 0; n < 100; n++) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
      final reply = await _request('poll');
      final rows = reply['draft'] as List;
      if (rows.length == i + 1 && rows.last['port_id'] == port(i)) {
        draft = rows;
        hint = '${names[i]}已识别为 ${binding(rows.last)}';
        return;
      }
      setState(
        () => hint =
            '请转动${names[i]}轮，轮顶向车头约半圈后停稳。只转这一轮。'
            '\n已采集 ${reply["samples"]} 组 · 位移 ${(reply["deltas"] as List).join(" / ")}',
      );
    }
    throw const GatewayRequestException('no_motion');
  }

  Future<void> _apply() async {
    final reply = await _request('apply');
    revision = reply['revision'] as int;
    for (int i = 0; i < 10; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      if (!mounted || closing || !sameVehicle) break;
      final cfg = await widget.store.readChassis();
      if (!mounted || closing || !sameVehicle) break;
      if (cfg['pending'] == true) continue;
      final ports = cfg['ports'] as List;
      if (cfg['revision'] != revision ||
          cfg['ready'] != true ||
          cfg['mecanum4'] != true ||
          ports.length != 6 ||
          !draft.indexed.every(
            (pair) => [
              'port_id',
              'can_id',
              'direction',
            ].every((key) => pair.$2[key] == ports[pair.$1][key]),
          )) {
        break;
      }
      applied = true;
      hint = '临时配置已生效，四轮保护已通过。保存后下次上电自动恢复。';
      return;
    }
    throw const GatewayRequestException('verify_failed');
  }

  Future<void> _next() async {
    if (busy || closing || saved || failure != null) return;
    setState(() {
      busy = true;
      hint = '正在核验，请稍候…';
    });
    try {
      if (draft.length < 4) {
        await _sample();
      } else if (!applied) {
        await _apply();
      } else {
        if ((await _request('save'))['saved'] != true) {
          throw const GatewayRequestException('verify_failed');
        }
        token = null;
        saved = true;
        hint = '标定已保存。四轮保持失能。';
      }
    } catch (e) {
      if (closing || failure != null) return;
      failure = switch (e is GatewayRequestException ? e.code : '') {
        'multiple_wheels' => '检测到多轮转动，本次结果已作废。',
        'duplicate_wheel' => '重复识别到同一台电机，请核对轮位。',
        'no_motion' => '未检测到单轮有效转动并停稳。',
        'bad_inventory' => '需要四台速度模式电机且无地址冲突。',
        'controller_busy' => '请关闭其他控制端并等待运动授权到期。',
        'sample_unavailable' => '采样未获确认，请检查四轮失能、急停与通讯。',
        'draft_expired' => '本次标定已过期。',
        'local_vehicle_required' => '请使用局域网直连。',
        _ => '未获有效回执，请退出核对当前绑定。不会自动重发。',
      };
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void _exit() {
    if (closing || (busy && draft.length == 4)) return;
    closing = true;
    unawaited(_cancel());
    Navigator.pop(context);
  }

  Future<void> _emergency() async {
    if (!sameVehicle || closing) return;
    setState(() => failure = '正在请求急停…');
    try {
      final ack = await widget.store.driveRequest('estop', revision, 0, 'idle');
      if (!mounted || !sameVehicle) return;
      if (ack['estop'] != true) {
        throw const GatewayRequestException('unconfirmed');
      }
      widget.store.updateDriveLatch(true);
      setState(() => failure = '急停已锁存，请退出并核对失能状态。');
    } catch (_) {
      if (mounted) setState(() => failure = '急停未获确认，请现场断电。');
    }
  }

  Future<void> _cancel() async {
    if (token == null || !sameVehicle) return;
    final current = token;
    token = null;
    try {
      await widget.store.wheelSetup('cancel', revision, token: current);
    } catch (_) {
      // MCU also stops polling on its own after a one-second lease.
    }
  }

  @override
  void dispose() {
    widget.store.removeListener(_checkConnection);
    closing = true;
    unawaited(_cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cfg = widget.config;
    final ids = cfg['detected'] as List? ?? [];
    final valid =
        ids.length == 4 &&
        cfg['state'] == 'complete' &&
        (cfg['conflict'] as List).isEmpty &&
        ids.every((i) => (cfg['speed_mode'] as List).contains(i));
    final label = draft.length < 4
        ? '开始采样 · ${names[draft.length]}'
        : applied
        ? '确认保存到下位机'
        : '确认应用到本次运行';
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): _exit},
      child: Focus(
        autofocus: true,
        child: AlertDialog(
          backgroundColor: T.panel,
          title: Text('麦轮标定 / CAN', style: sans(17, T.text1)),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '上次扫描 · ID ${ids.map(id).join(" / ")}',
                    style: mono(13, T.accent),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '固定机身，四轮悬空并保持失能。看到转轮提示后，按顺序将指定轮子的顶部向车头转动约半圈。',
                    style: sans(13, T.text2),
                  ),
                  const SizedBox(height: 12),
                  for (int i = 0; i < 4; i++)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${port(i)}  ${names[i]}',
                              style: sans(
                                13,
                                i == draft.length ? T.accent : T.text1,
                              ),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              binding(cfg['ports'][i]),
                              style: sans(12, T.text2),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              i < draft.length
                                  ? '→ ${binding(draft[i])}'
                                  : '待采样',
                              style: sans(12, T.accent),
                            ),
                          ),
                        ],
                      ),
                    ),
                  const Divider(),
                  Text(
                    failure ??
                        (!valid
                            ? '请检查四台电机的接线、模式及地址冲突。'
                            : hint.isNotEmpty
                            ? hint
                            : '识别阶段只生成草稿，原标定保持不变。'),
                    style: sans(
                      13,
                      failure != null || !valid ? T.danger : T.text1,
                    ),
                  ),
                  if (draft.length == 4 && !saved)
                    Text(
                      applied
                          ? '退出将保留临时配置，重启后恢复原记录。'
                          : '请逐项核对。应用将替换六口绑定，前中和后中将清空。',
                      style: sans(12, T.warn),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: sameVehicle ? _emergency : null,
              child: Text('急停', style: sans(13, T.danger)),
            ),
            TextButton(
              onPressed: busy && draft.length == 4 ? null : _exit,
              child: Text(saved ? '完成' : '退出'),
            ),
            if (!saved && failure == null && valid)
              TextButton(
                onPressed: busy ? null : _next,
                child: Text(busy ? '进行中…' : label),
              ),
          ],
        ),
      ),
    );
  }
}
