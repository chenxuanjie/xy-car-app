import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app_modules.dart' show localized;
import '../ccy/data/store.dart';
import '../ccy/theme/tokens.dart';
import '../ccy/theme/type.dart';
import '../ccy/ui/ccy_button.dart';
import '../ccy/ui/option_row.dart';
import '../ccy/ui/settings_shell.dart';
import '../state/foundation_providers.dart';
import '../state/station_providers.dart';
import 'vehicle_discovery.dart';
import 'wifi_profiles.dart';

class WifiPage extends ConsumerStatefulWidget {
  const WifiPage({
    super.key,
    required this.link,
    required this.profiles,
    required this.serviceScope,
    required this.onSelectVehicle,
    this.showAppBar = true,
  });

  final Store link;
  final WifiProfiles profiles;
  final String serviceScope;
  final Future<void> Function(BuildContext) onSelectVehicle;
  final bool showAppBar;

  @override
  ConsumerState<WifiPage> createState() => _WifiPageState();
}

class _WifiPageState extends ConsumerState<WifiPage> {
  static const _pollInterval = Duration(seconds: 1);
  static const _maxDhcpTimeout = 2147483646;
  final _form = GlobalKey<FormState>();
  final _hotspotForm = GlobalKey<FormState>();
  final _ipv4Form = GlobalKey<FormState>();
  final _sta = TextEditingController();
  final _ap = TextEditingController();
  final _staPassword = TextEditingController();
  final _apPassword = TextEditingController();
  final _dhcpTimeout = TextEditingController();
  final _staticIp = TextEditingController();
  final _netmask = TextEditingController();
  final _gateway = TextEditingController();
  String? _account;
  String? _vehicle;
  String? _error;
  String? _message;
  Map<String, dynamic>? _savedIpv4;
  bool _dhcp = true;
  bool _ipv4Dirty = false;
  Map<String, dynamic>? _status;
  String? _statusError;
  Object? _statusRequest;
  late Link _linkState;
  late int _selectionRevision;
  String _mode = 'sta_ap';
  bool _busy = false;
  bool _remember = false;
  int _generation = 0;
  Timer? _poller;

  String tr(String zh, String en) => localized(context, zh, en);

  @override
  void initState() {
    super.initState();
    final snapshot = ref.read(accountSnapshotProvider);
    _account = snapshot.isVerified ? snapshot.verifiedUserId : null;
    _linkState = ref.read(vehicleLinkStatusProvider).link;
    _selectionRevision = ref.read(vehicleSelectionRevisionProvider);
    _poller = Timer.periodic(_pollInterval, (_) => unawaited(_refresh()));
    unawaited(_refresh());
  }

  void _onAccountChanged(String? next) {
    if (next == _account) return;
    _account = next;
    _generation++;
    _loadProfile();
    setState(() {
      _busy = false;
      _message = null;
      _error = null;
    });
  }

  void _onLinkChanged({required Link next, required int revision}) {
    final selectionChanged = revision != _selectionRevision;
    if (next == _linkState && !selectionChanged) return;
    setState(() {
      _linkState = next;
      _selectionRevision = revision;
      _status = null;
      _statusError = null;
      _statusRequest = null;
      if (selectionChanged) {
        _vehicle = null;
        _generation++;
        _busy = false;
        _message = null;
        _error = null;
        _loadProfile();
        _loadIpv4(null);
      }
    });
    if (next == Link.connected) unawaited(_refresh());
  }

  Map<String, dynamic> _network(String name) =>
      _status?[name] as Map<String, dynamic>? ?? const {};

  Map<String, dynamic> get _operation =>
      _status?['operation'] as Map<String, dynamic>? ?? const {};

  static bool _optionalStrings(
    Map<String, dynamic> fields,
    List<String> keys,
  ) => keys.every((key) => fields[key] is String?);

  static bool _validIpv4(Object? value) =>
      value is Map<String, dynamic> &&
      value['dhcp'] is bool? &&
      value['dhcp_timeout'] is int? &&
      _optionalStrings(value, const ['ip', 'netmask', 'gateway']);

  static bool _validNetwork(Object? value) =>
      value == null ||
      value is Map<String, dynamic> &&
          value['connected'] is bool? &&
          value['acquiring_ip'] is bool? &&
          _optionalStrings(value, const [
            'ssid',
            'profile_ssid',
            'ip',
            'ipv4_error',
          ]) &&
          (value['ipv4'] == null || _validIpv4(value['ipv4']));

  static bool _validStatus(Map<String, dynamic> status) {
    final mode = status['mode'];
    final operation = status['operation'];
    return (mode == null || const {'sta_ap', 'sta', 'ap'}.contains(mode)) &&
        _validNetwork(status['sta']) &&
        _validNetwork(status['ap']) &&
        (operation == null ||
            operation is Map<String, dynamic> &&
                _optionalStrings(operation, const ['id', 'phase', 'error']));
  }

  void _loadProfile() {
    _staPassword.clear();
    _apPassword.clear();
    _remember = false;
    final account = _account;
    final vehicle = _vehicle;
    final saved = account == null || vehicle == null
        ? null
        : widget.profiles.read(widget.serviceScope, account, vehicle);
    _mode = saved?.mode ?? (_status?['mode'] as String? ?? 'sta_ap');
    _sta.text =
        saved?.sta ?? (_network('sta')['profile_ssid'] as String? ?? '');
    _ap.text = saved?.ap ?? (_network('ap')['profile_ssid'] as String? ?? '');
  }

  void _loadIpv4(Map<String, dynamic>? settings) {
    _savedIpv4 = settings;
    _dhcp = settings?['dhcp'] != false;
    _dhcpTimeout.text = settings?['dhcp_timeout']?.toString() ?? '';
    _staticIp.text = settings?['ip'] as String? ?? '';
    _netmask.text = settings?['netmask'] as String? ?? '';
    _gateway.text = settings?['gateway'] as String? ?? '';
    _ipv4Dirty = false;
  }

  Future<void> _refresh() async {
    if (_statusRequest != null || _linkState != Link.connected) return;
    final request = Object();
    _statusRequest = request;
    try {
      final status = await widget.link.requestWifi('get');
      if (!mounted || _statusRequest != request) return;
      final vehicle = status['vehicle_id'];
      if (vehicle is! String ||
          vehicle != widget.link.connectedVehicleId ||
          !_validStatus(status)) {
        throw const GatewayRequestException('invalid_response');
      }
      setState(() {
        _status = status;
        _statusError = null;
        final ipv4 = _network('sta')['ipv4'] as Map<String, dynamic>?;
        if (_vehicle != vehicle) {
          _vehicle = vehicle;
          _generation++;
          _busy = false;
          _loadProfile();
          _loadIpv4(ipv4);
        } else if (!_ipv4Dirty && !mapEquals(_savedIpv4, ipv4)) {
          _loadIpv4(ipv4);
        }
        widget.link.observeWifiOperation(
          _operation['id'] as String?,
          _operation['phase'] as String?,
        );
      });
    } on GatewayRequestException catch (error) {
      if (mounted && _statusRequest == request) {
        setState(() {
          _status = null;
          _statusError = error.code;
        });
      }
    } finally {
      if (_statusRequest == request) _statusRequest = null;
    }
  }

  Future<void> _run(Future<void> Function(int generation) action) async {
    final generation = _generation;
    setState(() {
      _busy = true;
      _error = null;
      _message = null;
    });
    try {
      await action(generation);
    } on GatewayRequestException catch (error) {
      if (mounted && generation == _generation) {
        setState(() => _error = error.code);
      }
    } catch (_) {
      if (mounted && generation == _generation) {
        setState(() => _error = 'profile_storage_failed');
      }
    } finally {
      if (mounted && generation == _generation) setState(() => _busy = false);
    }
  }

  void _save() {
    if (!_validateFullConfiguration()) return;
    final account = _account!;
    final vehicle = _vehicle!;
    unawaited(
      _run((generation) async {
        await widget.profiles.save(
          widget.serviceScope,
          account,
          vehicle,
          (mode: _mode, sta: _sta.text, ap: _ap.text),
          rememberPasswords: _remember,
          staPassword: _staPassword.text,
          apPassword: _apPassword.text,
        );
        if (mounted && generation == _generation) {
          setState(() => _message = tr('个人配置已保存', 'Personal profile saved'));
        }
      }),
    );
  }

  void _loadPasswords() {
    final account = _account!;
    final vehicle = _vehicle!;
    final profile = widget.profiles.read(widget.serviceScope, account, vehicle);
    if (profile == null || profile.sta != _sta.text || profile.ap != _ap.text) {
      return;
    }
    unawaited(
      _run((generation) async {
        final passwords = await widget.profiles.passwords(
          widget.serviceScope,
          account,
          vehicle,
          expectedProfile: profile,
        );
        if (mounted &&
            generation == _generation &&
            profile.sta == _sta.text &&
            profile.ap == _ap.text) {
          setState(() {
            _staPassword.text = passwords.sta;
            _apPassword.text = passwords.ap;
            _remember = passwords.sta.isNotEmpty || passwords.ap.isNotEmpty;
          });
        }
      }),
    );
  }

  void _saveIpv4() {
    if (!_ipv4Form.currentState!.validate()) return;
    final payload = {
      'dhcp': _dhcp,
      'dhcp_timeout': _dhcp
          ? int.parse(_dhcpTimeout.text.trim())
          : _savedIpv4!['dhcp_timeout'],
      if (!_dhcp) ...{
        'ip': _staticIp.text.trim(),
        'netmask': _netmask.text.trim(),
        'gateway': _gateway.text.trim(),
      },
    };
    unawaited(
      _run((generation) async {
        final reply = await widget.link.requestWifi('save_sta_ipv4', payload);
        final ipv4 = reply['ipv4'];
        if (ipv4 is! Map<String, dynamic> || !_validIpv4(ipv4)) {
          throw const GatewayRequestException('invalid_response');
        }
        if (mounted && generation == _generation) {
          // A poll started before the save can still carry the old settings.
          _statusRequest = null;
          setState(() {
            _loadIpv4(ipv4);
            _message = tr('网络配置已保存', 'Network configuration saved');
          });
          await _refresh();
        }
      }),
    );
  }

  bool _validateFullConfiguration() {
    final full = _form.currentState!.validate();
    final hotspot =
        _mode == 'sta' && _ap.text.isEmpty ||
        _hotspotForm.currentState!.validate();
    return full && hotspot;
  }

  Map<String, String> _access(String ssid, String password) => {
    'ssid': ssid,
    if (password.isNotEmpty) 'password': password,
  };

  void _applyHotspot() {
    if (!_hotspotForm.currentState!.validate()) return;
    _applyRequest({'ap': _access(_ap.text, _apPassword.text)});
  }

  void _applyFullConfiguration() {
    if (!_validateFullConfiguration()) return;
    _applyRequest({
      'mode': _mode,
      if (_sta.text.isNotEmpty) 'sta': _access(_sta.text, _staPassword.text),
      if (_ap.text.isNotEmpty) 'ap': _access(_ap.text, _apPassword.text),
    });
  }

  void _applyRequest(Map<String, Object?> payload) {
    unawaited(
      _run((generation) async {
        await widget.link.applyWifiConfiguration(payload, accountId: _account);
        if (!mounted || generation != _generation) return;
        setState(() {
          _message = tr('车辆已接收配置', 'Vehicle accepted the request');
          if (payload.containsKey('sta')) _staPassword.clear();
          if (payload.containsKey('ap')) _apPassword.clear();
        });
        await _refresh();
      }),
    );
  }

  void _confirm(String operationId) {
    unawaited(
      _run((generation) async {
        await widget.link.confirmWifiConfiguration(
          operationId,
          accountId: _account,
        );
        if (!mounted || generation != _generation) return;
        setState(() {
          _message = tr('车辆已保存网络配置', 'Vehicle saved the network configuration');
        });
        await _refresh();
      }),
    );
  }

  String? _ssidError(String? value, bool required) {
    if (value == null || value.isEmpty) {
      return required ? tr('请输入 SSID', 'Enter the SSID') : null;
    }
    return utf8.encode(value).length <= 32
        ? null
        : tr('SSID 最多 32 字节', 'SSID must be at most 32 bytes');
  }

  String? _passwordError(String? value) {
    if (value == null || value.isEmpty) return null;
    return RegExp(r'^[ -~]{8,63}$').hasMatch(value)
        ? null
        : tr('密码需要 8–63 位可打印 ASCII 字符', 'Use 8–63 printable ASCII characters');
  }

  Widget _networkFields(
    String title,
    TextEditingController ssid,
    TextEditingController password,
    bool required,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: sans(TS.caption, T.text2, w: FontWeight.w600)),
        const SizedBox(height: 6),
        TextFormField(
          controller: ssid,
          decoration: const InputDecoration(labelText: 'SSID'),
          validator: (value) => _ssidError(value, required),
        ),
        TextFormField(
          controller: password,
          obscureText: true,
          enableSuggestions: false,
          autocorrect: false,
          decoration: InputDecoration(labelText: tr('密码', 'Password')),
          validator: _passwordError,
        ),
      ],
    );
  }

  String _networkLabel(String name) {
    final network = _network(name);
    final isHotspot = name == 'ap';
    return switch (network['connected']) {
      true => [
        isHotspot ? tr('已开启', 'On') : tr('已连接', 'Connected'),
        network['ssid'],
        network['ip'],
      ].whereType<String>().join(' · '),
      false => isHotspot ? tr('未开启', 'Off') : tr('未连接', 'Disconnected'),
      _ => tr('状态未知', 'Unknown'),
    };
  }

  Widget _appLink() => Consumer(
    builder: (context, ref, _) {
      final status = ref.watch(vehicleLinkStatusProvider);
      final target = widget.link.activeTarget;
      if (status.link != Link.connected || target == null) {
        return const SizedBox.shrink();
      }
      final route = switch (target.route) {
        VehicleRoute.hotspot => tr('车端热点', 'Vehicle hotspot'),
        VehicleRoute.remote => tr('云端中继', 'Cloud relay'),
        VehicleRoute.lan => tr('局域网', 'LAN'),
      };
      final rtt = status.rttMs;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            [
              tr('App 当前连接', 'App connection'),
              route,
              if (rtt != null) '$rtt ms',
            ].join(' · '),
          ),
          SelectableText(target.endpoint.toString()),
          const SizedBox(height: 8),
        ],
      );
    },
  );

  String _statusLabel() => switch (_linkState) {
    Link.disconnected => tr('车辆未连接', 'Vehicle disconnected'),
    Link.connecting => tr('正在连接车辆', 'Connecting to vehicle'),
    Link.connected when _statusError != null => tr(
      'Wi-Fi 状态暂不可用',
      'Wi-Fi status unavailable',
    ),
    Link.connected => tr('正在读取 Wi-Fi 状态', 'Reading Wi-Fi status'),
  };

  String _phaseLabel(String phase) => switch (phase) {
    'applying' => tr('正在应用', 'Applying'),
    'confirm' => tr('等待确认', 'Awaiting confirmation'),
    'applied' => tr('已应用', 'Applied'),
    'rolled_back' => tr('已恢复原配置', 'Previous configuration restored'),
    'failed' => tr('应用失败', 'Apply failed'),
    _ => phase,
  };

  String _modeLabel(Object? mode) => switch (mode) {
    'sta_ap' => 'STA + AP',
    'sta' => tr('仅 STA', 'STA only'),
    'ap' => tr('仅 AP', 'AP only'),
    _ => tr('未知', 'Unknown'),
  };

  String _errorLabel(String error) => switch (error) {
    'local_wifi_required' => tr(
      '请通过车辆局域网或热点应用配置',
      'Apply from the vehicle LAN or hotspot',
    ),
    'wifi_service_unavailable' => tr(
      '车端 Wi-Fi 服务未启动',
      'Vehicle Wi-Fi service is unavailable',
    ),
    'password_required' => tr(
      '更换 SSID 时需要输入密码',
      'Enter the password for a new SSID',
    ),
    'request_timeout' => tr('车端请求超时', 'Vehicle request timed out'),
    'invalid_dhcp_timeout' => tr('动态IP超时时间无效', 'Invalid dynamic IP timeout'),
    'invalid_static_ipv4' || 'invalid_ipv4_configuration' => tr(
      '请检查 IP 和子网掩码',
      'Check the IP address and subnet mask',
    ),
    'invalid_ipv4_gateway' => tr(
      '网关应是同一网段内的另一台主机地址',
      'Enter a different host address on the same subnet',
    ),
    'ipv4_save_failed' => tr(
      '车端未能保存网络配置',
      'Vehicle could not save the network configuration',
    ),
    'ipv4_apply_failed' => tr(
      '配置已保存，当前未能应用到无线网卡',
      'Configuration saved. Could not apply it to the wireless interface.',
    ),
    'operation_busy' => tr(
      '车辆正在修改网络配置',
      'Vehicle network configuration is busy',
    ),
    'invalid_response' => tr('车端状态报文无效', 'Invalid vehicle status response'),
    'wlan0_activation_failed' => tr(
      'STA 未能连接并获取 IP',
      'STA did not connect and obtain an IP',
    ),
    'ap0_activation_failed' => tr('热点启动失败', 'Hotspot failed to start'),
    'sta_channel_unavailable' || 'unsupported_sta_channel' => tr(
      '无法读取可用的 STA 信道，热点配置未应用',
      'Could not determine a usable STA channel. Hotspot settings were not applied.',
    ),
    'sta_connection_changed' => tr(
      '检测到 STA 连接变化，已撤销热点修改',
      'The STA connection changed. Hotspot settings were rolled back.',
    ),
    'profile_storage_failed' => tr(
      '个人配置存储失败',
      'Personal profile could not be stored',
    ),
    _ => error,
  };

  String? _ipv4Error(String? value, {bool optional = false}) {
    final address = value?.trim() ?? '';
    if (optional && address.isEmpty) return null;
    final octets = address.split('.');
    final valid =
        octets.length == 4 &&
        octets.every(
          (octet) =>
              RegExp(r'^(0|[1-9][0-9]{0,2})$').hasMatch(octet) &&
              int.parse(octet) <= 255,
        );
    return valid ? null : tr('请输入有效的 IPv4 地址', 'Enter a valid IPv4 address');
  }

  Widget _ipv4Field(
    String label,
    TextEditingController controller, {
    bool optional = false,
  }) => TextFormField(
    controller: controller,
    enabled: !_busy,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    decoration: InputDecoration(labelText: label),
    onChanged: (_) => _ipv4Dirty = true,
    validator: (value) => _ipv4Error(value, optional: optional),
  );

  Widget _ipv4Configuration(bool canSave) {
    final station = _network('sta');
    final currentIp = station['ip'] as String?;
    final applyError = station['ipv4_error'] as String?;
    return Form(
      key: _ipv4Form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            tr('网络配置', 'Network configuration'),
            style: Theme.of(context).textTheme.titleSmall,
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(tr('动态IP', 'Dynamic IP')),
            value: _dhcp,
            onChanged: _busy
                ? null
                : (value) => setState(() {
                    _dhcp = value!;
                    _ipv4Dirty = true;
                  }),
          ),
          if (_dhcp) ...[
            TextFormField(
              controller: _dhcpTimeout,
              enabled: !_busy,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: tr('动态IP超时时间 (秒)', 'Dynamic IP timeout (seconds)'),
              ),
              onChanged: (_) => _ipv4Dirty = true,
              validator: (value) {
                final timeout = int.tryParse(value?.trim() ?? '');
                if (timeout != null &&
                    timeout >= 1 &&
                    timeout <= _maxDhcpTimeout) {
                  return null;
                }
                return _errorLabel('invalid_dhcp_timeout');
              },
            ),
            const SizedBox(height: 12),
            InputDecorator(
              decoration: const InputDecoration(labelText: 'IP'),
              child: SelectableText(
                currentIp ??
                    switch (station['acquiring_ip']) {
                      _ when _status == null => tr('状态未知', 'Unknown'),
                      true => tr('正在获取 IP', 'Obtaining an IP address'),
                      _ => tr('未获取到 IP', 'No IP address obtained'),
                    },
              ),
            ),
          ] else ...[
            _ipv4Field('IP', _staticIp),
            LayoutBuilder(
              builder: (context, constraints) {
                final mask = _ipv4Field(tr('子网掩码', 'Subnet mask'), _netmask);
                final gateway = _ipv4Field(
                  tr('网关', 'Gateway'),
                  _gateway,
                  optional: true,
                );
                if (constraints.maxWidth < 480) {
                  return Column(children: [mask, gateway]);
                }
                return Row(
                  children: [
                    Expanded(child: mask),
                    const SizedBox(width: 12),
                    Expanded(child: gateway),
                  ],
                );
              },
            ),
          ],
          if (applyError != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                _errorLabel(applyError),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton(
              onPressed: canSave ? _saveIpv4 : null,
              child: Text(tr('保存', 'Save')),
            ),
          ),
        ],
      ),
    );
  }

  Widget _fullConfiguration({required bool canApply, required bool canSave}) =>
      ExpansionTile(
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(bottom: 8),
        collapsedIconColor: T.text3,
        iconColor: T.text3,
        shape: const Border(),
        collapsedShape: const Border(),
        title: Text(
          tr('整车网络配置与个人预设', 'Full network settings and personal profile'),
          style: sans(TS.caption, T.text1, w: FontWeight.w600),
        ),
        children: [
          Form(
            key: _form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_account == null)
                  Text(
                    tr('登录后可保存个人配置', 'Sign in to save a personal profile'),
                    style: sans(TS.micro, T.text3),
                  ),
                CcyOptionRow<String>(
                  label: tr('模式', 'Mode'),
                  value: _mode,
                  choices: [
                    for (final mode in const ['sta_ap', 'sta', 'ap'])
                      CcyChoice(mode, _modeLabel(mode)),
                  ],
                  onChanged: _busy
                      ? null
                      : (value) => setState(() => _mode = value),
                ),
                const SizedBox(height: 16),
                _networkFields(
                  tr('上行 Wi-Fi（STA）', 'Uplink Wi-Fi (STA)'),
                  _sta,
                  _staPassword,
                  _mode != 'ap',
                ),
                if (WifiProfiles.canRememberPasswords && _account != null)
                  CcySwitchRow(
                    label: tr('在本机记住密码', 'Remember passwords on this device'),
                    value: _remember,
                    onChanged: _busy
                        ? null
                        : (value) => setState(() => _remember = value),
                  ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    OutlinedButton(
                      onPressed: canSave ? _save : null,
                      child: Text(tr('保存到我的配置', 'Save my profile')),
                    ),
                    if (WifiProfiles.canRememberPasswords && canSave)
                      TextButton(
                        onPressed: _loadPasswords,
                        child: Text(tr('填入我的密码', 'Use my saved passwords')),
                      ),
                    OutlinedButton(
                      onPressed: canApply ? _applyFullConfiguration : null,
                      child: Text(tr('应用整车配置', 'Apply full configuration')),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    ref.listen(
      accountSnapshotProvider.select(
        (snapshot) => snapshot.isVerified ? snapshot.verifiedUserId : null,
      ),
      (_, next) => _onAccountChanged(next),
    );
    ref.listen(
      vehicleLinkStatusProvider.select((status) => status.link),
      (_, next) => _onLinkChanged(
        next: next,
        revision: ref.read(vehicleSelectionRevisionProvider),
      ),
    );
    ref.listen(
      vehicleSelectionRevisionProvider,
      (_, revision) => _onLinkChanged(
        next: ref.read(vehicleLinkStatusProvider).link,
        revision: revision,
      ),
    );

    final canSave = !_busy && _account != null && _vehicle != null;
    final phase = _operation['phase'] as String?;
    final error = _error ?? _operation['error'] as String?;
    final waiting = const {'applying', 'confirm', 'finishing'}.contains(phase);
    final pending = widget.link.pendingWifiConfirmation(_account);
    final needsConfirmation =
        phase == 'confirm' && pending != null && _operation['id'] == pending;
    final local = widget.link.canConfigureWifi;
    final canApply = !_busy && !waiting && _status != null && local;
    final hotspotRunning = _network('ap')['connected'] == true;

    return Scaffold(
      appBar: widget.showAppBar ? AppBar(title: const Text('Wi-Fi')) : null,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
            child: CcySection(
              title: tr('车辆当前配置', 'Vehicle configuration'),
              tag: 'VEHICLE',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _appLink(),
                  if (_status == null) ...[
                    Text(_statusLabel(), style: sans(TS.caption, T.text2)),
                    if (_statusError case final String statusError)
                      Text(_errorLabel(statusError)),
                  ] else ...[
                    Text(
                      '${tr('车辆配置模式', 'Configured mode')} · '
                      '${_modeLabel(_status?['mode'])}',
                      style: sans(TS.caption, T.text2),
                    ),
                    Text(
                      'STA · ${_networkLabel('sta')}',
                      style: mono(TS.micro, T.text3, ls: 0.6),
                    ),
                    Text(
                      'AP · ${_networkLabel('ap')}',
                      style: mono(TS.micro, T.text3, ls: 0.6),
                    ),
                  ],
                  if (_linkState != Link.connected) ...[
                    Align(
                      alignment: Alignment.centerLeft,
                      child: CcyButton(
                        label: tr('查找车辆', 'Find vehicles'),
                        icon: Icons.search,
                        onTap: _linkState == Link.connecting
                            ? null
                            : () => widget.onSelectVehicle(context),
                      ),
                    ),
                  ],
                  const Divider(height: 32),
                  Form(
                    key: _hotspotForm,
                    child: _networkFields(
                      tr('车端热点（AP）', 'Vehicle hotspot (AP)'),
                      _ap,
                      _apPassword,
                      true,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      CcyButton(
                        label: hotspotRunning
                            ? tr('更新热点', 'Update hotspot')
                            : tr('开启热点', 'Enable hotspot'),
                        primary: true,
                        onTap: canApply ? _applyHotspot : null,
                      ),
                      if (needsConfirmation && local)
                        CcyButton(
                          label: tr('确认并保留', 'Confirm and keep'),
                          primary: true,
                          onTap: _busy ? null : () => _confirm(pending),
                        ),
                    ],
                  ),
                  if (_busy)
                    const Padding(
                      padding: EdgeInsets.only(top: 12),
                      child: LinearProgressIndicator(),
                    ),
                  if (phase != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(_phaseLabel(phase)),
                    ),
                  if (needsConfirmation && !local)
                    Text(
                      tr(
                        '请通过车辆局域网或热点确认配置',
                        'Confirm from the vehicle LAN or hotspot',
                      ),
                    ),
                  if (_message case final message?)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(message),
                    ),
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(
                        _errorLabel(error),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  if (_savedIpv4 != null) ...[
                    const Divider(height: 32),
                    _ipv4Configuration(!_busy && !waiting && _status != null),
                  ],
                  const SizedBox(height: 12),
                  _fullConfiguration(canApply: canApply, canSave: canSave),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _poller?.cancel();
    _sta.dispose();
    _ap.dispose();
    _staPassword.dispose();
    _apPassword.dispose();
    _dhcpTimeout.dispose();
    _staticIp.dispose();
    _netmask.dispose();
    _gateway.dispose();
    super.dispose();
  }
}
