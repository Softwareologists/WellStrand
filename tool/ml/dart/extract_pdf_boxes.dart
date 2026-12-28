import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
// Transitive dependency via pdfrx; kept out of app pubspec to avoid redundant pin.
// ignore: depend_on_referenced_packages
import 'package:pdfrx_engine/pdfrx_engine.dart';

/// Minimum non-whitespace characters per page before a page is flagged as
/// likely scanned. Mirrors `PdfIngestionService.minDigitalTextCharsPerPage`.
const int _minDigitalTextCharsPerPage = 25;

Future<void> main(List<String> args) async {
  if (args.isEmpty) {
    _usage();
    exitCode = 64;
    return;
  }

  final batchIdx = args.indexOf('--batch');
  if (batchIdx >= 0) {
    if (batchIdx + 1 >= args.length) {
      _usage();
      exitCode = 64;
      return;
    }
    await pdfrxInitialize();
    final manifestPath = args[batchIdx + 1];
    final manifestRaw = await File(manifestPath).readAsString();
    final manifest = jsonDecode(manifestRaw) as List<dynamic>;
    var failed = 0;
    for (final item in manifest) {
      final entry = item as Map<String, dynamic>;
      final pdfPath = entry['pdf'] as String;
      final outPath = entry['out'] as String;
      try {
        final payload = await _extractFile(pdfPath);
        final outFile = File(outPath);
        await outFile.parent.create(recursive: true);
        await outFile.writeAsString(jsonEncode(payload));
      } catch (error) {
        failed++;
        stderr.writeln('ERROR extracting $pdfPath: $error');
        final outFile = File(outPath);
        await outFile.parent.create(recursive: true);
        await outFile.writeAsString(
          jsonEncode({'pdf': pdfPath, 'error': error.toString()}),
        );
      }
    }
    if (failed > 0) {
      stderr.writeln('Batch completed with $failed error(s).');
      exitCode = 1;
    }
    return;
  }

  final pdfPath = args.first;
  String? outPath;
  final outIdx = args.indexOf('--out');
  if (outIdx >= 0) {
    if (outIdx + 1 >= args.length) {
      _usage();
      exitCode = 64;
      return;
    }
    outPath = args[outIdx + 1];
  }

  await pdfrxInitialize();
  final payload = await _extractFile(pdfPath);
  final encoded = jsonEncode(payload);
  if (outPath != null) {
    final outFile = File(outPath);
    await outFile.parent.create(recursive: true);
    await outFile.writeAsString(encoded);
  } else {
    stdout.writeln(encoded);
  }
}

void _usage() {
  stderr.writeln(
    'Usage:\n'
    '  dart run tool/ml/dart/extract_pdf_boxes.dart <input.pdf> [--out <output.json>]\n'
    '  dart run tool/ml/dart/extract_pdf_boxes.dart --batch <manifest.json>',
  );
}

Future<Map<String, dynamic>> _extractFile(String pdfPath) async {
  final file = File(pdfPath);
  final bytes = await file.readAsBytes();
  final sha = sha256.convert(bytes).toString();

  final document = await PdfDocument.openData(bytes);
  try {
    final pages = <Map<String, dynamic>>[];
    for (final page in document.pages) {
      final structured = await page.loadStructuredText();
      final fullText = structured.fullText;
      final blocks = <Map<String, dynamic>>[];
      var boxId = 0;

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
        final rawLeft = fragment.bounds.left <= fragment.bounds.right
            ? fragment.bounds.left
            : fragment.bounds.right;
        final rawRight = fragment.bounds.left <= fragment.bounds.right
            ? fragment.bounds.right
            : fragment.bounds.left;
        final normTop = rawTop <= rawBottom ? rawTop : rawBottom;
        final normBottom = rawTop <= rawBottom ? rawBottom : rawTop;

        // Drop clipped off-page fragments and clamp partially overlapping boxes to page bounds.
        if (rawRight <= 0 ||
            rawLeft >= page.width ||
            normBottom <= 0 ||
            normTop >= page.height) {
          continue;
        }
        final left = rawLeft.clamp(0.0, page.width);
        final right = rawRight.clamp(0.0, page.width);
        final top = normTop.clamp(0.0, page.height);
        final bottom = normBottom.clamp(0.0, page.height);

        blocks.add({
          'id': boxId++,
          'text': text,
          'left': _round3(left),
          'top': _round3(top),
          'right': _round3(right),
          'bottom': _round3(bottom),
        });
      }

      final nonWhitespace = fullText.replaceAll(RegExp(r'\s+'), '').length;
      pages.add({
        'page_number': page.pageNumber,
        'width': _round3(page.width),
        'height': _round3(page.height),
        'full_text': fullText,
        'is_likely_scanned': nonWhitespace < _minDigitalTextCharsPerPage,
        'blocks': blocks,
      });
    }

    return {
      'file_name': p.basename(pdfPath),
      'pdf_sha256': sha,
      'size_bytes': bytes.length,
      'pages': pages,
    };
  } finally {
    await document.dispose();
  }
}

double _round3(double value) => (value * 1000).roundToDouble() / 1000;
