import 'dart:async';
import 'dart:convert';

import 'package:phr/core/normalization/metric_resolver.dart';
import 'package:phr/core/normalization/specimen.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/parsing/domain/llm_cancel_token.dart';
import 'package:phr/features/parsing/domain/llm_page_extraction_runner.dart';

/// One printed test name for the AI tier to match.
class AiMatchQuery {
  const AiMatchQuery({
    required this.rowId,
    required this.label,
    required this.specimen,
    required this.candidates,
    this.unit,
  });

  final String rowId;
  final String label;
  final Specimen specimen;
  final String? unit;
  final List<MatchCandidate> candidates;
}

/// Asks a language model to rank the candidate metrics each printed test name
/// may belong to, best first. Rows go in as few calls as fit the on-device
/// model's context, and a call that fails loses only its own rows.
///
/// The prompt carries only names, specimens, units and candidate codes,
/// never values, dates or patient details. A model that fails or answers
/// late yields no ranking, and codes outside a row's candidates are dropped.
class MetricMatchAiAdvisor {
  const MetricMatchAiAdvisor({
    required this.generator,
    this.timeout = const Duration(seconds: 45),
  });

  /// The model to use now, or null when none is configured or loaded.
  final Future<LlmStructuredJsonGenerator?> Function() generator;
  final Duration timeout;

  /// The longest user prompt one call sends, so the prompt and the answer fit
  /// the on-device model's 4096-token context.
  static const int maxPromptChars = 6000;

  static const String systemPrompt =
      'You match laboratory test names printed on lab reports to standard '
      'tests. For each row, list the candidate codes that name the same test '
      'measured in the same specimen, best first, or an empty list when no '
      'candidate does. Answer only with JSON.';

  static const String jsonSchema = '''
{
  "type": "object",
  "additionalProperties": false,
  "required": ["matches"],
  "properties": {
    "matches": {
      "type": "array",
      "items": {
        "type": "object",
        "additionalProperties": false,
        "required": ["id", "codes"],
        "properties": {
          "id": { "type": "string" },
          "codes": {
            "type": "array",
            "maxItems": 3,
            "items": { "type": "string" }
          }
        }
      }
    }
  }
}
''';

  Future<bool> isAvailable() async {
    try {
      return await generator() != null;
    } on Object {
      return false;
    }
  }

  /// The user prompt for [queries]; rows are numbered, not named by id.
  static String buildUserPrompt(List<AiMatchQuery> queries) => jsonEncode({
    'rows': [
      for (var i = 0; i < queries.length; i++)
        {
          'id': 'r${i + 1}',
          'label': queries[i].label,
          'specimen': queries[i].specimen.label,
          if (queries[i].unit != null && queries[i].unit!.trim().isNotEmpty)
            'unit': queries[i].unit,
          'candidates': [
            for (final c in queries[i].candidates)
              {'code': c.code, 'name': c.name},
          ],
        },
    ],
  });

  /// Each row's candidates in the model's order, by row id. Rows the model
  /// found no match for, or whose call failed, are left out.
  Future<Map<String, List<MatchCandidate>>> rank(
    List<AiMatchQuery> queries,
  ) async {
    final asked = [
      for (final q in queries)
        if (q.candidates.isNotEmpty) q,
    ];
    if (asked.isEmpty) return const {};
    final LlmStructuredJsonGenerator? generate;
    try {
      generate = await generator();
    } on Object {
      return const {};
    }
    if (generate == null) return const {};
    final parentToken = LlmCancelToken.current;
    final result = <String, List<MatchCandidate>>{};
    for (final batch in _batches(asked)) {
      if (parentToken?.isCancelled ?? false) break;
      final batchToken = LlmCancelToken();
      final removeListener = parentToken?.addListener(batchToken.cancel);
      try {
        final reply = await batchToken
            .run(
              () => generate!(
                systemPrompt: systemPrompt,
                userPrompt: buildUserPrompt(batch),
                jsonSchema: jsonSchema,
              ),
            )
            .timeout(
              timeout,
              onTimeout: () {
                batchToken.cancel();
                throw TimeoutException('AI match ranking timed out', timeout);
              },
            );
        if (reply is Success<String>) result.addAll(_parse(reply.value, batch));
      } on Object {
        continue;
      } finally {
        removeListener?.call();
      }
    }
    return result;
  }

  /// [asked] split in order into runs whose prompt stays within
  /// [maxPromptChars]. A row too long on its own goes alone.
  static List<List<AiMatchQuery>> _batches(List<AiMatchQuery> asked) {
    final batches = <List<AiMatchQuery>>[];
    var current = <AiMatchQuery>[];
    for (final query in asked) {
      final next = [...current, query];
      if (current.isNotEmpty && buildUserPrompt(next).length > maxPromptChars) {
        batches.add(current);
        current = [query];
      } else {
        current = next;
      }
    }
    if (current.isNotEmpty) batches.add(current);
    return batches;
  }

  static Map<String, List<MatchCandidate>> _parse(
    String raw,
    List<AiMatchQuery> asked,
  ) {
    final start = raw.indexOf('{');
    final end = raw.lastIndexOf('}');
    if (start < 0 || end <= start) return const {};
    final Object? decoded;
    try {
      decoded = jsonDecode(raw.substring(start, end + 1));
    } on FormatException {
      return const {};
    }
    if (decoded is! Map<String, Object?>) return const {};
    final matches = decoded['matches'];
    if (matches is! List) return const {};
    final result = <String, List<MatchCandidate>>{};
    for (final match in matches.whereType<Map<String, Object?>>()) {
      final id = match['id'];
      final codes = match['codes'];
      if (id is! String || codes is! List || !id.startsWith('r')) continue;
      final index = int.tryParse(id.substring(1));
      if (index == null || index < 1 || index > asked.length) continue;
      final query = asked[index - 1];
      final byCode = {for (final c in query.candidates) c.code: c};
      final ranked = <String, MatchCandidate>{};
      for (final code in codes.whereType<String>()) {
        final candidate = byCode[code];
        if (candidate != null) ranked.putIfAbsent(code, () => candidate);
      }
      if (ranked.isNotEmpty) result[query.rowId] = ranked.values.toList();
    }
    return result;
  }
}
