import 'package:app_settings/app_settings.dart';
import 'package:flutter/material.dart';

import '../app_modules.dart';
import '../ccy/data/store.dart';
import 'video_profile.dart';

class CameraVideoSettings extends StatefulWidget {
  const CameraVideoSettings({
    super.key,
    required this.store,
    required this.preferences,
  });

  final Store store;
  final SettingsPreferences preferences;

  @override
  State<CameraVideoSettings> createState() => _CameraVideoSettingsState();
}

class _CameraVideoSettingsState extends State<CameraVideoSettings> {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (widget.store.connectedVehicleId != null) {
      widget.store.readCaptureMode().ignore();
    }
  }

  Future<void> _changeMode(CameraCaptureMode? target) async {
    if (target == null || target == widget.store.captureMode || _busy) return;
    final selection = widget.store.vehicleSelectionRevision;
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
          selection != widget.store.vehicleSelectionRevision) {
        return;
      }
      setState(() => _busy = true);
      await widget.store.changeCaptureMode(target);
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
    if (_busy || widget.preferences.saving) return;
    setState(() => _busy = true);
    try {
      await widget.preferences.update(key, value);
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
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.store,
    builder: (context, _) => StreamBuilder<Map<String, String>>(
      stream: widget.preferences.changes,
      initialData: widget.preferences.values,
      builder: (context, snapshot) {
        final current = widget.store.captureMode;
        final mode = current ?? CameraCaptureMode.fullHd;
        final preferred = VideoProfile(
          resolution: VideoResolution.fromPreference(
            snapshot.requireData[videoResolutionPreference]!,
          ),
          frameRate: VideoFrameRate.fromPreference(
            snapshot.requireData[videoFrameRatePreference]!,
          ),
        );
        final profile = mode.output(preferred);
        final english = Localizations.localeOf(context).languageCode == 'en';
        return Column(
          children: [
            ListTile(
              title: Text(localized(context, '相机采集模式', 'Camera capture mode')),
              subtitle: DropdownButton<CameraCaptureMode>(
                key: const ValueKey('camera.captureMode'),
                isExpanded: true,
                value: current,
                hint: Text(
                  widget.store.connectedVehicleId == null
                      ? localized(context, '连接车辆后可选', 'Connect a vehicle')
                      : localized(context, '等待板端', 'Waiting for vehicle'),
                ),
                disabledHint: current == null ? null : Text(current.label),
                items: [
                  for (final choice in CameraCaptureMode.values)
                    DropdownMenuItem(value: choice, child: Text(choice.label)),
                ],
                onChanged: current == null || _busy ? null : _changeMode,
              ),
            ),
            ListTile(
              title: Text(localized(context, '视频分辨率', 'Video resolution')),
              subtitle: DropdownButton<VideoResolution>(
                key: const ValueKey(videoResolutionPreference),
                isExpanded: true,
                value: profile.resolution,
                items: [
                  for (final resolution in mode.resolutions)
                    DropdownMenuItem(
                      value: resolution,
                      child: Text(resolution.label(english: english)),
                    ),
                ],
                onChanged: _busy || mode.resolutions.length == 1
                    ? null
                    : (value) {
                        if (value != null) {
                          _save(videoResolutionPreference, value.value);
                        }
                      },
              ),
            ),
            ListTile(
              title: Text(localized(context, '视频帧率', 'Video frame rate')),
              subtitle: DropdownButton<VideoFrameRate>(
                key: const ValueKey(videoFrameRatePreference),
                isExpanded: true,
                value: profile.frameRate,
                items: [
                  for (final rate in mode.rates)
                    DropdownMenuItem(value: rate, child: Text(rate.label)),
                ],
                onChanged: _busy || mode.rates.length == 1
                    ? null
                    : (value) {
                        if (value != null) {
                          _save(videoFrameRatePreference, value.value);
                        }
                      },
              ),
            ),
            if (_busy) const LinearProgressIndicator(),
          ],
        );
      },
    ),
  );
}

class VideoLatencySetting extends StatefulWidget {
  const VideoLatencySetting({super.key, required this.preferences});

  final SettingsPreferences preferences;

  @override
  State<VideoLatencySetting> createState() => _VideoLatencySettingState();
}

class _VideoLatencySettingState extends State<VideoLatencySetting> {
  bool _saving = false;

  Future<void> _save(bool enabled) async {
    if (_saving || widget.preferences.saving) return;
    setState(() => _saving = true);
    try {
      await widget.preferences.update(
        videoLatencyPreference,
        enabled ? 'on' : 'off',
      );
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
  Widget build(BuildContext context) => StreamBuilder<Map<String, String>>(
    stream: widget.preferences.changes,
    initialData: widget.preferences.values,
    builder: (context, snapshot) => SwitchListTile(
      key: const ValueKey('video.latency.toggle'),
      title: Text(localized(context, '显示视频延迟', 'Show video latency')),
      value: snapshot.requireData[videoLatencyPreference] == 'on',
      onChanged: _saving ? null : _save,
    ),
  );
}
