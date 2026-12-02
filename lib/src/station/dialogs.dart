part of '../../main.dart';

/// 车辆连接弹窗的两种形态
///   panel  —— 居中浮窗
///   drawer —— 右侧抽屉
enum CcyDialogStyle { panel, drawer }

const String _dialogStyleName = String.fromEnvironment(
  'CCY_DIALOG_STYLE',
  defaultValue: 'panel',
);

CcyDialogStyle get ccyDialogStyle => _dialogStyleName == 'drawer'
    ? CcyDialogStyle.drawer
    : CcyDialogStyle.panel;

/// 仅调试：注入两台虚构车辆，便于本地查看列表与自动连接开关。
/// 开启方式：--dart-define=CCY_DEMO_VEHICLES=true
const bool kCcyDemoVehicles = bool.fromEnvironment('CCY_DEMO_VEHICLES');

class _Logs extends StatefulWidget {
  const _Logs({
    required this.tr,
    required this.entries,
    required this.developerMode,
    required this.onDeveloperMode,
    required this.onClear,
    required this.onClose,
    required this.onSend,
  });

  final _Translate tr;
  final List<String> entries;
  final bool developerMode;
  final ValueChanged<bool> onDeveloperMode;
  final VoidCallback onClear, onSend;
  final VoidCallback? onClose;

  @override
  State<_Logs> createState() => _LogsState();
}

class _LogsState extends State<_Logs> {
  final _command = TextEditingController();

  @override
  void dispose() {
    _command.dispose();
    super.dispose();
  }

  void _submit() {
    if (_command.text.trim().isEmpty) return;
    widget.onSend();
  }

  @override
  Widget build(BuildContext context) {
    final tr = widget.tr;
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: _background,
        border: Border(left: BorderSide(color: _teal)),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            color: _surface,
            child: Column(
              children: [
                Row(
                  children: [
                    const _StationIcon(
                      _StationGlyph.activity,
                      color: _cyan,
                      size: 20,
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        tr('系统日志', 'SYSTEM LOGS'),
                        style: const TextStyle(
                          color: _cyan,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    _Control(
                      icon: const _StationIcon(_StationGlyph.refreshCw),
                      width: 36,
                      tooltip: tr('清空日志', 'Clear logs'),
                      onPressed: widget.onClear,
                    ),
                    if (widget.onClose != null) ...[
                      const SizedBox(width: 6),
                      _Control(
                        icon: const _StationIcon(_StationGlyph.x),
                        width: 36,
                        tooltip: tr('关闭', 'Close'),
                        onPressed: widget.onClose,
                      ),
                    ],
                  ],
                ),
                Row(
                  children: [
                    Text(
                      tr('开发者模式', 'DEV MODE'),
                      style: const TextStyle(color: _muted, fontSize: 11),
                    ),
                    Switch(
                      value: widget.developerMode,
                      onChanged: widget.onDeveloperMode,
                    ),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: widget.entries.isEmpty
                ? Center(
                    child: Text(
                      tr('暂无日志', 'NO LOGS'),
                      style: const TextStyle(color: _dim, fontSize: 11),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.all(12),
                    itemCount: widget.entries.length,
                    separatorBuilder: (context, index) =>
                        const Divider(height: 16),
                    itemBuilder: (context, index) => Text(
                      widget.entries[index],
                      style: const TextStyle(fontSize: 11, color: _yellow),
                    ),
                  ),
          ),
          if (widget.developerMode)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              child: Row(
                children: [
                  const Text(r'$', style: TextStyle(color: _cyan)),
                  const SizedBox(width: 7),
                  Expanded(
                    child: TextField(
                      controller: _command,
                      onSubmitted: (_) => _submit(),
                      style: const TextStyle(fontSize: 12),
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: tr('输入指令…', 'Execute command…'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _Control(
                    icon: const _StationIcon(_StationGlyph.send),
                    width: 36,
                    onPressed: _submit,
                    tooltip: tr('发送', 'Send'),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

VehicleSelection get _boardVehicle => VehicleSelection(
  vehicleId: null,
  routes: [
    (
      route: Uri.base.host == vehicleHotspotHost
          ? VehicleRoute.hotspot
          : VehicleRoute.lan,
      endpoint: boardWebSocket,
    ),
  ],
);

class _DeviceSettings extends StatefulWidget {
  const _DeviceSettings({required this.tr, required this.vehicles});

  final _Translate tr;
  final StationVehicles vehicles;

  @override
  State<_DeviceSettings> createState() => _DeviceSettingsState();
}

class _DeviceSettingsState extends State<_DeviceSettings> {
  StationVehicles get _vehicles => widget.vehicles;
  final _saving = <String>{};
  final _demoAuto = <String, bool>{};

  @override
  void initState() {
    super.initState();
    if (!isBoardWeb) _vehicles.setSearchOpen(true);
  }

  @override
  void dispose() {
    if (!isBoardWeb) _vehicles.setSearchOpen(false);
    super.dispose();
  }

  Future<void> _saveAutoConnect(String id, bool enabled) async {
    setState(() => _saving.add(id));
    try {
      await _vehicles.setAutoConnect(id, enabled);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(widget.tr('无法保存自动连接设置', 'Could not save auto-connect')),
        ),
      );
    } finally {
      if (mounted) setState(() => _saving.remove(id));
    }
  }

  void _select(VehicleSelection selection) => Navigator.pop(context, selection);

  void _connectHotspot() => _select(
    VehicleSelection(
      vehicleId: null,
      routes: [
        (
          route: VehicleRoute.hotspot,
          endpoint: vehicleSocket(vehicleHotspotHost),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final tr = widget.tr;
    return ListenableBuilder(
      listenable: Listenable.merge([_vehicles, _vehicles.link]),
      builder: (context, _) {
        final drawer = ccyDialogStyle == CcyDialogStyle.drawer;
        return Dialog(
          backgroundColor: Colors.transparent,
          elevation: 0,
          insetPadding: drawer
              ? const EdgeInsets.fromLTRB(0, 14, 14, 14)
              : const EdgeInsets.all(32),
          alignment: drawer ? Alignment.centerRight : Alignment.center,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: drawer ? 400 : 480,
              maxHeight: MediaQuery.sizeOf(context).height - 40,
            ),
            child: CutBox(
              cut: 16,
              fill: T.panel,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _ccyHead(context, tr),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: _ccyBody(context, tr),
                    ),
                  ),
                  _ccyFoot(context, tr),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _ccyHead(BuildContext context, _Translate tr) {
    final link = _vehicles.link.link;
    final color = link == Link.connected
        ? T.ok
        : link == Link.connecting
        ? T.warn
        : T.text3;
    final label = link == Link.connected
        ? tr('已连接', 'Linked')
        : link == Link.connecting
        ? tr('连接中', 'Linking')
        : tr('未连接', 'Offline');
    return Container(
      height: 46,
      padding: const EdgeInsets.only(left: 14, right: 6),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: T.hair, width: 1)),
      ),
      child: Row(
        children: [
          Container(width: 2, height: 14, color: T.accent),
          const SizedBox(width: 8),
          Text(
            tr('车辆连接', 'VEHICLE LINK'),
            style: sans(TS.caption, T.text1, w: FontWeight.w600, ls: 0.6),
          ),
          const SizedBox(width: 8),
          Text(
            link == Link.connected ? 'LINK ${_vehicles.link.rttMs}' : 'LINK —',
            style: mono(TS.micro, color, ls: 1.2),
          ),
          const Spacer(),
          Text(label, style: sans(TS.caption, color)),
          const SizedBox(width: 14),
        ],
      ),
    );
  }

  Widget _ccyBody(BuildContext context, _Translate tr) {
    final connectedId = _vehicles.link.connectedVehicleId;
    final failed = kCcyDemoVehicles ? false : _vehicles.failed;
    var saved = _vehicles.saved.vehicles;
    var discovered = {
      for (final vehicle in _vehicles.discovered ?? <DiscoveredVehicle>[])
        vehicle.id: vehicle,
    };
    if (kCcyDemoVehicles) {
      final now = DateTime.now();
      discovered = {
        'xycar_01': DiscoveredVehicle(
          id: 'xycar_01',
          online: true,
          networkMode: 'sta',
          lanIp: '192.168.21.30',
          lastSeen: now,
        ),
        'xycar_02': DiscoveredVehicle(
          id: 'xycar_02',
          online: false,
          networkMode: 'ap',
          lanIp: null,
          lastSeen: now.subtract(const Duration(hours: 3)),
        ),
        ...discovered,
      };
      saved = {
        'xycar_01': (lastConnected: now, autoConnect: true),
        'xycar_02': (
          lastConnected: now.subtract(const Duration(hours: 3)),
          autoConnect: false,
        ),
        ...saved,
      };
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (connectedId != null)
          Container(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: T.hair, width: 1)),
            ),
            child: Row(
              children: [
                Text(tr('当前车辆', 'Connected'), style: mono(TS.micro, T.text3, ls: 1)),
                const SizedBox(width: 8),
                Text(connectedId, style: mono(TS.caption, T.accent, ls: 0.4)),
              ],
            ),
          ),
        if (isBoardWeb)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            child: _ccyButton(
              label: tr('连接本车', 'Connect to this vehicle'),
              primary: true,
              onTap: _vehicles.link.link == Link.disconnected
                  ? () => _select(_boardVehicle)
                  : null,
            ),
          )
        else ...[
          _ccySearchStatus(context, tr),
          if (failed)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 8, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      tr('无法获取云端车辆列表', 'Cloud list unavailable'),
                      style: sans(TS.caption, T.danger),
                    ),
                  ),
                  _ccyButton(
                    label: tr('重试', 'Retry'),
                    onTap: _vehicles.loading ? null : _vehicles.refresh,
                  ),
                ],
              ),
            )
          else if (_vehicles.discovered != null &&
              discovered.isEmpty &&
              saved.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
              child: Text(
                tr('暂无车辆报到', 'No vehicles have checked in'),
                style: sans(TS.caption, T.text3),
              ),
            ),
          if (_vehicles.historySaveFailed)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 4),
              child: Text(
                tr('无法记住已连接的设备', 'Could not remember vehicle'),
                style: sans(TS.caption, T.danger),
              ),
            ),
          for (final id in {...discovered.keys, ...saved.keys})
            _ccyVehicleRow(context, tr, id, discovered[id], saved[id]),
          const Divider(height: 1, thickness: 1, color: T.hair),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 6),
            child: _ccyButton(
              label: tr('连接车端热点', 'Connect to vehicle hotspot'),
              onTap: _connectHotspot,
            ),
          ),
        ],
      ],
    );
  }

  Widget _ccyVehicleRow(
    BuildContext context,
    _Translate tr,
    String id,
    DiscoveredVehicle? vehicle,
    SavedVehicle? saved,
  ) {
    final localizations = MaterialLocalizations.of(context);
    final lastSeen = vehicle?.lastSeen ?? saved!.lastConnected;
    final day = localizations.formatShortDate(lastSeen);
    final time = localizations.formatTimeOfDay(
      TimeOfDay.fromDateTime(lastSeen),
    );
    final connected = _vehicles.link.connectedVehicleId == id;
    final available =
        vehicle != null && (vehicle.online || vehicle.lanIp != null);
    final online = vehicle?.online == true;
    final failed = kCcyDemoVehicles ? false : _vehicles.failed;
    final status = vehicle == null
        ? (failed ? tr('在线状态未知', 'Unknown') : tr('离线', 'Offline'))
        : failed
        ? (online ? tr('上次在线', 'Last online') : tr('上次离线', 'Last offline'))
        : (online ? tr('云端在线', 'Cloud online') : tr('云端离线', 'Cloud offline'));
    final mode = vehicle?.networkMode?.toUpperCase().replaceAll('_', ' + ');
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          onTap: available
              ? () => _select(_vehicles.directory.select(vehicle))
              : null,
          behavior: HitTestBehavior.opaque,
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 7, 10, 7),
            child: Row(
              children: [
                Container(
                  width: 2,
                  height: 26,
                  color: connected ? T.accent : Colors.transparent,
                ),
                const SizedBox(width: 8),
                Icon(
                  connected ? Icons.link : Icons.directions_car_outlined,
                  size: 16,
                  color: connected ? T.accent : T.text3,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        id,
                        style: mono(
                          TS.caption,
                          available ? T.text1 : T.text3,
                          ls: 0.4,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        [
                          status,
                          if (mode != null) mode,
                          if (vehicle?.lanIp case final ip?) ip,
                          (vehicle == null
                                  ? tr('最后连接', 'Last connected')
                                  : tr('最后活跃', 'Last seen')) +
                              ' ' +
                              day +
                              ' ' +
                              time,
                        ].join(' · '),
                        style: sans(TS.micro, T.text3),
                      ),
                    ],
                  ),
                ),
                if (vehicle != null && online)
                  GestureDetector(
                    onTap: () => _select(
                      _vehicles.directory.select(vehicle, remoteOnly: true),
                    ),
                    child: MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: Tooltip(
                        message: tr('仅通过外网连接', 'Cloud only'),
                        child: SizedBox(
                          width: 26,
                          height: 26,
                          child: Icon(
                            Icons.cloud_outlined,
                            size: 15,
                            color: T.accent,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (saved != null)
          Container(
            height: 30,
            padding: const EdgeInsets.only(left: 32, right: 12),
            child: Row(
              children: [
                Text(
                  tr('自动连接', 'Auto-connect'),
                  style: sans(TS.micro, T.text3),
                ),
                const Spacer(),
                _ccySwitch(
                  on: _demoAuto[id] ?? saved.autoConnect,
                  enabled: !_saving.contains(id),
                  onChanged: (value) => kCcyDemoVehicles
                      ? setState(() => _demoAuto[id] = value)
                      : _saveAutoConnect(id, value),
                ),
              ],
            ),
          ),
        const Divider(height: 1, thickness: 1, color: T.hairSoft),
      ],
    );
  }

  Widget _ccySwitch({
    required bool on,
    required bool enabled,
    required ValueChanged<bool> onChanged,
  }) {
    return GestureDetector(
      onTap: enabled ? () => onChanged(!on) : null,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        child: Container(
          width: 38,
          height: 18,
          padding: const EdgeInsets.all(2),
          alignment: on ? Alignment.centerRight : Alignment.centerLeft,
          decoration: BoxDecoration(
            color: on ? T.accent.withValues(alpha: 0.38) : T.slot,
            border: Border.all(
              color: on && enabled ? T.accentEdge : T.hair,
              width: 1,
            ),
          ),
          child: Container(
            width: 14,
            height: 12,
            color: on ? T.accent : T.text3,
          ),
        ),
      ),
    );
  }

  Widget _ccySearchStatus(BuildContext context, _Translate tr) {
    final failed = kCcyDemoVehicles ? false : _vehicles.failed;
    final loading = kCcyDemoVehicles ? false : _vehicles.loading;
    final color = failed ? T.warn : T.accent;
    final title = failed
        ? tr('搜索暂时中断', 'Search interrupted')
        : tr('持续搜索车辆', 'Searching for vehicles');
    final sub = failed
        ? tr('等待自动重试', 'Retrying automatically')
        : loading
        ? tr('正在获取云端列表', 'Loading cloud list')
        : tr('每 5 秒自动更新', 'Refreshes every 5s');
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: T.hair, width: 1)),
      ),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: color.withValues(alpha: 0.5), width: 1),
            ),
            child: Icon(Icons.wifi_tethering, size: 14, color: color),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: sans(TS.caption, color)),
              const SizedBox(height: 2),
              Text(sub, style: sans(TS.micro, T.text3)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _ccyFoot(BuildContext context, _Translate tr) {
    return Container(
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: T.hair, width: 1)),
      ),
      child: Row(
        children: [
          ListenableBuilder(
            listenable: _vehicles.link,
            builder: (context, _) => switch (_vehicles.link.link) {
              Link.disconnected => const SizedBox.shrink(),
              final link => _ccyButton(
                label: link == Link.connected
                    ? tr('断开连接', 'Disconnect')
                    : tr('取消连接', 'Cancel'),
                onTap: _vehicles.disconnect,
              ),
            },
          ),
          const Spacer(),
          _ccyButton(
            label: tr('关闭', 'Close'),
            onTap: () => Navigator.pop(context),
          ),
        ],
      ),
    );
  }

  Widget _ccyButton({
    required String label,
    required VoidCallback? onTap,
    bool primary = false,
  }) {
    final enabled = onTap != null;
    return GestureDetector(
      onTap: onTap,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        child: Container(
          height: 26,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          margin: const EdgeInsets.symmetric(horizontal: 2),
          decoration: BoxDecoration(
            color: primary
                ? T.accent.withValues(alpha: enabled ? 0.38 : 0.12)
                : T.raised,
            border: Border.all(
              color: primary && enabled ? T.accentEdge : T.hair,
              width: 1,
            ),
          ),
          alignment: Alignment.center,
          child: Text(label, style: sans(TS.caption, enabled ? T.text1 : T.text3)),
        ),
      ),
    );
  }
}

class _VehicleSearchStatus extends StatefulWidget {
  const _VehicleSearchStatus({
    required this.loading,
    required this.failed,
    required this.tr,
  });

  final bool loading;
  final bool failed;
  final _Translate tr;

  @override
  State<_VehicleSearchStatus> createState() => _VehicleSearchStatusState();
}

class _VehicleSearchStatusState extends State<_VehicleSearchStatus>
    with SingleTickerProviderStateMixin {
  late final _sweep = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 3),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _updateMotion();
  }

  @override
  void didUpdateWidget(_VehicleSearchStatus oldWidget) {
    super.didUpdateWidget(oldWidget);
    _updateMotion();
  }

  void _updateMotion() {
    if (MediaQuery.disableAnimationsOf(context) ||
        (widget.failed && !widget.loading)) {
      _sweep.stop();
      return;
    }
    if (!_sweep.isAnimating) _sweep.repeat();
  }

  @override
  void dispose() {
    _sweep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tr = widget.tr;
    final interrupted = widget.failed && !widget.loading;
    final color = interrupted
        ? Theme.of(context).colorScheme.error
        : Theme.of(context).colorScheme.primary;
    return Row(
      children: [
        ExcludeSemantics(
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color.withValues(alpha: 0.08),
              border: Border.all(color: color.withValues(alpha: 0.25)),
            ),
            child: RotationTransition(
              turns: _sweep,
              child: Icon(Icons.radar, color: color, size: 25),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                interrupted
                    ? tr('搜索暂时中断', 'Search interrupted')
                    : tr('持续搜索车辆', 'Searching for vehicles'),
                style: TextStyle(color: color),
              ),
              const SizedBox(height: 3),
              Text(
                widget.loading
                    ? tr('正在更新车辆列表…', 'Updating vehicle list…')
                    : interrupted
                    ? tr('等待自动重试', 'Waiting to retry')
                    : tr('每 5 秒自动更新', 'Updates every 5 seconds'),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

enum _Channel { leftPower, rightPower, heading }

class _Chart extends StatefulWidget {
  const _Chart({required this.tr, this.onClose});
  final _Translate tr;
  final VoidCallback? onClose;

  @override
  State<_Chart> createState() => _ChartState();
}

class _ChartState extends State<_Chart> {
  final _selected = _Channel.values.toSet();
  bool _paused = false;

  @override
  Widget build(BuildContext context) {
    final tr = widget.tr;
    return ColoredBox(
      color: _surface,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _PanelTitle(
              const _StationIcon(_StationGlyph.activity),
              tr('数据分析图表', 'DATA ANALYSIS'),
              color: _cyan,
              trailing: widget.onClose == null
                  ? null
                  : _Control(
                      icon: const _StationIcon(_StationGlyph.x),
                      width: 36,
                      tooltip: tr('关闭', 'Close'),
                      onPressed: widget.onClose,
                    ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _channel(_Channel.leftPower, tr('左动力 (L)', 'POWER L')),
                _channel(_Channel.rightPower, tr('右动力 (R)', 'POWER R')),
                _channel(_Channel.heading, tr('航向角', 'HEADING')),
                _Control(
                  label: _paused ? tr('继续', 'Resume') : tr('暂停', 'Pause'),
                  icon: _StationIcon(
                    _paused ? _StationGlyph.play : _StationGlyph.pause,
                  ),
                  onPressed: () => setState(() => _paused = !_paused),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Expanded(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: _background,
                  border: Border.all(color: _line),
                ),
                child: CustomPaint(
                  painter: const _ChartGrid(),
                  child: Center(
                    child: Text(
                      tr('暂无遥测数据', 'NO TELEMETRY DATA'),
                      style: const TextStyle(color: _muted, fontSize: 12),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _channel(_Channel channel, String label) {
    final selected = _selected.contains(channel);
    return _Control(
      label: label,
      selected: selected,
      onPressed: () => setState(() {
        if (selected) {
          _selected.remove(channel);
        } else {
          _selected.add(channel);
        }
      }),
    );
  }
}

class _ChartGrid extends CustomPainter {
  const _ChartGrid();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = _line
      ..strokeWidth = 1;
    for (var division = 1; division < 10; division++) {
      final x = size.width * division / 10;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (var division = 1; division < 6; division++) {
      final y = size.height * division / 6;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(_ChartGrid oldDelegate) => false;
}