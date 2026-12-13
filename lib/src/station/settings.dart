part of '../../main.dart';

const _settingsWideWidth = 650.0;
const _aiServiceGroup = 'station.ai';

Widget _settingsDestination({
  required bool ccy,
  required String title,
  required String tag,
  required Widget child,
}) => ccy ? CcyPageShell(title: title, tag: tag, child: child) : child;

class _StationSettingsPage extends ConsumerWidget {
  const _StationSettingsPage({
    required this.onOpenDevices,
    this.initialGroupId,
  });

  final ValueChanged<BuildContext> onOpenDevices;
  final String? initialGroupId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final modules = ref.watch(stationModulesProvider);
    final store = ref.watch(vehicleStoreProvider);
    final ccy = ref.watch(ccyThemeSelectedProvider);
    return LayoutBuilder(
      builder: (context, constraints) => _buildLayout(
        context,
        modules: modules,
        store: store,
        width: constraints.maxWidth,
        ccy: ccy,
      ),
    );
  }

  Widget _buildLayout(
    BuildContext context, {
    required StationModules modules,
    required Store store,
    required double width,
    required bool ccy,
  }) {
    final settings = modules.settings;
    final wide = width >= _settingsWideWidth;
    final groups = [
      SettingsGroup(
        id: 'station.general',
        title: (context) => localized(context, '地面站', 'Ground station'),
        icon: Icons.settings_input_antenna,
        entries: [
          SettingsEntry(
            id: 'station.device',
            builder: (context) => _navigationRow(
              ccy: ccy,
              leading: const _StationIcon(_StationGlyph.server),
              title: localized(context, '设备连接', 'Device connection'),
              onTap: () => onOpenDevices(context),
            ),
          ),
          SettingsEntry(
            id: 'station.wifi',
            builder: (context) => _navigationRow(
              ccy: ccy,
              leading: const Icon(Icons.wifi),
              title: 'Wi-Fi',
              onTap: () =>
                  StationNavigation.of(context).show(StationLocation.wifi),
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
              store: store,
              preferences: settings.preferences,
              ccy: ccy,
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
        onOpenCompactPage: (context) =>
            StationNavigation.of(context).show(StationLocation.aiService),
        entries: [
          SettingsEntry(
            id: 'station.assistant',
            builder: (_) => const _StationAiServiceSettings(fullPage: false),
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
              store: store,
              preferences: settings.preferences,
              ccy: ccy,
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
      if (const bool.fromEnvironment('CCY_CONFIG_SPIKE'))
        _developerGroup(store: store, ccy: ccy),
      if (!isBoardWeb)
        SettingsGroup(
          id: 'station.accountAndVersion',
          title: (context) => ccy || wide
              ? localized(context, '账号与版本', 'Account and version')
              : localized(context, '版本与更新', 'Version and updates'),
          icon: Icons.manage_accounts_outlined,
          entries: [
            if (ccy || wide)
              SettingsEntry(
                id: 'identity.account',
                builder: (context) => _accountEntry(context, modules, ccy: ccy),
              ),
            ...modules.updates.settingsEntries,
          ],
        ),
    ];
    if (ccy && !wide) {
      return Theme(
        data: ccySettingsTheme(),
        child: CcySettingsPage(
          title: localized(context, '设置', 'Settings'),
          groups: groups,
          preferences: settings.preferences,
          options: modules.settingsOptions,
          initialGroupId: initialGroupId,
        ),
      );
    }
    final page = settings.buildPage(
      context,
      embedded: wide,
      showTransfer: false,
      wideLayoutStyle: SettingsWideLayoutStyle.paradigm2,
      selectedGroupId: initialGroupId,
      compactHeader: isBoardWeb
          ? null
          : (context) => Padding(
              padding: const EdgeInsets.only(top: 8),
              child: _accountEntry(context, modules),
            ),
      groups: groups,
    );
    if (!wide) return page;
    final scaffold = Scaffold(
      appBar: AppBar(leading: const BackButton()),
      body: page,
    );
    return ccy ? Theme(data: ccySettingsTheme(), child: scaffold) : scaffold;
  }

  SettingsGroup _developerGroup({required Store store, required bool ccy}) {
    SettingsEntry entry(
      String id,
      IconData icon,
      String chinese,
      String english,
      WidgetBuilder page, {
      SettingsLabel? summary,
    }) => SettingsEntry(
      id: 'dev.config.$id',
      builder: (context) => _navigationRow(
        ccy: ccy,
        title: localized(context, chinese, english),
        subtitle: summary?.call(context),
        leading: Icon(icon),
        onTap: () => unawaited(
          Navigator.of(context).push<void>(MaterialPageRoute(builder: page)),
        ),
      ),
    );

    return SettingsGroup(
      id: 'station.developer',
      title: (context) => localized(context, '开发', 'Developer'),
      icon: Icons.science_outlined,
      entries: [
        entry(
          'normal',
          Icons.dashboard_customize_outlined,
          '模块卡配置预览',
          'Module card preview',
          (_) => const ConfigPreviewPage(),
          summary: (context) => localized(
            context,
            '由 capabilities.json + layout.json 生成',
            'Render capabilities.json and layout.json',
          ),
        ),
        entry(
          'demo',
          Icons.widgets_outlined,
          '全形状演示',
          'All control types',
          (_) => const ConfigPreviewPage(scenario: 'demo'),
          summary: (context) => localized(
            context,
            '9 种控件 + 假模块数据',
            'Nine controls with sample data',
          ),
        ),
        entry(
          'live',
          Icons.sensors_outlined,
          '实时配置卡',
          'Live configuration card',
          (_) => ConfigLivePage(store: store),
          summary: (context) => localized(
            context,
            '用真实遥测驱动同一套渲染器',
            'Preview with live telemetry',
          ),
        ),
        entry(
          'designer',
          Icons.design_services_outlined,
          '布局设计器',
          'Layout designer',
          (_) => const ConfigDesignerPage(),
          summary: (context) => localized(
            context,
            '增删排序 + 实时校验 + 导出 JSON',
            'Edit, validate and export JSON',
          ),
        ),
        entry(
          'broken',
          Icons.bug_report_outlined,
          '校验失败示例',
          'Invalid layout example',
          (_) => const ConfigPreviewPage(scenario: 'broken'),
        ),
      ],
    );
  }

  Widget _accountEntry(
    BuildContext context,
    StationModules modules, {
    bool ccy = false,
  }) => IdentityAccountTile(
    controller: modules.identity,
    leading: ccy ? const _StationIcon(_StationGlyph.accountCircle) : null,
    onTap: () => StationNavigation.of(context).show(StationLocation.account),
  );

  Widget _navigationRow({
    required bool ccy,
    required String title,
    required Widget leading,
    required VoidCallback onTap,
    String? subtitle,
  }) => ccy
      ? ListTile(
          title: Text(title),
          subtitle: subtitle == null ? null : Text(subtitle),
          leading: leading,
          trailing: const Icon(Icons.chevron_right),
          onTap: onTap,
        )
      : SettingsNavRow(
          title: title,
          subtitle: subtitle,
          leading: leading,
          onTap: onTap,
        );
}

class _StationAiServiceSettings extends ConsumerWidget {
  const _StationAiServiceSettings({required this.fullPage});

  final bool fullPage;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final assistant = ref.watch(stationAssistantProvider);
    ref.watch(accountSnapshotProvider);
    return assistant.buildServiceSettings(
      context,
      fullPage: fullPage,
      onOpenAccount: () =>
          StationNavigation.of(context).show(StationLocation.account),
    );
  }
}
