import 'package:app_settings/app_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app_modules.dart';
import '../ccy/data/store.dart';
import '../state/foundation_providers.dart';
import '../state/station_providers.dart';
import '../station/settings_option_row.dart';
import 'video_profile.dart';

class CameraVideoSettings extends ConsumerStatefulWidget {
  const CameraVideoSettings({super.key, this.ccy = false});

  final bool ccy;

  @override
  ConsumerState<CameraVideoSettings> createState() =>
      _CameraVideoSettingsState();
}

class _CameraVideoSettingsState extends ConsumerState<CameraVideoSettings> {
  bool _busy = false;

  Store get _store => ref.read(vehicleStoreProvider);
  SettingsPreferences get _preferences => ref.read(settingsPreferencesProvider);

  @override
  void initState() {
    super.initState();
    if (_store.connectedVehicleId != null) {
      _store.readCaptureMode().ignore();
    }
  }

  Future<void> _changeMode(CameraCaptureMode? target) async {
    if (target == null || target == _store.captureMode || _busy) return;
    final selection = _store.vehicleSelectionRevision;
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(
            localized(context, '切换相机采集模式', 'Change camera capture mode'),
          ),
          content: Text(
            localized(
              context,
              '切换到 ${target.label} 会短暂中断本车所有观看端的视频。切换成功后会自动重连，建议停车后切换。',
              'Switching to ${target.label} briefly interrupts video for everyone viewing this vehicle. Video reconnects after the switch. Change modes while parked.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(localized(context, '取消', 'Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(localized(context, '切换', 'Switch')),
            ),
          ],
        ),
      );
      if (!mounted ||
          confirmed != true ||
          selection != _store.vehicleSelectionRevision) {
        return;
      }
      setState(() => _busy = true);
      await _store.changeCaptureMode(target);
    } on GatewayRequestException catch (error) {
      if (!mounted) return;
      final message = switch (error.code) {
        'camera_mode_busy' => localized(
          context,
          '相机正在切换，请稍后重试。',
          'The camera is switching. Try again shortly.',
        ),
        'camera_mode_failed' => localized(
          context,
          '新模式无法出帧，车辆已保留原设置。',
          'The new mode produced no frames. The vehicle kept its previous setting.',
        ),
        _ => localized(
          context,
          '未能确认切换结果，请检查车辆连接。',
          'Could not confirm the mode change. Check the vehicle connection.',
        ),
      };
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save(String key, String value) async {
    if (_busy || _preferences.saving) return;
    setState(() => _busy = true);
    try {
      await _preferences.update(key, value);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            localized(
              context,
              '无法保存配置，请重试。',
              'Could not save preferences. Try again.',
            ),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final current = ref.watch(cameraCaptureModeProvider);
    final linked = ref.watch(
      vehicleLinkStatusProvider.select(
        (status) => status.link == Link.connected,
      ),
    );
    final preferred = ref.watch(
      videoConfigProvider.select((video) => video.profile),
    );
    final mode = current ?? CameraCaptureMode.fullHd;
    final profile = mode.output(preferred);
    final english = Localizations.localeOf(context).languageCode == 'en';
    final hasVehicle = linked && _store.connectedVehicleId != null;
    return Column(
      children: [
        StationOptionRow<CameraCaptureMode>(
          ccy: widget.ccy,
          controlKey: const ValueKey('camera.captureMode'),
          label: localized(context, '相机采集模式', 'Camera capture mode'),
          value: current,
          hint: !hasVehicle
              ? localized(context, '连接车辆后可选', 'Connect a vehicle')
              : localized(context, '等待板端', 'Waiting for vehicle'),
          choices: [
            for (final choice in CameraCaptureMode.values)
              CcyChoice(choice, choice.label),
          ],
          onChanged: current == null || _busy ? null : _changeMode,
        ),
        StationOptionRow<VideoResolution>(
          ccy: widget.ccy,
          controlKey: const ValueKey(videoResolutionPreference),
          label: localized(context, '视频分辨率', 'Video resolution'),
          value: profile.resolution,
          choices: [
            for (final resolution in mode.resolutions)
              CcyChoice(resolution, resolution.label(english: english)),
          ],
          onChanged: _busy || mode.resolutions.length == 1
              ? null
              : (value) => _save(videoResolutionPreference, value.value),
        ),
        StationOptionRow<VideoFrameRate>(
          ccy: widget.ccy,
          controlKey: const ValueKey(videoFrameRatePreference),
          label: localized(context, '视频帧率', 'Video frame rate'),
          value: profile.frameRate,
          choices: [for (final rate in mode.rates) CcyChoice(rate, rate.label)],
          onChanged: _busy || mode.rates.length == 1
              ? null
              : (value) => _save(videoFrameRatePreference, value.value),
        ),
        if (_busy) const LinearProgressIndicator(),
      ],
    );
  }
}

class VideoLatencySetting extends ConsumerStatefulWidget {
  const VideoLatencySetting({super.key});

  @override
  ConsumerState<VideoLatencySetting> createState() =>
      _VideoLatencySettingState();
}

class _VideoLatencySettingState extends ConsumerState<VideoLatencySetting> {
  bool _saving = false;

  Future<void> _save(bool enabled) async {
    final preferences = ref.read(settingsPreferencesProvider);
    if (_saving || preferences.saving) return;
    setState(() => _saving = true);
    try {
      await preferences.update(videoLatencyPreference, enabled ? 'on' : 'off');
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              localized(
                context,
                '无法保存配置，请重试。',
                'Could not save preferences. Try again.',
              ),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled =
        ref.watch(preferenceProvider(videoLatencyPreference)) == 'on';
    return SwitchListTile(
      key: const ValueKey('video.latency.toggle'),
      title: Text(localized(context, '显示视频延迟', 'Show video latency')),
      value: enabled,
      onChanged: _saving ? null : _save,
    );
  }
}
