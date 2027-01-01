import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/core/widgets/clinical_status_badge.dart';
import 'package:phr/core/widgets/segmented_list_group.dart';
import 'package:phr/features/explanations/domain/cause_registry.dart';
import 'package:phr/features/explanations/domain/nlg_schema.dart';
import 'package:phr/features/explanations/domain/template_summary.dart';
import 'package:phr/features/explanations/presentation/explanations_controller.dart';
import 'package:phr/features/explanations/presentation/l10n_narrative_strings.dart';

const int _initialHighlightCount = 2;

/// Scannable summary card generated deterministically from the report's
/// structured facts via the 4-stage NLG pipeline.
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
  bool _showAllHighlights = false;

  @override
  void didUpdateWidget(ReportExplanationSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reportId != widget.reportId ||
        oldWidget.profileId != widget.profileId) {
      _showAllHighlights = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final clinical = context.clinicalColors;
    final layout = context.layoutTokens;
    final args = (profileId: widget.profileId, reportId: widget.reportId);

    return Card(
      key: const ValueKey('report_explanation_card'),
      child: Padding(
        padding: EdgeInsets.all(layout.cardPadding),
        child: ref
            .watch(reportFactsProvider(args))
            .when(
              loading: () => const Center(
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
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
                    onPressed: () => ref.invalidate(reportFactsProvider(args)),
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
                final headerStyle = _summaryHeaderStyle(
                  narrative.summaryKind,
                  colors: colors,
                  clinical: clinical,
                  l10n: l10n,
                );
                final displayItems = narrative.highlightItems.isNotEmpty
                    ? narrative.highlightItems
                    : [
                        for (final h in narrative.highlights)
                          ReportHighlight(
                            kind: ReportHighlightKind.note,
                            text: h,
                          ),
                      ];
                final omitRedundantAllClear =
                    displayItems.length == 1 &&
                    displayItems.first.kind == ReportHighlightKind.allClear;
                final visibleItems = omitRedundantAllClear
                    ? const <ReportHighlight>[]
                    : (_showAllHighlights
                          ? displayItems
                          : displayItems.take(_initialHighlightCount).toList());
                final remainingCount =
                    displayItems.length - _initialHighlightCount;

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: headerStyle.backgroundColor,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            headerStyle.icon,
                            size: 18,
                            color: headerStyle.foregroundColor,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            l10n.explanationsReportSummaryTitle,
                            style: theme.textTheme.titleSmall,
                          ),
                        ),
                        const SizedBox(width: 8),
                        ClinicalStatusBadge(
                          label: headerStyle.label,
                          backgroundColor: headerStyle.backgroundColor,
                          foregroundColor: headerStyle.foregroundColor,
                          icon: headerStyle.icon,
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      narrative.summary,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w500,
                        height: 1.35,
                      ),
                    ),
                    if (narrative.notableShiftCount > 0 ||
                        narrative.improvedCount > 0 ||
                        narrative.unknownCount > 0) ...[
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          if (narrative.notableShiftCount > 0)
                            _SummarySignalPill(
                              icon: Icons.show_chart_rounded,
                              label: l10n.explanationsPillNotableShifts(
                                narrative.notableShiftCount,
                              ),
                            ),
                          if (narrative.improvedCount > 0)
                            _SummarySignalPill(
                              icon: Icons.check_circle_outline_rounded,
                              label: l10n.explanationsPillImproved(
                                narrative.improvedCount,
                              ),
                            ),
                          if (narrative.unknownCount > 0)
                            _SummarySignalPill(
                              icon: Icons.help_outline_rounded,
                              label: l10n.explanationsPillMissingRanges(
                                narrative.unknownCount,
                              ),
                            ),
                        ],
                      ),
                    ],
                    if (visibleItems.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      SegmentedListGroup(
                        itemColor: colors.surfaceContainerLowest,
                        children: [
                          for (final item in visibleItems)
                            _HighlightRow(item: item),
                        ],
                      ),
                      if (remainingCount > 0) ...[
                        const SizedBox(height: 4),
                        TextButton.icon(
                          key: const ValueKey(
                            'report_summary_toggle_highlights',
                          ),
                          onPressed: () => setState(
                            () => _showAllHighlights = !_showAllHighlights,
                          ),
                          icon: Icon(
                            _showAllHighlights
                                ? Icons.expand_less_rounded
                                : Icons.expand_more_rounded,
                            size: 18,
                          ),
                          label: Text(
                            _showAllHighlights
                                ? l10n.explanationsShowFewerHighlights
                                : l10n.explanationsShowMoreHighlights(
                                    remainingCount,
                                  ),
                          ),
                        ),
                      ],
                    ],
                    const SizedBox(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 1),
                          child: Icon(
                            Icons.info_outline_rounded,
                            size: 14,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            strings.disclaimer,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
      ),
    );
  }
}

class _SummarySignalPill extends StatelessWidget {
  const _SummarySignalPill({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(context.layoutTokens.chipRadius),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: colors.onSurfaceVariant),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              style: theme.textTheme.labelMedium?.copyWith(
                color: colors.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HighlightRow extends StatelessWidget {
  const _HighlightRow({required this.item});

  final ReportHighlight item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final clinical = context.clinicalColors;
    final (icon, iconColor) = switch (item.kind) {
      ReportHighlightKind.critical => (
        Icons.error_outline_rounded,
        clinical.alertFg,
      ),
      ReportHighlightKind.outside => (
        Icons.priority_high_rounded,
        clinical.reviewFg,
      ),
      ReportHighlightKind.improved => (
        Icons.check_circle_outline_rounded,
        clinical.normalFg,
      ),
      ReportHighlightKind.notableShift => (
        Icons.show_chart_rounded,
        colors.primary,
      ),
      ReportHighlightKind.context => (
        Icons.calendar_today_outlined,
        colors.onSurfaceVariant,
      ),
      ReportHighlightKind.note => (
        Icons.info_outline_rounded,
        colors.onSurfaceVariant,
      ),
      ReportHighlightKind.allClear => (
        Icons.check_circle_outline_rounded,
        clinical.normalFg,
      ),
    };

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(icon, size: 18, color: iconColor),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              item.text,
              style: theme.textTheme.bodyMedium?.copyWith(height: 1.35),
            ),
          ),
        ],
      ),
    );
  }
}

typedef _SummaryHeaderStyle = ({
  Color backgroundColor,
  Color foregroundColor,
  IconData icon,
  String label,
});

_SummaryHeaderStyle _summaryHeaderStyle(
  ReportSummaryKind kind, {
  required ColorScheme colors,
  required AppClinicalColors clinical,
  required AppLocalizations l10n,
}) => switch (kind) {
  ReportSummaryKind.critical => (
    backgroundColor: clinical.alertBg,
    foregroundColor: clinical.alertFg,
    icon: Icons.error_outline_rounded,
    label: l10n.explanationsStatusUrgent,
  ),
  ReportSummaryKind.outside => (
    backgroundColor: clinical.reviewBg,
    foregroundColor: clinical.reviewFg,
    icon: Icons.priority_high_rounded,
    label: l10n.explanationsStatusReview,
  ),
  ReportSummaryKind.allNormal || ReportSummaryKind.improved => (
    backgroundColor: clinical.normalBg,
    foregroundColor: clinical.normalFg,
    icon: Icons.check_circle_outline_rounded,
    label: l10n.explanationsStatusInRange,
  ),
  ReportSummaryKind.empty ||
  ReportSummaryKind.notableShift ||
  ReportSummaryKind.nonActionableWithImproved ||
  ReportSummaryKind.nonActionableOnly ||
  ReportSummaryKind.unknownWithImproved ||
  ReportSummaryKind.unknownOnly ||
  ReportSummaryKind.normalWithUnknown => (
    backgroundColor: colors.primaryContainer,
    foregroundColor: colors.onPrimaryContainer,
    icon: Icons.summarize_outlined,
    label: l10n.explanationsStatusOverview,
  ),
};
