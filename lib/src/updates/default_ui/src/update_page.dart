import 'package:flutter/material.dart';

import '../logic.dart';
import 'update_localizations.dart';
import 'update_release_content.dart';
import 'update_transfer_feedback.dart';
import 'update_view_model.dart';

/// Default update content. The host supplies the route's app bar and app mark.
final class UpdatePage extends StatelessWidget {
  const UpdatePage({
    required this.viewModel,
    this.appName,
    this.subtitle,
    this.appIcon,
    this.transfer,
    super.key,
  });

  final UpdateViewModel viewModel;
  final String? appName;
  final String? subtitle;
  final Widget? appIcon;
  final UpdateTransferFeedback? transfer;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: viewModel,
    builder: (context, _) {
      final theme = Theme.of(context);
      final strings = UpdateLocalizations.of(context);
      final version = viewModel.installedVersion;
      final canCheck = viewModel.canCheck;
      final checking = viewModel.status == UpdateCheckStatus.checking;
      final checkMessage = switch (viewModel.status) {
        _ when !canCheck => strings.checkUnavailable,
        UpdateCheckStatus.checking => strings.checking,
        UpdateCheckStatus.current => strings.current,
        UpdateCheckStatus.failed => strings.failure(viewModel.failure!),
        _ => strings.checkDescription(version.platform),
      };
      return PopScope(
        canPop: viewModel.actionStatus != UpdateActionStatus.opening,
        child: SafeArea(
          top: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 28, 24, 36),
            children: [
              if (appName != null || appIcon != null || subtitle != null) ...[
                Center(
                  child: Column(
                    children: [
                      if (appIcon case final icon?) ...[
                        icon,
                        const SizedBox(height: 16),
                      ],
                      if (appName case final name?)
                        Text(
                          name,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.headlineMedium,
                        ),
                      if (subtitle case final description?) ...[
                        const SizedBox(height: 4),
                        Text(
                          description,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 28),
              ],
              Card(
                child: Column(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.verified_outlined),
                      title: Text(strings.installedVersion),
                      trailing: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 128),
                        child: Text(
                          '${version.versionName} (${version.buildNumber})',
                          textAlign: TextAlign.end,
                        ),
                      ),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      enabled: canCheck,
                      leading: const Icon(Icons.system_update_outlined),
                      title: Text(strings.check),
                      subtitle: Semantics(
                        liveRegion: true,
                        child: Text(checkMessage),
                      ),
                      trailing: checking
                          ? const SizedBox.square(
                              dimension: 22,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : canCheck
                          ? const Icon(Icons.chevron_right)
                          : null,
                      onTap: canCheck && !viewModel.isBusy
                          ? viewModel.check
                          : null,
                    ),
                  ],
                ),
              ),
              if (viewModel.candidate case final candidate?) ...[
                const SizedBox(height: 16),
                _releaseCard(context, strings, candidate),
              ],
            ],
          ),
        ),
      );
    },
  );

  Widget _releaseCard(
    BuildContext context,
    UpdateLocalizations strings,
    UpdateCandidate candidate,
  ) => Card(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(
              strings.available(candidate.manifest.versionName),
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          const SizedBox(height: 12),
          UpdateReleaseContent(
            candidate: candidate,
            viewModel: viewModel,
            transfer: transfer,
          ),
        ],
      ),
    ),
  );
}
