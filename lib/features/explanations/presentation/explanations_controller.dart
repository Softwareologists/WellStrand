import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phr/core/l10n/explanation_strings.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/explanations/domain/facts_document.dart';
import 'package:phr/features/explanations/domain/lab_test_knowledge.dart';
import 'package:phr/features/explanations/domain/template_summary.dart';

/// The app overrides these ports in app_dependencies.dart.
final labTestKnowledgePortProvider = FutureProvider<LabTestKnowledgeRepository>(
  (ref) => throw UnimplementedError(
    'labTestKnowledgePortProvider must be overridden.',
  ),
);

final factsDocumentBuilderPortProvider = FutureProvider<FactsDocumentBuilder>(
  (ref) => throw UnimplementedError(
    'factsDocumentBuilderPortProvider must be overridden.',
  ),
);

typedef ReportSummaryArgs = ({String profileId, String reportId});

/// Loads the structured facts for a report explanation so presentation can
/// format them with the active locale.
final reportFactsProvider = FutureProvider.autoDispose
    .family<ReportFacts, ReportSummaryArgs>((ref, args) async {
      final builder = await ref.watch(factsDocumentBuilderPortProvider.future);
      final facts = await builder.forReport(
        profileId: args.profileId,
        reportId: args.reportId,
      );
      return switch (facts) {
        Success<ReportFacts>(value: final value) => value,
        Failure<ReportFacts>(error: final error) => throw error,
      };
    });

/// The report explanation, written from the facts without a model.
final reportSummaryProvider = FutureProvider.autoDispose
    .family<String, ReportSummaryArgs>((ref, args) async {
      final facts = await ref.watch(reportFactsProvider(args).future);
      return templateReportSummary(
        facts,
        strings: const EnglishExplanationStrings(),
      );
    });

/// Null when the code has no MedlinePlus entry or the asset cannot load.
final labTestEntryProvider = FutureProvider.family<LabTestEntry?, String>((
  ref,
  code,
) async {
  try {
    final knowledge = await ref.watch(labTestKnowledgePortProvider.future);
    return await knowledge.forLoinc(code);
  } on Object {
    return null;
  }
});
