import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/app/route_wrappers.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/core/normalization/loinc_providers.dart';
import 'package:phr/core/normalization/metric_resolver.dart';
import 'package:phr/core/normalization/specimen_tag_policy.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/core/utils/date_formatters.dart';
import 'package:phr/core/widgets/adaptive_layout.dart';
import 'package:phr/features/import/domain/import_review_models.dart';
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
  // Holds route focus across pushed pages/sheets so popping back does not
  // refocus an off-screen metadata field and jump-scroll to the top.
  final _bodyFocusNode = FocusNode(skipTraversal: true);
  Object? _syncedDraftKey;
  bool _isConfirmingDiscard = false;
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
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          ref.read(pdfImportControllerProvider).stage == PdfImportStage.idle) {
        unawaited(_startInitialPick());
      }
    });
  }

  @override
  void dispose() {
    _bodyFocusNode.dispose();
    _titleController.dispose();
    _vendorController.dispose();
    super.dispose();
  }

  void _clearTextFieldFocus() {
    _bodyFocusNode.requestFocus();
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
    _clearTextFieldFocus();
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) {
          final l10n = dialogContext.l10n;
          return AlertDialog(
            title: Text(l10n.importDiscardTitle),
            content: Text(
              ref.read(pdfImportControllerProvider).savedMatchCount > 0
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
      if (confirmed == true && mounted) {
        ref.read(pdfImportControllerProvider.notifier).discard();
        _closeScreen();
      }
    } finally {
      _isConfirmingDiscard = false;
    }
  }

  Future<void> _pickReportDate(DateTime? current) async {
    _clearTextFieldFocus();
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
    _clearTextFieldFocus();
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
    _clearTextFieldFocus();
    await openObservationCheckPage(
      context,
      observationId: obs.id,
      document: doc,
    );
  }

  Future<void> _addObservation(int pageCount) async {
    _clearTextFieldFocus();
    final input = await showObservationEditorSheet(
      context,
      pageCount: pageCount,
    );
    if (input != null && mounted) {
      ref.read(pdfImportControllerProvider.notifier).addObservation(input);
    }
  }

  void _approveObservation(ExtractedObservationDraft obs) {
    ref.read(pdfImportControllerProvider.notifier).approveObservation(obs.id);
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
    final errorText = context.l10n.importSaveMatchError;
    final saved = await saving;
    if (saved) {
      if (mounted) unawaited(refreshAfterHealthDataImport(ref));
    } else {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(errorText)));
    }
  }

  void _removeObservation(ExtractedObservationDraft obs) {
    ref
        .read(pdfImportControllerProvider.notifier)
        .markObservationForDeletion(obs.id);
  }

  void _undoObservation(ExtractedObservationDraft obs) {
    ref
        .read(pdfImportControllerProvider.notifier)
        .undoObservationChange(obs.id);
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
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.localizedMessage(context.l10n))),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(pdfImportControllerProvider);
    _syncMetadataControllers(state);

    final isReviewing = state.stage == PdfImportStage.reviewing;

    return PopScope(
      canPop: !isReviewing,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && isReviewing) {
          unawaited(_confirmDiscard());
        }
      },
      child: Focus(
        focusNode: _bodyFocusNode,
        skipTraversal: true,
        child: Scaffold(
          appBar: AppBar(
            leading: IconButton(
              tooltip: context.l10n.importCancelTooltip,
              icon: const Icon(Icons.close_rounded),
              onPressed: isReviewing
                  ? _confirmDiscard
                  : () {
                      ref.read(pdfImportControllerProvider.notifier).discard();
                      _closeScreen();
                    },
            ),
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(context.l10n.importReviewTitle),
                Text(
                  context.l10n.importReviewForProfile(
                    widget.targetProfile.displayName,
                  ),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
            actions: [
              if (isReviewing && state.document != null)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: TextButton.icon(
                    onPressed: () => _openSourceInspector(),
                    icon: const Icon(Icons.pageview_outlined, size: 18),
                    label: Text(context.l10n.importSourceAction),
                  ),
                ),
            ],
          ),
          bottomNavigationBar: isReviewing
              ? _buildBottomBar(context, state)
              : null,
          body: _buildBody(context, state),
        ),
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
                  state.statusMessage ?? context.l10n.importPreparingPdf,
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
                  context.l10n.importUnableToExtractTitle,
                  style: theme.textTheme.titleLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  state.error?.localizedMessage(context.l10n) ??
                      state.errorMessage ??
                      context.l10n.importCouldNotReadPdf,
                  style: theme.textTheme.bodyMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: _pickAnotherPdf,
                  child: Text(context.l10n.importChooseAnotherPdf),
                ),
                if (state.canStartManualEntry) ...[
                  const SizedBox(height: 10),
                  OutlinedButton(
                    onPressed: () => ref
                        .read(pdfImportControllerProvider.notifier)
                        .startManualEntry(),
                    child: Text(context.l10n.importEnterManually),
                  ),
                ],
                const SizedBox(height: 6),
                TextButton(
                  onPressed: () {
                    ref.read(pdfImportControllerProvider.notifier).discard();
                    _closeScreen();
                  },
                  child: Text(context.l10n.commonCancel),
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
    final tagPolicy = _tagPolicyFor(
      draft.observations,
      ref.watch(loincKnowledgeBaseProvider).value,
    );

    return CustomScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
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
                  if (draft.warnings.isNotEmpty) ...[
                    _buildWarningsStrip(context, draft.warnings),
                    SizedBox(height: layout.sectionSpacing),
                  ],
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
                          context.l10n.importTestResultsHeader(
                            state.activeObservationCount,
                          ),
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                      TextButton.icon(
                        onPressed: () => _addObservation(pageCount),
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: Text(context.l10n.importAddResult),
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
                          context.l10n.importNoResultsYetTitle,
                          style: theme.textTheme.titleMedium,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          context.l10n.importNoResultsYetSubtitle,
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
        else
          SliverPadding(
            padding: EdgeInsets.symmetric(
              horizontal: layout.pageHorizontalPadding,
            ),
            sliver: SliverList.builder(
              itemCount: draft.observations.length,
              itemBuilder: (context, index) {
                final obs = draft.observations[index];
                return ReadableWidthContainer(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: ObservationReviewCard(
                      key: ValueKey(obs.id),
                      observation: obs,
                      displayLabel: tagPolicy.label(obs.rawLabel, obs.specimen),
                      interpretation: controller.evaluateInterpretation(obs),
                      onCheck: () => _openCheckPage(obs),
                      onRemove: () => _removeObservation(obs),
                      onApprove: () => _approveObservation(obs),
                      onAcceptMatch: (candidate) =>
                          _acceptMatch(obs, candidate),
                      onKeepSeparate: () => _keepSeparate(obs),
                      isMarkedForDeletion: state.isMarkedForDeletion(obs.id),
                      canUndo: state.canUndoObservation(obs.id),
                      onUndo: () => _undoObservation(obs),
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
                        context.l10n.importKeepOriginalPdfTitle,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        context.l10n.importKeepOriginalPdfSubtitle,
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
              context.l10n.importAccuracyDisclaimer,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWarningsStrip(BuildContext context, List<String> warnings) {
    final theme = Theme.of(context);
    final clinical = context.clinicalColors;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: clinical.reviewBg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.warning_amber_rounded, size: 18, color: clinical.reviewFg),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final warning in warnings.take(3))
                  Text(
                    warning,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: clinical.reviewFg,
                    ),
                  ),
              ],
            ),
          ),
        ],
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
            Text(
              context.l10n.importReportDetailsTitle,
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _titleController,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: context.l10n.importReportTitleRequiredLabel,
              ),
              onChanged: controller.updateReportTitle,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _vendorController,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: context.l10n.importVendorNameLabel,
              ),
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
                                  ? formatShortDate(
                                      draft.reportDate!,
                                      locale: context.l10n.localeName,
                                    )
                                  : context.l10n.importReportDateRequiredLabel,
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
                    tooltip: context.l10n.importClearReportDateTooltip,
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
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (state.isMissingReportDate) ...[
                Text(
                  context.l10n.failureImportReportDateRequired,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
              ],
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _confirmDiscard,
                      child: Text(context.l10n.commonCancel),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: FilledButton(
                      onPressed: state.canSave ? _saveAndClose : null,
                      child: Text(context.l10n.importConfirmAndSave),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
