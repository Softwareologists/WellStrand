import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/core/l10n/l10n_narrative_strings.dart';
import 'package:phr/features/explanations/data/asset_lab_test_knowledge_repository.dart';
import 'package:phr/features/explanations/domain/cause_registry.dart';
import 'package:phr/features/explanations/domain/nlg_pipeline.dart';
import 'package:phr/features/explanations/domain/nlg_schema.dart';
import 'package:phr/features/explanations/domain/nlg_strings.dart';

String _snakeToCamel(String s) {
  final parts = s.split('_');
  if (parts.length == 1) return s;
  return parts.first +
      parts
          .skip(1)
          .map((p) => p.isEmpty ? '' : '${p[0].toUpperCase()}${p.substring(1)}')
          .join();
}

void main() {
  late MedlinePlusIndex mpIndex;
  late AppLocalizations l10n;
  late List<Map<String, Object?>> cases;

  setUpAll(() async {
    final bytes = File('assets/medlineplus/lab_tests.json.gz')
        .readAsBytesSync();
    final repo = AssetLabTestKnowledgeRepository.parseGzip(
      Uint8List.fromList(bytes),
    );
    mpIndex = MedlinePlusIndex.fromRepository(repo);
    l10n = await AppLocalizations.delegate.load(const Locale('en'));
    final raw = jsonDecode(
      File('test/features/explanations/nlg_golden_cases.json')
          .readAsStringSync(),
    ) as List<Object?>;
    cases = [for (final item in raw) item! as Map<String, Object?>];
  });

  test('exact golden parity with Python reference across all scenarios', () {
    final en = const EnglishNarrativeStrings();
    final arb = L10nNarrativeStrings(l10n);

    expect(cases, isNotEmpty);
    for (final c in cases) {
      final id = c['example_id'] as String;
      final task = c['task'] as String;
      final scen = c['scenario'] as String;
      final facts = (c['facts'] as Map).cast<String, Object?>();

      if (task == 'report_summary') {
        final expectedSummary = c['expectedSummary'] as String;
        final expectedHighlights = (c['expectedHighlights'] as List)
            .cast<String>();
        for (final (label, strings) in [('EN', en), ('ARB', arb)]) {
          final actual = generateReportStructured(
            facts,
            mpIndex: mpIndex,
            strings: strings,
          );
          expect(
            actual.summary,
            expectedSummary,
            reason: '[$label] $id ($scen) report summary mismatch',
          );
          expect(
            actual.highlights,
            expectedHighlights,
            reason: '[$label] $id ($scen) report highlights mismatch',
          );
        }
      } else {
        final expectedSummary = c['expectedSummary'] as String;
        final expectedQuestions = (c['expectedQuestions'] as List)
            .cast<Map<Object?, Object?>>();
        for (final (label, strings) in [('EN', en), ('ARB', arb)]) {
          final actual = generateVisitStructured(
            facts,
            mpIndex: mpIndex,
            strings: strings,
          );
          expect(
            actual.summary,
            expectedSummary,
            reason: '[$label] $id ($scen) visit summary mismatch',
          );
          expect(
            actual.questions.length,
            expectedQuestions.length,
            reason: '[$label] $id ($scen) question count mismatch',
          );
          for (var i = 0; i < expectedQuestions.length; i++) {
            final eq = expectedQuestions[i];
            final aq = actual.questions[i];
            expect(
              aq.id,
              eq['id'],
              reason: '[$label] $id ($scen) q[$i] id mismatch',
            );
            expect(
              aq.kind,
              VisitQuestionKind.values.byName(
                _snakeToCamel(eq['kind'] as String),
              ),
              reason: '[$label] $id ($scen) q[$i] kind mismatch',
            );
            expect(
              aq.text,
              eq['text'],
              reason: '[$label] $id ($scen) q[$i] text mismatch',
            );
          }
        }
      }
    }
  });
}
