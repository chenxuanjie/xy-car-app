import 'package:app_module_api/app_module_api.dart';
import 'package:flutter/material.dart';

import '../logic.dart';
import 'update_localizations.dart';
import 'update_page.dart';
import 'update_startup_prompt.dart';
import 'update_transfer_feedback.dart';
import 'update_view_model.dart';

/// The host owns this module instance and its navigation callback.
final class UpdateModule implements AppModule, SettingsContributor {
  UpdateModule({
    required UpdateRepository repository,
    required this.navigateToUpdate,
    OpenUpdate? openUpdate,
    OpenUpdate? installUpdate,
  }) : assert(openUpdate == null || installUpdate == null),
       _installedVersion = repository.installedVersion,
       _repository = repository,
       _openUpdate = openUpdate,
       _installUpdate = installUpdate;

  /// Show the installed version on platforms without an update provider.
  UpdateModule.versionOnly({
    required InstalledAppVersion installedVersion,
    required this.navigateToUpdate,
  }) : _installedVersion = installedVersion,
       _repository = null,
       _openUpdate = null,
       _installUpdate = null;

  final InstalledAppVersion _installedVersion;
  final UpdateRepository? _repository;
  final OpenUpdate? _openUpdate;
  final OpenUpdate? _installUpdate;
  final void Function(BuildContext) navigateToUpdate;

  UpdateViewModel? _viewModel;
  Future<void>? _startupPrompt;

  UpdateViewModel get _initialized =>
      _viewModel ?? (throw StateError('Initialize UpdateModule first.'));

  @override
  String get id => 'app_update';

  @override
  List<LocalizationsDelegate<dynamic>> get localizationsDelegates => const [
    UpdateLocalizations.delegate,
  ];

  @override
  List<Locale> get supportedLocales => UpdateLocalizations.supportedLocales;

  @override
  List<SettingsEntry> get settingsEntries => [
    SettingsEntry(
      id: 'app_update.check',
      builder: (context) {
        final strings = UpdateLocalizations.of(context);
        return ListTile(
          leading: const Icon(Icons.system_update_outlined),
          title: Text(strings.title),
          subtitle: Text(
            _repository == null
                ? strings.viewVersion
                : strings.settingsDescription,
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => navigateToUpdate(context),
        );
      },
    ),
  ];

  @override
  Future<void> init() async {
    if (_viewModel != null) {
      throw StateError('Update module already initialized.');
    }
    final repository = _repository;
    _viewModel = repository == null
        ? UpdateViewModel.versionOnly(_installedVersion)
        : UpdateViewModel(
            repository: repository,
            openUpdate: _openUpdate,
            installUpdate: _installUpdate,
          );
  }

  /// Call after the first frame on a route that has a Navigator.
  Future<void> checkOnStartup(
    BuildContext context, {
    required UpdateSkipStore skipStore,
    Stream<UpdateTransferFeedback?>? transferUpdates,
  }) {
    final viewModel = _initialized;
    return _startupPrompt ??= showStartupUpdatePrompt(
      context: context,
      viewModel: viewModel,
      skipStore: skipStore,
      isCurrent: () => context.mounted && identical(_viewModel, viewModel),
      transferUpdates: transferUpdates,
    ).whenComplete(() => _startupPrompt = null);
  }

  Widget buildPage(
    BuildContext context, {
    String? appName,
    String? subtitle,
    Widget? appIcon,
    UpdateTransferFeedback? transfer,
  }) => UpdatePage(
    viewModel: _initialized,
    appName: appName,
    subtitle: subtitle,
    appIcon: appIcon,
    transfer: transfer,
  );

  Widget buildAboutPage(
    BuildContext context, {
    String? appName,
    String? subtitle,
    Widget? appIcon,
    UpdateTransferFeedback? transfer,
    List<Widget>? actions,
  }) => Scaffold(
    appBar: AppBar(
      title: Text(UpdateLocalizations.of(context).about),
      actions: actions,
    ),
    body: buildPage(
      context,
      appName: appName,
      subtitle: subtitle,
      appIcon: appIcon,
      transfer: transfer,
    ),
  );

  @override
  Future<void> dispose() async {
    final viewModel = _viewModel;
    _viewModel = null;
    viewModel?.dispose();
  }
}
