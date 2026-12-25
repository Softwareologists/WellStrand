import 'package:material_ui/material_ui.dart';
import 'package:phr/features/parsing/domain/local_model_models.dart';

enum ModelDownloadChoice { now, wifi }

/// Asks how to download [spec]. Returns null when the user dismisses the sheet.
Future<ModelDownloadChoice?> showModelDownloadChoiceSheet(
  BuildContext context,
  LocalModelSpec spec,
) {
  return showModalBottomSheet<ModelDownloadChoice>(
    context: context,
    useSafeArea: true,
    showDragHandle: true,
    builder: (context) {
      final theme = Theme.of(context);
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                userFacingModelName(spec),
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 4),
              Text(
                '${formatModelSize(spec.expectedSizeBytes)} download. The model stays on this phone.',
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 16),
              FilledButton(
                key: const ValueKey('model_download_now'),
                onPressed: () =>
                    Navigator.of(context).pop(ModelDownloadChoice.now),
                child: const Text('Download now'),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                key: const ValueKey('model_download_wifi'),
                onPressed: () =>
                    Navigator.of(context).pop(ModelDownloadChoice.wifi),
                child: const Text('Wait for Wi-Fi'),
              ),
            ],
          ),
        ),
      );
    },
  );
}

String formatModelSize(int bytes) =>
    '${(bytes / 1000000000).toStringAsFixed(1)} GB';
