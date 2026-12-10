import 'package:app_settings/app_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_modules.dart';
import 'vehicle_notifications.dart';

class VehicleNotificationSettings extends StatefulWidget {
  const VehicleNotificationSettings({super.key, required this.preferences});

  final SettingsPreferences preferences;

  @override
  State<VehicleNotificationSettings> createState() =>
      _VehicleNotificationSettingsState();
}

class _VehicleNotificationSettingsState
    extends State<VehicleNotificationSettings> {
  late final AppLifecycleListener _lifecycle;
  bool? _allowed;
  bool _saving = false;
  bool _permissionBusy = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _refreshPermission);
    _refreshPermission();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _refreshPermission() async {
    if (_permissionBusy) return;
    try {
      final allowed = await VehicleNotifications.isAllowed();
      if (mounted && !_permissionBusy) setState(() => _allowed = allowed);
    } on PlatformException {
      if (mounted) setState(() => _allowed = false);
    } on MissingPluginException {
      if (mounted) setState(() => _allowed = false);
    }
  }

  Future<void> _requestPermission() async {
    if (_permissionBusy) return;
    setState(() => _permissionBusy = true);
    try {
      final allowed = await VehicleNotifications.requestPermission();
      if (mounted) setState(() => _allowed = allowed);
    } on PlatformException {
      _showFailure();
    } finally {
      if (mounted) setState(() => _permissionBusy = false);
    }
  }

  Future<void> _openSettings() async {
    try {
      await VehicleNotifications.openSettings();
    } on PlatformException {
      _showFailure();
    }
  }

  void _showFailure() {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          localized(
            context,
            '无法更改通知设置',
            'Could not change notification settings',
          ),
        ),
      ),
    );
  }

  Future<void> _setEnabled(bool enabled) async {
    if (_saving || widget.preferences.saving) return;
    setState(() => _saving = true);
    try {
      await widget.preferences.update(
        vehicleOnlineNotificationPreference,
        enabled ? 'on' : 'off',
      );
      if (mounted && enabled && _allowed == false) await _requestPermission();
    } catch (_) {
      _showFailure();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<Map<String, String>>(
    stream: widget.preferences.changes,
    initialData: widget.preferences.values,
    builder: (context, snapshot) {
      final enabled =
          snapshot.requireData[vehicleOnlineNotificationPreference] == 'on';
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile.adaptive(
            title: Text(localized(context, '小车上线', 'Vehicle online')),
            subtitle: Text(
              enabled && _allowed == false
                  ? localized(
                      context,
                      '系统通知权限未开启',
                      'System notifications are disabled',
                    )
                  : localized(
                      context,
                      '地面站运行时提醒',
                      'Notify while the ground station is open',
                    ),
            ),
            value: enabled,
            onChanged: _saving || _permissionBusy ? null : _setEnabled,
          ),
          if (enabled && _allowed == false)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Wrap(
                children: [
                  TextButton(
                    onPressed: _permissionBusy ? null : _requestPermission,
                    child: Text(
                      localized(context, '允许系统通知', 'Allow notifications'),
                    ),
                  ),
                  TextButton(
                    onPressed: _openSettings,
                    child: Text(
                      localized(
                        context,
                        '系统通知设置',
                        'System notification settings',
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      );
    },
  );
}
