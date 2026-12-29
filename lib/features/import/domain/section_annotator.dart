import 'package:phr/core/normalization/section_classifier.dart';
import 'package:phr/features/ingestion/domain/pdf_document_models.dart';
import 'package:phr/features/parsing/domain/parsed_report_draft.dart';
import 'package:phr/features/parsing/domain/spatial_page_text_formatter.dart';

/// Sets the printed section heading on every row that lacks one.
///
/// Walks each page's formatted lines in order. A line that reads as a section
/// heading starts a new section; the section in force at the end of a page
/// carries over to the rows at the top of the next page. A row is placed by
/// finding its source snippet among the page's lines.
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
      if (snippets.contains(line) || !classifier.looksLikeHeading(line)) {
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
