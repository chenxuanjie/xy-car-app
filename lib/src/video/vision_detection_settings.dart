import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app_modules.dart';
import '../state/foundation_providers.dart';
import '../state/station_providers.dart';
import '../station/settings_option_row.dart';
import 'video_profile.dart';

class VisionDetectionSettings extends ConsumerStatefulWidget {
  const VisionDetectionSettings({super.key, this.ccy = false});

  final bool ccy;

  @override
  ConsumerState<VisionDetectionSettings> createState() =>
      _VisionDetectionSettingsState();
}

class _VisionDetectionSettingsState
    extends ConsumerState<VisionDetectionSettings> {
  bool _busy = false;

  Future<void> _save(String key, String value) async {
    final preferences = ref.read(settingsPreferencesProvider);
    if (_busy || preferences.saving) return;
    setState(() => _busy = true);
    try {
      await preferences.update(key, value);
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
  }) => StationOptionRow<String>(
    ccy: widget.ccy,
    controlKey: ValueKey(preference),
    label: title,
    value: value,
    choices: [
      for (final choice in labels.entries) CcyChoice(choice.key, choice.value),
    ],
    onChanged: _busy || !available
        ? null
        : (choice) => _save(preference, choice),
    disabledMessage: available ? null : disabledMessage,
  );

  @override
  Widget build(BuildContext context) {
    final current = ref.watch(cameraCaptureModeProvider);
    final supportsDetection = current == CameraCaptureMode.fullHd;
    final storedDetection =
        ref.watch(preferenceProvider(videoDetectionPreference)) ?? 'none';
    final detection = supportsDetection ? storedDetection : 'none';
    final classes =
        ref.watch(preferenceProvider(videoDetectionClassesPreference)) ?? 'all';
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
          value: classes,
          labels: {
            'person': localized(context, '人', 'People'),
            'all': localized(context, '全部', 'All classes'),
          },
          available: detection == 'objects',
          disabledMessage: supportsDetection
              ? localized(context, '选择目标检测后可用', 'Enable object detection first')
              : unavailable,
        ),
        if (_busy) const LinearProgressIndicator(),
      ],
    );
  }
}
