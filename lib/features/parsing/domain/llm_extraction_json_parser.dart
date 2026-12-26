import 'dart:convert';
import 'dart:math';

import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/ingestion/domain/pdf_document_models.dart';
import 'package:phr/features/parsing/domain/parsed_report_draft.dart';
import 'package:phr/features/parsing/domain/report_text_utils.dart';
import 'package:phr/features/parsing/domain/spatial_page_text_formatter.dart';

class LlmExtractionJsonParser {
  const LlmExtractionJsonParser(this._normalizer);

  final MetricNormalizer _normalizer;

  static const String extractionJsonSchema = '''
{
  "type": "object",
  "additionalProperties": false,
  "required": ["observations"],
  "properties": {
    "vendorName": { "type": "string" },
    "reportTitle": { "type": "string" },
    "reportDate": { "type": "string", "format": "date" },
    "observations": {
      "type": "array",
      "items": {
        "type": "object",
        "additionalProperties": false,
        "required": ["label"],
        "properties": {
          "label": { "type": "string" },
          "numericValue": { "type": "number" },
          "textValue": { "type": "string" },
          "unit": { "type": "string" },
          "rawReferenceText": { "type": "string" },
          "refLow": { "type": "number" },
          "refHigh": { "type": "number" },
          "section": { "type": "string" },
          "flag": { "type": "string" }
        }
      }
    }
  }
}
''';

  static const String systemPrompt =
      'Extract all patient lab observations from the report text as single-line '
      'compact JSON matching {vendorName,reportTitle,reportDate,observations:'
      '[{label,numericValue,textValue,unit,rawReferenceText,refLow,refHigh,'
      'section,flag}]}. Omit absent or null fields. Ignore guideline cutoffs, '
      'interpretation prose, disclaimers, and lab/doctor metadata. Use '
      'YYYY-MM-DD for reportDate when printed. Copy the exact printed range into '
      'rawReferenceText before deriving refLow/refHigh. Put qualitative or '
      'count-range results (e.g. "Nil","1+","2-4 /hpf") in textValue. Set flag '
      'to printed H/L/* and section to the row heading. Never invent values or ranges.';

  static final RegExp _footerNoiseRegex = RegExp(
    r'^(?:scan\s+qr\s+to\s+verify|valid\s+for\s+\d+\s+days\s+from\s+release|'
    r'\d+\s+days\s+from\s+release\s+time\)?$|~+\s*end\s+of\s+report\s*~+|'
    r'please\s+correlate\s+with\s+clinical|clinically\s+tested\s+by|'
    r'accredited,?\s*nabl\b|nabl\s+certificate\b)',
    caseSensitive: false,
  );
  static final RegExp _narrativeHeadingRegex = RegExp(
    r'^(?:clinical\s+significance|kit\s+validation\s+reference|'
    r'references?|specifications?|disclaimer|interpretation|note|remarks?|'
    r'method|methodology)\s*[:\-]',
    caseSensitive: false,
  );
  static final RegExp _referenceHeadingRegex = RegExp(
    r'^(?:bio\.?\s*)?ref(?:erence|\.)?\s*(?:range|interval)?\.?\s*[:\-]*$',
    caseSensitive: false,
  );
  static final RegExp _columnSplitRegex = RegExp(r'\s{2,}|\t|\|');
  static final RegExp _pureNumberRegex = RegExp(r'^[+-]?\d+(?:\.\d+)?$');

  static bool isNarrativeBoundaryLine(String line) {
    final trimmed = line.trim();
    return _narrativeHeadingRegex.hasMatch(trimmed) ||
        _footerNoiseRegex.hasMatch(trimmed);
  }

  static bool looksLikeMeasurementRow(String line) {
    final cells = line
        .split(_columnSplitRegex)
        .map((c) => c.trim())
        .where((c) => c.isNotEmpty)
        .toList();
    if (cells.length < 2 || !ReportTextUtils.isValidLabel(cells.first)) {
      return false;
    }
    for (var i = 1; i < cells.length; i++) {
      final token = ReportTextUtils.stripAbnormalFlag(cells[i]);
      if (token.isEmpty) continue;
      if (ReportTextUtils.isStatusText(token)) return true;
      if (_pureNumberRegex.hasMatch(token) && cells.length >= 3) return true;
      final numMatch = ReportTextUtils.numberPrefixRegex.firstMatch(token);
      if (numMatch != null) {
        final trailing = ReportTextUtils.stripAbnormalFlag(
          (numMatch.group(2) ?? '').trim(),
        );
        if (trailing.isNotEmpty && ReportTextUtils.looksLikeUnit(trailing)) {
          return true;
        }
      }
    }
    return false;
  }

  /// Strips footers and narrative prose blocks from [pageText] before sending
  /// to the LLM, resuming immediately on any table header, reference heading,
  /// or tabular measurement row.
  static String compactPageTextForPrompt(String pageText) {
    final out = <String>[];
    var skippingProse = false;
    var previousBlank = false;
    for (final rawLine in pageText.split(RegExp(r'\r?\n'))) {
      final trimmed = rawLine.trim();
      if (trimmed.isEmpty) {
        if (!skippingProse && out.isNotEmpty && !previousBlank) {
          out.add('');
          previousBlank = true;
        }
        continue;
      }
      if (_footerNoiseRegex.hasMatch(trimmed) ||
          ReportTextUtils.pageFooterRegex.hasMatch(trimmed)) {
        continue;
      }
      if (skippingProse) {
        if (ReportTextUtils.isTableHeaderLine(trimmed) ||
            _referenceHeadingRegex.hasMatch(trimmed) ||
            looksLikeMeasurementRow(trimmed)) {
          skippingProse = false;
        } else {
          continue;
        }
      } else if (_narrativeHeadingRegex.hasMatch(trimmed)) {
        skippingProse = true;
        continue;
      }
      out.add(rawLine.trimRight());
      previousBlank = false;
    }
    while (out.isNotEmpty && out.last.isEmpty) {
      out.removeLast();
    }
    return out.join('\n').trim();
  }

  static String extractPageText(IngestedPdfPage page) =>
      SpatialPageTextFormatter.formatPageText(page);

  static String buildPagePrompt(
    IngestedPdfDocument document,
    IngestedPdfPage page,
  ) {
    final compacted = compactPageTextForPrompt(extractPageText(page));
    final buffer = StringBuffer()
      ..writeln('File: ${document.fileName}')
      ..writeln('--- PAGE ${page.pageNumber} ---')
      ..writeln(compacted);
    return buffer.toString().trim();
  }

  static String buildChunkPrompt(
    IngestedPdfDocument document,
    IngestedPdfPage page, {
    required String chunkText,
    required int chunkIndex,
    required int totalChunks,
  }) {
    final compacted = compactPageTextForPrompt(chunkText);
    final buffer = StringBuffer()
      ..writeln('File: ${document.fileName}')
      ..writeln(
        '--- PAGE ${page.pageNumber} CHUNK $chunkIndex/$totalChunks ---',
      )
      ..writeln(compacted);
    return buffer.toString().trim();
  }

  static String buildUserPrompt(IngestedPdfDocument document) {
    final buffer = StringBuffer()..writeln('File: ${document.fileName}');
    for (final page in document.pages) {
      buffer
        ..writeln('--- PAGE ${page.pageNumber} ---')
        ..writeln(extractPageText(page));
    }
    return buffer.toString().trim();
  }

  static String defaultTitleFromFileName(String fileName) =>
      ReportTextUtils.stemFromFileName(fileName);

  Result<ParsedReportDraft> parseResponse({
    required String rawOutput,
    required ExtractionStrategy strategy,
    required String fallbackFileName,
    int defaultPage = 1,
    bool forceDefaultPage = false,
    int observationIdOffset = 0,
    bool allowEmptyObservations = false,
  }) {
    final jsonMap = _decodeJsonObject(rawOutput);
    if (jsonMap == null) {
      return const Failure(
        ParsingFailure('Model output did not contain a valid JSON object.'),
      );
    }

    final rawObservations = jsonMap['observations'];
    if (rawObservations is! List) {
      return const Failure(
        ParsingFailure('Model output JSON missing "observations" array.'),
      );
    }

    final warnings = <String>[];
    final observations = <ExtractedObservationDraft>[];

    for (var i = 0; i < rawObservations.length; i++) {
      final entry = rawObservations[i];
      if (entry is! Map<String, Object?>) {
        warnings.add('Skipped malformed observation entry at index $i.');
        continue;
      }
      final label = _nonEmptyString(entry['label'] ?? entry['name']);
      if (label != null && ReportTextUtils.isMetadataLabel(label)) continue;

      final parsed = _parseObservationRow(
        entry,
        index: observationIdOffset + i + 1,
        defaultPage: defaultPage,
        forceDefaultPage: forceDefaultPage,
      );
      if (parsed == null) {
        warnings.add('Skipped incomplete observation entry at index $i.');
        continue;
      }
      if (parsed.numericValue == null &&
          ReportTextUtils.isUnitlessCountRange(
            parsed.textValue!,
            parsed.unit,
          )) {
        continue;
      }
      observations.add(parsed);
    }

    if (observations.isEmpty) {
      if (!allowEmptyObservations) {
        return const Failure(
          ParsingFailure('Model output contained zero valid observations.'),
        );
      }
      final rawVendor = _nonEmptyString(jsonMap['vendorName']);
      final rawTitle = _nonEmptyString(jsonMap['reportTitle']);
      final reportDate = _parseIsoDate(jsonMap['reportDate']);
      return Success(
        ParsedReportDraft(
          reportTitle: rawTitle ?? defaultTitleFromFileName(fallbackFileName),
          vendorName: rawVendor ?? 'Unknown Lab',
          reportDate: reportDate,
          observations: const [],
          strategyUsed: strategy,
          overallConfidence: 0.0,
          warnings: warnings,
        ),
      );
    }

    final avgConfidence =
        observations.fold<double>(0, (sum, o) => sum + o.confidence) /
        observations.length;

    final rawVendor = _nonEmptyString(jsonMap['vendorName']);
    final rawTitle = _nonEmptyString(jsonMap['reportTitle']);
    final reportDate = _parseIsoDate(jsonMap['reportDate']);

    return Success(
      ParsedReportDraft(
        reportTitle: rawTitle ?? defaultTitleFromFileName(fallbackFileName),
        vendorName: rawVendor ?? 'Unknown Lab',
        reportDate: reportDate,
        observations: observations,
        strategyUsed: strategy,
        overallConfidence: double.parse(avgConfidence.toStringAsFixed(3)),
        warnings: warnings,
      ),
    );
  }

  ExtractedObservationDraft? _parseObservationRow(
    Map<String, Object?> row, {
    required int index,
    required int defaultPage,
    required bool forceDefaultPage,
  }) {
    final rawLabel =
        _nonEmptyString(row['label']) ?? _nonEmptyString(row['name']);
    if (rawLabel == null) return null;

    final rawUnit = _nonEmptyString(row['unit']);
    final unitText = _parseNumberWithRowUnit(row['textValue'], rawUnit);
    final unitTextNumber = unitText?.value;
    final numericValue =
        _parseNumber(row['numericValue'] ?? row['value']) ??
        unitTextNumber ??
        (row['textValue'] is String ? _parseNumber(row['textValue']) : null);
    final textValue = numericValue == null
        ? _nonEmptyString(row['textValue'] ?? row['value'])
        : unitTextNumber != null && unitTextNumber == numericValue
        ? null
        : _nonEmptyString(row['textValue']);

    if (numericValue == null && textValue == null) return null;

    final normalizedUnit = rawUnit != null
        ? UnitNormalizer.canonicalize(rawUnit)
        : null;
    final rawRefText = _nonEmptyString(row['rawReferenceText']);
    var refLow = _parseNumber(row['refLow']);
    var refHigh = _parseNumber(row['refHigh']);
    if (refLow == null && refHigh == null && rawRefText != null) {
      final parsedRange = parseReferenceRange(rawRefText);
      if (parsedRange != null) {
        refLow = parsedRange.low;
        refHigh = parsedRange.high;
      }
    }
    var referenceText = rawRefText == null
        ? null
        : _bracketRangeEchoingValue(rawRefText, numericValue, rawUnit) ??
              rawRefText;
    if (refLow == null && refHigh == null && rawRefText == null) {
      refLow = unitText?.range?.low;
      refHigh = unitText?.range?.high;
      referenceText = unitText?.rangeText;
    }

    final rawPage = row['sourcePage'];
    final sourcePage = forceDefaultPage
        ? defaultPage
        : (rawPage is int && rawPage >= 1 ? rawPage : defaultPage);

    final resolved = _normalizer.resolveMetric(rawLabel);

    final rawConfidence = _parseNumber(row['confidence']);
    final confidence = rawConfidence != null
        ? min(1.0, max(0.0, rawConfidence))
        : (resolved != null ? 0.88 : 0.78);

    return ExtractedObservationDraft(
      id: 'llm-obs-$sourcePage-$index',
      rawLabel: rawLabel,
      canonicalCode: resolved?.loincCode,
      canonicalName: resolved?.canonicalName,
      numericValue: numericValue,
      textValue: textValue,
      unit: normalizedUnit,
      refLow: refLow,
      refHigh: refHigh,
      rawReferenceText: referenceText,
      confidence: confidence,
      sourcePage: sourcePage,
      sectionHeading: _nonEmptyString(row['section']),
      printedFlag: _nonEmptyString(row['flag'])?.toUpperCase(),
    );
  }

  Map<String, Object?>? _decodeJsonObject(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    final direct = _tryJsonMap(trimmed);
    if (direct != null) return direct;

    final fenceMatch = RegExp(
      r'```(?:json)?\s*([\s\S]*?)\s*```',
      caseSensitive: false,
    ).firstMatch(trimmed);
    if (fenceMatch != null) {
      final fenced = _tryJsonMap(fenceMatch.group(1)!);
      if (fenced != null) return fenced;
    }

    final firstBrace = trimmed.indexOf('{');
    final lastBrace = trimmed.lastIndexOf('}');
    if (firstBrace >= 0 && lastBrace > firstBrace) {
      final sliced = trimmed.substring(firstBrace, lastBrace + 1);
      final fromSlice = _tryJsonMap(sliced);
      if (fromSlice != null) return fromSlice;

      final withoutTrailingCommas = sliced.replaceAllMapped(
        RegExp(r',(\s*[}\]])'),
        (m) => m.group(1)!,
      );
      return _tryJsonMap(withoutTrailingCommas);
    }

    return null;
  }

  Map<String, Object?>? _tryJsonMap(String candidate) {
    try {
      final decoded = jsonDecode(candidate.trim());
      if (decoded is Map<String, Object?>) return decoded;
    } on FormatException {
      return null;
    }
    return null;
  }

  static ({double? low, double? high})? parseReferenceRange(String raw) =>
      ReportTextUtils.parseReferenceRange(raw);

  /// Reads text such as "22 ng/mL" as 22 when the text after the number is the row's unit.
  /// A trailing parenthesised reference range, as in "14 U (5-40)", is stripped first and returned as the range and its bracket text.
  ({double value, ({double? low, double? high})? range, String? rangeText})?
  _parseNumberWithRowUnit(Object? textValue, String? rawUnit) {
    if (textValue is! String || rawUnit == null) return null;
    var text = textValue.trim();
    ({double? low, double? high})? range;
    String? rangeText;
    final parenthesised = RegExp(r'^(.*?)\s*\(([^()]*)\)$').firstMatch(text);
    if (parenthesised != null) {
      range = parseReferenceRange(parenthesised.group(2)!);
      if (range != null) {
        text = parenthesised.group(1)!;
        rangeText = parenthesised.group(2)!.trim();
      }
    }
    final match = RegExp(r'^(\d+(?:\.\d+)?)\s*(.+)$').firstMatch(text);
    if (match == null) return null;
    final suffix = match.group(2)!.trim();
    final value = double.tryParse(match.group(1)!);
    return _matchesRowUnit(suffix, rawUnit) && value != null
        ? (value: value, range: range, rangeText: rangeText)
        : null;
  }

  bool _matchesRowUnit(String suffix, String rawUnit) =>
      suffix.toLowerCase() == rawUnit.trim().toLowerCase() ||
      UnitNormalizer.canonicalize(suffix) ==
          UnitNormalizer.canonicalize(rawUnit);

  /// Returns the bracket content of "25 ng/mL (15-150)" as "15-150" when the number equals [numericValue]
  /// and the unit, if present, matches [rawUnit]. Returns null for any other text.
  String? _bracketRangeEchoingValue(
    String rawReferenceText,
    double? numericValue,
    String? rawUnit,
  ) {
    if (numericValue == null) return null;
    final match = RegExp(r'^(\d+(?:\.\d+)?)\s*([^()]*?)\s*\(([^()]*)\)$')
        .firstMatch(rawReferenceText.trim());
    if (match == null) return null;
    if (double.tryParse(match.group(1)!) != numericValue) return null;
    final echoedUnit = match.group(2)!;
    if (echoedUnit.isNotEmpty &&
        (rawUnit == null || !_matchesRowUnit(echoedUnit, rawUnit))) {
      return null;
    }
    final bracket = match.group(3)!.trim();
    return parseReferenceRange(bracket) == null ? null : bracket;
  }

  double? _parseNumber(Object? value) {
    if (value is num) return value.toDouble();
    if (value is String) {
      final trimmed = value.trim();
      if (trimmed.isEmpty) return null;
      final stripped = trimmed.replaceFirst(RegExp(r'^[<>≤≥]=?\s*'), '');
      return double.tryParse(stripped);
    }
    return null;
  }

  String? _nonEmptyString(Object? value) {
    if (value is! String) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  DateTime? _parseIsoDate(Object? value) {
    if (value is! String) return null;
    final trimmed = value.trim();
    if (trimmed.isEmpty) return null;
    final dateOnly = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})$')
        .firstMatch(trimmed);
    if (dateOnly != null) {
      return DateTime.utc(
        int.parse(dateOnly.group(1)!),
        int.parse(dateOnly.group(2)!),
        int.parse(dateOnly.group(3)!),
      );
    }
    return DateTime.tryParse(trimmed)?.toUtc();
  }
}
