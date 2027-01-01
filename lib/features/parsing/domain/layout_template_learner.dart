import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/normalization/reference_range_reader.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/ingestion/domain/pdf_document_models.dart';
import 'package:phr/features/parsing/domain/layout_fingerprinter.dart';
import 'package:phr/features/parsing/domain/layout_template_models.dart';
import 'package:phr/features/parsing/domain/parsed_report_draft.dart';
import 'package:phr/features/parsing/domain/report_text_utils.dart';
import 'package:phr/features/parsing/domain/spatial_page_text_formatter.dart';

class LayoutTemplateLearner {
  const LayoutTemplateLearner({
    required this.fingerprinter,
    required this.repository,
  });

  final LayoutFingerprinter fingerprinter;
  final LayoutTemplateRepository repository;

  Future<Result<VendorLayoutTemplates>> learnFromConfirmedDraft({
    required IngestedPdfDocument document,
    required ParsedReportDraft confirmedDraft,
  }) async {
    if (document.pages.isEmpty) {
      return const Failure(
        ValidationFailure('Cannot learn layout template from empty PDF.'),
      );
    }
    if (confirmedDraft.observations.isEmpty) {
      return const Failure(
        ValidationFailure(
          'Cannot learn layout template from draft with zero observations.',
        ),
      );
    }

    final pageFingerprints = fingerprinter.fingerprintPages(document);
    final groupedPages = <String, List<IngestedPdfPage>>{};
    final fingerprintByHash = <String, LayoutFingerprint>{};
    String? vendorSignature;

    for (final page in document.pages) {
      final fp = pageFingerprints[page.pageNumber];
      if (fp == null) continue;
      vendorSignature ??= fp.vendorSignature;
      groupedPages.putIfAbsent(fp.layoutHash, () => []).add(page);
      fingerprintByHash.putIfAbsent(fp.layoutHash, () => fp);
    }

    if (groupedPages.isEmpty || vendorSignature == null) {
      return Failure(
        ValidationFailure(
          'Could not fingerprint layout for ${document.fileName}.',
        ),
      );
    }

    final now = DateTime.now().toUtc();
    final learnedPages = <LearnedPageTemplate>[];
    final labelRules = <String, LearnedLabelRule>{};
    final templateLabels = <String, String>{};
    AppFailure? lastFailure;

    for (final entry in groupedPages.entries) {
      final groupPages = entry.value;
      final groupFp = fingerprintByHash[entry.key]!;
      final groupPageNumbers = groupPages.map((p) => p.pageNumber).toSet();
      final groupObservations = groupedPages.length == 1
          ? confirmedDraft.observations
          : confirmedDraft.observations
                .where((o) => groupPageNumbers.contains(o.sourcePage))
                .toList();
      if (groupObservations.isEmpty) continue;

      final mappingResult = _inferColumnMapping(
        pages: groupPages,
        fingerprint: groupFp,
        observations: groupObservations,
      );
      if (mappingResult is Failure<TemplateColumnMapping>) {
        lastFailure = mappingResult.error;
        continue;
      }
      final columnMapping =
          (mappingResult as Success<TemplateColumnMapping>).value;
      for (final obs in groupObservations) {
        final label = _templateLabelOf(obs, groupFp.delimiter, columnMapping);
        if (label != null) templateLabels[obs.id] = label;
      }

      learnedPages.add(
        LearnedPageTemplate(
          pageLayoutHash: groupFp.layoutHash,
          delimiter: groupFp.delimiter,
          expectedColumnCount: groupFp.columnCount,
          headerColumns: groupFp.headerColumns,
          columnBuckets: groupFp.columnBuckets,
          columnMapping: columnMapping,
          confirmedCount: 1,
          updatedAt: now,
        ),
      );
    }

    LearnedLabelRule ruleFor(ExtractedObservationDraft obs, String key) =>
        LearnedLabelRule(
          normalizedRawLabel: key,
          canonicalCode: obs.canonicalCode,
          canonicalName: obs.canonicalName,
          defaultUnit: obs.unit,
          refLow: obs.refLow,
          refHigh: obs.refHigh,
          rawReferenceText: obs.refLow != null || obs.refHigh != null
              ? obs.rawReferenceText
              : null,
        );
    for (final obs in confirmedDraft.observations) {
      final templateLabel = templateLabels[obs.id];
      if (templateLabel != null) {
        labelRules[templateLabel] = ruleFor(obs, templateLabel);
      }
    }
    for (final obs in confirmedDraft.observations) {
      final norm = LayoutFingerprinter.normalizeLabel(obs.rawLabel);
      if (norm.isEmpty) continue;
      labelRules[norm] = ruleFor(obs, norm);
    }

    if (learnedPages.isEmpty) {
      return Failure(
        lastFailure ??
            ValidationFailure(
              'Could not learn any layout template from ${document.fileName}.',
            ),
      );
    }

    final vendorName = confirmedDraft.vendorName.trim().isNotEmpty
        ? confirmedDraft.vendorName.trim()
        : 'Unknown Lab';

    return repository.upsertVendorPageTemplates(
      vendorSignature: vendorSignature,
      vendorName: vendorName,
      pageTemplates: learnedPages,
      labelRules: labelRules,
      updatedAt: now,
    );
  }

  /// Fills each result that has no reference range with the range confirmed for
  /// the same test name on an earlier report from the same lab, and marks it
  /// for review with [reason].
  Future<ParsedReportDraft> applyRememberedRanges({
    required IngestedPdfDocument document,
    required ParsedReportDraft draft,
    required String reason,
  }) async {
    final fingerprint = fingerprinter.fingerprint(document);
    if (fingerprint == null) return draft;
    final found = await repository.findByVendorSignature(
      fingerprint.vendorSignature,
    );
    if (found is! Success<VendorLayoutTemplates?>) return draft;
    final rules = found.value?.labelRules;
    if (rules == null || rules.isEmpty) return draft;

    var changed = false;
    final observations = <ExtractedObservationDraft>[];
    for (final obs in draft.observations) {
      final rule = rules[LayoutFingerprinter.normalizeLabel(obs.rawLabel)];
      if (rule == null ||
          !rule.hasRange ||
          obs.refLow != null ||
          obs.refHigh != null) {
        observations.add(obs);
        continue;
      }
      changed = true;
      observations.add(
        obs.copyWith(
          refLow: rule.refLow,
          refHigh: rule.refHigh,
          rawReferenceText: rule.rawReferenceText,
          clearRawReferenceText: rule.rawReferenceText == null,
          needsReview: true,
          reviewReasons: [...obs.reviewReasons, reason],
        ),
      );
    }
    return changed ? draft.copyWith(observations: observations) : draft;
  }

  Result<TemplateColumnMapping> _inferColumnMapping({
    required List<IngestedPdfPage> pages,
    required LayoutFingerprint fingerprint,
    required List<ExtractedObservationDraft> observations,
  }) {
    if (fingerprint.delimiter == TemplateDelimiter.colonKeyValue) {
      return const Success(
        TemplateColumnMapping(
          labelColumn: 0,
          valueColumn: 1,
          isKeyValueFormat: true,
        ),
      );
    }

    final pageRows = <int, List<List<String>>>{};
    final allRows = <List<String>>[];
    for (final page in pages) {
      final rows = <List<String>>[];
      for (final line in SpatialPageTextFormatter.formatPageLines(page)) {
        if (LayoutFingerprinter.isIgnoredNonDataLine(line) ||
            LayoutFingerprinter.isTableHeaderLine(line)) {
          continue;
        }
        final cells = LayoutFingerprinter.splitRowCells(
          line,
          fingerprint.delimiter,
        );
        if (cells.length >= 2) {
          rows.add(cells);
          allRows.add(cells);
        }
      }
      pageRows[page.pageNumber] = rows;
    }

    final labelVotes = <int, int>{};
    final valueVotes = <int, int>{};
    final unitVotes = <int, int>{};
    final refVotes = <int, int>{};
    final flagVotes = <int, int>{};
    var inlineUnitVotes = 0;

    for (final obs in observations) {
      final targetLabel = LayoutFingerprinter.normalizeLabel(obs.rawLabel);
      if (targetLabel.isEmpty) continue;

      final candidates = pageRows[obs.sourcePage] ?? allRows;
      List<String>? matchedRow;
      int? matchedLabelCol;

      for (final row in candidates) {
        for (var i = 0; i < row.length; i++) {
          if (LayoutFingerprinter.normalizeLabel(row[i]) == targetLabel) {
            matchedRow = row;
            matchedLabelCol = i;
            break;
          }
        }
        if (matchedRow != null) break;
      }

      if (matchedRow == null && candidates != allRows) {
        for (final row in allRows) {
          for (var i = 0; i < row.length; i++) {
            if (LayoutFingerprinter.normalizeLabel(row[i]) == targetLabel) {
              matchedRow = row;
              matchedLabelCol = i;
              break;
            }
          }
          if (matchedRow != null) break;
        }
      }

      if (matchedRow == null || matchedLabelCol == null) continue;
      labelVotes[matchedLabelCol] = (labelVotes[matchedLabelCol] ?? 0) + 1;

      int? matchedValueCol;
      for (var i = 0; i < matchedRow.length; i++) {
        if (i == matchedLabelCol) continue;
        final cleaned = _stripFlag(matchedRow[i]);
        if (cleaned.isEmpty) continue;

        if (obs.numericValue != null) {
          final numMatch = ReportTextUtils.numberPrefixRegex.firstMatch(
            cleaned,
          );
          if (numMatch != null) {
            final parsedNum = double.tryParse(numMatch.group(1)!);
            if (parsedNum != null &&
                (parsedNum - obs.numericValue!).abs() <= 1e-3) {
              final trailing = _stripFlag((numMatch.group(2) ?? '').trim());
              if (trailing.isEmpty ||
                  (obs.unit != null &&
                      UnitNormalizer.canonicalize(trailing) == obs.unit)) {
                valueVotes[i] = (valueVotes[i] ?? 0) + 1;
                matchedValueCol = i;
                if (trailing.isNotEmpty) {
                  inlineUnitVotes++;
                }
                break;
              }
            }
          }
        } else if (obs.textValue != null &&
            cleaned.toLowerCase() == obs.textValue!.trim().toLowerCase()) {
          valueVotes[i] = (valueVotes[i] ?? 0) + 1;
          matchedValueCol = i;
          break;
        }
      }

      for (var i = 0; i < matchedRow.length; i++) {
        if (i == matchedLabelCol || i == matchedValueCol) continue;
        final rawCell = matchedRow[i].trim();
        final cleaned = _stripFlag(rawCell);

        if (ReportTextUtils.flagTokenRegex.hasMatch(rawCell)) {
          flagVotes[i] = (flagVotes[i] ?? 0) + 1;
          continue;
        }

        if (obs.unit != null &&
            cleaned.isNotEmpty &&
            UnitNormalizer.canonicalize(cleaned) == obs.unit) {
          unitVotes[i] = (unitVotes[i] ?? 0) + 1;
          continue;
        }

        final matchesRawRef =
            obs.rawReferenceText != null &&
            LayoutFingerprinter.normalizeLabel(cleaned) ==
                LayoutFingerprinter.normalizeLabel(obs.rawReferenceText!);
        var matchesNumericRef = false;
        if (!matchesRawRef && (obs.refLow != null || obs.refHigh != null)) {
          final parsedRange = ReferenceRangeReader.expression(cleaned);
          if (parsedRange.hasLimits &&
              parsedRange.low == obs.refLow &&
              parsedRange.high == obs.refHigh) {
            matchesNumericRef = true;
          }
        }
        if (matchesRawRef || matchesNumericRef) {
          refVotes[i] = (refVotes[i] ?? 0) + 1;
        }
      }
    }

    final usedCols = <int>{};
    var labelCol = _topVoted(labelVotes, excluded: usedCols);
    labelCol ??= _headerMatch(fingerprint.headerColumns, const {
      'test',
      'tests',
      'analyte',
      'parameter',
      'investigation',
      'component',
    }, excluded: usedCols);
    if (labelCol != null) usedCols.add(labelCol);

    var valueCol = _topVoted(valueVotes, excluded: usedCols);
    valueCol ??= _headerMatch(fingerprint.headerColumns, const {
      'result',
      'results',
      'value',
    }, excluded: usedCols);
    if (valueCol != null) usedCols.add(valueCol);

    if (labelCol == null || valueCol == null || labelCol == valueCol) {
      return const Failure(
        ValidationFailure(
          'Could not infer label and value columns for layout template.',
        ),
      );
    }

    var unitCol = _topVoted(unitVotes, excluded: usedCols);
    unitCol ??= _headerMatch(fingerprint.headerColumns, const {
      'unit',
      'units',
    }, excluded: usedCols);
    if (unitCol != null) usedCols.add(unitCol);

    var refCol = _topVoted(refVotes, excluded: usedCols);
    refCol ??= _headerMatch(fingerprint.headerColumns, const {
      'reference',
      'ref',
      'range',
      'interval',
      'normal',
      'biological',
    }, excluded: usedCols);
    if (refCol != null) usedCols.add(refCol);

    var flagCol = _topVoted(flagVotes, excluded: usedCols);
    flagCol ??= _headerMatch(fingerprint.headerColumns, const {
      'flag',
      'status',
    }, excluded: usedCols);

    return Success(
      TemplateColumnMapping(
        labelColumn: labelCol,
        valueColumn: valueCol,
        unitColumn: unitCol,
        referenceColumn: refCol,
        flagColumn: flagCol,
        valueIncludesUnit: inlineUnitVotes > 0 && unitCol == null,
        isKeyValueFormat: false,
      ),
    );
  }

  /// The label the learned template reads from the row [obs] came from, which can
  /// differ from the confirmed label when another extractor read the row,
  /// as in "IRON   PHOTOMETRY" for a row whose label column holds "IRON".
  static String? _templateLabelOf(
    ExtractedObservationDraft obs,
    TemplateDelimiter delimiter,
    TemplateColumnMapping mapping,
  ) {
    final snippet = obs.sourceSnippet;
    if (snippet == null || mapping.isKeyValueFormat) return null;
    final cells = LayoutFingerprinter.splitRowCells(snippet, delimiter);
    if (mapping.labelColumn >= cells.length) return null;
    final label = LayoutFingerprinter.normalizeLabel(
      cells[mapping.labelColumn],
    );
    return label.isEmpty ? null : label;
  }

  static int? _topVoted(Map<int, int> votes, {required Set<int> excluded}) {
    final eligible = votes.entries
        .where((e) => !excluded.contains(e.key))
        .toList();
    if (eligible.isEmpty) return null;
    eligible.sort((a, b) => b.value.compareTo(a.value));
    return eligible.first.key;
  }

  static int? _headerMatch(
    List<String> headerColumns,
    Set<String> keywords, {
    required Set<int> excluded,
  }) {
    for (var i = 0; i < headerColumns.length; i++) {
      if (excluded.contains(i)) continue;
      final tokens = headerColumns[i]
          .split(RegExp(r'\s+'))
          .where((t) => t.isNotEmpty)
          .toSet();
      if (tokens.intersection(keywords).isNotEmpty) {
        return i;
      }
    }
    return null;
  }

  static String _stripFlag(String raw) =>
      ReportTextUtils.stripAbnormalFlag(raw);
}
