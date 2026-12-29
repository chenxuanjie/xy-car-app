import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/ccy_providers.dart';
import '../../station/vehicle_discovery.dart';
import '../config/config_designer_page.dart';
import '../config/drive_layout.dart';
import '../config/module_config.dart' show parseLayout;
import '../config/drive_card_runtime.dart';
import '../config/module_card_view.dart';
import '../data/store.dart';
import '../theme/tokens.dart';
import 'wheel_setup_dialog.dart';
import 'drive_keyboard.dart';
import 'motion_settings.dart';

class ChassisCard extends StatelessWidget {
  const ChassisCard({
    super.key,
    required this.store,
    this.expanded = true,
    this.embedded = false,
  });
  final bool expanded, embedded;
  final Store store;

  @override
  Widget build(BuildContext context) => CcyStoreScope(
    store: store,
    child: Consumer(
      builder: (context, ref, _) {
        final session = ref.watch(ccyInventoryStatusProvider);
        if (session.vehicle == null) return const SizedBox.shrink();
        if (session.remotePreview) {
          ref.watch(ccyLinkStatusProvider.select((value) => value.rttMs));
        }
        return _Snapshot(
          key: ValueKey((
            store,
            session.vehicle,
            session.connection,
            session.route,
            session.remotePreview,
          )),
          store: store,
          expanded: expanded,
          embedded: embedded,
        );
      },
    ),
  );
}

class _Snapshot extends StatefulWidget {
  const _Snapshot({
    super.key,
    required this.store,
    this.expanded = true,
    this.embedded = false,
  });
  final bool expanded, embedded;
  final Store store;
  @override
  State<_Snapshot> createState() => _SnapshotState();
}

class _SnapshotState extends State<_Snapshot> with WidgetsBindingObserver {
  static const positions = ['左前', '左后', '右前', '右后', '前中', '后中'];
  late final bool remote = widget.store.activeRoute == VehicleRoute.remote;
  late final int _connection;
  bool get _current =>
      mounted && _connection == widget.store.connectionRevision;
  bool get preview => remote && !widget.store.remoteDrive;
  bool busy = false;
  String? error;
  String status = '';
  List<String> bindings = [];
  DriveCardRuntime? drive;
  DriveLayout? editor;
  Timer? _retry;
  bool _inSetup = false;
  bool _refreshAfterLoad = false;

  void _topologyLost() {
    if (!_current || _inSetup) return;
    if (busy) {
      _refreshAfterLoad = true;
    } else {
      unawaited(_refresh());
    }
  }

  @override
  void didUpdateWidget(_Snapshot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.expanded && oldWidget.expanded) drive?.cancelInput();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ModalRoute.isCurrentOf(context) == false) drive?.cancelInput();
  }

  Map<String, dynamic>? _inventory;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) drive?.cancelInput();
  }

  void _layoutChanged() => setState(() {});

  Future<void> _configure() async {
    final config = _inventory;
    if (!_current || _inSetup || busy || config == null) return;
    final runtime = drive;
    if (runtime != null &&
        (!runtime.idle || runtime.permitted || !runtime.latched)) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请先按急停，等四轮停止后再标定。')));
      return;
    }
    _inSetup = true;
    _retry?.cancel();
    runtime?.pauseForSetup();
    try {
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => WheelSetupDialog(store: widget.store, config: config),
      );
    } finally {
      _inSetup = false;
      if (_current) await _refresh();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _retry?.cancel();
    editor?.dispose();
    drive?.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _connection = widget.store.connectionRevision;
    _refresh(initial: true);
  }

  Future<void> _refresh({bool initial = false}) async {
    if (_inSetup || busy || !_current) return;
    _retry?.cancel();
    setState(() {
      editor?.dispose();
      editor = null;
      drive?.dispose();
      drive = null;
      busy = true;
      error = null;
      bindings = [];
      _inventory = null;
    });
    try {
      // Reuse only fresh discovery data. Reopening a card later must revalidate it.
      final age = widget.store.modulesAgeMs;
      final snapshot = initial && age >= 0 && age < 1000
          ? widget.store.chassisSnapshot
          : null;
      final config = snapshot ?? await widget.store.readChassis();
      if (!_current) return;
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
        {'pending': true} => '正在扫描或核验底盘',
        {'state': 'bus_error'} => '总线异常',
        {'conflict': List ids} when ids.isNotEmpty => 'ID 冲突',
        {'ready': true, 'mecanum4': true} => '四轮麦克纳姆 · 配置就绪',
        {'ready': true} => '配置就绪',
        {'state': 'complete', 'mecanum4': true} => '保护检查未通过',
        {'state': 'complete', 'detected': List ids} =>
          '未恢复绑定 · 已发现 ${ids.length} 台电机',
        _ => '配置未就绪',
      };
      status = '$phase  ·  V${config["revision"] as int}';
      bindings = rows;
      if (config["pending"] == false) _inventory = config;
      if (config['ready'] == true &&
          config['mecanum4'] == true &&
          config['pending'] == false) {
        final module = widget.store.modules
            .where((m) => m.role == 'chassis_drive')
            .singleOrNull;
        final description = module?.description;
        if (module == null || description == null || !module.hasActuator) {
          throw const FormatException('麦轮未就绪');
        }
        if (!_current) return;
        final ids = [
          for (final i in [0, 2, 1, 3])
            (ports[i]['can_id'] as int).toString().padLeft(2, '0'),
        ];
        drive = DriveCardRuntime(
          widget.store,
          config['revision'] as int,
          ids,
          readOnly: preview,
          onTopologyLost: _topologyLost,
          inventoryValues: module.values,
        );
        final source = drive!;
        final local = await DriveLayout.load(
          widget.store.connectedVehicleId!,
          source,
          description,
        );
        if (!_current || source != drive || !source.sessionActive) {
          local.dispose();
          return;
        }
        editor = local;
        if (!remote) {
          local
            ..attach()
            ..addListener(_layoutChanged);
        }
      }
    } on GatewayRequestException catch (e) {
      error = switch (e.code) {
        'vehicle_mismatch' => '车辆不匹配，请重新连接',
        'mcu_unavailable' || 'mcu_timeout' => '下位机未响应，请检查串口',
        'chassis_unavailable' => '底盘服务未连接',
        _ => '读取失败，请检查连接后重试',
      };
    } on TimeoutException {
      error = '底盘响应超时 · 正在重连';
    } on FormatException {
      error = '底盘配置或能力描述不匹配';
    } on TypeError {
      error = '配置格式异常';
    } finally {
      if (_current) {
        if (editor == null || _refreshAfterLoad) {
          editor?.dispose();
          editor = null;
          drive?.dispose();
          drive = null;
        }
        setState(() => busy = false);
        _refreshAfterLoad = false;
        if (!preview && drive == null && !widget.store.isDemo) {
          _retry = Timer(const Duration(seconds: 2), _refresh);
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.expanded) return const SizedBox.shrink();
    final runtime = drive;
    final local = editor;
    final layout = local == null ? null : parseLayout(local.current);
    final card = layout?.cards.where((c) => c.id == 'bench').firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (preview) ...[
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text('远程只读 · 轮速暂未上报', style: sans(12, T.accent)),
          ),
          _bindings(),
        ],
        if (runtime != null && local != null && card != null)
          ListenableBuilder(
            listenable: runtime,
            builder: (context, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(
                    preview ? '驾驶控件预览 · 请在局域网操作' : runtime.status,
                    style: sans(12, runtime.latched ? T.danger : T.accent),
                  ),
                ),
                if (!preview) MotionSettings(runtime),
                if (!preview) DriveKeyboard(runtime),
                IgnorePointer(
                  ignoring: preview,
                  child: ModuleCardView(
                    frameless: widget.embedded,
                    layout: layout!,
                    card: card,
                    capabilities: local.bundle.capabilities,
                    runtime: runtime,
                  ),
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        if (!remote && local != null)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => ConfigDesignerPage(live: local),
                ),
              ),
              child: Text(local.warning ?? '编辑卡片布局', style: sans(12, T.accent)),
            ),
          ),
        if (!preview) _bindings(),
      ],
    );
  }

  Widget _bindings() => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8),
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
            if (!remote)
              TextButton(
                onPressed: _inventory == null || _inSetup ? null : _configure,
                child: Text('转轮标定', style: sans(12, T.accent)),
              ),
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
