import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/brand.dart';
import 'package:phr/core/health_sync/health_platform.dart';
import 'package:phr/core/health_sync/health_platform_adapter.dart';
import 'package:phr/core/health_sync/health_sync_models.dart';
import 'package:phr/core/health_sync/health_sync_preferences.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/core/utils/date_formatters.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/core/widgets/section_header.dart';
import 'package:phr/features/health_sync/domain/health_sync_service.dart';
import 'package:phr/features/health_sync/presentation/health_sync_controller.dart';
import 'package:phr/core/widgets/adaptive_layout.dart';

class HealthSyncScreen extends ConsumerStatefulWidget {
  const HealthSyncScreen({
    super.key,
    required this.profileId,
    this.onDataSynced,
  });

  final String profileId;
  final Future<void> Function()? onDataSynced;

  @override
  ConsumerState<HealthSyncScreen> createState() => _HealthSyncScreenState();
}

class _HealthSyncScreenState extends ConsumerState<HealthSyncScreen> {
  HealthSyncPlatformState? _state;
  bool _loading = true;
  bool _busy = false;
  String? _statusMessage;
  bool _statusIsError = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(_loadState);
  }

  @override
  void didUpdateWidget(covariant HealthSyncScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.profileId != widget.profileId) {
      _loadState();
    }
  }

  Future<void> _loadState() async {
    final service = ref.read(healthSyncServicePortProvider);
    if (service == null) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _state = null;
      });
      return;
    }
    final requestedId = widget.profileId;
    setState(() {
      _loading = _state == null;
    });
    final result = await service.loadState(profileId: requestedId);
    if (!mounted || requestedId != widget.profileId) return;
    switch (result) {
      case Success<HealthSyncPlatformState>(:final value):
        setState(() {
          _loading = false;
          _state = value;
        });
      case Failure<HealthSyncPlatformState>(:final error):
        setState(() {
          _loading = false;
          _statusMessage = error.localizedMessage(context.l10n);
          _statusIsError = true;
        });
    }
  }

  Future<void> _setDirection({
    required String platformKey,
    required HealthSyncDirection direction,
    required bool enabled,
  }) async {
    final service = ref.read(healthSyncServicePortProvider);
    if (service == null || _busy) return;
    setState(() {
      _busy = true;
      _statusMessage = null;
      _statusIsError = false;
    });
    final result = await service.setDirection(
      profileId: widget.profileId,
      platformKey: platformKey,
      direction: direction,
      enabled: enabled,
    );
    if (!mounted) return;
    _applyMutationResult(result);
  }

  Future<void> _setAllDirection({
    required HealthSyncDirection direction,
    required bool enabled,
  }) async {
    final service = ref.read(healthSyncServicePortProvider);
    if (service == null || _busy) return;
    final requestedId = widget.profileId;
    setState(() {
      _busy = true;
      _statusMessage = null;
      _statusIsError = false;
    });
    final result = await service.setAllDirection(
      profileId: requestedId,
      direction: direction,
      enabled: enabled,
    );
    if (!mounted) return;
    if (requestedId != widget.profileId) {
      setState(() {
        _busy = false;
      });
      return;
    }
    _applyMutationResult(result);
  }

  Future<void> _requestMissingPermissions() async {
    final service = ref.read(healthSyncServicePortProvider);
    if (service == null || _busy) return;
    setState(() {
      _busy = true;
      _statusMessage = null;
      _statusIsError = false;
    });
    final result = await service.requestMissingPermissions(
      profileId: widget.profileId,
    );
    if (!mounted) return;
    _applyMutationResult(result);
  }

  Future<void> _setBackfill(HealthSyncBackfill backfill) async {
    final service = ref.read(healthSyncServicePortProvider);
    if (service == null || _busy) return;
    setState(() {
      _busy = true;
      _statusMessage = null;
      _statusIsError = false;
    });
    final result = await service.setBackfill(
      profileId: widget.profileId,
      backfill: backfill,
    );
    if (!mounted) return;
    _applyMutationResult(result);
  }

  Future<void> _openBackfillPicker(HealthSyncPlatformState state) async {
    if (_busy) return;
    final picked = await showModalBottomSheet<HealthSyncBackfill>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => _BackfillHistorySheet(state: state),
    );
    if (!mounted || picked == null) return;
    if (picked.mode == HealthSyncBackfillMode.customDate &&
        picked.customSince == null) {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final initial =
          state.backfill.customSince?.toLocal() ??
          state.resolvedBackfillSince?.toLocal() ??
          state.earliestReportDate?.toLocal() ??
          today.subtract(const Duration(days: 365));
      final clampedInitial = initial.isBefore(DateTime(2000))
          ? DateTime(2000)
          : (initial.isAfter(today) ? today : initial);
      final date = await showDatePicker(
        context: context,
        initialDate: clampedInitial,
        firstDate: DateTime(2000),
        lastDate: today,
      );
      if (!mounted || date == null) return;
      await _setBackfill(HealthSyncBackfill.customDate(date));
      return;
    }
    await _setBackfill(picked);
  }

  Future<void> _syncNow() async {
    final service = ref.read(healthSyncServicePortProvider);
    if (service == null || _busy) return;
    setState(() {
      _busy = true;
      _statusMessage = null;
      _statusIsError = false;
    });
    final result = await service.syncNow(profileId: widget.profileId);
    if (!mounted) return;
    switch (result) {
      case Success<HealthSyncPlatformState>(:final value):
        final report = value.lastReport;
        if (report != null &&
            (report.imported + report.updated + report.deleted) > 0) {
          await widget.onDataSynced?.call();
        }
        if (!mounted) return;
        setState(() {
          _busy = false;
          _state = value;
          if (report != null) {
            final l10n = context.l10n;
            final issueCount = report.issues.length;
            _statusMessage = issueCount > 0
                ? l10n.healthSyncSyncedWithIssues(issueCount)
                : report.duplicatesSkipped > 0
                ? l10n.healthSyncCompleteDuplicates(report.duplicatesSkipped)
                : l10n.healthSyncComplete;
            _statusIsError =
                issueCount > 0 && report.imported == 0 && report.exported == 0;
          }
        });
      case Failure<HealthSyncPlatformState>(:final error):
        setState(() {
          _busy = false;
          _statusMessage = error.localizedMessage(context.l10n);
          _statusIsError = true;
        });
    }
  }

  void _applyMutationResult(Result<HealthSyncPlatformState> result) {
    switch (result) {
      case Success<HealthSyncPlatformState>(:final value):
        setState(() {
          _busy = false;
          _state = value;
        });
      case Failure<HealthSyncPlatformState>(:final error):
        setState(() {
          _busy = false;
          _statusMessage = error.localizedMessage(context.l10n);
          _statusIsError = true;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final layout = context.layoutTokens;
    final state = _state;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.settingsHealthSyncTitle)),
      body: ReadableWidthContainer(
        child: _loading
            ? const Center(child: LoadingIndicator())
            : state == null
            ? _UnavailableFallbackCard(
                message: _statusMessage,
                onRetry: _loadState,
              )
            : SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  layout.pageHorizontalPadding,
                  12,
                  layout.pageHorizontalPadding,
                  28 + MediaQuery.paddingOf(context).bottom,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _StatusBannerCard(
                      state: state,
                      busy: _busy,
                      statusMessage: _statusMessage,
                      statusIsError: _statusIsError,
                      onSyncNow: _syncNow,
                      onGrantPermissions: _requestMissingPermissions,
                    ),
                    const SizedBox(height: 12),
                    _BackfillHistoryCard(
                      state: state,
                      enabled: !_busy,
                      onTap: () => _openBackfillPicker(state),
                    ),
                    if (!state.availability.isAvailable) ...[
                      const SizedBox(height: 16),
                      _DegradedGuidanceCard(
                        platform: state.platform,
                        availability: state.availability,
                      ),
                    ],
                    const SizedBox(height: 18),
                    SectionHeader(
                      title: l10n.healthSyncSectionMetrics,
                      padding: const EdgeInsets.only(left: 4, bottom: 8),
                    ),
                    Card(
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (state.types.isNotEmpty) ...[
                            _AllMetricsSyncTile(
                              state: state,
                              busy: _busy,
                              onToggleImportAll: (enabled) => _setAllDirection(
                                direction: HealthSyncDirection.import,
                                enabled: enabled,
                              ),
                              onToggleExportAll: (enabled) => _setAllDirection(
                                direction: HealthSyncDirection.export,
                                enabled: enabled,
                              ),
                            ),
                            Divider(
                              height: 1,
                              color: Theme.of(context)
                                  .colorScheme
                                  .outlineVariant,
                            ),
                          ],
                          for (var i = 0; i < state.types.length; i++) ...[
                            if (i > 0)
                              Divider(
                                height: 1,
                                color: Theme.of(context)
                                    .colorScheme
                                    .outlineVariant,
                              ),
                            _MetricSyncTile(
                              type: state.types[i],
                              busy: _busy,
                              showReadAccessHint:
                                  state.platform == HealthPlatform.healthKit &&
                                  state.types[i].importEnabled &&
                                  state.types[i].lastImportFoundNothing,
                              onToggleImport: (enabled) => _setDirection(
                                platformKey: state.types[i].platformKey,
                                direction: HealthSyncDirection.import,
                                enabled: enabled,
                              ),
                              onToggleExport: (enabled) => _setDirection(
                                platformKey: state.types[i].platformKey,
                                direction: HealthSyncDirection.export,
                                enabled: enabled,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (state.clinicalHooks.isNotEmpty) ...[
                      const SizedBox(height: 18),
                      SectionHeader(
                        title: l10n.healthSyncSectionClinical,
                        padding: const EdgeInsets.only(left: 4, bottom: 8),
                      ),
                      Card(
                        child: Column(
                          children: [
                            for (
                              var i = 0;
                              i < state.clinicalHooks.length;
                              i++
                            ) ...[
                              if (i > 0)
                                Divider(
                                  height: 1,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .outlineVariant,
                                ),
                              _ClinicalHookTile(
                                hook: state.clinicalHooks[i],
                                busy: _busy,
                                onToggleImport: (enabled) => _setDirection(
                                  platformKey: state.clinicalHooks[i].id,
                                  direction: HealthSyncDirection.import,
                                  enabled: enabled,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
      ),
    );
  }
}

class _UnavailableFallbackCard extends StatelessWidget {
  const _UnavailableFallbackCard({this.message, this.onRetry});

  final String? message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final layout = context.layoutTokens;
    return Padding(
      padding: EdgeInsets.all(layout.pageHorizontalPadding),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                message ?? context.l10n.healthSyncNotConfigured,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              if (onRetry != null) ...[
                const SizedBox(height: 12),
                FilledButton.tonal(
                  onPressed: onRetry,
                  child: Text(context.l10n.commonRetry),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _StatusBannerCard extends StatelessWidget {
  const _StatusBannerCard({
    required this.state,
    required this.busy,
    required this.onSyncNow,
    required this.onGrantPermissions,
    this.statusMessage,
    this.statusIsError = false,
  });

  final HealthSyncPlatformState state;
  final bool busy;
  final String? statusMessage;
  final bool statusIsError;
  final VoidCallback onSyncNow;
  final VoidCallback onGrantPermissions;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final clinical = context.clinicalColors;
    final layout = context.layoutTokens;

    final badge = switch (state.availability) {
      HealthPlatformAvailability.available => (
        label: l10n.healthSyncStatusConnected,
        bg: clinical.normalBg,
        fg: clinical.normalFg,
      ),
      HealthPlatformAvailability.notInstalled => (
        label: l10n.healthSyncStatusNotInstalled,
        bg: clinical.reviewBg,
        fg: clinical.reviewFg,
      ),
      HealthPlatformAvailability.updateRequired => (
        label: l10n.healthSyncStatusUpdateRequired,
        bg: clinical.reviewBg,
        fg: clinical.reviewFg,
      ),
      HealthPlatformAvailability.unsupported => (
        label: l10n.healthSyncStatusUnavailable,
        bg: clinical.tonalCard,
        fg: colors.onSurfaceVariant,
      ),
    };

    final missing = state.missingPermissions;
    final hasMissingPermissions =
        state.availability.isAvailable &&
        (missing.read.isNotEmpty || missing.write.isNotEmpty);
    final canSync =
        !busy && state.availability.isAvailable && state.hasEnabledTypes;

    final summary = state.lastSummary;
    final extra = summary == null
        ? ''
        : '${summary.updated > 0 ? l10n.healthSyncUpdatedSuffix(summary.updated) : ''}'
              '${summary.deleted > 0 ? l10n.healthSyncDeletedSuffix(summary.deleted) : ''}';
    final summaryText = summary == null
        ? l10n.healthSyncNotSyncedYet
        : l10n.healthSyncLastSyncedSummary(
            formatTimestamp(summary.finishedAt, locale: l10n.localeName),
            summary.imported,
            summary.exported,
            extra,
          );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: clinical.tonalCard,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.sync_rounded,
                    color: colors.primary,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        state.platform.displayName,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(summaryText, style: theme.textTheme.bodySmall),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: badge.bg,
                    borderRadius: BorderRadius.circular(layout.chipRadius),
                  ),
                  child: Text(
                    badge.label,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: badge.fg,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            if (statusMessage != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: statusIsError ? clinical.alertBg : clinical.tonalCard,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  statusMessage!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: statusIsError ? clinical.alertFg : colors.onSurface,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 14),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  key: const ValueKey('health_sync_now_button'),
                  onPressed: canSync ? onSyncNow : null,
                  icon: busy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.sync_rounded, size: 18),
                  label: Text(
                    busy ? l10n.healthSyncSyncing : l10n.healthSyncSyncNow,
                  ),
                ),
                if (hasMissingPermissions)
                  OutlinedButton.icon(
                    key: const ValueKey('health_sync_grant_permissions_button'),
                    onPressed: busy ? null : onGrantPermissions,
                    icon: const Icon(Icons.verified_user_outlined, size: 18),
                    label: Text(l10n.healthSyncGrantPermissions),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _DegradedGuidanceCard extends StatelessWidget {
  const _DegradedGuidanceCard({
    required this.platform,
    required this.availability,
  });

  final HealthPlatform platform;
  final HealthPlatformAvailability availability;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final clinical = context.clinicalColors;
    final message = switch (availability) {
      HealthPlatformAvailability.notInstalled =>
        l10n.healthSyncGuidanceNotInstalled(platform.displayName),
      HealthPlatformAvailability.updateRequired =>
        l10n.healthSyncGuidanceUpdateRequired(platform.displayName, Brand.name),
      HealthPlatformAvailability.unsupported =>
        l10n.healthSyncGuidanceUnsupported(platform.displayName),
      HealthPlatformAvailability.available => '',
    };

    return Card(
      color: clinical.tonalCard,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.info_outline_rounded, color: clinical.reviewFg),
            const SizedBox(width: 10),
            Expanded(child: Text(message, style: theme.textTheme.bodySmall)),
          ],
        ),
      ),
    );
  }
}

class _AllMetricsSyncTile extends StatelessWidget {
  const _AllMetricsSyncTile({
    required this.state,
    required this.busy,
    required this.onToggleImportAll,
    required this.onToggleExportAll,
  });

  final HealthSyncPlatformState state;
  final bool busy;
  final ValueChanged<bool> onToggleImportAll;
  final ValueChanged<bool> onToggleExportAll;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final clinical = context.clinicalColors;
    final exportableCount = state.exportableTypes.length;
    final subtitle = exportableCount > 0
        ? l10n.healthSyncAllMetricsBoth(
            state.enabledImportCount,
            state.types.length,
            state.enabledExportCount,
            exportableCount,
          )
        : l10n.healthSyncAllMetricsImporting(
            state.enabledImportCount,
            state.types.length,
          );

    return Material(
      color: clinical.tonalCard,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.healthSyncAllMetricsTitle,
              style: theme.textTheme.bodyLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _SwitchChip(
                  switchKey: const ValueKey('health_sync_import_all'),
                  label: l10n.healthSyncImportAll,
                  value: state.allImportsEnabled,
                  onChanged: busy ? null : onToggleImportAll,
                ),
                if (exportableCount > 0)
                  _SwitchChip(
                    switchKey: const ValueKey('health_sync_export_all'),
                    label: l10n.healthSyncExportAll,
                    value: state.allExportsEnabled,
                    onChanged: busy ? null : onToggleExportAll,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MetricSyncTile extends StatelessWidget {
  const _MetricSyncTile({
    required this.type,
    required this.busy,
    required this.onToggleImport,
    required this.onToggleExport,
    this.showReadAccessHint = false,
  });

  final HealthSyncTypeStatus type;
  final bool busy;
  final bool showReadAccessHint;
  final ValueChanged<bool> onToggleImport;
  final ValueChanged<bool> onToggleExport;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final clinical = context.clinicalColors;
    final layout = context.layoutTokens;

    final hasFailed =
        type.lastImportStatus == HealthSyncStepStatus.failed ||
        type.lastExportStatus == HealthSyncStepStatus.failed;
    final needsPermission =
        (type.importEnabled && !type.readGranted) ||
        (type.exportEnabled && type.supportsExport && !type.writeGranted) ||
        type.lastImportStatus == HealthSyncStepStatus.permissionRequired ||
        type.lastExportStatus == HealthSyncStepStatus.permissionRequired;

    final l10n = context.l10n;
    String? chipLabel;
    Color? chipBg;
    Color? chipFg;
    if (hasFailed) {
      chipLabel = l10n.healthSyncChipFailed;
      chipBg = clinical.alertBg;
      chipFg = clinical.alertFg;
    } else if (needsPermission) {
      chipLabel = l10n.healthSyncChipPermissionNeeded;
      chipBg = clinical.reviewBg;
      chipFg = clinical.reviewFg;
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  type.label,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (chipLabel != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: chipBg,
                    borderRadius: BorderRadius.circular(layout.chipRadius),
                  ),
                  child: Text(
                    chipLabel,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: chipFg,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
          if (showReadAccessHint) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                color: clinical.reviewBg,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Text(
                l10n.healthSyncAppleReadHint(Brand.name),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: clinical.reviewFg,
                ),
              ),
            ),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _SwitchChip(
                switchKey: ValueKey('health_sync_import_${type.platformKey}'),
                label: l10n.healthSyncImport,
                value: type.importEnabled,
                onChanged: busy ? null : onToggleImport,
              ),
              if (type.supportsExport)
                _SwitchChip(
                  switchKey: ValueKey('health_sync_export_${type.platformKey}'),
                  label: l10n.healthSyncExport,
                  value: type.exportEnabled,
                  onChanged: busy ? null : onToggleExport,
                )
              else
                Text(
                  l10n.healthSyncImportOnly,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
            ],
          ),
          if (type.platformKey == 'Menstruation') ...[
            const SizedBox(height: 8),
            Text(
              l10n.healthSyncMenstruationPrivacyNote,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ClinicalHookTile extends StatelessWidget {
  const _ClinicalHookTile({
    required this.hook,
    required this.busy,
    required this.onToggleImport,
  });

  final HealthSyncClinicalHookStatus hook;
  final bool busy;
  final ValueChanged<bool> onToggleImport;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final clinical = context.clinicalColors;
    final layout = context.layoutTokens;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  formatClinicalHookLabel(hook.id, fallback: hook.label),
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  context.l10n.healthSyncClinicalHookSubtitle,
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
          if (hook.lastStatus == HealthSyncStepStatus.failed) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: clinical.alertBg,
                borderRadius: BorderRadius.circular(layout.chipRadius),
              ),
              child: Text(
                context.l10n.healthSyncChipFailed,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: clinical.alertFg,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
          const SizedBox(width: 8),
          Switch.adaptive(
            key: ValueKey('health_sync_clinical_${hook.id}'),
            value: hook.importEnabled,
            onChanged: busy ? null : onToggleImport,
          ),
        ],
      ),
    );
  }
}

class _SwitchChip extends StatelessWidget {
  const _SwitchChip({
    required this.switchKey,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final Key switchKey;
  final String label;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onChanged == null ? null : () => onChanged!(!value),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(label, style: Theme.of(context).textTheme.bodyMedium),
                const SizedBox(width: 8),
                Switch.adaptive(
                  key: switchKey,
                  value: value,
                  onChanged: onChanged,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String _formatBackfillLabel(
  BuildContext context,
  HealthSyncPlatformState state,
) {
  final l10n = context.l10n;
  return switch (state.backfill.mode) {
    HealthSyncBackfillMode.earliestReport =>
      state.earliestReportDate != null
          ? l10n.healthSyncBackfillEarliestReportDate(
              formatShortDate(
                state.earliestReportDate!,
                locale: l10n.localeName,
              ),
            )
          : l10n.healthSyncBackfillEarliestReportFallback,
    HealthSyncBackfillMode.days90 => l10n.healthSyncBackfillDays90,
    HealthSyncBackfillMode.oneYear => l10n.healthSyncBackfillOneYear,
    HealthSyncBackfillMode.twoYears => l10n.healthSyncBackfillTwoYears,
    HealthSyncBackfillMode.allAvailable => l10n.healthSyncBackfillAllAvailable,
    HealthSyncBackfillMode.customDate =>
      state.backfill.customSince != null
          ? l10n.healthSyncBackfillSinceDate(
              formatShortDate(
                state.backfill.customSince!,
                locale: l10n.localeName,
              ),
            )
          : l10n.healthSyncBackfillCustomDate,
  };
}

class _BackfillHistoryCard extends StatelessWidget {
  const _BackfillHistoryCard({
    required this.state,
    required this.enabled,
    required this.onTap,
  });

  final HealthSyncPlatformState state;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        key: const ValueKey('health_sync_backfill_tile'),
        enabled: enabled,
        leading: Icon(Icons.history_rounded, color: colors.primary),
        title: Text(
          l10n.healthSyncBackfillTitle,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Text(_formatBackfillLabel(context, state)),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: enabled ? onTap : null,
      ),
    );
  }
}

class _BackfillHistorySheet extends StatelessWidget {
  const _BackfillHistorySheet({required this.state});

  final HealthSyncPlatformState state;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final options = <(HealthSyncBackfill, String)>[
      (
        const HealthSyncBackfill.earliestReport(),
        state.earliestReportDate != null
            ? l10n.healthSyncBackfillEarliestReportDate(
                formatShortDate(
                  state.earliestReportDate!,
                  locale: l10n.localeName,
                ),
              )
            : l10n.healthSyncBackfillEarliestReportFallback,
      ),
      (const HealthSyncBackfill.days90(), l10n.healthSyncBackfillDays90),
      (const HealthSyncBackfill.oneYear(), l10n.healthSyncBackfillOneYear),
      (const HealthSyncBackfill.twoYears(), l10n.healthSyncBackfillTwoYears),
      (
        const HealthSyncBackfill.allAvailable(),
        l10n.healthSyncBackfillAllAvailable,
      ),
      (
        const HealthSyncBackfill(mode: HealthSyncBackfillMode.customDate),
        state.backfill.mode == HealthSyncBackfillMode.customDate &&
                state.backfill.customSince != null
            ? l10n.healthSyncBackfillSinceDate(
                formatShortDate(
                  state.backfill.customSince!,
                  locale: l10n.localeName,
                ),
              )
            : l10n.healthSyncBackfillCustomDate,
      ),
    ];

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                l10n.healthSyncBackfillSheetTitle,
                style: theme.textTheme.titleLarge,
              ),
            ),
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                l10n.healthSyncBackfillSheetSubtitle,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(height: 12),
            for (final (option, label) in options)
              ListTile(
                key: ValueKey(
                  'health_sync_backfill_option_${option.mode.name}',
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                title: Text(label),
                trailing: state.backfill.mode == option.mode
                    ? Icon(Icons.check_rounded, color: colors.primary)
                    : null,
                onTap: () => Navigator.of(context).pop(option),
              ),
          ],
        ),
      ),
    );
  }
}
