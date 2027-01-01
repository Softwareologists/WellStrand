import 'package:phr/core/normalization/specimen.dart';
import 'package:phr/features/ingestion/domain/pdf_document_models.dart';

class PageSectionTracker {
  const PageSectionTracker._();

  static final List<({RegExp pattern, String label})> _sectionPatterns = [
    (
      pattern: RegExp(
        r'\b(?:complete\s+blood\s+count|cbc|complete\s+hemogram|haemogram|hemogram)\b',
        caseSensitive: false,
      ),
      label: 'CBC',
    ),
    (
      pattern: RegExp(
        r'\b(?:differential\s+(?:leucocyte|leukocyte|wbc)?\s*count|dlc)\b',
        caseSensitive: false,
      ),
      label: 'CBC Differential',
    ),
    (
      pattern: RegExp(
        r'\b(?:blood\s+counts?|absolute\s+(?:leucocyte|leukocyte|wbc)\s+count|rbc\s+(?:and|&)\s+platelet|erythrocyte\s+indices|haematology|hematology)\b',
        caseSensitive: false,
      ),
      label: 'Hematology',
    ),
    (
      pattern: RegExp(
        r'\b(?:urinalysis|urine\s+(?:routine|examination|analysis|microscopy|complete))\b',
        caseSensitive: false,
      ),
      label: 'Urinalysis',
    ),
    (
      pattern: RegExp(
        r'\b(?:lipid\s+(?:profile|panel|screen)|lipids?)\b',
        caseSensitive: false,
      ),
      label: 'Lipid Profile',
    ),
    (
      pattern: RegExp(
        r'\b(?:liver\s+function|hepatic\s+function|\blft\b)\b',
        caseSensitive: false,
      ),
      label: 'Liver Function',
    ),
    (
      pattern: RegExp(
        r'\b(?:kidney\s+function|renal\s+function|\bkft\b|\brft\b)\b',
        caseSensitive: false,
      ),
      label: 'Renal Function',
    ),
    (
      pattern: RegExp(
        r'\b(?:thyroid\s+(?:profile|function|panel)|\btft\b)\b',
        caseSensitive: false,
      ),
      label: 'Thyroid Profile',
    ),
    (
      pattern: RegExp(
        r'\b(?:diabetes|glyc[ae]mic|blood\s+sugar|glucose\s+(?:profile|panel)|hba1c)\b',
        caseSensitive: false,
      ),
      label: 'Diabetes',
    ),
    (
      pattern: RegExp(
        r'\b(?:iron\s+(?:profile|studies|panel|deficiency))\b',
        caseSensitive: false,
      ),
      label: 'Iron Studies',
    ),
    (
      pattern: RegExp(
        r'\b(?:vitamin\s+(?:profile|panel|studies)|vitamins?)\b',
        caseSensitive: false,
      ),
      label: 'Vitamins',
    ),
    (
      pattern: RegExp(
        r'\b(?:electrolytes?|electrolyte\s+panel)\b',
        caseSensitive: false,
      ),
      label: 'Electrolytes',
    ),
    (
      pattern: RegExp(
        r'\b(?:cardiac\s+(?:markers?|risk|profile|panel))\b',
        caseSensitive: false,
      ),
      label: 'Cardiac',
    ),
    (
      pattern: RegExp(
        r'\b(?:coagulation|clotting|pt\s*/\s*inr)\b',
        caseSensitive: false,
      ),
      label: 'Coagulation',
    ),
    (
      pattern: RegExp(
        r'\b(?:serology|immunology|autoimmune|infectious|viral\s+markers?)\b',
        caseSensitive: false,
      ),
      label: 'Serology',
    ),
    (
      pattern: RegExp(
        r'\b(?:stool\s+(?:routine|examination|analysis)|faecal|fecal)\b',
        caseSensitive: false,
      ),
      label: 'Stool Analysis',
    ),
    (
      pattern: RegExp(
        r'\b(?:biochemistry|clinical\s+chemistry|basic\s+metabolic|comprehensive\s+metabolic|\bbmp\b|\bcmp\b|metabolic\s+panel)\b',
        caseSensitive: false,
      ),
      label: 'Biochemistry',
    ),
  ];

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

  /// Strips repeated header/footer chrome and exact-digit ID/PIN/CIN/ULR
  /// blocks on documents with 3 or more pages.
  static List<IngestedPdfPage> filterRepeatedBlocks(
    List<IngestedPdfPage> pages,
  ) {
    final pageCount = pages.length;
    if (pageCount < 3) return pages;

    final distinctPagesByText = <String, Set<int>>{};
    for (final page in pages) {
      for (final block in page.blocks) {
        final key = _normKey(block.text);
        if (key.length < 2) continue;
        distinctPagesByText
            .putIfAbsent(key, () => <int>{})
            .add(page.pageNumber);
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
        if (inBand && frac >= 0.4) return false;
        if (hasDigits && frac >= 0.5 && key.length >= 4) return false;
        return true;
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

  static Specimen inferSpecimenFromText(String text) {
    final low = text.toLowerCase();
    if (low.isEmpty) return Specimen.unknown;
    if (_containsAny(low, const [
      'urinalysis',
      'urine',
      '/hpf',
      '/lpf',
      'dipstick',
      'midstream',
    ])) {
      return Specimen.urine;
    }
    if (_containsAny(low, const ['stool', 'faecal', 'fecal'])) {
      return Specimen.stool;
    }
    if (_containsAny(low, const ['blood', 'serum', 'plasma', 'edta'])) {
      return Specimen.blood;
    }
    return Specimen.unknown;
  }

  static String? matchClinicalSection(String lineText) {
    final s = lineText.trim();
    if (s.isEmpty || s.length > 95) return null;
    if (_noiseSectionRegex.hasMatch(s)) return null;
    if (s.split(RegExp(r'\s+')).length > 12) return null;
    if (_measurementUnitRegex.hasMatch(s)) return null;
    if (_nonSectionPrefixRegex.hasMatch(s)) return null;
    for (final entry in _sectionPatterns) {
      if (entry.pattern.hasMatch(s)) return entry.label;
    }
    return null;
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

  /// Tracks clinical panel sections and specimen within one page only.
  /// Intentionally resets on every page break to avoid cross-page section bleed.
  static ({
    List<String?> lineSections,
    List<Specimen> lineSpecimens,
    Specimen specimen,
  })
  detectSectionsAndSpecimen(List<String> lines) {
    var pageSpecimen = Specimen.unknown;
    var currentSpecimen = Specimen.unknown;
    String? currentSection;
    final lineSections = <String?>[];
    final lineSpecimens = <Specimen>[];

    for (final raw in lines) {
      final s = raw.trim();
      final sampleMatch = _sampleTypeRegex.firstMatch(s);
      if (sampleMatch != null) {
        final inferred = inferSpecimenFromText(sampleMatch.group(1)!);
        if (inferred != Specimen.unknown) {
          currentSpecimen = inferred;
          if (pageSpecimen == Specimen.unknown) pageSpecimen = inferred;
        }
      }
      final section = matchClinicalSection(s);
      if (section != null) {
        currentSection = section;
        final inferred = _headingSpecimen(s, section);
        if (inferred != Specimen.unknown) {
          currentSpecimen = inferred;
          if (pageSpecimen == Specimen.unknown) pageSpecimen = inferred;
        } else if (currentSpecimen == Specimen.urine ||
            currentSpecimen == Specimen.stool) {
          currentSpecimen = Specimen.unknown;
        }
      }
      lineSections.add(currentSection);
      lineSpecimens.add(currentSpecimen);
    }

    return (
      lineSections: lineSections,
      lineSpecimens: lineSpecimens,
      specimen: pageSpecimen,
    );
  }

  /// The specimen a printed [heading] names, or the one its [section] implies.
  /// A long line that mentions urine or stool among other tests names neither.
  static Specimen _headingSpecimen(String heading, String section) {
    final implied = inferSpecimenFromText(section);
    if (implied != Specimen.unknown) return implied;
    final printed = inferSpecimenFromText(heading);
    final isShort = RegExp('[A-Za-z]+').allMatches(heading).length <= 3;
    return printed == Specimen.blood || isShort ? printed : Specimen.unknown;
  }

  static bool _containsAny(String haystack, List<String> needles) {
    for (final needle in needles) {
      if (haystack.contains(needle)) return true;
    }
    return false;
  }
}
