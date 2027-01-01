import 'package:phr/core/normalization/reference_range_reader.dart';

import 'dart:math';

import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/normalization/section_classifier.dart';
import 'package:phr/core/normalization/specimen.dart';
import 'package:phr/core/normalization/unit_parser.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/ingestion/domain/pdf_document_models.dart';
import 'package:phr/features/parsing/domain/loinc_alias_fast_path.dart';
import 'package:phr/features/parsing/domain/multi_line_range_parser.dart';
import 'package:phr/features/parsing/domain/numeric_date_order.dart';
import 'package:phr/features/parsing/domain/page_section_tracker.dart';
import 'package:phr/features/parsing/domain/page_structure.dart';
import 'package:phr/features/parsing/domain/page_structure_reader.dart';
import 'package:phr/features/parsing/domain/parsed_report_draft.dart';
import 'package:phr/core/normalization/patient_demographics.dart';
import 'package:phr/features/parsing/domain/report_extractor.dart';
import 'package:phr/features/parsing/domain/report_text_utils.dart';
import 'package:phr/features/parsing/domain/spatial_page_text_formatter.dart';
import 'package:phr/core/normalization/reference_range_tiers.dart';

const scannedPagesIncompleteTextWarning =
    'One or more PDF pages appear scanned and may have incomplete text.';

class HeuristicReportExtractor implements ReportExtractor {
  const HeuristicReportExtractor(
    this._normalizer, {
    this.clock,
    this.defaultDateOrder = NumericDateOrder.dayFirst,
  });

  final MetricNormalizer _normalizer;
  final DateTime Function()? clock;
  final NumericDateOrder defaultDateOrder;

  @override
  String get extractorId => 'heuristic_baseline';

  @override
  ExtractionStrategy get strategy => ExtractionStrategy.heuristic;

  @override
  bool get isAvailable => true;

  @override
  Future<Result<ParsedReportDraft>> extract(
    IngestedPdfDocument document, {
    PatientDemographics? patient,
  }) async {
    if (document.pages.isEmpty) {
      return const Failure(
        ParsingFailure(
          'Cannot extract report from empty PDF document.',
          code: AppFailureCode.pdfEmptyDocument,
        ),
      );
    }

    final allPageLines = <({int pageNumber, String line})>[];
    for (final page in document.pages) {
      for (final line in _extractPageLines(page)) {
        allPageLines.add((pageNumber: page.pageNumber, line: line));
      }
    }

    if (allPageLines.isEmpty) {
      return const Failure(
        ParsingFailure(
          'No readable text lines found in PDF document.',
          code: AppFailureCode.pdfNoReadableLines,
        ),
      );
    }

    final plainLines = allPageLines.map((e) => e.line).toList();
    final vendorName = _extractVendorName(plainLines, document.fileName);
    final today = clock?.call() ?? DateTime.now();
    final reportDate = ReportTextUtils.extractReportDate(
      plainLines,
      dateOrder: ReportTextUtils.numericDateOrderOf(
        plainLines,
        fallback: defaultDateOrder,
      ),
      today: today,
    );
    final reportTitle = _extractReportTitle(plainLines, document.fileName);

    final asOf = reportDate ?? today;
    final filteredPages = PageSectionTracker.filterRepeatedBlocks(
      document.pages,
    );
    final observations = <ExtractedObservationDraft>[];
    final pageTexts = <int, String>{};
    for (final page in filteredPages) {
      pageTexts[page.pageNumber] = page.fullText;
      observations.addAll(
        extractPageObservations(
          page,
          indexOffset: observations.length,
          patient: patient,
          asOf: asOf,
        ),
      );
    }
    final deduped = deduplicateSummaryPages(observations, pageTexts: pageTexts);

    if (deduped.isEmpty) {
      return Failure(
        ParsingFailure(
          'Heuristic extractor found zero lab results in ${document.fileName}.',
        ),
      );
    }

    final avgConfidence =
        deduped.fold<double>(0, (sum, o) => sum + o.confidence) /
        deduped.length;

    return Success(
      ParsedReportDraft(
        reportTitle: reportTitle,
        vendorName: vendorName,
        reportDate: reportDate,
        observations: deduped,
        strategyUsed: ExtractionStrategy.heuristic,
        overallConfidence: double.parse(avgConfidence.toStringAsFixed(3)),
        warnings: [
          if (document.hasScannedPages) scannedPagesIncompleteTextWarning,
        ],
      ),
    );
  }

  List<ExtractedObservationDraft> extractPageObservations(
    IngestedPdfPage page, {
    int indexOffset = 0,
    PatientDemographics? patient,
    DateTime? asOf,
  }) {
    final effectiveAsOf = asOf ?? (clock?.call() ?? DateTime.now());
    if (page.blocks.isNotEmpty) {
      final blockObservations = _extractBlockPageObservations(
        page,
        indexOffset: indexOffset,
        patient: patient,
        asOf: effectiveAsOf,
      );
      if (blockObservations.isNotEmpty) return blockObservations;
    }
    return _extractTextPageObservations(
      page,
      indexOffset: indexOffset,
      patient: patient,
      asOf: effectiveAsOf,
    );
  }

  List<ExtractedObservationDraft> _extractBlockPageObservations(
    IngestedPdfPage page, {
    int indexOffset = 0,
    PatientDemographics? patient,
    DateTime? asOf,
  }) {
    final structureReader = PageStructureReader(
      testCodeOf: (name, unit) =>
          _normalizer.resolveMetricWithContext(name, unit: unit)?.loincCode ??
          LoincAliasFastPath.resolve(label: name, unit: unit),
    );
    final visualLines = structureReader.inReadingOrder(
      SpatialPageTextFormatter.groupBlocksIntoRows(
        page,
        yTolerance: 4.5,
        groupByMidY: true,
      ),
    );
    if (visualLines.isEmpty) return const [];
    final lineTexts = visualLines
        .map((ln) => ln.map((b) => b.text).join(' ').trim())
        .toList();
    if (PageSectionTracker.isLikelyNonLabPage(lineTexts)) {
      return const [];
    }

    final lineHeight = _estimateLineHeight(visualLines);
    final structure = structureReader.read(visualLines);
    final tracked = PageSectionTracker.detectSectionsAndSpecimen(
      lineTexts,
      kinds: [for (final line in structure) line.kind],
    );
    final observations = <ExtractedObservationDraft>[];
    bool isNextRow(List<NormalizedPdfBlock> blocks) =>
        structure[visualLines.indexOf(blocks)].kind == LineKind.result;

    var i = 0;
    while (i < visualLines.length) {
      final txt = lineTexts[i];
      if (txt.isEmpty) {
        i++;
        continue;
      }
      if (MultiLineRangeParser.isRefTableHeadingLine(txt)) {
        final table = MultiLineRangeParser.parseMultiAnalyteRefTable(
          visualLines,
          i,
          lineHeight: lineHeight,
        );
        if (table.consumed > 0) {
          _backfillFromRefTable(
            observations,
            table.analyteClauses,
            patient: patient,
            asOf: asOf,
          );
          i += table.consumed;
          continue;
        }
      }
      final line = structure[i];
      final row = line.kind == LineKind.result
          ? _parseRow(
              line,
              namePrefix: i > 0 && structure[i - 1].kind == LineKind.namePrefix
                  ? structure[i - 1].textOf(ColumnRole.name)
                  : null,
            )
          : null;
      if (row == null) {
        i++;
        continue;
      }

      var consumed = 0;
      while (i + consumed + 1 < structure.length &&
          structure[i + consumed + 1].kind == LineKind.continuation) {
        consumed++;
        _mergeContinuation(row, line, structure[i + consumed]);
      }

      var refAmbiguous = false;
      var refIsMultiline = false;
      final refCol = line.rangeColumn;
      if (row.rawRef == null) {
        final blockRef = MultiLineRangeParser.collectBelowRowRefBlock(
          visualLines,
          i + consumed,
          refColXRange: refCol,
          lineHeight: lineHeight,
          isNextAnalyte: isNextRow,
        );
        if (blockRef.clauses.isNotEmpty) {
          refIsMultiline = true;
          final picked = ReferenceRangeReader.readClauses(
            blockRef.clauses,
            patient: patient,
            asOf: asOf,
          );
          if (picked.rawText != null) {
            row.refLow = picked.low;
            row.refHigh = picked.high;
            row.rawRef = picked.rawText;
            refAmbiguous = picked.isAmbiguous;
          }
          consumed += blockRef.consumed;
        }
      } else {
        final blockRef = refCol != null
            ? MultiLineRangeParser.collectBelowRowRefBlock(
                visualLines,
                i + consumed,
                refColXRange: refCol,
                lineHeight: lineHeight,
                isNextAnalyte: isNextRow,
                sameColumnOnly: !line.isUnderHeader,
              )
            : (clauses: const <RefClause>[], consumed: 0);
        if (blockRef.clauses.isNotEmpty) {
          refIsMultiline = true;
          final inlineClauses = ReferenceRangeReader.splitInline(row.rawRef!);
          final combined = [
            for (final ic in inlineClauses)
              RefClause(
                text: ic.text,
                xLeft: refCol!.left,
                xRight: refCol.right,
              ),
            ...blockRef.clauses,
          ];
          final picked = ReferenceRangeReader.readClauses(
            combined,
            patient: patient,
            asOf: asOf,
          );
          if (picked.rawText != null) {
            row.refLow = picked.low;
            row.refHigh = picked.high;
            row.rawRef = picked.rawText;
            refAmbiguous = picked.isAmbiguous;
          }
          consumed += blockRef.consumed;
        } else {
          final picked = ReferenceRangeReader.read(
            row.rawRef!,
            patient: patient,
            asOf: asOf,
          );
          if (picked.rawText != null) {
            row.refLow = picked.low;
            row.refHigh = picked.high;
            row.rawRef = picked.rawText;
            refAmbiguous = picked.isAmbiguous;
          }
        }
      }

      final section = tracked.lineSections[i];
      final specimen = tracked.lineSpecimens[i];
      observations.add(
        _buildObservation(
          index: indexOffset + observations.length + 1,
          label: row.name,
          numericValue: row.numericValue,
          textValue: row.textValue,
          rawUnit: row.unit,
          refLow: row.refLow,
          refHigh: row.refHigh,
          rawReferenceText: row.rawRef,
          pageNumber: page.pageNumber,
          sourceSnippet: txt,
          printedFlag: row.flag,
          sectionHeading: section,
          specimen: specimen,
          needsReview: refAmbiguous,
          reviewReasons: refAmbiguous
              ? const [ReferenceRangeReader.confirmRangeReason]
              : const [],
          colAligned: line.isUnderHeader,
          refIsMultiline: refIsMultiline,
          refAmbiguous: refAmbiguous,
        ),
      );
      i += 1 + consumed;
    }
    return observations;
  }

  List<ExtractedObservationDraft> _extractTextPageObservations(
    IngestedPdfPage page, {
    int indexOffset = 0,
    PatientDemographics? patient,
    DateTime? asOf,
  }) {
    final observations = <ExtractedObservationDraft>[];
    final lines = _extractPageLines(page);
    if (PageSectionTracker.isLikelyNonLabPage(lines)) {
      return const [];
    }
    final tracked = PageSectionTracker.detectSectionsAndSpecimen(lines);
    var methodBeforeValue = false;
    for (var i = 0; i < lines.length; i++) {
      if (MultiLineRangeParser.isRefTableHeadingLine(lines[i])) {
        continue;
      }
      if (_isTableHeader(lines[i])) {
        methodBeforeValue = _methodBeforeValueOf(lines[i]) ?? methodBeforeValue;
      }
      final section = tracked.lineSections[i];
      final specimen = tracked.lineSpecimens[i];
      final parsed = _parseLine(
        lines[i],
        pageNumber: page.pageNumber,
        index: indexOffset + observations.length + 1,
        methodBeforeValue: methodBeforeValue,
        sectionHeading: section,
        specimen: specimen,
      );
      if (parsed == null) continue;
      if (parsed.refLow != null ||
          parsed.refHigh != null ||
          parsed.rawReferenceText != null) {
        final rawRef = parsed.rawReferenceText;
        if (rawRef != null) {
          final tiers = ReferenceRangeTiers.readWithLinesBelow(
            rawRef,
            lines,
            i,
          );
          i += tiers?.consumed ?? 0;
          final picked =
              tiers?.range ??
              ReferenceRangeReader.read(rawRef, patient: patient, asOf: asOf);
          if (picked.rawText != null) {
            observations.add(
              parsed.copyWith(
                refLow: picked.low,
                clearRefLow: picked.low == null,
                refHigh: picked.high,
                clearRefHigh: picked.high == null,
                rawReferenceText: picked.rawText,
                needsReview: parsed.needsReview || picked.isAmbiguous,
                refAmbiguous: picked.isAmbiguous,
                reviewReasons: picked.isAmbiguous
                    ? [
                        ...parsed.reviewReasons,
                        ReferenceRangeReader.confirmRangeReason,
                      ]
                    : parsed.reviewReasons,
              ),
            );
            continue;
          }
        }
        observations.add(parsed);
        continue;
      }
      final below = ReportTextUtils.rangeBelowRow(
        lines,
        i,
        patient: patient,
        asOf: asOf,
      );
      i += below?.consumed ?? 0;
      observations.add(
        below?.text == null
            ? parsed
            : parsed.copyWith(
                refLow: below!.low,
                refHigh: below.high,
                rawReferenceText: below.text,
                needsReview: parsed.needsReview || below.isAmbiguous,
                refAmbiguous: below.isAmbiguous,
                reviewReasons: below.isAmbiguous
                    ? [
                        ...parsed.reviewReasons,
                        ReferenceRangeReader.confirmRangeReason,
                      ]
                    : parsed.reviewReasons,
                confidence: min(
                  0.95,
                  double.parse((parsed.confidence + 0.10).toStringAsFixed(2)),
                ),
              ),
      );
    }
    return observations;
  }

  /// Drops duplicate summary-page rows in favor of richer detail-page rows.
  /// Untitled pages must repeat >= 50% of rows across >= 2 distinct later pages
  /// so sibling single-panel pages are not collapsed.
  static List<ExtractedObservationDraft> deduplicateSummaryPages(
    List<ExtractedObservationDraft> observations, {
    Map<int, String> pageTexts = const {},
  }) {
    if (observations.length <= 1) return observations;

    final byPage = <int, List<int>>{};
    final byVal = <String, List<int>>{};
    for (var i = 0; i < observations.length; i++) {
      final o = observations[i];
      byPage.putIfAbsent(o.sourcePage, () => []).add(i);
      final vk = _obsValKey(o);
      if (vk != 'n:' && vk != 't:') {
        byVal.putIfAbsent(vk, () => []).add(i);
      }
    }
    if (byPage.length <= 1) return observations;

    final pageNums = byPage.keys.toList()..sort();
    final summaryPages = <int>{};
    final laterMatches = <int, List<int>>{};

    for (final pnum in pageNums) {
      final idxs = byPage[pnum]!;
      final headerTxt = (pageTexts[pnum] ?? '').toLowerCase();
      final prefix = headerTxt.length > 400
          ? headerTxt.substring(0, 400)
          : headerTxt;
      final isTitledSummary =
          prefix.contains('test summary') ||
          prefix.contains('smart report') ||
          prefix.contains('health summary') ||
          prefix.contains('summary report');

      var repeatedOnLater = 0;
      final laterPagesHit = <int>{};
      for (final idx in idxs) {
        final o = observations[idx];
        final vk = _obsValKey(o);
        final matches = (byVal[vk] ?? const <int>[])
            .where(
              (mIdx) =>
                  observations[mIdx].sourcePage > pnum &&
                  _summaryLabelsMatch(o.rawLabel, observations[mIdx].rawLabel),
            )
            .toList();
        if (matches.isNotEmpty) {
          repeatedOnLater++;
          laterMatches[idx] = matches;
          for (final mIdx in matches) {
            laterPagesHit.add(observations[mIdx].sourcePage);
          }
        }
      }

      if (isTitledSummary && repeatedOnLater >= 2) {
        summaryPages.add(pnum);
      } else if (idxs.length >= 3 &&
          (repeatedOnLater / idxs.length) >= 0.5 &&
          laterPagesHit.length >= 2) {
        summaryPages.add(pnum);
      }
    }

    if (summaryPages.isEmpty) return observations;

    final drop = <int>{};
    for (final pnum in summaryPages) {
      for (final idx in byPage[pnum]!) {
        final matches = laterMatches[idx];
        if (matches == null || matches.isEmpty) continue;
        final detail = matches
            .where((m) => !summaryPages.contains(observations[m].sourcePage))
            .toList();
        final candidates = detail.isNotEmpty ? detail : matches;
        candidates.sort((a, b) {
          final ra = _obsRichness(observations[a]);
          final rb = _obsRichness(observations[b]);
          if (ra != rb) return rb.compareTo(ra);
          return observations[b].sourcePage.compareTo(
            observations[a].sourcePage,
          );
        });
        if (_obsRichness(observations[candidates.first]) >=
            _obsRichness(observations[idx])) {
          drop.add(idx);
        }
      }
    }

    if (drop.isEmpty) return observations;
    return [
      for (var i = 0; i < observations.length; i++)
        if (!drop.contains(i)) observations[i],
    ];
  }

  static String _obsValKey(ExtractedObservationDraft o) {
    if (o.numericValue != null) {
      return 'n:${o.numericValue!.toStringAsFixed(3)}';
    }
    return 't:${normalizeMetricLabel(o.textValue ?? '')}';
  }

  static int _obsRichness(ExtractedObservationDraft o) {
    var score = 0;
    if (o.unit != null && o.unit!.isNotEmpty) score += 2;
    if (o.rawReferenceText != null || o.refLow != null || o.refHigh != null) {
      score += 3;
    }
    if (o.canonicalCode != null) score += 1;
    return score;
  }

  static bool _summaryLabelsMatch(String a, String b) {
    final na = normalizeMetricLabel(a);
    final nb = normalizeMetricLabel(b);
    if (na.isEmpty || nb.isEmpty) return false;
    if (na == nb) return true;
    final short = na.length <= nb.length ? na : nb;
    final long = na.length <= nb.length ? nb : na;
    if (long.contains(short) &&
        (short.length >= 4 ||
            RegExp('\\b${RegExp.escape(short)}\\b').hasMatch(long))) {
      return true;
    }
    final ta = na.split(' ').toSet();
    final tb = nb.split(' ').toSet();
    if (ta.isNotEmpty &&
        tb.isNotEmpty &&
        ta.intersection(tb).length / max(ta.length, tb.length) >= 0.6) {
      return true;
    }
    final acA = _extractParenAcronyms(a);
    final acB = _extractParenAcronyms(b);
    return acA.isNotEmpty && acB.isNotEmpty && acA.intersection(acB).isNotEmpty;
  }

  static Set<String> _extractParenAcronyms(String text) {
    return RegExp(r'\(([A-Za-z][A-Za-z0-9\-]{1,10})\)')
        .allMatches(text)
        .map((m) => m.group(1)!.toLowerCase().replaceAll('-', ''))
        .toSet();
  }

  List<String> _extractPageLines(IngestedPdfPage page) =>
      SpatialPageTextFormatter.formatPageLines(page);

  /// Whether a table header such as "TEST NAME   TECHNOLOGY   VALUE   UNITS"
  /// prints a method column between the test name and the value, or null for
  /// a header line with no value column, such as "Bio. Ref. Interval. :".
  bool? _methodBeforeValueOf(String header) {
    final cells = header
        .trim()
        .split(RegExp(r'\s{2,}|\||\t'))
        .map(
          (c) => c
              .toLowerCase()
              .split(RegExp(r'[^a-z]+'))
              .where((w) => w.isNotEmpty)
              .toSet(),
        )
        .toList();
    final methodColumn = cells.indexWhere(
      (words) => words.intersection(_methodHeaderWords).isNotEmpty,
    );
    final valueColumn = cells.indexWhere(
      (words) => words.intersection(_valueHeaderWords).isNotEmpty,
    );
    if (valueColumn < 0) return null;
    return methodColumn > 0 && valueColumn > methodColumn;
  }

  static const _methodHeaderWords = {'method', 'methodology', 'technology'};
  static const _valueHeaderWords = {'value', 'result', 'results', 'observed'};

  ExtractedObservationDraft? _parseLine(
    String rawLine, {
    required int pageNumber,
    required int index,
    bool methodBeforeValue = false,
    String? sectionHeading,
    Specimen specimen = Specimen.unknown,
  }) {
    final line = rawLine.trim();
    if (ReportTextUtils.isIgnoredNonDataLine(line) ||
        ReportTextUtils.isTableHeaderLine(line)) {
      return null;
    }

    if (line.contains('|')) {
      return _parseDelimitedColumns(
        line.split('|'),
        rawLine: line,
        pageNumber: pageNumber,
        index: index,
        methodBeforeValue: methodBeforeValue,
        sectionHeading: sectionHeading,
        specimen: specimen,
      );
    }

    if (line.contains('\t')) {
      return _parseDelimitedColumns(
        line.split('\t'),
        rawLine: line,
        pageNumber: pageNumber,
        index: index,
        methodBeforeValue: methodBeforeValue,
        sectionHeading: sectionHeading,
        specimen: specimen,
      );
    }

    final multiSpaceColumns = line.split(RegExp(r'\s{2,}'));
    if (multiSpaceColumns.length >= 2) {
      final parsed = _parseDelimitedColumns(
        multiSpaceColumns,
        rawLine: line,
        pageNumber: pageNumber,
        index: index,
        methodBeforeValue: methodBeforeValue,
        sectionHeading: sectionHeading,
        specimen: specimen,
      );
      if (parsed != null) return parsed;
    }

    final colonIndex = line.indexOf(':');
    if (colonIndex > 0) {
      final beforeColon = line.substring(0, colonIndex).trim();
      final afterColon = line.substring(colonIndex + 1).trim();
      if (_isValidLabel(beforeColon) && afterColon.isNotEmpty) {
        return _parseKeyValuePair(
          label: beforeColon,
          valuePart: afterColon,
          rawLine: line,
          pageNumber: pageNumber,
          index: index,
          sectionHeading: sectionHeading,
          specimen: specimen,
        );
      }
    }

    return _parseSingleSpacedRow(
      line,
      pageNumber: pageNumber,
      index: index,
      sectionHeading: sectionHeading,
      specimen: specimen,
    );
  }

  ExtractedObservationDraft? _parseDelimitedColumns(
    List<String> rawCells, {
    required String rawLine,
    required int pageNumber,
    required int index,
    bool methodBeforeValue = false,
    String? sectionHeading,
    Specimen specimen = Specimen.unknown,
  }) {
    final cells = rawCells
        .map((c) => c.trim())
        .where((c) => c.isNotEmpty)
        .toList();
    if (cells.length < 2) return null;

    final label = cells.first;
    if (!_isValidLabel(label) ||
        _interpTierLabelRegex.hasMatch(label) ||
        _labelRangeComparatorRegex.hasMatch(label)) {
      return null;
    }

    var rest = cells.sublist(1);
    if (methodBeforeValue && rest.length >= 2 && !_isValueCell(rest.first)) {
      rest = rest.sublist(1);
    }
    String? printedFlag = ReportTextUtils.attachedFlagOf(rest.first);
    final valueToken = _stripAbnormalFlag(rest.first);
    if (valueToken.isEmpty) return null;

    double? numericValue;
    String? textValue;
    String? inlineUnit;

    final isCountRange = ReportTextUtils.isCountRange(valueToken);
    final numMatch = isCountRange
        ? null
        : ReportTextUtils.numberPrefixRegex.firstMatch(valueToken);
    if (numMatch != null) {
      numericValue = ReferenceRangeReader.parseFlexibleNumber(
        numMatch.group(1)!,
      );
      final trailing = _stripAbnormalFlag((numMatch.group(2) ?? '').trim());
      if (trailing.isNotEmpty && !_looksLikeRange(trailing)) {
        if (!_looksLikeUnit(trailing)) return null;
        inlineUnit = trailing;
      }
    } else if (isCountRange) {
      textValue = valueToken;
    } else if (ReportTextUtils.isStatusText(valueToken)) {
      textValue = _normalizeQualitative(valueToken);
    } else {
      return null;
    }

    String? unit = inlineUnit;
    double? refLow;
    double? refHigh;
    String? rawRangeText;

    for (var i = 1; i < rest.length; i++) {
      if (ReportTextUtils.isAbnormalFlagCell(rest[i])) {
        printedFlag ??= rest[i].trim().toUpperCase();
        continue;
      }
      final cell = _stripAbnormalFlag(rest[i]);
      if (cell.isEmpty) continue;
      final parsedRange = ReferenceRangeReader.expression(cell);
      if (parsedRange.hasLimits) {
        refLow ??= parsedRange.low;
        refHigh ??= parsedRange.high;
        rawRangeText ??= cell;
        continue;
      }
      if (unit == null &&
          !ReportTextUtils.isStatusText(cell) &&
          !ReportTextUtils.flagTokenRegex.hasMatch(cell) &&
          _looksLikeUnit(cell)) {
        unit = cell;
      } else if (rawRangeText == null &&
          ReportTextUtils.isExpectedStatus(cell)) {
        rawRangeText = cell;
      }
    }
    if (isCountRange && unit != null) {
      textValue = '$textValue $unit';
      unit = null;
    }
    if (isCountRange &&
        ReportTextUtils.isUnitlessCountRange(textValue!, null)) {
      return null;
    }

    if (unit == null &&
        numMatch != null &&
        (numMatch.group(2) ?? '').isNotEmpty) {
      final candidate = _stripAbnormalFlag(numMatch.group(2)!);
      final embeddedRange = ReferenceRangeReader.expression(candidate);
      if (embeddedRange.hasLimits) {
        refLow ??= embeddedRange.low;
        refHigh ??= embeddedRange.high;
        rawRangeText ??= candidate;
      }
    }

    return _buildObservation(
      index: index,
      label: label,
      numericValue: numericValue,
      textValue: textValue,
      rawUnit: unit,
      refLow: refLow,
      refHigh: refHigh,
      rawReferenceText: rawRangeText,
      pageNumber: pageNumber,
      sourceSnippet: rawLine,
      printedFlag: printedFlag,
      sectionHeading: sectionHeading,
      specimen: specimen,
    );
  }

  ExtractedObservationDraft? _parseKeyValuePair({
    required String label,
    required String valuePart,
    required String rawLine,
    required int pageNumber,
    required int index,
    String? sectionHeading,
    Specimen specimen = Specimen.unknown,
  }) {
    final extractedRange = ReportTextUtils.extractTrailingBracketedRange(
      valuePart,
    );
    var working = extractedRange.remaining;
    final refLow = extractedRange.refLow;
    final refHigh = extractedRange.refHigh;
    final rawRangeText = extractedRange.rawReferenceText;

    final printedFlag = ReportTextUtils.attachedFlagOf(working);
    working = _stripAbnormalFlag(working);
    if (working.isEmpty) return null;

    double? numericValue;
    String? textValue;
    String? unit;

    final isCountRange = ReportTextUtils.isCountRange(working);
    final numMatch = isCountRange
        ? null
        : ReportTextUtils.numberPrefixRegex.firstMatch(working);
    if (numMatch != null) {
      numericValue = ReferenceRangeReader.parseFlexibleNumber(
        numMatch.group(1)!,
      );
      final trailing = _stripAbnormalFlag((numMatch.group(2) ?? '').trim());
      if (trailing.isNotEmpty) {
        if (!_looksLikeUnit(trailing)) return null;
        unit = trailing;
      }
    } else if (isCountRange) {
      if (ReportTextUtils.isUnitlessCountRange(working, null)) return null;
      textValue = working;
    } else if (ReportTextUtils.isStatusText(working)) {
      textValue = _normalizeQualitative(working);
    } else {
      return null;
    }

    return _buildObservation(
      index: index,
      label: label,
      numericValue: numericValue,
      textValue: textValue,
      rawUnit: unit,
      refLow: refLow,
      refHigh: refHigh,
      rawReferenceText: rawRangeText,
      pageNumber: pageNumber,
      sourceSnippet: rawLine,
      printedFlag: printedFlag,
      sectionHeading: sectionHeading,
      specimen: specimen,
    );
  }

  ExtractedObservationDraft? _parseSingleSpacedRow(
    String line, {
    required int pageNumber,
    required int index,
    String? sectionHeading,
    Specimen specimen = Specimen.unknown,
  }) {
    final match = RegExp(
      r'^([A-Za-z][A-Za-z0-9\s\-/().]{1,45}?)\s+([+-]?\d+(?:\.\d+)?)\s*(?:H|L|HIGH|LOW|\*)?\s+(.+)$',
      caseSensitive: false,
    ).firstMatch(line);
    if (match == null) return null;

    final label = match.group(1)!.trim();
    if (!_isValidLabel(label)) return null;
    final value = ReferenceRangeReader.parseFlexibleNumber(match.group(2)!);
    final split = _splitUnitAndRangeTail(match.group(3)!.trim());
    if (value == null || split == null) return null;

    final tail = split.tail;
    if (ReportTextUtils.continuesBand(tail)) return null;
    final parsedRange = ReferenceRangeReader.expression(tail);

    return _buildObservation(
      index: index,
      label: label,
      numericValue: value,
      rawUnit: split.unit,
      refLow: parsedRange.low,
      refHigh: parsedRange.high,
      rawReferenceText: parsedRange.hasLimits ? tail : null,
      pageNumber: pageNumber,
      sourceSnippet: line,
      sectionHeading: sectionHeading,
      specimen: specimen,
    );
  }

  ({String unit, String tail})? _splitUnitAndRangeTail(String afterValue) {
    if (afterValue.isEmpty) return null;
    final tokens = afterValue.split(RegExp(r'\s+'));
    for (var k = tokens.length; k >= 2; k--) {
      final candidate = tokens.sublist(0, k).join(' ');
      if (UnitParser.looksLikeUnit(candidate) && !_looksLikeRange(candidate)) {
        return (unit: candidate, tail: tokens.sublist(k).join(' '));
      }
    }
    final first = tokens.first;
    if (_looksLikeUnit(first) && !_looksLikeRange(first)) {
      return (unit: first, tail: tokens.sublist(1).join(' '));
    }
    return null;
  }

  ExtractedObservationDraft _buildObservation({
    required int index,
    required String label,
    required int pageNumber,
    required String sourceSnippet,
    double? numericValue,
    String? textValue,
    String? rawUnit,
    double? refLow,
    double? refHigh,
    String? rawReferenceText,
    String? printedFlag,
    String? sectionHeading,
    Specimen specimen = Specimen.unknown,
    bool needsReview = false,
    List<String> reviewReasons = const [],
    bool colAligned = false,
    bool refIsMultiline = false,
    bool refAmbiguous = false,
  }) {
    specimen = const SectionClassifier().specimenOf(
      label,
      sampleType: specimen,
    );
    final normalizedUnit = rawUnit != null && rawUnit.isNotEmpty
        ? UnitNormalizer.canonicalize(rawUnit)
        : null;
    final normalizedMetric = _normalizer.resolveMetricWithContext(
      label,
      unit: normalizedUnit,
      specimen: specimen,
    );

    var confidence = 0.60;
    if (normalizedMetric != null) confidence += 0.15;
    if (normalizedUnit != null || textValue != null) confidence += 0.10;
    if (refLow != null || refHigh != null) confidence += 0.10;
    confidence = min(0.95, double.parse(confidence.toStringAsFixed(2)));

    return ExtractedObservationDraft(
      id: 'draft-obs-$pageNumber-$index',
      rawLabel: label,
      canonicalCode: normalizedMetric?.loincCode,
      canonicalName: normalizedMetric?.canonicalName,
      numericValue: numericValue,
      textValue: textValue,
      unit: normalizedUnit,
      refLow: refLow,
      refHigh: refHigh,
      rawReferenceText: rawReferenceText,
      confidence: confidence,
      sourcePage: pageNumber,
      sourceSnippet: sourceSnippet,
      printedFlag: printedFlag,
      sectionHeading: sectionHeading,
      specimen: specimen,
      needsReview: needsReview,
      reviewReasons: reviewReasons,
      colAligned: colAligned,
      refIsMultiline: refIsMultiline,
      refAmbiguous: refAmbiguous,
    );
  }

  double _estimateLineHeight(List<List<NormalizedPdfBlock>> visualLines) {
    final dys = <double>[];
    for (var i = 1; i < visualLines.length; i++) {
      final dy = visualLines[i].first.top - visualLines[i - 1].first.top;
      if (dy > 0 && dy <= 30.0) dys.add(dy);
    }
    if (dys.isEmpty) return 12.0;
    dys.sort();
    return dys[dys.length ~/ 2];
  }

  static final RegExp _countRangeRegex = RegExp(
    r'^(\d+\s*[-–—]\s*\d+)(?:\s+(/\s*[a-zA-Z]+))?$',
  );
  static final RegExp _interpTierLabelRegex = RegExp(
    r'^(?:pre-?diabetic|pre-?diabetes|diabetic|diabetes|non-?diabetic|normal|borderline|desirable|elevated|extreme\s+risk|very\s+high\s+risk|high\s+risk|low\s+risk|average\s+risk|moderate\s+risk|risk|deficiency|insufficiency|sufficiency|toxicity|optimal|near\s+optimal|borderline\s+high|very\s+high|good\s+control|fair\s+control|poor\s+control|unsatisfactory\s+control|mild\s+decrease|severe\s+decrease|kidney\s+failure|adults?|males?|females?)$',
    caseSensitive: false,
  );
  static final RegExp _labelRangeComparatorRegex = RegExp(
    r'[<>]=?\s*\d|[≤≥]\s*\d|^\d+(?:\.\d+)?\s*[-–—]\s*\d+',
  );
  static final RegExp _riskTierHeadingLabelRegex = RegExp(
    r'\brisk\s+(?:group|category|level|tier|stratification)\b',
    caseSensitive: false,
  );
  static final RegExp _interpTierPrefixWithNumRegex = RegExp(
    r'^(?:desirable|borderline\s+high|near\s+optimal|optimal|very\s+high|high|low|normal|deficiency|insufficiency|sufficiency|toxicity|prediabetes|prediabetic|diabetes|diabetic)\s+(?:[<>]=?|[≤≥]|\d)',
    caseSensitive: false,
  );

  bool _isValidBlockLabel(String label) {
    final s = label.trim();
    if (!_isValidLabel(s)) return false;
    if (_interpTierLabelRegex.hasMatch(s) ||
        _labelRangeComparatorRegex.hasMatch(s) ||
        _riskTierHeadingLabelRegex.hasMatch(s) ||
        _interpTierPrefixWithNumRegex.hasMatch(s) ||
        ReportTextUtils.isMethodName(s)) {
      return false;
    }
    if (MultiLineRangeParser.isStopCueLine(s) ||
        MultiLineRangeParser.isRefCueLine(s)) {
      return false;
    }
    return true;
  }

  static String _normalizeRefTableKey(String raw) {
    final stripped = raw.replaceAll(
      RegExp(r'\(\s*(?:%|[a-zA-Zµμ]+(?:/[a-zA-Z0-9µμ.]+)?)\s*\)'),
      ' ',
    );
    return normalizeMetricLabel(stripped);
  }

  void _backfillFromRefTable(
    List<ExtractedObservationDraft> observations,
    Map<String, List<RefClause>> analyteClauses, {
    PatientDemographics? patient,
    DateTime? asOf,
  }) {
    if (observations.isEmpty || analyteClauses.isEmpty) return;
    final headerEntries = [
      for (final entry in analyteClauses.entries)
        if (entry.value.isNotEmpty)
          (key: _normalizeRefTableKey(entry.key), clauses: entry.value),
    ];
    if (headerEntries.isEmpty) return;

    for (var idx = 0; idx < observations.length; idx++) {
      final obs = observations[idx];
      if (obs.rawReferenceText != null ||
          obs.refLow != null ||
          obs.refHigh != null) {
        continue;
      }
      final obsKey = _normalizeRefTableKey(obs.rawLabel);
      if (obsKey.isEmpty) continue;
      final obsIsRatio = obsKey.contains('ratio') || obs.rawLabel.contains('/');
      final obsIsNonHdl = obsKey.contains('non hdl');
      final obsIsVldl = obsKey.contains('vldl');

      List<RefClause>? matched;
      for (final h in headerEntries) {
        if (h.key.isEmpty) continue;
        final headerIsRatio = h.key.contains('ratio');
        if (obsIsRatio != headerIsRatio) continue;
        if (obsIsNonHdl && (h.key == 'hdl' || h.key == 'ldl')) continue;
        if (obsIsVldl && (h.key == 'ldl' || h.key == 'hdl')) continue;

        final exact = obsKey == h.key;
        final obsStartsWithHeader = obsKey.startsWith('${h.key} ');
        final headerStartsWithObs =
            obsKey.length >= 4 && h.key.startsWith('$obsKey ');
        if (exact || obsStartsWithHeader || headerStartsWithObs) {
          matched = h.clauses;
          break;
        }
      }
      if (matched == null) continue;

      final picked = ReferenceRangeReader.readClauses(
        matched,
        patient: patient,
        asOf: asOf,
      );
      if (picked.rawText == null) continue;

      final reasons =
          picked.isAmbiguous &&
              !obs.reviewReasons.contains(
                ReferenceRangeReader.confirmRangeReason,
              )
          ? [...obs.reviewReasons, ReferenceRangeReader.confirmRangeReason]
          : obs.reviewReasons;
      observations[idx] = obs.copyWith(
        refLow: picked.low,
        refHigh: picked.high,
        rawReferenceText: picked.rawText,
        refIsMultiline: true,
        refAmbiguous: picked.isAmbiguous,
        needsReview: obs.needsReview || picked.isAmbiguous,
        reviewReasons: reasons,
      );
    }
  }

  ({double? numVal, String? textVal, String? inlineUnit, String? flag, bool ok})
  _parseBlockValueToken(String rawVal) {
    final flag = ReportTextUtils.attachedFlagOf(rawVal);
    final cleaned = _stripAbnormalFlag(rawVal);
    if (cleaned.isEmpty) {
      return (
        numVal: null,
        textVal: null,
        inlineUnit: null,
        flag: flag,
        ok: false,
      );
    }
    final cntMatch = _countRangeRegex.firstMatch(cleaned);
    if (cntMatch != null) {
      final unit = cntMatch.group(2)?.replaceAll(RegExp(r'\s+'), '');
      return (
        numVal: null,
        textVal: cntMatch.group(1)!.replaceAll(' ', ''),
        inlineUnit: unit,
        flag: flag,
        ok: true,
      );
    }
    if (ReportTextUtils.isStatusText(cleaned)) {
      return (
        numVal: null,
        textVal: _normalizeQualitative(cleaned),
        inlineUnit: null,
        flag: flag,
        ok: true,
      );
    }
    if (RegExp(r'\d\s*[-–—]\s*\d').hasMatch(cleaned) ||
        RegExp(r'\d/\d/\d').hasMatch(cleaned)) {
      return (
        numVal: null,
        textVal: null,
        inlineUnit: null,
        flag: flag,
        ok: false,
      );
    }
    final numMatch = ReportTextUtils.numberPrefixRegex.firstMatch(cleaned);
    if (numMatch != null) {
      final numVal = ReferenceRangeReader.parseFlexibleNumber(
        numMatch.group(1)!,
      );
      if (numVal == null) {
        return (
          numVal: null,
          textVal: null,
          inlineUnit: null,
          flag: flag,
          ok: false,
        );
      }
      final rest = (numMatch.group(2) ?? '').trim();
      String? inlineUnit;
      if (rest.isNotEmpty) {
        final restClean = _stripAbnormalFlag(rest);
        if (restClean.isNotEmpty && _looksLikeUnit(restClean)) {
          inlineUnit = restClean;
        } else if (restClean.isNotEmpty) {
          return (
            numVal: null,
            textVal: null,
            inlineUnit: null,
            flag: flag,
            ok: false,
          );
        }
      }
      return (
        numVal: numVal,
        textVal: null,
        inlineUnit: inlineUnit,
        flag: flag,
        ok: true,
      );
    }
    return (
      numVal: null,
      textVal: null,
      inlineUnit: null,
      flag: flag,
      ok: false,
    );
  }

  /// Reads a row by the header's columns. A header without a reference column
  /// would put printed ranges into its unit column, so it is not used.
  static final RegExp _rangeThenUnitRegex = RegExp(
    r'^(\d+(?:\.\d+)?\s*[-–—]\s*\d+(?:\.\d+)?)\s+(\S.*)$',
  );

  /// Splits "6.8 - 10.9 fL" into its range and its unit.
  ({String range, String unit})? _splitTrailingUnit(String refText) {
    final match = _rangeThenUnitRegex.firstMatch(refText);
    if (match == null || !_looksLikeUnit(match.group(2)!)) return null;
    return (range: match.group(1)!, unit: match.group(2)!);
  }

  static final RegExp _unitTokenRegex = RegExp(r'^(?=.*[A-Za-zµμ%])\S+$');

  _ParsedBlockRow? _parseRow(PageLine line, {String? namePrefix}) {
    final nameTxt = [
      ?namePrefix,
      line.textOf(ColumnRole.name),
    ].join(' ').trim();
    final value = line.withRole(ColumnRole.value).first;
    final units = line.withRole(ColumnRole.unit).map((cell) => cell.text);
    final unitTxt = units.firstWhere(
      _looksLikeUnit,
      orElse: () => units.firstOrNull ?? '',
    );
    var refTxt = line.rangeText;
    final flagTxt = line.textOf(ColumnRole.flag);

    if (!_isValidBlockLabel(nameTxt)) return null;
    var parsedVal = _parseBlockValueToken(value.text);
    if (!parsedVal.ok && value.isResultText) {
      parsedVal = (
        numVal: null,
        textVal: _stripAbnormalFlag(value.text),
        inlineUnit: null,
        flag: parsedVal.flag,
        ok: true,
      );
    }
    if (!parsedVal.ok) return null;

    var unit = parsedVal.inlineUnit;
    var flag = parsedVal.flag;
    if (unitTxt.isNotEmpty) {
      final uFlag = ReportTextUtils.attachedFlagOf(unitTxt);
      flag ??= uFlag;
      final uClean = _stripAbnormalFlag(unitTxt);
      if (_looksLikeUnit(uClean)) {
        unit = uClean;
      } else if (unit == null &&
          ReferenceRangeReader.expression(uClean).isReference &&
          refTxt.isEmpty) {
        refTxt = uClean;
      }
    }

    double? refLow;
    double? refHigh;
    String? rawRef;
    if (unit == null && parsedVal.numVal != null) {
      final split = _splitTrailingUnit(refTxt);
      if (split != null) {
        refTxt = split.range;
        unit = split.unit;
      }
    }
    if (refTxt.isNotEmpty) {
      final parsedRef = ReferenceRangeReader.expression(refTxt);
      if (parsedRef.isReference) {
        refLow = parsedRef.low;
        refHigh = parsedRef.high;
        rawRef = refTxt;
      } else if (_looksLikeUnit(refTxt) && unit == null) {
        unit = refTxt;
      }
    }
    if (flagTxt.isNotEmpty && ReportTextUtils.isAbnormalFlagCell(flagTxt)) {
      flag ??= flagTxt.toUpperCase();
    }
    if (parsedVal.textVal != null &&
        ReportTextUtils.isUnitlessCountRange(parsedVal.textVal!, unit)) {
      return null;
    }

    if (unit == null && _unitTokenRegex.hasMatch(unitTxt)) unit = unitTxt;

    return _ParsedBlockRow(
      name: nameTxt,
      numericValue: parsedVal.numVal,
      textValue: parsedVal.textVal,
      unit: unit,
      refLow: refLow,
      refHigh: refHigh,
      rawRef: rawRef,
      flag: flag,
    );
  }

  static void _mergeContinuation(
    _ParsedBlockRow row,
    PageLine rowLine,
    PageLine line,
  ) {
    row.name = '${row.name} ${line.textOf(ColumnRole.name)}'.trim();
    final rest = line.textOf(ColumnRole.unit);
    if (rest.isEmpty) return;
    final unit = row.unit ?? rowLine.textOf(ColumnRole.unit);
    row.unit = unit.endsWith('/') ? '$unit$rest' : '$unit $rest';
  }

  bool _looksLikeRange(String text) =>
      ReferenceRangeReader.expression(text).hasLimits;

  bool _isValueCell(String cell) {
    final value = _stripAbnormalFlag(cell);
    return ReportTextUtils.numberPrefixRegex.hasMatch(value) ||
        ReportTextUtils.isCountRange(value) ||
        ReportTextUtils.isStatusText(value);
  }

  bool _looksLikeUnit(String text) => ReportTextUtils.looksLikeUnit(text);

  String _stripAbnormalFlag(String raw) =>
      ReportTextUtils.stripAbnormalFlag(raw);

  String _normalizeQualitative(String raw) =>
      ReportTextUtils.normalizeQualitative(raw);

  bool _isTableHeader(String line) => ReportTextUtils.isTableHeaderLine(line);

  bool _isValidLabel(String label) => ReportTextUtils.isValidLabel(label);

  String _extractVendorName(List<String> lines, String fileName) {
    final vendorHint = RegExp(
      r'\b(lab|labs|laboratory|diagnostics|diagnostic|clinic|hospital|'
      r'medical|pathology|health|quest|labcorp|synlab)\b',
      caseSensitive: false,
    );
    for (final line in lines.take(8)) {
      if (ReportTextUtils.metadataKeyRegex.hasMatch(line)) continue;
      if (vendorHint.hasMatch(line)) {
        return line
            .replaceFirst(
              RegExp(
                r'\s+(laboratory\s+report|lab\s+report)$',
                caseSensitive: false,
              ),
              '',
            )
            .trim();
      }
    }
    for (final line in lines.take(4)) {
      if (!ReportTextUtils.metadataKeyRegex.hasMatch(line) &&
          !_isTableHeader(line) &&
          line.length >= 3 &&
          line.length <= 60) {
        return line;
      }
    }
    return ReportTextUtils.stemFromFileName(fileName);
  }

  String _extractReportTitle(List<String> lines, String fileName) =>
      ReportTextUtils.extractReportTitle(lines, fileName);
}

class _ParsedBlockRow {
  _ParsedBlockRow({
    required this.name,
    this.numericValue,
    this.textValue,
    this.unit,
    this.refLow,
    this.refHigh,
    this.rawRef,
    this.flag,
  });

  String name;
  double? numericValue;
  String? textValue;
  String? unit;
  double? refLow;
  double? refHigh;
  String? rawRef;
  String? flag;
}
