import 'dart:convert';

import 'package:flutter/material.dart';

import '../logic.dart';
import 'update_localizations.dart';
import 'update_release_content.dart';
import 'update_transfer_feedback.dart';
import 'update_view_model.dart';

/// Host storage for the skipped version in each application and channel.
abstract interface class UpdateSkipStore {
  Future<String?> read(String key);
  Future<void> save(String key, String value);
}

String _skipKey(InstalledAppVersion version) =>
    'app_update.skipped.${jsonEncode([version.appId, version.channel, version.platform, version.architecture])}';

String _skipValue(UpdateCandidate candidate) => jsonEncode([
  candidate.manifest.versionName,
  candidate.manifest.buildNumber,
]);

Future<void> showStartupUpdatePrompt({
  required BuildContext context,
  required UpdateViewModel viewModel,
  required UpdateSkipStore skipStore,
  required bool Function() isCurrent,
  Stream<UpdateTransferFeedback?>? transferUpdates,
}) async {
  if (viewModel.isBusy || !viewModel.canCheck) return;
  try {
    await viewModel.check();
    final candidate = viewModel.candidate;
    if (!isCurrent() || candidate == null || !viewModel.canOpenUpdate) return;
    final key = _skipKey(viewModel.installedVersion);
    if (!candidate.required &&
        await skipStore.read(key) == _skipValue(candidate)) {
      return;
    }
    if (!context.mounted ||
        !isCurrent() ||
        !identical(viewModel.candidate, candidate)) {
      return;
    }
    await showDialog<void>(
      context: context,
      barrierDismissible: !candidate.required,
      builder: (context) => _StartupUpdateDialog(
        viewModel: viewModel,
        skip: (candidate) => skipStore.save(key, _skipValue(candidate)),
        transferUpdates: transferUpdates,
      ),
    );
  } catch (_) {
    // An unavailable update service or preference read must not block startup.
  }
}

final class _StartupUpdateDialog extends StatefulWidget {
  const _StartupUpdateDialog({
    required this.viewModel,
    required this.skip,
    this.transferUpdates,
  });

  final UpdateViewModel viewModel;
  final Future<void> Function(UpdateCandidate) skip;
  final Stream<UpdateTransferFeedback?>? transferUpdates;

  @override
  State<_StartupUpdateDialog> createState() => _StartupUpdateDialogState();
}

final class _StartupUpdateDialogState extends State<_StartupUpdateDialog> {
  bool _saving = false;
  bool _saveFailed = false;

  void _close() {
    if (mounted && ModalRoute.of(context)?.isCurrent == true) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _skip(UpdateCandidate candidate) async {
    if (_saving || widget.viewModel.isBusy || candidate.required) return;
    setState(() {
      _saving = true;
      _saveFailed = false;
    });
    try {
      await widget.skip(candidate);
      _close();
    } catch (_) {
      if (mounted) setState(() => _saveFailed = true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final viewModel = widget.viewModel;
    final strings = UpdateLocalizations.of(context);
    return ListenableBuilder(
      listenable: viewModel,
      builder: (context, _) {
        final candidate = viewModel.candidate;
        if (candidate == null) return const SizedBox.shrink();
        final manifest = candidate.manifest;
        final busy = viewModel.isBusy || _saving;
        return PopScope(
          canPop: !candidate.required && !busy,
          child: AlertDialog(
            scrollable: true,
            title: Text(
              strings.available(
                '${manifest.versionName} (${manifest.buildNumber})',
              ),
            ),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: StreamBuilder<UpdateTransferFeedback?>(
                stream: widget.transferUpdates,
                builder: (context, snapshot) => Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    UpdateReleaseContent(
                      candidate: candidate,
                      viewModel: viewModel,
                      transfer: snapshot.data,
                      actionsEnabled: !_saving,
                      onActionFinished: () {
                        if (viewModel.actionStatus ==
                                UpdateActionStatus.opened ||
                            viewModel.candidate == null) {
                          _close();
                        }
                      },
                    ),
                    if (_saveFailed)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          strings.skipSaveFailed,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            actions: [
              if (!candidate.required) ...[
                TextButton(
                  onPressed: busy ? null : _close,
                  child: Text(strings.later),
                ),
                TextButton(
                  onPressed: busy ? null : () => _skip(candidate),
                  child: Text(_saving ? strings.savingSkip : strings.skip),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
