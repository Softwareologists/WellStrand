import 'dart:math';

import 'package:phr/features/ingestion/domain/pdf_document_models.dart';
import 'package:phr/features/parsing/domain/report_text_utils.dart';

class NormalizedPdfBlock {
  const NormalizedPdfBlock({
    required this.text,
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
    this.label,
  });

  final String text;
  final double left;
  final double top;
  final double right;
  final double bottom;
  final WordLabel? label;

  double get midY => (top + bottom) / 2;
}

class SpatialPageTextFormatter {
  static final RegExp _controlCharsRegex = RegExp(r'[\x00-\x08\x0b-\x1f]');
  static final RegExp _wideSpacesRegex = RegExp(r' {4,}');

  static String formatPageText(IngestedPdfPage page) =>
      formatPageLines(page).join('\n');

  static List<String> formatPageLines(IngestedPdfPage page) {
    if (page.blocks.isNotEmpty) {
      final rows = groupBlocksIntoRows(page);
      final lines = <String>[];
      for (final row in rows) {
        final buffer = StringBuffer(row.first.text);
        var prevRight = row.first.right;

        for (var j = 1; j < row.length; j++) {
          final next = row[j];
          final gap = next.left - prevRight;
          if (gap > 8.0) {
            buffer.write('   ');
          } else if (gap > 1.0) {
            buffer.write(' ');
          }
          buffer.write(next.text);
          prevRight = max(prevRight, next.right);
        }

        final line = buffer.toString().trim().replaceAll(
          _wideSpacesRegex,
          '   ',
        );
        if (line.isNotEmpty) {
          lines.add(line);
        }
      }
      return lines;
    }

    final cleaned = page.fullText.replaceAll(_controlCharsRegex, '');
    if (cleaned.trim().isEmpty) return const [];

    return cleaned
        .split(RegExp(r'\r?\n'))
        .map((line) => line.trim().replaceAll(_wideSpacesRegex, '   '))
        .where((line) => line.isNotEmpty)
        .toList();
  }

  static List<List<NormalizedPdfBlock>> rowsByMidY(
    List<NormalizedPdfBlock> blocks, {
    double yTolerance = 4.5,
  }) {
    final sorted = blocks.toList()
      ..sort((a, b) {
        final diff = (a.midY - b.midY).abs();
        if (diff > yTolerance) return a.midY.compareTo(b.midY);
        return a.left.compareTo(b.left);
      });

    final rows = <List<NormalizedPdfBlock>>[];
    for (final block in sorted) {
      if (rows.isEmpty) {
        rows.add([block]);
        continue;
      }
      final currentRow = rows.last;
      final rowMidY =
          currentRow.fold<double>(0, (sum, b) => sum + b.midY) /
          currentRow.length;
      if ((block.midY - rowMidY).abs() <= yTolerance) {
        currentRow.add(block);
      } else {
        rows.add([block]);
      }
    }
    for (final row in rows) {
      row.sort((a, b) => a.left.compareTo(b.left));
    }
    return rows;
  }

  /// The blocks of [page] in their own order, measured from the top of the page
  /// whichever way the PDF measures them.
  static List<NormalizedPdfBlock> topDownBlocks(IngestedPdfPage page) {
    var bottomUpCount = 0;
    var topDownCount = 0;
    for (final block in page.blocks) {
      if ((block.top - block.bottom).abs() < 0.01) continue;
      if (block.top > block.bottom) {
        bottomUpCount++;
      } else {
        topDownCount++;
      }
    }
    final useBottomUp = bottomUpCount > topDownCount;

    final blocks = <NormalizedPdfBlock>[];
    for (final block in page.blocks) {
      final rawTop = useBottomUp
          ? (page.height > 0 ? page.height - block.top : -block.top)
          : block.top;
      final rawBottom = useBottomUp
          ? (page.height > 0 ? page.height - block.bottom : -block.bottom)
          : block.bottom;
      blocks.add(
        NormalizedPdfBlock(
          text: block.text.replaceAll(_controlCharsRegex, '').trim(),
          left: min(block.left, block.right),
          top: min(rawTop, rawBottom),
          right: max(block.left, block.right),
          bottom: max(rawTop, rawBottom),
          label: block.label,
        ),
      );
    }
    return blocks;
  }

  static List<List<NormalizedPdfBlock>> groupBlocksIntoRows(
    IngestedPdfPage page, {
    double yTolerance = 4.0,
    bool groupByMidY = false,
  }) {
    final normalized = [
      for (final block in topDownBlocks(page))
        if (block.text.isNotEmpty) block,
    ];
    if (normalized.isEmpty) return const [];

    if (groupByMidY) return rowsByMidY(normalized, yTolerance: yTolerance);

    normalized.sort((a, b) => a.top.compareTo(b.top));
    final rows = <List<NormalizedPdfBlock>>[];
    var rowStart = 0;
    var rowAnchorY = normalized.first.top;

    for (var i = 1; i <= normalized.length; i++) {
      final flushRow =
          i == normalized.length ||
          (normalized[i].top - rowAnchorY).abs() > yTolerance;
      if (!flushRow) continue;

      final row = normalized.sublist(rowStart, i)
        ..sort((a, b) => a.left.compareTo(b.left));
      rows.add(row);

      if (i < normalized.length) {
        rowStart = i;
        rowAnchorY = normalized[i].top;
      }
    }

    return rows;
  }

  static List<String> splitPageIntoStickyChunks(
    String pageText, {
    int maxLinesNoChunk = 22,
    int chunkSize = 14,
    int stride = 11,
  }) {
    final lines = pageText
        .split(RegExp(r'\r?\n'))
        .map((ln) => ln.trim())
        .where((ln) => ln.isNotEmpty)
        .toList();
    if (lines.length <= maxLinesNoChunk) {
      return [pageText];
    }

    var headerLines = <String>[];
    var bodyStart = 0;
    final scanLimit = min(35, lines.length);
    for (var i = 0; i < scanLimit; i++) {
      if (ReportTextUtils.isTableHeaderLine(lines[i])) {
        headerLines = [lines[i]];
        bodyStart = i + 1;
        break;
      }
    }
    if (headerLines.isEmpty) {
      final takeCount = min(2, lines.length);
      headerLines = lines.take(takeCount).toList();
      bodyStart = takeCount;
    }

    final body = lines.sublist(bodyStart);
    if (body.length <= 16) {
      return [pageText];
    }

    final chunks = <String>[];
    var idx = 0;
    while (idx < body.length) {
      final end = min(idx + chunkSize, body.length);
      chunks.add([...headerLines, ...body.sublist(idx, end)].join('\n'));
      if (end >= body.length) break;
      idx += stride;
    }
    return chunks;
  }
}
