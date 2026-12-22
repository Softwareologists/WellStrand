import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/features/import/domain/import_review_models.dart';
import 'package:phr/features/import/presentation/pdf_import_controller.dart';

class PendingImportBanner extends ConsumerWidget {
  const PendingImportBanner({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(pdfImportControllerProvider);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final layout = context.layoutTokens;

    final isRunning =
        state.stage == PdfImportStage.extracting ||
        state.stage == PdfImportStage.processingAi;
    final isReady = state.stage == PdfImportStage.reviewing;
    if (!isRunning && !isReady) return const SizedBox.shrink();

    final progress = state.processingProgress;
    final fileName = state.fileName ?? 'Lab report';
    final count = state.draft?.observations.length ?? 0;

    final String title;
    final String subtitle;
    if (isReady) {
      title = 'Lab report ready to review';
      subtitle = '$fileName · $count results';
    } else if (progress != null &&
        progress.phase == ImportProcessingPhase.rankingMatches) {
      title = 'Ranking test name matches';
      subtitle = fileName;
    } else if (progress != null && progress.targetCount > 0) {
      final page =
          progress.currentAiPage ??
          (progress.doneCount + 1).clamp(1, progress.targetCount);
      title = 'Processing lab report · Page $page of ${progress.targetCount}';
      subtitle = fileName;
    } else {
      title = state.statusMessage ?? 'Processing lab report';
      subtitle = fileName;
    }

    return Card(
      key: const ValueKey('pending_import_banner'),
      color: isReady ? colors.primaryContainer : colors.secondaryContainer,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(layout.cardRadius),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(layout.cardRadius),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    isReady
                        ? Icons.fact_check_outlined
                        : Icons.auto_awesome_outlined,
                    size: 20,
                    color: isReady
                        ? colors.onPrimaryContainer
                        : colors.onSecondaryContainer,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: isReady
                                ? colors.onPrimaryContainer
                                : colors.onSecondaryContainer,
                            fontWeight: FontWeight.w700,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          subtitle,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color:
                                (isReady
                                        ? colors.onPrimaryContainer
                                        : colors.onSecondaryContainer)
                                    .withValues(alpha: 0.85),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    isReady ? 'Review' : 'View',
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: isReady
                          ? colors.onPrimaryContainer
                          : colors.onSecondaryContainer,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              if (isRunning) ...[
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: progress?.fraction,
                    minHeight: 4,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
