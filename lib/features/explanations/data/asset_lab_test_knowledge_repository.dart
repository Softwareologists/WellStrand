import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:phr/features/explanations/domain/lab_test_knowledge.dart';

/// Reads the MedlinePlus lab test asset that `tool/medlineplus` builds.
class AssetLabTestKnowledgeRepository implements LabTestKnowledgeRepository {
  AssetLabTestKnowledgeRepository._(this._byCode, this._pages);

  static const assetPath = 'assets/medlineplus/lab_tests.json.gz';

  final Map<String, String> _byCode;
  final Map<String, LabTestEntry> _pages;

  static Future<AssetLabTestKnowledgeRepository> load(
    AssetBundle bundle,
  ) async {
    final data = await bundle.load(assetPath);
    return parseGzip(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    );
  }

  static AssetLabTestKnowledgeRepository parseGzip(Uint8List bytes) {
    final json =
        jsonDecode(utf8.decode(gzip.decode(bytes))) as Map<String, dynamic>;
    final pages = <String, LabTestEntry>{};
    for (final MapEntry(:key, :value)
        in (json['pages'] as Map<String, dynamic>).entries) {
      final page = value as Map<String, dynamic>;
      pages[key] = LabTestEntry(
        pageId: key,
        title: page['title'] as String,
        url: Uri.parse(page['url'] as String),
        lastUpdated: DateTime.parse(page['lastUpdated'] as String),
        whatIsIt: page['whatIsIt'] as String?,
        usedFor: page['usedFor'] as String?,
        resultsMean: page['resultsMean'] as String?,
      );
    }
    return AssetLabTestKnowledgeRepository._(
      (json['loinc'] as Map<String, dynamic>).cast<String, String>(),
      pages,
    );
  }

  @override
  Map<String, String> get loincToPageMap => Map.unmodifiable(_byCode);

  @override
  Future<LabTestEntry?> forLoinc(String code) async {
    final pageId = _byCode[code];
    return pageId == null ? null : _pages[pageId];
  }
}
