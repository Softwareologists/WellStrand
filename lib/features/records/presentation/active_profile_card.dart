import 'package:material_ui/material_ui.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/core/widgets/profile_avatar.dart';
import 'package:phr/core/widgets/strand_motifs.dart';
import 'package:phr/features/profiles/domain/profile_formatters.dart';
import 'package:phr/features/profiles/domain/profile_models.dart';

class ActiveProfileCard extends StatelessWidget {
  const ActiveProfileCard({
    super.key,
    required this.profile,
    required this.onTap,
  });

  final ProfileSummary profile;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final clinical = context.clinicalColors;
    final layout = context.layoutTokens;
    final isDark = theme.brightness == Brightness.dark;
    final statBg = isDark
        ? colors.surface.withValues(alpha: 0.48)
        : colors.surfaceContainerLowest.withValues(alpha: 0.78);

    return Material(
      color: colors.primaryContainer,
      borderRadius: BorderRadius.circular(26),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Stack(
          children: [
            const Positioned(right: -4, top: -2, child: StrandWatermark()),
            Padding(
              padding: EdgeInsets.all(layout.cardPadding),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      ProfileAvatar(
                        initials: profile.initials,
                        backgroundColor: clinical.primaryActionBg,
                        foregroundColor: clinical.primaryActionFg,
                        borderRadius: 16,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              profile.displayName,
                              style: theme.textTheme.titleMedium?.copyWith(
                                color: colors.onPrimaryContainer,
                                fontSize: 16.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              formatProfileMetaLine(profile),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colors.onPrimaryContainer.withValues(
                                  alpha: 0.78,
                                ),
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: colors.surfaceContainerLow,
                          borderRadius: BorderRadius.circular(
                            layout.chipRadius,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              l10n.commonSwitch,
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: colors.onSurface,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(width: 2),
                            Icon(
                              Icons.keyboard_arrow_down_rounded,
                              size: 16,
                              color: colors.onSurface,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: _StatTile(
                          value: '${profile.reportCount}',
                          label: l10n.recordsOverviewLabReportsLabel,
                          backgroundColor: statBg,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _StatTile(
                          value: '${profile.observationCount}',
                          label: l10n.recordsOverviewHealthMetricsLabel,
                          backgroundColor: statBg,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.value,
    required this.label,
    required this.backgroundColor,
  });

  final String value;
  final String label;
  final Color backgroundColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: theme.textTheme.headlineMedium?.copyWith(
              color: colors.onSurface,
              height: 1.05,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 3),
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
