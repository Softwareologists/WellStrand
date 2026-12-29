import 'dart:async';

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/app/app_version.dart';
import 'package:phr/app/insight_slots.dart';
import 'package:phr/core/brand.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/core/licenses/third_party_licenses.dart';
import 'package:phr/core/normalization/loinc_providers.dart';
import 'package:phr/core/normalization/unit_preferences_providers.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/core/widgets/adaptive_layout.dart';
import 'package:phr/core/widgets/brand_graphics.dart';
import 'package:phr/features/backup/data/backup_providers.dart';
import 'package:phr/features/backup/domain/auto_backup_prompt_store.dart';
import 'package:phr/features/backup/presentation/auto_backup_controller.dart';
import 'package:phr/features/backup/presentation/backup_controller.dart';
import 'package:phr/features/backup/presentation/backup_restore_screen.dart';
import 'package:phr/features/backup/presentation/cloud_backup_screen.dart';
import 'package:phr/features/backup/presentation/restore_backup_screen.dart';
import 'package:phr/features/health_sync/presentation/health_sync_screen.dart';
import 'package:phr/features/import/domain/import_review_models.dart';
import 'package:phr/features/import/presentation/pdf_import_controller.dart';
import 'package:phr/features/import/presentation/pending_import_banner.dart';
import 'package:phr/features/import/presentation/pdf_import_review_screen.dart';
import 'package:phr/features/parsing/data/ocr_engine_factory.dart';
import 'package:phr/features/parsing/presentation/learned_templates_controller.dart';
import 'package:phr/features/pdf_report/domain/pdf_report_models.dart';
import 'package:phr/features/pdf_report/presentation/pdf_report_screen.dart';
import 'package:phr/features/profiles/domain/profile_models.dart';
import 'package:phr/features/profiles/presentation/export_share_sheet.dart';
import 'package:phr/features/explanations/presentation/result_explanation_sheet.dart';
import 'package:phr/features/insights/presentation/insights_controller.dart';
import 'package:phr/features/visit_prep/presentation/visit_prep_card.dart';
import 'package:phr/features/visit_prep/presentation/visit_prep_screen.dart';
import 'package:phr/features/profiles/presentation/profile_switcher_sheet.dart';
import 'package:phr/features/profiles/presentation/profiles_controller.dart';
import 'package:phr/features/qr_transfer/presentation/qr_receive_screen.dart';
import 'package:phr/features/qr_transfer/presentation/qr_send_screen.dart';
import 'package:phr/features/records/domain/records_models.dart';
import 'package:phr/features/records/presentation/overview_screen.dart';
import 'package:phr/features/records/presentation/records_controller.dart';
import 'package:phr/features/records/presentation/records_screen.dart';
import 'package:phr/features/records/presentation/report_detail_screen.dart';
import 'package:phr/features/security/presentation/app_lock_controller.dart';
import 'package:phr/features/settings/presentation/settings_screen.dart';
import 'package:phr/features/trends/domain/trend_models.dart';
import 'package:phr/features/trends/presentation/metric_trend_detail_screen.dart';
import 'package:phr/features/trends/presentation/trends_controller.dart';
import 'package:phr/features/trends/presentation/trends_screen.dart';

Future<void> refreshAfterHealthDataImport(WidgetRef ref) async {
  await ref.read(profilesControllerProvider.notifier).refresh();
  ref.invalidate(activeProfileReportsProvider);
  ref.invalidate(recordsTimelineEntriesProvider);
  ref.invalidate(reportDetailProvider);
  ref.invalidate(activeProfileMetricOverviewsProvider);
  ref.invalidate(trendsOverviewProvider);
  ref.invalidate(metricTrendDetailProvider);
  ref.invalidate(aroundThisTestProvider);
  ref.invalidate(reportHba1cComparisonProvider);
  ref.invalidate(latestHba1cComparisonProvider);
  ref.invalidate(labChangeContextProvider);
  ref.invalidate(overlayMetricIdsProvider);
  ref.invalidate(overlaySeriesProvider);
  ref.invalidate(learnedTemplatesControllerProvider);
}

void openExportShareSheetForProfile(
  BuildContext context,
  WidgetRef ref,
  ProfileSummary activeProfile,
) {
  showExportShareSheet(
    context,
    profile: activeProfile,
    filePort: ref.read(backupFilePortProvider),
    onExportScopedBundle: (scope) async {
      return ref
          .read(fhirBundleServicePortProvider)
          .exportProfileBundle(profileId: activeProfile.id, scope: scope);
    },
    onShareViaDynamicQr: (scope) => context.push(
      '/qr/send',
      extra: QrSendRouteArgs(profile: activeProfile, scope: scope),
    ),
    onOpenPdfReport: (scope) => context.push(
      '/export/pdf',
      extra: PdfReportRouteArgs(profile: activeProfile, scope: scope),
    ),
    onScanQrToReceive: () => context.push('/qr/receive'),
    onOpenLocalBackup: () => context.push('/settings/backup'),
  );
}

Future<void> launchPdfImport(BuildContext context, WidgetRef ref) async {
  final importState = ref.read(pdfImportControllerProvider);
  final notifier = ref.read(pdfImportControllerProvider.notifier);
  notifier.markResumePromptHandled();

  ProfileSummary? activeProfile;
  if (importState.stage != PdfImportStage.idle) {
    activeProfile = importState.targetProfile;
    if (activeProfile == null && importState.targetProfileId != null) {
      final profiles = ref.read(profilesControllerProvider).value?.profiles;
      if (profiles != null) {
        activeProfile = profiles
            .where((p) => p.id == importState.targetProfileId)
            .firstOrNull;
        if (activeProfile == null) {
          notifier.discard();
          return;
        }
      }
    }
    activeProfile ??= ref.read(activeProfileProvider);
    if (activeProfile == null) return;
    if (importState.targetProfile == null) {
      notifier.attachTargetProfile(activeProfile);
    }
  } else {
    activeProfile = ref.read(activeProfileProvider);
    if (activeProfile == null) return;
  }

  final committed = await context.push<CommittedReportImport?>(
    '/import',
    extra: activeProfile,
  );
  if (!context.mounted || committed == null) return;

  await refreshAfterHealthDataImport(ref);

  if (!context.mounted) return;
  final l10n = context.l10n;
  final message = committed.templateLearned
      ? l10n.importSavedTemplateLearned(committed.report.title)
      : l10n.importSavedWithCount(
          committed.report.title,
          committed.observationCount,
        );
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));

  await _maybePromptForBackup(context, ref);
}

Future<void> confirmDiscardPendingImport(
  BuildContext context,
  WidgetRef ref,
) async {
  final hasSavedMatches =
      ref.read(pdfImportControllerProvider).savedMatchCount > 0;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) {
      final l10n = dialogContext.l10n;
      return AlertDialog(
        title: Text(l10n.importDiscardTitle),
        content: Text(
          hasSavedMatches
              ? l10n.importDiscardBodySavedMatches
              : l10n.importDiscardBodyNothingSaved,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.importKeepEditing),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.commonDiscard),
          ),
        ],
      );
    },
  );
  if (confirmed == true) {
    ref.read(pdfImportControllerProvider.notifier).discard();
  }
}

/// Asks once whether to set up backup, after the first committed import. It
/// stays silent when the backup service is absent, a passphrase is already
/// set, or the prompt was shown before.
Future<void> _maybePromptForBackup(BuildContext context, WidgetRef ref) async {
  late final AutoBackupPromptStore store;
  try {
    final status = await ref.read(autoBackupControllerProvider.future);
    if (!context.mounted || status == null || status.passphraseSet) return;
    store = ref.read(autoBackupPromptStoreProvider);
    if (await store.wasShown()) return;
  } catch (_) {
    return;
  }
  if (!context.mounted) return;

  final setUp = await showDialog<bool>(
    context: context,
    builder: (dialogContext) {
      final l10n = dialogContext.l10n;
      final target = defaultTargetPlatform == TargetPlatform.iOS
          ? l10n.cloudBackupTargetIcloud
          : l10n.cloudBackupTargetGoogle;
      return AlertDialog(
        title: Text(l10n.cloudBackupPromptTitle(target)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.commonNotNow),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.cloudBackupSetPassphrase),
          ),
        ],
      );
    },
  );
  try {
    await store.markShown();
  } catch (_) {}
  if (setUp == true && context.mounted) {
    await context.push('/settings/cloud-backup');
  }
}

void _showFailureSnackBar(
  BuildContext context,
  ScaffoldMessengerState messenger,
  Result<void> result,
) {
  if (result is Failure<void>) {
    messenger.showSnackBar(
      SnackBar(content: Text(result.error.localizedMessage(context.l10n))),
    );
  }
}

class _MissingProfileScaffold extends StatelessWidget {
  const _MissingProfileScaffold({required this.title, required this.message});

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(message, textAlign: TextAlign.center),
        ),
      ),
    );
  }
}

class ImportPdfRoute extends ConsumerStatefulWidget {
  const ImportPdfRoute({super.key, this.initialProfile});

  final ProfileSummary? initialProfile;

  @override
  ConsumerState<ImportPdfRoute> createState() => _ImportPdfRouteState();
}

class _ImportPdfRouteState extends ConsumerState<ImportPdfRoute> {
  ProfileSummary? _latchedProfile;

  @override
  Widget build(BuildContext context) {
    _latchedProfile ??=
        widget.initialProfile ?? ref.read(activeProfileProvider);
    final target = _latchedProfile;
    if (target == null) {
      final l10n = context.l10n;
      return _MissingProfileScaffold(
        title: l10n.commonImportPdf,
        message: l10n.routeSelectProfileImport,
      );
    }
    return PdfImportReviewScreen(
      targetProfile: target,
      onClose: (result) => context.pop(result),
    );
  }
}

class OverviewTab extends ConsumerWidget {
  const OverviewTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profilesAsync = ref.watch(profilesControllerProvider);
    if (profilesAsync.hasError) {
      final l10n = context.l10n;
      return Scaffold(
        appBar: AppBar(title: Text(l10n.shellNavOverview)),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  l10n.routeLoadProfilesError('${profilesAsync.error}'),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () =>
                      ref.read(profilesControllerProvider.notifier).refresh(),
                  child: Text(l10n.commonRetry),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final activeProfile = ref.watch(activeProfileProvider);
    final metricsAsync = ref.watch(activeProfileMetricOverviewsProvider);

    return OverviewScreen(
      activeProfile: activeProfile,
      metricsAsync: metricsAsync,
      onSwitchProfile: () {
        showProfileSwitcherSheet(
          context,
          onManageAllProfiles: () => context.push('/profiles'),
        );
      },
      onExport: () {
        if (activeProfile == null) return;
        openExportShareSheetForProfile(context, ref, activeProfile);
      },
      onSeeAllRecords: () => context.go('/records'),
      onOpenLatestReport: activeProfile?.latestReportId != null
          ? () => context.push('/records/${activeProfile!.latestReportId}')
          : null,
      onSeeTrends: () => context.go('/trends'),
      onOpenMetric: (code) =>
          context.push('/trends/metric/${Uri.encodeComponent(code)}'),
      onImportPdf: () => unawaited(launchPdfImport(context, ref)),
      visitPrepCard: VisitPrepCard(onTap: () => context.push('/visit')),
      pendingImportBanner: PendingImportBanner(
        onTap: () => unawaited(launchPdfImport(context, ref)),
        onDiscard: () => unawaited(confirmDiscardPendingImport(context, ref)),
      ),
    );
  }
}

class RecordsTab extends ConsumerStatefulWidget {
  const RecordsTab({super.key});

  @override
  ConsumerState<RecordsTab> createState() => _RecordsTabState();
}

class _RecordsTabState extends ConsumerState<RecordsTab> {
  final _listKey = GlobalKey();
  String? _selectedReportId;
  String? _lastProfileId;

  @override
  Widget build(BuildContext context) {
    final activeProfile = ref.watch(activeProfileProvider);
    if (activeProfile == null) {
      return RecordsScreen(
        activeProfile: null,
        allEntriesAsync: const AsyncValue.data(<RecordTimelineEntry>[]),
        filteredGroupsAsync: const AsyncValue.data(<RecordMonthGroup>[]),
        filter: const RecordsSearchFilter(),
        onQueryChanged: (_) {},
        onToggleFlaggedOnly: () {},
        onSourceTypeChanged: (_) {},
        onDateRangeChanged: (_) {},
        onCustomDateRangeChanged: (_, _) {},
        onClearFilters: () {},
        onOpenReport: (_) {},
        onImportPdf: () => unawaited(launchPdfImport(context, ref)),
        onRefresh: () {},
      );
    }

    final profileId = activeProfile.id;
    if (_lastProfileId != profileId) {
      _lastProfileId = profileId;
      _selectedReportId = null;
    }

    final allEntriesAsync = ref.watch(
      recordsTimelineEntriesProvider(profileId),
    );
    final filteredGroupsAsync = ref.watch(
      filteredRecordGroupsProvider(profileId),
    );
    final filter = ref.watch(recordsFilterProvider(profileId));
    final filterNotifier = ref.read(recordsFilterProvider(profileId).notifier);

    return LayoutBuilder(
      builder: (context, constraints) {
        final useTwoPane = ListDetailPane.isTwoPane(context, constraints);

        final listPane = RecordsScreen(
          key: _listKey,
          activeProfile: activeProfile,
          allEntriesAsync: allEntriesAsync,
          filteredGroupsAsync: filteredGroupsAsync,
          filter: filter,
          onQueryChanged: filterNotifier.setQuery,
          onToggleFlaggedOnly: filterNotifier.toggleFlaggedOnly,
          onSourceTypeChanged: filterNotifier.setSourceType,
          onDateRangeChanged: filterNotifier.setDateRange,
          onCustomDateRangeChanged: filterNotifier.setCustomDateRange,
          onClearFilters: filterNotifier.clearAll,
          onOpenReport: (reportId) {
            if (useTwoPane) {
              setState(() => _selectedReportId = reportId);
            } else {
              context.push('/records/$reportId');
            }
          },
          onImportPdf: () => unawaited(launchPdfImport(context, ref)),
          onRefresh: () =>
              ref.invalidate(recordsTimelineEntriesProvider(profileId)),
          pendingImportBanner: PendingImportBanner(
            onTap: () => unawaited(launchPdfImport(context, ref)),
            onDiscard: () =>
                unawaited(confirmDiscardPendingImport(context, ref)),
          ),
        );

        if (!useTwoPane) {
          return listPane;
        }

        final detailPane = _selectedReportId == null
            ? _EmptyDetailPlaceholder(
                icon: Icons.description_outlined,
                message: context.l10n.routeSelectReportPlaceholder,
              )
            : ReportDetailRoute(
                key: ValueKey('pane_report_$_selectedReportId'),
                reportId: _selectedReportId!,
                onClose: () {
                  if (mounted) setState(() => _selectedReportId = null);
                },
              );

        return ListDetailPane(listPane: listPane, detailPane: detailPane);
      },
    );
  }
}

class ReportDetailRoute extends ConsumerWidget {
  const ReportDetailRoute({super.key, required this.reportId, this.onClose});

  final String reportId;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeProfile = ref.watch(activeProfileProvider);
    if (activeProfile == null) {
      final l10n = context.l10n;
      return _MissingProfileScaffold(
        title: l10n.routeReportDetailTitle,
        message: l10n.routeSelectProfileReportDetail,
      );
    }
    return ReportDetailScreen(
      profileId: activeProfile.id,
      reportId: reportId,
      profileDisplayName: activeProfile.displayName,
      explanationSection: buildReportExplanationSection(
        activeProfile.id,
        reportId,
      ),
      contextCards: (detail) =>
          buildReportContextCards(activeProfile.id, detail),
      onOpenResult: (context, item) =>
          showResultExplanationSheet(context, item),
      onReportDeleted: () => refreshAfterHealthDataImport(ref),
      onReportUpdated: () => refreshAfterHealthDataImport(ref),
      onClose: onClose,
    );
  }
}

class VisitPrepRoute extends ConsumerWidget {
  const VisitPrepRoute({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeProfile = ref.watch(activeProfileProvider);
    if (activeProfile == null) {
      final l10n = context.l10n;
      return _MissingProfileScaffold(
        title: l10n.routeVisitPrepTitle,
        message: l10n.routeSelectProfileVisitPrep,
      );
    }
    return VisitPrepScreen(
      profileId: activeProfile.id,
      profileName: activeProfile.displayName,
    );
  }
}

class TrendsTab extends ConsumerStatefulWidget {
  const TrendsTab({super.key});

  @override
  ConsumerState<TrendsTab> createState() => _TrendsTabState();
}

class _TrendsTabState extends ConsumerState<TrendsTab> {
  final _listKey = GlobalKey();
  String? _selectedCode;
  String? _lastProfileId;

  @override
  Widget build(BuildContext context) {
    final activeProfile = ref.watch(activeProfileProvider);
    if (activeProfile == null) {
      return TrendsScreen(
        activeProfile: null,
        overviewAsync: const AsyncValue.data(
          TrendsOverviewData(
            panels: [],
            totalMetricCount: 0,
            flaggedMetricCount: 0,
          ),
        ),
        filter: TrendFilterMode.all,
        onFilterChanged: (_) {},
        onOpenMetric: (_) {},
        onRefresh: () {},
      );
    }

    final profileId = activeProfile.id;
    if (_lastProfileId != profileId) {
      _lastProfileId = profileId;
      _selectedCode = null;
    }

    final overviewAsync = ref.watch(trendsOverviewProvider(profileId));
    final filter = ref.watch(trendsFilterProvider(profileId));

    return LayoutBuilder(
      builder: (context, constraints) {
        final useTwoPane = ListDetailPane.isTwoPane(context, constraints);

        final listPane = TrendsScreen(
          key: _listKey,
          activeProfile: activeProfile,
          overviewAsync: overviewAsync,
          filter: filter,
          onFilterChanged: (mode) => ref
              .read(trendsFilterProvider(profileId).notifier)
              .setFilter(mode),
          onOpenMetric: (code) {
            if (useTwoPane) {
              setState(() => _selectedCode = code);
            } else {
              context.push('/trends/metric/${Uri.encodeComponent(code)}');
            }
          },
          onRefresh: () => ref.invalidate(trendsOverviewProvider(profileId)),
        );

        if (!useTwoPane) {
          return listPane;
        }

        final detailPane = _selectedCode == null
            ? _EmptyDetailPlaceholder(
                icon: Icons.show_chart_rounded,
                message: context.l10n.routeSelectMetricPlaceholder,
              )
            : MetricTrendDetailRoute(
                key: ValueKey('pane_metric_$_selectedCode'),
                canonicalCode: _selectedCode!,
                onClose: () {
                  if (mounted) setState(() => _selectedCode = null);
                },
              );

        return ListDetailPane(listPane: listPane, detailPane: detailPane);
      },
    );
  }
}

class _EmptyDetailPlaceholder extends StatelessWidget {
  const _EmptyDetailPlaceholder({required this.icon, required this.message});

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 40, color: theme.colorScheme.onSurfaceVariant),
              const SizedBox(height: 12),
              Text(
                message,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class MetricTrendDetailRoute extends ConsumerWidget {
  const MetricTrendDetailRoute({
    super.key,
    required this.canonicalCode,
    this.onClose,
  });

  final String canonicalCode;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeProfile = ref.watch(activeProfileProvider);
    if (activeProfile == null) {
      final l10n = context.l10n;
      return _MissingProfileScaffold(
        title: l10n.routeMetricTrendTitle,
        message: l10n.routeSelectProfileMetricTrend,
      );
    }

    return MetricTrendDetailScreen(
      profileId: activeProfile.id,
      canonicalCode: canonicalCode,
      profileDisplayName: activeProfile.displayName,
      onOpenReport: (reportId) => context.push('/records/$reportId'),
      overlayBuilder: (context, args) => TrendOverlaySlot(args: args),
      labChangeSection: buildTrendLabChangeSection(
        activeProfile.id,
        canonicalCode,
      ),
      hba1cSection: buildTrendHba1cSection(activeProfile.id, canonicalCode),
      onClose: onClose,
    );
  }
}

class SettingsTab extends ConsumerWidget {
  const SettingsTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snapshot = ref.watch(profilesControllerProvider).value;
    final activeProfile = snapshot?.activeProfile;
    final retentionAsync = ref.watch(pdfRetentionModeControllerProvider);
    final unitPreferences = ref.watch(effectiveUnitPreferencesProvider);
    final lockState = ref.watch(appLockControllerProvider).value;
    final cloudBackupStatus = ref.watch(autoBackupControllerProvider).value;

    return SettingsScreen(
      profileCount: snapshot?.profiles.length ?? 0,
      retentionModeAsync: retentionAsync,
      unitPreferences: unitPreferences,
      appLockEnabled: lockState?.isLockEnabled ?? false,
      onOpenAppLock: () => context.push('/settings/security'),
      onUnitSystemChanged: (system) async {
        final messenger = ScaffoldMessenger.of(context);
        final result = await ref
            .read(unitPreferencesControllerProvider.notifier)
            .setDefaultSystem(system);
        if (!context.mounted) return;
        _showFailureSnackBar(context, messenger, result);
      },
      onClearUnitOverrides: () async {
        final messenger = ScaffoldMessenger.of(context);
        final result = await ref
            .read(unitPreferencesControllerProvider.notifier)
            .clearAllOverrides();
        if (!context.mounted) return;
        _showFailureSnackBar(context, messenger, result);
      },
      onManageProfiles: () => context.push('/profiles'),
      onOpenCloudBackup: () => context.push('/settings/cloud-backup'),
      cloudBackupBadge: cloudBackupStatus?.passphraseSet == true
          ? context.l10n.commonOn
          : context.l10n.settingsNotSetUp,
      onOpenLearnedTemplates: () => context.push('/templates'),
      onToggleKeepPdfs: (keep) async {
        final messenger = ScaffoldMessenger.of(context);
        final result = await ref
            .read(pdfRetentionModeControllerProvider.notifier)
            .setKeepOriginalPdfs(keep);
        if (!context.mounted) return;
        _showFailureSnackBar(context, messenger, result);
      },
      onOpenExport: () {
        if (activeProfile == null) return;
        openExportShareSheetForProfile(context, ref, activeProfile);
      },
      onOpenLocalBackup: () => context.push('/settings/backup'),
      onOpenHealthSync: () => context.push('/settings/health-sync'),
      onOpenMatchRules: () => context.push('/settings/match-rules'),
      loincVersion: ref.watch(loincKnowledgeBaseProvider).value?.version,
      onOpenLoincNotice: () async {
        final notice = await ref.read(loincNoticeProvider.future);
        if (!context.mounted) return;
        await showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: Text(dialogContext.l10n.routeLoincDialogTitle),
            content: SingleChildScrollView(child: Text(notice)),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: Text(dialogContext.l10n.commonClose),
              ),
            ],
          ),
        );
      },
      onOpenPrivacyPolicy: () => context.push('/settings/privacy'),
      onOpenLicenses: () {
        ensureThirdPartyLicensesRegistered(buildLicenses: ocrEngineLicenses);
        showLicensePage(
          context: context,
          applicationName: Brand.name,
          applicationVersion: appVersion,
          applicationIcon: const Padding(
            padding: EdgeInsets.all(8),
            child: PhrMark(size: 48),
          ),
        );
      },
    );
  }
}

class HealthSyncRoute extends ConsumerWidget {
  const HealthSyncRoute({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeProfile = ref.watch(activeProfileProvider);
    if (activeProfile == null) {
      final l10n = context.l10n;
      return _MissingProfileScaffold(
        title: l10n.routeHealthSyncTitle,
        message: l10n.routeSelectProfileHealthSync,
      );
    }
    return HealthSyncScreen(
      profileId: activeProfile.id,
      onDataSynced: () => refreshAfterHealthDataImport(ref),
    );
  }
}

class BackupRestoreRoute extends ConsumerWidget {
  const BackupRestoreRoute({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeProfile = ref.watch(activeProfileProvider);
    return BackupRestoreScreen(
      activeProfileId: activeProfile?.id,
      onDataImported: () => refreshAfterHealthDataImport(ref),
    );
  }
}

class CloudBackupRoute extends ConsumerWidget {
  const CloudBackupRoute({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return CloudBackupScreen(
      onDataImported: () => refreshAfterHealthDataImport(ref),
    );
  }
}

class RestoreBackupRoute extends ConsumerWidget {
  const RestoreBackupRoute({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return RestoreBackupScreen(
      onRestored: () => refreshAfterHealthDataImport(ref),
    );
  }
}

class QrReceiveRoute extends ConsumerWidget {
  const QrReceiveRoute({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeProfile = ref.watch(activeProfileProvider);
    return QrReceiveScreen(
      activeProfileId: activeProfile?.id,
      onDataImported: () => refreshAfterHealthDataImport(ref),
    );
  }
}

class QrSendRouteArgs {
  const QrSendRouteArgs({required this.profile, required this.scope});

  final ProfileSummary profile;
  final ExportScope scope;
}

class QrSendRoute extends ConsumerWidget {
  const QrSendRoute({super.key, this.args});

  final Object? args;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final parsed = args is QrSendRouteArgs ? args as QrSendRouteArgs : null;
    final profile = parsed?.profile ?? ref.watch(activeProfileProvider);
    if (profile == null) {
      final l10n = context.l10n;
      return _MissingProfileScaffold(
        title: l10n.routeQrTransferTitle,
        message: l10n.routeSelectProfileQr,
      );
    }
    return QrSendScreen(
      profile: profile,
      initialScope: parsed?.scope ?? ExportScope.latestSummary,
    );
  }
}

class PdfReportRouteArgs {
  const PdfReportRouteArgs({required this.profile, required this.scope});

  final ProfileSummary profile;
  final ExportScope scope;
}

class PdfReportRoute extends ConsumerWidget {
  const PdfReportRoute({super.key, this.args});

  final Object? args;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final parsed = args is PdfReportRouteArgs
        ? args as PdfReportRouteArgs
        : null;
    final profile = parsed?.profile ?? ref.watch(activeProfileProvider);
    if (profile == null) {
      final l10n = context.l10n;
      return _MissingProfileScaffold(
        title: l10n.routeDoctorSummaryPdfTitle,
        message: l10n.routeSelectProfilePdf,
      );
    }

    final scope = parsed?.scope ?? ExportScope.latestSummary;
    final initialMode = scope == ExportScope.latestSummary
        ? PdfReportMode.latestSnapshot
        : PdfReportMode.trendSummary;
    final initialRange = scope == ExportScope.last12Months
        ? PdfReportDateRange.last12Months
        : PdfReportDateRange.allTime;

    return PdfReportScreen(
      profileId: profile.id,
      profileDisplayName: profile.displayName,
      initialMode: initialMode,
      initialDateRange: initialRange,
    );
  }
}
