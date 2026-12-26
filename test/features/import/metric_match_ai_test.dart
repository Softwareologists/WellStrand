import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/normalization/metric_resolver.dart';
import 'package:phr/core/normalization/specimen.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/import/domain/metric_match_ai.dart';
import 'package:phr/features/parsing/domain/llm_cancel_token.dart';

MetricMatchAiAdvisor _replying(String reply) => MetricMatchAiAdvisor(
  generator: () async =>
      ({
        required String systemPrompt,
        required String userPrompt,
        required String jsonSchema,
      }) async => Success(reply),
);

const _query = AiMatchQuery(
  rowId: 'row-1',
  label: 'Quorbium',
  specimen: Specimen.blood,
  candidates: [
    MatchCandidate(code: 'a', name: 'A', tier: MatchTier.fuzzy),
    MatchCandidate(code: 'b', name: 'B', tier: MatchTier.fuzzy),
    MatchCandidate(code: 'c', name: 'C', tier: MatchTier.fuzzy),
  ],
);

void main() {
  test(
    'rank keeps the model order and drops unknown and repeated codes',
    () async {
      final ranked = await _replying(
        '{"matches":[{"id":"r1","codes":["c","x","a","c"]}]}',
      ).rank([_query]);

      expect([for (final c in ranked['row-1']!) c.code], ['c', 'a']);
      expect(ranked['row-1']!.map((c) => c.tier).toSet(), {MatchTier.fuzzy});
    },
  );

  test('rank leaves out a row the model found no match for', () async {
    final ranked = await _replying('{"matches":[{"id":"r1","codes":[]}]}')
        .rank([_query]);

    expect(ranked, isEmpty);
  });

  test('rank splits a long import into calls that fit the model, and a failed call loses only its rows', () async {
    final prompts = <String>[];
    Future<Result<String>> model({
      required String systemPrompt,
      required String userPrompt,
      required String jsonSchema,
    }) async {
      prompts.add(userPrompt);
      if (prompts.length == 1) {
        return const Failure(StorageFailure('model crashed'));
      }
      final rows = (jsonDecode(userPrompt) as Map)['rows'] as List;
      return Success(
        jsonEncode({
          'matches': [
            for (final row in rows.cast<Map<String, Object?>>())
              {
                'id': row['id'],
                'codes': [((row['candidates']! as List).first as Map)['code']],
              },
          ],
        }),
      );
    }

    final advisor = MetricMatchAiAdvisor(generator: () async => model);
    final queries = [
      for (var i = 0; i < 12; i++)
        AiMatchQuery(
          rowId: 'row-$i',
          label: 'Test $i',
          specimen: Specimen.blood,
          candidates: [
            for (var j = 0; j < 15; j++)
              MatchCandidate(
                code: '$i-$j',
                name: 'Quorbium [Mass/volume] in Serum or Plasma, variant $j',
                tier: MatchTier.ai,
              ),
          ],
        ),
    ];

    final ranked = await advisor.rank(queries);

    expect(prompts.length, greaterThan(2));
    for (final prompt in prompts) {
      expect(
        prompt.length,
        lessThanOrEqualTo(MetricMatchAiAdvisor.maxPromptChars),
      );
    }
    final failed = ((jsonDecode(prompts.first) as Map)['rows'] as List).length;
    expect(ranked.keys, [for (var i = failed; i < 12; i++) 'row-$i']);
    expect(ranked['row-11']!.single.code, '11-0');
  });

  test(
    'rank cancels batch token on timeout and stops on outer cancel',
    () async {
      LlmCancelToken? seenToken;
      var calls = 0;
      final advisor = MetricMatchAiAdvisor(
        timeout: const Duration(milliseconds: 30),
        generator: () async =>
            ({
              required String systemPrompt,
              required String userPrompt,
              required String jsonSchema,
            }) async {
              calls++;
              seenToken = LlmCancelToken.current;
              await Future<void>.delayed(const Duration(milliseconds: 120));
              return const Success('{"matches":[]}');
            },
      );

      final timedOut = await advisor.rank([_query]);
      expect(timedOut, isEmpty);
      expect(calls, 1);
      expect(seenToken?.isCancelled, isTrue);

      calls = 0;
      final outer = LlmCancelToken();
      outer.cancel();
      final skipped = await outer.run(() => advisor.rank([_query]));
      expect(skipped, isEmpty);
      expect(calls, 0);
    },
  );
}
