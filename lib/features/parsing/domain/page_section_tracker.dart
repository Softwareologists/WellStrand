import 'package:phr/core/normalization/section_classifier.dart';
import 'package:phr/core/normalization/specimen.dart';
import 'package:phr/features/ingestion/domain/pdf_document_models.dart';
import 'package:phr/features/parsing/domain/page_structure.dart';

class PageSectionTracker {
  const PageSectionTracker._();

  static const _classifier = SectionClassifier();

  static final RegExp _tableHeaderTokensRegex = RegExp(
    r'\b(?:test\s*name|analyte|parameter|investigation|component|result|results|value|observed|unit|units|bio\.?\s*ref|reference|interval|range|technology|method|flag)\b',
    caseSensitive: false,
  );
  static final RegExp _qualHintRegex = RegExp(
    r'\b(?:negative|positive|not\s+detected|non-?reactive|reactive|absent|present|clear|pale\s+yellow|amber|straw|normal|nil|trace|cloudy|turbid)\b',
    caseSensitive: false,
  );
  static final RegExp _sampleTypeRegex = RegExp(
    r'(?:sample\s*type|specimen|source|material)\s*[:|\-]\s*([A-Za-z0-9 ,/\-]{2,40})',
    caseSensitive: false,
  );
  static final RegExp _noiseSectionRegex = RegExp(
    r'\b(?:cin\s*u\d|ulr|pvt\.?\s*ltd|hospital\s+road|bengaluru|mumbai|delhi|kolkata|chennai|icici|lombard|nabl|cap\s+accredited|page\s+\d|barcode|address|phone|tel|fax|email|website|www\.|http)\b',
    caseSensitive: false,
  );
  static final RegExp _negativePageCueRegex = RegExp(
    r'\b(?:current\s+medications?|medications?|prescription|dosage|frequency|risk\s+category|risk\s+stratification|cardiovascular\s+risk|interpretation\s+guide|billing|invoice|terms\s+and\s+conditions|disclaimer|patient\s+instructions)\b',
    caseSensitive: false,
  );
  static final RegExp _numericResultRegex = RegExp(
    r'(?:^|\s)(?:[<>]=?|≤|≥)?\s*\d{1,3}(?:,\d{3})*(?:\.\d+)?(?:\s|$|%|[a-zA-Z/])',
  );
  static final RegExp _measurementUnitRegex = RegExp(
    r'\b\d+(?:\.\d+)?\s*(?:mg/dl|g/dl|u/l|iu/l|mmol/l|%|fl|pg|ng/ml|pg/ml|umol/l|mm/hr)\b',
    caseSensitive: false,
  );
  static final RegExp _nonSectionPrefixRegex = RegExp(
    r'^(?:method|note|comment|interpretation|clinical\s+significance|please\s+correlate|bio\.?\s*ref|ref(?:erence)?)\b',
    caseSensitive: false,
  );
  static final RegExp _digitRegex = RegExp(r'\d');

  static String _normKey(String text) =>
      text.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  /// Strips the headers, footers and identifiers that documents of 3 or more
  /// pages repeat at the same place.
  static List<IngestedPdfPage> filterRepeatedBlocks(
    List<IngestedPdfPage> pages,
  ) {
    final pageCount = pages.length;
    if (pageCount < 3) return pages;

    final distinctPagesByText = <String, Set<int>>{};
    final placesByText = <String, List<PdfTextBlock>>{};
    for (final page in pages) {
      for (final block in page.blocks) {
        final key = _normKey(block.text);
        if (key.length < 2) continue;
        distinctPagesByText
            .putIfAbsent(key, () => <int>{})
            .add(page.pageNumber);
        (placesByText[key] ??= []).add(block);
      }
    }

    return pages.map((page) {
      if (page.blocks.isEmpty) return page;
      var bottomUp = 0;
      var topDown = 0;
      for (final b in page.blocks) {
        if ((b.top - b.bottom).abs() < 0.01) continue;
        if (b.top > b.bottom) {
          bottomUp++;
        } else {
          topDown++;
        }
      }
      final useBottomUp = bottomUp > topDown;
      final h = page.height > 0 ? page.height : 1.0;

      final kept = page.blocks.where((b) {
        final key = _normKey(b.text);
        if (key.length < 2) return true;
        final pagesSeen = distinctPagesByText[key];
        if (pagesSeen == null || pagesSeen.length < 3) return true;
        final frac = pagesSeen.length / pageCount;
        final rawTop = useBottomUp ? h - b.top : b.top;
        final yNorm = rawTop / h;
        final inBand = yNorm < 0.14 || yNorm > 0.88;
        final hasDigits = _digitRegex.hasMatch(key);
        if (!(inBand && frac >= 0.4) &&
            !(hasDigits && frac >= 0.5 && key.length >= 4)) {
          return true;
        }
        final samePlace = placesByText[key]!.where(
          (other) =>
              (other.top - b.top).abs() < 3 && (other.left - b.left).abs() < 3,
        );
        return samePlace.length < 3;
      }).toList();

      return IngestedPdfPage(
        pageNumber: page.pageNumber,
        width: page.width,
        height: page.height,
        fullText: page.fullText,
        blocks: kept,
        isLikelyScanned: page.isLikelyScanned,
      );
    }).toList();
  }

  static String? matchClinicalSection(String lineText) {
    final s = lineText.trim();
    if (s.isEmpty || s.length > 95) return null;
    if (_noiseSectionRegex.hasMatch(s)) return null;
    if (s.split(RegExp(r'\s+')).length > 12) return null;
    if (_measurementUnitRegex.hasMatch(s)) return null;
    if (_nonSectionPrefixRegex.hasMatch(s)) return null;
    return _classifier.headingLabel(s);
  }

  static bool isTableHeaderLine(String lineText) {
    final s = lineText.trim();
    if (s.isEmpty) return false;
    final hits = _tableHeaderTokensRegex
        .allMatches(s)
        .map((m) => m.group(0)!.toLowerCase().replaceAll(' ', ''))
        .toSet();
    return hits.length >= 2;
  }

  static bool isLikelyNonLabPage(List<String> lines) {
    if (lines.isEmpty) return true;
    var hasHeader = false;
    var hasSection = false;
    var hasNegCue = false;
    var candidateLines = 0;

    for (final raw in lines) {
      final s = raw.trim();
      if (s.isEmpty) continue;
      if (isTableHeaderLine(s)) {
        hasHeader = true;
        break;
      }
      if (_negativePageCueRegex.hasMatch(s)) {
        hasNegCue = true;
      }
      if (matchClinicalSection(s) != null) {
        hasSection = true;
      }
      if (s.length <= 120 &&
          (_numericResultRegex.hasMatch(s) || _qualHintRegex.hasMatch(s)) &&
          RegExp(r'[A-Za-z]{2,}').hasMatch(s) &&
          !_noiseSectionRegex.hasMatch(s)) {
        candidateLines++;
      }
    }

    if (hasHeader) return false;
    if (hasNegCue && !hasSection) return true;
    return candidateLines == 0;
  }

  /// The section and the specimen in force at each line of one page. Resets on
  /// every page break, so a section never bleeds into the next page. A heading
  /// without a specimen falls back to the sample type printed above all headings.
  /// With [kinds], the kind of each line, test names are not read as headings,
  /// except those such as "Fecal Fat" that show what the table reports on, and
  /// a heading the app does not know still ends the section above it.
  static ({List<String?> lineSections, List<Specimen> lineSpecimens})
  detectSectionsAndSpecimen(List<String> lines, {List<LineKind>? kinds}) {
    var sampleType = Specimen.unknown;
    var currentSpecimen = Specimen.unknown;
    String? currentSection;
    final lineSections = <String?>[];
    final lineSpecimens = <Specimen>[];

    for (final (i, raw) in lines.indexed) {
      final s = raw.trim();
      final sampleMatch = _sampleTypeRegex.firstMatch(s);
      if (sampleMatch != null) {
        final printed = Specimen.printedIn(sampleMatch.group(1)!);
        if (printed != Specimen.unknown) {
          currentSpecimen = printed;
          if (currentSection == null) sampleType = printed;
        }
      }
      final section = switch (kinds?[i]) {
        LineKind.continuation ||
        LineKind.namePrefix ||
        LineKind.rangePrefix => null,
        LineKind.result
            when _classifier.specimenOfHeading(s) == Specimen.blood =>
          null,
        LineKind.heading
            when _classifier.isUnknownSection(
              s,
              isAfterSection: currentSection != null,
            ) =>
          s,
        _ => matchClinicalSection(s),
      };
      if (section != null) {
        currentSection = section;
        final ofHeading = _classifier.specimenOfHeading(s);
        currentSpecimen = ofHeading != Specimen.unknown
            ? ofHeading
            : sampleType;
      }
      lineSections.add(currentSection);
      lineSpecimens.add(currentSpecimen);
    }

    return (lineSections: lineSections, lineSpecimens: lineSpecimens);
  }
}
