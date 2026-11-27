import 'package:app_settings/app_settings.dart';
import 'package:flutter/material.dart';

import '../app_modules.dart';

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
