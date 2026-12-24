import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/app/route_wrappers.dart';
import 'package:phr/core/normalization/loinc_providers.dart';
import 'package:phr/core/normalization/metric_resolver.dart';
import 'package:phr/core/normalization/specimen_tag_policy.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/core/utils/date_formatters.dart';
import 'package:phr/core/widgets/adaptive_layout.dart';
import 'package:phr/core/widgets/clinical_status_badge.dart';
import 'package:phr/features/import/domain/import_review_models.dart';
import 'package:phr/features/import/presentation/import_processing_view.dart';
import 'package:phr/features/import/presentation/observation_check_page.dart';
import 'package:phr/features/import/presentation/observation_editor_sheet.dart';
import 'package:phr/features/import/presentation/observation_review_card.dart';
import 'package:phr/features/import/presentation/pdf_import_controller.dart';
import 'package:phr/features/import/presentation/source_page_inspector_sheet.dart';
import 'package:phr/features/parsing/domain/parsed_report_draft.dart';
import 'package:phr/features/profiles/domain/profile_models.dart';

class PdfImportReviewScreen extends ConsumerStatefulWidget {
  const PdfImportReviewScreen({
    super.key,
    required this.targetProfile,
    this.onClose,
  });

  final ProfileSummary targetProfile;
  final void Function(CommittedReportImport? result)? onClose;

  @override
  ConsumerState<PdfImportReviewScreen> createState() =>
      _PdfImportReviewScreenState();
}

class _PdfImportReviewScreenState extends ConsumerState<PdfImportReviewScreen> {
  final _titleController = TextEditingController();
  final _vendorController = TextEditingController();
  Object? _syncedDraftKey;
  bool _isConfirmingDiscard = false;
  PdfImportController? _importController;
  List<ExtractedObservationDraft>? _cachedTagObservations;
  Object? _cachedTagKnowledgeBase;
  SpecimenTagPolicy? _cachedTagPolicy;

  SpecimenTagPolicy _tagPolicyFor(
    List<ExtractedObservationDraft> observations,
    dynamic knowledgeBase,
  ) {
    if (_cachedTagPolicy == null ||
        !identical(_cachedTagObservations, observations) ||
        !identical(_cachedTagKnowledgeBase, knowledgeBase)) {
      _cachedTagObservations = observations;
      _cachedTagKnowledgeBase = knowledgeBase;
      _cachedTagPolicy = SpecimenTagPolicy(
        observed: [
          for (final obs in observations) (obs.rawLabel, obs.specimen),
        ],
        knowledgeBase: knowledgeBase,
      );
    }
    return _cachedTagPolicy!;
  }

  @override
  void initState() {
    super.initState();
    _importController = ref.read(pdfImportControllerProvider.notifier);
    _importController?.setImportScreenVisible(true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          ref.read(pdfImportControllerProvider).stage == PdfImportStage.idle) {
        unawaited(_startInitialPick());
      }
    });
  }

  @override
  void dispose() {
    _importController?.setImportScreenVisible(false);
    _titleController.dispose();
    _vendorController.dispose();
    super.dispose();
  }

  void _closeScreen([CommittedReportImport? committed]) {
    final onClose = widget.onClose;
    if (onClose != null) {
      onClose(committed);
    } else {
      Navigator.of(context).pop(committed);
    }
  }

  Future<void> _startInitialPick() async {
    final picked = await ref
        .read(pdfImportControllerProvider.notifier)
        .pickAndExtract(targetProfile: widget.targetProfile);
    if (!picked && mounted) {
      _closeScreen();
    }
  }

  Future<void> _pickAnotherPdf() async {
    await ref
        .read(pdfImportControllerProvider.notifier)
        .pickAndExtract(targetProfile: widget.targetProfile);
  }

  void _syncMetadataControllers(PdfImportState state) {
    final draft = state.draft;
    if (draft == null) {
      _syncedDraftKey = null;
      return;
    }
    final key = '${state.fileName ?? ''}:${draft.strategyUsed.wireValue}';
    if (_syncedDraftKey == key) return;
    _syncedDraftKey = key;
    if (_titleController.text != draft.reportTitle) {
      _titleController.text = draft.reportTitle;
    }
    if (_vendorController.text != draft.vendorName) {
      _vendorController.text = draft.vendorName;
    }
  }

  Future<void> _confirmDiscard() async {
    if (_isConfirmingDiscard) return;
    _isConfirmingDiscard = true;
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Discard Import?'),
          content: Text(
            ref.read(pdfImportControllerProvider).savedMatchCount > 0
                ? 'Any extracted results and edits will be discarded. The '
                      'test name matches you chose stay saved.'
                : 'Any extracted results and edits will be discarded. '
                      'Nothing has been saved.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Keep Editing'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Discard'),
            ),
          ],
        ),
      );
      if (confirmed == true && mounted) {
        ref.read(pdfImportControllerProvider.notifier).discard();
        _closeScreen();
      }
    } finally {
      _isConfirmingDiscard = false;
    }
  }

  Future<void> _pickReportDate(DateTime? current) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: current?.toLocal() ?? now,
      firstDate: DateTime(1900),
      lastDate: DateTime(now.year + 1, 12, 31),
    );
    if (picked != null && mounted) {
      ref
          .read(pdfImportControllerProvider.notifier)
          .updateReportDate(
            DateTime.utc(picked.year, picked.month, picked.day),
          );
    }
  }

  Future<void> _openSourceInspector() async {
    final doc = ref.read(pdfImportControllerProvider).document;
    if (doc == null) return;
    await showSourcePageInspectorSheet(
      context,
      document: doc,
      renderPage: (pageNumber) => ref
          .read(pdfImportControllerProvider.notifier)
          .renderSourcePage(pageNumber),
    );
  }

  Future<void> _openCheckPage(ExtractedObservationDraft obs) async {
    final doc = ref.read(pdfImportControllerProvider).document;
    if (doc == null) return;
    await openObservationCheckPage(
      context,
      observationId: obs.id,
      document: doc,
    );
  }

  Future<void> _addObservation(int pageCount) async {
    final input = await showObservationEditorSheet(
      context,
      pageCount: pageCount,
    );
    if (input != null && mounted) {
      ref.read(pdfImportControllerProvider.notifier).addObservation(input);
    }
  }

  void _approveObservation(ExtractedObservationDraft obs) {
    final controller = ref.read(pdfImportControllerProvider.notifier);
    final previous = controller.approveObservation(obs.id);
    if (previous == null) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('Approved ${previous.rawLabel}'),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () => controller.restoreObservation(previous),
          ),
        ),
      );
  }

  Future<void> _acceptMatch(
    ExtractedObservationDraft obs,
    MatchCandidate candidate,
  ) => _finishMatchDecision(
    ref
        .read(pdfImportControllerProvider.notifier)
        .acceptMatch(obs.id, candidate),
  );

  Future<void> _keepSeparate(ExtractedObservationDraft obs) =>
      _finishMatchDecision(
        ref.read(pdfImportControllerProvider.notifier).keepSeparate(obs.id),
      );

  Future<void> _finishMatchDecision(Future<bool> saving) async {
    final messenger = ScaffoldMessenger.of(context);
    final saved = await saving;
    if (saved) {
      if (mounted) unawaited(refreshAfterHealthDataImport(ref));
    } else {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text("Couldn't save the match")),
        );
    }
  }

  void _removeObservation(ExtractedObservationDraft obs) {
    final controller = ref.read(pdfImportControllerProvider.notifier);
    final removed = controller.removeObservation(obs.id);
    if (removed == null) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('Removed ${removed.removed.rawLabel}'),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () {
              controller.insertObservationAt(removed.index, removed.removed);
            },
          ),
        ),
      );
  }

  Future<void> _saveAndClose() async {
    final controller = ref.read(pdfImportControllerProvider.notifier);
    final result = await controller.commit(patientId: widget.targetProfile.id);
    if (!mounted) return;

    result.when(
      success: (committed) {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        _closeScreen(committed);
      },
      failure: (error) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(pdfImportControllerProvider);
    _syncMetadataControllers(state);

    final isReviewing = state.stage == PdfImportStage.reviewing;
    final isProcessingAi = state.stage == PdfImportStage.processingAi;

    return PopScope(
      canPop: !isReviewing,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && isReviewing) {
          unawaited(_confirmDiscard());
        }
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: isProcessingAi
                ? 'Continue in background'
                : 'Cancel import',
            icon: Icon(
              isProcessingAi ? Icons.arrow_back_rounded : Icons.close_rounded,
            ),
            onPressed: isReviewing
                ? _confirmDiscard
                : isProcessingAi
                ? () => _closeScreen()
                : () {
                    ref.read(pdfImportControllerProvider.notifier).discard();
                    _closeScreen();
                  },
          ),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isProcessingAi ? 'Processing Lab Report' : 'Review Lab Report',
              ),
              Text(
                'For ${widget.targetProfile.displayName}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
          actions: [
            if (isProcessingAi)
              TextButton(
                onPressed: _confirmDiscard,
                child: const Text('Cancel'),
              ),
            if (isReviewing && state.document != null)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: TextButton.icon(
                  onPressed: () => _openSourceInspector(),
                  icon: const Icon(Icons.pageview_outlined, size: 18),
                  label: const Text('Source'),
                ),
              ),
          ],
        ),
        bottomNavigationBar: isReviewing
            ? _buildBottomBar(context, state)
            : null,
        body: _buildBody(context, state),
      ),
    );
  }

  Widget _buildBody(BuildContext context, PdfImportState state) {
    switch (state.stage) {
      case PdfImportStage.idle:
      case PdfImportStage.picking:
      case PdfImportStage.extracting:
      case PdfImportStage.saving:
        return _buildProgressState(context, state);
      case PdfImportStage.processingAi:
        return ImportProcessingView(
          fileName: state.fileName,
          draft: state.draft,
          progress: state.processingProgress,
          onContinueInBackground: () => _closeScreen(),
          onSkipAndReview: () =>
              ref.read(pdfImportControllerProvider.notifier).skipAiAndReview(),
        );
      case PdfImportStage.error:
        return _buildErrorState(context, state);
      case PdfImportStage.reviewing:
        return _buildReviewState(context, state);
    }
  }

  Widget _buildProgressState(BuildContext context, PdfImportState state) {
    final theme = Theme.of(context);
    final layout = context.layoutTokens;
    return Center(
      child: Padding(
        padding: EdgeInsets.all(layout.pageHorizontalPadding + 8),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const LoadingIndicator.contained(),
                const SizedBox(height: 18),
                Text(
                  state.statusMessage ?? 'Preparing PDF...',
                  style: theme.textTheme.titleMedium,
                  textAlign: TextAlign.center,
                ),
                if (state.fileName != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    state.fileName!,
                    style: theme.textTheme.bodySmall,
                    textAlign: TextAlign.center,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildErrorState(BuildContext context, PdfImportState state) {
    final theme = Theme.of(context);
    final clinical = context.clinicalColors;
    final layout = context.layoutTokens;

    return Center(
      child: Padding(
        padding: EdgeInsets.all(layout.pageHorizontalPadding + 8),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Icon(
                  Icons.description_outlined,
                  size: 40,
                  color: clinical.alertFg,
                ),
                const SizedBox(height: 12),
                Text(
                  'Unable to Extract Results',
                  style: theme.textTheme.titleLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  state.errorMessage ?? 'Could not read results from this PDF.',
                  style: theme.textTheme.bodyMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: _pickAnotherPdf,
                  child: const Text('Choose Another PDF'),
                ),
                if (state.canStartManualEntry) ...[
                  const SizedBox(height: 10),
                  OutlinedButton(
                    onPressed: () => ref
                        .read(pdfImportControllerProvider.notifier)
                        .startManualEntry(),
                    child: const Text('Enter Results Manually'),
                  ),
                ],
                const SizedBox(height: 6),
                TextButton(
                  onPressed: () {
                    ref.read(pdfImportControllerProvider.notifier).discard();
                    _closeScreen();
                  },
                  child: const Text('Cancel'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildReviewState(BuildContext context, PdfImportState state) {
    final theme = Theme.of(context);
    final layout = context.layoutTokens;
    final draft = state.draft!;
    final controller = ref.read(pdfImportControllerProvider.notifier);
    final pageCount = state.document?.pages.length ?? 1;
    final reviewCount = state.reviewCount;

    final visibleObservations = state.filterLowConfidenceOnly
        ? draft.observations.where(observationNeedsAttention).toList()
        : draft.observations;
    final tagPolicy = _tagPolicyFor(
      draft.observations,
      ref.watch(loincKnowledgeBaseProvider).value,
    );

    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            layout.pageHorizontalPadding,
            8,
            layout.pageHorizontalPadding,
            0,
          ),
          sliver: SliverToBoxAdapter(
            child: ReadableWidthContainer(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildSummaryCard(
                    context,
                    draft: draft,
                    reviewCount: reviewCount,
                    filterLowConfidenceOnly: state.filterLowConfidenceOnly,
                    onToggleFilter: controller.setFilterLowConfidenceOnly,
                  ),
                  if (state.aiRefinementAttempted) ...[
                    const SizedBox(height: 10),
                    _buildAiSummaryStrip(context, state),
                  ],
                  SizedBox(height: layout.sectionSpacing),
                  _buildMetadataCard(
                    context,
                    draft: draft,
                    controller: controller,
                  ),
                  SizedBox(height: layout.sectionSpacing + 4),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Test Results (${draft.observations.length})',
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                      TextButton.icon(
                        onPressed: () => _addObservation(pageCount),
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('Add Result'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ),
        ),
        if (draft.observations.isEmpty)
          SliverPadding(
            padding: EdgeInsets.symmetric(
              horizontal: layout.pageHorizontalPadding,
            ),
            sliver: SliverToBoxAdapter(
              child: ReadableWidthContainer(
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      children: [
                        Text(
                          'No test results yet',
                          style: theme.textTheme.titleMedium,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Tap Add Result above to enter values from your lab report.',
                          style: theme.textTheme.bodySmall,
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          )
        else if (visibleObservations.isEmpty)
          SliverPadding(
            padding: EdgeInsets.symmetric(
              horizontal: layout.pageHorizontalPadding,
            ),
            sliver: SliverToBoxAdapter(
              child: ReadableWidthContainer(
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(
                      'No results left to check. Turn off the filter to view all ${draft.observations.length} results.',
                      style: theme.textTheme.bodyMedium,
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ),
            ),
          )
        else
          SliverPadding(
            padding: EdgeInsets.symmetric(
              horizontal: layout.pageHorizontalPadding,
            ),
            sliver: SliverList.builder(
              itemCount: visibleObservations.length,
              itemBuilder: (context, index) {
                final obs = visibleObservations[index];
                return ReadableWidthContainer(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: ObservationReviewCard(
                      key: ValueKey(obs.id),
                      observation: obs,
                      displayLabel: tagPolicy.label(obs.rawLabel, obs.specimen),
                      showAiProvenance: state.aiRefinementAttempted,
                      interpretation: controller.evaluateInterpretation(obs),
                      onCheck: () => _openCheckPage(obs),
                      onRemove: () => _removeObservation(obs),
                      onApprove: () => _approveObservation(obs),
                      onAcceptMatch: (candidate) =>
                          _acceptMatch(obs, candidate),
                      onKeepSeparate: () => _keepSeparate(obs),
                    ),
                  ),
                );
              },
            ),
          ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            layout.pageHorizontalPadding,
            layout.sectionSpacing,
            layout.pageHorizontalPadding,
            24,
          ),
          sliver: SliverToBoxAdapter(
            child: ReadableWidthContainer(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Card(
                    child: SwitchListTile.adaptive(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 4,
                      ),
                      title: Text(
                        'Keep original PDF',
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        'Save a compressed copy of this PDF with the report',
                        style: theme.textTheme.bodySmall,
                      ),
                      value: state.retainPdf,
                      onChanged: controller.setRetainPdf,
                    ),
                  ),
                  const SizedBox(height: 10),
                  _buildAccuracyDisclaimerStrip(context),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAiSummaryStrip(BuildContext context, PdfImportState state) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final layout = context.layoutTokens;
    final observations = state.draft?.observations ?? const [];

    var verified = 0;
    var refined = 0;
    var added = 0;
    var fastPass = 0;
    for (final obs in observations) {
      switch (obs.aiRefinementStatus) {
        case AiRefinementStatus.aiVerified:
          verified++;
        case AiRefinementStatus.aiRefined:
          refined++;
        case AiRefinementStatus.foundByAi:
          added++;
        case AiRefinementStatus.fastPass:
          fastPass++;
      }
    }
    final parts = <String>[
      if (verified > 0) '$verified Checked by AI',
      if (refined > 0) '$refined AI refined',
      if (added > 0) '$added found by AI',
      if (fastPass > 0) '$fastPass fast pass',
    ];
    final failedPages =
        (state.processingProgress?.failedPages ?? const <int>{}).toList()
          ..sort();
    final message = state.aiRefinementSkipped
        ? 'AI stopped early — showing completed AI checks and fast-pass results.'
        : failedPages.isNotEmpty && parts.isNotEmpty
        ? '${parts.join(' · ')} · AI couldn\'t finish page(s) ${failedPages.join(', ')}'
        : failedPages.isNotEmpty
        ? 'AI couldn\'t finish page(s) ${failedPages.join(', ')} — showing fast-pass results there.'
        : parts.isEmpty
        ? 'AI checked this report.'
        : parts.join(' · ');

    return Container(
      key: const ValueKey('ai_refinement_summary_strip'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: colors.secondaryContainer.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(layout.cardRadius),
      ),
      child: Row(
        children: [
          Icon(
            Icons.auto_awesome_outlined,
            size: 16,
            color: colors.onSecondaryContainer,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSecondaryContainer,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAccuracyDisclaimerStrip(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Container(
      key: const ValueKey('import_accuracy_disclaimer'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(
            Icons.info_outline_rounded,
            size: 16,
            color: colors.onSurfaceVariant,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Automated text extraction and on-device AI can make mistakes — '
              'check every value against your original report before saving.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryCard(
    BuildContext context, {
    required ParsedReportDraft draft,
    required int reviewCount,
    required bool filterLowConfidenceOnly,
    required ValueChanged<bool> onToggleFilter,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final clinical = context.clinicalColors;
    final layout = context.layoutTokens;

    final strategyLabel = switch (draft.strategyUsed) {
      ExtractionStrategy.learnedTemplate => 'Matched saved lab format',
      ExtractionStrategy.localLlm => 'Extracted on this device',
      ExtractionStrategy.byokLlm => 'Extracted with your AI provider',
      ExtractionStrategy.heuristic => 'Extracted automatically',
    };

    return Card(
      child: Padding(
        padding: EdgeInsets.all(layout.cardPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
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
                    strategyLabel,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: colors.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (reviewCount > 0)
                  ClinicalStatusBadge.review(
                    colors: clinical,
                    label: '$reviewCount need check',
                  )
                else if (draft.observations.isNotEmpty)
                  ClinicalStatusBadge.normal(
                    colors: clinical,
                    label: 'Review ${draft.observations.length} results',
                  ),
              ],
            ),
            if (reviewCount > 0 || filterLowConfidenceOnly) ...[
              const SizedBox(height: 10),
              FilterChip(
                label: Text('Needs check ($reviewCount)'),
                selected: filterLowConfidenceOnly,
                onSelected: onToggleFilter,
              ),
            ],
            if (draft.warnings.isNotEmpty) ...[
              const SizedBox(height: 10),
              for (final warning in draft.warnings.take(3))
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text('• $warning', style: theme.textTheme.bodySmall),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildMetadataCard(
    BuildContext context, {
    required ParsedReportDraft draft,
    required PdfImportController controller,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final layout = context.layoutTokens;

    return Card(
      child: Padding(
        padding: EdgeInsets.all(layout.cardPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Report Details', style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
            TextFormField(
              controller: _titleController,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Report Title *'),
              onChanged: controller.updateReportTitle,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _vendorController,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Lab / Source Name'),
              onChanged: controller.updateVendorName,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => _pickReportDate(draft.reportDate),
                    child: Container(
                      constraints: BoxConstraints(
                        minHeight: layout.minTouchTarget,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: colors.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              draft.reportDate != null
                                  ? formatShortDate(draft.reportDate!)
                                  : 'Report Date (Optional)',
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: draft.reportDate != null
                                    ? colors.onSurface
                                    : colors.onSurfaceVariant,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Icon(
                            Icons.calendar_today_outlined,
                            size: 18,
                            color: colors.onSurfaceVariant,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (draft.reportDate != null) ...[
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: 'Clear report date',
                    onPressed: () => controller.updateReportDate(null),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomBar(BuildContext context, PdfImportState state) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final layout = context.layoutTokens;

    return Container(
      color: colors.surfaceContainerLow,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: layout.pageHorizontalPadding,
            vertical: 12,
          ),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _confirmDiscard,
                  child: const Text('Cancel'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: FilledButton(
                  onPressed: state.canSave ? _saveAndClose : null,
                  child: const Text('Confirm & Save'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
