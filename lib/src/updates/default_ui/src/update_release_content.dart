import 'package:flutter/material.dart';

import '../logic.dart';
import 'update_localizations.dart';
import 'update_transfer_feedback.dart';
import 'update_view_model.dart';

/// Release details and transfer controls shared by the manual and startup UI.
final class UpdateReleaseContent extends StatelessWidget {
  const UpdateReleaseContent({
    required this.candidate,
    required this.viewModel,
    this.transfer,
    this.actionsEnabled = true,
    this.onActionFinished,
    super.key,
  });

  final UpdateCandidate candidate;
  final UpdateViewModel viewModel;
  final UpdateTransferFeedback? transfer;
  final bool actionsEnabled;
  final VoidCallback? onActionFinished;

  @override
  Widget build(BuildContext context) {
    final strings = UpdateLocalizations.of(context);
    final theme = Theme.of(context);
    final status = viewModel.actionStatus;
    final opening = status == UpdateActionStatus.opening;
    final installing = viewModel.installsArtifact;
    final phase = transfer?.phase;
    final paused = transfer?.paused == true;
    final failed = transfer?.failed ?? status == UpdateActionStatus.failed;
    final notes = candidate.manifest.releaseNotesFor(
      strings.locale.toLanguageTag(),
    );
    final progressLabel = phase != null
        ? strings.phase(phase, transfer?.fraction)
        : installing
        ? strings.phase(UpdateTransferPhase.downloading, null)
        : strings.opening;
    final message =
        transfer?.message ??
        switch (status) {
          UpdateActionStatus.idle => null,
          UpdateActionStatus.opening => progressLabel,
          UpdateActionStatus.opened =>
            installing ? strings.installOpened : strings.opened,
          UpdateActionStatus.failed =>
            installing ? strings.installFailed : strings.openFailed,
        };
    final actionLabel = switch ((opening, paused, failed, installing, phase)) {
      (true, _, _, _, _) => progressLabel,
      (_, true, _, _, _) => strings.resume,
      (
        _,
        _,
        true,
        true,
        UpdateTransferPhase.preparing || UpdateTransferPhase.installing,
      ) =>
        strings.retryInstall,
      (_, _, true, _, _) => strings.retry,
      (_, _, _, true, _) => strings.install,
      _ => strings.open,
    };

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          strings.artifactType(candidate.artifact.platform),
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        if (candidate.required) Text(strings.required),
        if (notes.isNotEmpty) ...[
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * .34,
            ),
            child: SingleChildScrollView(
              key: const ValueKey('app-update-release-notes'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final note in notes)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text('· $note'),
                    ),
                ],
              ),
            ),
          ),
        ],
        if ((opening && (installing || phase != null)) ||
            (paused && transfer?.fraction != null)) ...[
          const SizedBox(height: 12),
          LinearProgressIndicator(
            key: const ValueKey('app-update-progress'),
            value: phase == UpdateTransferPhase.downloading || paused
                ? transfer?.fraction
                : null,
          ),
        ],
        if (message != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Semantics(
              liveRegion: true,
              child: Text(
                message,
                style: failed
                    ? TextStyle(color: theme.colorScheme.error)
                    : theme.textTheme.bodySmall,
              ),
            ),
          ),
        if (viewModel.canOpenUpdate) ...[
          const SizedBox(height: 12),
          FilledButton.icon(
            key: const ValueKey('app-update-install'),
            onPressed: viewModel.isBusy || !actionsEnabled
                ? null
                : () async {
                    await viewModel.openUpdate(resume: paused);
                    onActionFinished?.call();
                  },
            icon: opening
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.system_update_alt),
            label: Text(actionLabel),
          ),
        ],
        if (opening &&
            phase == UpdateTransferPhase.downloading &&
            transfer?.onPause != null)
          TextButton(onPressed: transfer!.onPause, child: Text(strings.pause)),
      ],
    );
  }
}
