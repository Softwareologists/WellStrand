import 'package:phr/core/normalization/section_classifier.dart';
import 'package:phr/core/normalization/specimen.dart';
import 'package:phr/core/normalization/reference_range_reader.dart';

import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/ingestion/domain/pdf_document_models.dart';
import 'package:phr/features/parsing/domain/heuristic_report_extractor.dart';
import 'package:phr/features/parsing/domain/layout_fingerprinter.dart';
import 'package:phr/features/parsing/domain/layout_template_models.dart';
import 'package:phr/features/parsing/domain/numeric_date_order.dart';
import 'package:phr/features/parsing/domain/page_section_tracker.dart';
import 'package:phr/features/parsing/domain/parsed_report_draft.dart';
import 'package:phr/core/normalization/patient_demographics.dart';
import 'package:phr/features/parsing/domain/report_extractor.dart';
import 'package:phr/features/parsing/domain/report_text_utils.dart';
import 'package:phr/features/parsing/domain/spatial_page_text_formatter.dart';
import 'package:phr/core/normalization/reference_range_tiers.dart';

/// Reads the pages whose layout was saved from an earlier report.
///
/// The saved layout decides which pages match and carries the test codes and
/// units confirmed for that lab. The rows of a page with word positions come
/// from the page structure, as on a first import, unless the saved columns
/// name other values as the results.
class LearnedTemplateExtractor implements PartialPageExtractor {
  const LearnedTemplateExtractor({
    required this.fingerprinter,
    required this.repository,
    required this.normalizer,
    this.clock,
    this.defaultDateOrder = NumericDateOrder.dayFirst,
  });

  final LayoutFingerprinter fingerprinter;
  final LayoutTemplateRepository repository;
  final MetricNormalizer normalizer;
  final DateTime Function()? clock;
  final NumericDateOrder defaultDateOrder;

  static final RegExp _numberWithOptionalUnitRegex = RegExp(
    r'^([+-]?\d+(?:\.\d+)?)(?:\s+([A-Za-z%/\^\*\d.\[\]]+))?$',
  );

  @override
  String get extractorId => 'learned_template';

  @override
  ExtractionStrategy get strategy => ExtractionStrategy.learnedTemplate;

  @override
  bool get isAvailable => true;

  @override
  Future<Result<ParsedReportDraft>> extract(
    IngestedPdfDocument document, {
    PatientDemographics? patient,
  }) async {
    final partialResult = await extractPartial(document, patient: patient);
    if (partialResult is Failure<PartialExtractionResult>) {
      return Failure(partialResult.error);
    }

    final partial = (partialResult as Success<PartialExtractionResult>).value;
    final matchedDraft = partial.matchedDraft;
    if (matchedDraft == null || matchedDraft.observations.isEmpty) {
      return Failure(
        ParsingFailure(
          partial.warnings.isNotEmpty
              ? partial.warnings.join(' | ')
              : 'No learned layout template matched ${document.fileName}.',
        ),
      );
    }

    if (partial.remainingPageNumbers.isNotEmpty) {
      return Failure(
        ParsingFailure(
          'Template matched partial document; pages '
          '${partial.remainingPageNumbers.join(', ')} require fallback extraction.',
        ),
      );
    }

    return Success(matchedDraft);
  }

  @override
  Future<Result<PartialExtractionResult>> extractPartial(
    IngestedPdfDocument document, {
    PatientDemographics? patient,
  }) async {
    if (document.pages.isEmpty) {
      return const Failure(
        ParsingFailure('Cannot extract report from empty PDF document.'),
      );
    }

    final pageFingerprints = fingerprinter.fingerprintPages(document);
    String? vendorSignature;
    for (final fp in pageFingerprints.values) {
      if (fp != null) {
        vendorSignature = fp.vendorSignature;
        break;
      }
    }

    final nonBlankPages = <int>[];
    for (final page in document.pages) {
      if (SpatialPageTextFormatter.formatPageLines(page).isNotEmpty) {
        nonBlankPages.add(page.pageNumber);
      }
    }

    if (vendorSignature == null) {
      return Success(
        PartialExtractionResult(
          matchedDraft: null,
          remainingPageNumbers: nonBlankPages,
        ),
      );
    }

    final vendorResult = await repository.findByVendorSignature(
      vendorSignature,
    );
    if (vendorResult is Failure<VendorLayoutTemplates?>) {
      return Failure(vendorResult.error);
    }
    final vendorTemplates =
        (vendorResult as Success<VendorLayoutTemplates?>).value;
    if (vendorTemplates == null) {
      return Success(
        PartialExtractionResult(
          matchedDraft: null,
          remainingPageNumbers: nonBlankPages,
        ),
      );
    }

    final today = clock?.call() ?? DateTime.now();
    final dateOrder = ReportTextUtils.numericDateOrderOf(
      document.pages.expand(SpatialPageTextFormatter.formatPageLines),
      fallback: defaultDateOrder,
    );
    DateTime? extractDate(List<String> lines) =>
        ReportTextUtils.extractReportDate(
          lines,
          dateOrder: dateOrder,
          today: today,
        );

    Map<int, List<ExtractedObservationDraft>>? structureRows;
    final matchedObservations = <ExtractedObservationDraft>[];
    final remainingPageNumbers = <int>[];
    final warnings = <String>[];
    final firstPageTopLines = <String>[];
    final matchedPageTopLines = <String>[];
    DateTime? docReportDate;
    for (final page in document.pages) {
      if (page.pageNumber == 1) {
        final top = SpatialPageTextFormatter.formatPageLines(page).take(25);
        firstPageTopLines.addAll(top);
        docReportDate = extractDate(firstPageTopLines);
        break;
      }
    }

    for (final page in document.pages) {
      final lines = SpatialPageTextFormatter.formatPageLines(page);
      if (page.pageNumber == 1 && firstPageTopLines.isEmpty) {
        firstPageTopLines.addAll(lines.take(25));
      }
      if (lines.isEmpty) continue;
      final asOf = docReportDate ?? extractDate(lines) ?? today;

      final fp = pageFingerprints[page.pageNumber];
      if (fp == null) {
        remainingPageNumbers.add(page.pageNumber);
        continue;
      }

      final pageTemplate = vendorTemplates.findPageTemplate(fp.layoutHash);
      if (pageTemplate == null) {
        remainingPageNumbers.add(page.pageNumber);
        continue;
      }

      if (pageTemplate.delimiter != fp.delimiter ||
          (pageTemplate.delimiter != TemplateDelimiter.colonKeyValue &&
              pageTemplate.expectedColumnCount != fp.columnCount) ||
          !_listsEqual(pageTemplate.headerColumns, fp.headerColumns)) {
        remainingPageNumbers.add(page.pageNumber);
        continue;
      }

      final pageObservations = <ExtractedObservationDraft>[];
      final lineSpecimens = PageSectionTracker.detectSectionsAndSpecimen(lines)
          .lineSpecimens;
      var pageCandidateRows = 0;

      var startIndex = 0;
      if (pageTemplate.headerColumns.isNotEmpty) {
        final headerIdx = lines.indexWhere(
          (ln) => LayoutFingerprinter.isTableHeaderLine(ln),
        );
        if (headerIdx >= 0) {
          startIndex = headerIdx + 1;
        }
      }

      for (var i = startIndex; i < lines.length; i++) {
        final line = lines[i].trim();
        if (LayoutFingerprinter.isIgnoredNonDataLine(line) ||
            LayoutFingerprinter.isTableHeaderLine(line)) {
          continue;
        }
        if (LayoutFingerprinter.normalizeLabel(line) == fp.vendorSignature) {
          continue;
        }

        if (pageTemplate.delimiter == TemplateDelimiter.colonKeyValue ||
            pageTemplate.columnMapping.isKeyValueFormat) {
          final colonIdx = line.indexOf(':');
          if (colonIdx <= 0) continue;
          pageCandidateRows++;
          final parsed = _parseKeyValueLine(
            line: line,
            pageNumber: page.pageNumber,
            index: matchedObservations.length + pageObservations.length + 1,
            pageTemplate: pageTemplate,
            labelRules: vendorTemplates.labelRules,
          );
          if (parsed != null) {
            final below = _rangeBelow(
              parsed,
              lines,
              i,
              patient: patient,
              asOf: asOf,
            );
            pageObservations.add(
              _withSpecimen(below.observation, lineSpecimens[i]),
            );
            i += below.consumed;
          }
          continue;
        }

        final cells = LayoutFingerprinter.splitRowCells(
          line,
          pageTemplate.delimiter,
        );
        if (cells.length < 2) continue;
        pageCandidateRows++;

        final parsed = _parseTabularCells(
          cells: cells,
          rawLine: line,
          pageNumber: page.pageNumber,
          index: matchedObservations.length + pageObservations.length + 1,
          pageTemplate: pageTemplate,
          labelRules: vendorTemplates.labelRules,
          patient: patient,
          asOf: asOf,
        );
        if (parsed != null) {
          final below = _rangeBelow(
            parsed,
            lines,
            i,
            patient: patient,
            asOf: asOf,
          );
          pageObservations.add(
            _withSpecimen(below.observation, lineSpecimens[i]),
          );
          i += below.consumed;
        }
      }

      final pageParsedRows = pageObservations.length;
      final matchRatio = pageCandidateRows == 0
          ? 1.0
          : pageParsedRows / pageCandidateRows;
      if (pageParsedRows == 0 ||
          (pageCandidateRows >= 2 && matchRatio < 0.60)) {
        warnings.add(
          'Page ${page.pageNumber}: structural drift detected '
          '($pageParsedRows/$pageCandidateRows rows matched template "${vendorTemplates.vendorName}").',
        );
        remainingPageNumbers.add(page.pageNumber);
        continue;
      }

      if (page.blocks.isEmpty) {
        matchedObservations.addAll(pageObservations);
      } else {
        structureRows ??= await _structureRowsOf(document, patient);
        matchedObservations.addAll(
          _withStructure(
            pageObservations,
            structureRows[page.pageNumber] ?? const [],
            vendorTemplates.labelRules,
          ),
        );
      }
      if (matchedPageTopLines.isEmpty) {
        matchedPageTopLines.addAll(lines.take(25));
      }
    }

    if (matchedObservations.isEmpty) {
      return Success(
        PartialExtractionResult(
          matchedDraft: null,
          remainingPageNumbers: remainingPageNumbers,
          warnings: warnings,
        ),
      );
    }

    final topLines = firstPageTopLines.isNotEmpty
        ? firstPageTopLines
        : matchedPageTopLines;
    final reportDate = extractDate(topLines);
    final reportTitle = _extractReportTitle(topLines, document.fileName);
    final avgConfidence =
        matchedObservations.fold<double>(0, (sum, o) => sum + o.confidence) /
        matchedObservations.length;

    return Success(
      PartialExtractionResult(
        matchedDraft: ParsedReportDraft(
          reportTitle: reportTitle,
          vendorName: vendorTemplates.vendorName,
          reportDate: reportDate,
          observations: matchedObservations,
          strategyUsed: ExtractionStrategy.learnedTemplate,
          overallConfidence: double.parse(avgConfidence.toStringAsFixed(3)),
          warnings: warnings,
        ),
        remainingPageNumbers: remainingPageNumbers,
        warnings: warnings,
      ),
    );
  }

  Future<Map<int, List<ExtractedObservationDraft>>> _structureRowsOf(
    IngestedPdfDocument document,
    PatientDemographics? patient,
  ) async {
    final result = await HeuristicReportExtractor(
      normalizer,
      clock: clock,
      defaultDateOrder: defaultDateOrder,
    ).extract(document, patient: patient);
    final rows = <int, List<ExtractedObservationDraft>>{};
    if (result is Success<ParsedReportDraft>) {
      for (final row in result.value.observations) {
        (rows[row.sourcePage] ??= []).add(row);
      }
    }
    return rows;
  }

  /// The [structure] rows of a page with the codes and units confirmed for
  /// them, or the rows read by the saved columns when most of those name
  /// another value as the result of the same test.
  static List<ExtractedObservationDraft> _withStructure(
    List<ExtractedObservationDraft> saved,
    List<ExtractedObservationDraft> structure,
    Map<String, LearnedLabelRule> labelRules,
  ) {
    if (structure.isEmpty) return saved;
    var agreeing = 0;
    var differing = 0;
    final rows = <ExtractedObservationDraft>[];
    for (final row in structure) {
      final label = LayoutFingerprinter.normalizeLabel(row.rawLabel);
      final sameTest = [
        for (final other in saved)
          if (label.startsWith(
            LayoutFingerprinter.normalizeLabel(other.rawLabel),
          ))
            other,
      ];
      if (sameTest.isNotEmpty) {
        sameTest.any(
              (other) =>
                  other.numericValue == row.numericValue &&
                  other.textValue == row.textValue,
            )
            ? agreeing++
            : differing++;
      }
      final rule =
          labelRules[label] ??
          [
            for (final other in sameTest)
              if (_isSameLine(other, row))
                labelRules[LayoutFingerprinter.normalizeLabel(other.rawLabel)],
          ].nonNulls.firstOrNull;
      final code = rule?.canonicalCode ?? row.canonicalCode;
      final unit = row.unit ?? rule?.defaultUnit;
      rows.add(
        row.copyWith(
          canonicalCode: code,
          canonicalName: rule?.canonicalName,
          unit: unit,
          confidence: _confidenceOf(
            hasCode: code != null,
            hasUnit: unit != null || row.textValue != null,
          ),
        ),
      );
    }
    return differing > agreeing ? saved : rows;
  }

  /// Whether both rows were read from one printed line, where the name of [row]
  /// may go on below it.
  static bool _isSameLine(
    ExtractedObservationDraft saved,
    ExtractedObservationDraft row,
  ) {
    String words(String? line) => (line ?? '').replaceAll(RegExp(r'\s+'), '');
    return words(saved.sourceSnippet) == words(row.sourceSnippet);
  }

  static double _confidenceOf({required bool hasCode, required bool hasUnit}) =>
      (92 + (hasCode ? 3 : 0) + (hasUnit ? 2 : 0)) / 100;

  static ExtractedObservationDraft _withSpecimen(
    ExtractedObservationDraft parsed,
    Specimen printed,
  ) => parsed.copyWith(
    specimen: const SectionClassifier().specimenOf(
      parsed.rawLabel,
      sampleType: printed,
    ),
  );

  /// Adds the range printed under the row at [rowIndex] when the row has none
  /// or prints only its first tier, and counts the lines it takes so they are not read as rows.
  static ({ExtractedObservationDraft observation, int consumed}) _rangeBelow(
    ExtractedObservationDraft parsed,
    List<String> lines,
    int rowIndex, {
    PatientDemographics? patient,
    DateTime? asOf,
  }) {
    if (parsed.refLow != null ||
        parsed.refHigh != null ||
        parsed.rawReferenceText != null) {
      final tiers = ReferenceRangeTiers.readWithLinesBelow(
        parsed.rawReferenceText ?? '',
        lines,
        rowIndex,
      );
      if (tiers == null) return (observation: parsed, consumed: 0);
      return (
        observation: _withRange(parsed, tiers.range),
        consumed: tiers.consumed,
      );
    }
    final below = ReportTextUtils.rangeBelowRow(
      lines,
      rowIndex,
      patient: patient,
      asOf: asOf,
    );
    if (below == null) return (observation: parsed, consumed: 0);
    return (
      observation: below.text == null
          ? parsed
          : _withRange(parsed, (
              low: below.low,
              high: below.high,
              rawText: below.text,
              isAmbiguous: below.isAmbiguous,
            )),
      consumed: below.consumed,
    );
  }

  static ExtractedObservationDraft _withRange(
    ExtractedObservationDraft parsed,
    PickedRange range,
  ) {
    const reason = ReferenceRangeReader.confirmRangeReason;
    return parsed.copyWith(
      refLow: range.low,
      clearRefLow: range.low == null,
      refHigh: range.high,
      clearRefHigh: range.high == null,
      rawReferenceText: range.rawText,
      needsReview: parsed.needsReview || range.isAmbiguous,
      refAmbiguous: range.isAmbiguous,
      reviewReasons: range.isAmbiguous && !parsed.reviewReasons.contains(reason)
          ? [...parsed.reviewReasons, reason]
          : parsed.reviewReasons,
    );
  }

  ExtractedObservationDraft? _parseTabularCells({
    required List<String> cells,
    required String rawLine,
    required int pageNumber,
    required int index,
    required LearnedPageTemplate pageTemplate,
    required Map<String, LearnedLabelRule> labelRules,
    PatientDemographics? patient,
    DateTime? asOf,
  }) {
    final mapping = pageTemplate.columnMapping;
    if (mapping.labelColumn >= cells.length ||
        mapping.valueColumn >= cells.length ||
        cells.length > pageTemplate.expectedColumnCount + 1) {
      return null;
    }

    final label = cells[mapping.labelColumn].trim();
    if (!_isValidLabel(label)) return null;

    var printedFlag = ReportTextUtils.attachedFlagOf(
      cells[mapping.valueColumn],
    );
    final rawValueCell = _stripFlag(cells[mapping.valueColumn]);
    final isCountRange = ReportTextUtils.isCountRange(rawValueCell);
    if (rawValueCell.isEmpty ||
        (!isCountRange &&
            ReportTextUtils.rangePatternRegex.hasMatch(rawValueCell))) {
      return null;
    }
    for (var i = 0; i < cells.length; i++) {
      if (i != mapping.valueColumn &&
          ReportTextUtils.isAbnormalFlagCell(cells[i])) {
        printedFlag ??= cells[i].trim().toUpperCase();
      }
    }

    double? numericValue;
    String? textValue;
    String? inlineUnit;

    final numMatch = isCountRange
        ? null
        : _numberWithOptionalUnitRegex.firstMatch(rawValueCell);
    if (numMatch != null) {
      numericValue = double.tryParse(numMatch.group(1)!);
      final trailing = (numMatch.group(2) ?? '').trim();
      if (trailing.isNotEmpty) {
        if ((mapping.valueIncludesUnit || mapping.unitColumn == null) &&
            _looksLikeUnit(trailing)) {
          inlineUnit = trailing;
        } else {
          return null;
        }
      }
    } else if (isCountRange) {
      textValue = rawValueCell;
    } else if (ReportTextUtils.isStatusText(rawValueCell)) {
      textValue = _normalizeQualitative(rawValueCell);
    } else {
      return null;
    }

    if (numericValue == null && textValue == null) return null;

    String? rawUnit = inlineUnit;
    if (rawUnit == null &&
        mapping.unitColumn != null &&
        mapping.unitColumn! < cells.length) {
      final candidateUnit = _stripFlag(cells[mapping.unitColumn!]);
      if (candidateUnit.isNotEmpty &&
          candidateUnit != '-' &&
          candidateUnit.toUpperCase() != 'N/A' &&
          !ReportTextUtils.flagTokenRegex.hasMatch(candidateUnit)) {
        if (!_looksLikeUnit(candidateUnit)) return null;
        rawUnit = candidateUnit;
      }
    }

    if (isCountRange &&
        ReportTextUtils.isUnitlessCountRange(rawValueCell, rawUnit)) {
      return null;
    }

    double? refLow;
    double? refHigh;
    String? rawRefText;
    var refAmbiguous = false;
    if (mapping.referenceColumn != null &&
        mapping.referenceColumn! < cells.length) {
      final candidateRef = cells[mapping.referenceColumn!].trim();
      if (candidateRef.isNotEmpty && candidateRef != '-') {
        final picked = ReferenceRangeReader.read(
          candidateRef,
          patient: patient,
          asOf: asOf,
        );
        if (picked.rawText != null) {
          refLow = picked.low;
          refHigh = picked.high;
          rawRefText = picked.rawText;
          refAmbiguous = picked.isAmbiguous;
        } else if (ReportTextUtils.isStatusText(candidateRef)) {
          rawRefText = candidateRef;
        }
      }
    }

    return _buildObservation(
      index: index,
      label: label,
      numericValue: numericValue,
      textValue: textValue,
      rawUnit: rawUnit,
      refLow: refLow,
      refHigh: refHigh,
      rawReferenceText: rawRefText,
      pageNumber: pageNumber,
      sourceSnippet: rawLine,
      labelRules: labelRules,
      printedFlag: printedFlag,
      needsReview: refAmbiguous,
      refAmbiguous: refAmbiguous,
      reviewReasons: refAmbiguous
          ? const [ReferenceRangeReader.confirmRangeReason]
          : const [],
    );
  }

  ExtractedObservationDraft? _parseKeyValueLine({
    required String line,
    required int pageNumber,
    required int index,
    required LearnedPageTemplate pageTemplate,
    required Map<String, LearnedLabelRule> labelRules,
  }) {
    final colonIdx = line.indexOf(':');
    if (colonIdx <= 0) return null;

    final label = line.substring(0, colonIdx).trim();
    final extractedRange = ReportTextUtils.extractTrailingBracketedRange(
      line.substring(colonIdx + 1),
    );
    var working = extractedRange.remaining;
    final refLow = extractedRange.refLow;
    final refHigh = extractedRange.refHigh;
    final rawRefText = extractedRange.rawReferenceText;

    final printedFlag = ReportTextUtils.attachedFlagOf(working);
    working = _stripFlag(working);
    final isCountRange = ReportTextUtils.isCountRange(working);
    if (working.isEmpty ||
        (!isCountRange &&
            ReportTextUtils.rangePatternRegex.hasMatch(working))) {
      return null;
    }

    double? numericValue;
    String? textValue;
    String? rawUnit;

    final numMatch = isCountRange
        ? null
        : _numberWithOptionalUnitRegex.firstMatch(working);
    if (numMatch != null) {
      numericValue = double.tryParse(numMatch.group(1)!);
      final trailing = (numMatch.group(2) ?? '').trim();
      if (trailing.isNotEmpty) {
        if (!_looksLikeUnit(trailing)) return null;
        rawUnit = trailing;
      }
    } else if (isCountRange) {
      if (ReportTextUtils.isUnitlessCountRange(working, null)) return null;
      textValue = working;
    } else if (ReportTextUtils.isStatusText(working)) {
      textValue = _normalizeQualitative(working);
    } else {
      return null;
    }

    final observation = _buildObservation(
      index: index,
      label: label,
      numericValue: numericValue,
      textValue: textValue,
      rawUnit: rawUnit,
      refLow: refLow,
      refHigh: refHigh,
      rawReferenceText: rawRefText,
      pageNumber: pageNumber,
      sourceSnippet: line,
      labelRules: labelRules,
      printedFlag: printedFlag,
    );
    final tiers = ReferenceRangeTiers.read(rawRefText ?? '');
    return tiers == null ? observation : _withRange(observation, tiers);
  }

  ExtractedObservationDraft _buildObservation({
    required int index,
    required String label,
    required int pageNumber,
    required String sourceSnippet,
    required Map<String, LearnedLabelRule> labelRules,
    double? numericValue,
    String? textValue,
    String? rawUnit,
    double? refLow,
    double? refHigh,
    String? rawReferenceText,
    String? printedFlag,
    bool needsReview = false,
    bool refAmbiguous = false,
    List<String> reviewReasons = const [],
  }) {
    final normLabel = LayoutFingerprinter.normalizeLabel(label);
    final rule = labelRules[normLabel];
    final resolved = normalizer.resolveMetric(label);

    final canonicalCode = rule?.canonicalCode ?? resolved?.loincCode;
    final canonicalName = rule?.canonicalName ?? resolved?.canonicalName;
    final normalizedUnit = rawUnit != null && rawUnit.isNotEmpty
        ? UnitNormalizer.canonicalize(rawUnit)
        : rule?.defaultUnit;

    return ExtractedObservationDraft(
      id: 'tpl-obs-$pageNumber-$index',
      rawLabel: label,
      canonicalCode: canonicalCode,
      canonicalName: canonicalName,
      numericValue: numericValue,
      textValue: textValue,
      unit: normalizedUnit,
      refLow: refLow,
      refHigh: refHigh,
      rawReferenceText: rawReferenceText,
      confidence: _confidenceOf(
        hasCode: canonicalCode != null,
        hasUnit: normalizedUnit != null || textValue != null,
      ),
      sourcePage: pageNumber,
      sourceSnippet: sourceSnippet,
      printedFlag: printedFlag,
      needsReview: needsReview,
      refAmbiguous: refAmbiguous,
      reviewReasons: reviewReasons,
    );
  }

  static bool _isValidLabel(String label) =>
      ReportTextUtils.isValidLabel(label);

  static bool _looksLikeUnit(String text) =>
      ReportTextUtils.looksLikeUnit(text);

  static String _stripFlag(String raw) =>
      ReportTextUtils.stripAbnormalFlag(raw);

  static String _normalizeQualitative(String raw) =>
      ReportTextUtils.normalizeQualitative(raw);

  static bool _listsEqual(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static String _extractReportTitle(List<String> lines, String fileName) =>
      ReportTextUtils.extractReportTitle(lines, fileName);
}
