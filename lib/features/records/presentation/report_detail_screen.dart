import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/brand.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/fhir/fhir_record_repository.dart';
import 'package:phr/core/normalization/unit_preferences_providers.dart';
import 'package:phr/core/utils/date_formatters.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/core/widgets/adaptive_layout.dart';
import 'package:phr/features/records/domain/records_models.dart';
import 'package:phr/features/records/domain/records_service.dart';
import 'package:phr/features/records/domain/report_deletion_service.dart';
import 'package:phr/features/records/presentation/records_controller.dart';
import 'package:phr/features/records/presentation/report_edit_screen.dart';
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
    this.onReportUpdated,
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
  final Future<void> Function()? onReportUpdated;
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
        SnackBar(
          content: Text(previewResult.error.localizedMessage(context.l10n)),
        ),
      );
      return;
    }
    final preview = (previewResult as Success<ReportDeletionPreview>).value;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final l10n = dialogContext.l10n;
        final baseBody = l10n.recordsDeleteReportBody(
          preview.title,
          formatShortDate(preview.reportDate, locale: l10n.localeName),
          l10n.recordsResultCount(preview.resultCount),
        );
        final body = preview.platformCopies > 0
            ? '$baseBody ${l10n.recordsDeleteReportPlatformSuffix(preview.platformCopies, Brand.name, preview.platformName)}'
            : baseBody;
        return AlertDialog(
          title: Text(l10n.recordsDeleteReportTitle),
          content: Text(body),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(l10n.commonCancel),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(dialogContext).colorScheme.error,
                foregroundColor: Theme.of(dialogContext).colorScheme.onError,
              ),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(l10n.commonDelete),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;

    final fallbackErrorLabel = context.l10n.recordsLoadError('');
    setState(() => _deleting = true);
    final deleted = await service.delete(
      profileId: widget.profileId,
      reportId: widget.reportId,
    );
    if (deleted is Failure<ReportDeletionOutcome>) {
      final errorMessage = mounted
          ? deleted.error.localizedMessage(context.l10n)
          : (deleted.error.message.isNotEmpty
                ? deleted.error.message
                : fallbackErrorLabel);
      if (mounted) setState(() => _deleting = false);
      messenger.showSnackBar(SnackBar(content: Text(errorMessage)));
      return;
    }
    final outcome = (deleted as Success<ReportDeletionOutcome>).value;
    final deletedMessage = mounted
        ? (outcome.platformCopiesQueued > 0
              ? context.l10n.recordsReportDeletedWithPlatform(
                  outcome.platformCopiesQueued,
                  Brand.name,
                  preview.platformName,
                )
              : context.l10n.recordsReportDeleted)
        : null;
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
      if (deletedMessage != null) {
        messenger.showSnackBar(SnackBar(content: Text(deletedMessage)));
      }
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

  Future<void> _openEditor(
    ReportDetailData detail,
    RecordsService service,
  ) async {
    if (_busy) return;
    final messenger = ScaffoldMessenger.of(context);
    final updatedMessage = context.l10n.recordsReportUpdated;
    final args = (profileId: widget.profileId, reportId: widget.reportId);
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) =>
            ReportEditScreen(initialDetail: detail, recordsService: service),
      ),
    );
    if (saved != true || !mounted) return;
    await widget.onReportUpdated?.call();
    ref.invalidate(reportDetailProvider(args));
    if (mounted) {
      messenger.showSnackBar(SnackBar(content: Text(updatedMessage)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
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
              Text(l10n.routeReportDetailTitle),
              if (widget.profileDisplayName != null)
                Text(
                  widget.profileDisplayName!,
                  style: theme.textTheme.bodySmall,
                ),
            ],
          ),
          actions: [
            if (!_busy && detailAsync.value != null) ...[
              IconButton(
                key: const ValueKey('report_detail_edit'),
                tooltip: l10n.recordsEditReportTooltip,
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => _openEditor(detailAsync.value!, service),
              ),
              PopupMenuButton<void>(
                key: const ValueKey('report_detail_menu'),
                itemBuilder: (context) => [
                  PopupMenuItem<void>(
                    key: const ValueKey('report_detail_delete'),
                    onTap: _confirmAndDelete,
                    child: Text(l10n.recordsDeleteReportMenu),
                  ),
                ],
              ),
            ],
          ],
        ),
        body: _deleting
            ? const Center(child: LoadingIndicator())
            : detailAsync.when(
                loading: () => const Center(child: LoadingIndicator()),
                error: (error, _) {
                  final message = error is AppFailure
                      ? error.localizedMessage(l10n)
                      : l10n.recordsLoadReportError('$error');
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
                              child: Text(l10n.commonRetry),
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
                                l10n.recordsReportNotFound,
                                style: theme.textTheme.titleMedium,
                              ),
                              const SizedBox(height: 12),
                              OutlinedButton(
                                onPressed: widget.onClose != null
                                    ? widget.onClose!
                                    : () => Navigator.of(context).maybePop(),
                                child: Text(l10n.recordsBack),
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
                                      label: l10n.recordsFilterAllCount(
                                        detail.observations.length,
                                      ),
                                      selected:
                                          _filter == ReportDetailFilter.all,
                                      onSelected: () => setState(
                                        () => _filter = ReportDetailFilter.all,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    _DetailFilterChip(
                                      label: l10n.recordsFilterOutOfRangeCount(
                                        detail.abnormalCount,
                                      ),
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
                                      label: l10n.recordsFilterNormalCount(
                                        detail.normalCount,
                                      ),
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
                                  l10n.recordsFilterNoResults,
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
              '${report.provenance.sourceName} · ${formatShortDate(report.effectiveDateTime, locale: context.l10n.localeName)}',
              style: theme.textTheme.bodySmall?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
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

    final l10n = context.l10n;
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
            Expanded(child: Text(l10n.recordsViewOriginalPdf)),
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
                  l10n.recordsOriginalPdfNotKeptTitle,
                  style: theme.textTheme.labelLarge,
                ),
                const SizedBox(height: 2),
                Text(
                  l10n.recordsOriginalPdfNotKeptSubtitle,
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
