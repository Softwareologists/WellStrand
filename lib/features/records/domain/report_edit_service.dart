import 'package:equatable/equatable.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/fhir/fhir_provenance.dart';
import 'package:phr/core/fhir/fhir_record_repository.dart';
import 'package:phr/core/fhir/fhir_resources.dart';
import 'package:phr/core/fhir/fhir_types.dart';
import 'package:phr/core/normalization/loinc_knowledge_base.dart';
import 'package:phr/core/normalization/match_rule_service.dart';
import 'package:phr/core/normalization/match_rules.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/normalization/metric_resolver.dart';
import 'package:phr/core/normalization/specimen.dart';
import 'package:phr/core/normalization/status_interpretation.dart';
import 'package:phr/core/normalization/status_vocabulary.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/records/domain/records_models.dart';

class EditableReportDraft extends Equatable {
  const EditableReportDraft({
    required this.reportId,
    required this.profileId,
    required this.title,
    required this.sourceName,
    required this.sourceType,
    required this.effectiveDateTime,
    required this.observations,
    this.attachmentSha256,
    this.status = 'final',
  });

  final String reportId;
  final String profileId;
  final String title;
  final String sourceName;
  final RecordSourceType sourceType;
  final DateTime effectiveDateTime;
  final String? attachmentSha256;
  final String status;
  final List<EditableObservation> observations;

  EditableReportDraft copyWith({
    String? title,
    String? sourceName,
    RecordSourceType? sourceType,
    DateTime? effectiveDateTime,
    String? attachmentSha256,
    String? status,
    List<EditableObservation>? observations,
  }) {
    return EditableReportDraft(
      reportId: reportId,
      profileId: profileId,
      title: title ?? this.title,
      sourceName: sourceName ?? this.sourceName,
      sourceType: sourceType ?? this.sourceType,
      effectiveDateTime: effectiveDateTime ?? this.effectiveDateTime,
      attachmentSha256: attachmentSha256 ?? this.attachmentSha256,
      status: status ?? this.status,
      observations: observations ?? this.observations,
    );
  }

  @override
  List<Object?> get props => [
    reportId,
    profileId,
    title,
    sourceName,
    sourceType,
    effectiveDateTime,
    attachmentSha256,
    status,
    observations,
  ];
}

class EditableObservation extends Equatable {
  const EditableObservation({
    required this.id,
    required this.rawLabel,
    required this.isNumeric,
    this.numericValue,
    this.textValue,
    this.unit,
    this.refLow,
    this.refHigh,
    this.rawReferenceText,
    this.matchedCode,
    this.matchedName,
    this.codeMatchChanged = false,
    this.rememberMatchRule = true,
    this.specimen = Specimen.unknown,
    this.sectionHeading,
    this.category = 'laboratory',
  });

  final String id;
  final String rawLabel;
  final bool isNumeric;
  final double? numericValue;
  final String? textValue;
  final String? unit;
  final double? refLow;
  final double? refHigh;
  final String? rawReferenceText;
  final String? matchedCode;
  final String? matchedName;
  final bool codeMatchChanged;
  final bool rememberMatchRule;
  final Specimen specimen;
  final String? sectionHeading;
  final String category;

  EditableObservation copyWith({
    String? id,
    String? rawLabel,
    bool? isNumeric,
    double? numericValue,
    bool clearNumericValue = false,
    String? textValue,
    bool clearTextValue = false,
    String? unit,
    bool clearUnit = false,
    double? refLow,
    bool clearRefLow = false,
    double? refHigh,
    bool clearRefHigh = false,
    String? rawReferenceText,
    bool clearRawReferenceText = false,
    String? matchedCode,
    bool clearMatchedCode = false,
    String? matchedName,
    bool clearMatchedName = false,
    bool? codeMatchChanged,
    bool? rememberMatchRule,
    Specimen? specimen,
    String? sectionHeading,
    String? category,
  }) {
    return EditableObservation(
      id: id ?? this.id,
      rawLabel: rawLabel ?? this.rawLabel,
      isNumeric: isNumeric ?? this.isNumeric,
      numericValue: clearNumericValue
          ? null
          : (numericValue ?? this.numericValue),
      textValue: clearTextValue ? null : (textValue ?? this.textValue),
      unit: clearUnit ? null : (unit ?? this.unit),
      refLow: clearRefLow ? null : (refLow ?? this.refLow),
      refHigh: clearRefHigh ? null : (refHigh ?? this.refHigh),
      rawReferenceText: clearRawReferenceText
          ? null
          : (rawReferenceText ?? this.rawReferenceText),
      matchedCode: clearMatchedCode ? null : (matchedCode ?? this.matchedCode),
      matchedName: clearMatchedName ? null : (matchedName ?? this.matchedName),
      codeMatchChanged: codeMatchChanged ?? this.codeMatchChanged,
      rememberMatchRule: rememberMatchRule ?? this.rememberMatchRule,
      specimen: specimen ?? this.specimen,
      sectionHeading: sectionHeading ?? this.sectionHeading,
      category: category ?? this.category,
    );
  }

  @override
  List<Object?> get props => [
    id,
    rawLabel,
    isNumeric,
    numericValue,
    textValue,
    unit,
    refLow,
    refHigh,
    rawReferenceText,
    matchedCode,
    matchedName,
    codeMatchChanged,
    rememberMatchRule,
    specimen,
    sectionHeading,
    category,
  ];
}

class MetricSearchCandidate extends Equatable {
  const MetricSearchCandidate({
    required this.code,
    required this.name,
    this.panelName,
    this.exampleUnits = const [],
    this.isCatalog = false,
  });

  final String code;
  final String name;
  final String? panelName;
  final List<String> exampleUnits;
  final bool isCatalog;

  @override
  List<Object?> get props => [code, name, panelName, exampleUnits, isCatalog];
}

class ReportEditService {
  ReportEditService({
    required this.recordRepository,
    required this.metricNormalizer,
    this.knowledgeBase,
    this.matchRuleService,
  });

  static final RegExp _loincCodePattern = RegExp(r'^\d+-\d$');

  final FhirRecordRepository recordRepository;
  final MetricNormalizer metricNormalizer;
  final LoincKnowledgeBase? knowledgeBase;
  final MatchRuleService? matchRuleService;

  EditableReportDraft fromDetail(ReportDetailData detail) {
    final report = detail.report;
    final observations = <EditableObservation>[];
    for (final item in detail.observations) {
      final obs = item.observation;
      final label = obs.code.text?.trim();
      final rawLabel = label != null && label.isNotEmpty
          ? label
          : item.canonicalDisplayName;
      final isNumeric = obs.valueQuantity != null;
      final trimmedOrigUnit = item.originalUnit?.trim();
      final trimmedQtyUnit = obs.valueQuantity?.unit.trim();
      final unit = (trimmedOrigUnit != null && trimmedOrigUnit.isNotEmpty)
          ? trimmedOrigUnit
          : (trimmedQtyUnit != null && trimmedQtyUnit.isNotEmpty
                ? trimmedQtyUnit
                : null);
      final primaryRange = obs.referenceRange.isNotEmpty
          ? obs.referenceRange.first
          : null;
      final matchedCode = item.canonicalCode.startsWith('custom:')
          ? null
          : item.canonicalCode;
      final matchedName = matchedCode == null
          ? null
          : (metricNormalizer.definitionForCode(matchedCode)?.canonicalName ??
                knowledgeBase?.byCode(matchedCode)?.shortName ??
                item.canonicalDisplayName);

      observations.add(
        EditableObservation(
          id: obs.id,
          rawLabel: rawLabel,
          isNumeric: isNumeric,
          numericValue: isNumeric
              ? (item.originalValue ?? obs.valueQuantity?.value)
              : null,
          textValue: obs.valueString,
          unit: unit,
          refLow: primaryRange?.low?.value,
          refHigh: primaryRange?.high?.value,
          rawReferenceText: primaryRange?.text,
          matchedCode: matchedCode,
          matchedName: matchedName,
          specimen: item.specimen,
          sectionHeading: obs.sectionHeading,
          category: obs.category,
        ),
      );
    }

    return EditableReportDraft(
      reportId: report.id,
      profileId: report.patientId,
      title: report.title,
      sourceName: report.provenance.sourceName,
      sourceType: report.provenance.sourceType,
      effectiveDateTime: report.effectiveDateTime,
      attachmentSha256: report.attachmentSha256,
      status: report.status,
      observations: observations,
    );
  }

  List<MetricSearchCandidate> searchMetrics(
    String query, {
    Specimen specimen = Specimen.unknown,
    int limit = 30,
  }) {
    final trimmed = query.trim();
    final lowerQuery = trimmed.toLowerCase();
    final normalizedQuery = normalizeMetricLabel(trimmed);
    final results = <MetricSearchCandidate>[];
    final seenCodes = <String>{};

    final defs = metricNormalizer.definitions.toList()
      ..sort((a, b) => a.canonicalName.compareTo(b.canonicalName));

    for (final def in defs) {
      if (results.length >= limit) break;
      final matches =
          trimmed.isEmpty ||
          def.loincCode.toLowerCase().contains(lowerQuery) ||
          def.canonicalName.toLowerCase().contains(lowerQuery) ||
          def.panelName.toLowerCase().contains(lowerQuery) ||
          def.aliases.any(
            (alias) =>
                alias.toLowerCase().contains(lowerQuery) ||
                (normalizedQuery.isNotEmpty &&
                    normalizeMetricLabel(alias).contains(normalizedQuery)),
          );
      if (!matches) continue;
      if (seenCodes.add(def.loincCode.toLowerCase())) {
        results.add(
          MetricSearchCandidate(
            code: def.loincCode,
            name: def.canonicalName,
            panelName: def.panelName,
            exampleUnits: def.supportedUnits,
            isCatalog: true,
          ),
        );
      }
    }

    final kb = knowledgeBase;
    if (kb != null &&
        !kb.isEmpty &&
        trimmed.isNotEmpty &&
        results.length < limit) {
      final candidateTerms = <String, LoincTerm>{};
      final exactCode = kb.byCode(trimmed);
      if (exactCode != null) {
        candidateTerms[exactCode.code] = exactCode;
      }

      final tokens = [
        for (final word in normalizedQuery.split(' '))
          if (word.isNotEmpty && !loincIndexStopTokens.contains(word)) word,
      ];
      if (tokens.isNotEmpty) {
        for (final term in kb.termsForToken(tokens.first)) {
          candidateTerms[term.code] = term;
        }
        for (final token in tokens.skip(1)) {
          for (final term in kb.termsForToken(token)) {
            candidateTerms[term.code] = term;
          }
        }
      }

      final filteredTerms = candidateTerms.values.where((term) {
        if (seenCodes.contains(term.code.toLowerCase())) return false;
        final haystack =
            '${term.code} ${term.component} ${term.shortName} ${term.longCommonName}'
                .toLowerCase();
        if (haystack.contains(lowerQuery)) return true;
        if (tokens.isNotEmpty) {
          return tokens.every(haystack.contains);
        }
        return false;
      }).toList();

      filteredTerms.sort((a, b) {
        final aExact = a.code.toLowerCase() == lowerQuery ? 0 : 1;
        final bExact = b.code.toLowerCase() == lowerQuery ? 0 : 1;
        if (aExact != bExact) return aExact.compareTo(bExact);
        final aRanked = a.commonTestRank > 0 ? 0 : 1;
        final bRanked = b.commonTestRank > 0 ? 0 : 1;
        if (aRanked != bRanked) return aRanked.compareTo(bRanked);
        if (a.commonTestRank != b.commonTestRank) {
          return a.commonTestRank.compareTo(b.commonTestRank);
        }
        final aSpec = _matchesSpecimenRank(a.specimen, specimen);
        final bSpec = _matchesSpecimenRank(b.specimen, specimen);
        if (aSpec != bSpec) return aSpec.compareTo(bSpec);
        return a.shortName.compareTo(b.shortName);
      });

      for (final term in filteredTerms) {
        if (results.length >= limit) break;
        if (seenCodes.add(term.code.toLowerCase())) {
          final displayName = term.shortName.isNotEmpty
              ? term.shortName
              : term.component;
          results.add(
            MetricSearchCandidate(
              code: term.code,
              name: displayName,
              panelName: term.loincClass.isNotEmpty ? term.loincClass : null,
              exampleUnits: term.exampleUcumUnits,
              isCatalog: false,
            ),
          );
        }
      }
    }

    return results;
  }

  static int _matchesSpecimenRank(Specimen termSpecimen, Specimen target) {
    if (target == Specimen.unknown) {
      return termSpecimen == Specimen.blood ? 0 : 1;
    }
    return termSpecimen == target ? 0 : 1;
  }

  String? unitValidationWarning({
    required String? unit,
    required String? matchedCode,
    required double? numericValue,
  }) {
    if (numericValue == null || matchedCode == null) return null;
    final trimmedUnit = unit?.trim() ?? '';
    if (trimmedUnit.isEmpty) return null;
    final def = metricNormalizer.definitionForCode(matchedCode);
    if (def == null) return null;

    final conversion = metricNormalizer.convertValue(
      loincCode: def.loincCode,
      value: numericValue,
      fromUnit: trimmedUnit,
      toUnit: def.canonicalUnit,
    );
    if (conversion is Failure<double>) {
      final canonical = UnitNormalizer.canonicalize(trimmedUnit);
      final expected = def.supportedUnits.join(', ');
      return 'Unit "$canonical" is not recognized for ${def.canonicalName} '
          '(expected $expected)';
    }
    return null;
  }

  Future<Result<FhirDiagnosticReport>> saveEditedReport(
    EditableReportDraft draft,
  ) async {
    final trimmedTitle = draft.title.trim();
    if (trimmedTitle.isEmpty) {
      return const Failure(ValidationFailure('Report title cannot be empty.'));
    }
    if (draft.observations.isEmpty) {
      return const Failure(
        ValidationFailure('Keep at least one result before saving.'),
      );
    }

    for (final obs in draft.observations) {
      if (obs.rawLabel.trim().isEmpty) {
        return const Failure(
          ValidationFailure('Every test result must have a name.'),
        );
      }
      if (obs.isNumeric && obs.numericValue == null) {
        return Failure(
          ValidationFailure(
            'Test result "${obs.rawLabel.trim()}" must have a numeric value.',
          ),
        );
      }
      if (!obs.isNumeric && (obs.textValue?.trim().isEmpty ?? true)) {
        return Failure(
          ValidationFailure(
            'Test result "${obs.rawLabel.trim()}" must have a result value.',
          ),
        );
      }
    }

    final ruleService = matchRuleService;
    if (ruleService != null) {
      for (final obs in draft.observations) {
        if (!obs.codeMatchChanged) continue;
        final label = obs.rawLabel.trim();
        final existingRule = metricNormalizer.matchRules.lookup(
          label,
          obs.specimen,
        );
        final resolved = metricNormalizer.resolveMetric(
          label,
          specimen: obs.specimen,
        );

        if (obs.matchedCode != null) {
          final targetCode = obs.matchedCode!;
          final ruleConflicts =
              existingRule != null &&
              (existingRule.decision != MatchDecision.accept ||
                  existingRule.targetCode != targetCode);
          final resolvedConflicts =
              resolved != null && resolved.loincCode != targetCode;
          if (obs.rememberMatchRule || ruleConflicts || resolvedConflicts) {
            final saved = await ruleService.acceptMatch(
              label: label,
              specimen: obs.specimen,
              candidate: MatchCandidate(
                code: targetCode,
                name: obs.matchedName ?? targetCode,
                tier: MatchTier.overlay,
              ),
            );
            if (saved is Failure<MatchRule>) {
              return Failure(saved.error);
            }
          }
        } else {
          final ruleConflicts =
              existingRule != null &&
              existingRule.decision != MatchDecision.separate;
          final resolvedConflicts = resolved != null;
          if (obs.rememberMatchRule || ruleConflicts || resolvedConflicts) {
            final saved = await ruleService.keepSeparate(
              label: label,
              specimen: obs.specimen,
              source: MatchSource.manual,
            );
            if (saved is Failure<MatchRule>) {
              return Failure(saved.error);
            }
          }
        }
      }
    }

    final sourceName = draft.sourceName.trim().isEmpty
        ? 'Lab Report'
        : draft.sourceName.trim();
    final provenance = SourceProvenance(
      sourceType: draft.sourceType,
      sourceName: sourceName,
    );
    final effectiveDate = draft.effectiveDateTime.toUtc();
    final stamp = DateTime.now().toUtc().microsecondsSinceEpoch;

    final observations = <FhirObservation>[];
    final observationIds = <String>[];

    for (var i = 0; i < draft.observations.length; i++) {
      final obs = draft.observations[i];
      final obsId = obs.id.trim().isNotEmpty
          ? obs.id.trim()
          : '${draft.reportId}-obs-$stamp-${i + 1}';
      observationIds.add(obsId);

      final label = obs.rawLabel.trim();
      final rule = metricNormalizer.matchRules.lookup(label, obs.specimen);
      final code = obs.matchedCode?.trim();
      final hasCode = code != null && code.isNotEmpty;
      final suppliedByRule =
          hasCode &&
          rule?.decision == MatchDecision.accept &&
          rule?.targetCode == code;

      final coding = <FhirCoding>[
        if (hasCode && !suppliedByRule)
          FhirCoding(
            system: _loincCodePattern.hasMatch(code)
                ? MetricNormalizer.loincSystem
                : MetricNormalizer.localMetricSystem,
            code: code,
            display: obs.matchedName ?? code,
          ),
      ];

      final trimmedUnit = obs.unit?.trim() ?? '';
      final canonicalUnit = trimmedUnit.isEmpty
          ? ''
          : UnitNormalizer.canonicalize(trimmedUnit);

      final quantity = obs.isNumeric && obs.numericValue != null
          ? FhirQuantity(value: obs.numericValue!, unit: canonicalUnit)
          : null;
      final textValue = obs.isNumeric ? null : obs.textValue?.trim();

      final trimmedRefText = obs.rawReferenceText?.trim();
      final refText = (trimmedRefText != null && trimmedRefText.isNotEmpty)
          ? trimmedRefText
          : null;
      final refLow = obs.isNumeric ? obs.refLow : null;
      final refHigh = obs.isNumeric ? obs.refHigh : null;
      final ranges = <FhirReferenceRange>[
        if (refLow != null || refHigh != null || refText != null)
          FhirReferenceRange(
            low: refLow != null
                ? FhirQuantity(value: refLow, unit: canonicalUnit)
                : null,
            high: refHigh != null
                ? FhirQuantity(value: refHigh, unit: canonicalUnit)
                : null,
            text: refText,
          ),
      ];

      final interpretation = _computeInterpretation(
        label: label,
        specimen: obs.specimen,
        code: hasCode ? code : null,
        numericValue: obs.isNumeric ? obs.numericValue : null,
        textValue: textValue,
        refLow: refLow,
        refHigh: refHigh,
        refText: refText,
      );

      observations.add(
        FhirObservation(
          id: obsId,
          patientId: draft.profileId,
          reportId: draft.reportId,
          code: FhirCodeableConcept(coding: coding, text: label),
          effectiveDateTime: effectiveDate,
          valueQuantity: quantity,
          valueString: textValue,
          referenceRange: ranges,
          interpretation: interpretation == ObservationInterpretation.unknown
              ? null
              : interpretation,
          status: 'final',
          category: obs.category,
          specimen: obs.specimen == Specimen.unknown ? null : obs.specimen,
          sectionHeading: obs.sectionHeading,
          provenance: provenance,
        ),
      );
    }

    final updatedReport = FhirDiagnosticReport(
      id: draft.reportId,
      patientId: draft.profileId,
      title: trimmedTitle,
      effectiveDateTime: effectiveDate,
      observationIds: observationIds,
      attachmentSha256: draft.attachmentSha256,
      status: draft.status,
      provenance: provenance,
    );

    final saved = await recordRepository.saveDiagnosticReport(
      report: updatedReport,
      observations: observations,
    );
    if (saved is Failure<void>) return Failure(saved.error);
    return Success(updatedReport);
  }

  ObservationInterpretation? _computeInterpretation({
    required String label,
    required Specimen specimen,
    required String? code,
    required double? numericValue,
    required String? textValue,
    required double? refLow,
    required double? refHigh,
    required String? refText,
  }) {
    final hasRange = refLow != null || refHigh != null;
    if (numericValue != null) {
      if (!hasRange) return null;
      final computed = metricNormalizer.evaluateInterpretation(
        value: numericValue,
        refLow: refLow,
        refHigh: refHigh,
      );
      return computed == ObservationInterpretation.unknown ? null : computed;
    }
    if (textValue == null || textValue.isEmpty) return null;
    final midpoint = StatusVocabulary.parse(textValue)?.midpoint;
    if (midpoint != null && hasRange) {
      final computed = metricNormalizer.evaluateInterpretation(
        value: midpoint,
        refLow: refLow,
        refHigh: refHigh,
      );
      return computed == ObservationInterpretation.unknown ? null : computed;
    }
    final catalogExpected =
        (code != null ? metricNormalizer.definitionForCode(code) : null)
            ?.expectedStatus ??
        metricNormalizer
            .resolveMetric(label, specimen: specimen)
            ?.expectedStatus;
    return interpretStatus(
      value: textValue,
      referenceText: refText,
      expectedStatus: expectedStatusOf(
        label: label,
        specimen: specimen,
        catalogExpected: catalogExpected,
      ),
    );
  }
}
