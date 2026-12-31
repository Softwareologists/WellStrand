import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/ingestion/domain/pdf_document_models.dart';
import 'package:phr/features/ingestion/domain/pdf_engine.dart';
import 'package:phr/features/parsing/domain/heuristic_report_extractor.dart';
import 'package:phr/features/parsing/domain/ocr_engine.dart';
import 'package:phr/features/parsing/domain/parsed_report_draft.dart';

void main() {
  test('enriches only scanned pages via OCR and enables downstream heuristic extraction', () async {
    final renderedPages = <int>[];
    final fakePdfEngine = _RecordingPdfEngine(renderedPages);
    const fakeOcr = _StubOcrEngine('''
Apollo Diagnostics
Reported: 2026-12-01
Hemoglobin   13.9   g/dL   12.0 - 17.5
Fasting Glucose   102   mg/dL   70 - 99
''');

    final enricher = OcrDocumentEnricher(
      pdfEngine: fakePdfEngine,
      ocrEngine: fakeOcr,
    );

    const mixedDoc = IngestedPdfDocument(
      fileName: 'mixed_report.pdf',
      sha256: 'mixed-sha',
      sizeBytes: 4096,
      pages: [
        IngestedPdfPage(
          pageNumber: 1,
          width: 595,
          height: 842,
          fullText: 'Apollo Diagnostics Cover Page with Patient Details',
          blocks: [],
          isLikelyScanned: false,
        ),
        IngestedPdfPage(
          pageNumber: 2,
          width: 595,
          height: 842,
          fullText: '',
          blocks: [],
          isLikelyScanned: true,
        ),
      ],
    );

    final enrichedResult = await enricher.enrichScannedPages(
      document: mixedDoc,
      pdfBytes: Uint8List.fromList([0x25, 0x50, 0x44, 0x46, 0x2D]),
    );

    expect(enrichedResult, isA<Success<IngestedPdfDocument>>());
    final enriched = (enrichedResult as Success<IngestedPdfDocument>).value;

    expect(renderedPages, equals([2]));
    expect(enriched.hasScannedPages, isFalse);
    expect(enriched.pages[1].fullText, contains('Hemoglobin'));

    final parsed = await HeuristicReportExtractor(MetricNormalizer())
        .extract(enriched);
    expect(parsed, isA<Success<ParsedReportDraft>>());
    final draft = (parsed as Success<ParsedReportDraft>).value;
    expect(draft.observations, hasLength(2));
    expect(draft.observations[0].canonicalCode, equals('718-7'));
    expect(draft.observations[1].canonicalCode, equals('2345-7'));
  });

  test(
    'clears stray PDF blocks on scanned pages so OCR text is parsed',
    () async {
      final renderedPages = <int>[];
      final fakePdfEngine = _RecordingPdfEngine(renderedPages);
      const fakeOcr = _StubOcrEngine('''
Apollo Diagnostics
Reported: 2026-12-01
Hemoglobin   14.1   g/dL   12.0 - 17.5
''');

      final enricher = OcrDocumentEnricher(
        pdfEngine: fakePdfEngine,
        ocrEngine: fakeOcr,
      );

      const scannedWithWatermarkBlock = IngestedPdfDocument(
        fileName: 'scanned_watermark.pdf',
        sha256: 'scanned-watermark-sha',
        sizeBytes: 2048,
        pages: [
          IngestedPdfPage(
            pageNumber: 1,
            width: 595,
            height: 842,
            fullText: 'Watermark',
            blocks: [
              PdfTextBlock(
                text: 'Watermark',
                left: 200,
                top: 400,
                right: 280,
                bottom: 420,
              ),
            ],
            isLikelyScanned: true,
          ),
        ],
      );

      final enrichedResult = await enricher.enrichScannedPages(
        document: scannedWithWatermarkBlock,
        pdfBytes: Uint8List.fromList([0x25, 0x50, 0x44, 0x46, 0x2D]),
      );
      expect(enrichedResult, isA<Success<IngestedPdfDocument>>());
      final enriched = (enrichedResult as Success<IngestedPdfDocument>).value;
      expect(enriched.pages.single.blocks, isEmpty);

      final parsed = await HeuristicReportExtractor(MetricNormalizer())
          .extract(enriched);
      expect(parsed, isA<Success<ParsedReportDraft>>());
      final draft = (parsed as Success<ParsedReportDraft>).value;
      expect(draft.observations.single.canonicalCode, equals('718-7'));
      expect(draft.observations.single.numericValue, equals(14.1));
    },
  );
}

class _RecordingPdfEngine implements PdfEngine {
  const _RecordingPdfEngine(this.renderedPages);

  final List<int> renderedPages;

  @override
  Future<Result<List<IngestedPdfPage>>> extractPages(Uint8List pdfBytes) async {
    return const Success([]);
  }

  @override
  Future<Result<RenderedPagePreview>> renderPage(
    Uint8List pdfBytes, {
    required int pageNumber,
    int targetDpi = 150,
  }) async {
    renderedPages.add(pageNumber);
    return Success(
      RenderedPagePreview(
        pageNumber: pageNumber,
        width: 100,
        height: 100,
        rgbaBytes: Uint8List(100 * 100 * 4),
      ),
    );
  }
}

class _StubOcrEngine implements OcrEngine {
  const _StubOcrEngine(this.recognizedText);

  final String recognizedText;

  @override
  bool get isAvailable => true;

  @override
  Future<Result<String>> recognizeText(RenderedPagePreview pageImage) async {
    return Success(recognizedText);
  }
}
