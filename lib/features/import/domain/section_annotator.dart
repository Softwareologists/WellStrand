import 'package:phr/core/normalization/loinc_knowledge_base.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/normalization/section_classifier.dart';
import 'package:phr/core/normalization/specimen.dart';
import 'package:phr/features/ingestion/domain/pdf_document_models.dart';
import 'package:phr/features/parsing/domain/parsed_report_draft.dart';
import 'package:phr/features/parsing/domain/spatial_page_text_formatter.dart';

const specimenUnclearReason = 'Specimen unclear';

/// Sets the printed section heading on every row that lacks one.
///
/// Walks each page's formatted lines in order. A line that reads as a section
/// heading starts a new section; the section in force at the end of a page
/// carries over to the rows at the top of the next page. A row is placed by
/// finding its source snippet among the page's lines. A line that holds the
/// rest of a wrapped test name is not a heading.
ParsedReportDraft annotateSections(
  ParsedReportDraft draft,
  IngestedPdfDocument document, {
  SectionClassifier classifier = const SectionClassifier(),
  Set<int> skipCarryPages = const {},
}) {
  if (draft.observations.every((obs) => obs.sectionHeading != null)) {
    return draft;
  }
  final snippets = {
    for (final obs in draft.observations)
      if (obs.sourceSnippet != null) _squash(obs.sourceSnippet!),
  };

  final wrappedNames = {
    for (final obs in draft.observations)
      if (obs.sourceSnippet case final snippet?
          when !_squash(snippet).contains(_squash(obs.rawLabel)))
        _squash(obs.rawLabel),
  };
  bool isPartOfName(String line) =>
      wrappedNames.any((name) => name.startsWith(line) || name.endsWith(line));

  final headingsByPage = <int, List<(int, String)>>{};
  final linesByPage = <int, List<String>>{};
  final carriedByPage = <int, String?>{};
  String? carried;
  final pages = [...document.pages]
    ..sort((a, b) => a.pageNumber.compareTo(b.pageNumber));
  for (final page in pages) {
    final lines = SpatialPageTextFormatter.formatPageLines(page)
        .map(_squash)
        .toList();
    linesByPage[page.pageNumber] = lines;
    final hasSampleTypeHeader = lines.any(
      (line) => _sampleTypeHeaderRegex.hasMatch(line),
    );
    if (hasSampleTypeHeader) {
      carried = null;
    }
    final carriedBefore = carried;
    carriedByPage[page.pageNumber] = carried;
    final headings = <(int, String)>[];
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (snippets.contains(line) ||
          !classifier.looksLikeHeading(line) ||
          isPartOfName(line)) {
        continue;
      }
      headings.add((i, line));
      carried = line;
    }
    headingsByPage[page.pageNumber] = headings;
    if (skipCarryPages.contains(page.pageNumber)) {
      carried = carriedBefore;
    }
  }

  final cursorByPage = <int, int>{};
  var changed = false;
  final updated = <ExtractedObservationDraft>[];
  for (final obs in draft.observations) {
    final lines = linesByPage[obs.sourcePage];
    final snippet = obs.sourceSnippet;
    if (obs.sectionHeading != null || lines == null || snippet == null) {
      updated.add(obs);
      continue;
    }
    final target = _squash(snippet);
    if (target.isEmpty) {
      updated.add(obs);
      continue;
    }
    final cursor = cursorByPage[obs.sourcePage] ?? 0;
    var index = _indexOfLine(lines, target, cursor);
    if (index < 0) index = _indexOfLine(lines, target, 0);
    if (index < 0) {
      updated.add(obs);
      continue;
    }
    cursorByPage[obs.sourcePage] = index + 1;
    var heading = carriedByPage[obs.sourcePage];
    for (final (lineIndex, text) in headingsByPage[obs.sourcePage]!) {
      if (lineIndex > index) break;
      heading = text;
    }
    if (heading == null) {
      updated.add(obs);
      continue;
    }
    updated.add(obs.copyWith(sectionHeading: heading));
    changed = true;
  }
  return changed ? draft.copyWith(observations: updated) : draft;
}

/// Gives every row the specimen of its printed section and re-resolves rows
/// whose catalog metric belongs to another specimen. In a report that mixes
/// specimens, a row outside any section whose name LOINC knows for several
/// specimens is flagged for review.
ParsedReportDraft applySections(
  ParsedReportDraft draft,
  IngestedPdfDocument document, {
  required MetricNormalizer normalizer,
  LoincKnowledgeBase? knowledgeBase,
  Set<int> summaryPages = const {},
}) {
  const classifier = SectionClassifier();
  final annotated = annotateSections(
    draft,
    document,
    classifier: classifier,
    skipCarryPages: summaryPages,
  );
  final rows = [
    for (final (i, obs) in annotated.observations.indexed)
      draft.observations[i].sectionHeading == null &&
              obs.specimen == Specimen.unknown
          ? obs.copyWith(
              specimen: classifier.specimenOf(
                obs.rawLabel,
                heading: obs.sectionHeading,
              ),
            )
          : obs,
  ];
  final mixesSpecimens = rows.any(
    (obs) => obs.specimen != Specimen.blood && obs.specimen != Specimen.unknown,
  );
  final kb = mixesSpecimens ? knowledgeBase : null;

  final updated = <ExtractedObservationDraft>[];
  for (final obs in rows) {
    var row = obs;
    final code = obs.canonicalCode;
    final current = code == null ? null : normalizer.definitionForCode(code);
    final needsResolve =
        code == null ||
        (current != null &&
            !MetricNormalizer.matchesSpecimen(current, obs.specimen));
    if (needsResolve) {
      final resolved = normalizer.resolveMetric(
        obs.rawLabel,
        specimen: obs.specimen,
      );
      row = resolved == null
          ? row.copyWith(clearCanonicalCode: true, clearCanonicalName: true)
          : row.copyWith(
              canonicalCode: resolved.loincCode,
              canonicalName: resolved.canonicalName,
            );
    }
    if (kb != null &&
        row.specimen == Specimen.unknown &&
        !row.reviewReasons.contains(specimenUnclearReason)) {
      final specimens = {
        for (final term in kb.exactMatches(row.rawLabel)) term.specimen,
      }.where((s) => s != Specimen.other && s != Specimen.unknown);
      if (specimens.length >= 2) {
        row = row.copyWith(
          needsReview: true,
          reviewReasons: [...row.reviewReasons, specimenUnclearReason],
        );
      }
    }
    updated.add(row);
  }
  return annotated.copyWith(observations: updated);
}

int _indexOfLine(List<String> lines, String target, int start) {
  for (var i = start; i < lines.length; i++) {
    if (lines[i].contains(target)) return i;
  }
  return -1;
}

final RegExp _sampleTypeHeaderRegex = RegExp(
  r'\b(?:sample\s*type|specimen)\s*(?:\|\s*barcode)?\s*[:\-]',
  caseSensitive: false,
);

String _squash(String text) => text.trim().replaceAll(RegExp(r'\s+'), ' ');
