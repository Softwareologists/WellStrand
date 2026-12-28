import 'dart:typed_data';

import 'package:equatable/equatable.dart';
import 'package:phr/core/fhir/fhir_resources.dart';
import 'package:phr/features/ingestion/domain/pdf_document_models.dart';
import 'package:phr/features/parsing/domain/parsed_report_draft.dart';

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
