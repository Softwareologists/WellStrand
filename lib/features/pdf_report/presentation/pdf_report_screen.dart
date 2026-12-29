import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/fhir/fhir_provenance.dart' show RecordSourceType;
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/core/l10n/l10n_pdf_strings.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/core/utils/date_formatters.dart';
import 'package:phr/core/utils/formatters.dart';
import 'package:phr/core/widgets/connected_button_group.dart';
import 'package:phr/core/widgets/section_header.dart';
import 'package:phr/core/widgets/status_banner.dart';
import 'package:phr/features/pdf_report/domain/pdf_report_models.dart';
import 'package:phr/features/pdf_report/presentation/pdf_report_controller.dart';
import 'package:phr/core/widgets/adaptive_layout.dart';

class PdfReportScreen extends ConsumerStatefulWidget {
  const PdfReportScreen({
    super.key,
    required this.profileId,
    required this.profileDisplayName,
    this.initialMode = PdfReportMode.latestSnapshot,
    this.initialDateRange = PdfReportDateRange.last12Months,
  });

  final String profileId;
  final String profileDisplayName;
  final PdfReportMode initialMode;
  final PdfReportDateRange initialDateRange;

  @override
  ConsumerState<PdfReportScreen> createState() => _PdfReportScreenState();
}

class _PdfReportScreenState extends ConsumerState<PdfReportScreen> {
  Set<RecordSourceType>? _cachedSourceTypes;
  List<RecordSourceType> _cachedSortedSourceTypes = const [];

  List<RecordSourceType> _sortedSourceTypes(Set<RecordSourceType> types) {
    if (_cachedSourceTypes != types &&
        (_cachedSourceTypes == null ||
            _cachedSourceTypes!.length != types.length ||
            !_cachedSourceTypes!.containsAll(types))) {
      _cachedSourceTypes = Set<RecordSourceType>.of(types);
      _cachedSortedSourceTypes = types.toList()
        ..sort((a, b) => a.index.compareTo(b.index));
    }
    return _cachedSortedSourceTypes;
  }

  PdfReportInitArgs get _args => PdfReportInitArgs(
    profileId: widget.profileId,
    initialMode: widget.initialMode,
    initialDateRange: widget.initialDateRange,
  );

  Future<void> _pickCustomRange(PdfReportController controller) async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: now,
      initialDateRange: DateTimeRange(
        start: now.subtract(const Duration(days: 90)),
        end: now,
      ),
    );
    if (picked == null || !mounted) return;
    controller.setDateRange(
      PdfReportDateRange.custom,
      customStart: picked.start,
      customEnd: picked.end,
    );
  }

  String _modeLabel(AppLocalizations l10n, PdfReportMode mode) =>
      switch (mode) {
        PdfReportMode.latestSnapshot => l10n.pdfReportModeLatestSnapshot,
        PdfReportMode.trendSummary => l10n.pdfReportModeTrendSummary,
      };

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final layout = context.layoutTokens;

    final stateAsync = ref.watch(pdfReportControllerProvider(_args));
    final controller = ref.read(pdfReportControllerProvider(_args).notifier);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.routeDoctorSummaryPdfTitle)),
      body: ReadableWidthContainer(
        child: stateAsync.when(
          loading: () => const Center(child: LoadingIndicator()),
          error: (error, _) => Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    l10n.pdfReportLoadOptionsError('$error'),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: () =>
                        ref.invalidate(pdfReportControllerProvider(_args)),
                    child: Text(l10n.commonRetry),
                  ),
                ],
              ),
            ),
          ),
          data: (ui) {
            final filter = ui.filter;
            final available = ui.availableFilters;
            final report = ui.generatedReport;
            final shareAvailable = ref.watch(pdfSharePortProvider) != null;

            return ListView(
              padding: EdgeInsets.fromLTRB(
                layout.pageHorizontalPadding,
                12,
                layout.pageHorizontalPadding,
                32 + MediaQuery.paddingOf(context).bottom,
              ),
              children: [
                Text(
                  l10n.pdfReportExportingFor(widget.profileDisplayName),
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                Text(l10n.pdfReportSubtitle, style: theme.textTheme.bodySmall),
                const SizedBox(height: 16),
                SectionHeader(title: l10n.pdfReportFormatSection),
                ConnectedButtonGroup<PdfReportMode>(
                  key: const ValueKey('pdf_report_mode_segmented'),
                  enabled: !ui.isGenerating,
                  options: [
                    for (final mode in PdfReportMode.values)
                      ConnectedButtonOption<PdfReportMode>(
                        value: mode,
                        label: _modeLabel(l10n, mode),
                      ),
                  ],
                  selected: filter.mode,
                  onSelected: controller.setMode,
                ),
                const SizedBox(height: 18),
                SectionHeader(title: l10n.pdfReportDateRangeSection),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final range in PdfReportDateRange.values)
                      ChoiceChip(
                        label: Text(_rangeChipLabel(l10n, range, filter)),
                        selected: filter.dateRange == range,
                        onSelected: ui.isGenerating
                            ? null
                            : (_) {
                                if (range == PdfReportDateRange.custom) {
                                  _pickCustomRange(controller);
                                } else {
                                  controller.setDateRange(range);
                                }
                              },
                      ),
                  ],
                ),
                if (available.sourceTypes.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  SectionHeader(title: l10n.pdfReportIncludedSourcesSection),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final sourceType in _sortedSourceTypes(
                        available.sourceTypes,
                      ))
                        FilterChip(
                          key: ValueKey(
                            'pdf_source_chip_${sourceType.wireValue}',
                          ),
                          label: Text(sourceType.pluralLabel),
                          selected:
                              filter.includedSourceTypes.isEmpty ||
                              filter.includedSourceTypes.contains(sourceType),
                          onSelected: ui.isGenerating
                              ? null
                              : (_) => controller.toggleSourceType(sourceType),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 14),
                Card(
                  child: SwitchListTile.adaptive(
                    key: const ValueKey('pdf_out_of_range_switch'),
                    title: Text(l10n.pdfReportOutOfRangeOnlyTitle),
                    subtitle: Text(l10n.pdfReportOutOfRangeOnlySubtitle),
                    value: filter.includeOutOfRangeOnly,
                    onChanged: ui.isGenerating
                        ? null
                        : controller.setOutOfRangeOnly,
                  ),
                ),
                if (available.metrics.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      SectionHeader(
                        title: filter.includedCanonicalCodes.isEmpty
                            ? l10n.pdfReportMetricsAll(available.metrics.length)
                            : l10n.pdfReportMetricsSelected(
                                filter.includedCanonicalCodes.length,
                              ),
                      ),
                      if (filter.includedCanonicalCodes.isNotEmpty)
                        TextButton(
                          onPressed: ui.isGenerating
                              ? null
                              : controller.clearMetricSelection,
                          child: Text(l10n.pdfReportSelectAll),
                        ),
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final metric in available.metrics)
                        FilterChip(
                          key: ValueKey(
                            'pdf_metric_chip_${metric.canonicalCode}',
                          ),
                          label: Text(metric.displayName),
                          selected:
                              filter.includedCanonicalCodes.isEmpty ||
                              filter.includedCanonicalCodes.contains(
                                metric.canonicalCode,
                              ),
                          onSelected: ui.isGenerating
                              ? null
                              : (_) => controller.toggleCanonicalCode(
                                  metric.canonicalCode,
                                ),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 20),
                FilledButton.icon(
                  key: const ValueKey('pdf_generate_button'),
                  onPressed: ui.isGenerating
                      ? null
                      : () => controller.generate(
                          strings: pdfReportStringsFromL10n(l10n),
                          l10n: l10n,
                        ),
                  icon: ui.isGenerating
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.picture_as_pdf_outlined),
                  label: Text(
                    ui.isGenerating
                        ? l10n.pdfReportGenerating
                        : l10n.pdfReportGenerateButton,
                  ),
                ),
                if (ui.statusMessage != null) ...[
                  const SizedBox(height: 12),
                  StatusBanner(
                    key: const ValueKey('pdf_status_banner'),
                    message: ui.statusMessage!,
                    isError: ui.statusIsError,
                  ),
                ],
                if (report != null) ...[
                  const SizedBox(height: 16),
                  Card(
                    key: const ValueKey('pdf_generated_summary_card'),
                    child: Padding(
                      padding: EdgeInsets.all(layout.cardPadding),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.description_outlined,
                                color: colors.primary,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      report.fileName,
                                      style: theme.textTheme.titleSmall,
                                    ),
                                    Text(
                                      l10n.pdfReportSummaryLine(
                                        l10n.pdfReportPageCount(
                                          report.pageCount,
                                        ),
                                        formatByteSize(report.bytes.length),
                                        l10n.profilesMetricCount(
                                          report.data.totalMetricCount,
                                        ),
                                        l10n.recordsSourceCount(
                                          report.data.sources.length,
                                        ),
                                      ),
                                      style: theme.textTheme.bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton.icon(
                                  key: const ValueKey('pdf_save_button'),
                                  onPressed: !shareAvailable || ui.isSharing
                                      ? null
                                      : () => controller.savePdf(l10n: l10n),
                                  icon: const Icon(Icons.save_alt_rounded),
                                  label: Text(l10n.pdfReportSaveButton),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: FilledButton.icon(
                                  key: const ValueKey('pdf_share_button'),
                                  onPressed: !shareAvailable || ui.isSharing
                                      ? null
                                      : () => controller.sharePdf(l10n: l10n),
                                  icon: Icon(
                                    defaultTargetPlatform == TargetPlatform.iOS
                                        ? Icons.ios_share_rounded
                                        : Icons.share_rounded,
                                  ),
                                  label: Text(l10n.pdfReportShareButton),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  static String _rangeChipLabel(
    AppLocalizations l10n,
    PdfReportDateRange range,
    PdfReportFilter filter,
  ) {
    if (range != PdfReportDateRange.custom ||
        filter.dateRange != PdfReportDateRange.custom ||
        filter.customStart == null ||
        filter.customEnd == null) {
      return switch (range) {
        PdfReportDateRange.last30Days => l10n.pdfReportRangeLast30Days,
        PdfReportDateRange.last90Days => l10n.pdfReportRangeLast90Days,
        PdfReportDateRange.last12Months => l10n.pdfReportRangeLast12Months,
        PdfReportDateRange.allTime => l10n.pdfReportRangeAllTime,
        PdfReportDateRange.custom => l10n.pdfReportRangeCustom,
      };
    }
    return l10n.pdfReportRangeCustomFormatted(
      formatIsoDate(filter.customStart!),
      formatIsoDate(filter.customEnd!),
    );
  }
}
