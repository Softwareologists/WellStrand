import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/core/l10n/l10n_narrative_strings.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/features/explanations/domain/cause_registry.dart';
import 'package:phr/features/explanations/domain/template_summary.dart';
import 'package:phr/features/explanations/presentation/explanations_controller.dart';

/// The **Explain this report** button and, once tapped, the summary,
/// highlights, and disclaimer.
class ReportExplanationSection extends ConsumerStatefulWidget {
  const ReportExplanationSection({
    super.key,
    required this.profileId,
    required this.reportId,
  });

  final String profileId;
  final String reportId;

  @override
  ConsumerState<ReportExplanationSection> createState() =>
      _ReportExplanationSectionState();
}

class _ReportExplanationSectionState
    extends ConsumerState<ReportExplanationSection> {
  bool _requested = false;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final layout = context.layoutTokens;
    final args = (profileId: widget.profileId, reportId: widget.reportId);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!_requested)
          FilledButton.tonalIcon(
            key: const ValueKey('explain_report_button'),
            onPressed: () => setState(() => _requested = true),
            icon: const Icon(Icons.auto_awesome_outlined, size: 20),
            label: Text(l10n.explanationsExplainReport),
          )
        else
          Card(
            key: const ValueKey('report_explanation_card'),
            child: Padding(
              padding: EdgeInsets.all(layout.cardPadding),
              child: ref
                  .watch(reportFactsProvider(args))
                  .when(
                    loading: () => const Center(
                      child: Padding(
                        padding: EdgeInsets.all(8),
                        child: LoadingIndicator(),
                      ),
                    ),
                    error: (_, _) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.explanationsUnableToExplain,
                          style: theme.textTheme.bodyMedium,
                        ),
                        const SizedBox(height: 8),
                        FilledButton.tonal(
                          onPressed: () =>
                              ref.invalidate(reportFactsProvider(args)),
                          child: Text(l10n.commonRetry),
                        ),
                      ],
                    ),
                    data: (facts) {
                      final strings = L10nNarrativeStrings(l10n);
                      final mpIndex =
                          ref.watch(medlinePlusIndexProvider).value ??
                          const MedlinePlusIndex.empty();
                      final narrative = generateReportExplanation(
                        facts,
                        mpIndex: mpIndex,
                        strings: strings,
                      );
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            narrative.summary,
                            style: theme.textTheme.bodyMedium,
                          ),
                          if (narrative.highlights.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            for (final highlight in narrative.highlights)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 4),
                                child: Text(
                                  '• $highlight',
                                  style: theme.textTheme.bodyMedium,
                                ),
                              ),
                          ],
                          const SizedBox(height: 12),
                          Text(
                            strings.disclaimer,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
            ),
          ),
      ],
    );
  }
}
