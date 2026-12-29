import 'package:material_ui/material_ui.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/core/utils/date_formatters.dart';
import 'package:phr/core/widgets/clinical_status_badge.dart';
import 'package:phr/core/widgets/segmented_list_group.dart';
import 'package:phr/features/profiles/domain/profile_models.dart';

class LatestReportCard extends StatelessWidget {
  const LatestReportCard({
    super.key,
    required this.profile,
    required this.onSeeAll,
    this.onOpenReport,
    this.onImportPdf,
  });

  final ProfileSummary profile;
  final VoidCallback onSeeAll;
  final VoidCallback? onOpenReport;
  final VoidCallback? onImportPdf;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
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
                      l10n.recordsLatestReportTitle,
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  if (hasReport)
                    FilledButton.tonal(
                      style: FilledButton.styleFrom(
                        backgroundColor: colors.surfaceContainer,
                        foregroundColor: colors.primary,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        textStyle: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      onPressed: onSeeAll,
                      child: Text(l10n.recordsSeeAllChevron),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              if (!hasReport) ...[
                Text(
                  l10n.recordsLatestReportEmpty(profile.displayName),
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                SegmentedListGroup(
                  itemColor: colors.surfaceContainer,
                  outerRadius: 16,
                  innerRadius: 6,
                  gap: 4,
                  children: [
                    _EmptyStepRow(
                      icon: Icons.upload_file_outlined,
                      title: l10n.recordsEmptyStepImportTitle,
                      subtitle: l10n.recordsEmptyStepImportSubtitle,
                      onTap: onImportPdf,
                    ),
                    _EmptyStepRow(
                      icon: Icons.fact_check_outlined,
                      title: l10n.recordsEmptyStepReviewTitle,
                      subtitle: l10n.recordsEmptyStepReviewSubtitle,
                    ),
                    _EmptyStepRow(
                      icon: Icons.show_chart_rounded,
                      title: l10n.recordsEmptyStepTrackTitle,
                      subtitle: l10n.recordsEmptyStepTrackSubtitle,
                    ),
                  ],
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
                      formatShortDate(
                        profile.latestReportDate!,
                        locale: l10n.localeName,
                      ),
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
                          label: l10n.recordsNormalCount(
                            profile.latestNormalCount,
                          ),
                        ),
                      if (profile.latestAbnormalCount > 0)
                        ClinicalStatusBadge.alert(
                          colors: clinical,
                          label: l10n.recordsOutOfRangeCount(
                            profile.latestAbnormalCount,
                          ),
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

class _EmptyStepRow extends StatelessWidget {
  const _EmptyStepRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: colors.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 18, color: colors.primary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 1),
                Text(subtitle, style: theme.textTheme.bodySmall),
              ],
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: 8),
            Icon(
              Icons.chevron_right_rounded,
              size: 20,
              color: colors.onSurfaceVariant,
            ),
          ],
        ],
      ),
    );

    if (onTap == null) return content;
    return InkWell(onTap: onTap, child: content);
  }
}
