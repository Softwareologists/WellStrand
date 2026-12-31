/// One MedlinePlus medical test page. A section the build script could not
/// parse is null.
class LabTestEntry {
  const LabTestEntry({
    required this.pageId,
    required this.title,
    required this.url,
    required this.lastUpdated,
    this.whatIsIt,
    this.usedFor,
    this.resultsMean,
  });

  final String pageId;
  final String title;
  final Uri url;
  final DateTime lastUpdated;
  final String? whatIsIt;
  final String? usedFor;
  final String? resultsMean;
}

abstract class LabTestKnowledgeRepository {
  Future<LabTestEntry?> forLoinc(String code);

  Map<String, String> get loincToPageMap => const {};
}

const String medlinePlusAttribution =
    'Source: MedlinePlus, National Library of Medicine';
