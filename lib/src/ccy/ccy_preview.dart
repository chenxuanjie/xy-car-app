import 'package:flutter/material.dart';

import '../station/station_fonts.dart';
import 'app_shell.dart';
import 'data/store.dart';
import 'theme/tokens.dart';

// The reference canvas is clipped below 1280 logical pixels.
const ccyMinimumWidth = 1280.0;

class CcyPreview extends StatelessWidget {
  const CcyPreview({
    super.key,
    required this.store,
    required this.video,
    required this.videoActions,
    required this.onStationSettings,
    required this.onThemeSettings,
    required this.onVehicleSettings,
    this.onAssistant,
    this.mode = 'play',
    this.onModeChanged,
  });

  final Store store;
  final Widget video;
  final Widget videoActions;
  final VoidCallback onStationSettings;
  final VoidCallback onThemeSettings;
  final VoidCallback onVehicleSettings;
  final VoidCallback? onAssistant;
  final String mode;
  final ValueChanged<String>? onModeChanged;

  @override
  Widget build(BuildContext context) => Theme(
    data: ThemeData(
      brightness: Brightness.dark,
      scaffoldBackgroundColor: T.desk,
      fontFamily: 'Inter',
      fontFamilyFallback: const [stationCjkFont, ...stationCjkFallback],
    ),
    child: Scaffold(
      body: AppShell(
        store: store,
        video: video,
        videoActions: videoActions,
        onStationSettings: onStationSettings,
        onThemeSettings: onThemeSettings,
        onVehicleSettings: onVehicleSettings,
        onAssistant: onAssistant,
        initiallyShowModules:
            const String.fromEnvironment('XY_CAR_LAN_HOST').isNotEmpty ||
            const bool.fromEnvironment('XY_CAR_PREVIEW_RELAY'),
        mode: mode,
        onModeChanged: onModeChanged,
      ),
    ),
  );
}
