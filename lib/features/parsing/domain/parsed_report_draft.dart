import 'package:equatable/equatable.dart';
import 'package:phr/core/normalization/metric_resolver.dart';
import 'package:phr/core/normalization/specimen.dart';

enum ExtractionStrategy {
  learnedTemplate('learned_template'),
  localLlm('local_llm'),
  byokLlm('byok_llm'),
  heuristic('heuristic');

  const ExtractionStrategy(this.wireValue);

  final String wireValue;
}

enum AiRefinementStatus { fastPass, aiVerified, aiRefined, foundByAi }

class ExtractedObservationDraft extends Equatable {
  const ExtractedObservationDraft({
    required this.id,
    required this.rawLabel,
    required this.confidence,
    required this.sourcePage,
    this.canonicalCode,
    this.canonicalName,
    this.numericValue,
    this.textValue,
    this.unit,
    this.refLow,
    this.refHigh,
    this.rawReferenceText,
    this.sourceSnippet,
    this.needsReview = false,
    this.reviewReasons = const [],
    this.userConfirmed = false,
    this.sectionHeading,
    this.specimen = Specimen.unknown,
    this.printedFlag,
    this.matchSuggestions = const [],
    this.automaticMatch = const [],
    this.matchPending = false,
    this.aiRanked = false,
    this.aiRefinementStatus = AiRefinementStatus.fastPass,
    this.colAligned = false,
    this.refIsMultiline = false,
    this.refAmbiguous = false,
  });

  final String id;
  final String rawLabel;
  final String? canonicalCode;
  final String? canonicalName;
  final double? numericValue;
  final String? textValue;
  final String? unit;
  final double? refLow;
  final double? refHigh;
  final String? rawReferenceText;
  final double confidence;
  final int sourcePage;
  final String? sourceSnippet;
  final bool needsReview;
  final List<String> reviewReasons;
  final bool userConfirmed;
  final String? sectionHeading;
  final Specimen specimen;

  /// The abnormal flag the lab printed next to the result, such as "H".
  final String? printedFlag;

  /// Metrics this row may belong to, awaiting the user's Accept or Keep
  /// separate.
  final List<MatchCandidate> matchSuggestions;

  /// The metrics of an automatic match, the applied one first and then the
  /// alternatives. Empty when the row was not matched automatically.
  final List<MatchCandidate> automaticMatch;

  /// True while the AI tier is still looking for a match for this row.
  final bool matchPending;

  /// True when [matchSuggestions] are in the AI's order, best first.
  final bool aiRanked;

  /// Tracks whether the on-device/cloud AI pass checked, changed, or
  /// discovered this row relative to the fast heuristic pass.
  final AiRefinementStatus aiRefinementStatus;

  /// Structural extraction signals consumed by the calibrated accept gate.
  final bool colAligned;
  final bool refIsMultiline;
  final bool refAmbiguous;

  bool get hasValue =>
      numericValue != null ||
      (textValue != null && textValue!.trim().isNotEmpty);

  ExtractedObservationDraft copyWith({
    String? rawLabel,
    String? canonicalCode,
    bool clearCanonicalCode = false,
    String? canonicalName,
    bool clearCanonicalName = false,
    double? numericValue,
    bool clearNumericValue = false,
    String? textValue,
    bool clearTextValue = false,
    String? unit,
    bool clearUnit = false,
    double? refLow,
    bool clearRefLow = false,
    double? refHigh,
    bool clearRefHigh = false,
    String? rawReferenceText,
    bool clearRawReferenceText = false,
    double? confidence,
    int? sourcePage,
    String? sourceSnippet,
    bool? needsReview,
    List<String>? reviewReasons,
    bool? userConfirmed,
    String? sectionHeading,
    Specimen? specimen,
    String? printedFlag,
    List<MatchCandidate>? matchSuggestions,
    List<MatchCandidate>? automaticMatch,
    bool? matchPending,
    bool? aiRanked,
    AiRefinementStatus? aiRefinementStatus,
    bool? colAligned,
    bool? refIsMultiline,
    bool? refAmbiguous,
  }) {
    return ExtractedObservationDraft(
      id: id,
      rawLabel: rawLabel ?? this.rawLabel,
      canonicalCode: clearCanonicalCode
          ? null
          : (canonicalCode ?? this.canonicalCode),
      canonicalName: clearCanonicalName
          ? null
          : (canonicalName ?? this.canonicalName),
      numericValue: clearNumericValue
          ? null
          : (numericValue ?? this.numericValue),
      textValue: clearTextValue ? null : (textValue ?? this.textValue),
      unit: clearUnit ? null : (unit ?? this.unit),
      refLow: clearRefLow ? null : (refLow ?? this.refLow),
      refHigh: clearRefHigh ? null : (refHigh ?? this.refHigh),
      rawReferenceText: clearRawReferenceText
          ? null
          : (rawReferenceText ?? this.rawReferenceText),
      confidence: confidence ?? this.confidence,
      sourcePage: sourcePage ?? this.sourcePage,
      sourceSnippet: sourceSnippet ?? this.sourceSnippet,
      needsReview: needsReview ?? this.needsReview,
      reviewReasons: reviewReasons ?? this.reviewReasons,
      userConfirmed: userConfirmed ?? this.userConfirmed,
      sectionHeading: sectionHeading ?? this.sectionHeading,
      specimen: specimen ?? this.specimen,
      printedFlag: printedFlag ?? this.printedFlag,
      matchSuggestions: matchSuggestions ?? this.matchSuggestions,
      automaticMatch: automaticMatch ?? this.automaticMatch,
      matchPending: matchPending ?? this.matchPending,
      aiRanked: aiRanked ?? this.aiRanked,
      aiRefinementStatus: aiRefinementStatus ?? this.aiRefinementStatus,
      colAligned: colAligned ?? this.colAligned,
      refIsMultiline: refIsMultiline ?? this.refIsMultiline,
      refAmbiguous: refAmbiguous ?? this.refAmbiguous,
    );
  }

  @override
  List<Object?> get props => [
    id,
    rawLabel,
    canonicalCode,
    canonicalName,
    numericValue,
    textValue,
    unit,
    refLow,
    refHigh,
    rawReferenceText,
    confidence,
    sourcePage,
    sourceSnippet,
    needsReview,
    reviewReasons,
    userConfirmed,
    sectionHeading,
    specimen,
    printedFlag,
    matchSuggestions,
    automaticMatch,
    matchPending,
    aiRanked,
    aiRefinementStatus,
  ];
}

class ParsedReportDraft extends Equatable {
  const ParsedReportDraft({
    required this.reportTitle,
    required this.vendorName,
    required this.observations,
    required this.strategyUsed,
    required this.overallConfidence,
    this.reportDate,
    this.warnings = const [],
  });

  final String reportTitle;
  final String vendorName;
  final DateTime? reportDate;
  final List<ExtractedObservationDraft> observations;
  final ExtractionStrategy strategyUsed;
  final double overallConfidence;
  final List<String> warnings;

  ParsedReportDraft copyWith({
    String? reportTitle,
    String? vendorName,
    DateTime? reportDate,
    bool clearReportDate = false,
    List<ExtractedObservationDraft>? observations,
    ExtractionStrategy? strategyUsed,
    double? overallConfidence,
    List<String>? warnings,
  }) {
    return ParsedReportDraft(
      reportTitle: reportTitle ?? this.reportTitle,
      vendorName: vendorName ?? this.vendorName,
      reportDate: clearReportDate ? null : (reportDate ?? this.reportDate),
      observations: observations ?? this.observations,
      strategyUsed: strategyUsed ?? this.strategyUsed,
      overallConfidence: overallConfidence ?? this.overallConfidence,
      warnings: warnings ?? this.warnings,
    );
  }

  @override
  List<Object?> get props => [
    reportTitle,
    vendorName,
    reportDate,
    observations,
    strategyUsed,
    overallConfidence,
    warnings,
  ];
}
