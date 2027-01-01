import 'dart:async';

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/fhir/fhir_provenance.dart';
import 'package:phr/core/fhir/fhir_record_repository.dart';
import 'package:phr/core/fhir/fhir_types.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/core/utils/date_formatters.dart';
import 'package:phr/core/widgets/adaptive_layout.dart';
import 'package:phr/core/widgets/app_shell_scope.dart';
import 'package:phr/core/widgets/brand_graphics.dart';
import 'package:phr/core/widgets/clinical_status_badge.dart';
import 'package:phr/core/widgets/segmented_list_group.dart';
import 'package:phr/features/profiles/domain/profile_models.dart';
import 'package:phr/features/records/domain/records_models.dart';

class RecordsScreen extends StatefulWidget {
  const RecordsScreen({
    super.key,
    required this.activeProfile,
    required this.allEntriesAsync,
    required this.filteredGroupsAsync,
    required this.filter,
    required this.onQueryChanged,
    required this.onToggleFlaggedOnly,
    required this.onSourceTypeChanged,
    required this.onDateRangeChanged,
    required this.onCustomDateRangeChanged,
    required this.onClearFilters,
    required this.onOpenReport,
    required this.onImportPdf,
    required this.onRefresh,
    this.pendingImportBanner,
  });

  final ProfileSummary? activeProfile;
  final AsyncValue<List<RecordTimelineEntry>> allEntriesAsync;
  final AsyncValue<List<RecordMonthGroup>> filteredGroupsAsync;
  final RecordsSearchFilter filter;
  final ValueChanged<String> onQueryChanged;
  final VoidCallback onToggleFlaggedOnly;
  final ValueChanged<RecordSourceType?> onSourceTypeChanged;
  final ValueChanged<RecordsDateRange> onDateRangeChanged;
  final void Function(DateTime start, DateTime end) onCustomDateRangeChanged;
  final VoidCallback onClearFilters;
  final ValueChanged<String> onOpenReport;
  final VoidCallback onImportPdf;
  final VoidCallback onRefresh;
  final Widget? pendingImportBanner;

  @override
  State<RecordsScreen> createState() => _RecordsScreenState();
}

class _RecordsScreenState extends State<RecordsScreen> {
  late final TextEditingController _searchController;
  final FocusNode _searchFocusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController(text: widget.filter.query);
  }

  @override
  void didUpdateWidget(covariant RecordsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.filter.query != _searchController.text) {
      _searchController.value = TextEditingValue(
        text: widget.filter.query,
        selection: TextSelection.collapsed(offset: widget.filter.query.length),
      );
    }
  }

  @override
  void dispose() {
    _searchFocusNode.dispose();
    _searchController.dispose();
    super.dispose();
  }

  String _dateRangeLabel(AppLocalizations l10n, RecordsDateRange range) =>
      switch (range) {
        RecordsDateRange.any => l10n.recordsDateRangeAny,
        RecordsDateRange.last30Days => l10n.recordsDateRangeLast30Days,
        RecordsDateRange.last6Months => l10n.recordsDateRangeLast6Months,
        RecordsDateRange.lastYear => l10n.recordsDateRangeLastYear,
        RecordsDateRange.custom => l10n.recordsDateRangeCustom,
      };

  static String _sourceTypeLabel(
    AppLocalizations l10n,
    RecordSourceType type,
  ) => switch (type) {
    RecordSourceType.labPdf => l10n.recordsSourceLabPdf,
    RecordSourceType.vendorDevice => l10n.recordsSourceVendorDevice,
    RecordSourceType.healthConnect => l10n.recordsSourceHealthConnect,
    RecordSourceType.healthKit => l10n.recordsSourceHealthKit,
    RecordSourceType.fhirImport => l10n.recordsSourceFhirImport,
    RecordSourceType.manual => l10n.recordsSourceManual,
  };

  Future<void> _openDateRangeSheet() async {
    final picked = await showModalBottomSheet<_DateRangeChoice>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) {
        final l10n = sheetContext.l10n;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  l10n.recordsFilterByDateTitle,
                  style: Theme.of(sheetContext).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                for (final range in [
                  RecordsDateRange.any,
                  RecordsDateRange.last30Days,
                  RecordsDateRange.last6Months,
                  RecordsDateRange.lastYear,
                ])
                  ListTile(
                    title: Text(_dateRangeLabel(l10n, range)),
                    trailing: widget.filter.dateRange == range
                        ? Icon(
                            Icons.check_rounded,
                            color: Theme.of(sheetContext).colorScheme.primary,
                          )
                        : null,
                    onTap: () =>
                        Navigator.of(sheetContext)
                            .pop(_DateRangeChoice.preset(range)),
                  ),
                ListTile(
                  leading: const Icon(Icons.date_range_outlined),
                  title: Text(l10n.recordsDateRangeCustom),
                  trailing: widget.filter.dateRange == RecordsDateRange.custom
                      ? Icon(
                          Icons.check_rounded,
                          color: Theme.of(sheetContext).colorScheme.primary,
                        )
                      : null,
                  onTap: () =>
                      Navigator.of(sheetContext)
                          .pop(const _DateRangeChoice.custom()),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (!mounted || picked == null) return;
    if (picked.isCustom) {
      final now = DateTime.now();
      final initialRange =
          widget.filter.customStartDate != null &&
              widget.filter.customEndDate != null
          ? DateTimeRange(
              start: widget.filter.customStartDate!,
              end: widget.filter.customEndDate!,
            )
          : DateTimeRange(
              start: now.subtract(const Duration(days: 90)),
              end: now,
            );
      final chosen = await showDateRangePicker(
        context: context,
        firstDate: DateTime(1990),
        lastDate: DateTime(now.year + 2),
        initialDateRange: initialRange,
      );
      if (mounted && chosen != null) {
        widget.onCustomDateRangeChanged(chosen.start, chosen.end);
      }
      return;
    }

    if (picked.preset != null) {
      widget.onDateRangeChanged(picked.preset!);
    }
  }

  List<RecordSourceType> _availableSourceTypes(
    List<RecordTimelineEntry> allEntries,
  ) {
    final defaults = <RecordSourceType>[
      RecordSourceType.labPdf,
      RecordSourceType.vendorDevice,
      RecordSourceType.healthConnect,
      RecordSourceType.manual,
    ];
    final present = {
      ...defaults,
      for (final entry in allEntries) entry.report.provenance.sourceType,
    };
    return RecordSourceType.values.where(present.contains).toList();
  }

  String _dateChipLabel(AppLocalizations l10n) {
    if (widget.filter.dateRange == RecordsDateRange.custom &&
        widget.filter.customStartDate != null &&
        widget.filter.customEndDate != null) {
      return '${formatShortDate(widget.filter.customStartDate!, locale: l10n.localeName)} – '
          '${formatShortDate(widget.filter.customEndDate!, locale: l10n.localeName)}';
    }
    return _dateRangeLabel(l10n, widget.filter.dateRange);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final layout = context.layoutTokens;
    final safeInsets = MediaQuery.paddingOf(context);

    final allEntries =
        widget.allEntriesAsync.value ?? const <RecordTimelineEntry>[];
    final showControls =
        widget.activeProfile != null &&
        (allEntries.isNotEmpty || widget.filter.hasActiveFilters);
    final sourceOptions = _availableSourceTypes(allEntries);

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.shellNavRecords,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            if (widget.activeProfile != null)
              Text(
                widget.activeProfile!.displayName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall,
              ),
          ],
        ),
        actions: [
          if (widget.filter.hasActiveFilters)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: ActionChip(
                key: const ValueKey('records_clear_filters_chip'),
                onPressed: widget.onClearFilters,
                label: Text(
                  l10n.recordsActiveFilterClear(
                    widget.filter.activeFilterCount,
                  ),
                ),
              ),
            ),
        ],
      ),
      floatingActionButton: AppShellScope.hasRailFab(context)
          ? null
          : FloatingActionButton.extended(
              heroTag: 'records_import_pdf_fab',
              onPressed: widget.onImportPdf,
              icon: const Icon(Icons.add_rounded),
              label: Text(l10n.commonImportPdf),
            ),
      body: Column(
        children: [
          if (widget.pendingImportBanner != null)
            Padding(
              padding: EdgeInsets.fromLTRB(
                layout.pageHorizontalPadding + safeInsets.left,
                8,
                layout.pageHorizontalPadding + safeInsets.right,
                4,
              ),
              child: widget.pendingImportBanner!,
            ),
          if (showControls) ...[
            Padding(
              padding: EdgeInsets.fromLTRB(
                layout.pageHorizontalPadding + safeInsets.left,
                4,
                layout.pageHorizontalPadding + safeInsets.right,
                8,
              ),
              child: CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.escape): () {
                    if (widget.filter.query.isNotEmpty) {
                      widget.onQueryChanged('');
                    }
                    _searchFocusNode.unfocus();
                  },
                },
                child: SearchBar(
                  key: const ValueKey('records_search_field'),
                  controller: _searchController,
                  focusNode: _searchFocusNode,
                  onChanged: widget.onQueryChanged,
                  textInputAction: TextInputAction.search,
                  hintText: l10n.recordsSearchHint,
                  leading: const Icon(Icons.search_rounded),
                  elevation: const WidgetStatePropertyAll(0),
                  backgroundColor: WidgetStatePropertyAll(
                    colors.surfaceContainerHigh,
                  ),
                  trailing: [
                    if (widget.filter.query.isNotEmpty)
                      IconButton(
                        tooltip: l10n.recordsClearSearchTooltip,
                        onPressed: () => widget.onQueryChanged(''),
                        icon: const Icon(Icons.close_rounded),
                      ),
                  ],
                ),
              ),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.fromLTRB(
                layout.pageHorizontalPadding + safeInsets.left,
                0,
                layout.pageHorizontalPadding + safeInsets.right,
                0,
              ),
              child: Row(
                children: [
                  FilterChip(
                    key: const ValueKey('records_filter_flagged'),
                    label: Text(l10n.recordsFlaggedOnly),
                    selected: widget.filter.flaggedOnly,
                    onSelected: (_) => widget.onToggleFlaggedOnly(),
                  ),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    key: const ValueKey('records_source_all'),
                    label: Text(l10n.recordsAllSources),
                    selected: widget.filter.sourceType == null,
                    onSelected: (_) => widget.onSourceTypeChanged(null),
                  ),
                  for (final sourceType in sourceOptions) ...[
                    const SizedBox(width: 8),
                    ChoiceChip(
                      key: ValueKey('records_source_${sourceType.wireValue}'),
                      label: Text(_sourceTypeLabel(l10n, sourceType)),
                      selected: widget.filter.sourceType == sourceType,
                      onSelected: (_) => widget.onSourceTypeChanged(
                        widget.filter.sourceType == sourceType
                            ? null
                            : sourceType,
                      ),
                    ),
                  ],
                  const SizedBox(width: 8),
                  ActionChip(
                    key: const ValueKey('records_filter_date'),
                    avatar: const Icon(Icons.calendar_today_outlined, size: 16),
                    label: Text(_dateChipLabel(l10n)),
                    onPressed: () => unawaited(_openDateRangeSheet()),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
          ],
          Expanded(
            child: widget.filteredGroupsAsync.when(
              loading: () => const Center(child: LoadingIndicator()),
              error: (error, _) {
                final message = error is AppFailure
                    ? error.localizedMessage(l10n)
                    : l10n.recordsLoadError('$error');
                return SafeArea(
                  top: false,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(message, textAlign: TextAlign.center),
                          const SizedBox(height: 16),
                          FilledButton(
                            onPressed: widget.onRefresh,
                            child: Text(l10n.commonRetry),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
              data: (groups) {
                if (allEntries.isEmpty && !widget.filter.hasActiveFilters) {
                  return SafeArea(
                    top: false,
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(28),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            PhrIllustration(
                              kind: PhrIllustrationKind.emptyReports,
                              height: 132,
                              semanticsLabel: l10n.recordsEmptySemantics,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              widget.activeProfile == null
                                  ? l10n.recordsEmptyTitle
                                  : l10n.recordsEmptyTitleForProfile(
                                      widget.activeProfile!.displayName,
                                    ),
                              style: theme.textTheme.titleMedium,
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              l10n.recordsEmptyBody,
                              style: theme.textTheme.bodySmall,
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }

                if (groups.isEmpty) {
                  return SafeArea(
                    top: false,
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(28),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.search_off_rounded,
                              size: 46,
                              color: colors.onSurfaceVariant,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              l10n.recordsNoMatchesTitle,
                              style: theme.textTheme.titleMedium,
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              l10n.recordsNoMatchesBody,
                              style: theme.textTheme.bodySmall,
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 16),
                            FilledButton(
                              onPressed: widget.onClearFilters,
                              child: Text(l10n.recordsClearFilters),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }

                return ListView.builder(
                  padding: safeScrollPadding(
                    context,
                    EdgeInsets.fromLTRB(
                      layout.pageHorizontalPadding,
                      4,
                      layout.pageHorizontalPadding,
                      96,
                    ),
                  ),
                  itemCount: groups.length,
                  itemBuilder: (context, groupIndex) {
                    final group = groups[groupIndex];
                    return Padding(
                      padding: EdgeInsets.only(top: groupIndex == 0 ? 4 : 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(left: 4, bottom: 8),
                            child: Text(
                              group.label.toUpperCase(),
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: colors.onSurfaceVariant,
                                letterSpacing: 0.7,
                              ),
                            ),
                          ),
                          SegmentedListGroup(
                            children: [
                              for (final entry in group.entries)
                                _TimelineReportCard(
                                  entry: entry,
                                  hasSearchQuery: widget.filter.query
                                      .trim()
                                      .isNotEmpty,
                                  onTap: () =>
                                      widget.onOpenReport(entry.report.id),
                                ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _DateRangeChoice {
  const _DateRangeChoice.preset(this.preset) : isCustom = false;
  const _DateRangeChoice.custom() : preset = null, isCustom = true;

  final RecordsDateRange? preset;
  final bool isCustom;
}

class _TimelineReportCard extends StatelessWidget {
  const _TimelineReportCard({
    required this.entry,
    required this.hasSearchQuery,
    required this.onTap,
  });

  final RecordTimelineEntry entry;
  final bool hasSearchQuery;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final clinical = context.clinicalColors;
    final layout = context.layoutTokens;

    final report = entry.report;
    final obsCount = entry.observations.isNotEmpty
        ? entry.observations.length
        : report.observationIds.length;
    final obsLabel = l10n.profilesMetricCount(obsCount);
    final previewObs = hasSearchQuery && entry.matchedObservations.isNotEmpty
        ? entry.matchedObservations.first
        : null;

    return InkWell(
      key: ValueKey('report_card_${report.id}'),
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.all(layout.cardPadding),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: colors.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(
                _sourceIcon(
                  report.provenance.sourceType,
                  hasRetainedPdf: entry.hasRetainedPdf,
                ),
                color: colors.primary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          report.title,
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                      if (entry.hasRetainedPdf &&
                          report.provenance.sourceType !=
                              RecordSourceType.labPdf) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: colors.primaryContainer,
                            borderRadius: BorderRadius.circular(
                              layout.chipRadius,
                            ),
                          ),
                          child: Text(
                            l10n.recordsPdfBadge,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: colors.onPrimaryContainer,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    [
                      if (report.provenance.sourceType !=
                          RecordSourceType.labPdf)
                        report.provenance.sourceName,
                      formatShortDate(
                        report.effectiveDateTime,
                        locale: l10n.localeName,
                      ),
                    ].join(' · '),
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: clinical.tonalCard,
                          borderRadius: BorderRadius.circular(
                            layout.chipRadius,
                          ),
                        ),
                        child: Text(
                          _RecordsScreenState._sourceTypeLabel(
                            l10n,
                            report.provenance.sourceType,
                          ),
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                      Text(
                        obsLabel,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: colors.primary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  if (entry.normalCount > 0 || entry.abnormalCount > 0) ...[
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        if (entry.normalCount > 0)
                          ClinicalStatusBadge.normal(
                            colors: clinical,
                            label: l10n.recordsNormalCount(entry.normalCount),
                          ),
                        if (entry.abnormalCount > 0)
                          ClinicalStatusBadge.alert(
                            colors: clinical,
                            label: l10n.recordsOutOfRangeCount(
                              entry.abnormalCount,
                            ),
                          ),
                      ],
                    ),
                  ],
                  if (previewObs != null) ...[
                    const SizedBox(height: 10),
                    _MatchedMetricPreviewStrip(
                      previewObs: previewObs,
                      clinical: clinical,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static IconData _sourceIcon(
    RecordSourceType sourceType, {
    required bool hasRetainedPdf,
  }) {
    return switch (sourceType) {
      RecordSourceType.labPdf =>
        hasRetainedPdf
            ? Icons.picture_as_pdf_outlined
            : Icons.assignment_outlined,
      RecordSourceType.vendorDevice => Icons.monitor_heart_outlined,
      RecordSourceType.healthConnect ||
      RecordSourceType.healthKit => Icons.favorite_outline_rounded,
      RecordSourceType.fhirImport => Icons.folder_shared_outlined,
      RecordSourceType.manual => Icons.edit_note_outlined,
    };
  }
}

class _MatchedMetricPreviewStrip extends StatelessWidget {
  const _MatchedMetricPreviewStrip({
    required this.previewObs,
    required this.clinical,
  });

  final IndexedObservation previewObs;
  final AppClinicalColors clinical;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final rawLabel = previewObs.observation.code.text?.trim();
    final showAlias =
        rawLabel != null &&
        rawLabel.isNotEmpty &&
        rawLabel.toLowerCase() != previewObs.canonicalDisplayName.toLowerCase();
    final valueText = formatIndexedObservationValue(previewObs);
    final abnormal = isAbnormalInterpretation(previewObs.interpretation);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: clinical.tonalCard,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: context.l10n.recordsMatchedPrefix,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: colors.primary,
                    ),
                  ),
                  TextSpan(
                    text: showAlias
                        ? '${previewObs.canonicalDisplayName} ("$rawLabel")'
                        : previewObs.canonicalDisplayName,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurface,
                    ),
                  ),
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          if (abnormal ||
              previewObs.interpretation ==
                  ObservationInterpretation.normal) ...[
            Icon(
              abnormal
                  ? Icons.priority_high_rounded
                  : Icons.check_circle_outline_rounded,
              size: 14,
              color: abnormal ? clinical.alertFg : clinical.normalFg,
            ),
            const SizedBox(width: 3),
          ],
          Text(
            valueText,
            style: theme.textTheme.labelMedium?.copyWith(
              color: abnormal
                  ? clinical.alertFg
                  : (previewObs.interpretation ==
                            ObservationInterpretation.normal
                        ? clinical.normalFg
                        : colors.onSurface),
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
