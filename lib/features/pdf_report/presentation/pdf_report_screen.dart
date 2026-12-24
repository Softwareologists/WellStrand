import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/fhir/fhir_provenance.dart' show RecordSourceType;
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final layout = context.layoutTokens;

    final stateAsync = ref.watch(pdfReportControllerProvider(_args));
    final controller = ref.read(pdfReportControllerProvider(_args).notifier);

    return Scaffold(
      appBar: AppBar(title: const Text('Doctor Summary PDF')),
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
                    'Unable to load report options: $error',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: () =>
                        ref.invalidate(pdfReportControllerProvider(_args)),
                    child: const Text('Retry'),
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
                  'Exporting for ${widget.profileDisplayName}',
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  'Combines lab PDFs, medical devices, and health platform vitals with normalized units and full provenance.',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 16),
                const SectionHeader(title: 'Report Format'),
                ConnectedButtonGroup<PdfReportMode>(
                  key: const ValueKey('pdf_report_mode_segmented'),
                  enabled: !ui.isGenerating,
                  options: [
                    for (final mode in PdfReportMode.values)
                      ConnectedButtonOption<PdfReportMode>(
                        value: mode,
                        label: mode.label,
                      ),
                  ],
                  selected: filter.mode,
                  onSelected: controller.setMode,
                ),
                const SizedBox(height: 18),
                const SectionHeader(title: 'Date Range'),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final range in PdfReportDateRange.values)
                      ChoiceChip(
                        label: Text(_rangeChipLabel(range, filter)),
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
                  const SectionHeader(title: 'Included Sources'),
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
                    title: const Text('Out-of-range metrics only'),
                    subtitle: const Text(
                      'Focus the report on flagged or abnormal findings',
                    ),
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
                            ? 'Metrics (All ${available.metrics.length})'
                            : 'Metrics (${filter.includedCanonicalCodes.length} selected)',
                      ),
                      if (filter.includedCanonicalCodes.isNotEmpty)
                        TextButton(
                          onPressed: ui.isGenerating
                              ? null
                              : controller.clearMetricSelection,
                          child: const Text('Select all'),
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
                  onPressed: ui.isGenerating ? null : controller.generate,
                  icon: ui.isGenerating
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.picture_as_pdf_outlined),
                  label: Text(
                    ui.isGenerating ? 'Generating...' : 'Generate PDF',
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
                                      '${_plural(report.pageCount, 'page')} · '
                                      '${formatByteSize(report.bytes.length)} · '
                                      '${_plural(report.data.totalMetricCount, 'metric')} · '
                                      '${_plural(report.data.sources.length, 'source')}',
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
                                      : controller.savePdf,
                                  icon: const Icon(Icons.save_alt_rounded),
                                  label: const Text('Save PDF'),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: FilledButton.icon(
                                  key: const ValueKey('pdf_share_button'),
                                  onPressed: !shareAvailable || ui.isSharing
                                      ? null
                                      : controller.sharePdf,
                                  icon: Icon(
                                    defaultTargetPlatform == TargetPlatform.iOS
                                        ? Icons.ios_share_rounded
                                        : Icons.share_rounded,
                                  ),
                                  label: const Text('Share PDF'),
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
    PdfReportDateRange range,
    PdfReportFilter filter,
  ) {
    if (range != PdfReportDateRange.custom ||
        filter.dateRange != PdfReportDateRange.custom ||
        filter.customStart == null ||
        filter.customEnd == null) {
      return range.label;
    }
    return 'Custom (${formatIsoDate(filter.customStart!)} - '
        '${formatIsoDate(filter.customEnd!)})';
  }

  static String _plural(int count, String singular) =>
      count == 1 ? '1 $singular' : '$count ${singular}s';
}
