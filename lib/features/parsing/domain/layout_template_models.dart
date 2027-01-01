import 'package:equatable/equatable.dart';
import 'package:phr/core/utils/result.dart';

enum TemplateDelimiter {
  pipe('pipe'),
  tab('tab'),
  multiSpace('multi_space'),
  colonKeyValue('colon_key_value');

  const TemplateDelimiter(this.wireValue);

  final String wireValue;

  static TemplateDelimiter fromWire(String? value) {
    for (final item in TemplateDelimiter.values) {
      if (item.wireValue == value) return item;
    }
    return TemplateDelimiter.multiSpace;
  }
}

class LayoutFingerprint extends Equatable {
  const LayoutFingerprint({
    required this.layoutHash,
    required this.vendorSignature,
    required this.delimiter,
    required this.columnCount,
    required this.headerColumns,
    required this.columnBuckets,
    required this.rowShapeSignature,
  });

  final String layoutHash;
  final String vendorSignature;
  final TemplateDelimiter delimiter;
  final int columnCount;
  final List<String> headerColumns;
  final List<int> columnBuckets;
  final String rowShapeSignature;

  @override
  List<Object?> get props => [
    layoutHash,
    vendorSignature,
    delimiter,
    columnCount,
    headerColumns,
    columnBuckets,
    rowShapeSignature,
  ];
}

class TemplateColumnMapping extends Equatable {
  const TemplateColumnMapping({
    required this.labelColumn,
    required this.valueColumn,
    this.unitColumn,
    this.referenceColumn,
    this.flagColumn,
    this.valueIncludesUnit = false,
    this.isKeyValueFormat = false,
  });

  final int labelColumn;
  final int valueColumn;
  final int? unitColumn;
  final int? referenceColumn;
  final int? flagColumn;
  final bool valueIncludesUnit;
  final bool isKeyValueFormat;

  Map<String, Object?> toJson() => {
    'labelColumn': labelColumn,
    'valueColumn': valueColumn,
    'unitColumn': unitColumn,
    'referenceColumn': referenceColumn,
    'flagColumn': flagColumn,
    'valueIncludesUnit': valueIncludesUnit,
    'isKeyValueFormat': isKeyValueFormat,
  };

  factory TemplateColumnMapping.fromJson(Map<String, Object?> json) {
    return TemplateColumnMapping(
      labelColumn: _asInt(json['labelColumn']) ?? 0,
      valueColumn: _asInt(json['valueColumn']) ?? 1,
      unitColumn: _asInt(json['unitColumn']),
      referenceColumn: _asInt(json['referenceColumn']),
      flagColumn: _asInt(json['flagColumn']),
      valueIncludesUnit: json['valueIncludesUnit'] == true,
      isKeyValueFormat: json['isKeyValueFormat'] == true,
    );
  }

  static int? _asInt(Object? raw) {
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    return null;
  }

  @override
  List<Object?> get props => [
    labelColumn,
    valueColumn,
    unitColumn,
    referenceColumn,
    flagColumn,
    valueIncludesUnit,
    isKeyValueFormat,
  ];
}

class LearnedLabelRule extends Equatable {
  const LearnedLabelRule({
    required this.normalizedRawLabel,
    this.canonicalCode,
    this.canonicalName,
    this.defaultUnit,
    this.refLow,
    this.refHigh,
    this.rawReferenceText,
  });

  final String normalizedRawLabel;
  final String? canonicalCode;
  final String? canonicalName;
  final String? defaultUnit;
  final double? refLow;
  final double? refHigh;
  final String? rawReferenceText;

  bool get hasRange => refLow != null || refHigh != null;

  Map<String, Object?> toJson() => {
    'normalizedRawLabel': normalizedRawLabel,
    'canonicalCode': canonicalCode,
    'canonicalName': canonicalName,
    'defaultUnit': defaultUnit,
    'refLow': refLow,
    'refHigh': refHigh,
    'rawReferenceText': rawReferenceText,
  };

  factory LearnedLabelRule.fromJson(Map<String, Object?> json) {
    return LearnedLabelRule(
      normalizedRawLabel: _asString(json['normalizedRawLabel']) ?? '',
      canonicalCode: _asString(json['canonicalCode']),
      canonicalName: _asString(json['canonicalName']),
      defaultUnit: _asString(json['defaultUnit']),
      refLow: _asDouble(json['refLow']),
      refHigh: _asDouble(json['refHigh']),
      rawReferenceText: _asString(json['rawReferenceText']),
    );
  }

  static double? _asDouble(Object? raw) => raw is num ? raw.toDouble() : null;

  static String? _asString(Object? raw) {
    if (raw is! String) return null;
    final trimmed = raw.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  @override
  List<Object?> get props => [
    normalizedRawLabel,
    canonicalCode,
    canonicalName,
    defaultUnit,
    refLow,
    refHigh,
    rawReferenceText,
  ];
}

class LearnedPageTemplate extends Equatable {
  const LearnedPageTemplate({
    required this.pageLayoutHash,
    required this.delimiter,
    required this.expectedColumnCount,
    required this.headerColumns,
    required this.columnBuckets,
    required this.columnMapping,
    required this.confirmedCount,
    required this.updatedAt,
  });

  final String pageLayoutHash;
  final TemplateDelimiter delimiter;
  final int expectedColumnCount;
  final List<String> headerColumns;
  final List<int> columnBuckets;
  final TemplateColumnMapping columnMapping;
  final int confirmedCount;
  final DateTime updatedAt;

  LearnedPageTemplate copyWith({
    String? pageLayoutHash,
    TemplateDelimiter? delimiter,
    int? expectedColumnCount,
    List<String>? headerColumns,
    List<int>? columnBuckets,
    TemplateColumnMapping? columnMapping,
    int? confirmedCount,
    DateTime? updatedAt,
  }) {
    return LearnedPageTemplate(
      pageLayoutHash: pageLayoutHash ?? this.pageLayoutHash,
      delimiter: delimiter ?? this.delimiter,
      expectedColumnCount: expectedColumnCount ?? this.expectedColumnCount,
      headerColumns: headerColumns ?? this.headerColumns,
      columnBuckets: columnBuckets ?? this.columnBuckets,
      columnMapping: columnMapping ?? this.columnMapping,
      confirmedCount: confirmedCount ?? this.confirmedCount,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, Object?> toJson() => {
    'pageLayoutHash': pageLayoutHash,
    'delimiter': delimiter.wireValue,
    'expectedColumnCount': expectedColumnCount,
    'headerColumns': headerColumns,
    'columnBuckets': columnBuckets,
    'columnMapping': columnMapping.toJson(),
    'confirmedCount': confirmedCount,
    'updatedAtMs': updatedAt.millisecondsSinceEpoch,
  };

  factory LearnedPageTemplate.fromJson(Map<String, Object?> json) {
    final rawHeaders = json['headerColumns'];
    final headerColumns = rawHeaders is List<Object?>
        ? rawHeaders.whereType<String>().toList()
        : const <String>[];

    final rawBuckets = json['columnBuckets'];
    final columnBuckets = rawBuckets is List<Object?>
        ? rawBuckets.whereType<num>().map((n) => n.toInt()).toList()
        : const <int>[];

    final rawMapping = json['columnMapping'];
    final columnMapping = rawMapping is Map<String, Object?>
        ? TemplateColumnMapping.fromJson(rawMapping)
        : const TemplateColumnMapping(labelColumn: 0, valueColumn: 1);

    final rawColCount = json['expectedColumnCount'];
    final expectedColumnCount = rawColCount is num ? rawColCount.toInt() : 2;

    final rawConfirmed = json['confirmedCount'];
    final confirmedCount = rawConfirmed is num ? rawConfirmed.toInt() : 1;

    final rawUpdatedMs = json['updatedAtMs'];
    final updatedAt = rawUpdatedMs is num
        ? DateTime.fromMillisecondsSinceEpoch(rawUpdatedMs.toInt(), isUtc: true)
        : DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

    return LearnedPageTemplate(
      pageLayoutHash: json['pageLayoutHash'] is String
          ? json['pageLayoutHash']! as String
          : '',
      delimiter: TemplateDelimiter.fromWire(
        json['delimiter'] is String ? json['delimiter']! as String : null,
      ),
      expectedColumnCount: expectedColumnCount,
      headerColumns: headerColumns,
      columnBuckets: columnBuckets,
      columnMapping: columnMapping,
      confirmedCount: confirmedCount,
      updatedAt: updatedAt,
    );
  }

  @override
  List<Object?> get props => [
    pageLayoutHash,
    delimiter,
    expectedColumnCount,
    headerColumns,
    columnBuckets,
    columnMapping,
    confirmedCount,
    updatedAt,
  ];
}

class VendorLayoutTemplates extends Equatable {
  const VendorLayoutTemplates({
    required this.id,
    required this.vendorSignature,
    required this.vendorKey,
    required this.pageTemplates,
    required this.labelRules,
    required this.confirmedCount,
    required this.updatedAt,
  });

  final String id;
  final String vendorSignature;
  final String vendorKey;
  final Map<String, LearnedPageTemplate> pageTemplates;
  final Map<String, LearnedLabelRule> labelRules;
  final int confirmedCount;
  final DateTime updatedAt;

  List<LearnedPageTemplate> get templatesList => pageTemplates.values.toList();

  LearnedPageTemplate? findPageTemplate(String pageLayoutHash) =>
      pageTemplates[pageLayoutHash];

  VendorLayoutTemplates copyWith({
    String? id,
    String? vendorSignature,
    String? vendorKey,
    Map<String, LearnedPageTemplate>? pageTemplates,
    Map<String, LearnedLabelRule>? labelRules,
    int? confirmedCount,
    DateTime? updatedAt,
  }) {
    return VendorLayoutTemplates(
      id: id ?? this.id,
      vendorSignature: vendorSignature ?? this.vendorSignature,
      vendorKey: vendorKey ?? this.vendorKey,
      pageTemplates: pageTemplates ?? this.pageTemplates,
      labelRules: labelRules ?? this.labelRules,
      confirmedCount: confirmedCount ?? this.confirmedCount,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, Object?> payloadToJson() => {
    'schemaVersion': 2,
    'vendorSignature': vendorSignature,
    'labelRules': {
      for (final entry in labelRules.entries) entry.key: entry.value.toJson(),
    },
    'pageTemplates': {
      for (final entry in pageTemplates.entries)
        entry.key: entry.value.toJson(),
    },
  };

  factory VendorLayoutTemplates.fromStorageRow({
    required String id,
    required String vendorKey,
    required int confirmedCount,
    required DateTime updatedAt,
    required Map<String, Object?> payload,
  }) {
    final vendorSignature = payload['vendorSignature'] is String
        ? payload['vendorSignature']! as String
        : '';

    final rawRules = payload['labelRules'];
    final labelRules = <String, LearnedLabelRule>{};
    if (rawRules is Map<String, Object?>) {
      for (final entry in rawRules.entries) {
        final value = entry.value;
        if (value is Map<String, Object?>) {
          final parsed = LearnedLabelRule.fromJson(value);
          final key = parsed.normalizedRawLabel.isNotEmpty
              ? parsed.normalizedRawLabel
              : entry.key;
          labelRules[key] = parsed;
        }
      }
    }

    final rawPages = payload['pageTemplates'];
    final pageTemplates = <String, LearnedPageTemplate>{};
    if (rawPages is Map<String, Object?>) {
      for (final entry in rawPages.entries) {
        final value = entry.value;
        if (value is Map<String, Object?>) {
          final parsed = LearnedPageTemplate.fromJson(value);
          final key = parsed.pageLayoutHash.isNotEmpty
              ? parsed.pageLayoutHash
              : entry.key;
          pageTemplates[key] = parsed.pageLayoutHash.isNotEmpty
              ? parsed
              : parsed.copyWith(pageLayoutHash: key);
        }
      }
    }

    return VendorLayoutTemplates(
      id: id,
      vendorSignature: vendorSignature,
      vendorKey: vendorKey,
      pageTemplates: pageTemplates,
      labelRules: labelRules,
      confirmedCount: confirmedCount,
      updatedAt: updatedAt,
    );
  }

  @override
  List<Object?> get props => [
    id,
    vendorSignature,
    vendorKey,
    pageTemplates,
    labelRules,
    confirmedCount,
    updatedAt,
  ];
}

abstract class LayoutTemplateRepository {
  Future<Result<VendorLayoutTemplates?>> findByVendorSignature(
    String vendorSignature,
  );

  /// Lists the layouts in the order they were first learned, so the number shown
  /// for each one does not change when another is used or edited.
  Future<Result<List<VendorLayoutTemplates>>> listAllVendors();

  Future<Result<VendorLayoutTemplates>> upsertVendorPageTemplates({
    required String vendorSignature,
    required List<LearnedPageTemplate> pageTemplates,
    Map<String, LearnedLabelRule> labelRules = const {},
    DateTime? updatedAt,
  });

  Future<Result<void>> deletePageTemplate({
    required String vendorId,
    required String pageLayoutHash,
  });

  Future<Result<void>> deleteVendor(String vendorId);

  Future<Result<void>> deleteAll();
}
