import 'package:drift/drift.dart';

class Profiles extends Table {
  TextColumn get id => text()();
  TextColumn get displayName => text()();
  TextColumn get birthDate => text().nullable()();
  BlobColumn get fhirPayload => blob()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

class Attachments extends Table {
  TextColumn get sha256 => text()();
  TextColumn get mimeType => text()();
  IntColumn get originalSizeBytes => integer()();
  IntColumn get compressedSizeBytes => integer()();
  TextColumn get compressionAlgo => text()();
  BlobColumn get compressedData => blob()();
  IntColumn get createdAt => integer()();

  @override
  Set<Column> get primaryKey => {sha256};
}

class Reports extends Table {
  TextColumn get id => text()();
  TextColumn get profileId => text().customConstraint(
    'NOT NULL REFERENCES profiles(id) ON DELETE CASCADE',
  )();
  TextColumn get title => text()();
  IntColumn get reportDate => integer()();
  TextColumn get sourceType => text()();
  TextColumn get sourceName => text()();
  TextColumn get attachmentSha256 => text().nullable().customConstraint(
    'NULL REFERENCES attachments(sha256) ON DELETE SET NULL',
  )();
  BlobColumn get fhirPayload => blob()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

class ObservationsIndex extends Table {
  TextColumn get id => text()();
  TextColumn get profileId => text().customConstraint(
    'NOT NULL REFERENCES profiles(id) ON DELETE CASCADE',
  )();
  TextColumn get reportId => text().nullable().customConstraint(
    'NULL REFERENCES reports(id) ON DELETE CASCADE',
  )();
  TextColumn get canonicalCode => text()();
  TextColumn get displayName => text()();
  RealColumn get valueNumeric => real().nullable()();
  TextColumn get valueText => text().nullable()();
  TextColumn get unit => text().nullable()();
  RealColumn get originalValue => real().nullable()();
  TextColumn get originalUnit => text().nullable()();
  TextColumn get normalizationStatus =>
      text().withDefault(const Constant('normalized'))();
  RealColumn get refLow => real().nullable()();
  RealColumn get refHigh => real().nullable()();
  TextColumn get interpretation => text().nullable()();
  TextColumn get specimen => text().nullable()();
  TextColumn get panelName => text().nullable()();
  IntColumn get effectiveDate => integer()();
  TextColumn get sourceType => text()();
  TextColumn get sourceName => text()();
  BlobColumn get fhirPayload => blob()();
  IntColumn get createdAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

class LayoutTemplates extends Table {
  TextColumn get id => text()();
  TextColumn get vendorName => text()();
  TextColumn get layoutHash => text().unique()();
  BlobColumn get templatePayload => blob()();
  IntColumn get confirmedCount => integer().withDefault(const Constant(1))();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

class SyncState extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {key};
}

class MetricMatchRules extends Table {
  TextColumn get id => text()();
  TextColumn get normalizedLabel => text()();
  TextColumn get printedLabel => text().nullable()();
  TextColumn get specimen => text()();
  TextColumn get targetCode => text().nullable()();
  TextColumn get targetName => text().nullable()();
  TextColumn get decision => text()();
  TextColumn get source => text()();
  IntColumn get createdAt => integer()();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
    {normalizedLabel, specimen},
  ];
}

@DataClassName('VisitPrepRow')
class VisitPreps extends Table {
  TextColumn get id => text()();
  TextColumn get profileId => text().customConstraint(
    'NOT NULL REFERENCES profiles(id) ON DELETE CASCADE',
  )();
  IntColumn get visitDate => integer()();
  IntColumn get periodStart => integer()();
  IntColumn get periodEnd => integer()();
  TextColumn get questionsJson => text()();
  TextColumn get notes => text()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('PendingImportRow')
class PendingImports extends Table {
  TextColumn get id => text()();
  TextColumn get profileId => text().customConstraint(
    'NOT NULL REFERENCES profiles(id) ON DELETE CASCADE',
  )();
  TextColumn get fileName => text()();
  TextColumn get pdfSha256 => text()();
  BlobColumn get compressedPdf => blob()();
  BlobColumn get compressedDocument => blob()();
  BlobColumn get compressedDraft => blob()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}
