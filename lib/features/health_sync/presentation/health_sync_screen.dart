import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/brand.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/core/health_sync/health_platform.dart';
import 'package:phr/core/health_sync/health_platform_adapter.dart';
import 'package:phr/core/health_sync/health_sync_models.dart';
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
          _statusMessage = error.message;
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
            final issueCount = report.issues.length;
            _statusMessage = issueCount > 0
                ? 'Synced with $issueCount issue(s): '
                      '${report.imported} imported, ${report.exported} exported.'
                : 'Sync complete: ${report.imported} imported, '
                      '${report.exported} exported, '
                      '${report.duplicatesSkipped} duplicates skipped.';
            _statusIsError =
                issueCount > 0 && report.imported == 0 && report.exported == 0;
          }
        });
      case Failure<HealthSyncPlatformState>(:final error):
        setState(() {
          _busy = false;
          _statusMessage = error.message;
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
          _statusMessage = error.message;
          _statusIsError = true;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final layout = context.layoutTokens;
    final state = _state;

    return Scaffold(
      appBar: AppBar(title: const Text('Health Sync')),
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
                    if (!state.availability.isAvailable) ...[
                      const SizedBox(height: 16),
                      _DegradedGuidanceCard(
                        platform: state.platform,
                        availability: state.availability,
                      ),
                    ],
                    const SizedBox(height: 18),
                    const SectionHeader(
                      title: 'Health Metrics',
                      padding: EdgeInsets.only(left: 4, bottom: 8),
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
                      const SectionHeader(
                        title: 'Clinical Records',
                        padding: EdgeInsets.only(left: 4, bottom: 8),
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
                message ?? 'Health Sync is not configured on this device.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              if (onRetry != null) ...[
                const SizedBox(height: 12),
                FilledButton.tonal(
                  onPressed: onRetry,
                  child: const Text('Retry'),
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
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final clinical = context.clinicalColors;
    final layout = context.layoutTokens;

    final badge = switch (state.availability) {
      HealthPlatformAvailability.available => (
        label: 'Connected',
        bg: clinical.normalBg,
        fg: clinical.normalFg,
      ),
      HealthPlatformAvailability.notInstalled => (
        label: 'Not installed',
        bg: clinical.reviewBg,
        fg: clinical.reviewFg,
      ),
      HealthPlatformAvailability.updateRequired => (
        label: 'Update required',
        bg: clinical.reviewBg,
        fg: clinical.reviewFg,
      ),
      HealthPlatformAvailability.unsupported => (
        label: 'Unavailable',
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
    final summaryText = summary == null
        ? 'Not synced yet'
        : 'Last synced ${formatTimestamp(summary.finishedAt)} • '
              '${summary.imported} imported, ${summary.exported} exported'
              '${summary.updated > 0 ? ', ${summary.updated} updated' : ''}'
              '${summary.deleted > 0 ? ', ${summary.deleted} deleted' : ''}';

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
                  label: Text(busy ? 'Syncing…' : 'Sync Now'),
                ),
                if (hasMissingPermissions)
                  OutlinedButton.icon(
                    key: const ValueKey('health_sync_grant_permissions_button'),
                    onPressed: busy ? null : onGrantPermissions,
                    icon: const Icon(Icons.verified_user_outlined, size: 18),
                    label: const Text('Grant Permissions'),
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
    final theme = Theme.of(context);
    final clinical = context.clinicalColors;
    final message = switch (availability) {
      HealthPlatformAvailability.notInstalled =>
        '${platform.displayName} is not installed on this device. Install '
            '${platform.displayName} from the app store to sync vitals and activity.',
      HealthPlatformAvailability.updateRequired =>
        '${platform.displayName} needs an update before ${Brand.name} can sync '
            'health metrics.',
      HealthPlatformAvailability.unsupported =>
        '${platform.displayName} is unavailable on this device.',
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
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final clinical = context.clinicalColors;
    final exportableCount = state.exportableTypes.length;
    final subtitle = exportableCount > 0
        ? '${state.enabledImportCount} of ${state.types.length} importing • '
              '${state.enabledExportCount} of $exportableCount exporting'
        : '${state.enabledImportCount} of ${state.types.length} importing';

    return Material(
      color: clinical.tonalCard,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'All metrics',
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
                  label: 'Import all',
                  value: state.allImportsEnabled,
                  onChanged: busy ? null : onToggleImportAll,
                ),
                if (exportableCount > 0)
                  _SwitchChip(
                    switchKey: const ValueKey('health_sync_export_all'),
                    label: 'Export all',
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

    String? chipLabel;
    Color? chipBg;
    Color? chipFg;
    if (hasFailed) {
      chipLabel = 'Failed';
      chipBg = clinical.alertBg;
      chipFg = clinical.alertFg;
    } else if (needsPermission) {
      chipLabel = 'Permission needed';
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
                'No new data from Apple Health. If you expected some, check '
                'that reading is allowed in Settings > Health > Data Access & '
                'Devices > ${Brand.name}.',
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
                label: 'Import',
                value: type.importEnabled,
                onChanged: busy ? null : onToggleImport,
              ),
              if (type.supportsExport)
                _SwitchChip(
                  switchKey: ValueKey('health_sync_export_${type.platformKey}'),
                  label: 'Export',
                  value: type.exportEnabled,
                  onChanged: busy ? null : onToggleExport,
                )
              else
                Text(
                  'Import only',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
            ],
          ),
          if (type.platformKey == 'Menstruation') ...[
            const SizedBox(height: 8),
            Text(
              'Used only to show the cycle day next to hormone and iron '
              'results. Stays on this device.',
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
                  'Read clinical FHIR observations when supported by your device',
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
                'Failed',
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
