import 'dart:typed_data';

import 'package:equatable/equatable.dart';
import 'package:phr/core/fhir/fhir_resources.dart';
import 'package:phr/features/ingestion/domain/pdf_document_models.dart';
import 'package:phr/features/parsing/domain/parsed_report_draft.dart';

enum ImportProcessingPhase {
  readingPdf,
  runningOcr,
  fastPass,
  refiningWithAi,
  rankingMatches,
}

class ImportProcessingProgress extends Equatable {
  const ImportProcessingProgress({
    required this.phase,
    required this.totalPages,
    this.aiTargetPages = const [],
    this.aiCompletedPages = const {},
    this.currentAiPage,
    this.verifiedCount = 0,
    this.refinedCount = 0,
    this.addedCount = 0,
    this.failedPages = const {},
  });

  final ImportProcessingPhase phase;
  final int totalPages;
  final List<int> aiTargetPages;
  final Set<int> aiCompletedPages;
  final int? currentAiPage;
  final int verifiedCount;
  final int refinedCount;
  final int addedCount;
  final Set<int> failedPages;

  double? get fraction {
    if (phase == ImportProcessingPhase.rankingMatches) return null;
    if (aiTargetPages.isEmpty) return 1.0;
    return (aiCompletedPages.length / aiTargetPages.length).clamp(0.0, 1.0);
  }

  int get doneCount => aiCompletedPages.length;
  int get targetCount => aiTargetPages.length;

  int get currentStepNumber {
    if (aiTargetPages.isEmpty) return 0;
    final current = currentAiPage;
    if (current != null) {
      final index = aiTargetPages.indexOf(current);
      if (index >= 0) return index + 1;
    }
    return (doneCount + 1).clamp(1, targetCount);
  }

  ImportProcessingProgress copyWith({
    ImportProcessingPhase? phase,
    int? totalPages,
    List<int>? aiTargetPages,
    Set<int>? aiCompletedPages,
    int? currentAiPage,
    bool clearCurrentAiPage = false,
    int? verifiedCount,
    int? refinedCount,
    int? addedCount,
    Set<int>? failedPages,
  }) {
    return ImportProcessingProgress(
      phase: phase ?? this.phase,
      totalPages: totalPages ?? this.totalPages,
      aiTargetPages: aiTargetPages ?? this.aiTargetPages,
      aiCompletedPages: aiCompletedPages ?? this.aiCompletedPages,
      currentAiPage: clearCurrentAiPage
          ? null
          : (currentAiPage ?? this.currentAiPage),
      verifiedCount: verifiedCount ?? this.verifiedCount,
      refinedCount: refinedCount ?? this.refinedCount,
      addedCount: addedCount ?? this.addedCount,
      failedPages: failedPages ?? this.failedPages,
    );
  }

  @override
  List<Object?> get props => [
    phase,
    totalPages,
    aiTargetPages,
    aiCompletedPages,
    currentAiPage,
    verifiedCount,
    refinedCount,
    addedCount,
    failedPages,
  ];
}

class FastPassResult {
  const FastPassResult({
    required this.document,
    required this.draft,
    required this.aiCandidatePageNumbers,
  });

  final IngestedPdfDocument document;
  final ParsedReportDraft draft;
  final List<int> aiCandidatePageNumbers;
}

bool observationNeedsAttention(ExtractedObservationDraft obs) {
  if (obs.matchSuggestions.isNotEmpty) return true;
  if (obs.userConfirmed) return false;
  return obs.needsReview || obs.confidence < 0.75 || !obs.hasValue;
}

/// True when the entry is flagged only because it has match suggestions to
/// accept or keep separate, and its value itself needs no check.
bool observationNeedsOnlyMatchChoice(ExtractedObservationDraft obs) =>
    obs.matchSuggestions.isNotEmpty &&
    !observationNeedsAttention(obs.copyWith(matchSuggestions: const []));

/// Returns the id of the first entry after [currentId] that needs attention,
/// in list order. With [wrap], the search continues from the start of the
/// list. Never returns [currentId].
String? nextFlaggedId(
  List<ExtractedObservationDraft> all,
  String currentId, {
  bool wrap = false,
}) {
  final index = all.indexWhere((o) => o.id == currentId);
  for (var i = index + 1; i < all.length; i++) {
    if (observationNeedsAttention(all[i])) return all[i].id;
  }
  if (!wrap) return null;
  for (var i = 0; i < all.length && i < index; i++) {
    if (observationNeedsAttention(all[i])) return all[i].id;
  }
  return null;
}

/// Returns the id of the nearest entry before [currentId] that needs
/// attention, without wrapping.
String? previousFlaggedId(
  List<ExtractedObservationDraft> all,
  String currentId,
) {
  final index = all.indexWhere((o) => o.id == currentId);
  for (var i = index - 1; i >= 0; i--) {
    if (observationNeedsAttention(all[i])) return all[i].id;
  }
  return null;
}

/// Returns the 1-based position of [currentId] among the entries that need
/// attention (null when it does not need attention) and their total count.
({int? position, int total}) flaggedPosition(
  List<ExtractedObservationDraft> all,
  String currentId,
) {
  int? position;
  var total = 0;
  for (final obs in all) {
    if (!observationNeedsAttention(obs)) continue;
    total++;
    if (obs.id == currentId) position = total;
  }
  return (position: position, total: total);
}

class PreparedPdfImport {
  const PreparedPdfImport({
    required this.fileName,
    required this.pdfBytes,
    required this.document,
    required this.initialDraft,
    required this.defaultRetainPdf,
  });

  final String fileName;
  final Uint8List pdfBytes;
  final IngestedPdfDocument document;
  final ParsedReportDraft initialDraft;
  final bool defaultRetainPdf;
}

class CommittedReportImport extends Equatable {
  const CommittedReportImport({
    required this.report,
    required this.observationCount,
    required this.retainedPdf,
    required this.templateLearned,
    this.learnedVendorName,
    this.templateLearningWarning,
  });

  final FhirDiagnosticReport report;
  final int observationCount;
  final bool retainedPdf;
  final bool templateLearned;
  final String? learnedVendorName;
  final String? templateLearningWarning;

  @override
  List<Object?> get props => [
    report,
    observationCount,
    retainedPdf,
    templateLearned,
    learnedVendorName,
    templateLearningWarning,
  ];
}

class ObservationEditInput extends Equatable {
  const ObservationEditInput({
    required this.rawLabel,
    this.numericValue,
    this.textValue,
    this.unit,
    this.refLow,
    this.refHigh,
    this.rawReferenceText,
    this.sourcePage = 1,
  });

  final String rawLabel;
  final double? numericValue;
  final String? textValue;
  final String? unit;
  final double? refLow;
  final double? refHigh;
  final String? rawReferenceText;
  final int sourcePage;

  @override
  List<Object?> get props => [
    rawLabel,
    numericValue,
    textValue,
    unit,
    refLow,
    refHigh,
    rawReferenceText,
    sourcePage,
  ];
}
