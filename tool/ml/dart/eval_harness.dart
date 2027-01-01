import 'dart:convert';
import 'dart:io';

import 'package:phr/core/normalization/loinc_knowledge_base.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/normalization/metric_resolver.dart';
import 'package:phr/core/normalization/specimen.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/import/domain/section_annotator.dart';
import 'package:phr/features/ingestion/domain/pdf_document_models.dart';
import 'package:phr/features/parsing/domain/heuristic_report_extractor.dart';
import 'package:phr/features/parsing/domain/parsed_report_draft.dart';
import 'package:phr/features/parsing/domain/parsing_pipeline.dart';

/// Headless evaluator over the app's ParsingPipeline, section step and
/// MetricResolver.
///
/// Supports either:
///   --benchmark-corpus tool/benchmark/corpus/real_digital_lab_reports.json
/// OR:
///   [--labels <json>] --pages data/synthetic/pages.jsonl --gold data/synthetic/reports.jsonl
///
/// Writes one JSON line per report to `--out` with extracted observations,
/// LOINC top-1/top-3 candidates, confidence, latency, and peak RSS.
Future<void> main(List<String> args) async {
  final opts = _parseArgs(args);
  final outPath = opts['out'];
  if (outPath == null || outPath.isEmpty) {
    stderr.writeln(
      'Usage: dart run tool/ml/dart/eval_harness.dart '
      '(--benchmark-corpus <json> | --pages <jsonl> --gold <jsonl>) --out <jsonl>',
    );
    exitCode = 64;
    return;
  }

  final loincBytes = File(
    opts['loinc'] ?? 'assets/loinc/loinc_lab_subset.tsv.gz',
  ).readAsBytesSync();
  final kb = LoincKnowledgeBase.parseGzip(loincBytes);
  final normalizer = MetricNormalizer();
  final resolver = MetricResolver(normalizer: normalizer, knowledgeBase: kb);
  final pipeline = ParsingPipeline(
    extractors: [HeuristicReportExtractor(normalizer)],
  );

  final entries = <({String docId, IngestedPdfDocument doc})>[];
  final metaByDocId = <String, Map<String, dynamic>>{};

  final benchmarkPath = opts['benchmark-corpus'];
  if (benchmarkPath != null) {
    final corpus = jsonDecode(
      File(benchmarkPath).readAsStringSync(),
    ) as Map<String, dynamic>;
    final cases = corpus['cases'] as List<dynamic>;
    for (final rawCase in cases) {
      final c = rawCase as Map<String, dynamic>;
      final docId = c['id'] as String;
      final pagesRaw = c['pages'] as List<dynamic>;
      final pages = <IngestedPdfPage>[
        for (final rawPage in pagesRaw)
          IngestedPdfPage(
            pageNumber: (rawPage as Map<String, dynamic>)['pageNumber'] as int,
            width: 595.28,
            height: 841.89,
            fullText:
                (rawPage['layoutText'] as String?) ??
                (rawPage['fullText'] as String? ?? ''),
            blocks: const [],
            isLikelyScanned: false,
          ),
      ];
      entries.add((
        docId: docId,
        doc: IngestedPdfDocument(
          fileName: (c['fileName'] as String?) ?? '$docId.pdf',
          sha256: (c['pdfSha256'] as String?) ?? docId,
          sizeBytes: 0,
          pages: pages,
        ),
      ));
      metaByDocId[docId] = {
        'doc_id': docId,
        'country': c['country'] ?? 'UNK',
        'lab_family': c['provider'] ?? 'unknown',
        'split': 'benchmark_corpus',
      };
    }
  } else {
    final pagesPath = opts['pages'];
    if (pagesPath == null) {
      stderr.writeln('Missing --benchmark-corpus or --pages');
      exitCode = 64;
      return;
    }
    final labelsPath = opts['labels'];
    final labelsByPage = labelsPath == null
        ? const <String, dynamic>{}
        : jsonDecode(File(labelsPath).readAsStringSync())
              as Map<String, dynamic>;
    final pagesByDoc = <String, List<IngestedPdfPage>>{};
    final lines = File(pagesPath).readAsLinesSync();
    for (final line in lines) {
      if (line.trim().isEmpty) continue;
      final rec = jsonDecode(line) as Map<String, dynamic>;
      final docId = rec['doc_id'] as String;
      final rawBoxes = (rec['boxes'] as List<dynamic>? ?? const []);
      final labels =
          labelsByPage['$docId:${rec['page_number']}'] as List<dynamic>?;
      final blocks = [
        for (final (i, b) in rawBoxes.indexed)
          PdfTextBlock(
            text: (b as Map<String, dynamic>)['text'] as String,
            left: (b['left'] as num).toDouble(),
            top: (b['top'] as num).toDouble(),
            right: (b['right'] as num).toDouble(),
            bottom: (b['bottom'] as num).toDouble(),
            label: switch (labels?[i]) {
              [final int role, final num confidence] => WordLabel(
                WordRole.values[role],
                confidence.toDouble(),
              ),
              _ => null,
            },
          ),
      ];
      pagesByDoc
          .putIfAbsent(docId, () => [])
          .add(
            IngestedPdfPage(
              pageNumber: rec['page_number'] as int,
              width: (rec['width'] as num).toDouble(),
              height: (rec['height'] as num).toDouble(),
              fullText: (rec['full_text'] as String?) ?? '',
              blocks: blocks,
              isLikelyScanned: (rec['is_likely_scanned'] as bool?) ?? false,
            ),
          );
      metaByDocId.putIfAbsent(
        docId,
        () => {
          'doc_id': docId,
          'country': rec['country'] ?? 'UNK',
          'lab_family': rec['lab_family'] ?? 'unknown',
          'split': rec['split'] ?? 'unassigned',
        },
      );
    }

    final sortedIds = pagesByDoc.keys.toList()..sort();
    for (final docId in sortedIds) {
      final pages = pagesByDoc[docId]!
        ..sort((a, b) => a.pageNumber.compareTo(b.pageNumber));
      entries.add((
        docId: docId,
        doc: IngestedPdfDocument(
          fileName: '$docId.pdf',
          sha256: docId,
          sizeBytes: 0,
          pages: pages,
        ),
      ));
    }
  }

  final outFile = File(outPath);
  outFile.parent.createSync(recursive: true);
  final sink = outFile.openWrite();

  for (final entry in entries) {
    final docId = entry.docId;
    final doc = entry.doc;
    final meta = metaByDocId[docId] ?? {'doc_id': docId};

    final sw = Stopwatch()..start();
    final result = await pipeline.extract(doc);
    sw.stop();

    final maxRssMb = ProcessInfo.maxRss / (1024 * 1024);
    if (result is Failure<ParsedReportDraft>) {
      sink.writeln(
        jsonEncode({
          'doc_id': docId,
          'country': meta['country'],
          'lab_family': meta['lab_family'],
          'split': meta['split'],
          'ok': false,
          'error': result.error.message,
          'strategy_used': null,
          'overall_confidence': 0.0,
          'latency_ms': sw.elapsedMicroseconds / 1000.0,
          'page_count': doc.pages.length,
          'peak_rss_mb': maxRssMb,
          'observations': const [],
        }),
      );
      continue;
    }

    final extracted = (result as Success<ParsedReportDraft>).value;
    final draft = applySections(
      extracted,
      doc,
      normalizer: normalizer,
      knowledgeBase: kb,
    );
    final serializedObs = <Map<String, dynamic>>[];
    for (final obs in draft.observations) {
      final outcome = resolver.resolve(
        label: obs.rawLabel,
        specimen: obs.specimen,
        unit: obs.unit,
        isStatus: obs.numericValue == null && obs.textValue != null,
      );
      final topCodes = _topLoincCodes(outcome);
      serializedObs.add({
        'name': obs.rawLabel,
        'value': obs.numericValue,
        'text_value': obs.textValue,
        'unit': obs.unit,
        'raw_ref': obs.rawReferenceText,
        'ref_low': obs.refLow,
        'ref_high': obs.refHigh,
        'source_page': obs.sourcePage,
        'confidence': obs.confidence,
        'needs_review': obs.needsReview,
        'flag': obs.printedFlag,
        'section': obs.sectionHeading,
        'specimen': obs.specimen == Specimen.unknown
            ? 'unknown'
            : obs.specimen.wireValue,
        'canonical_code': obs.canonicalCode,
        'loinc_top3': topCodes,
      });
    }

    sink.writeln(
      jsonEncode({
        'doc_id': docId,
        'country': meta['country'],
        'lab_family': meta['lab_family'],
        'split': meta['split'],
        'ok': true,
        'error': null,
        'strategy_used': draft.strategyUsed.wireValue,
        'overall_confidence': draft.overallConfidence,
        'report_title': draft.reportTitle,
        'vendor_name': draft.vendorName,
        'report_date': draft.reportDate?.toIso8601String(),
        'latency_ms': sw.elapsedMicroseconds / 1000.0,
        'page_count': doc.pages.length,
        'peak_rss_mb': maxRssMb,
        'warnings': draft.warnings,
        'observations': serializedObs,
      }),
    );
  }

  await sink.flush();
  await sink.close();
}

List<String> _topLoincCodes(MatchOutcome outcome) {
  return switch (outcome) {
    MatchedOutcome(:final candidate) => [candidate.code],
    AutoMatchedOutcome(:final candidates) => [
      for (final c in candidates.take(3)) c.code,
    ],
    SuggestedOutcome(:final candidates) => [
      for (final c in candidates.take(3)) c.code,
    ],
    NoMatchOutcome() => const [],
  };
}

Map<String, String> _parseArgs(List<String> args) {
  final out = <String, String>{};
  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    if (arg.startsWith('--') && i + 1 < args.length) {
      out[arg.substring(2)] = args[i + 1];
      i++;
    }
  }
  return out;
}
