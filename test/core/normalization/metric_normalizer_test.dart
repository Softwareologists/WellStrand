import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/fhir/fhir_provenance.dart';
import 'package:phr/core/fhir/fhir_resources.dart';
import 'package:phr/core/fhir/fhir_types.dart';
import 'package:phr/core/normalization/clinical_metadata.dart';
import 'package:phr/core/normalization/loinc_knowledge_base.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/normalization/non_blood_loinc_codes.dart';
import 'package:phr/core/normalization/specimen.dart';
import 'package:phr/core/utils/result.dart';

void main() {
  late MetricNormalizer normalizer;

  const provenance = SourceProvenance(
    sourceType: RecordSourceType.labPdf,
    sourceName: 'Test Lab',
  );

  setUp(() {
    normalizer = MetricNormalizer();
  });

  test('normalizes multi-lab glucose aliases and units to canonical LOINC 2345-7 in mg/dL', () {
    final labA = FhirObservation(
      id: 'o1',
      patientId: 'p1',
      code: const FhirCodeableConcept(text: 'FBS'),
      effectiveDateTime: DateTime.utc(2026, 1, 10),
      valueQuantity: const FhirQuantity(value: 108, unit: 'mg/dl'),
      referenceRange: const [
        FhirReferenceRange(
          low: FhirQuantity(value: 70, unit: 'mg/dL'),
          high: FhirQuantity(value: 99, unit: 'mg/dL'),
        ),
      ],
      provenance: provenance,
    );

    final labB = FhirObservation(
      id: 'o2',
      patientId: 'p1',
      code: const FhirCodeableConcept(text: 'Fasting Blood Sugar'),
      effectiveDateTime: DateTime.utc(2026, 2, 10),
      valueQuantity: const FhirQuantity(value: 5.2, unit: 'mmol/l'),
      referenceRange: const [
        FhirReferenceRange(
          low: FhirQuantity(value: 3.9, unit: 'mmol/L'),
          high: FhirQuantity(value: 5.5, unit: 'mmol/L'),
        ),
      ],
      provenance: provenance,
    );

    final normA = normalizer.normalizeObservation(labA);
    final normB = normalizer.normalizeObservation(labB);

    expect(normA.canonicalCode, equals('2345-7'));
    expect(normB.canonicalCode, equals('2345-7'));
    expect(normA.normalizedUnit, equals('mg/dL'));
    expect(normB.normalizedUnit, equals('mg/dL'));
    expect(normA.normalizedValue, closeTo(108.0, 0.01));
    expect(normB.normalizedValue, closeTo(93.69, 0.05));
    expect(normB.normalizedRefLow, closeTo(70.27, 0.1));
    expect(normB.normalizedRefHigh, closeTo(99.10, 0.1));
    expect(normA.interpretation, equals(ObservationInterpretation.high));
    expect(normB.interpretation, equals(ObservationInterpretation.normal));
    expect(
      normA.observation.code.coding.any((c) => c.code == '2345-7'),
      isTrue,
    );
  });

  test('accurately converts units across HbA1c, lipids, hemoglobin, creatinine, and weight', () {
    final hba1c = normalizer.convertValue(
      loincCode: '4548-4',
      value: 48,
      fromUnit: 'mmol/mol',
      toUnit: '%',
    );
    expect((hba1c as Success<double>).value, closeTo(6.54, 0.02));

    final ldl = normalizer.convertValue(
      loincCode: '13457-7',
      value: 2.6,
      fromUnit: 'mmol/L',
      toUnit: 'mg/dL',
    );
    expect((ldl as Success<double>).value, closeTo(100.54, 0.1));

    final hb = normalizer.convertValue(
      loincCode: '718-7',
      value: 142,
      fromUnit: 'g/L',
      toUnit: 'g/dL',
    );
    expect((hb as Success<double>).value, closeTo(14.2, 0.01));

    final creatinine = normalizer.convertValue(
      loincCode: '2160-0',
      value: 88.4,
      fromUnit: 'µmol/L',
      toUnit: 'mg/dL',
    );
    expect((creatinine as Success<double>).value, closeTo(1.0, 0.01));

    final weight = normalizer.convertValue(
      loincCode: '29463-7',
      value: 154.324,
      fromUnit: 'lbs',
      toUnit: 'kg',
    );
    expect((weight as Success<double>).value, closeTo(70.0, 0.05));
  });

  test(
    'a local catalog code is enriched with the local system, never LOINC',
    () {
      final normalized = normalizer.normalizeObservation(
        FhirObservation(
          id: 'o-hrv',
          patientId: 'p1',
          code: const FhirCodeableConcept(text: 'HRV RMSSD'),
          effectiveDateTime: DateTime.utc(2026, 1, 10),
          valueQuantity: const FhirQuantity(value: 42, unit: 'ms'),
          provenance: provenance,
        ),
      );

      expect(normalized.canonicalCode, 'hrv-rmssd');
      expect(
        normalized.observation.code.coding.map((c) => (c.system, c.code)),
        [(MetricNormalizer.localMetricSystem, 'hrv-rmssd')],
      );
    },
  );

  test('rejects unsupported unit conversions with ValidationFailure', () {
    final invalid = normalizer.convertValue(
      loincCode: '718-7',
      value: 14.0,
      fromUnit: 'kg',
      toUnit: 'g/dL',
    );
    expect(invalid, isA<Failure<double>>());
    expect((invalid as Failure<double>).error, isA<ValidationFailure>());
  });

  test('assigns deterministic custom code and evaluates reference ranges for unknown tests', () {
    final customObs = FhirObservation(
      id: 'o-custom',
      patientId: 'p1',
      code: const FhirCodeableConcept(text: 'Vitamin D (25-OH)'),
      effectiveDateTime: DateTime.utc(2026, 3, 1),
      valueQuantity: const FhirQuantity(value: 18.0, unit: 'ng/mL'),
      referenceRange: const [
        FhirReferenceRange(
          low: FhirQuantity(value: 30.0, unit: 'ng/mL'),
          high: FhirQuantity(value: 100.0, unit: 'ng/mL'),
        ),
      ],
      provenance: provenance,
    );

    final normalized = normalizer.normalizeObservation(customObs);
    expect(normalized.canonicalCode, equals('custom:vitamin_d_25_oh'));
    expect(normalized.normalizedValue, equals(18.0));
    expect(normalized.interpretation, equals(ObservationInterpretation.low));
  });

  test('marks unconvertible units as unconvertible and drops unconverted normalized values while keeping same-unit interpretation', () {
    final obs = FhirObservation(
      id: 'o-unconv',
      patientId: 'p1',
      code: const FhirCodeableConcept(text: 'Fasting Glucose'),
      effectiveDateTime: DateTime.utc(2026, 3, 2),
      valueQuantity: const FhirQuantity(value: 118, unit: 'mg%'),
      referenceRange: const [
        FhirReferenceRange(
          low: FhirQuantity(value: 70, unit: 'mg%'),
          high: FhirQuantity(value: 100, unit: 'mg%'),
        ),
      ],
      provenance: provenance,
    );

    final normalized = normalizer.normalizeObservation(obs);
    expect(
      normalized.normalizationStatus,
      equals(ValueNormalizationStatus.unconvertible),
    );
    expect(normalized.normalizedValue, isNull);
    expect(normalized.normalizedUnit, isNull);
    expect(normalized.originalValue, equals(118));
    expect(normalized.originalUnit, equals('mg%'));
    expect(normalized.interpretation, equals(ObservationInterpretation.high));
  });

  test('marks catalog observation with empty unit as missingUnit without assuming canonical unit', () {
    final obs = FhirObservation(
      id: 'o-missing-unit',
      patientId: 'p1',
      code: const FhirCodeableConcept(text: 'Fasting Glucose'),
      effectiveDateTime: DateTime.utc(2026, 3, 3),
      valueQuantity: const FhirQuantity(value: 5.8, unit: ''),
      provenance: provenance,
    );

    final normalized = normalizer.normalizeObservation(obs);
    expect(
      normalized.normalizationStatus,
      equals(ValueNormalizationStatus.missingUnit),
    );
    expect(normalized.normalizedValue, isNull);
    expect(normalized.normalizedUnit, isNull);
    expect(normalized.originalValue, equals(5.8));
    expect(normalized.originalUnit, isNull);
    expect(normalized.interpretation, isNull);
  });

  test('inherits observation unit for empty-unit range bounds and drops unconvertible range bounds', () {
    final emptyRangeUnitObs = FhirObservation(
      id: 'o-range-inherit',
      patientId: 'p1',
      code: const FhirCodeableConcept(text: 'Fasting Glucose'),
      effectiveDateTime: DateTime.utc(2026, 3, 4),
      valueQuantity: const FhirQuantity(value: 5.2, unit: 'mmol/L'),
      referenceRange: const [
        FhirReferenceRange(
          low: FhirQuantity(value: 3.9, unit: ''),
          high: FhirQuantity(value: 5.5, unit: ''),
        ),
      ],
      provenance: provenance,
    );

    final inherited = normalizer.normalizeObservation(emptyRangeUnitObs);
    expect(inherited.normalizedRefLow, closeTo(70.27, 0.1));
    expect(inherited.normalizedRefHigh, closeTo(99.10, 0.1));
    expect(inherited.interpretation, equals(ObservationInterpretation.normal));

    final badRangeUnitObs = FhirObservation(
      id: 'o-range-bad',
      patientId: 'p1',
      code: const FhirCodeableConcept(text: 'Fasting Glucose'),
      effectiveDateTime: DateTime.utc(2026, 3, 5),
      valueQuantity: const FhirQuantity(value: 95, unit: 'mg/dL'),
      referenceRange: const [
        FhirReferenceRange(
          low: FhirQuantity(value: 3.9, unit: 'bogus_unit'),
          high: FhirQuantity(value: 99, unit: 'mg/dL'),
        ),
      ],
      provenance: provenance,
    );

    final dropped = normalizer.normalizeObservation(badRangeUnitObs);
    expect(dropped.normalizedRefLow, isNull);
    expect(dropped.normalizedRefHigh, closeTo(99, 0.01));
    expect(dropped.interpretation, equals(ObservationInterpretation.normal));
  });

  test('infers missing units when plausible in a single scale and flags ambiguous values', () {
    final glucoseDef = normalizer.definitionForCode('2345-7')!;
    final hba1cDef = normalizer.definitionForCode('4548-4')!;
    final creatinineDef = normalizer.definitionForCode('2160-0')!;
    final weightDef = normalizer.definitionForCode('29463-7')!;

    final gluSi = normalizer.inferMissingUnit(
      definition: glucoseDef,
      value: 5.8,
    );
    expect(gluSi.ambiguous, isFalse);
    expect(gluSi.inferredUnit, equals('mmol/L'));

    final gluConv = normalizer.inferMissingUnit(
      definition: glucoseDef,
      value: 95,
    );
    expect(gluConv.ambiguous, isFalse);
    expect(gluConv.inferredUnit, equals('mg/dL'));

    final a1cPct = normalizer.inferMissingUnit(
      definition: hba1cDef,
      value: 6.2,
    );
    expect(a1cPct.ambiguous, isFalse);
    expect(a1cPct.inferredUnit, equals('%'));

    final a1cMmol = normalizer.inferMissingUnit(
      definition: hba1cDef,
      value: 48,
    );
    expect(a1cMmol.ambiguous, isFalse);
    expect(a1cMmol.inferredUnit, equals('mmol/mol'));

    final creatSi = normalizer.inferMissingUnit(
      definition: creatinineDef,
      value: 88,
    );
    expect(creatSi.ambiguous, isFalse);
    expect(creatSi.inferredUnit, equals('umol/L'));

    final weightAmbiguous = normalizer.inferMissingUnit(
      definition: weightDef,
      value: 70,
    );
    expect(weightAmbiguous.ambiguous, isTrue);
    expect(weightAmbiguous.inferredUnit, isNull);
    expect(weightAmbiguous.candidateUnits, containsAll(['kg', 'lb']));
  });

  test('regional spellings resolve to the catalog metric', () {
    expect(normalizer.resolveMetric('Haemoglobin')?.loincCode, '718-7');
    expect(normalizer.resolveMetric('S. Creatinine')?.loincCode, '2160-0');
    expect(normalizer.resolveMetric('TLC')?.loincCode, '6690-2');
  });

  test(
    'converts catalog readings in units the catalog has no converter for',
    () {
      final normalizer = MetricNormalizer();
      final glucose = normalizer.convertValue(
        loincCode: '2345-7',
        value: 0.9,
        fromUnit: 'g/L',
        toUnit: 'mg/dL',
      );
      expect((glucose as Success<double>).value, closeTo(90, 0.1));

      final hba1c = normalizer.convertValue(
        loincCode: '4548-4',
        value: 48,
        fromUnit: 'mmol/mol',
        toUnit: '%',
      );
      expect((hba1c as Success<double>).value, closeTo(6.5, 0.05));

      expect(
        normalizer.convertUnits(value: 6.5, from: '%', to: 'mmol/mol'),
        isA<Failure<double>>(),
      );
    },
  );

  test('files results another app marks as serum under blood metrics', () {
    final json = FhirObservation(
      id: 'o-1',
      patientId: 'p1',
      code: const FhirCodeableConcept(text: 'Creatinine'),
      effectiveDateTime: DateTime.utc(2026, 5, 1),
      valueQuantity: const FhirQuantity(value: 1.0, unit: 'mg/dL'),
      provenance: const SourceProvenance(
        sourceType: RecordSourceType.manual,
        sourceName: 'Other app',
      ),
    ).toJson()..['specimen'] = {'display': 'Serum'};

    final normalized = MetricNormalizer().normalizeObservation(
      FhirObservation.fromJson(json),
    );
    expect(normalized.canonicalCode, '2160-0');
  });

  test('plots odd units only when the converted value is possible', () {
    final normalizer = MetricNormalizer();
    NormalizedObservation reading(String label, double value, String unit) =>
        normalizer.normalizeObservation(
          FhirObservation(
            id: 'o-$label-$value-$unit',
            patientId: 'p1',
            code: FhirCodeableConcept(text: label),
            effectiveDateTime: DateTime.utc(2026, 5, 1),
            valueQuantity: FhirQuantity(value: value, unit: unit),
            provenance: const SourceProvenance(
              sourceType: RecordSourceType.labPdf,
              sourceName: 'City Lab',
            ),
          ),
        );

    final typo = reading('Hemoglobin', 14, 'mg/L');
    expect(typo.normalizedValue, isNull);
    expect(typo.normalizationStatus, ValueNormalizationStatus.unconvertible);
    expect(reading('Glucose', 15, 'g/L').normalizedValue, closeTo(1500, 0.5));
    expect(reading('Hemoglobin', 0.9, 'g/dL').normalizedValue, 0.9);
    expect(reading('Glucose', 2500, 'mg/dL').normalizedValue, 2500);
  });

  test('normalizes scaled multiplication-format units and regional counts with bounds', () {
    final glucose = normalizer.normalizeObservation(
      FhirObservation(
        id: 'o-glu-scaled',
        patientId: 'p1',
        code: const FhirCodeableConcept(text: 'Glucose'),
        effectiveDateTime: DateTime.utc(2026, 2, 6),
        valueQuantity: const FhirQuantity(value: 0.095, unit: '(X 10^3 mg/dL)'),
        referenceRange: const [
          FhirReferenceRange(
            low: FhirQuantity(value: 0.07, unit: '(X 10^3 mg/dL)'),
            high: FhirQuantity(value: 0.1, unit: '(X 10^3 mg/dL)'),
          ),
        ],
        provenance: provenance,
      ),
    );
    expect(glucose.canonicalCode, '2345-7');
    expect(glucose.normalizedValue, closeTo(95.0, 1e-6));
    expect(glucose.normalizedUnit, 'mg/dL');
    expect(glucose.normalizedRefLow, closeTo(70.0, 1e-6));
    expect(glucose.normalizedRefHigh, closeTo(100.0, 1e-6));
    expect(glucose.originalValue, 0.095);
    expect(glucose.originalUnit, '(X 10^3 mg/dL)');
    expect(glucose.interpretation, ObservationInterpretation.normal);

    final platelet = normalizer.normalizeObservation(
      FhirObservation(
        id: 'o-plt-lakhs',
        patientId: 'p1',
        code: const FhirCodeableConcept(text: 'Platelet Count'),
        effectiveDateTime: DateTime.utc(2026, 2, 6),
        valueQuantity: const FhirQuantity(value: 1.52, unit: 'lakhs/cumm'),
        referenceRange: const [
          FhirReferenceRange(
            low: FhirQuantity(value: 1.5, unit: 'lakhs/cumm'),
            high: FhirQuantity(value: 4.1, unit: 'lakhs/cumm'),
          ),
        ],
        provenance: provenance,
      ),
    );
    expect(platelet.normalizedValue, closeTo(152.0, 1e-6));
    expect(platelet.normalizedUnit, '10*3/uL');
    expect(platelet.normalizedRefLow, closeTo(150.0, 1e-6));
    expect(platelet.normalizedRefHigh, closeTo(410.0, 1e-6));
    expect(platelet.interpretation, ObservationInterpretation.normal);

    final wbc = normalizer.normalizeObservation(
      FhirObservation(
        id: 'o-wbc-x103',
        patientId: 'p1',
        code: const FhirCodeableConcept(text: 'WBC'),
        effectiveDateTime: DateTime.utc(2026, 2, 6),
        valueQuantity: const FhirQuantity(value: 8.07, unit: 'X 10³ / µL'),
        referenceRange: const [
          FhirReferenceRange(
            low: FhirQuantity(value: 4.0, unit: 'X 10³ / µL'),
            high: FhirQuantity(value: 10.0, unit: 'X 10³ / µL'),
          ),
        ],
        provenance: provenance,
      ),
    );
    expect(wbc.normalizedValue, closeTo(8.07, 1e-6));
    expect(wbc.normalizedUnit, '10*3/uL');
    expect(wbc.normalizedRefLow, closeTo(4.0, 1e-6));
    expect(wbc.normalizedRefHigh, closeTo(10.0, 1e-6));
    expect(wbc.interpretation, ObservationInterpretation.normal);
  });

  test('delegates clinical polarity, critical bounds, and non-UCUM fallbacks to ClinicalMetadataRegistry', () {
    final crCl = ClinicalMetadataRegistry.polarityFor(
      name: 'Creatinine Clearance',
    );
    expect(crCl, ClinicalPolarity.lowOnly);
    expect(
      ClinicalMetadataRegistry.polarityFor(
        code: '2164-2',
        name: 'Creatinine Clearance',
      ),
      ClinicalPolarity.lowOnly,
    );
    expect(
      ClinicalMetadataRegistry.polarityFor(code: '2160-0', name: 'Creatinine'),
      ClinicalPolarity.highOnly,
    );
    expect(
      ClinicalMetadataRegistry.isHdl(name: 'Non-HDL Cholesterol'),
      isFalse,
    );
    expect(
      ClinicalMetadataRegistry.isHdl(name: 'Total Cholesterol/HDL Ratio'),
      isFalse,
    );
    expect(ClinicalMetadataRegistry.isHdl(name: 'HDL Cholesterol'), isTrue);

    expect(normalizer.definitionForCode('2345-7')!.criticalBounds?.low, 50.0);
    expect(
      normalizer.definitionForCode('2345-7')!.clinicalPolarity,
      ClinicalPolarity.both,
    );

    final hct = ClinicalMetadataRegistry.convertValue(
      value: 0.42,
      fromUnit: '1',
      toUnit: '%',
      code: '4544-3',
    );
    expect(hct.compatible, isTrue);
    expect(hct.value, closeTo(42.0, 1e-6));

    final inrForward = ClinicalMetadataRegistry.convertValue(
      value: 5.5,
      fromUnit: '',
      toUnit: 'Ratio',
      code: '6301-6',
    );
    expect(inrForward.compatible, isTrue);
    expect(inrForward.value, closeTo(5.5, 1e-6));

    final inrReverse = ClinicalMetadataRegistry.convertValue(
      value: 5.5,
      fromUnit: 'Ratio',
      toUnit: '',
      code: '6301-6',
    );
    expect(inrReverse.compatible, isTrue);
    expect(inrReverse.value, closeTo(5.5, 1e-6));

    final egfrReverse = ClinicalMetadataRegistry.convertValue(
      value: 14,
      fromUnit: 'mL/min/1.73m2',
      toUnit: '',
      code: '33914-3',
    );
    expect(egfrReverse.compatible, isTrue);
    expect(egfrReverse.value, closeTo(14.0, 1e-6));

    final potassium = ClinicalMetadataRegistry.convertValue(
      value: 6.2,
      fromUnit: 'mEq/L',
      toUnit: 'mmol/L',
      code: '2823-3',
    );
    expect(potassium.compatible, isTrue);
    expect(potassium.value, closeTo(6.2, 1e-6));
  });

  test('every bundled LOINC naming a known blood test in another specimen keeps that specimen', () {
    final kb = LoincKnowledgeBase.parseGzip(
      File('assets/loinc/loinc_lab_subset.tsv.gz').readAsBytesSync(),
    );
    final bloodCodes = {
      for (final rule in ClinicalMetadataRegistry.rules) ...[
        rule.primaryCode,
        ...rule.alternateCodes,
      ],
      for (final definition in normalizer.definitions) definition.loincCode,
    };
    bool isBlood(LoincTerm term) =>
        term.specimen == Specimen.blood || term.system.startsWith('PPP');
    final components = {
      for (final code in bloodCodes)
        if (kb.byCode(code) case final term? when isBlood(term)) term.component,
    }..remove('Glomerular filtration rate');

    final wrong = [
      for (final term in kb.terms)
        if (!isBlood(term) &&
            components.contains(term.component) &&
            !bloodCodes.contains(term.code) &&
            specimenForCode(term.code) != term.specimen)
          '${term.code} ${term.longCommonName}',
    ];
    expect(components, hasLength(greaterThan(30)));
    expect(wrong, isEmpty);

    final silent = [
      for (final term in kb.terms)
        if (term.component.split('^').first == 'Glucose' &&
            term.specimen == Specimen.blood &&
            !term.system.contains(RegExp('BldCo|dot')) &&
            term.exampleUcumUnits.any({'mg/dL', 'mmol/L'}.contains) &&
            ClinicalMetadataRegistry.criticalBoundsFor(term.code) == null)
          term.code,
    ];
    expect(silent, isEmpty, reason: 'blood glucose without panic limits');
    for (final code in ['3048-6', '33256-9', '46099-8', '29349-8']) {
      expect(ClinicalMetadataRegistry.criticalBoundsFor(code), isNotNull);
    }

    for (final rule in ClinicalMetadataRegistry.rules) {
      if (rule.criticalBounds == null) continue;
      for (final code in [rule.primaryCode, ...rule.alternateCodes]) {
        final term = kb.byCode(code);
        if (term == null) continue;
        expect(isBlood(term), isTrue, reason: '$code is not a blood test');
        expect(term.system, isNot(contains('BldCo')), reason: code);
        final unit = term.exampleUcumUnits.firstOrNull;
        if (unit == null) continue;
        expect(
          ClinicalMetadataRegistry.toCanonical(
            value: 1,
            unit: unit.startsWith('{') ? 'Ratio' : unit,
            code: code,
          ).compatible,
          isTrue,
          reason: '$code in $unit cannot be compared with its limits',
        );
      }
    }
  });

  test('a urine LOINC without a specimen is not stored as the serum test', () {
    final normalized = normalizer.normalizeObservation(
      FhirObservation(
        id: 'u1',
        patientId: 'p1',
        code: const FhirCodeableConcept(
          text: 'Creatinine',
          coding: [
            FhirCoding(system: MetricNormalizer.loincSystem, code: '2161-8'),
          ],
        ),
        effectiveDateTime: DateTime.utc(2026, 1, 10),
        valueQuantity: const FhirQuantity(value: 110, unit: 'mg/dL'),
        provenance: provenance,
      ),
    );
    expect(normalized.canonicalCode, '2161-8');
  });

  test('"1" and "Ratio" are one unit only for tests measured as a ratio', () {
    bool compatible(String from, String to, {String? code, String? name}) =>
        ClinicalMetadataRegistry.convertValue(
          value: 1.5,
          fromUnit: from,
          toUnit: to,
          code: code,
          name: name,
        ).compatible;

    expect(compatible('1', 'Ratio', code: '6301-6'), isTrue);
    expect(compatible('1', 'Ratio', name: 'TC/HDL'), isTrue);
    expect(compatible('1', 'Ratio', code: '2345-7'), isFalse);
    expect(compatible('1', 'Ratio', code: '33914-3'), isFalse);
    expect(compatible('1', 'Ratio', code: 'custom:foo'), isFalse);
    expect(compatible('Ratio', 'ratio', code: 'custom:a_g'), isTrue);
  });

  test('UA after a serum word is uric acid, elsewhere urinalysis', () {
    expect(Specimen.namedIn('S. UA'), Specimen.unknown);
    expect(Specimen.namedIn('Serum UA'), Specimen.unknown);
    expect(Specimen.namedIn('Glucose, UA'), Specimen.urine);
  });

  test('HDL ratios and non-HDL never resolve to the HDL rule', () {
    for (final name in [
      'TC/HDL',
      'TC:HDL',
      'Chol/HDL',
      'Cholesterol/HDL',
      'LDL/HDL',
      'LDL / HDL Ratio',
      'HDL Ratio',
      'nonhdl',
      'Non-HDL',
      'Non\u2013HDL Cholesterol',
      'NonHDL Cholesterol',
    ]) {
      expect(ClinicalMetadataRegistry.isHdl(name: name), isFalse, reason: name);
      expect(
        ClinicalMetadataRegistry.polarityFor(name: name),
        isNot(ClinicalPolarity.lowOnly),
        reason: name,
      );
    }
    expect(ClinicalMetadataRegistry.isHdl(name: 'HDL-C, Direct'), isTrue);
    expect(ClinicalMetadataRegistry.isHdl(name: 'Cholesterol: HDL'), isTrue);
  });

  test('a hemoglobin printed in capitals as G/L means grams', () {
    final converted = normalizer.convertValue(
      loincCode: '718-7',
      value: 135,
      fromUnit: 'G/L',
      toUnit: 'g/dL',
    );
    expect((converted as Success<double>).value, closeTo(13.5, 1e-9));
  });
}
