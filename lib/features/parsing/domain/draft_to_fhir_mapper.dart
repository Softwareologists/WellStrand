import 'package:phr/core/fhir/fhir_provenance.dart';
import 'package:phr/core/fhir/fhir_resources.dart';
import 'package:phr/core/fhir/fhir_types.dart';
import 'package:phr/core/normalization/match_rules.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/normalization/specimen.dart';
import 'package:phr/core/normalization/status_interpretation.dart';
import 'package:phr/core/normalization/status_vocabulary.dart';
import 'package:phr/features/parsing/domain/parsed_report_draft.dart';

class DraftToFhirMapper {
  const DraftToFhirMapper(this._normalizer);

  final MetricNormalizer _normalizer;

  /// Builds the report and its observations from a reviewed draft. A code
  /// that a saved test name match supplies is not stored as a coding, so the
  /// reading regroups when the user removes that match.
  ({FhirDiagnosticReport report, List<FhirObservation> observations}) map({
    required ParsedReportDraft draft,
    required String patientId,
    required String reportId,
    required DateTime reportDate,
    String? attachmentSha256,
  }) {
    final effectiveDate = reportDate.toUtc();
    const provenance = SourceProvenance(
      sourceType: RecordSourceType.labPdf,
      sourceName: SourceProvenance.labPdfSourceName,
    );

    final observations = <FhirObservation>[];
    final observationIds = <String>[];

    for (var i = 0; i < draft.observations.length; i++) {
      final item = draft.observations[i];
      final obsId = '$reportId-obs-${i + 1}';
      observationIds.add(obsId);

      final resolved = _normalizer.resolveMetric(
        item.canonicalCode ?? item.rawLabel,
        specimen: item.specimen,
      );
      final loincCode = item.canonicalCode ?? resolved?.loincCode;
      final displayName =
          item.canonicalName ?? resolved?.canonicalName ?? item.rawLabel;

      final rule = _normalizer.matchRules.lookup(item.rawLabel, item.specimen);
      final fromRule =
          rule?.decision == MatchDecision.accept &&
          rule?.targetCode == loincCode;
      final coding = <FhirCoding>[
        if (loincCode != null && !loincCode.startsWith('custom:') && !fromRule)
          FhirCoding(
            system: MetricNormalizer.loincSystem,
            code: loincCode,
            display: displayName,
          ),
      ];

      final unit = item.unit?.trim() ?? '';
      final quantity = item.numericValue != null
          ? FhirQuantity(value: item.numericValue!, unit: unit)
          : null;

      final ranges = <FhirReferenceRange>[
        if (item.refLow != null ||
            item.refHigh != null ||
            item.rawReferenceText != null)
          FhirReferenceRange(
            low: item.refLow != null
                ? FhirQuantity(value: item.refLow!, unit: unit)
                : null,
            high: item.refHigh != null
                ? FhirQuantity(value: item.refHigh!, unit: unit)
                : null,
            text: item.rawReferenceText,
          ),
      ];

      final interpretation = interpretDraft(item);

      observations.add(
        FhirObservation(
          id: obsId,
          patientId: patientId,
          reportId: reportId,
          code: FhirCodeableConcept(coding: coding, text: item.rawLabel),
          effectiveDateTime: effectiveDate,
          valueQuantity: quantity,
          valueString: item.textValue,
          referenceRange: ranges,
          interpretation: interpretation == ObservationInterpretation.unknown
              ? null
              : interpretation,
          specimen: item.specimen == Specimen.unknown ? null : item.specimen,
          sectionHeading: item.sectionHeading,
          provenance: provenance,
        ),
      );
    }

    final report = FhirDiagnosticReport(
      id: reportId,
      patientId: patientId,
      title: draft.reportTitle,
      effectiveDateTime: effectiveDate,
      observationIds: observationIds,
      attachmentSha256: attachmentSha256,
      provenance: provenance,
    );

    return (report: report, observations: observations);
  }

  /// The interpretation a draft row is saved with: numbers against their
  /// range, count ranges by their midpoint, statuses by [interpretStatus],
  /// and the printed flag when nothing else decides.
  ObservationInterpretation? interpretDraft(ExtractedObservationDraft item) {
    final catalogExpected = _normalizer
        .resolveMetric(
          item.canonicalCode ?? item.rawLabel,
          specimen: item.specimen,
        )
        ?.expectedStatus;
    final hasRange = item.refLow != null || item.refHigh != null;
    final numeric = item.numericValue;
    if (numeric != null) {
      final computed = hasRange
          ? _normalizer.evaluateInterpretation(
              value: numeric,
              refLow: item.refLow,
              refHigh: item.refHigh,
            )
          : null;
      if (computed != null && computed != ObservationInterpretation.unknown) {
        return computed;
      }
      return interpretPrintedFlag(item.printedFlag);
    }
    final text = item.textValue;
    if (text == null) return null;
    final midpoint = StatusVocabulary.parse(text)?.midpoint;
    if (midpoint != null) {
      if (!hasRange) return interpretPrintedFlag(item.printedFlag);
      return _normalizer.evaluateInterpretation(
        value: midpoint,
        refLow: item.refLow,
        refHigh: item.refHigh,
      );
    }
    return interpretStatus(
      value: text,
      printedFlag: item.printedFlag,
      referenceText: item.rawReferenceText,
      expectedStatus: expectedStatusOf(
        label: item.rawLabel,
        specimen: item.specimen,
        catalogExpected: catalogExpected,
      ),
    );
  }
}
