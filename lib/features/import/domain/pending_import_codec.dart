import 'package:phr/core/normalization/metric_resolver.dart';
import 'package:phr/core/normalization/specimen.dart';
import 'package:phr/features/import/domain/pending_import_store.dart';
import 'package:phr/features/ingestion/domain/pdf_document_models.dart';
import 'package:phr/features/parsing/domain/parsed_report_draft.dart';

Map<String, Object?> encodeIngestedPdfDocument(IngestedPdfDocument document) {
  return {
    'fileName': document.fileName,
    'sha256': document.sha256,
    'sizeBytes': document.sizeBytes,
    'pages': [for (final page in document.pages) _encodePage(page)],
  };
}

IngestedPdfDocument decodeIngestedPdfDocument(Map<String, Object?> json) {
  return IngestedPdfDocument(
    fileName: _requireString(json, 'fileName'),
    sha256: _requireString(json, 'sha256'),
    sizeBytes: _requireInt(json, 'sizeBytes'),
    pages: [
      for (final item in _requireList(json, 'pages'))
        _decodePage(_requireMap(item, 'pages[]')),
    ],
  );
}

Map<String, Object?> encodePendingImportDraftState(
  PendingImportDraftState state,
) {
  final draft = state.draft;
  return {
    'retainPdf': state.retainPdf,
    'filterLowConfidenceOnly': state.filterLowConfidenceOnly,
    'nextManualIdCounter': state.nextManualIdCounter,
    'savedMatchCount': state.savedMatchCount,
    'markedForDeletionIds': state.markedForDeletionIds.toList(),
    'undoSnapshots': {
      for (final entry in state.undoSnapshots.entries)
        entry.key: _encodeObservation(entry.value),
    },
    'draft': {
      'reportTitle': draft.reportTitle,
      'vendorName': draft.vendorName,
      'reportDate': draft.reportDate?.toUtc().toIso8601String(),
      'strategyUsed': draft.strategyUsed.wireValue,
      'overallConfidence': draft.overallConfidence,
      'warnings': draft.warnings,
      'observations': [
        for (final obs in draft.observations) _encodeObservation(obs),
      ],
    },
  };
}

PendingImportDraftState decodePendingImportDraftState(
  Map<String, Object?> json,
) {
  final draftMap = _requireMap(json['draft'], 'draft');
  final rawDate = _optionalString(draftMap, 'reportDate');
  DateTime? reportDate;
  if (rawDate != null) {
    reportDate = DateTime.tryParse(rawDate)?.toUtc();
    if (reportDate == null) {
      throw FormatException('Invalid reportDate: $rawDate');
    }
  }
  final strategyWire = _requireString(draftMap, 'strategyUsed');
  final strategy = _decodeStrategy(strategyWire);
  final rawMarkedIds = json['markedForDeletionIds'];
  final markedForDeletionIds = rawMarkedIds == null
      ? const <String>{}
      : _requireStringList(json, 'markedForDeletionIds').toSet();
  final rawUndoSnapshots = json['undoSnapshots'];
  final undoSnapshots = rawUndoSnapshots == null
      ? const <String, ExtractedObservationDraft>{}
      : {
          for (final entry in _requireMap(
            rawUndoSnapshots,
            'undoSnapshots',
          ).entries)
            entry.key: _decodeObservation(
              _requireMap(entry.value, 'undoSnapshots[${entry.key}]'),
            ),
        };
  return PendingImportDraftState(
    retainPdf: _requireBool(json, 'retainPdf'),
    filterLowConfidenceOnly: _requireBool(json, 'filterLowConfidenceOnly'),
    nextManualIdCounter: _requireInt(json, 'nextManualIdCounter'),
    savedMatchCount: _requireInt(json, 'savedMatchCount'),
    markedForDeletionIds: markedForDeletionIds,
    undoSnapshots: undoSnapshots,
    draft: ParsedReportDraft(
      reportTitle: _requireString(draftMap, 'reportTitle'),
      vendorName: _requireString(draftMap, 'vendorName'),
      reportDate: reportDate,
      strategyUsed: strategy,
      overallConfidence: _requireDouble(draftMap, 'overallConfidence'),
      warnings: _requireStringList(draftMap, 'warnings'),
      observations: [
        for (final item in _requireList(draftMap, 'observations'))
          _decodeObservation(_requireMap(item, 'observations[]')),
      ],
    ),
  );
}

Map<String, Object?> _encodePage(IngestedPdfPage page) {
  return {
    'pageNumber': page.pageNumber,
    'width': page.width,
    'height': page.height,
    'fullText': page.fullText,
    'isLikelyScanned': page.isLikelyScanned,
    'blocks': [for (final block in page.blocks) _encodeBlock(block)],
  };
}

IngestedPdfPage _decodePage(Map<String, Object?> json) {
  return IngestedPdfPage(
    pageNumber: _requireInt(json, 'pageNumber'),
    width: _requireDouble(json, 'width'),
    height: _requireDouble(json, 'height'),
    fullText: _requireString(json, 'fullText'),
    isLikelyScanned: _requireBool(json, 'isLikelyScanned'),
    blocks: [
      for (final item in _requireList(json, 'blocks'))
        _decodeBlock(_requireMap(item, 'blocks[]')),
    ],
  );
}

Map<String, Object?> _encodeBlock(PdfTextBlock block) {
  return {
    'text': block.text,
    'left': block.left,
    'top': block.top,
    'right': block.right,
    'bottom': block.bottom,
  };
}

PdfTextBlock _decodeBlock(Map<String, Object?> json) {
  return PdfTextBlock(
    text: _requireString(json, 'text'),
    left: _requireDouble(json, 'left'),
    top: _requireDouble(json, 'top'),
    right: _requireDouble(json, 'right'),
    bottom: _requireDouble(json, 'bottom'),
  );
}

Map<String, Object?> _encodeObservation(ExtractedObservationDraft obs) {
  return {
    'id': obs.id,
    'rawLabel': obs.rawLabel,
    'canonicalCode': obs.canonicalCode,
    'canonicalName': obs.canonicalName,
    'numericValue': obs.numericValue,
    'textValue': obs.textValue,
    'unit': obs.unit,
    'refLow': obs.refLow,
    'refHigh': obs.refHigh,
    'rawReferenceText': obs.rawReferenceText,
    'confidence': obs.confidence,
    'sourcePage': obs.sourcePage,
    'sourceSnippet': obs.sourceSnippet,
    'needsReview': obs.needsReview,
    'reviewReasons': obs.reviewReasons,
    'userConfirmed': obs.userConfirmed,
    'sectionHeading': obs.sectionHeading,
    'specimen': obs.specimen.wireValue,
    'printedFlag': obs.printedFlag,
    'matchSuggestions': [
      for (final candidate in obs.matchSuggestions) _encodeCandidate(candidate),
    ],
    'automaticMatch': [
      for (final candidate in obs.automaticMatch) _encodeCandidate(candidate),
    ],
    'aiRanked': obs.aiRanked,
    'colAligned': obs.colAligned,
    'refIsMultiline': obs.refIsMultiline,
    'refAmbiguous': obs.refAmbiguous,
  };
}

ExtractedObservationDraft _decodeObservation(Map<String, Object?> json) {
  return ExtractedObservationDraft(
    id: _requireString(json, 'id'),
    rawLabel: _requireString(json, 'rawLabel'),
    canonicalCode: _optionalString(json, 'canonicalCode'),
    canonicalName: _optionalString(json, 'canonicalName'),
    numericValue: _optionalDouble(json, 'numericValue'),
    textValue: _optionalString(json, 'textValue'),
    unit: _optionalString(json, 'unit'),
    refLow: _optionalDouble(json, 'refLow'),
    refHigh: _optionalDouble(json, 'refHigh'),
    rawReferenceText: _optionalString(json, 'rawReferenceText'),
    confidence: _requireDouble(json, 'confidence'),
    sourcePage: _requireInt(json, 'sourcePage'),
    sourceSnippet: _optionalString(json, 'sourceSnippet'),
    needsReview: _requireBool(json, 'needsReview'),
    reviewReasons: _requireStringList(json, 'reviewReasons'),
    userConfirmed: _requireBool(json, 'userConfirmed'),
    sectionHeading: _optionalString(json, 'sectionHeading'),
    specimen: Specimen.fromWire(_optionalString(json, 'specimen')),
    printedFlag: _optionalString(json, 'printedFlag'),
    matchSuggestions: [
      for (final item in _requireList(json, 'matchSuggestions'))
        _decodeCandidate(_requireMap(item, 'matchSuggestions[]')),
    ],
    automaticMatch: [
      for (final item in _requireList(json, 'automaticMatch'))
        _decodeCandidate(_requireMap(item, 'automaticMatch[]')),
    ],
    aiRanked: _requireBool(json, 'aiRanked'),
    colAligned: _requireBool(json, 'colAligned'),
    refIsMultiline: _requireBool(json, 'refIsMultiline'),
    refAmbiguous: _requireBool(json, 'refAmbiguous'),
  );
}

Map<String, Object?> _encodeCandidate(MatchCandidate candidate) {
  return {
    'code': candidate.code,
    'name': candidate.name,
    'panelName': candidate.panelName,
    'tier': candidate.tier.name,
  };
}

MatchCandidate _decodeCandidate(Map<String, Object?> json) {
  final tierName = _requireString(json, 'tier');
  MatchTier? tier;
  for (final value in MatchTier.values) {
    if (value.name == tierName) {
      tier = value;
      break;
    }
  }
  if (tier == null) {
    throw FormatException('Invalid MatchTier: $tierName');
  }
  return MatchCandidate(
    code: _requireString(json, 'code'),
    name: _requireString(json, 'name'),
    panelName: _optionalString(json, 'panelName'),
    tier: tier,
  );
}

ExtractionStrategy _decodeStrategy(String wireValue) {
  for (final value in ExtractionStrategy.values) {
    if (value.wireValue == wireValue) return value;
  }
  throw FormatException('Invalid ExtractionStrategy: $wireValue');
}

String _requireString(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is String) return value;
  throw FormatException('Expected String for "$key".');
}

String? _optionalString(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value == null) return null;
  if (value is String) return value;
  throw FormatException('Expected String or null for "$key".');
}

int _requireInt(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is int) return value;
  throw FormatException('Expected int for "$key".');
}

double _requireDouble(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is num) return value.toDouble();
  throw FormatException('Expected num for "$key".');
}

double? _optionalDouble(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value == null) return null;
  if (value is num) return value.toDouble();
  throw FormatException('Expected num or null for "$key".');
}

bool _requireBool(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is bool) return value;
  throw FormatException('Expected bool for "$key".');
}

List<Object?> _requireList(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is List<Object?>) return value;
  throw FormatException('Expected List for "$key".');
}

List<String> _requireStringList(Map<String, Object?> json, String key) {
  final list = _requireList(json, key);
  return [
    for (final item in list)
      if (item is String)
        item
      else
        throw FormatException('Expected String element in "$key".'),
  ];
}

Map<String, Object?> _requireMap(Object? value, String label) {
  if (value is Map<String, Object?>) return value;
  throw FormatException('Expected Map for "$label".');
}
