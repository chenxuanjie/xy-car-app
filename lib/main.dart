import 'dart:async';

import 'package:app_ai_assistant/app_ai_assistant.dart'
    show AssistantLocalizations;
import 'package:app_client/app_client.dart' show AppClientFailure;
import 'package:app_core/app_core.dart';
import 'package:app_identity/app_identity.dart';
import 'package:app_module_api/app_module_api.dart';
import 'package:app_settings/app_settings.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'src/app_modules.dart';
import 'src/ccy/ccy_preview.dart';
import 'src/ccy/data/store.dart';
import 'src/ccy/data/transport.dart';
import 'src/ccy/data/web_socket_transport.dart';
import 'src/station/station_assistant.dart';
import 'src/station/station_data.dart';
import 'src/station/station_fonts.dart';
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
part 'src/station/station_icon.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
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

ThemeData _stationAppTheme() {
  final theme = createAppTheme(
    seedColor: _cyan,
    brightness: Brightness.dark,
    fontFamily: kIsWeb ? stationCjkFont : null,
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
  @override
  void dispose() {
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
      builder: (context, snapshot) => MaterialApp(
        title: 'XY-CAR',
        debugShowCheckedModeBanner: false,
        locale: Locale(snapshot.requireData[languagePreference]!),
        localizationsDelegates: [
          ...GlobalMaterialLocalizations.delegates,
          ...modules.updates.localizationsDelegates,
          AssistantLocalizations.delegate,
        ],
        supportedLocales: const [Locale('zh'), Locale('en')],
        theme: _stationAppTheme(),
        navigatorObservers: [_videoRoutes],
        home: Builder(
          builder: (routeContext) => Theme(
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
            child: _Station(
              modules: modules,
              videoRoutes: _videoRoutes,
              checkStartupUpdate: () =>
                  modules.checkStartupUpdate(routeContext),
              newVehicleTransport: widget.newVehicleTransport,
              ccyThemeSelected:
                  snapshot.requireData[wideWebThemePreference] == 'ccy',
              videoProfile: VideoProfile(
                resolution: VideoResolution.fromPreference(
                  snapshot.requireData[videoResolutionPreference]!,
                ),
                frameRate: VideoFrameRate.fromPreference(
                  snapshot.requireData[videoFrameRatePreference]!,
                ),
              ),
              showVideoLatency:
                  kIsWeb &&
                  snapshot.requireData[videoLatencyPreference] == 'on',
              visionMode: VisionMode.values.byName(
                snapshot.requireData[videoDetectionPreference]!,
              ),
              onlyPeople:
                  snapshot.requireData[videoDetectionClassesPreference] ==
                  'person',
              videoFit: VideoFit.values.byName(
                snapshot.requireData[videoFitPreference]!,
              ),
            ),
          ),
        ),
        routes: {
          accountRoute: (_) => IdentityPage(
            controller: modules.identity,
            savedLogins: modules.savedLogins,
            serviceAddress: modules.canConfigureAccount
                ? modules.accountOrigin
                : null,
            onSaveServiceAddress: modules.canConfigureAccount
                ? modules.configureAccount
                : null,
          ),
          updateRoute: (_) => _UpdateScreen(modules: modules),
        },
      ),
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

enum _Section { map, camera, assistant, logs }

class _Station extends StatefulWidget {
  const _Station({
    required this.modules,
    required this.videoRoutes,
    required this.checkStartupUpdate,
    required this.newVehicleTransport,
    required this.ccyThemeSelected,
    required this.videoProfile,
    required this.showVideoLatency,
    required this.visionMode,
    required this.onlyPeople,
    required this.videoFit,
  });

  final StationModules modules;
  final RouteObserver<PageRoute<dynamic>> videoRoutes;
  final Future<void> Function() checkStartupUpdate;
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
  bool _wideCamera = true;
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
  int _accountGeneration = 0;
  bool _showLogs = false;
  bool _developerLogs = false;
  bool _stream = false;
  bool _receive = true;
  bool _automatic = false;
  bool _loop = false;
  bool _adding = false;
  _Section _section = _Section.map;

  @override
  void initState() {
    super.initState();
    _modules.identity.addListener(_observeAccount);
    _observeAccount();
    _vehicleLink.addListener(_observeVideoSelection);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_modules.identity.initialize());
      if (isBoardWeb) {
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
      unawaited(widget.checkStartupUpdate());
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
    if (_verifiedAccount == next) return;
    _verifiedAccount = next;
    _accountChanged();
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
    _modules.assistant.reset();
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
      context: context,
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
      context: context,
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

  void _settings({bool revealAiService = false}) {
    final aiServiceAnchor = revealAiService ? GlobalKey() : null;
    unawaited(
      Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (context) => _modules.settings.buildPage(
            context,
            showTransfer: false,
            groups: [
              SettingsGroup(
                title: (context) => localized(context, '地面站', 'Ground station'),
                icon: Icons.settings_input_antenna,
                leading: const _StationIcon(_StationGlyph.stationAntenna),
                entries: [
                  SettingsEntry(
                    id: 'station.device',
                    builder: (context) => ListTile(
                      leading: const _StationIcon(_StationGlyph.server),
                      title: Text(
                        localized(context, '设备连接', 'Device connection'),
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => _deviceSettings(context),
                    ),
                  ),
                  SettingsEntry(
                    id: 'station.wifi',
                    builder: (context) => ListTile(
                      leading: const Icon(Icons.wifi),
                      title: const Text('Wi-Fi'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => _wifiSettings(context),
                    ),
                  ),
                  _modules.settings.preferenceEntry(languagePreference),
                  if (kIsWeb &&
                      MediaQuery.sizeOf(context).width >= ccyMinimumWidth)
                    _modules.settings.preferenceEntry(wideWebThemePreference),
                ],
              ),
              SettingsGroup(
                title: (context) => localized(context, '视频', 'Video'),
                icon: Icons.videocam_outlined,
                entries: [
                  SettingsEntry(
                    id: 'station.cameraSettings',
                    builder: (context) => CameraVideoSettings(
                      store: _vehicleLink,
                      preferences: _modules.settings.preferences,
                    ),
                  ),
                  if (kIsWeb)
                    SettingsEntry(
                      id: videoLatencyPreference,
                      builder: (context) => VideoLatencySetting(
                        preferences: _modules.settings.preferences,
                      ),
                    ),
                ],
              ),
              SettingsGroup(
                title: (context) => localized(context, 'AI 服务', 'AI Service'),
                icon: Icons.auto_awesome_rounded,
                entries: [
                  SettingsEntry(
                    id: 'station.assistant',
                    builder: (context) => ListenableBuilder(
                      key: aiServiceAnchor,
                      listenable: _modules.identity,
                      builder: (context, _) =>
                          _modules.assistant.buildSettingsCard(
                            context,
                            onOpenAccount: () async {
                              await Navigator.of(
                                context,
                              ).pushNamed<void>(accountRoute);
                              await _modules.assistant.loadModels();
                            },
                          ),
                    ),
                  ),
                ],
              ),
              SettingsGroup(
                title: (context) =>
                    localized(context, '视觉检测', 'Vision detection'),
                icon: Icons.center_focus_strong_outlined,
                entries: [
                  SettingsEntry(
                    id: 'station.visionDetectionSettings',
                    builder: (context) => VisionDetectionSettings(
                      store: _vehicleLink,
                      preferences: _modules.settings.preferences,
                    ),
                  ),
                ],
              ),
              if (VehicleNotifications.supported)
                SettingsGroup(
                  title: (context) =>
                      localized(context, '系统通知', 'Notifications'),
                  icon: Icons.notifications_outlined,
                  entries: [
                    SettingsEntry(
                      id: vehicleOnlineNotificationPreference,
                      builder: (context) => VehicleNotificationSettings(
                        preferences: _modules.settings.preferences,
                      ),
                    ),
                  ],
                ),
              if (!isBoardWeb)
                SettingsGroup(
                  title: (context) =>
                      localized(context, '账号与版本', 'Account and version'),
                  icon: Icons.manage_accounts_outlined,
                  leading: const _StationIcon(_StationGlyph.manageAccounts),
                  entries: [
                    SettingsEntry(
                      id: 'identity.account',
                      builder: (context) => IdentityAccountTile(
                        controller: _modules.identity,
                        leading: const _StationIcon(
                          _StationGlyph.accountCircle,
                        ),
                        onTap: () =>
                            Navigator.of(context).pushNamed(accountRoute),
                      ),
                    ),
                    ..._modules.updates.settingsEntries,
                  ],
                ),
            ],
          ),
        ),
      ),
    );
    if (aiServiceAnchor != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (aiServiceAnchor.currentContext case final target?) {
          unawaited(Scrollable.ensureVisible(target, alignment: .08));
        }
      });
    }
  }

  void _openAssistantSettings(BuildContext _) =>
      _settings(revealAiService: true);

  void _showThemeSettings() {
    final entry = _modules.settings.preferenceEntry(wideWebThemePreference);
    unawaited(
      showDialog<void>(
        context: context,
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
                    _wifiSettings(this.context);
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

  void _wifiSettings(BuildContext context) {
    unawaited(
      Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => WifiPage(
            link: _vehicleLink,
            identity: _modules.identity,
            profiles: _modules.wifiProfiles,
            serviceScope: kIsWeb ? Uri.base.origin : _modules.accountOrigin,
            onSelectVehicle: _deviceSettings,
          ),
        ),
      ),
    );
  }

  Future<void> _deviceSettings(BuildContext context) async {
    final selection = await showDialog<VehicleSelection>(
      context: context,
      builder: (context) => _DeviceSettings(
        tr: (zh, en) => localized(context, zh, en),
        vehicles: _vehicles,
        onDiagnose: () {
          Navigator.of(context).pop();
          _openAssistant(AssistantTopic.connection);
        },
      ),
    );
    if (mounted && selection != null) {
      _vehicles.connect(selection);
    }
  }

  void _openAssistant(AssistantTopic topic) {
    unawaited(
      _modules.assistant.open(
        context,
        topic: topic,
        vehicles: _vehicles,
        onConfigureModels: _openAssistantSettings,
        video: topic == AssistantTopic.video
            ? _videoKey.currentState?.diagnosticSnapshot
            : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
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
          onAssistant: () => _openAssistant(AssistantTopic.connection),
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
                  onPressed: () => Navigator.pop(context),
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
    final camera = mobile ? _section == _Section.camera : _wideCamera;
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
        foreground: mobile && _section == _Section.logs ? _logPanel() : null,
        adding: _adding,
        waypoints: _waypoints,
        onSelectView: (camera) => setState(() => _wideCamera = camera),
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
    onDiagnose: () => _openAssistant(AssistantTopic.video),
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
                      child: _logPanel(
                        onClose: () => setState(() => _showLogs = false),
                      ),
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
            onPressed: () => _openAssistant(AssistantTopic.connection),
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
            onPressed: () => setState(() => _showLogs = !_showLogs),
            selected: _showLogs,
            height: 40,
          ),
        ],
      ),
    );
  }

  Widget _mobile({required bool stackVideoActions}) {
    final camera = _section == _Section.camera;
    final assistant = _section == _Section.assistant;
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
                  data: _stationAppTheme(),
                  child: _modules.assistant.buildTab(
                    _vehicles,
                    onConfigureModels: _openAssistantSettings,
                  ),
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
                _Section.map,
                const _StationIcon(_StationGlyph.map),
                tr('地图', 'MAP'),
              ),
              _nav(
                _Section.camera,
                const _StationIcon(_StationGlyph.video),
                tr('视频', 'VIDEO'),
              ),
              _nav(
                _Section.assistant,
                const Icon(Icons.support_agent_outlined),
                tr('AI 助手', 'AI ASSISTANT'),
              ),
              _nav(
                _Section.logs,
                const _StationIcon(_StationGlyph.fileText),
                tr('日志', 'LOG'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _nav(_Section section, Widget icon, String label) {
    final active = section == _section;
    return Expanded(
      child: Semantics(
        selected: active,
        child: InkWell(
          onTap: () {
            setState(() => _section = section);
            if (section == _Section.assistant) {
              unawaited(_modules.assistant.loadModels());
            }
          },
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
