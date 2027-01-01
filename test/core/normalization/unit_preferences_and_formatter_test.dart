import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:phr/core/fhir/fhir_provenance.dart';
import 'package:phr/core/fhir/fhir_record_repository.dart';
import 'package:phr/core/fhir/fhir_resources.dart';
import 'package:phr/core/fhir/fhir_types.dart';
import 'package:phr/core/normalization/drift_unit_preferences_repository.dart';
import 'package:phr/core/normalization/metric_display_formatter.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/normalization/unit_preferences.dart';
import 'package:phr/core/storage/database/app_database.dart';
import 'package:phr/core/storage/database/sqlcipher_loader.dart';
import 'package:phr/core/utils/result.dart';
import 'package:path/path.dart' as p;

import '../../support/host_sqlcipher.dart';

void main() {
  late Directory tempDir;
  late AppDatabase db;
  late MetricNormalizer normalizer;
  late MetricDisplayFormatter formatter;

  setUpAll(verifyHostSqlCipher);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('phr_unit_prefs_');
    db = AppDatabase(
      await openEncryptedExecutor(
        file: File(p.join(tempDir.path, 'prefs.db')),
        passphrase: 'unit-prefs-test-key',
        runInBackground: false,
      ),
    );
    normalizer = MetricNormalizer();
    formatter = MetricDisplayFormatter(normalizer);
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('derives locale defaults and persists unit system and metric overrides in SQLCipher', () async {
    expect(
      UnitPreferences.defaultSystemForCountryCode('US'),
      equals(UnitSystem.conventional),
    );
    expect(
      UnitPreferences.defaultSystemForCountryCode('IN'),
      equals(UnitSystem.si),
    );
    expect(
      UnitPreferences.defaultSystemForCountryCode(null),
      equals(UnitSystem.si),
    );

    final repo = DriftUnitPreferencesRepository(
      db,
      fallbackSystem: UnitSystem.conventional,
    );
    final initial = await repo.load();
    expect((initial as Success<UnitPreferences?>).value, isNull);

    final savedPrefs = const UnitPreferences(defaultSystem: UnitSystem.si)
        .withMetricOverride('2345-7', 'mg/dL');
    expect(await repo.save(savedPrefs), isA<Success<void>>());

    final reloaded = (await repo.load() as Success<UnitPreferences?>).value!;
    expect(reloaded, equals(savedPrefs));
    expect(
      reloaded.preferredUnitFor(normalizer.definitionForCode('2345-7')!),
      equals('mg/dL'),
    );
    expect(
      reloaded.preferredUnitFor(normalizer.definitionForCode('2160-0')!),
      equals('umol/L'),
    );
  });

  test('formats converted values with reported subtitles and preserves unconvertible readings', () {
    const provenance = SourceProvenance(
      sourceType: RecordSourceType.labPdf,
      sourceName: 'Apollo',
    );
    final normGlucose = normalizer.normalizeObservation(
      FhirObservation(
        id: 'obs-1',
        patientId: 'p1',
        code: const FhirCodeableConcept(text: 'Fasting Glucose'),
        effectiveDateTime: DateTime.utc(2026, 4, 1),
        valueQuantity: const FhirQuantity(value: 6.1, unit: 'mmol/L'),
        referenceRange: const [
          FhirReferenceRange(
            low: FhirQuantity(value: 3.9, unit: 'mmol/L'),
            high: FhirQuantity(value: 5.5, unit: 'mmol/L'),
          ),
        ],
        provenance: provenance,
      ),
    );

    final indexed = IndexedObservation(
      observation: normGlucose.observation,
      canonicalCode: normGlucose.canonicalCode,
      canonicalDisplayName: normGlucose.canonicalDisplayName,
      normalizedValue: normGlucose.normalizedValue,
      normalizedUnit: normGlucose.normalizedUnit,
      originalValue: normGlucose.originalValue,
      originalUnit: normGlucose.originalUnit,
      normalizationStatus: normGlucose.normalizationStatus,
      normalizedRefLow: normGlucose.normalizedRefLow,
      normalizedRefHigh: normGlucose.normalizedRefHigh,
      interpretation: normGlucose.interpretation,
    );

    final convFormatted = formatter.formatIndexedObservation(
      indexed,
      preferences: const UnitPreferences(
        defaultSystem: UnitSystem.conventional,
      ),
    );
    expect([1.015, 1.0, 5.5506].map(formatter.formatNumber), [
      '1.015',
      '1',
      '5.55',
    ]);
    expect(convFormatted.displayUnit, equals('mg/dL'));
    expect(convFormatted.formattedValue, equals('110'));
    expect(convFormatted.wasConverted, isTrue);
    expect(convFormatted.reportedDisplay, equals('6.1 mmol/L'));
    expect(convFormatted.displayRefLow, closeTo(70.27, 0.1));
    expect(convFormatted.displayRefHigh, closeTo(99.10, 0.1));

    final siFormatted = formatter.formatIndexedObservation(
      indexed,
      preferences: const UnitPreferences(defaultSystem: UnitSystem.si),
    );
    expect(siFormatted.displayUnit, equals('mmol/L'));
    expect(siFormatted.formattedValue, equals('6.1'));
    expect(siFormatted.wasConverted, isFalse);

    final unconvIndexed = IndexedObservation(
      observation: FhirObservation(
        id: 'obs-2',
        patientId: 'p1',
        code: const FhirCodeableConcept(text: 'Fasting Glucose'),
        effectiveDateTime: DateTime.utc(2026, 4, 2),
        valueQuantity: const FhirQuantity(value: 104, unit: 'mg%'),
        provenance: provenance,
      ),
      canonicalCode: '2345-7',
      canonicalDisplayName: 'Fasting Glucose',
      originalValue: 104,
      originalUnit: 'mg%',
      normalizationStatus: ValueNormalizationStatus.unconvertible,
    );
    final unconvFormatted = formatter.formatIndexedObservation(
      unconvIndexed,
      preferences: const UnitPreferences(defaultSystem: UnitSystem.si),
    );
    expect(unconvFormatted.isUnconvertible, isTrue);
    expect(unconvFormatted.formattedValueWithUnit, equals('104 mg%'));

    final censoredIndexed = IndexedObservation(
      observation: FhirObservation(
        id: 'obs-3',
        patientId: 'p1',
        code: const FhirCodeableConcept(text: 'eGFR'),
        effectiveDateTime: DateTime.utc(2026, 4, 3),
        valueString: '<15',
        referenceRange: const [FhirReferenceRange(text: '>=60 mL/min/1.73m2')],
        provenance: provenance,
      ),
      canonicalCode: '33914-3',
      canonicalDisplayName: 'eGFR',
      normalizationStatus: ValueNormalizationStatus.qualitative,
    );
    final censoredFormatted = formatter.formatIndexedObservation(
      censoredIndexed,
      preferences: const UnitPreferences(
        defaultSystem: UnitSystem.conventional,
      ),
    );
    expect(censoredFormatted.isQualitative, isTrue);
    expect(censoredFormatted.isCensoredNumeric, isTrue);
    expect(censoredFormatted.displayValue, isNull);
    expect(censoredFormatted.displayUnit, 'mL/min/1.73m2');
    expect(censoredFormatted.displayRangeText, '>=60 mL/min/1.73m2');
  });
}
