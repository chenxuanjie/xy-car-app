import 'package:app_settings/app_settings.dart';
import 'package:flutter/material.dart';

import '../app_modules.dart';
import '../ccy/data/store.dart';
import 'video_profile.dart';

class VisionDetectionSettings extends StatefulWidget {
  const VisionDetectionSettings({
    super.key,
    required this.store,
    required this.preferences,
  });

  final Store store;
  final SettingsPreferences preferences;

  @override
  State<VisionDetectionSettings> createState() =>
      _VisionDetectionSettingsState();
}

class _VisionDetectionSettingsState extends State<VisionDetectionSettings> {
  bool _busy = false;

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

  Widget _detectionChoice(
    BuildContext context, {
    required String title,
    required String preference,
    required String value,
    required Map<String, String> labels,
    required bool available,
    String? disabledMessage,
  }) => ListTile(
    title: Text(title),
    subtitle: Tooltip(
      message: available ? '' : disabledMessage ?? '',
      child: DropdownButton<String>(
        key: ValueKey(preference),
        isExpanded: true,
        value: value,
        items: [
          for (final choice in labels.entries)
            DropdownMenuItem(value: choice.key, child: Text(choice.value)),
        ],
        onChanged: _busy || !available
            ? null
            : (choice) {
                if (choice != null) _save(preference, choice);
              },
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.store,
    builder: (context, _) => StreamBuilder<Map<String, String>>(
      stream: widget.preferences.changes,
      initialData: widget.preferences.values,
      builder: (context, snapshot) {
        final current = widget.store.captureMode;
        final supportsDetection = current == CameraCaptureMode.fullHd;
        final detection = supportsDetection
            ? snapshot.requireData[videoDetectionPreference]!
            : 'none';
        final unavailable = localized(
          context,
          '仅支持 1080p 和 720p',
          'Available in 1080p and 720p',
        );
        return Column(
          children: [
            _detectionChoice(
              context,
              title: localized(context, '识别模式', 'Detection mode'),
              preference: videoDetectionPreference,
              value: detection,
              labels: {
                'none': localized(context, '无', 'None'),
                'objects': localized(context, '目标检测', 'Object detection'),
                'pose': localized(context, '人体关键点', 'Human pose'),
              },
              available: supportsDetection,
              disabledMessage: unavailable,
            ),
            _detectionChoice(
              context,
              title: localized(context, '画框范围', 'Show boxes for'),
              preference: videoDetectionClassesPreference,
              value: snapshot.requireData[videoDetectionClassesPreference]!,
              labels: {
                'person': localized(context, '人', 'People'),
                'all': localized(context, '全部', 'All classes'),
              },
              available: detection == 'objects',
              disabledMessage: supportsDetection
                  ? localized(
                      context,
                      '选择目标检测后可用',
                      'Enable object detection first',
                    )
                  : unavailable,
            ),
            if (_busy) const LinearProgressIndicator(),
          ],
        );
      },
    ),
  );
}
