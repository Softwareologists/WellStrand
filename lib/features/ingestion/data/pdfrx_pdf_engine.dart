import 'dart:typed_data';

import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/ingestion/domain/pdf_document_models.dart';
import 'package:phr/features/ingestion/domain/pdf_engine.dart';
import 'package:phr/features/ingestion/domain/pdf_ingestion_service.dart';
import 'package:pdfrx/pdfrx.dart';

class PdfrxPdfEngine implements PdfEngine {
  @override
  Future<Result<List<IngestedPdfPage>>> extractPages(Uint8List pdfBytes) async {
    PdfDocument? document;
    try {
      document = await PdfDocument.openData(pdfBytes);

      final pages = <IngestedPdfPage>[];
      for (final page in document.pages) {
        final structured = await page.loadStructuredText();
        final fullText = structured.fullText;
        final blocks = <PdfTextBlock>[];
        var bottomUpCount = 0;
        var topDownCount = 0;
        for (final fragment in structured.fragments) {
          if (fragment.bounds.top > fragment.bounds.bottom) {
            bottomUpCount++;
          } else if (fragment.bounds.top < fragment.bounds.bottom) {
            topDownCount++;
          }
        }
        // Determine orientation at page level so zero-height fragments stay aligned with siblings.
        final isBottomUp = bottomUpCount > topDownCount;
        for (final fragment in structured.fragments) {
          final text = fragment.text.trim();
          if (text.isEmpty) continue;
          final rawTop = isBottomUp
              ? page.height - fragment.bounds.top
              : fragment.bounds.top;
          final rawBottom = isBottomUp
              ? page.height - fragment.bounds.bottom
              : fragment.bounds.bottom;
          final left = fragment.bounds.left <= fragment.bounds.right
              ? fragment.bounds.left
              : fragment.bounds.right;
          final right = fragment.bounds.left <= fragment.bounds.right
              ? fragment.bounds.right
              : fragment.bounds.left;
          final top = rawTop <= rawBottom ? rawTop : rawBottom;
          final bottom = rawTop <= rawBottom ? rawBottom : rawTop;
          blocks.add(
            PdfTextBlock(
              text: text,
              left: left,
              top: top,
              right: right,
              bottom: bottom,
            ),
          );
        }

        final nonWhitespace = fullText.replaceAll(RegExp(r'\s+'), '').length;
        pages.add(
          IngestedPdfPage(
            pageNumber: page.pageNumber,
            width: page.width,
            height: page.height,
            fullText: fullText,
            blocks: blocks,
            isLikelyScanned:
                nonWhitespace < PdfIngestionService.minDigitalTextCharsPerPage,
          ),
        );
      }
      return Success(pages);
    } catch (error) {
      return Failure(
        ParsingFailure('Failed to extract PDF text: $error', cause: error),
      );
    } finally {
      await document?.dispose();
    }
  }

  @override
  Future<Result<RenderedPagePreview>> renderPage(
    Uint8List pdfBytes, {
    required int pageNumber,
    int targetDpi = 150,
  }) async {
    PdfDocument? document;
    try {
      document = await PdfDocument.openData(pdfBytes);

      if (pageNumber < 1 || pageNumber > document.pages.length) {
        return Failure(
          ValidationFailure(
            'Page $pageNumber out of bounds (1..${document.pages.length}).',
          ),
        );
      }

      final page = document.pages[pageNumber - 1];
      final targetWidth = (page.width * targetDpi / 72.0).round();
      final targetHeight = (page.height * targetDpi / 72.0).round();

      final image = await page.render(
        fullWidth: targetWidth.toDouble(),
        fullHeight: targetHeight.toDouble(),
      );
      if (image == null) {
        return Failure(
          ParsingFailure(
            'Failed to render PDF page $pageNumber.',
            code: AppFailureCode.pdfRenderPageFailed,
            params: {'page': pageNumber},
          ),
        );
      }

      try {
        final bgra = image.pixels;
        final rgba = Uint8List(bgra.length);
        for (var i = 0; i + 3 < bgra.length; i += 4) {
          rgba[i] = bgra[i + 2];
          rgba[i + 1] = bgra[i + 1];
          rgba[i + 2] = bgra[i];
          rgba[i + 3] = bgra[i + 3];
        }
        return Success(
          RenderedPagePreview(
            pageNumber: pageNumber,
            width: image.width,
            height: image.height,
            rgbaBytes: rgba,
          ),
        );
      } finally {
        image.dispose();
      }
    } catch (error) {
      return Failure(
        ParsingFailure(
          'Failed to render PDF page $pageNumber: $error',
          cause: error,
          code: AppFailureCode.pdfRenderPageFailed,
          params: {'page': pageNumber},
        ),
      );
    } finally {
      await document?.dispose();
    }
  }
}
