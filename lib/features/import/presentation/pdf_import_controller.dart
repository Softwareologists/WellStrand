import 'dart:async';
import 'dart:typed_data';

import 'package:equatable/equatable.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/fhir/fhir_types.dart';
import 'package:phr/core/normalization/match_rule_providers.dart';
import 'package:phr/core/normalization/match_rule_service.dart';
import 'package:phr/core/normalization/match_rules.dart';
import 'package:phr/core/normalization/metric_resolver.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/import/domain/import_review_models.dart';
import 'package:phr/features/import/domain/pending_import_store.dart';
import 'package:phr/features/import/domain/report_import_workflow_service.dart';
import 'package:phr/features/ingestion/domain/pdf_document_models.dart';
import 'package:phr/features/ingestion/domain/pdf_file_picker.dart';
import 'package:phr/features/parsing/domain/parsed_report_draft.dart';
import 'package:phr/features/parsing/domain/patient_demographics.dart';
import 'package:phr/features/profiles/domain/profile_models.dart';

final pdfFilePickerPortProvider = Provider<PdfFilePicker>(
  (ref) => throw UnimplementedError(
    'pdfFilePickerPortProvider must be overridden with a PdfFilePicker.',
  ),
);

final reportImportWorkflowServicePortProvider =
    Provider<ReportImportWorkflowService>(
      (ref) => throw UnimplementedError(
        'reportImportWorkflowServicePortProvider must be overridden with a ReportImportWorkflowService.',
      ),
    );

final pendingImportStorePortProvider = Provider<PendingImportStore?>(
  (ref) => null,
);

enum PdfImportStage { idle, picking, extracting, reviewing, saving, error }

class PdfImportState extends Equatable {
  const PdfImportState({
    this.stage = PdfImportStage.idle,
    this.statusMessage,
    this.errorMessage,
    this.error,
    this.fileName,
    this.pdfBytes,
    this.document,
    this.draft,
    this.targetProfile,
    this.targetProfileId,
    this.retainPdf = true,
    this.filterLowConfidenceOnly = false,
    this.nextManualIdCounter = 1,
    this.savedMatchCount = 0,
    this.pendingResumePrompt = false,
    this.markedForDeletionIds = const <String>{},
    this.undoSnapshots = const <String, ExtractedObservationDraft>{},
  });

  factory PdfImportState.initial() => const PdfImportState();

  final PdfImportStage stage;
  final String? statusMessage;
  final String? errorMessage;
  final AppFailure? error;
  final String? fileName;
  final Uint8List? pdfBytes;
  final IngestedPdfDocument? document;
  final ParsedReportDraft? draft;
  final ProfileSummary? targetProfile;
  final String? targetProfileId;
  final bool retainPdf;
  final bool filterLowConfidenceOnly;
  final int nextManualIdCounter;

  /// Test name matches saved during this import. They stay saved when the
  /// import is discarded.
  final int savedMatchCount;
  final bool pendingResumePrompt;
  final Set<String> markedForDeletionIds;
  final Map<String, ExtractedObservationDraft> undoSnapshots;

  bool isMarkedForDeletion(String id) => markedForDeletionIds.contains(id);

  bool canUndoObservation(String id) =>
      markedForDeletionIds.contains(id) || undoSnapshots.containsKey(id);

  int get activeObservationCount {
    final current = draft;
    if (current == null) return 0;
    return current.observations
        .where((o) => !markedForDeletionIds.contains(o.id))
        .length;
  }

  int get reviewCount {
    final current = draft;
    if (current == null) return 0;
    return current.observations
        .where((o) => !markedForDeletionIds.contains(o.id))
        .where(observationNeedsAttention)
        .length;
  }

  bool get canStartManualEntry => document != null && pdfBytes != null;

  bool get isMissingReportDate => draft != null && draft!.reportDate == null;

  bool get canSave =>
      stage == PdfImportStage.reviewing &&
      draft != null &&
      draft!.reportTitle.trim().isNotEmpty &&
      !isMissingReportDate &&
      activeObservationCount > 0;

  PdfImportState copyWith({
    PdfImportStage? stage,
    String? statusMessage,
    bool clearStatusMessage = false,
    String? errorMessage,
    AppFailure? error,
    bool clearErrorMessage = false,
    String? fileName,
    bool clearFileName = false,
    Uint8List? pdfBytes,
    bool clearPdfBytes = false,
    IngestedPdfDocument? document,
    bool clearDocument = false,
    ParsedReportDraft? draft,
    bool clearDraft = false,
    ProfileSummary? targetProfile,
    bool clearTargetProfile = false,
    String? targetProfileId,
    bool clearTargetProfileId = false,
    bool? retainPdf,
    bool? filterLowConfidenceOnly,
    int? nextManualIdCounter,
    int? savedMatchCount,
    bool? pendingResumePrompt,
    Set<String>? markedForDeletionIds,
    Map<String, ExtractedObservationDraft>? undoSnapshots,
  }) {
    return PdfImportState(
      stage: stage ?? this.stage,
      statusMessage: clearStatusMessage
          ? null
          : (statusMessage ?? this.statusMessage),
      errorMessage: clearErrorMessage
          ? null
          : (errorMessage ?? this.errorMessage),
      error: clearErrorMessage ? null : (error ?? this.error),
      fileName: clearFileName ? null : (fileName ?? this.fileName),
      pdfBytes: clearPdfBytes ? null : (pdfBytes ?? this.pdfBytes),
      document: clearDocument ? null : (document ?? this.document),
      draft: clearDraft ? null : (draft ?? this.draft),
      targetProfile: clearTargetProfile
          ? null
          : (targetProfile ?? this.targetProfile),
      targetProfileId: clearTargetProfileId
          ? null
          : (targetProfileId ?? this.targetProfileId),
      retainPdf: retainPdf ?? this.retainPdf,
      filterLowConfidenceOnly:
          filterLowConfidenceOnly ?? this.filterLowConfidenceOnly,
      nextManualIdCounter: nextManualIdCounter ?? this.nextManualIdCounter,
      savedMatchCount: savedMatchCount ?? this.savedMatchCount,
      pendingResumePrompt: pendingResumePrompt ?? this.pendingResumePrompt,
      markedForDeletionIds: markedForDeletionIds ?? this.markedForDeletionIds,
      undoSnapshots: undoSnapshots ?? this.undoSnapshots,
    );
  }

  @override
  List<Object?> get props => [
    stage,
    statusMessage,
    errorMessage,
    error,
    fileName,
    pdfBytes,
    document,
    draft,
    targetProfile,
    targetProfileId,
    retainPdf,
    filterLowConfidenceOnly,
    nextManualIdCounter,
    savedMatchCount,
    pendingResumePrompt,
    markedForDeletionIds,
    undoSnapshots,
  ];
}

class PdfImportController extends Notifier<PdfImportState> {
  bool _disposed = false;
  int _importGeneration = 0;
  int _persistEpoch = 0;
  int _draftRevision = 0;
  Future<void> _persistChain = Future<void>.value();

  Future<void> get pendingWrites => _persistChain;

  @override
  PdfImportState build() {
    _disposed = false;
    _persistEpoch = 0;
    _draftRevision = 0;
    _persistChain = Future<void>.value();
    ref.onDispose(() {
      _disposed = true;
    });
    if (ref.read(pendingImportStorePortProvider) != null) {
      unawaited(_restorePendingImport());
    }
    return PdfImportState.initial();
  }

  Future<void> _restorePendingImport() async {
    final store = ref.read(pendingImportStorePortProvider);
    if (store == null) return;
    final generation = _importGeneration;
    final result = await store.load();
    if (_disposed ||
        generation != _importGeneration ||
        state.stage != PdfImportStage.idle) {
      return;
    }
    if (result is Failure<PendingImportSession?>) {
      _enqueueClear();
      return;
    }
    final session = (result as Success<PendingImportSession?>).value;
    if (session == null) return;
    state = PdfImportState(
      stage: PdfImportStage.reviewing,
      fileName: session.fileName,
      pdfBytes: session.pdfBytes,
      document: session.document,
      draft: session.draftState.draft,
      targetProfileId: session.profileId,
      retainPdf: session.draftState.retainPdf,
      filterLowConfidenceOnly: session.draftState.filterLowConfidenceOnly,
      nextManualIdCounter: session.draftState.nextManualIdCounter,
      savedMatchCount: session.draftState.savedMatchCount,
      pendingResumePrompt: true,
      markedForDeletionIds: session.draftState.markedForDeletionIds,
      undoSnapshots: session.draftState.undoSnapshots,
    );
  }

  void markResumePromptHandled() {
    if (!state.pendingResumePrompt) return;
    state = state.copyWith(pendingResumePrompt: false);
  }

  void attachTargetProfile(ProfileSummary profile) {
    if (state.targetProfile?.id == profile.id &&
        state.targetProfileId == profile.id) {
      return;
    }
    state = state.copyWith(targetProfile: profile, targetProfileId: profile.id);
  }

  PendingImportDraftState? _currentDraftState() {
    final draft = state.draft;
    if (draft == null) return null;
    return PendingImportDraftState(
      draft: draft,
      retainPdf: state.retainPdf,
      filterLowConfidenceOnly: false,
      nextManualIdCounter: state.nextManualIdCounter,
      savedMatchCount: state.savedMatchCount,
      markedForDeletionIds: state.markedForDeletionIds,
      undoSnapshots: state.undoSnapshots,
    );
  }

  void _enqueueSaveSession() {
    final store = ref.read(pendingImportStorePortProvider);
    final profileId = state.targetProfile?.id ?? state.targetProfileId;
    final fileName = state.fileName;
    final pdfBytes = state.pdfBytes;
    final document = state.document;
    final draftState = _currentDraftState();
    if (store == null ||
        profileId == null ||
        fileName == null ||
        pdfBytes == null ||
        document == null ||
        draftState == null) {
      return;
    }
    final session = PendingImportSession(
      profileId: profileId,
      fileName: fileName,
      pdfBytes: pdfBytes,
      document: document,
      draftState: draftState,
      updatedAt: DateTime.now().toUtc(),
    );
    final epoch = ++_persistEpoch;
    _draftRevision = 0;
    _persistChain = _persistChain
        .then((_) async {
          if (epoch != _persistEpoch) return;
          await store.save(session);
        })
        .catchError((_) {});
  }

  void _enqueueUpdateDraft() {
    if (state.stage != PdfImportStage.reviewing) return;
    final store = ref.read(pendingImportStorePortProvider);
    final draftState = _currentDraftState();
    if (store == null || draftState == null) return;
    final epoch = _persistEpoch;
    final revision = ++_draftRevision;
    _persistChain = _persistChain
        .then((_) async {
          if (epoch != _persistEpoch || revision != _draftRevision) return;
          await store.updateDraft(draftState);
        })
        .catchError((_) {});
  }

  void _enqueueClear() {
    final store = ref.read(pendingImportStorePortProvider);
    if (store == null) return;
    ++_persistEpoch;
    _draftRevision = 0;
    _persistChain = _persistChain
        .then((_) async {
          await store.clear();
        })
        .catchError((_) {});
  }

  Future<bool> pickAndExtract({ProfileSummary? targetProfile}) async {
    _importGeneration += 1;
    final generation = _importGeneration;
    state = PdfImportState.initial().copyWith(
      stage: PdfImportStage.picking,
      targetProfile: targetProfile,
      targetProfileId: targetProfile?.id,
      statusMessage: 'Opening file picker...',
      pendingResumePrompt: false,
    );

    final picker = ref.read(pdfFilePickerPortProvider);
    final pickedResult = await picker.pickPdf();
    if (_disposed || generation != _importGeneration) return false;
    if (pickedResult is Failure<PickedPdfFile?>) {
      state = state.copyWith(
        stage: PdfImportStage.error,
        clearStatusMessage: true,
        errorMessage: pickedResult.error.message,
        error: pickedResult.error,
      );
      return true;
    }

    final picked = (pickedResult as Success<PickedPdfFile?>).value;
    if (picked == null) {
      state = PdfImportState.initial();
      return false;
    }

    state = state.copyWith(
      stage: PdfImportStage.extracting,
      fileName: picked.fileName,
      pdfBytes: picked.bytes,
      statusMessage: 'Reading PDF pages...',
      clearErrorMessage: true,
    );

    final workflow = ref.read(reportImportWorkflowServicePortProvider);
    final inspectedResult = await workflow.inspectDocument(picked);
    if (_disposed || generation != _importGeneration) return false;
    if (inspectedResult
        is Failure<({IngestedPdfDocument document, bool defaultRetainPdf})>) {
      state = state.copyWith(
        stage: PdfImportStage.error,
        clearStatusMessage: true,
        clearDocument: true,
        clearDraft: true,
        errorMessage: inspectedResult.error.message,
        error: inspectedResult.error,
      );
      return true;
    }

    final inspected =
        (inspectedResult
                as Success<
                  ({IngestedPdfDocument document, bool defaultRetainPdf})
                >)
            .value;

    state = state.copyWith(
      document: inspected.document,
      retainPdf: inspected.defaultRetainPdf,
      statusMessage:
          inspected.document.hasScannedPages && workflow.canReadScannedPages
          ? 'Reading scanned pages & extracting results...'
          : 'Extracting lab results...',
    );

    final extractedResult = await workflow.runExtraction(
      document: inspected.document,
      pdfBytes: picked.bytes,
      patient: _demographicsFromProfile(targetProfile),
    );
    if (_disposed || generation != _importGeneration) return false;
    if (extractedResult
        is Failure<({IngestedPdfDocument document, ParsedReportDraft draft})>) {
      state = state.copyWith(
        stage: PdfImportStage.error,
        clearStatusMessage: true,
        clearDraft: true,
        errorMessage: extractedResult.error.message,
        error: extractedResult.error,
      );
      return true;
    }

    final extracted =
        (extractedResult
                as Success<
                  ({IngestedPdfDocument document, ParsedReportDraft draft})
                >)
            .value;
    state = state.copyWith(
      stage: PdfImportStage.reviewing,
      document: extracted.document,
      draft: extracted.draft,
      filterLowConfidenceOnly: false,
      clearStatusMessage: true,
      clearErrorMessage: true,
      pendingResumePrompt: false,
    );
    _enqueueSaveSession();
    return true;
  }

  static PatientDemographics? _demographicsFromProfile(
    ProfileSummary? profile,
  ) {
    if (profile == null) return null;
    final sex = switch (profile.gender) {
      ProfileGender.male => PatientSex.male,
      ProfileGender.female => PatientSex.female,
      ProfileGender.other || ProfileGender.unknown || null => null,
    };
    final rawDob = profile.birthDate;
    final birthDate = rawDob != null && rawDob.isNotEmpty
        ? DateTime.tryParse(rawDob)
        : null;
    final demographics = PatientDemographics(sex: sex, birthDate: birthDate);
    return demographics.hasAny ? demographics : null;
  }

  /// Joins the entry to [candidate] and saves the match as a rule, so past
  /// and future readings with the same printed name join too. Returns false
  /// when the rule could not be saved, and the entry goes back to its
  /// suggestions.
  Future<bool> acceptMatch(String id, MatchCandidate candidate) async {
    final current = state.draft;
    if (current == null) return false;
    final row = current.observations.where((o) => o.id == id).firstOrNull;
    if (row == null) return false;
    return _decide(
      row,
      row.copyWith(
        canonicalCode: candidate.code,
        canonicalName: candidate.name,
        matchSuggestions: const [],
        automaticMatch: const [],
        aiRanked: false,
      ),
      (service) => service.acceptMatch(
        label: row.rawLabel,
        specimen: row.specimen,
        candidate: candidate,
      ),
    );
  }

  /// Keeps the entry apart from the suggested metrics and saves that as a
  /// rule, so the suggestion does not come back.
  Future<bool> keepSeparate(String id) async {
    final current = state.draft;
    if (current == null) return false;
    final row = current.observations.where((o) => o.id == id).firstOrNull;
    if (row == null) return false;
    final options = row.matchSuggestions.isEmpty
        ? row.automaticMatch
        : row.matchSuggestions;
    final source = options.isEmpty
        ? MatchSource.manual
        : options.first.ruleSource;
    final decided = row.copyWith(
      matchSuggestions: const [],
      automaticMatch: const [],
      aiRanked: false,
    );
    return _decide(
      row,
      row.automaticMatch.isEmpty
          ? decided
          : decided.copyWith(
              clearCanonicalCode: true,
              clearCanonicalName: true,
            ),
      (service) => service.keepSeparate(
        label: row.rawLabel,
        specimen: row.specimen,
        source: source,
      ),
    );
  }

  /// Shows [decided] in place of [row] while the rule saves. When the save
  /// fails, [row] comes back unless the user changed the entry meanwhile.
  Future<bool> _decide(
    ExtractedObservationDraft row,
    ExtractedObservationDraft decided,
    Future<Result<MatchRule>> Function(MatchRuleService service) save,
  ) async {
    _replaceObservation(state.draft!, decided);
    var saved = false;
    try {
      final result = await save(ref.read(matchRuleServiceProvider));
      saved = result is Success<MatchRule>;
    } on Object {
      saved = false;
    }
    if (_disposed) return saved;
    if (saved) {
      final snapshot = state.undoSnapshots[row.id];
      final nextSnapshots = snapshot == null
          ? state.undoSnapshots
          : {
              ...state.undoSnapshots,
              row.id: snapshot.copyWith(
                canonicalCode: decided.canonicalCode,
                clearCanonicalCode: decided.canonicalCode == null,
                canonicalName: decided.canonicalName,
                clearCanonicalName: decided.canonicalName == null,
                matchSuggestions: decided.matchSuggestions,
                automaticMatch: decided.automaticMatch,
                aiRanked: decided.aiRanked,
              ),
            };
      state = state.copyWith(
        savedMatchCount: state.savedMatchCount + 1,
        undoSnapshots: nextSnapshots,
      );
      _enqueueUpdateDraft();
      return true;
    }
    final current = state.draft;
    final now = current?.observations.where((o) => o.id == row.id).firstOrNull;
    if (current != null && now == decided) _replaceObservation(current, row);
    return false;
  }

  void startManualEntry() {
    _importGeneration += 1;
    final doc = state.document;
    if (doc == null || state.pdfBytes == null) return;
    final workflow = ref.read(reportImportWorkflowServicePortProvider);
    final manualDraft = workflow.createManualDraft(
      doc,
      warnings: state.errorMessage == null
          ? const []
          : doc.hasScannedPages && !workflow.canReadScannedPages
          ? const [ReportImportWorkflowService.scannedPagesUnreadableWarning]
          : const [
              'Automatic extraction could not read results automatically.',
            ],
    );
    state = state.copyWith(
      stage: PdfImportStage.reviewing,
      draft: manualDraft,
      filterLowConfidenceOnly: false,
      clearStatusMessage: true,
      clearErrorMessage: true,
      pendingResumePrompt: false,
      markedForDeletionIds: const {},
      undoSnapshots: const {},
    );
    _enqueueSaveSession();
  }

  void updateReportTitle(String title) {
    final current = state.draft;
    if (current == null) return;
    state = state.copyWith(draft: current.copyWith(reportTitle: title));
    _enqueueUpdateDraft();
  }

  void updateVendorName(String vendor) {
    final current = state.draft;
    if (current == null) return;
    state = state.copyWith(draft: current.copyWith(vendorName: vendor));
    _enqueueUpdateDraft();
  }

  void updateReportDate(DateTime? date) {
    final current = state.draft;
    if (current == null) return;
    state = state.copyWith(
      draft: date == null
          ? current.copyWith(clearReportDate: true)
          : current.copyWith(reportDate: date),
    );
    _enqueueUpdateDraft();
  }

  void updateObservation(String id, ObservationEditInput input) {
    final current = state.draft;
    if (current == null) return;
    final previous = current.observations.where((o) => o.id == id).firstOrNull;
    if (previous == null) return;
    final workflow = ref.read(reportImportWorkflowServicePortProvider);
    final edited = workflow.applyUserEdit(
      input: input,
      existing: previous,
      id: id,
    );
    final nextSnapshots = Map<String, ExtractedObservationDraft>.from(
      state.undoSnapshots,
    )..putIfAbsent(id, () => previous);
    if (edited == nextSnapshots[id]) {
      nextSnapshots.remove(id);
    }
    final updated = [
      for (final obs in current.observations)
        if (obs.id == id) edited else obs,
    ];
    state = state.copyWith(
      draft: current.copyWith(observations: updated),
      undoSnapshots: nextSnapshots,
    );
    _enqueueUpdateDraft();
  }

  /// Marks a flagged entry as checked by the user without changing its value,
  /// and saves an undo snapshot if one does not already exist. Entries with no
  /// value or marked for deletion cannot be approved.
  ExtractedObservationDraft? approveObservation(String id) {
    final current = state.draft;
    if (current == null) return null;
    if (state.markedForDeletionIds.contains(id)) return null;
    final previous = current.observations.where((o) => o.id == id).firstOrNull;
    if (previous == null || !previous.hasValue) return null;
    final nextSnapshots = Map<String, ExtractedObservationDraft>.from(
      state.undoSnapshots,
    )..putIfAbsent(id, () => previous);
    final approved = previous.copyWith(
      userConfirmed: true,
      needsReview: false,
      reviewReasons: const [],
    );
    final updated = [
      for (final obs in current.observations)
        if (obs.id == id) approved else obs,
    ];
    state = state.copyWith(
      draft: current.copyWith(observations: updated),
      undoSnapshots: nextSnapshots,
    );
    _enqueueUpdateDraft();
    return previous;
  }

  void _replaceObservation(
    ParsedReportDraft current,
    ExtractedObservationDraft replacement,
  ) {
    final updated = [
      for (final obs in current.observations)
        if (obs.id == replacement.id) replacement else obs,
    ];
    state = state.copyWith(draft: current.copyWith(observations: updated));
    _enqueueUpdateDraft();
  }

  void addObservation(ObservationEditInput input) {
    final current = state.draft;
    if (current == null) return;
    final workflow = ref.read(reportImportWorkflowServicePortProvider);
    final id = 'manual-obs-${state.nextManualIdCounter}';
    final created = workflow.applyUserEdit(input: input, id: id);
    state = state.copyWith(
      draft: current.copyWith(observations: [...current.observations, created]),
      nextManualIdCounter: state.nextManualIdCounter + 1,
    );
    _enqueueUpdateDraft();
  }

  void markObservationForDeletion(String id) {
    final current = state.draft;
    if (current == null) return;
    if (state.markedForDeletionIds.contains(id)) return;
    final exists = current.observations.any((o) => o.id == id);
    if (!exists) return;
    state = state.copyWith(
      markedForDeletionIds: {...state.markedForDeletionIds, id},
    );
    _enqueueUpdateDraft();
  }

  void undoObservationChange(String id) {
    final current = state.draft;
    if (current == null) return;
    if (state.markedForDeletionIds.contains(id)) {
      final nextMarked = Set<String>.from(state.markedForDeletionIds)
        ..remove(id);
      state = state.copyWith(markedForDeletionIds: nextMarked);
      _enqueueUpdateDraft();
      return;
    }
    final snapshot = state.undoSnapshots[id];
    if (snapshot == null) return;
    final nextSnapshots = Map<String, ExtractedObservationDraft>.from(
      state.undoSnapshots,
    )..remove(id);
    final updated = [
      for (final obs in current.observations)
        if (obs.id == id) snapshot else obs,
    ];
    state = state.copyWith(
      draft: current.copyWith(observations: updated),
      undoSnapshots: nextSnapshots,
    );
    _enqueueUpdateDraft();
  }

  void setRetainPdf(bool value) {
    state = state.copyWith(retainPdf: value);
    _enqueueUpdateDraft();
  }

  ObservationInterpretation? evaluateInterpretation(
    ExtractedObservationDraft obs,
  ) {
    final workflow = ref.read(reportImportWorkflowServicePortProvider);
    return workflow.evaluateObservationInterpretation(obs);
  }

  Future<Result<RenderedPagePreview>> renderSourcePage(int pageNumber) async {
    final bytes = state.pdfBytes;
    if (bytes == null) {
      return const Failure(
        ValidationFailure(
          'No PDF loaded for preview.',
          code: AppFailureCode.importNoPdfForPreview,
        ),
      );
    }
    final workflow = ref.read(reportImportWorkflowServicePortProvider);
    return workflow.renderSourcePage(pdfBytes: bytes, pageNumber: pageNumber);
  }

  Future<Result<CommittedReportImport>> commit({
    required String patientId,
  }) async {
    final currentDraft = state.draft;
    final bytes = state.pdfBytes;
    final doc = state.document;
    if (currentDraft == null || bytes == null || doc == null) {
      return const Failure(
        ValidationFailure(
          'No extracted report is ready to save.',
          code: AppFailureCode.importNoReportReady,
        ),
      );
    }

    state = state.copyWith(
      stage: PdfImportStage.saving,
      statusMessage: 'Saving lab report...',
      clearErrorMessage: true,
    );

    final effectiveDraft = currentDraft.copyWith(
      observations: [
        for (final obs in currentDraft.observations)
          if (!state.markedForDeletionIds.contains(obs.id)) obs,
      ],
    );

    final workflow = ref.read(reportImportWorkflowServicePortProvider);
    final result = await workflow.commitReviewedImport(
      patientId: patientId,
      pdfBytes: bytes,
      document: doc,
      reviewedDraft: effectiveDraft,
      retainPdf: state.retainPdf,
      learnLayoutTemplate: true,
    );
    if (_disposed) return result;

    if (result is Failure<CommittedReportImport>) {
      state = state.copyWith(
        stage: PdfImportStage.reviewing,
        clearStatusMessage: true,
      );
      return result;
    }

    state = PdfImportState.initial();
    _enqueueClear();
    return result;
  }

  void discard() {
    _importGeneration += 1;
    state = PdfImportState.initial();
    _enqueueClear();
  }
}

final pdfImportControllerProvider =
    NotifierProvider<PdfImportController, PdfImportState>(
      PdfImportController.new,
    );
