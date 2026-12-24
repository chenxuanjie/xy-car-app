import 'dart:async';

import 'package:app_ai_assistant/app_ai_assistant.dart'
    show AssistantAppearance, AssistantLocalizations;
import 'package:app_client/app_client.dart' show AppClientFailure;
import 'package:app_core/app_core.dart';
import 'package:app_core/settings_ui.dart';
import 'package:app_identity/app_identity.dart';
import 'package:app_module_api/app_module_api.dart';
import 'package:app_settings/app_settings.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_web_plugins/url_strategy.dart';

import 'src/app_modules.dart';
import 'src/ccy/ccy_preview.dart';
import 'src/ccy/config/config_designer_page.dart';
import 'src/ccy/config/config_live_page.dart';
import 'src/ccy/config/config_preview_page.dart';
import 'src/ccy/data/store.dart';
import 'src/ccy/data/transport.dart';
import 'src/ccy/data/web_socket_transport.dart';
import 'src/ccy/theme/tokens.dart';
import 'src/ccy/theme/type.dart';
import 'src/ccy/ui/ccy_button.dart';
import 'src/ccy/ui/kit.dart';
import 'src/ccy/ui/settings_shell.dart';
import 'src/station/station_data.dart';
import 'src/station/station_fonts.dart';
import 'src/station/station_navigation.dart';
import 'src/station/station_vehicles.dart';
import 'src/station/vehicle_discovery.dart';
import 'src/station/vehicle_notification_settings.dart';
import 'src/station/vehicle_notifications.dart';
import 'src/station/wifi_page.dart';
import 'src/updates/station_updates.dart';
import 'src/video/camera_fullscreen.dart';
import 'src/video/object_detections.dart';
import 'src/video/video_framing.dart';
import 'src/video/video_panel.dart';
import 'src/video/video_profile.dart';
import 'src/video/video_settings.dart';
import 'src/video/vision_detection_settings.dart';

part 'src/station/panels.dart';
part 'src/station/workspace.dart';
part 'src/station/dialogs.dart';
part 'src/station/mission_archive.dart';
part 'src/station/settings.dart';
part 'src/station/station_icon.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (kIsWeb) usePathUrlStrategy();
  final fontFallback = loadStationWebFontFallback();
  unawaited(loadStationWebFont());
  final modules = await StationModules.start();
  await fontFallback;
  runApp(XYCarApp(modules: modules));
}

const _background = Color(0xff020617);
const _surface = Color(0xff0f172a);
const _line = Color(0xff1e293b);
const _border = Color(0xff334155);
const _muted = Color(0xff94a3b8);
const _dim = Color(0xff64748b);
const _text = Color(0xffe2e8f0);
const _cyan = Color(0xff22d3ee);
const _teal = Color(0xff0891b2);
const _cyanText = Color(0xffa5f3fc);
const _yellow = Color(0xffeab308);

const _classicAssistantAppearance = AssistantAppearance(
  background: _background,
  surface: _surface,
  surfaceContainer: _line,
  text: _text,
  muted: _muted,
  outline: _border,
  primary: _cyan,
  onPrimary: _background,
  primaryContainer: _line,
  onPrimaryContainer: _cyanText,
  error: Colors.redAccent,
  disabledForeground: _dim,
  disabledBackground: _line,
  shadow: Colors.black,
  historySurface: _surface,
  referenceSurface: _surface,
);

const _ccyAssistantAppearance = AssistantAppearance(
  background: T.bg,
  surface: T.panel,
  surfaceContainer: T.raised,
  text: T.text1,
  muted: T.text2,
  outline: T.hair,
  primary: T.accent,
  onPrimary: T.onAccent,
  primaryContainer: T.accentDim,
  onPrimaryContainer: T.text1,
  error: T.danger,
  disabledForeground: T.text3,
  disabledBackground: T.raised,
  shadow: Colors.black,
  historySurface: T.panel,
  referenceSurface: T.panel,
);

ThemeData _stationAppTheme({required bool ccy}) {
  final theme =
      createAppTheme(
        seedColor: _cyan,
        brightness: Brightness.dark,
        fontFamily: kIsWeb ? stationCjkFont : null,
      ).copyWith(
        extensions: [
          ccy ? _ccyAssistantAppearance : _classicAssistantAppearance,
        ],
      );
  if (!kIsWeb) return theme;
  return theme.copyWith(
    textTheme: theme.textTheme.apply(fontFamilyFallback: stationCjkFallback),
    primaryTextTheme: theme.primaryTextTheme.apply(
      fontFamilyFallback: stationCjkFallback,
    ),
  );
}

class XYCarApp extends StatefulWidget {
  const XYCarApp({
    super.key,
    required this.modules,
    this.newVehicleTransport = WebSocketTransport.new,
  });

  final StationModules modules;
  final Transport Function() newVehicleTransport;

  @override
  State<XYCarApp> createState() => _XYCarAppState();
}

class _XYCarAppState extends State<XYCarApp> {
  final _videoRoutes = RouteObserver<PageRoute<dynamic>>();
  late final _navigation = StationNavigation(_buildStation);

  @override
  void dispose() {
    _navigation.dispose();
    unawaited(widget.modules.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final modules = widget.modules;
    final preferences = modules.settings.preferences;
    return StreamBuilder<Map<String, String>>(
      stream: preferences.changes,
      initialData: preferences.values,
      builder: (context, snapshot) => MaterialApp.router(
        title: 'XY-CAR',
        debugShowCheckedModeBanner: false,
        locale: Locale(snapshot.requireData[languagePreference]!),
        localizationsDelegates: [
          ...GlobalMaterialLocalizations.delegates,
          ...modules.updates.localizationsDelegates,
          AssistantLocalizations.delegate,
        ],
        supportedLocales: const [Locale('zh'), Locale('en')],
        theme: _stationAppTheme(
          ccy: snapshot.requireData[wideWebThemePreference] == 'ccy',
        ),
        routerConfig: _navigation.config,
      ),
    );
  }

  Widget _buildStation(BuildContext context) {
    final modules = widget.modules;
    final preferences = modules.settings.preferences;
    return StreamBuilder<Map<String, String>>(
      stream: preferences.changes,
      initialData: preferences.values,
      builder: (context, snapshot) {
        final values = snapshot.requireData;
        return _Station(
          modules: modules,
          navigation: _navigation,
          videoRoutes: _videoRoutes,
          newVehicleTransport: widget.newVehicleTransport,
          ccyThemeSelected: values[wideWebThemePreference] == 'ccy',
          videoProfile: VideoProfile(
            resolution: VideoResolution.fromPreference(
              values[videoResolutionPreference]!,
            ),
            frameRate: VideoFrameRate.fromPreference(
              values[videoFrameRatePreference]!,
            ),
          ),
          showVideoLatency: kIsWeb && values[videoLatencyPreference] == 'on',
          visionMode: VisionMode.values.byName(
            values[videoDetectionPreference]!,
          ),
          onlyPeople: values[videoDetectionClassesPreference] == 'person',
          videoFit: VideoFit.values.byName(values[videoFitPreference]!),
        );
      },
    );
  }
}

class _UpdateScreen extends StatelessWidget {
  const _UpdateScreen({required this.modules});

  final StationModules modules;

  @override
  Widget build(BuildContext context) {
    final source = modules.updateSource;
    return StreamBuilder<StationUpdateTransfer?>(
      stream: source?.transfers,
      initialData: source?.transfer,
      builder: (context, snapshot) => modules.updates.buildAboutPage(
        context,
        appName: 'XY-CAR',
        appIcon: const _StationIcon(_StationGlyph.activity, size: 52),
        subtitle: localized(context, '地面站控制终端', 'Ground station'),
        transfer: source?.feedback(
          snapshot.data,
          Localizations.localeOf(context),
        ),
      ),
    );
  }
}

class _Station extends StatefulWidget {
  const _Station({
    required this.modules,
    required this.navigation,
    required this.videoRoutes,
    required this.newVehicleTransport,
    required this.ccyThemeSelected,
    required this.videoProfile,
    required this.showVideoLatency,
    required this.visionMode,
    required this.onlyPeople,
    required this.videoFit,
  });

  final StationModules modules;
  final StationNavigation navigation;
  final RouteObserver<PageRoute<dynamic>> videoRoutes;
  final Transport Function() newVehicleTransport;
  final bool ccyThemeSelected;
  final VideoProfile videoProfile;
  final bool showVideoLatency;
  final VisionMode visionMode;
  final bool onlyPeople;
  final VideoFit videoFit;

  @override
  State<_Station> createState() => _StationState();
}

class _StationState extends State<_Station> {
  static const _desktopMinimumWidth = 960.0;

  StationModules get _modules => widget.modules;
  StationDataClient get _stationData => _modules.data;
  late final _vehicleLink = Store(newTransport: widget.newVehicleTransport);
  final _videoZoom = VideoZoom();
  final _videoKey = GlobalKey<VehicleVideoState>();
  final _fullscreenFocus = FocusNode();
  late final _browserFullscreen = CameraFullscreen(() {
    if (mounted && _cameraFullscreen) {
      setState(() => _cameraFullscreen = false);
    }
  });
  late bool _wideCamera = _section != StationLocation.map;
  bool _cameraFullscreen = false;
  int _videoSelectionRevision = 0;
  CameraCaptureMode? _captureMode;
  late final _vehicles = StationVehicles(
    directory: _modules.vehicleDirectory,
    link: _vehicleLink,
    saved: _modules.savedVehicles,
    autoConnectOnStartup: !isBoardWeb,
    onlineMonitor: VehicleNotifications.supported
        ? VehicleOnlineMonitor(
            (id) => VehicleNotifications.showOnline(id, english: _english),
          )
        : null,
  );
  AppLifecycleListener? _notificationLifecycle;
  StreamSubscription<Map<String, String>>? _notificationPreference;
  final _waypoints = <Offset>[];
  final _logs = <String>[];
  String _missionName = '';
  bool _accountMission = false;
  bool get _english => Localizations.localeOf(context).languageCode == 'en';
  String? _verifiedAccount;
  String? _assistantAccount;
  int _accountGeneration = 0;
  bool get _showLogs => _section == StationLocation.logs;
  bool _developerLogs = false;
  bool _stream = false;
  bool _receive = true;
  bool _automatic = false;
  bool _loop = false;
  bool _adding = false;
  StationNavigation get _navigation => widget.navigation;
  StationLocation get _section => _navigation.section;
  BuildContext get _navigatorContext =>
      _navigation.navigatorKey.currentState!.context;

  @override
  void initState() {
    super.initState();
    _modules.identity.addListener(_observeAccount);
    _observeAccount();
    _vehicleLink.requestDriverKey = _requestDriverKey;
    _vehicleLink.onDriverDenied = (message) {
      if (!mounted) return;
      ScaffoldMessenger.of(_navigatorContext)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    };
    _vehicleLink.addListener(_observeVideoSelection);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_modules.identity.initialize());
      const lanHost = String.fromEnvironment('XY_CAR_LAN_HOST');
      if (kIsWeb && !isBoardWeb && lanHost.isNotEmpty) {
        _vehicles.connect(VehicleSelection(
          vehicleId: null,
          routes: [(route: VehicleRoute.lan, endpoint: vehicleSocket(lanHost))],
        ));
      } else if (isBoardWeb) {
        _vehicles.connect(_boardVehicle);
      } else {
        _vehicles.start();
      }
      if (VehicleNotifications.supported) {
        final preferences = _modules.settings.preferences;
        _notificationPreference = preferences.changes.listen(
          (_) => _syncVehicleNotifications(),
        );
        _notificationLifecycle = AppLifecycleListener(
          onStateChange: (_) => _syncVehicleNotifications(),
        );
        _syncVehicleNotifications();
      }
      unawaited(_modules.checkStartupUpdate(_navigatorContext));
    });
  }

  void _syncVehicleNotifications() {
    final state = WidgetsBinding.instance.lifecycleState;
    final foreground =
        state == null ||
        state == AppLifecycleState.resumed ||
        state == AppLifecycleState.inactive;
    _vehicles.monitorOnline(
      foreground &&
          _modules
                  .settings
                  .preferences
                  .values[vehicleOnlineNotificationPreference] ==
              'on',
    );
  }

  void _observeAccount() {
    final identity = _modules.identity;
    if (identity.phase == IdentityStatus.restoring) return;
    final next = identity.isVerified ? identity.user?.id : null;
    final historyAccount = identity.phase == IdentityStatus.offlineCached
        ? identity.user?.id
        : next;
    if (_assistantAccount != historyAccount || _verifiedAccount != next) {
      _assistantAccount = historyAccount;
      _modules.assistant.reset();
    }
    if (_verifiedAccount != next) {
      _verifiedAccount = next;
      _accountChanged();
    }
  }

  Future<String?> _requestDriverKey(String vehicle) async {
    if (!mounted) return null;
    var key = '';
    return showDialog<String>(
      context: _navigatorContext,
      builder: (dialog) => AlertDialog(
        title: const Text('远程驾驶授权'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('$vehicle · 单车独占 · 连接后请手动解除急停'),
            const SizedBox(height: 12),
            TextField(
              autofocus: true,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(labelText: '驾驶凭证（60 秒内输入）'),
              onChanged: (value) => key = value,
              onSubmitted: (value) => Navigator.pop(dialog, value),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(dialog, key), child: const Text('验证并连接')),
        ],
      ),
    );
  }

  void _observeVideoSelection() {
    final revision = _vehicleLink.vehicleSelectionRevision;
    final mode = _vehicleLink.captureMode;
    if (_captureMode != mode) setState(() => _captureMode = mode);
    if (_videoSelectionRevision == revision) return;
    _videoSelectionRevision = revision;
    _videoZoom.reset();
  }

  @override
  void didUpdateWidget(_Station oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.videoFit != widget.videoFit) _videoZoom.reset();
    if (_section == StationLocation.map) _wideCamera = false;
    if (_section == StationLocation.camera) _wideCamera = true;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final media = MediaQuery.of(context);
    if (media.size.width - media.padding.horizontal < _desktopMinimumWidth &&
        _cameraFullscreen) {
      _cameraFullscreen = false;
      unawaited(_browserFullscreen.exit());
    }
  }

  @override
  void dispose() {
    _modules.identity.removeListener(_observeAccount);
    _notificationLifecycle?.dispose();
    unawaited(_notificationPreference?.cancel());
    _vehicles.dispose();
    _vehicleLink.removeListener(_observeVideoSelection);
    _vehicleLink.dispose();
    _videoZoom.dispose();
    _fullscreenFocus.dispose();
    if (_cameraFullscreen) unawaited(_browserFullscreen.exit());
    super.dispose();
  }

  String tr(String zh, String en) => _english ? en : zh;

  Future<void> _toggleLanguage() async {
    final preferences = _modules.settings.preferences;
    if (preferences.saving) return;
    try {
      await preferences.update(languagePreference, _english ? 'zh' : 'en');
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('无法保存语言设置', 'Could not save language'))),
        );
      }
    }
  }

  Future<void> _toggleVideoFit() async {
    final preferences = _modules.settings.preferences;
    if (preferences.saving) return;
    final next = preferences.values[videoFitPreference] == VideoFit.cover.name
        ? VideoFit.contain
        : VideoFit.cover;
    try {
      await preferences.update(videoFitPreference, next.name);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr('无法保存画面比例', 'Could not save video framing')),
          ),
        );
      }
    }
  }

  void _unavailable() {
    final message = tr('未连接设备，无法发送指令', 'Device offline. Command unavailable.');
    setState(() {
      _logs.insert(0, message);
      if (_logs.length > 100) _logs.removeLast();
    });
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _addWaypoint(Offset point) {
    setState(() => _waypoints.add(point));
  }

  void _accountChanged() {
    _accountGeneration++;
    _stationData.reset();
    setState(() {
      if (_accountMission) {
        _missionName = '';
        _waypoints.clear();
        _accountMission = false;
      }
    });
  }

  Future<void> _openMissionArchive() async {
    final generation = _accountGeneration;
    final result = await showDialog<StationMission>(
      context: _navigatorContext,
      builder: (context) => _MissionArchive(
        tr: tr,
        client: _stationData,
        current: (name: _missionName, waypoints: List.of(_waypoints)),
      ),
    );
    if (!mounted || result == null || generation != _accountGeneration) return;
    setState(() {
      _missionName = result.name;
      _accountMission = true;
      _waypoints
        ..clear()
        ..addAll(result.waypoints);
    });
  }

  void _chart() {
    showDialog<void>(
      context: _navigatorContext,
      builder: (context) => Dialog(
        backgroundColor: _surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: const BorderSide(color: _teal),
        ),
        child: SizedBox(
          width: 880,
          height: 520,
          child: _Chart(tr: tr, onClose: () => Navigator.pop(context)),
        ),
      ),
    );
  }

  void _settings() => _navigation.show(StationLocation.settings);

  void _openAssistantSettings(BuildContext _) =>
      _navigation.show(StationLocation.aiService);

  void _showThemeSettings() {
    final entry = _modules.settings.preferenceEntry(wideWebThemePreference);
    unawaited(
      showDialog<void>(
        context: _navigatorContext,
        builder: (context) => AlertDialog(
          content: SizedBox(
            width: 320,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                entry.builder(context),
                ListTile(
                  leading: const Icon(Icons.wifi),
                  title: const Text('Wi-Fi'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    Navigator.pop(context);
                    _navigation.show(StationLocation.wifi);
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('完成', 'Done')),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _deviceSettings(BuildContext context) async {
    final selection = await showDialog<VehicleSelection>(
      context: Navigator.maybeOf(context) == null ? _navigatorContext : context,
      builder: (context) => _DeviceSettings(
        tr: (zh, en) => localized(context, zh, en),
        vehicles: _vehicles,
      ),
    );
    if (mounted && selection != null) {
      _vehicles.connect(selection);
    }
  }

  void _openAssistant() {
    _navigation.show(StationLocation.assistant);
    unawaited(_modules.assistant.loadModels());
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => _buildNavigator(
      context,
      compact:
          constraints.maxWidth - MediaQuery.paddingOf(context).horizontal <
          _desktopMinimumWidth,
    ),
  );

  Widget _buildNavigator(BuildContext context, {required bool compact}) {
    return Navigator(
      key: _navigation.navigatorKey,
      observers: [widget.videoRoutes],
      pages: [
        MaterialPage<void>(
          key: const ValueKey('station'),
          child: Theme(
            data: ThemeData(
              brightness: Brightness.dark,
              colorScheme: const ColorScheme.dark(
                primary: _cyan,
                surface: _surface,
                onSurface: _text,
              ),
              scaffoldBackgroundColor: _background,
              dividerColor: _line,
              fontFamily: kIsWeb ? 'JetBrainsMono' : 'monospace',
              fontFamilyFallback: kIsWeb
                  ? const [stationCjkFont, ...stationCjkFallback]
                  : const ['Noto Sans SC', 'Microsoft YaHei', 'sans-serif'],
            ),
            child: _home(),
          ),
        ),
        if (_section == StationLocation.assistant && !compact) _assistantPage(),
        for (final location in _navigation.pages) _settingsPage(location),
      ],
      onDidRemovePage: (page) => Router.neglect(
        context,
        () => _navigation.didPop(StationLocation.fromPath(page.name ?? '/')),
      ),
    );
  }

  MaterialPage<void> _assistantPage() => MaterialPage<void>(
    key: const ValueKey(StationLocation.assistant),
    name: StationLocation.assistant.path,
    child: _assistant(),
  );

  Widget _assistant() => ListenableBuilder(
    listenable: _modules.identity,
    builder: (context, _) {
      final phase = _modules.identity.phase;
      return Column(
        children: [
          if (phase == IdentityStatus.offlineCached)
            MaterialBanner(
              content: Text(
                tr('正在显示本机保存的对话', 'Showing chats saved on this device'),
              ),
              actions: [
                TextButton(
                  onPressed: _modules.identity.restore,
                  child: Text(tr('重试登录', 'Retry sign-in')),
                ),
              ],
            ),
          Expanded(
            child: _modules.assistant.buildTab(
              onConfigureModels: _openAssistantSettings,
              historyLoading:
                  phase == IdentityStatus.initial ||
                  phase == IdentityStatus.restoring,
            ),
          ),
        ],
      );
    },
  );

  MaterialPage<void> _settingsPage(StationLocation location) =>
      MaterialPage<void>(
        key: ValueKey(location),
        name: location.path,
        child: Builder(
          builder: (context) => switch (location) {
            StationLocation.account => _settingsDestination(
              _modules,
              title: localized(context, '账号', 'Account'),
              tag: 'ACCOUNT',
              child: IdentityPage(
                controller: _modules.identity,
                savedLogins: _modules.savedLogins,
                signedInStatus: _modules.assistant.buildAccountSyncStatus(),
                serviceAddress: _modules.canConfigureAccount
                    ? _modules.accountOrigin
                    : null,
                onSaveServiceAddress: _modules.canConfigureAccount
                    ? _modules.configureAccount
                    : null,
              ),
            ),
            StationLocation.update => _settingsDestination(
              _modules,
              title: localized(context, '软件更新', 'Software update'),
              tag: 'UPDATE',
              child: _UpdateScreen(modules: _modules),
            ),
            StationLocation.wifi => _settingsDestination(
              _modules,
              title: 'Wi-Fi',
              tag: 'NETWORK',
              child: WifiPage(
                link: _vehicleLink,
                identity: _modules.identity,
                profiles: _modules.wifiProfiles,
                serviceScope: kIsWeb ? Uri.base.origin : _modules.accountOrigin,
                onSelectVehicle: _deviceSettings,
                showAppBar: !_modules.usesCcySettings,
              ),
            ),
            StationLocation.aiService
                when !_modules.usesCcySettings &&
                    MediaQuery.sizeOf(context).width < _settingsWideWidth =>
              _StationAiServiceSettings(modules: _modules, fullPage: true),
            _ => _StationSettingsPage(
              modules: _modules,
              store: _vehicleLink,
              onOpenDevices: _deviceSettings,
              initialGroupId: location == StationLocation.aiService
                  ? _aiServiceGroup
                  : null,
            ),
          },
        ),
      );

  Widget _home() => LayoutBuilder(
    builder: (context, constraints) {
      if (kIsWeb &&
          widget.ccyThemeSelected &&
          constraints.maxWidth >= ccyMinimumWidth) {
        return CcyPreview(
          store: _vehicleLink,
          video: _video(),
          videoActions: _videoActions(dense: true),
          onStationSettings: _settings,
          onThemeSettings: _showThemeSettings,
          onVehicleSettings: () => unawaited(_deviceSettings(context)),
          onAssistant: _openAssistant,
          mode: _section == StationLocation.monitor ? 'monitor' : 'play',
          onModeChanged: (mode) => _navigation.show(
            mode == 'monitor'
                ? StationLocation.monitor
                : StationLocation.camera,
          ),
        );
      }
      return _classicStation();
    },
  );

  Widget _classicStation() {
    return Scaffold(
      drawerEnableOpenDragGesture: !_cameraFullscreen,
      drawer: Drawer(
        backgroundColor: _background,
        width: 320,
        child: SafeArea(
          child: Column(
            children: [
              ListTile(
                title: const _Brand(),
                trailing: IconButton(
                  tooltip: tr('关闭', 'Close'),
                  onPressed: () => _navigation.navigatorKey.currentState!.pop(),
                  icon: const _StationIcon(_StationGlyph.x),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: _Control(
                  label: _english ? 'ZH / EN' : '中 / EN',
                  icon: const _StationIcon(_StationGlyph.globe),
                  width: double.infinity,
                  onPressed: _toggleLanguage,
                ),
              ),
              Expanded(child: _sidebar()),
            ],
          ),
        ),
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) =>
              constraints.maxWidth >= _desktopMinimumWidth
              ? _desktop()
              : _mobile(stackVideoActions: constraints.maxWidth < 480),
        ),
      ),
    );
  }

  Widget _sidebar() {
    return _Sidebar(
      tr: tr,
      vehicleLink: _vehicleLink,
      stream: _stream,
      receive: _receive,
      automatic: _automatic,
      loop: _loop,
      waypointCount: _waypoints.length,
      onStream: () => setState(() => _stream = !_stream),
      onReceive: () => setState(() => _receive = !_receive),
      onMode: (value) => setState(() => _automatic = value),
      onLoop: (value) => setState(() => _loop = value),
      onSend: _unavailable,
      onOpenMissions: _openMissionArchive,
    );
  }

  Widget _logPanel({VoidCallback? onClose}) {
    return _Logs(
      tr: tr,
      entries: _logs,
      developerMode: _developerLogs,
      onDeveloperMode: (value) => setState(() => _developerLogs = value),
      onClear: () => setState(_logs.clear),
      onClose: onClose,
      onSend: _unavailable,
    );
  }

  Widget _workspace({required bool mobile}) {
    final camera = mobile ? _section == StationLocation.camera : _wideCamera;
    final fullscreen = !mobile && _cameraFullscreen;
    return LayoutBuilder(
      builder: (context, box) => _Workspace(
        tr: tr,
        mobile: mobile,
        compact: box.maxWidth < 400,
        camera: camera,
        fullscreen: fullscreen,
        video: _video(shown: camera),
        fullscreenVideoActions: fullscreen ? _videoActions() : null,
        foreground: mobile && _showLogs ? _logPanel() : null,
        adding: _adding,
        waypoints: _waypoints,
        onSelectView: (camera) => _navigation.show(
          camera ? StationLocation.camera : StationLocation.map,
        ),
        onToggleFullscreen: !mobile && camera ? _toggleCameraFullscreen : null,
        onChangeMode: (adding) => setState(() => _adding = adding),
        onAdd: _addWaypoint,
        onRemove: (index) => setState(() => _waypoints.removeAt(index)),
        onClear: () => setState(_waypoints.clear),
        onOpenChart: _chart,
      ),
    );
  }

  Widget _video({bool shown = true}) => VehicleVideo(
    key: _videoKey,
    store: _vehicleLink,
    routes: widget.videoRoutes,
    profile: (_captureMode ?? CameraCaptureMode.fullHd).output(
      widget.videoProfile,
    ),
    showLatency: widget.showVideoLatency,
    visionMode: _captureMode == CameraCaptureMode.fullHd
        ? widget.visionMode
        : VisionMode.none,
    onlyPeople: widget.onlyPeople,
    zoom: _videoZoom,
    fit: widget.videoFit,
    shown: shown,
  );

  Widget _videoActions({bool dense = false}) => VideoToolbarActions(
    zoom: _videoZoom,
    fit: widget.videoFit,
    onToggleFit: _toggleVideoFit,
    dense: dense,
  );

  void _toggleCameraFullscreen() {
    if (_cameraFullscreen) {
      _exitCameraFullscreen();
      return;
    }
    setState(() => _cameraFullscreen = true);
    _fullscreenFocus.requestFocus();
    unawaited(_browserFullscreen.enter());
  }

  void _exitCameraFullscreen() {
    if (!_cameraFullscreen) return;
    setState(() => _cameraFullscreen = false);
    unawaited(_browserFullscreen.exit());
  }

  Widget _desktop() {
    return CallbackShortcuts(
      bindings: {
        if (_cameraFullscreen)
          const SingleActivator(LogicalKeyboardKey.escape):
              _exitCameraFullscreen,
      },
      child: Focus(
        focusNode: _fullscreenFocus,
        skipTraversal: true,
        child: Column(
          children: [
            if (!_cameraFullscreen) _desktopToolbar(),
            Expanded(
              child: Row(
                children: [
                  if (!_cameraFullscreen)
                    SizedBox(width: 320, child: _sidebar()),
                  Expanded(
                    key: const ValueKey('station.wideWorkspace'),
                    child: _workspace(mobile: false),
                  ),
                  if (_showLogs && !_cameraFullscreen)
                    SizedBox(
                      width: 320,
                      child: _logPanel(onClose: _toggleLogs),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _desktopToolbar() {
    return Container(
      height: 64,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: const BoxDecoration(
        color: _surface,
        border: Border(bottom: BorderSide(color: Color(0xff164e63))),
      ),
      child: Row(
        children: [
          _Brand(subtitle: tr('控制终端', 'CONTROL TERMINAL')),
          const SizedBox(width: 36),
          _Control(
            label: _english ? 'ZH / EN' : '中 / EN',
            icon: const _StationIcon(_StationGlyph.globe),
            onPressed: _toggleLanguage,
            foreground: _cyan,
            border: const Color(0xff155e75),
          ),
          const Spacer(),
          if (_wideCamera) _videoActions(),
          _Control(
            label: tr('车辆连接', 'VEHICLE LINK'),
            icon: const _StationIcon(_StationGlyph.server, size: 16),
            onPressed: () => unawaited(_deviceSettings(context)),
            border: _teal,
            background: const Color(0xff0e7490),
            foreground: _cyanText,
          ),
          const SizedBox(width: 16),
          const SizedBox(
            height: 32,
            child: VerticalDivider(width: 16, color: _border),
          ),
          const SizedBox(width: 8),
          _Control(
            icon: const Icon(Icons.support_agent_outlined),
            tooltip: tr('AI 助手', 'AI assistant'),
            onPressed: _openAssistant,
            width: 40,
            height: 40,
          ),
          const SizedBox(width: 8),
          _Control(
            icon: const _StationIcon(_StationGlyph.settings),
            tooltip: tr('系统设置', 'Settings'),
            onPressed: _settings,
            width: 40,
            height: 40,
          ),
          const SizedBox(width: 16),
          _Control(
            label: tr('日志', 'LOG'),
            icon: const _StationIcon(_StationGlyph.sidebar),
            onPressed: _toggleLogs,
            selected: _showLogs,
            height: 40,
          ),
        ],
      ),
    );
  }

  Widget _mobile({required bool stackVideoActions}) {
    final camera = _section == StationLocation.camera;
    final assistant = _section == StationLocation.assistant;
    return Column(
      children: [
        if (!assistant)
          Container(
            height: 58,
            decoration: const BoxDecoration(
              color: _surface,
              border: Border(bottom: BorderSide(color: Color(0xff164e63))),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                Builder(
                  builder: (context) => IconButton(
                    tooltip: tr('控制面板', 'Control panel'),
                    onPressed: () => Scaffold.of(context).openDrawer(),
                    icon: const _StationIcon(_StationGlyph.menu, color: _cyan),
                  ),
                ),
                const Expanded(child: _Brand(compact: true)),
                if (camera && !stackVideoActions) _videoActions(),
                TextButton.icon(
                  onPressed: () => unawaited(_deviceSettings(context)),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  icon: const _StationIcon(_StationGlyph.server, size: 14),
                  label: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _VehicleLinkStatus(
                        tr: tr,
                        store: _vehicleLink,
                        idleLabel: tr('车辆连接', 'Vehicle link'),
                      ),
                      _DeviceTemperatureText(
                        store: _vehicleLink,
                        label: tr('设备温度', 'Device temp.'),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: tr('系统设置', 'Settings'),
                  onPressed: _settings,
                  icon: const _StationIcon(
                    _StationGlyph.settings,
                    color: _muted,
                  ),
                ),
              ],
            ),
          ),
        if (camera && stackVideoActions)
          Container(
            alignment: Alignment.centerRight,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: const BoxDecoration(
              color: _surface,
              border: Border(bottom: BorderSide(color: Color(0xff164e63))),
            ),
            child: _videoActions(),
          ),
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              ExcludeSemantics(
                excluding: assistant,
                child: ExcludeFocus(
                  excluding: assistant,
                  child: _workspace(mobile: true),
                ),
              ),
              Visibility(
                visible: assistant,
                maintainState: true,
                child: Theme(
                  data: _stationAppTheme(ccy: widget.ccyThemeSelected),
                  child: _assistant(),
                ),
              ),
            ],
          ),
        ),
        Container(
          height: 64,
          decoration: const BoxDecoration(
            color: _background,
            border: Border(top: BorderSide(color: Color(0xff164e63))),
          ),
          child: Row(
            children: [
              _nav(
                StationLocation.map,
                const _StationIcon(_StationGlyph.map),
                tr('地图', 'MAP'),
              ),
              _nav(
                StationLocation.camera,
                const _StationIcon(_StationGlyph.video),
                tr('视频', 'VIDEO'),
              ),
              _nav(
                StationLocation.assistant,
                const Icon(Icons.support_agent_outlined),
                tr('AI 助手', 'AI ASSISTANT'),
              ),
              _nav(
                StationLocation.logs,
                const _StationIcon(_StationGlyph.fileText),
                tr('日志', 'LOG'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  void _toggleLogs() => _navigation.show(
    _showLogs
        ? (_wideCamera ? StationLocation.camera : StationLocation.map)
        : StationLocation.logs,
  );

  Widget _nav(StationLocation section, Widget icon, String label) {
    final active =
        section == _section ||
        (section == StationLocation.map && _section == StationLocation.home);
    return Expanded(
      child: Semantics(
        selected: active,
        child: InkWell(
          onTap: section == StationLocation.assistant
              ? _openAssistant
              : () => _navigation.show(section),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: active ? const Color(0xff08202d) : null,
              border: Border(
                top: BorderSide(
                  color: active ? _cyan : Colors.transparent,
                  width: 2,
                ),
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconTheme(
                  data: IconThemeData(size: 20, color: active ? _cyan : _dim),
                  child: icon,
                ),
                const SizedBox(height: 4),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 10,
                    color: active ? _cyan : _muted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

typedef _Translate = String Function(String zh, String en);
