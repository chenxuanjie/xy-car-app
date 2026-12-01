part of '../../main.dart';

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
  const _DeviceSettings({
    required this.tr,
    required this.vehicles,
    required this.onDiagnose,
  });

  final _Translate tr;
  final StationVehicles vehicles;
  final VoidCallback onDiagnose;

  @override
  State<_DeviceSettings> createState() => _DeviceSettingsState();
}

class _DeviceSettingsState extends State<_DeviceSettings> {
  StationVehicles get _vehicles => widget.vehicles;
  final _saving = <String>{};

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

  Widget _vehicleTile(
    String id,
    DiscoveredVehicle? vehicle,
    SavedVehicle? saved,
  ) {
    final tr = widget.tr;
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
    final status = vehicle == null
        ? (_vehicles.failed
              ? tr('在线状态未知', 'Status unknown')
              : tr('离线', 'Offline'))
        : _vehicles.failed
        ? (online
              ? tr('上次在线', 'Last reported online')
              : tr('上次离线', 'Last reported offline'))
        : (online ? tr('云端在线', 'Cloud online') : tr('云端离线', 'Cloud offline'));
    return Column(
      key: ValueKey(id),
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(connected ? Icons.link : Icons.directions_car_outlined),
          title: Text(id, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(
            [
              status,
              if (vehicle?.networkMode case final mode?)
                mode.toUpperCase().replaceAll('_', ' + '),
              ?vehicle?.lanIp,
              '${vehicle == null ? tr('最后连接', 'Last connected') : tr('最后活跃', 'Last seen')} $day $time',
            ].join(' · '),
          ),
          selected: connected,
          enabled: available,
          onTap: available
              ? () => _select(_vehicles.directory.select(vehicle))
              : null,
          trailing: vehicle != null && online
              ? IconButton(
                  tooltip: tr('仅通过外网连接', 'Connect through cloud only'),
                  onPressed: () => _select(
                    _vehicles.directory.select(vehicle, remoteOnly: true),
                  ),
                  icon: const Icon(Icons.cloud_outlined),
                )
              : null,
        ),
        if (saved != null)
          SwitchListTile(
            key: ValueKey('auto-connect-$id'),
            contentPadding: const EdgeInsets.only(left: 40),
            dense: true,
            title: Text(tr('自动连接', 'Auto-connect')),
            value: saved.autoConnect,
            onChanged: _saving.contains(id)
                ? null
                : (enabled) => _saveAutoConnect(id, enabled),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final tr = widget.tr;
    return AlertDialog(
      title: Text(tr('车辆连接', 'Vehicle link')),
      scrollable: true,
      content: SizedBox(
        width: 430,
        child: ListenableBuilder(
          listenable: Listenable.merge([_vehicles, _vehicles.link]),
          builder: (context, _) {
            final connectedId = _vehicles.link.connectedVehicleId;
            final saved = _vehicles.saved.vehicles;
            final discovered = {
              for (final vehicle
                  in _vehicles.discovered ?? <DiscoveredVehicle>[])
                vehicle.id: vehicle,
            };
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (connectedId != null)
                  Text('${tr('当前车辆', 'Connected vehicle')} · $connectedId'),
                if (isBoardWeb)
                  OutlinedButton(
                    onPressed: _vehicles.link.link == Link.disconnected
                        ? () => _select(_boardVehicle)
                        : null,
                    child: Text(tr('连接本车', 'Connect to this vehicle')),
                  )
                else ...[
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: _VehicleSearchStatus(
                      loading: _vehicles.loading,
                      failed: _vehicles.failed,
                      tr: tr,
                    ),
                  ),
                  if (_vehicles.failed)
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            tr('无法获取云端车辆列表', 'Cloud vehicle list unavailable'),
                          ),
                        ),
                        TextButton(
                          onPressed: _vehicles.loading
                              ? null
                              : _vehicles.refresh,
                          child: Text(tr('重试', 'Retry')),
                        ),
                      ],
                    )
                  else if (_vehicles.discovered != null &&
                      discovered.isEmpty &&
                      saved.isEmpty)
                    Text(tr('暂无车辆报到', 'No vehicles have checked in')),
                  if (_vehicles.historySaveFailed)
                    Text(
                      tr('无法保存已连接的设备', 'Could not remember connected vehicle'),
                    ),
                  for (final id in {...discovered.keys, ...saved.keys})
                    _vehicleTile(id, discovered[id], saved[id]),
                  const Divider(),
                  TextButton.icon(
                    onPressed: _connectHotspot,
                    icon: const Icon(Icons.wifi_tethering),
                    label: Text(tr('连接车端热点', 'Connect to vehicle hotspot')),
                  ),
                ],
              ],
            );
          },
        ),
      ),
      actions: [
        TextButton.icon(
          onPressed: widget.onDiagnose,
          icon: const Icon(Icons.support_agent_outlined),
          label: Text(tr('诊断连接', 'Diagnose connection')),
        ),
        ListenableBuilder(
          listenable: _vehicles.link,
          builder: (context, _) => switch (_vehicles.link.link) {
            Link.disconnected => const SizedBox.shrink(),
            final link => OutlinedButton(
              onPressed: _vehicles.disconnect,
              child: Text(
                link == Link.connected
                    ? tr('断开连接', 'Disconnect')
                    : tr('取消连接', 'Cancel connection'),
              ),
            ),
          },
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('关闭', 'Close')),
        ),
      ],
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
