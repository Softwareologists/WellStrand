import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:phr/features/ingestion/domain/pdf_document_models.dart';
import 'package:phr/features/parsing/domain/page_label_features.dart';

void main() {
  test('the layout model sees the numbers it was trained on', () {
    final fixture = jsonDecode(
      File('test/fixtures/page_label_features.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    List<num> flat(String key) => [
      for (final row in fixture[key] as List) ...(row as List).cast<num>(),
    ];
    final document = IngestedPdfDocument(
      fileName: 'example.pdf',
      sha256: 'example',
      sizeBytes: 1,
      pages: [
        for (final page
            in (fixture['pages'] as List).cast<Map<String, dynamic>>())
          IngestedPdfPage(
            pageNumber: page['page_number'] as int,
            width: page['width'] as double,
            height: page['height'] as double,
            fullText: '',
            isLikelyScanned: false,
            blocks: [
              for (final box
                  in (page['boxes'] as List).cast<Map<String, dynamic>>())
                PdfTextBlock(
                  text: box['text'] as String,
                  left: box['left'] as double,
                  top: box['top'] as double,
                  right: box['right'] as double,
                  bottom: box['bottom'] as double,
                ),
            ],
          ),
      ],
    );

    final features = PageLabelFeatures.of(
      document.pages.first,
      repeatedWords: RepeatedWords(document),
      knownUnits: (fixture['knownUnits'] as List).cast<String>().toSet(),
    );

    expect(features.order, fixture['order']);
    expect(features.ngramIds, flat('ngramIds'));
    for (final (name, actual) in [
      ('boxFeatures', features.boxFeatures),
      ('coordinates', features.coordinates),
    ]) {
      final expected = flat(name);
      expect(actual, hasLength(expected.length));
      for (final (i, value) in expected.indexed) {
        expect(actual[i], closeTo(value, 1e-4), reason: '$name[$i]');
      }
    }
  });
}
