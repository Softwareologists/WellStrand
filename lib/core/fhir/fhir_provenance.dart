import 'package:equatable/equatable.dart';

enum RecordSourceType {
  labPdf('lab_pdf'),
  vendorDevice('vendor_device'),
  healthConnect('health_connect'),
  healthKit('healthkit'),
  fhirImport('fhir_import'),
  manual('manual');

  const RecordSourceType(this.wireValue);

  final String wireValue;

  String get displayLabel => switch (this) {
    RecordSourceType.labPdf => SourceProvenance.labPdfSourceName,
    RecordSourceType.vendorDevice => 'Device',
    RecordSourceType.healthConnect => 'Health Connect',
    RecordSourceType.healthKit => 'Apple Health',
    RecordSourceType.fhirImport => 'FHIR Import',
    RecordSourceType.manual => 'Manual',
  };

  String get formalLabel => switch (this) {
    RecordSourceType.labPdf => 'Lab Report (PDF)',
    RecordSourceType.vendorDevice => 'Medical Device',
    RecordSourceType.healthConnect => 'Health Connect',
    RecordSourceType.healthKit => 'Apple Health',
    RecordSourceType.fhirImport => 'FHIR Import',
    RecordSourceType.manual => 'Manual Entry',
  };

  String get pluralLabel => switch (this) {
    RecordSourceType.labPdf => 'Lab PDFs',
    RecordSourceType.vendorDevice => 'Medical Devices',
    RecordSourceType.healthConnect => 'Health Connect',
    RecordSourceType.healthKit => 'Apple Health',
    RecordSourceType.fhirImport => 'FHIR Imports',
    RecordSourceType.manual => 'Manual Entries',
  };

  static RecordSourceType fromWire(String value) {
    for (final item in values) {
      if (item.wireValue == value) return item;
    }
    throw FormatException('Unsupported source type: $value');
  }
}

/// Where a record came from. A lab PDF is never named after its lab: the name is
/// often a logo that text reading cannot see, so a wrong one could be shown.
class SourceProvenance extends Equatable {
  const SourceProvenance({
    required this.sourceType,
    required String sourceName,
    this.sourceRecordId,
  }) : sourceName = sourceType == RecordSourceType.labPdf
           ? labPdfSourceName
           : sourceName;

  static const String labPdfSourceName = 'Lab PDF';

  static const String sourceTypeSystem = 'urn:phr:source-type';
  static const String sourceRecordIdSystem = 'urn:phr:source-record-id';

  final RecordSourceType sourceType;
  final String sourceName;
  final String? sourceRecordId;

  Map<String, Object?> toFhirMeta() {
    final tags = <Map<String, Object?>>[
      {
        'system': sourceTypeSystem,
        'code': sourceType.wireValue,
        'display': sourceName,
      },
      if (sourceRecordId != null)
        {'system': sourceRecordIdSystem, 'code': sourceRecordId},
    ];
    return {'source': sourceName, 'tag': tags};
  }

  static SourceProvenance? fromFhirMeta(Map<String, Object?>? meta) {
    if (meta == null) return null;
    final tags = meta['tag'];
    if (tags is! List) return null;

    RecordSourceType? parsedType;
    String? parsedName;
    String? parsedRecordId;

    for (final rawTag in tags) {
      if (rawTag is! Map<String, Object?>) continue;
      final system = rawTag['system'];
      final code = rawTag['code'];
      if (system == sourceTypeSystem && code is String) {
        parsedType = RecordSourceType.fromWire(code);
        final display = rawTag['display'];
        if (display is String && display.isNotEmpty) {
          parsedName = display;
        }
      } else if (system == sourceRecordIdSystem && code is String) {
        parsedRecordId = code;
      }
    }

    parsedName ??= meta['source'] is String ? meta['source'] as String : null;
    if (parsedType == null || parsedName == null || parsedName.isEmpty) {
      return null;
    }
    return SourceProvenance(
      sourceType: parsedType,
      sourceName: parsedName,
      sourceRecordId: parsedRecordId,
    );
  }

  @override
  List<Object?> get props => [sourceType, sourceName, sourceRecordId];
}
