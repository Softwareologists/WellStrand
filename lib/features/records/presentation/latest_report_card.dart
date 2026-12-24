import 'package:material_ui/material_ui.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/core/utils/date_formatters.dart';
import 'package:phr/core/widgets/clinical_status_badge.dart';
import 'package:phr/core/widgets/strand_motifs.dart';
import 'package:phr/features/profiles/domain/profile_models.dart';

class LatestReportCard extends StatelessWidget {
  const LatestReportCard({
    super.key,
    required this.profile,
    required this.onSeeAll,
    this.onOpenReport,
  });

  final ProfileSummary profile;
  final VoidCallback onSeeAll;
  final VoidCallback? onOpenReport;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final clinical = context.clinicalColors;
    final layout = context.layoutTokens;

    final hasReport = profile.latestReportTitle != null;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: const ValueKey('latest_report_card_tap'),
        onTap: hasReport ? onOpenReport : null,
        child: Padding(
          padding: EdgeInsets.all(layout.cardPadding),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      'Latest Report',
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  if (hasReport)
                    FilledButton.tonal(
                      style: FilledButton.styleFrom(
                        backgroundColor: colors.surfaceContainer,
                        foregroundColor: colors.primary,
                        shape: const StadiumBorder(),
                        minimumSize: const Size(0, 34),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 4,
                        ),
                        textStyle: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      onPressed: onSeeAll,
                      child: const Text('See all ›'),
                    )
                  else
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: colors.tertiary,
                        shape: BoxShape.circle,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              if (!hasReport) ...[
                const StrandEmptyGraphic(),
                const SizedBox(height: 10),
                Text(
                  'Start your health strand',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Import a lab report PDF for ${profile.displayName} to track blood tests, prescriptions, and trends over time.',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: colors.tertiaryContainer,
                    borderRadius: BorderRadius.circular(layout.chipRadius),
                  ),
                  child: Text(
                    'On-device · Private',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: colors.onTertiaryContainer,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ] else ...[
                Text(
                  profile.latestReportTitle!,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    if (profile.latestReportSource != null)
                      profile.latestReportSource!,
                    if (profile.latestReportDate != null)
                      formatShortDate(profile.latestReportDate!),
                  ].join(' · '),
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                if (profile.latestNormalCount > 0 ||
                    profile.latestAbnormalCount > 0) ...[
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (profile.latestNormalCount > 0)
                        ClinicalStatusBadge.normal(
                          colors: clinical,
                          label: '${profile.latestNormalCount} Normal',
                        ),
                      if (profile.latestAbnormalCount > 0)
                        ClinicalStatusBadge.alert(
                          colors: clinical,
                          label: '${profile.latestAbnormalCount} Out of Range',
                        ),
                    ],
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}
