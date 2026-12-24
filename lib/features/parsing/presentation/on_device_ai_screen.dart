import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/core/widgets/segmented_list_group.dart';
import 'package:phr/features/parsing/domain/local_model_models.dart';
import 'package:phr/features/parsing/domain/model_compatibility_evaluator.dart';
import 'package:phr/features/parsing/domain/model_download.dart';
import 'package:phr/features/parsing/presentation/model_download_choice_sheet.dart';
import 'package:phr/features/parsing/presentation/on_device_ai_controller.dart';
import 'package:phr/core/widgets/adaptive_layout.dart';

class OnDeviceAiScreen extends ConsumerWidget {
  const OnDeviceAiScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(onDeviceAiControllerProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('On-device AI')),
      body: ReadableWidthContainer(
        child: async.when(
          loading: () => const Center(child: LoadingIndicator()),
          error: (error, _) => Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    error is AppFailure
                        ? error.message
                        : 'Could not read this phone: $error',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: () =>
                        ref.invalidate(onDeviceAiControllerProvider),
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),
          ),
          data: (state) => ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              16,
              16,
              16 + MediaQuery.paddingOf(context).bottom,
            ),
            children: [
              Text(
                state.recommended == null || !state.supported
                    ? 'This phone cannot run an on-device model.'
                    : 'Recommended for this phone: ${userFacingModelName(state.recommended!)}',
                key: const ValueKey('on_device_ai_recommendation'),
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 6),
              Text(
                'Models are downloaded once from Hugging Face and used only to '
                'help extract lab report text — not for medical advice or '
                'diagnosis. No report text leaves this device.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              SegmentedListGroup(
                children: [
                  for (final assessment in state.assessments)
                    _ModelRow(assessment: assessment, state: state),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ModelRow extends ConsumerWidget {
  const _ModelRow({required this.assessment, required this.state});

  final ModelCompatibilityAssessment assessment;
  final OnDeviceAiState state;

  LocalModelSpec get spec => assessment.spec;

  void _showFailure(ScaffoldMessengerState messenger, Result<void> result) {
    if (result is Failure<void>) {
      messenger.showSnackBar(SnackBar(content: Text(result.error.message)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(onDeviceAiControllerProvider.notifier);
    final messenger = ScaffoldMessenger.of(context);
    final installed = state.installedIds.contains(spec.id);
    final active = state.activeId == spec.id;
    final status = state.statuses[spec.id];
    final inFlight =
        status != null &&
        (status.state == ModelDownloadState.queued ||
            status.state == ModelDownloadState.running);
    final size = formatModelSize(spec.expectedSizeBytes);

    final Widget leading;
    final String subtitle;
    Widget? trailing;
    VoidCallback? onTap;

    if (installed) {
      leading = Icon(
        active ? Icons.radio_button_checked : Icons.radio_button_off,
      );
      subtitle = active ? '$size  Active' : '$size  Installed. Tap to use.';
      onTap = active
          ? null
          : () async =>
                _showFailure(messenger, await controller.activate(spec));
      trailing = TextButton(
        key: ValueKey('model_delete_${spec.id}'),
        onPressed: () async {
          final confirmed = await showDialog<bool>(
            context: context,
            builder: (dialogContext) => AlertDialog(
              title: Text('Delete ${userFacingModelName(spec)}?'),
              content: const Text(
                'You can download this model again later. Saved lab reports are not affected.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: Theme.of(dialogContext).colorScheme.error,
                    foregroundColor: Theme.of(dialogContext)
                        .colorScheme
                        .onError,
                  ),
                  onPressed: () => Navigator.of(dialogContext).pop(true),
                  child: const Text('Delete'),
                ),
              ],
            ),
          );
          if (confirmed != true) return;
          _showFailure(messenger, await controller.delete(spec));
        },
        child: const Text('Delete'),
      );
    } else if (inFlight) {
      leading = const Icon(Icons.downloading);
      subtitle = size;
      trailing = TextButton(
        key: ValueKey('model_cancel_${spec.id}'),
        onPressed: () async =>
            _showFailure(messenger, await controller.cancel(spec)),
        child: const Text('Cancel'),
      );
    } else if (assessment.isUnsupported || !state.supported) {
      leading = const Icon(Icons.close);
      subtitle =
          '$size  ${assessment.reasonMessage ?? 'Not supported on this phone'}';
    } else {
      leading = const Icon(Icons.radio_button_off);
      subtitle = status?.state == ModelDownloadState.failed
          ? '$size  Download failed. ${status?.error ?? ''}'.trim()
          : size;
      trailing = TextButton(
        key: ValueKey('model_download_${spec.id}'),
        onPressed: () async {
          final choice = await showModelDownloadChoiceSheet(context, spec);
          if (choice == null || !context.mounted) return;
          _showFailure(messenger, await controller.download(spec, choice));
        },
        child: const Text('Download'),
      );
    }

    return Column(
      children: [
        ListTile(
          key: ValueKey('model_row_${spec.id}'),
          leading: leading,
          title: Text(userFacingModelName(spec)),
          subtitle: Text(subtitle),
          trailing: trailing,
          onTap: onTap,
        ),
        if (inFlight)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (status.state == ModelDownloadState.queued)
                  const Text('Waiting for Wi-Fi')
                else
                  LinearProgressIndicator(
                    value: status.totalBytes > 0
                        ? status.receivedBytes / status.totalBytes
                        : null,
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
