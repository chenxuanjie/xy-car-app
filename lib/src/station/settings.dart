part of '../../main.dart';

const _settingsWideWidth = 650.0;
const _aiServiceGroup = 'station.ai';

Widget _settingsDestination(
  StationModules modules, {
  required String title,
  required String tag,
  required Widget child,
}) => modules.usesCcySettings
    ? CcyPageShell(title: title, tag: tag, child: child)
    : child;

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
  Widget build(BuildContext context) => StreamBuilder<Map<String, String>>(
    stream: widget.modules.settings.preferences.changes,
    builder: (context, _) =>
        _buildLayout(context, ccy: widget.modules.usesCcySettings),
  );

  Widget _buildLayout(BuildContext context, {required bool ccy}) {
    final modules = widget.modules;
    final settings = modules.settings;
    final width = MediaQuery.sizeOf(context).width;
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
              onTap: () => widget.onOpenDevices(context),
            ),
          ),
          SettingsEntry(
            id: 'station.wifi',
            builder: (context) => _navigationRow(
              ccy: ccy,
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
        _developerGroup(ccy: ccy),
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
                builder: (context) => _accountEntry(context, ccy: ccy),
              ),
            ...modules.updates.settingsEntries,
          ],
        ),
    ];
    if (ccy) {
      return Theme(
        data: ccySettingsTheme(),
        child: CcySettingsPage(
          title: localized(context, '设置', 'Settings'),
          groups: groups,
          preferences: settings.preferences,
          options: modules.settingsOptions,
          initialGroupId: widget.initialGroupId,
        ),
      );
    }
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
      groups: groups,
    );
    return wide
        ? Scaffold(
            appBar: AppBar(leading: const BackButton()),
            body: page,
          )
        : page;
  }

  SettingsGroup _developerGroup({required bool ccy}) {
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
          (_) => ConfigLivePage(store: widget.store),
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

  Widget _accountEntry(BuildContext context, {bool ccy = false}) =>
      IdentityAccountTile(
        controller: widget.modules.identity,
        leading: ccy ? const _StationIcon(_StationGlyph.accountCircle) : null,
        onTap: () => Navigator.of(context).pushNamed(accountRoute),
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
