part of '../../main.dart';

const _settingsWideWidth = 650.0;
const _aiServiceGroup = 'station.ai';

class _StationSettingsPage extends StatefulWidget {
  const _StationSettingsPage({
    required this.modules,
    required this.store,
    required this.onOpenDevices,
    required this.onOpenWifi,
    this.initialGroupId,
  });

  final StationModules modules;
  final Store store;
  final ValueChanged<BuildContext> onOpenDevices;
  final ValueChanged<BuildContext> onOpenWifi;
  final String? initialGroupId;

  @override
  State<_StationSettingsPage> createState() => _StationSettingsPageState();
}

class _StationSettingsPageState extends State<_StationSettingsPage> {
  late String? _groupId = widget.initialGroupId;

  @override
  Widget build(BuildContext context) {
    final modules = widget.modules;
    final settings = modules.settings;
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= _settingsWideWidth;
    final page = settings.buildPage(
      context,
      embedded: wide,
      showTransfer: false,
      selectedGroupId: _groupId,
      onSelectGroup: (id) => setState(() => _groupId = id),
      compactHeader: isBoardWeb
          ? null
          : (context) => Padding(
              padding: const EdgeInsets.only(top: 8),
              child: _accountEntry(context),
            ),
      groups: [
        SettingsGroup(
          id: 'station.general',
          title: (context) => localized(context, '地面站', 'Ground station'),
          icon: Icons.settings_input_antenna,
          entries: [
            SettingsEntry(
              id: 'station.device',
              builder: (context) => SettingsNavRow(
                leading: const _StationIcon(_StationGlyph.server),
                title: localized(context, '设备连接', 'Device connection'),
                onTap: () => widget.onOpenDevices(context),
              ),
            ),
            SettingsEntry(
              id: 'station.wifi',
              builder: (context) => SettingsNavRow(
                leading: const Icon(Icons.wifi),
                title: 'Wi-Fi',
                onTap: () => widget.onOpenWifi(context),
              ),
            ),
            settings.preferenceEntry(languagePreference),
            if (kIsWeb && width >= ccyMinimumWidth)
              settings.preferenceEntry(wideWebThemePreference),
          ],
        ),
        SettingsGroup(
          id: 'station.video',
          title: (context) => localized(context, '视频', 'Video'),
          icon: Icons.videocam_outlined,
          entries: [
            SettingsEntry(
              id: 'station.cameraSettings',
              builder: (context) => CameraVideoSettings(
                store: widget.store,
                preferences: settings.preferences,
              ),
            ),
            if (kIsWeb)
              SettingsEntry(
                id: videoLatencyPreference,
                builder: (context) =>
                    VideoLatencySetting(preferences: settings.preferences),
              ),
          ],
        ),
        SettingsGroup(
          id: _aiServiceGroup,
          title: (context) => localized(context, 'AI 服务', 'AI Service'),
          icon: Icons.auto_awesome_rounded,
          wideCard: false,
          compactSummary: (_) => modules.assistant.settingsSummary,
          compactPageBuilder: (_) =>
              _StationAiServiceSettings(modules: modules, fullPage: true),
          entries: [
            SettingsEntry(
              id: 'station.assistant',
              builder: (_) =>
                  _StationAiServiceSettings(modules: modules, fullPage: false),
            ),
          ],
        ),
        SettingsGroup(
          id: 'station.vision',
          title: (context) => localized(context, '视觉检测', 'Vision detection'),
          icon: Icons.center_focus_strong_outlined,
          entries: [
            SettingsEntry(
              id: 'station.visionDetectionSettings',
              builder: (context) => VisionDetectionSettings(
                store: widget.store,
                preferences: settings.preferences,
              ),
            ),
          ],
        ),
        if (VehicleNotifications.supported)
          SettingsGroup(
            id: 'station.notifications',
            title: (context) => localized(context, '系统通知', 'Notifications'),
            icon: Icons.notifications_outlined,
            entries: [
              SettingsEntry(
                id: vehicleOnlineNotificationPreference,
                builder: (context) => VehicleNotificationSettings(
                  preferences: settings.preferences,
                ),
              ),
            ],
          ),
        if (!isBoardWeb)
          SettingsGroup(
            id: 'station.accountAndVersion',
            title: (context) => wide
                ? localized(context, '账号与版本', 'Account and version')
                : localized(context, '版本与更新', 'Version and updates'),
            icon: Icons.manage_accounts_outlined,
            entries: [
              if (wide)
                SettingsEntry(id: 'identity.account', builder: _accountEntry),
              ...modules.updates.settingsEntries,
            ],
          ),
      ],
    );
    return wide
        ? Scaffold(
            appBar: AppBar(leading: const BackButton()),
            body: page,
          )
        : page;
  }

  Widget _accountEntry(BuildContext context) => IdentityAccountTile(
    controller: widget.modules.identity,
    onTap: () => Navigator.of(context).pushNamed(accountRoute),
  );
}

class _StationAiServiceSettings extends StatelessWidget {
  const _StationAiServiceSettings({
    required this.modules,
    required this.fullPage,
  });

  final StationModules modules;
  final bool fullPage;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: modules.identity,
    builder: (context, _) => modules.assistant.buildServiceSettings(
      context,
      fullPage: fullPage,
      onOpenAccount: () async {
        await Navigator.of(context).pushNamed<void>(accountRoute);
        if (context.mounted) await modules.assistant.loadModels();
      },
    ),
  );
}
