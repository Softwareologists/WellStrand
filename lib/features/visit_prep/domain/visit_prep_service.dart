import 'dart:math';

import 'package:phr/core/brand.dart';
import 'package:phr/core/pdf/pdf_strings.dart';
import 'package:phr/core/utils/formatters.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/explanations/domain/cause_registry.dart';
import 'package:phr/features/explanations/domain/facts_document.dart';
import 'package:phr/features/explanations/domain/nlg_normalizer.dart';
import 'package:phr/features/explanations/domain/nlg_schema.dart';
import 'package:phr/features/explanations/domain/nlg_strings.dart';
import 'package:phr/features/explanations/domain/question_templates.dart';
import 'package:phr/features/insights/domain/health_insight_models.dart';
import 'package:phr/features/visit_prep/domain/visit_prep_models.dart';

/// What a new visit starts from: the period and the saved visits.
class VisitPrepStart {
  const VisitPrepStart({
    required this.last,
    required this.period,
    required this.saved,
  });

  final VisitPrep? last;
  final TimeRange period;
  final List<VisitPrep> saved;
}

/// Prepares a doctor visit. Notes pass only through [save] and the PDF: facts
/// and questions are built without them.
class VisitPrepService {
  VisitPrepService({
    required this.repository,
    required this.facts,
    required this.renderer,
    Random? random,
  }) : _random = random ?? Random.secure();

  final VisitPrepRepository repository;
  final FactsDocumentBuilder facts;
  final VisitPdfRenderer renderer;
  final Random _random;

  Future<Result<VisitPrepStart>> start({
    required String profileId,
    required DateTime today,
  }) async {
    final last = await repository.lastPrepared(profileId, today: today);
    if (last is Failure<VisitPrep?>) return Failure(last.error);
    final saved = await repository.listForProfile(profileId);
    if (saved is Failure<List<VisitPrep>>) return Failure(saved.error);
    final lastVisit = (last as Success<VisitPrep?>).value;
    return Success(
      VisitPrepStart(
        last: lastVisit,
        period: defaultPeriod(lastVisit, today: today),
        saved: (saved as Success<List<VisitPrep>>).value,
      ),
    );
  }

  Future<Result<VisitFacts>> factsFor(String profileId, TimeRange period) =>
      facts.forVisit(
        profileId: profileId,
        start: period.start,
        end: period.end,
      );

  VisitPrepNarrative buildNarrative(
    VisitFacts facts, {
    required DateTime today,
    NarrativeStrings strings = const EnglishNarrativeStrings(),
  }) => buildVisitNarrative(
    facts,
    today: today,
    mpIndex: MedlinePlusIndex.fromRepository(this.facts.knowledge),
    strings: strings,
  );

  List<VisitQuestion> templateQuestions(
    VisitFacts facts, {
    required DateTime today,
    NarrativeStrings strings = const EnglishNarrativeStrings(),
  }) => buildNarrative(facts, today: today, strings: strings).questions;

  /// Template questions for a new period, keeping what the user did with the
  /// ones that stay: the ticked state always, and the text when the user
  /// changed it. [baseline] holds the template text the user last saw, and an
  /// unknown baseline counts as edited.
  List<VisitQuestion> mergeQuestions({
    required List<VisitQuestion> current,
    required List<VisitQuestion> baseline,
    required List<VisitQuestion> built,
  }) {
    final byId = {for (final q in current) q.id: q};
    final baselineById = {for (final q in baseline) q.id: q};
    return [
      for (final b in built)
        if (byId[b.id] case final kept?)
          VisitQuestion(
            id: b.id,
            kind: b.kind,
            text: baselineById[b.id]?.text == kept.text ? b.text : kept.text,
            selected: kept.selected,
          )
        else
          b,
      for (final q in current)
        if (q.kind == null) q,
    ];
  }

  Future<Result<void>> save(VisitPrep visit) => repository.save(visit);

  String newId() {
    final stamp = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    final suffix = _random.nextInt(0x7fffffff).toRadixString(36);
    return 'visit-$stamp-$suffix';
  }

  Future<Result<GeneratedVisitPdf>> renderPdf({
    required String profileName,
    required VisitPrep visit,
    required VisitFacts facts,
    required DateTime now,
    VisitPdfStrings strings = const VisitPdfStrings.english(),
  }) => renderer.render(
    VisitPdfData(
      profileName: profileName,
      visitDate: visit.visitDate,
      period: TimeRange(start: visit.periodStart, end: visit.periodEnd),
      generatedAt: now,
      changes: facts.changes,
      newOutOfRange: _newOutOfRange(facts),
      betweenVisits: facts.betweenVisits,
      gaps: facts.gaps,
      questions: [
        for (final q in visit.questions)
          if (q.selected && q.text.trim().isNotEmpty) q.text.trim(),
      ],
      notes: visit.notes.trim(),
    ),
    strings: strings,
  );
}

/// Critical results first, then by [DeviationRank], as in the visit summary.
List<UnretestedResult> _newOutOfRange(VisitFacts facts) {
  final results = [
    for (final result in facts.unretested)
      if (result.isNewInPeriod)
        (result: result, observation: normalizeUnretested(result)),
  ];
  bool isCritical(NormalizedObservation o) => o.severity == Severity.critical;
  return [
    for (final r in results)
      if (isCritical(r.observation)) r.result,
    for (final rank in DeviationRank.values)
      for (final r in results)
        if (!isCritical(r.observation) && r.observation.deviation == rank)
          r.result,
  ];
}

String visitPdfFileName(String profileName, DateTime visitDate) {
  final slug = sanitizeFileName(
    profileName,
    fallback: 'profile',
    separator: '-',
  );
  return '${Brand.fileSlug}-visit-$slug-${visitDate.year}-'
      '${visitDate.month.toString().padLeft(2, '0')}-'
      '${visitDate.day.toString().padLeft(2, '0')}.pdf';
}
