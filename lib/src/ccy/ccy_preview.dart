import 'dart:async';

import 'package:flutter/material.dart';

import '../station/station_fonts.dart';
import 'app_shell.dart';
import 'data/demo_transport.dart';
import 'data/store.dart';
import 'theme/tokens.dart';

// The reference canvas is clipped below 1280 logical pixels.
const ccyMinimumWidth = 1280.0;

class CcyPreview extends StatefulWidget {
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
  State<CcyPreview> createState() => _CcyPreviewState();
}

class _CcyPreviewState extends State<CcyPreview> {
  static const _startInDemo = bool.fromEnvironment('XY_CAR_CCY_DEMO');

  Store? _demoStore;
  final List<Store> _disposingDemoStores = [];

  @override
  void initState() {
    super.initState();
    if (_startInDemo) _demoStore = _createDemoStore();
  }

  Store _createDemoStore() {
    final store = Store(newTransport: DemoTransport.new, isDemo: true);
    unawaited(store.connect());
    return store;
  }

  void _toggleDemo() {
    final previous = _demoStore;
    setState(() => _demoStore = previous == null ? _createDemoStore() : null);
    if (previous != null) {
      // Defer disposal until after the frame unmounts the scoped ProviderScope
      // so slice notifiers remove their listeners before Store.dispose().
      _disposingDemoStores.add(previous);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_disposingDemoStores.remove(previous)) previous.dispose();
      });
    }
  }

  @override
  void dispose() {
    _demoStore?.dispose();
    for (final store in _disposingDemoStores) {
      store.dispose();
    }
    _disposingDemoStores.clear();
    super.dispose();
  }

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
        store: _demoStore ?? widget.store,
        video: widget.video,
        videoActions: widget.videoActions,
        onStationSettings: widget.onStationSettings,
        onThemeSettings: widget.onThemeSettings,
        onVehicleSettings: widget.onVehicleSettings,
        onAssistant: widget.onAssistant,
        demoMods: const String.fromEnvironment('XY_CAR_LAN_HOST').isNotEmpty ||
            const bool.fromEnvironment('XY_CAR_PREVIEW_RELAY'),
        demoMode: widget.mode,
        onModeChanged: widget.onModeChanged,
        onToggleDemo: _toggleDemo,
      ),
    ),
  );
}
