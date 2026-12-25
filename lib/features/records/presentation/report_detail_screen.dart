import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/brand.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/fhir/fhir_record_repository.dart';
import 'package:phr/core/normalization/unit_preferences_providers.dart';
import 'package:phr/core/utils/date_formatters.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/core/widgets/adaptive_layout.dart';
import 'package:phr/core/widgets/clinical_status_badge.dart';
import 'package:phr/features/records/domain/records_models.dart';
import 'package:phr/features/records/domain/records_service.dart';
import 'package:phr/features/records/domain/report_deletion_service.dart';
import 'package:phr/features/records/presentation/records_controller.dart';
import 'package:phr/features/records/presentation/retained_pdf_viewer_sheet.dart';
import 'package:phr/features/records/presentation/widgets/report_detail_panel_card.dart';

class ReportDetailScreen extends ConsumerStatefulWidget {
  const ReportDetailScreen({
    super.key,
    required this.profileId,
    required this.reportId,
    this.profileDisplayName,
    this.explanationSection,
    this.contextCards,
    this.onOpenResult,
    this.onReportDeleted,
    this.onClose,
  });

  final String profileId;
  final String reportId;
  final String? profileDisplayName;
  final Widget? explanationSection;
  final Widget Function(ReportDetailData detail)? contextCards;
  final void Function(BuildContext context, IndexedObservation item)?
  onOpenResult;
  final Future<void> Function()? onReportDeleted;
  final VoidCallback? onClose;

  @override
  ConsumerState<ReportDetailScreen> createState() => _ReportDetailScreenState();
}

class _ReportDetailScreenState extends ConsumerState<ReportDetailScreen> {
  ReportDetailFilter _filter = ReportDetailFilter.all;
  final Set<String> _collapsedPanels = <String>{};
  final Set<String> _expandedObservationIds = <String>{};
  bool _busy = false;
  bool _deleting = false;
  List<ReportObservationPanel>? _cachedPanelsInput;
  ReportDetailFilter? _cachedFilterInput;
  List<ReportObservationPanel> _cachedFilteredPanels = const [];

  List<ReportObservationPanel> _filterPanels(
    RecordsService service,
    List<ReportObservationPanel> panels,
    ReportDetailFilter filter,
  ) {
    if (!identical(_cachedPanelsInput, panels) ||
        _cachedFilterInput != filter) {
      _cachedPanelsInput = panels;
      _cachedFilterInput = filter;
      _cachedFilteredPanels = service.filterPanels(panels, filter);
    }
    return _cachedFilteredPanels;
  }

  /// Runs one delete flow at a time; a second tap while one runs is ignored.
  Future<void> _confirmAndDelete() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await _runDelete();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Confirms with the user, deletes the report, refreshes the screens that
  /// show records, and returns to the previous screen.
  Future<void> _runDelete() async {
    final service = ref.read(reportDeletionServiceProvider);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final previewResult = await service.preview(
      profileId: widget.profileId,
      reportId: widget.reportId,
    );
    if (!mounted) return;
    if (previewResult is Failure<ReportDeletionPreview>) {
      messenger.showSnackBar(
        SnackBar(content: Text(previewResult.error.message)),
      );
      return;
    }
    final preview = (previewResult as Success<ReportDeletionPreview>).value;
    final results = preview.resultCount == 1
        ? '1 result'
        : '${preview.resultCount} results';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete report?'),
        content: Text(
          'Permanently delete ${preview.title} from '
          '${formatShortDate(preview.reportDate)} and its $results? '
          'This cannot be undone.'
          '${preview.platformCopies > 0 ? ' ${Brand.name} will also remove the copies it saved to ${preview.platformName}.' : ''}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _deleting = true);
    final deleted = await service.delete(
      profileId: widget.profileId,
      reportId: widget.reportId,
    );
    if (deleted is Failure<ReportDeletionOutcome>) {
      if (mounted) setState(() => _deleting = false);
      messenger.showSnackBar(SnackBar(content: Text(deleted.error.message)));
      return;
    }
    final outcome = (deleted as Success<ReportDeletionOutcome>).value;
    try {
      await widget.onReportDeleted?.call();
    } finally {
      if (mounted) {
        final close = widget.onClose;
        if (close != null) {
          close();
        } else {
          navigator.pop();
        }
      }
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            outcome.platformCopiesQueued > 0
                ? 'Report deleted. ${Brand.name} will remove its '
                      '${preview.platformName} copies at the next sync.'
                : 'Report deleted.',
          ),
        ),
      );
    }
  }

  void _togglePanel(String panelName) {
    setState(() {
      if (!_collapsedPanels.remove(panelName)) {
        _collapsedPanels.add(panelName);
      }
    });
  }

  void _toggleObservation(String obsId) {
    setState(() {
      if (!_expandedObservationIds.remove(obsId)) {
        _expandedObservationIds.add(obsId);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final clinical = context.clinicalColors;
    final layout = context.layoutTokens;

    final safeInsets = MediaQuery.paddingOf(context);
    final args = (profileId: widget.profileId, reportId: widget.reportId);
    final detailAsync = ref.watch(reportDetailProvider(args));
    final service = ref.watch(recordsServiceProvider);
    final unitPreferences = ref.watch(effectiveUnitPreferencesProvider);
    final formatter = ref.watch(metricDisplayFormatterProvider);

    return PopScope(
      canPop: !_deleting && widget.onClose == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_deleting) {
          widget.onClose?.call();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: widget.onClose == null,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Report Detail'),
              if (widget.profileDisplayName != null)
                Text(
                  widget.profileDisplayName!,
                  style: theme.textTheme.bodySmall,
                ),
            ],
          ),
          actions: [
            if (!_busy && detailAsync.value != null)
              PopupMenuButton<void>(
                key: const ValueKey('report_detail_menu'),
                itemBuilder: (context) => [
                  PopupMenuItem<void>(
                    key: const ValueKey('report_detail_delete'),
                    onTap: _confirmAndDelete,
                    child: const Text('Delete report'),
                  ),
                ],
              ),
          ],
        ),
        body: _deleting
            ? const Center(child: LoadingIndicator())
            : detailAsync.when(
                loading: () => const Center(child: LoadingIndicator()),
                error: (error, _) {
                  final message = error is AppFailure
                      ? error.message
                      : 'Unable to load report: $error';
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
                              onPressed: () =>
                                  ref.invalidate(reportDetailProvider(args)),
                              child: const Text('Retry'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
                data: (detail) {
                  if (detail == null) {
                    return SafeArea(
                      top: false,
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.assignment_late_outlined,
                                size: 44,
                                color: colors.onSurfaceVariant,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                'Report not found',
                                style: theme.textTheme.titleMedium,
                              ),
                              const SizedBox(height: 12),
                              OutlinedButton(
                                onPressed: widget.onClose != null
                                    ? widget.onClose!
                                    : () => Navigator.of(context).maybePop(),
                                child: const Text('Back'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }

                  final filteredPanels = _filterPanels(
                    service,
                    detail.panels,
                    _filter,
                  );

                  return CustomScrollView(
                    slivers: [
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(
                          layout.pageHorizontalPadding + safeInsets.left,
                          8,
                          layout.pageHorizontalPadding + safeInsets.right,
                          layout.sectionSpacing,
                        ),
                        sliver: SliverToBoxAdapter(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _ReportSummaryHeaderCard(detail: detail),
                              SizedBox(height: layout.sectionSpacing),
                              ?widget.explanationSection,
                              if (detail.hasRetainedPdf ||
                                  detail.isDiscardedLabPdf) ...[
                                SizedBox(height: layout.sectionSpacing),
                                _AttachmentBanner(
                                  detail: detail,
                                  onViewPdf: () => showRetainedPdfViewerSheet(
                                    context,
                                    report: detail.report,
                                    recordsService: service,
                                  ),
                                ),
                              ],
                              ?widget.contextCards?.call(detail),
                              SizedBox(height: layout.sectionSpacing),
                              SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: Row(
                                  children: [
                                    _DetailFilterChip(
                                      label:
                                          'All (${detail.observations.length})',
                                      selected:
                                          _filter == ReportDetailFilter.all,
                                      onSelected: () => setState(
                                        () => _filter = ReportDetailFilter.all,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    _DetailFilterChip(
                                      label:
                                          'Out of Range (${detail.abnormalCount})',
                                      selected:
                                          _filter ==
                                          ReportDetailFilter.outOfRange,
                                      onSelected: () => setState(
                                        () => _filter =
                                            ReportDetailFilter.outOfRange,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    _DetailFilterChip(
                                      label: 'Normal (${detail.normalCount})',
                                      selected:
                                          _filter == ReportDetailFilter.normal,
                                      onSelected: () => setState(
                                        () =>
                                            _filter = ReportDetailFilter.normal,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (filteredPanels.isEmpty)
                        SliverPadding(
                          padding: safeScrollPadding(
                            context,
                            EdgeInsets.fromLTRB(
                              layout.pageHorizontalPadding,
                              0,
                              layout.pageHorizontalPadding,
                              32,
                            ),
                          ),
                          sliver: SliverToBoxAdapter(
                            child: Card(
                              child: Padding(
                                padding: const EdgeInsets.all(20),
                                child: Text(
                                  'No results match the selected filter.',
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: colors.onSurfaceVariant,
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            ),
                          ),
                        )
                      else
                        SliverPadding(
                          padding: safeScrollPadding(
                            context,
                            EdgeInsets.fromLTRB(
                              layout.pageHorizontalPadding,
                              0,
                              layout.pageHorizontalPadding,
                              32,
                            ),
                          ),
                          sliver: SliverList.builder(
                            itemCount: filteredPanels.length,
                            itemBuilder: (context, i) => Padding(
                              padding: EdgeInsets.only(
                                top: i > 0 ? layout.sectionSpacing : 0,
                              ),
                              child: ReportDetailPanelCard(
                                panel: filteredPanels[i],
                                detail: detail,
                                collapsed: _collapsedPanels.contains(
                                  filteredPanels[i].panelName,
                                ),
                                expandedObservationIds: _expandedObservationIds,
                                clinical: clinical,
                                unitPreferences: unitPreferences,
                                formatter: formatter,
                                onTogglePanel: () =>
                                    _togglePanel(filteredPanels[i].panelName),
                                onToggleObservation: _toggleObservation,
                                onOpenResult: (item) =>
                                    widget.onOpenResult?.call(context, item),
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
      ),
    );
  }
}

class _ReportSummaryHeaderCard extends StatelessWidget {
  const _ReportSummaryHeaderCard({required this.detail});

  final ReportDetailData detail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final clinical = context.clinicalColors;
    final layout = context.layoutTokens;
    final report = detail.report;

    return Card(
      child: Padding(
        padding: EdgeInsets.all(layout.cardPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(report.title, style: theme.textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              '${report.provenance.sourceName} · ${formatShortDate(report.effectiveDateTime)}',
              style: theme.textTheme.bodySmall?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: clinical.tonalCard,
                    borderRadius: BorderRadius.circular(layout.chipRadius),
                  ),
                  child: Text(
                    recordSourceTypeLabel(report.provenance.sourceType),
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
                if (detail.normalCount > 0)
                  ClinicalStatusBadge.normal(
                    colors: clinical,
                    label: '${detail.normalCount} Normal',
                  ),
                if (detail.abnormalCount > 0)
                  ClinicalStatusBadge.alert(
                    colors: clinical,
                    label: '${detail.abnormalCount} Out of Range',
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _AttachmentBanner extends StatelessWidget {
  const _AttachmentBanner({required this.detail, required this.onViewPdf});

  final ReportDetailData detail;
  final VoidCallback onViewPdf;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final clinical = context.clinicalColors;

    if (detail.hasRetainedPdf) {
      final meta = detail.attachmentMeta;
      final sizeLabel = meta != null
          ? formatAttachmentSize(meta.originalSizeBytes)
          : null;
      return FilledButton(
        key: const ValueKey('view_original_pdf_button'),
        onPressed: onViewPdf,
        child: Row(
          children: [
            const Icon(Icons.picture_as_pdf_outlined, size: 20),
            const SizedBox(width: 10),
            const Expanded(child: Text('View Original PDF')),
            if (sizeLabel != null)
              Text(
                sizeLabel,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: clinical.primaryActionFg.withValues(alpha: 0.9),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
          ],
        ),
      );
    }

    return Container(
      key: const ValueKey('discarded_pdf_notice'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.info_outline_rounded,
            size: 18,
            color: colors.onSurfaceVariant,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Original PDF not kept',
                  style: theme.textTheme.labelLarge,
                ),
                const SizedBox(height: 2),
                Text(
                  'Extracted results remain stored in structured FHIR format.',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DetailFilterChip extends StatelessWidget {
  const _DetailFilterChip({
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  final String label;
  final bool selected;
  final VoidCallback onSelected;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onSelected(),
    );
  }
}
