import 'package:equatable/equatable.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/fhir/fhir_resources.dart';
import 'package:phr/core/fhir/fhir_types.dart';
import 'package:phr/core/normalization/match_rules.dart';
import 'package:phr/core/normalization/metric_catalog.dart';
import 'package:phr/core/normalization/section_classifier.dart';
import 'package:phr/core/normalization/specimen.dart';
import 'package:phr/core/normalization/status_interpretation.dart';
import 'package:phr/core/normalization/ucum_converter.dart';
import 'package:phr/core/utils/result.dart';

enum ValueNormalizationStatus {
  normalized('normalized'),
  qualitative('qualitative'),
  unconvertible('unconvertible'),
  missingUnit('missing_unit');

  const ValueNormalizationStatus(this.wireValue);

  final String wireValue;

  static ValueNormalizationStatus fromWire(String raw) {
    for (final value in ValueNormalizationStatus.values) {
      if (value.wireValue == raw) return value;
    }
    return ValueNormalizationStatus.normalized;
  }
}

/// Lowercases a test name and collapses everything but letters and digits to
/// single spaces, the form every name lookup compares.
String normalizeMetricLabel(String label) {
  return label.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
}

class UnitInferenceResult extends Equatable {
  const UnitInferenceResult({
    this.inferredUnit,
    required this.ambiguous,
    required this.candidateUnits,
  });

  final String? inferredUnit;
  final bool ambiguous;
  final List<String> candidateUnits;

  @override
  List<Object?> get props => [inferredUnit, ambiguous, candidateUnits];
}

class UnitNormalizer {
  static const Map<String, String> _unitAliases = {
    'mg/dl': 'mg/dL',
    'mmol/l': 'mmol/L',
    'mmol/mol': 'mmol/mol',
    'umol/l': 'umol/L',
    'pmol/l': 'pmol/L',
    'g/dl': 'g/dL',
    'g/l': 'g/L',
    'ng/dl': 'ng/dL',
    'uiu/ml': 'uIU/mL',
    'miu/l': 'mIU/L',
    '10*3/ul': '10*3/uL',
    '10^3/ul': '10*3/uL',
    'x10^3/ul': '10*3/uL',
    'x103/ul': '10*3/uL',
    'k/ul': '10*3/uL',
    'thou/ul': '10*3/uL',
    '10*9/l': '10*9/L',
    '10^9/l': '10*9/L',
    'x10^9/l': '10*9/L',
    '/ul': '/uL',
    'cells/ul': '/uL',
    'ml/min/1.73m2': 'mL/min/1.73m2',
    'ml/min/1.73m^2': 'mL/min/1.73m2',
    'u/l': 'U/L',
    'iu/l': 'U/L',
    'ng/ml': 'ng/mL',
    'pg/ml': 'pg/mL',
    'ug/dl': 'ug/dL',
    'mg/l': 'mg/L',
    'fl': 'fL',
    '10^6/ul': '10*6/uL',
    '10*6/ul': '10*6/uL',
    'x10^6/ul': '10*6/uL',
    'x106/ul': '10*6/uL',
    'mil/ul': '10*6/uL',
    '10*12/l': '10*12/L',
    'mm/h': 'mm/h',
    'mm/hr': 'mm/h',
    'mm/1sthr': 'mm/h',
    'mmhg': 'mm[Hg]',
    'mm[hg]': 'mm[Hg]',
    '/min': '/min',
    'bpm': '/min',
    'beats/min': '/min',
    'kg': 'kg',
    'kilograms': 'kg',
    'lb': 'lb',
    'lbs': 'lb',
    'pounds': 'lb',
    'steps': 'steps',
    'count': 'steps',
    '%': '%',
    'percent': '%',
  };

  static String canonicalize(String rawUnit) {
    final compact = rawUnit
        .trim()
        .replaceAll('\u00B5', 'u')
        .replaceAll('\u03BC', 'u')
        .replaceAll(RegExp(r'\s+'), '');
    final mapped = _unitAliases[compact.toLowerCase()];
    return mapped ?? rawUnit.trim();
  }
}

class NormalizedObservation extends Equatable {
  const NormalizedObservation({
    required this.observation,
    required this.canonicalCode,
    required this.canonicalDisplayName,
    this.normalizedValue,
    this.normalizedUnit,
    this.normalizedRefLow,
    this.normalizedRefHigh,
    this.interpretation,
    this.originalValue,
    this.originalUnit,
    this.normalizationStatus = ValueNormalizationStatus.normalized,
    this.specimen,
    this.sectionPanel,
  });

  final FhirObservation observation;
  final String canonicalCode;
  final String canonicalDisplayName;
  final double? normalizedValue;
  final String? normalizedUnit;
  final double? normalizedRefLow;
  final double? normalizedRefHigh;
  final ObservationInterpretation? interpretation;
  final double? originalValue;
  final String? originalUnit;
  final ValueNormalizationStatus normalizationStatus;
  final Specimen? specimen;
  final String? sectionPanel;

  @override
  List<Object?> get props => [
    specimen,
    sectionPanel,
    observation,
    canonicalCode,
    canonicalDisplayName,
    normalizedValue,
    normalizedUnit,
    normalizedRefLow,
    normalizedRefHigh,
    interpretation,
    originalValue,
    originalUnit,
    normalizationStatus,
  ];
}

class MetricNormalizer {
  MetricNormalizer({List<MetricDefinition>? catalog, MatchRuleBook? matchRules})
    : _definitions = catalog ?? MetricCatalog.builtIn,
      matchRules = matchRules ?? MatchRuleBook() {
    for (final def in _definitions) {
      _byLoinc[def.loincCode.toLowerCase()] = def;
      _byAlias[_normalizeLabel(def.canonicalName)] = def;
      for (final alias in def.aliases) {
        _byAlias[_normalizeLabel(alias)] = def;
      }
    }
  }

  static final RegExp _loincCodePattern = RegExp(r'^\d+-\d$');
  static const String loincSystem = 'http://loinc.org';

  /// Code system for catalog metrics that have no published LOINC code.
  static const String localMetricSystem = 'urn:phr:metric';

  /// The user's test name match rules; they win over every built-in match.
  final MatchRuleBook matchRules;
  final List<MetricDefinition> _definitions;
  final Map<String, MetricDefinition> _byLoinc = {};
  final Map<String, MetricDefinition> _byAlias = {};

  MetricDefinition? definitionForCode(String canonicalCode) {
    return _byLoinc[canonicalCode.toLowerCase()];
  }

  List<MetricDefinition> get definitions => List.unmodifiable(_definitions);

  List<String> aliasesForCode(String canonicalCode) {
    final def = definitionForCode(canonicalCode);
    if (def == null) return const [];
    return [def.canonicalName, ...def.aliases];
  }

  Set<String> matchingCanonicalCodes(String query) {
    final trimmedLower = query.trim().toLowerCase();
    final normalized = _normalizeLabel(query);
    if (normalized.isEmpty && trimmedLower.isEmpty) return const {};

    final matches = <String>{};
    for (final def in _definitions) {
      if (trimmedLower.isNotEmpty &&
          def.loincCode.toLowerCase().contains(trimmedLower)) {
        matches.add(def.loincCode.toLowerCase());
        continue;
      }
      if (normalized.isEmpty) continue;
      if (_normalizeLabel(def.canonicalName).contains(normalized) ||
          def.aliases.any(
            (alias) => _normalizeLabel(alias).contains(normalized),
          )) {
        matches.add(def.loincCode.toLowerCase());
      }
    }
    return matches;
  }

  /// Resolves a printed test name or code to a catalog metric. A name only
  /// matches a metric measured in [specimen]; an unknown specimen counts as
  /// blood, as reports without sections are blood panels.
  MetricDefinition? resolveMetric(
    String rawLabel, {
    Specimen specimen = Specimen.unknown,
  }) {
    final trimmedLower = rawLabel.trim().toLowerCase();
    if (trimmedLower.isEmpty) return null;
    final byExactLoinc = _byLoinc[trimmedLower];
    if (byExactLoinc != null) return byExactLoinc;
    final normalized = _normalizeLabel(rawLabel);
    if (normalized.isEmpty) return null;
    final byCode = _byLoinc[normalized];
    if (byCode != null) return byCode;
    final byAlias = _byAlias[normalized];
    if (byAlias == null || !matchesSpecimen(byAlias, specimen)) return null;
    return byAlias;
  }

  static const Map<String, ({String pct, String abs})> _wbcDiffLoinc = {
    'neutrophil': (pct: '770-8', abs: '751-8'),
    'neutrophils': (pct: '770-8', abs: '751-8'),
    'lymphocyte': (pct: '736-9', abs: '731-0'),
    'lymphocytes': (pct: '736-9', abs: '731-0'),
    'monocyte': (pct: '5905-5', abs: '742-7'),
    'monocytes': (pct: '5905-5', abs: '742-7'),
    'eosinophil': (pct: '713-8', abs: '711-2'),
    'eosinophils': (pct: '713-8', abs: '711-2'),
    'basophil': (pct: '706-2', abs: '704-7'),
    'basophils': (pct: '706-2', abs: '704-7'),
  };

  static const Map<String, String> _urineExactLoinc = {
    'glucose': '25428-4',
    'urine glucose': '25428-4',
    'protein': '2888-6',
    'urine protein': '2888-6',
    'ketone': '2514-8',
    'ketones': '2514-8',
    'urine ketones': '2514-8',
    'ph': '5803-2',
    'urine ph': '5803-2',
    'specific gravity': '5811-5',
  };

  static const Set<String> _countUnitTokens = {
    '10*3/ul',
    '10^3/ul',
    'x10^3/ul',
    'x10e3/ul',
    'thou/ul',
    'k/ul',
    '10*9/l',
    '10^9/l',
    'cells/cumm',
    'cells/cu.mm',
    'cells/ul',
    '/cumm',
    '/cu.mm',
    '/ul',
    'cumm',
  };

  static String _normalizeClinicalSpelling(String raw) {
    var s = raw
        .trim()
        .toLowerCase()
        .replaceAll('haemoglobin', 'hemoglobin')
        .replaceAll('haematocrit', 'hematocrit')
        .replaceAll('leucocyte', 'leukocyte')
        .replaceAll('colour', 'color');
    s = s.replaceAllMapped(
      RegExp(r'\b(?:[a-z]\.){2,}[a-z]?\b'),
      (m) => m.group(0)!.replaceAll('.', ''),
    );
    return normalizeMetricLabel(s);
  }

  /// Resolves a label to a LOINC code with unit & specimen disambiguation
  /// (Stage 3a fast path), including codes not present in `MetricCatalog.builtIn`.
  String? resolveLoincCodeWithContext(
    String rawLabel, {
    String? unit,
    Specimen specimen = Specimen.unknown,
  }) {
    final cleanKey = _normalizeClinicalSpelling(rawLabel);
    if (cleanKey.isEmpty) return null;

    final normUnit = unit != null
        ? UnitNormalizer.canonicalize(unit).toLowerCase().replaceAll(' ', '')
        : '';
    final isUrine =
        specimen == Specimen.urine ||
        normUnit == '/hpf' ||
        normUnit == '/lpf' ||
        cleanKey.startsWith('urine ');
    if (isUrine) {
      final code = _urineExactLoinc[cleanKey];
      if (code != null) return code;
    }

    final isAbsLabel =
        cleanKey.contains('absolute') || cleanKey.startsWith('abs ');
    final isPctUnit = normUnit == '%';
    final isCountUnit =
        _countUnitTokens.contains(normUnit) ||
        normUnit.contains('/cu') ||
        normUnit.contains('10*3') ||
        normUnit.contains('thou/');
    final words = cleanKey.split(' ').toSet();
    for (final entry in _wbcDiffLoinc.entries) {
      if (!words.contains(entry.key)) continue;
      if (isPctUnit && !isAbsLabel) return entry.value.pct;
      if (isCountUnit || isAbsLabel) return entry.value.abs;
    }

    return (resolveMetric(rawLabel, specimen: specimen) ??
            resolveMetric(cleanKey, specimen: specimen))
        ?.loincCode;
  }

  /// Resolves a label with unit & specimen disambiguation (Stage 3a fast path).
  MetricDefinition? resolveMetricWithContext(
    String rawLabel, {
    String? unit,
    Specimen specimen = Specimen.unknown,
  }) {
    final code = resolveLoincCodeWithContext(
      rawLabel,
      unit: unit,
      specimen: specimen,
    );
    if (code != null) {
      final def = definitionForCode(code);
      if (def != null) return def;
    }
    return resolveMetric(rawLabel, specimen: specimen) ??
        resolveMetric(_normalizeClinicalSpelling(rawLabel), specimen: specimen);
  }

  static bool matchesSpecimen(MetricDefinition definition, Specimen specimen) {
    final defined = definition.specimen;
    if (defined == null) return true;
    final effective = specimen == Specimen.unknown ? Specimen.blood : specimen;
    return defined == effective;
  }

  MetricDefinition? resolveCode(
    FhirCodeableConcept concept, {
    Specimen specimen = Specimen.unknown,
  }) {
    for (final coding in concept.coding) {
      if (coding.system == loincSystem || coding.system == localMetricSystem) {
        final match = _byLoinc[coding.code.toLowerCase()];
        if (match != null) return match;
      }
    }
    if (concept.text != null) {
      final byText = resolveMetric(concept.text!, specimen: specimen);
      if (byText != null) return byText;
    }
    for (final coding in concept.coding) {
      if (coding.display != null) {
        final byDisplay = resolveMetric(coding.display!, specimen: specimen);
        if (byDisplay != null) return byDisplay;
      }
    }
    return null;
  }

  Result<double> convertValue({
    required String loincCode,
    required double value,
    required String fromUnit,
    required String toUnit,
  }) {
    final def = _byLoinc[loincCode.toLowerCase()];
    if (def == null) {
      return Failure(
        ValidationFailure('Unknown LOINC metric code: $loincCode'),
      );
    }

    final from = UnitNormalizer.canonicalize(fromUnit);
    final to = UnitNormalizer.canonicalize(toUnit);
    if (from == to) return Success(value);

    final toCanonical = def.toCanonicalConverters[from];
    final double canonicalValue;
    if (toCanonical != null) {
      canonicalValue = toCanonical(value);
    } else {
      final viaUcum = convertUnits(
        value: value,
        from: from,
        to: def.canonicalUnit,
        molarMassGPerMol: def.molarMassGPerMol,
      );
      if (viaUcum is! Success<double>) {
        return Failure(
          ValidationFailure(
            'Unsupported source unit "$fromUnit" for ${def.canonicalName}.',
          ),
        );
      }
      canonicalValue = viaUcum.value;
    }

    if (to == def.canonicalUnit) {
      return Success(canonicalValue);
    }

    final fromCanonical = def.fromCanonicalConverters[to];
    if (fromCanonical != null) return Success(fromCanonical(canonicalValue));
    final viaUcum = convertUnits(
      value: canonicalValue,
      from: def.canonicalUnit,
      to: to,
      molarMassGPerMol: def.molarMassGPerMol,
    );
    if (viaUcum is Success<double>) return viaUcum;
    return Failure(
      ValidationFailure(
        'Unsupported target unit "$toUnit" for ${def.canonicalName}.',
      ),
    );
  }

  /// Converts between units of the same kind through [UcumConverter], for
  /// tests outside the catalog and units the catalog lists no converter for.
  Result<double> convertUnits({
    required double value,
    required String from,
    required String to,
    double? molarMassGPerMol,
  }) => const UcumConverter().convert(
    value,
    from: from,
    to: to,
    molarMassGPerMol: molarMassGPerMol,
  );

  ObservationInterpretation evaluateInterpretation({
    required double value,
    double? refLow,
    double? refHigh,
  }) {
    if (refLow == null && refHigh == null) {
      return ObservationInterpretation.unknown;
    }
    if (refLow != null && value < refLow) {
      return ObservationInterpretation.low;
    }
    if (refHigh != null && value > refHigh) {
      return ObservationInterpretation.high;
    }
    return ObservationInterpretation.normal;
  }

  NormalizedObservation normalizeObservation(FhirObservation observation) {
    final specimen = observation.specimen ?? Specimen.unknown;
    final fallbackLabel =
        observation.code.text ??
        (observation.code.coding.isNotEmpty
            ? (observation.code.coding.first.display ??
                  observation.code.coding.first.code)
            : 'unknown');
    final rule = matchRules.lookup(fallbackLabel, specimen);
    final ruleTarget = rule?.decision == MatchDecision.accept
        ? rule!.targetCode
        : null;
    final MetricDefinition? definition;
    FhirCoding? outsideCatalog;
    if (rule?.decision == MatchDecision.separate) {
      definition = null;
    } else if (ruleTarget != null) {
      definition = definitionForCode(ruleTarget);
    } else {
      definition = resolveCode(observation.code, specimen: specimen);
      if (definition == null) {
        for (final coding in observation.code.coding) {
          if (coding.system == loincSystem &&
              coding.code.isNotEmpty &&
              !coding.code.startsWith('custom:')) {
            outsideCatalog = coding;
            break;
          }
        }
      }
    }

    final canonicalCode =
        definition?.loincCode ??
        ruleTarget ??
        outsideCatalog?.code ??
        customCodeForLabel(fallbackLabel, specimen);
    final canonicalName = definition?.canonicalName ?? fallbackLabel;

    final quantity = observation.valueQuantity;
    final double? originalValue = quantity?.value;
    final rawUnit = quantity?.unit.trim() ?? '';
    final String? originalUnit = rawUnit.isEmpty ? null : rawUnit;

    double? normValue;
    String? normUnit;
    double? refLow;
    double? refHigh;
    var normalizationStatus = ValueNormalizationStatus.normalized;
    var interpretation = observation.interpretation;

    if (quantity == null) {
      normalizationStatus = ValueNormalizationStatus.qualitative;
      final text = observation.valueString;
      if (interpretation == null && text != null) {
        interpretation = interpretStatus(
          value: text,
          referenceText: observation.referenceRange.isEmpty
              ? null
              : observation.referenceRange.first.text,
          expectedStatus: expectedStatusOf(
            label: fallbackLabel,
            specimen: specimen,
            catalogExpected: definition?.expectedStatus,
          ),
        );
      }
    } else if (definition != null) {
      if (rawUnit.isEmpty) {
        normalizationStatus = ValueNormalizationStatus.missingUnit;
      } else {
        final converted = convertValue(
          loincCode: definition.loincCode,
          value: quantity.value,
          fromUnit: rawUnit,
          toUnit: definition.canonicalUnit,
        );
        final possible =
            converted is Success<double> &&
            (definition.supportedUnits.contains(
                  UnitNormalizer.canonicalize(rawUnit),
                ) ||
                definition.isPossible(converted.value));
        if (converted is Success<double> && possible) {
          normalizationStatus = ValueNormalizationStatus.normalized;
          normValue = converted.value;
          normUnit = definition.canonicalUnit;

          if (observation.referenceRange.isNotEmpty) {
            final primaryRange = observation.referenceRange.first;
            refLow = _convertRangeBoundStrict(
              primaryRange.low,
              definition,
              fallbackUnit: rawUnit,
            );
            refHigh = _convertRangeBoundStrict(
              primaryRange.high,
              definition,
              fallbackUnit: rawUnit,
            );
          } else {
            refLow = definition.defaultRefLow;
            refHigh = definition.defaultRefHigh;
          }

          if (refLow != null || refHigh != null) {
            interpretation = evaluateInterpretation(
              value: normValue,
              refLow: refLow,
              refHigh: refHigh,
            );
          }
        } else {
          normalizationStatus = ValueNormalizationStatus.unconvertible;
          if (observation.referenceRange.isNotEmpty) {
            final primaryRange = observation.referenceRange.first;
            final rawCanonical = UnitNormalizer.canonicalize(rawUnit);
            final sameUnitLow = _matchingUnitBoundValue(
              primaryRange.low,
              rawCanonical,
            );
            final sameUnitHigh = _matchingUnitBoundValue(
              primaryRange.high,
              rawCanonical,
            );
            if (sameUnitLow != null || sameUnitHigh != null) {
              interpretation = evaluateInterpretation(
                value: quantity.value,
                refLow: sameUnitLow,
                refHigh: sameUnitHigh,
              );
            }
          }
        }
      }
    } else {
      normalizationStatus = ValueNormalizationStatus.normalized;
      normValue = quantity.value;
      normUnit = rawUnit.isEmpty ? null : UnitNormalizer.canonicalize(rawUnit);
      if (observation.referenceRange.isNotEmpty) {
        final primaryRange = observation.referenceRange.first;
        refLow = _matchingUnitBoundValue(primaryRange.low, normUnit);
        refHigh = _matchingUnitBoundValue(primaryRange.high, normUnit);
      }
      if (refLow != null || refHigh != null) {
        interpretation = evaluateInterpretation(
          value: normValue,
          refLow: refLow,
          refHigh: refHigh,
        );
      }
    }

    var enrichedCode = observation.code;
    if (definition != null &&
        ruleTarget == null &&
        !observation.code.coding.any(
          (c) =>
              (c.system == loincSystem || c.system == localMetricSystem) &&
              c.code == definition!.loincCode,
        )) {
      enrichedCode = FhirCodeableConcept(
        coding: [
          ...observation.code.coding,
          FhirCoding(
            system: _loincCodePattern.hasMatch(definition.loincCode)
                ? loincSystem
                : localMetricSystem,
            code: definition.loincCode,
            display: definition.canonicalName,
          ),
        ],
        text: observation.code.text ?? definition.canonicalName,
      );
    }

    final updatedObservation = observation.copyWith(
      code: enrichedCode,
      interpretation: interpretation,
    );

    return NormalizedObservation(
      observation: updatedObservation,
      canonicalCode: canonicalCode,
      canonicalDisplayName: canonicalName,
      normalizedValue: normValue,
      normalizedUnit: normUnit,
      normalizedRefLow: refLow,
      normalizedRefHigh: refHigh,
      interpretation: interpretation,
      originalValue: originalValue,
      originalUnit: originalUnit,
      normalizationStatus: normalizationStatus,
      specimen: observation.specimen,
      sectionPanel: const SectionClassifier()
          .classify(observation.sectionHeading)
          ?.panelName,
    );
  }

  UnitInferenceResult inferMissingUnit({
    required MetricDefinition definition,
    required double value,
    double? refLow,
    double? refHigh,
  }) {
    final supported = definition.supportedUnits;
    if (supported.length <= 1) {
      return UnitInferenceResult(
        inferredUnit: definition.canonicalUnit,
        ambiguous: false,
        candidateUnits: [definition.canonicalUnit],
      );
    }

    final distinctCandidates = _deduplicateEquivalentUnits(definition);

    if (distinctCandidates.length <= 1) {
      final sole = distinctCandidates.isNotEmpty
          ? distinctCandidates.first
          : definition.canonicalUnit;
      return UnitInferenceResult(
        inferredUnit: sole,
        ambiguous: false,
        candidateUnits: [sole],
      );
    }

    final minPlausible =
        definition.plausibleCanonicalMin ??
        (definition.defaultRefLow != null
            ? definition.defaultRefLow! * 0.1
            : null);
    final maxPlausible =
        definition.plausibleCanonicalMax ??
        (definition.defaultRefHigh != null
            ? definition.defaultRefHigh! * 10.0
            : null);

    if (minPlausible == null && maxPlausible == null) {
      return UnitInferenceResult(
        ambiguous: true,
        candidateUnits: distinctCandidates,
      );
    }

    final plausibleUnits = <String>[];
    for (final unit in distinctCandidates) {
      final toCanonical = definition.toCanonicalConverters[unit];
      if (toCanonical == null) continue;

      final cValue = toCanonical(value);
      if (!_inPlausibleBounds(cValue, minPlausible, maxPlausible)) {
        continue;
      }

      if (refLow != null || refHigh != null) {
        final cLow = refLow != null ? toCanonical(refLow) : null;
        final cHigh = refHigh != null ? toCanonical(refHigh) : null;
        if (cLow != null && cHigh != null && cLow > cHigh) {
          continue;
        }
        if (cLow != null &&
            !_rangeBoundPlausible(
              cLow,
              minPlausible: minPlausible,
              maxPlausible: maxPlausible,
              defaultLow: definition.defaultRefLow,
              defaultHigh: definition.defaultRefHigh,
            )) {
          continue;
        }
        if (cHigh != null &&
            !_rangeBoundPlausible(
              cHigh,
              minPlausible: minPlausible,
              maxPlausible: maxPlausible,
              defaultLow: definition.defaultRefLow,
              defaultHigh: definition.defaultRefHigh,
            )) {
          continue;
        }
      }

      plausibleUnits.add(unit);
    }

    if (plausibleUnits.length == 1) {
      return UnitInferenceResult(
        inferredUnit: plausibleUnits.first,
        ambiguous: false,
        candidateUnits: distinctCandidates,
      );
    }

    return UnitInferenceResult(
      ambiguous: true,
      candidateUnits: distinctCandidates,
    );
  }

  static bool _inPlausibleBounds(
    double value,
    double? minPlausible,
    double? maxPlausible,
  ) {
    if (minPlausible != null && value < minPlausible) return false;
    if (maxPlausible != null && value > maxPlausible) return false;
    return true;
  }

  static bool _rangeBoundPlausible(
    double bound, {
    double? minPlausible,
    double? maxPlausible,
    double? defaultLow,
    double? defaultHigh,
  }) {
    if (!_inPlausibleBounds(bound, minPlausible, maxPlausible)) {
      return false;
    }
    if (defaultLow != null && defaultHigh != null) {
      final minEnv = defaultLow <= 0 ? 0.0 : defaultLow * 0.25;
      final maxEnv = defaultHigh * 4.0;
      if (bound < minEnv || bound > maxEnv) return false;
    }
    return true;
  }

  double? _convertRangeBoundStrict(
    FhirQuantity? bound,
    MetricDefinition definition, {
    required String fallbackUnit,
  }) {
    if (bound == null) return null;
    final boundUnit = bound.unit.trim().isEmpty ? fallbackUnit : bound.unit;
    final converted = convertValue(
      loincCode: definition.loincCode,
      value: bound.value,
      fromUnit: boundUnit,
      toUnit: definition.canonicalUnit,
    );
    return converted is Success<double> ? converted.value : null;
  }

  double? _matchingUnitBoundValue(FhirQuantity? bound, String? expectedUnit) {
    if (bound == null) return null;
    final rawBoundUnit = bound.unit.trim();
    if (rawBoundUnit.isEmpty) return bound.value;
    if (expectedUnit == null) return null;
    return UnitNormalizer.canonicalize(rawBoundUnit) == expectedUnit
        ? bound.value
        : null;
  }

  static List<String> _deduplicateEquivalentUnits(MetricDefinition definition) {
    final distinctCandidates = <String>[];
    final seenSignatures = <({double atZero, double atTen})>[];
    final orderedUnits = <String>[
      definition.canonicalUnit,
      ...definition.supportedUnits.where((u) => u != definition.canonicalUnit),
    ];
    for (final unit in orderedUnits) {
      final converter = definition.toCanonicalConverters[unit];
      if (converter == null) continue;
      final sig = (atZero: converter(0.0), atTen: converter(10.0));
      final alreadySeen = seenSignatures.any(
        (existing) =>
            (existing.atZero - sig.atZero).abs() < 1e-6 &&
            (existing.atTen - sig.atTen).abs() < 1e-6,
      );
      if (!alreadySeen) {
        seenSignatures.add(sig);
        distinctCandidates.add(unit);
      }
    }
    return distinctCandidates;
  }

  static String _normalizeLabel(String label) => normalizeMetricLabel(label);

  /// The code for a test outside the catalog. Results from urine, stool and
  /// other non-blood specimens carry the specimen, so they never share a code
  /// with a blood test of the same name.
  static String customCodeForLabel(
    String label, [
    Specimen specimen = Specimen.unknown,
  ]) {
    final slug = label
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    final name = slug.isEmpty ? 'unknown' : slug;
    return switch (specimen) {
      Specimen.blood || Specimen.unknown => 'custom:$name',
      _ => 'custom:${specimen.wireValue}:$name',
    };
  }
}
