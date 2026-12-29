import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/features/import/presentation/pdf_import_controller.dart';

class PendingImportBanner extends ConsumerWidget {
  const PendingImportBanner({super.key, required this.onTap, this.onDiscard});

  final VoidCallback onTap;
  final VoidCallback? onDiscard;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final state = ref.watch(pdfImportControllerProvider);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final layout = context.layoutTokens;

    final isRunning = state.stage == PdfImportStage.extracting;
    final isReady = state.stage == PdfImportStage.reviewing;
    if (!isRunning && !isReady) return const SizedBox.shrink();

    final fileName = state.fileName ?? l10n.shellResumeImportDefaultReport;
    final count = state.draft?.observations.length ?? 0;

    final String title;
    final String subtitle;
    if (isReady) {
      title = l10n.importReadyToReview;
      subtitle = '$fileName · ${l10n.recordsResultCount(count)}';
    } else {
      title = state.statusMessage ?? l10n.importProcessingDefault;
      subtitle = fileName;
    }

    final fgColor = isReady
        ? colors.onPrimaryContainer
        : colors.onSecondaryContainer;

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
                        : Icons.description_outlined,
                    size: 20,
                    color: fgColor,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: fgColor,
                            fontWeight: FontWeight.w700,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          subtitle,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: fgColor.withValues(alpha: 0.85),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  if (!isReady) ...[
                    const SizedBox(width: 8),
                    Text(
                      l10n.importView,
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: fgColor,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ] else if (onDiscard == null) ...[
                    const SizedBox(width: 8),
                    Text(
                      l10n.commonContinue,
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: fgColor,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ],
              ),
              if (isReady && onDiscard != null) ...[
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      key: const ValueKey('pending_import_discard_button'),
                      style: TextButton.styleFrom(foregroundColor: fgColor),
                      onPressed: onDiscard,
                      child: Text(l10n.commonDiscard),
                    ),
                    const SizedBox(width: 4),
                    TextButton(
                      key: const ValueKey('pending_import_continue_button'),
                      style: TextButton.styleFrom(
                        foregroundColor: fgColor,
                        textStyle: theme.textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      onPressed: onTap,
                      child: Text(l10n.commonContinue),
                    ),
                  ],
                ),
              ],
              if (isRunning) ...[
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(
                    context.layoutTokens.chipRadius,
                  ),
                  child: const LinearProgressIndicator(minHeight: 4),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
