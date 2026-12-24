import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/features/explanations/domain/template_summary.dart';
import 'package:phr/features/explanations/presentation/explanations_controller.dart';

/// The **Explain this report** button and, once tapped, the summary with its
/// disclaimer.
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
            label: const Text('Explain this report'),
          )
        else
          Card(
            key: const ValueKey('report_explanation_card'),
            child: Padding(
              padding: EdgeInsets.all(layout.cardPadding),
              child: ref
                  .watch(reportSummaryProvider(args))
                  .when(
                    loading: () => const Center(
                      child: Padding(
                        padding: EdgeInsets.all(8),
                        child: CircularProgressIndicator(),
                      ),
                    ),
                    error: (_, _) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Unable to explain this report right now.',
                          style: theme.textTheme.bodyMedium,
                        ),
                        const SizedBox(height: 8),
                        FilledButton.tonal(
                          onPressed: () =>
                              ref.invalidate(reportSummaryProvider(args)),
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                    data: (summary) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(summary, style: theme.textTheme.bodyMedium),
                        const SizedBox(height: 12),
                        Text(
                          explanationDisclaimer,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
            ),
          ),
      ],
    );
  }
}
