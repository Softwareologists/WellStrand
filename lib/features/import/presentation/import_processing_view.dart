import 'package:material_ui/material_ui.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/core/widgets/adaptive_layout.dart';
import 'package:phr/features/import/domain/import_review_models.dart';
import 'package:phr/features/parsing/domain/parsed_report_draft.dart';

class ImportProcessingView extends StatelessWidget {
  const ImportProcessingView({
    super.key,
    required this.fileName,
    required this.draft,
    required this.progress,
    required this.onContinueInBackground,
    required this.onSkipAndReview,
  });

  final String? fileName;
  final ParsedReportDraft? draft;
  final ImportProcessingProgress? progress;
  final VoidCallback onContinueInBackground;
  final VoidCallback onSkipAndReview;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final layout = context.layoutTokens;
    final safeInsets = MediaQuery.paddingOf(context);
    final observations =
        draft?.observations ?? const <ExtractedObservationDraft>[];
    final currentProgress = progress;

    final headline = _headline(currentProgress);
    final fraction = currentProgress?.fraction;

    var verifiedCount = 0;
    var refinedCount = 0;
    var addedCount = 0;
    for (final obs in observations) {
      switch (obs.aiRefinementStatus) {
        case AiRefinementStatus.aiVerified:
          verifiedCount++;
        case AiRefinementStatus.aiRefined:
          refinedCount++;
        case AiRefinementStatus.foundByAi:
          addedCount++;
        case AiRefinementStatus.fastPass:
          break;
      }
    }

    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            layout.pageHorizontalPadding + safeInsets.left,
            8,
            layout.pageHorizontalPadding + safeInsets.right,
            8,
          ),
          child: Card(
            child: Padding(
              padding: EdgeInsets.all(layout.cardPadding),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: colors.primary,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          headline,
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                    ],
                  ),
                  if (fileName != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      fileName!,
                      style: theme.textTheme.bodySmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                  const SizedBox(height: 12),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(
                      context.layoutTokens.chipRadius,
                    ),
                    child: LinearProgressIndicator(
                      value: fraction,
                      minHeight: 6,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      _CounterChip(
                        label: '${observations.length} results',
                        color: colors.surfaceContainerHighest,
                        foreground: colors.onSurfaceVariant,
                      ),
                      if (verifiedCount > 0)
                        _CounterChip(
                          label: '$verifiedCount Checked by AI',
                          color: colors.secondaryContainer,
                          foreground: colors.onSecondaryContainer,
                        ),
                      if (refinedCount > 0)
                        _CounterChip(
                          label: '$refinedCount AI refined',
                          color: colors.primaryContainer,
                          foreground: colors.onPrimaryContainer,
                        ),
                      if (addedCount > 0)
                        _CounterChip(
                          label: '$addedCount found by AI',
                          color: colors.tertiaryContainer,
                          foreground: colors.onTertiaryContainer,
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'You can switch apps or lock your screen — processing continues in the background.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.end,
                    children: [
                      TextButton(
                        key: const ValueKey('skip_ai_review_button'),
                        onPressed: onSkipAndReview,
                        child: const Text('Skip AI & review now'),
                      ),
                      OutlinedButton.icon(
                        key: const ValueKey('continue_in_background_button'),
                        onPressed: onContinueInBackground,
                        icon: const Icon(Icons.layers_outlined, size: 18),
                        label: const Text('Continue in background'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(
            layout.pageHorizontalPadding + safeInsets.left + 4,
            8,
            layout.pageHorizontalPadding + safeInsets.right + 4,
            6,
          ),
          child: Row(
            children: [
              Icon(
                Icons.visibility_outlined,
                size: 16,
                color: colors.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Text(
                'Live preview (read-only)',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: observations.isEmpty
              ? SafeArea(
                  top: false,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'Extracted results will appear here as AI reads each page.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                )
              : ListView.separated(
                  key: const ValueKey('processing_preview_list'),
                  padding: safeScrollPadding(
                    context,
                    EdgeInsets.fromLTRB(
                      layout.pageHorizontalPadding,
                      2,
                      layout.pageHorizontalPadding,
                      24,
                    ),
                  ),
                  itemCount: observations.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 6),
                  itemBuilder: (context, index) {
                    final obs = observations[index];
                    return _ReadOnlyPreviewTile(
                      observation: obs,
                      progress: currentProgress,
                    );
                  },
                ),
        ),
      ],
    );
  }

  static String _headline(ImportProcessingProgress? progress) {
    if (progress == null) return 'Refining with on-device AI...';
    switch (progress.phase) {
      case ImportProcessingPhase.readingPdf:
        return 'Reading PDF pages...';
      case ImportProcessingPhase.runningOcr:
        return 'Reading scanned pages...';
      case ImportProcessingPhase.fastPass:
        return 'Scanning lab results...';
      case ImportProcessingPhase.rankingMatches:
        return 'Ranking test name matches...';
      case ImportProcessingPhase.refiningWithAi:
        if (progress.targetCount > 0) {
          return 'Refining with AI · Page ${progress.currentStepNumber} of ${progress.targetCount}';
        }
        return 'Refining with on-device AI...';
    }
  }
}

class _CounterChip extends StatelessWidget {
  const _CounterChip({
    required this.label,
    required this.color,
    required this.foreground,
  });

  final String label;
  final Color color;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(context.layoutTokens.chipRadius),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall
            ?.copyWith(color: foreground, fontWeight: FontWeight.w600),
      ),
    );
  }
}

class _ReadOnlyPreviewTile extends StatelessWidget {
  const _ReadOnlyPreviewTile({
    required this.observation,
    required this.progress,
  });

  final ExtractedObservationDraft observation;
  final ImportProcessingProgress? progress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final layout = context.layoutTokens;

    final p = progress;
    final isCurrentPage =
        p != null &&
        p.phase == ImportProcessingPhase.refiningWithAi &&
        p.currentAiPage == observation.sourcePage;
    final isQueuedForAi =
        p != null &&
        p.aiTargetPages.contains(observation.sourcePage) &&
        !p.aiCompletedPages.contains(observation.sourcePage) &&
        !isCurrentPage;

    final valueText = _formatValue(observation);

    return Card(
      elevation: 0,
      color: colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(layout.cardRadius),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    observation.rawLabel,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '$valueText · Page ${observation.sourcePage}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (isCurrentPage)
              _PreviewStatusBadge(
                label: 'Refining...',
                background: colors.primaryContainer,
                foreground: colors.onPrimaryContainer,
                leading: SizedBox(
                  width: 11,
                  height: 11,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.8,
                    color: colors.onPrimaryContainer,
                  ),
                ),
              )
            else if (isQueuedForAi)
              _PreviewStatusBadge(
                label: 'Queued',
                background: colors.surfaceContainerHighest,
                foreground: colors.onSurfaceVariant,
              )
            else
              _provenanceBadge(context, observation.aiRefinementStatus),
          ],
        ),
      ),
    );
  }

  Widget _provenanceBadge(BuildContext context, AiRefinementStatus status) {
    final colors = Theme.of(context).colorScheme;
    return switch (status) {
      AiRefinementStatus.aiVerified => _PreviewStatusBadge(
        label: 'Checked by AI',
        icon: Icons.verified_outlined,
        background: colors.secondaryContainer,
        foreground: colors.onSecondaryContainer,
      ),
      AiRefinementStatus.aiRefined => _PreviewStatusBadge(
        label: 'AI refined',
        icon: Icons.auto_awesome_outlined,
        background: colors.primaryContainer,
        foreground: colors.onPrimaryContainer,
      ),
      AiRefinementStatus.foundByAi => _PreviewStatusBadge(
        label: 'Found by AI',
        icon: Icons.auto_awesome_rounded,
        background: colors.tertiaryContainer,
        foreground: colors.onTertiaryContainer,
      ),
      AiRefinementStatus.fastPass => _PreviewStatusBadge(
        label: 'Fast pass',
        background: colors.surfaceContainerHighest,
        foreground: colors.onSurfaceVariant,
      ),
    };
  }

  static String _formatValue(ExtractedObservationDraft obs) {
    String numText(double v) =>
        v == v.roundToDouble() ? v.toInt().toString() : v.toString();
    final unit = obs.unit?.trim();
    if (obs.numericValue != null) {
      final n = numText(obs.numericValue!);
      return (unit != null && unit.isNotEmpty) ? '$n $unit' : n;
    }
    if (obs.textValue != null && obs.textValue!.trim().isNotEmpty) {
      final t = obs.textValue!.trim();
      return (unit != null && unit.isNotEmpty) ? '$t $unit' : t;
    }
    return 'Missing value';
  }
}

class _PreviewStatusBadge extends StatelessWidget {
  const _PreviewStatusBadge({
    required this.label,
    required this.background,
    required this.foreground,
    this.icon,
    this.leading,
  });

  final String label;
  final Color background;
  final Color foreground;
  final IconData? icon;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(context.layoutTokens.chipRadius),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (leading != null) ...[
            leading!,
            const SizedBox(width: 5),
          ] else if (icon != null) ...[
            Icon(icon, size: 12, color: foreground),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(color: foreground, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}
