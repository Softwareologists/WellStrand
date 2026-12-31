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
import 'package:phr/features/explanations/domain/nlg_realizer.dart';
import 'package:phr/features/explanations/domain/nlg_strings.dart';

int _words(String text) =>
    text.trim().isEmpty ? 0 : text.trim().split(RegExp(r'\s+')).length;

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

  test('all golden scenarios maintain EN/ARB parity, structural hygiene, and budgets', () {
    const en = EnglishNarrativeStrings();
    final arb = L10nNarrativeStrings(l10n);

    expect(cases, isNotEmpty);
    for (final c in cases) {
      final id = c['example_id'] as String;
      final task = c['task'] as String;
      final scen = c['scenario'] as String;
      final facts = (c['facts'] as Map).cast<String, Object?>();

      if (task == 'report_summary') {
        final enRes = generateReportStructured(
          facts,
          mpIndex: mpIndex,
          strings: en,
        );
        final arbRes = generateReportStructured(
          facts,
          mpIndex: mpIndex,
          strings: arb,
        );
        expect(
          arbRes.summary,
          enRes.summary,
          reason: '$id ($scen) EN/ARB report summary mismatch',
        );
        expect(
          arbRes.highlights,
          enRes.highlights,
          reason: '$id ($scen) EN/ARB report highlights mismatch',
        );
        expect(enRes.summary.trim(), isNotEmpty, reason: '$id empty summary');
        expect(enRes.highlights, isNotEmpty, reason: '$id empty highlights');
        for (final h in enRes.highlights) {
          expect(h.trim(), isNotEmpty, reason: '$id empty highlight');
          expect(
            _words(h),
            lessThanOrEqualTo(maxReportBulletWords),
            reason: '$id highlight over word cap: $h',
          );
          expect(h, isNot(contains('%%')), reason: '$id double %');
          expect(h, isNot(contains('  ')), reason: '$id double space');
          expect(h, isNot(contains('null')), reason: '$id null token');
        }
      } else {
        final enRes = generateVisitStructured(
          facts,
          mpIndex: mpIndex,
          strings: en,
        );
        final arbRes = generateVisitStructured(
          facts,
          mpIndex: mpIndex,
          strings: arb,
        );
        expect(
          arbRes.summary,
          enRes.summary,
          reason: '$id ($scen) EN/ARB visit summary mismatch',
        );
        expect(
          [for (final q in arbRes.questions) q.id],
          [for (final q in enRes.questions) q.id],
          reason: '$id ($scen) EN/ARB question ids mismatch',
        );
        expect(
          [for (final q in arbRes.questions) q.text],
          [for (final q in enRes.questions) q.text],
          reason: '$id ($scen) EN/ARB question texts mismatch',
        );
        expect(enRes.summary.trim(), isNotEmpty, reason: '$id empty summary');
        expect(enRes.questions.length, inInclusiveRange(1, 4));
        final ids = <String>{};
        for (final q in enRes.questions) {
          expect(ids.add(q.id), isTrue, reason: '$id duplicate id ${q.id}');
          expect(q.text.endsWith('?'), isTrue, reason: '$id missing ?');
          expect(q.text, isNot(contains('??')), reason: '$id double ??');
          expect(q.text, isNot(contains('?.')), reason: '$id ?.');
          expect(q.text, isNot(contains('%%')), reason: '$id double %');
          expect(
            _words(q.text),
            lessThanOrEqualTo(maxVisitQuestionWords),
            reason: '$id question over word cap: ${q.text}',
          );
        }
      }
    }
  });
}
