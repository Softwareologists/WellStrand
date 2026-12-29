import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/fhir/fhir_record_repository.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/core/widgets/adaptive_layout.dart';
import 'package:phr/core/widgets/app_shell_scope.dart';
import 'package:phr/core/widgets/brand_graphics.dart';
import 'package:phr/features/profiles/domain/profile_models.dart';
import 'package:phr/features/records/presentation/active_profile_card.dart';
import 'package:phr/features/records/presentation/latest_report_card.dart';
import 'package:phr/features/records/presentation/metrics_to_watch_card.dart';

class OverviewScreen extends StatelessWidget {
  const OverviewScreen({
    super.key,
    required this.activeProfile,
    required this.metricsAsync,
    required this.onSwitchProfile,
    required this.onExport,
    required this.onSeeAllRecords,
    this.onOpenLatestReport,
    required this.onSeeTrends,
    this.onOpenMetric,
    required this.onImportPdf,
    this.visitPrepCard,
    this.pendingImportBanner,
  });

  final ProfileSummary? activeProfile;
  final AsyncValue<List<ProfileMetricOverview>> metricsAsync;
  final VoidCallback onSwitchProfile;
  final VoidCallback onExport;
  final VoidCallback onSeeAllRecords;
  final VoidCallback? onOpenLatestReport;
  final VoidCallback onSeeTrends;
  final ValueChanged<String>? onOpenMetric;
  final VoidCallback onImportPdf;

  /// A card the app layer supplies for the visit preparation, shown after
  /// the metrics to watch.
  final Widget? visitPrepCard;
  final Widget? pendingImportBanner;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    final layout = context.layoutTokens;
    final profile = activeProfile;
    final metrics = metricsAsync.value ?? const <ProfileMetricOverview>[];

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 16,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const PhrMark(size: 22, semanticsLabel: null),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                l10n.shellNavOverview,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        actions: [
          if (profile != null)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: FilledButton.tonalIcon(
                style: FilledButton.styleFrom(
                  backgroundColor: colors.surfaceContainerHigh,
                  foregroundColor: colors.onSurface,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                ),
                onPressed: onExport,
                icon: Icon(
                  defaultTargetPlatform == TargetPlatform.iOS
                      ? Icons.ios_share_rounded
                      : Icons.share_rounded,
                  size: 17,
                ),
                label: Text(l10n.recordsOverviewExport),
              ),
            ),
        ],
      ),
      floatingActionButton: AppShellScope.hasRailFab(context)
          ? null
          : FloatingActionButton.extended(
              heroTag: 'overview_import_pdf_fab',
              onPressed: onImportPdf,
              icon: const Icon(Icons.add_rounded),
              label: Text(l10n.commonImportPdf),
            ),
      body: profile == null
          ? const Center(child: LoadingIndicator())
          : LayoutBuilder(
              builder: (context, constraints) {
                final banner = pendingImportBanner;
                final hinge = verticalDisplayFeatureOf(context);
                final primaryCards = <Widget>[
                  if (banner != null) ...[
                    banner,
                    SizedBox(height: layout.sectionSpacing),
                  ],
                  ActiveProfileCard(profile: profile, onTap: onSwitchProfile),
                  SizedBox(height: layout.sectionSpacing),
                  LatestReportCard(
                    profile: profile,
                    onSeeAll: onSeeAllRecords,
                    onOpenReport: onOpenLatestReport,
                    onImportPdf: onImportPdf,
                  ),
                ];
                final metricsCard = MetricsToWatchCard(
                  metrics: metrics,
                  onSeeTrends: onSeeTrends,
                  onOpenMetric: onOpenMetric,
                );
                final visitPrep = visitPrepCard;

                if (hinge != null) {
                  final safeInsets = MediaQuery.paddingOf(context);
                  return SingleChildScrollView(
                    padding: EdgeInsets.only(
                      top: 8,
                      bottom: 96 + safeInsets.bottom,
                    ),
                    child: DisplayFeatureSplit(
                      feature: hinge,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      minPaneExtent: 160,
                      fallback: (_, _) => Padding(
                        padding: EdgeInsets.fromLTRB(
                          layout.pageHorizontalPadding + safeInsets.left,
                          0,
                          layout.pageHorizontalPadding + safeInsets.right,
                          0,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            ...primaryCards,
                            SizedBox(height: layout.sectionSpacing),
                            metricsCard,
                            if (visitPrep != null) ...[
                              SizedBox(height: layout.sectionSpacing),
                              visitPrep,
                            ],
                          ],
                        ),
                      ),
                      first: Padding(
                        padding: EdgeInsets.fromLTRB(
                          layout.pageHorizontalPadding + safeInsets.left,
                          0,
                          layout.pageHorizontalPadding,
                          0,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            ...primaryCards,
                            if (visitPrep != null) ...[
                              SizedBox(height: layout.sectionSpacing),
                              visitPrep,
                            ],
                          ],
                        ),
                      ),
                      second: Padding(
                        padding: EdgeInsets.fromLTRB(
                          layout.pageHorizontalPadding,
                          0,
                          layout.pageHorizontalPadding + safeInsets.right,
                          0,
                        ),
                        child: metricsCard,
                      ),
                    ),
                  );
                }

                final scrollPadding = safeScrollPadding(
                  context,
                  EdgeInsets.fromLTRB(
                    layout.pageHorizontalPadding,
                    8,
                    layout.pageHorizontalPadding,
                    96,
                  ),
                );

                if (constraints.maxWidth >= 840) {
                  return SingleChildScrollView(
                    padding: scrollPadding,
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1120),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  ...primaryCards,
                                  if (visitPrep != null) ...[
                                    SizedBox(height: layout.sectionSpacing),
                                    visitPrep,
                                  ],
                                ],
                              ),
                            ),
                            SizedBox(width: layout.sectionSpacing),
                            Expanded(child: metricsCard),
                          ],
                        ),
                      ),
                    ),
                  );
                }

                return ListView(
                  padding: scrollPadding,
                  children: [
                    ...primaryCards,
                    SizedBox(height: layout.sectionSpacing),
                    metricsCard,
                    if (visitPrep != null) ...[
                      SizedBox(height: layout.sectionSpacing),
                      visitPrep,
                    ],
                  ],
                );
              },
            ),
    );
  }
}
