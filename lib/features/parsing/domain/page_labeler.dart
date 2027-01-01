import 'dart:math';

import 'package:phr/core/logging/phr_log.dart';
import 'package:phr/features/ingestion/domain/pdf_document_models.dart';
import 'package:phr/features/parsing/domain/onnx_runtime_port.dart';
import 'package:phr/features/parsing/domain/page_label_features.dart';

/// Lets the bundled layout model say what each word of a report is.
///
/// The labels are a hint for the page structure, so a page the model cannot
/// label keeps its words without one and is read by position alone.
class PageLabeler {
  const PageLabeler({
    required this.session,
    required this.roleTemperature,
    required this.knownUnits,
  });

  final OnnxSessionPort session;

  /// Scales the model's scores so that they can be read as probabilities.
  final double roleTemperature;

  /// Unit spellings in the form [PageLabelFeatures.normalizedUnit] gives.
  final Set<String> knownUnits;

  /// Returns [document] with labelled words, except on [skippedPages].
  Future<IngestedPdfDocument> label(
    IngestedPdfDocument document, {
    Set<int> skippedPages = const {},
  }) async {
    final watch = Stopwatch()..start();
    final repeatedWords = RepeatedWords(document);
    final pages = <IngestedPdfPage>[];
    var labelled = 0;
    for (final page in document.pages) {
      final blocks =
          page.blocks.isEmpty || skippedPages.contains(page.pageNumber)
          ? null
          : await _labelledBlocks(page, repeatedWords);
      if (blocks != null) labelled++;
      pages.add(blocks == null ? page : page.copyWith(blocks: blocks));
    }
    logMl('page_labels', {
      'pages': document.pages.length,
      'labelled': labelled,
      'ms': watch.elapsedMilliseconds,
    });
    return IngestedPdfDocument(
      fileName: document.fileName,
      sha256: document.sha256,
      sizeBytes: document.sizeBytes,
      pages: pages,
    );
  }

  Future<List<PdfTextBlock>?> _labelledBlocks(
    IngestedPdfPage page,
    RepeatedWords repeatedWords,
  ) async {
    try {
      final features = PageLabelFeatures.of(
        page,
        repeatedWords: repeatedWords,
        knownUnits: knownUnits,
      );
      final count = features.order.length;
      final outputs = await session.run({
        'ngram_ids': OnnxTensor.int64(features.ngramIds, [
          1,
          count,
          PageLabelFeatures.ngramsPerWord,
        ]),
        'box_feats': OnnxTensor.float32(features.boxFeatures, [
          1,
          count,
          PageLabelFeatures.featuresPerWord,
        ]),
        'coords': OnnxTensor.float32(features.coordinates, [1, count, 4]),
        'mask': OnnxTensor.boolTensor(List.filled(count, true), [1, count]),
      });
      final scores = outputs['role_logits']?.float32Data;
      if (scores == null || scores.length != count * WordRole.values.length) {
        return null;
      }
      final blocks = [...page.blocks];
      for (final (row, index) in features.order.indexed) {
        blocks[index] = blocks[index].withLabel(_labelAt(scores, row));
      }
      return blocks;
    } on Object catch (error) {
      logMl('page_labels_failed', {'reason': error.runtimeType.toString()});
      return null;
    }
  }

  WordLabel _labelAt(List<double> scores, int row) {
    const roles = WordRole.values;
    final start = row * roles.length;
    var best = 0;
    for (var i = 1; i < roles.length; i++) {
      if (scores[start + i] > scores[start + best]) best = i;
    }
    var total = 0.0;
    for (var i = 0; i < roles.length; i++) {
      total += exp(
        (scores[start + i] - scores[start + best]) / roleTemperature,
      );
    }
    return WordLabel(roles[best], 1 / total);
  }
}
