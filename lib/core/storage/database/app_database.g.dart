// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'app_database.dart';

// ignore_for_file: type=lint
class $ProfilesTable extends Profiles with TableInfo<$ProfilesTable, Profile> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ProfilesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _displayNameMeta = const VerificationMeta(
    'displayName',
  );
  @override
  late final GeneratedColumn<String> displayName = GeneratedColumn<String>(
    'display_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _birthDateMeta = const VerificationMeta(
    'birthDate',
  );
  @override
  late final GeneratedColumn<String> birthDate = GeneratedColumn<String>(
    'birth_date',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _fhirPayloadMeta = const VerificationMeta(
    'fhirPayload',
  );
  @override
  late final GeneratedColumn<Uint8List> fhirPayload =
      GeneratedColumn<Uint8List>(
        'fhir_payload',
        aliasedName,
        false,
        type: DriftSqlType.blob,
        requiredDuringInsert: true,
      );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    displayName,
    birthDate,
    fhirPayload,
    createdAt,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'profiles';
  @override
  VerificationContext validateIntegrity(
    Insertable<Profile> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('display_name')) {
      context.handle(
        _displayNameMeta,
        displayName.isAcceptableOrUnknown(
          data['display_name']!,
          _displayNameMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_displayNameMeta);
    }
    if (data.containsKey('birth_date')) {
      context.handle(
        _birthDateMeta,
        birthDate.isAcceptableOrUnknown(data['birth_date']!, _birthDateMeta),
      );
    }
    if (data.containsKey('fhir_payload')) {
      context.handle(
        _fhirPayloadMeta,
        fhirPayload.isAcceptableOrUnknown(
          data['fhir_payload']!,
          _fhirPayloadMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_fhirPayloadMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  Profile map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Profile(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      displayName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}display_name'],
      )!,
      birthDate: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}birth_date'],
      ),
      fhirPayload: attachedDatabase.typeMapping.read(
        DriftSqlType.blob,
        data['${effectivePrefix}fhir_payload'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $ProfilesTable createAlias(String alias) {
    return $ProfilesTable(attachedDatabase, alias);
  }
}

class Profile extends DataClass implements Insertable<Profile> {
  final String id;
  final String displayName;
  final String? birthDate;
  final Uint8List fhirPayload;
  final int createdAt;
  final int updatedAt;
  const Profile({
    required this.id,
    required this.displayName,
    this.birthDate,
    required this.fhirPayload,
    required this.createdAt,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['display_name'] = Variable<String>(displayName);
    if (!nullToAbsent || birthDate != null) {
      map['birth_date'] = Variable<String>(birthDate);
    }
    map['fhir_payload'] = Variable<Uint8List>(fhirPayload);
    map['created_at'] = Variable<int>(createdAt);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  ProfilesCompanion toCompanion(bool nullToAbsent) {
    return ProfilesCompanion(
      id: Value(id),
      displayName: Value(displayName),
      birthDate: birthDate == null && nullToAbsent
          ? const Value.absent()
          : Value(birthDate),
      fhirPayload: Value(fhirPayload),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
    );
  }

  factory Profile.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Profile(
      id: serializer.fromJson<String>(json['id']),
      displayName: serializer.fromJson<String>(json['displayName']),
      birthDate: serializer.fromJson<String?>(json['birthDate']),
      fhirPayload: serializer.fromJson<Uint8List>(json['fhirPayload']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'displayName': serializer.toJson<String>(displayName),
      'birthDate': serializer.toJson<String?>(birthDate),
      'fhirPayload': serializer.toJson<Uint8List>(fhirPayload),
      'createdAt': serializer.toJson<int>(createdAt),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  Profile copyWith({
    String? id,
    String? displayName,
    Value<String?> birthDate = const Value.absent(),
    Uint8List? fhirPayload,
    int? createdAt,
    int? updatedAt,
  }) => Profile(
    id: id ?? this.id,
    displayName: displayName ?? this.displayName,
    birthDate: birthDate.present ? birthDate.value : this.birthDate,
    fhirPayload: fhirPayload ?? this.fhirPayload,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  Profile copyWithCompanion(ProfilesCompanion data) {
    return Profile(
      id: data.id.present ? data.id.value : this.id,
      displayName: data.displayName.present
          ? data.displayName.value
          : this.displayName,
      birthDate: data.birthDate.present ? data.birthDate.value : this.birthDate,
      fhirPayload: data.fhirPayload.present
          ? data.fhirPayload.value
          : this.fhirPayload,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Profile(')
          ..write('id: $id, ')
          ..write('displayName: $displayName, ')
          ..write('birthDate: $birthDate, ')
          ..write('fhirPayload: $fhirPayload, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    displayName,
    birthDate,
    $driftBlobEquality.hash(fhirPayload),
    createdAt,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Profile &&
          other.id == this.id &&
          other.displayName == this.displayName &&
          other.birthDate == this.birthDate &&
          $driftBlobEquality.equals(other.fhirPayload, this.fhirPayload) &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt);
}

class ProfilesCompanion extends UpdateCompanion<Profile> {
  final Value<String> id;
  final Value<String> displayName;
  final Value<String?> birthDate;
  final Value<Uint8List> fhirPayload;
  final Value<int> createdAt;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const ProfilesCompanion({
    this.id = const Value.absent(),
    this.displayName = const Value.absent(),
    this.birthDate = const Value.absent(),
    this.fhirPayload = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ProfilesCompanion.insert({
    required String id,
    required String displayName,
    this.birthDate = const Value.absent(),
    required Uint8List fhirPayload,
    required int createdAt,
    required int updatedAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       displayName = Value(displayName),
       fhirPayload = Value(fhirPayload),
       createdAt = Value(createdAt),
       updatedAt = Value(updatedAt);
  static Insertable<Profile> custom({
    Expression<String>? id,
    Expression<String>? displayName,
    Expression<String>? birthDate,
    Expression<Uint8List>? fhirPayload,
    Expression<int>? createdAt,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (displayName != null) 'display_name': displayName,
      if (birthDate != null) 'birth_date': birthDate,
      if (fhirPayload != null) 'fhir_payload': fhirPayload,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ProfilesCompanion copyWith({
    Value<String>? id,
    Value<String>? displayName,
    Value<String?>? birthDate,
    Value<Uint8List>? fhirPayload,
    Value<int>? createdAt,
    Value<int>? updatedAt,
    Value<int>? rowid,
  }) {
    return ProfilesCompanion(
      id: id ?? this.id,
      displayName: displayName ?? this.displayName,
      birthDate: birthDate ?? this.birthDate,
      fhirPayload: fhirPayload ?? this.fhirPayload,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (displayName.present) {
      map['display_name'] = Variable<String>(displayName.value);
    }
    if (birthDate.present) {
      map['birth_date'] = Variable<String>(birthDate.value);
    }
    if (fhirPayload.present) {
      map['fhir_payload'] = Variable<Uint8List>(fhirPayload.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ProfilesCompanion(')
          ..write('id: $id, ')
          ..write('displayName: $displayName, ')
          ..write('birthDate: $birthDate, ')
          ..write('fhirPayload: $fhirPayload, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $AttachmentsTable extends Attachments
    with TableInfo<$AttachmentsTable, Attachment> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AttachmentsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _sha256Meta = const VerificationMeta('sha256');
  @override
  late final GeneratedColumn<String> sha256 = GeneratedColumn<String>(
    'sha256',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _mimeTypeMeta = const VerificationMeta(
    'mimeType',
  );
  @override
  late final GeneratedColumn<String> mimeType = GeneratedColumn<String>(
    'mime_type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _originalSizeBytesMeta = const VerificationMeta(
    'originalSizeBytes',
  );
  @override
  late final GeneratedColumn<int> originalSizeBytes = GeneratedColumn<int>(
    'original_size_bytes',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _compressedSizeBytesMeta =
      const VerificationMeta('compressedSizeBytes');
  @override
  late final GeneratedColumn<int> compressedSizeBytes = GeneratedColumn<int>(
    'compressed_size_bytes',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _compressionAlgoMeta = const VerificationMeta(
    'compressionAlgo',
  );
  @override
  late final GeneratedColumn<String> compressionAlgo = GeneratedColumn<String>(
    'compression_algo',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _compressedDataMeta = const VerificationMeta(
    'compressedData',
  );
  @override
  late final GeneratedColumn<Uint8List> compressedData =
      GeneratedColumn<Uint8List>(
        'compressed_data',
        aliasedName,
        false,
        type: DriftSqlType.blob,
        requiredDuringInsert: true,
      );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    sha256,
    mimeType,
    originalSizeBytes,
    compressedSizeBytes,
    compressionAlgo,
    compressedData,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'attachments';
  @override
  VerificationContext validateIntegrity(
    Insertable<Attachment> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('sha256')) {
      context.handle(
        _sha256Meta,
        sha256.isAcceptableOrUnknown(data['sha256']!, _sha256Meta),
      );
    } else if (isInserting) {
      context.missing(_sha256Meta);
    }
    if (data.containsKey('mime_type')) {
      context.handle(
        _mimeTypeMeta,
        mimeType.isAcceptableOrUnknown(data['mime_type']!, _mimeTypeMeta),
      );
    } else if (isInserting) {
      context.missing(_mimeTypeMeta);
    }
    if (data.containsKey('original_size_bytes')) {
      context.handle(
        _originalSizeBytesMeta,
        originalSizeBytes.isAcceptableOrUnknown(
          data['original_size_bytes']!,
          _originalSizeBytesMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_originalSizeBytesMeta);
    }
    if (data.containsKey('compressed_size_bytes')) {
      context.handle(
        _compressedSizeBytesMeta,
        compressedSizeBytes.isAcceptableOrUnknown(
          data['compressed_size_bytes']!,
          _compressedSizeBytesMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_compressedSizeBytesMeta);
    }
    if (data.containsKey('compression_algo')) {
      context.handle(
        _compressionAlgoMeta,
        compressionAlgo.isAcceptableOrUnknown(
          data['compression_algo']!,
          _compressionAlgoMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_compressionAlgoMeta);
    }
    if (data.containsKey('compressed_data')) {
      context.handle(
        _compressedDataMeta,
        compressedData.isAcceptableOrUnknown(
          data['compressed_data']!,
          _compressedDataMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_compressedDataMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {sha256};
  @override
  Attachment map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Attachment(
      sha256: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}sha256'],
      )!,
      mimeType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}mime_type'],
      )!,
      originalSizeBytes: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}original_size_bytes'],
      )!,
      compressedSizeBytes: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}compressed_size_bytes'],
      )!,
      compressionAlgo: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}compression_algo'],
      )!,
      compressedData: attachedDatabase.typeMapping.read(
        DriftSqlType.blob,
        data['${effectivePrefix}compressed_data'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $AttachmentsTable createAlias(String alias) {
    return $AttachmentsTable(attachedDatabase, alias);
  }
}

class Attachment extends DataClass implements Insertable<Attachment> {
  final String sha256;
  final String mimeType;
  final int originalSizeBytes;
  final int compressedSizeBytes;
  final String compressionAlgo;
  final Uint8List compressedData;
  final int createdAt;
  const Attachment({
    required this.sha256,
    required this.mimeType,
    required this.originalSizeBytes,
    required this.compressedSizeBytes,
    required this.compressionAlgo,
    required this.compressedData,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['sha256'] = Variable<String>(sha256);
    map['mime_type'] = Variable<String>(mimeType);
    map['original_size_bytes'] = Variable<int>(originalSizeBytes);
    map['compressed_size_bytes'] = Variable<int>(compressedSizeBytes);
    map['compression_algo'] = Variable<String>(compressionAlgo);
    map['compressed_data'] = Variable<Uint8List>(compressedData);
    map['created_at'] = Variable<int>(createdAt);
    return map;
  }

  AttachmentsCompanion toCompanion(bool nullToAbsent) {
    return AttachmentsCompanion(
      sha256: Value(sha256),
      mimeType: Value(mimeType),
      originalSizeBytes: Value(originalSizeBytes),
      compressedSizeBytes: Value(compressedSizeBytes),
      compressionAlgo: Value(compressionAlgo),
      compressedData: Value(compressedData),
      createdAt: Value(createdAt),
    );
  }

  factory Attachment.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Attachment(
      sha256: serializer.fromJson<String>(json['sha256']),
      mimeType: serializer.fromJson<String>(json['mimeType']),
      originalSizeBytes: serializer.fromJson<int>(json['originalSizeBytes']),
      compressedSizeBytes: serializer.fromJson<int>(
        json['compressedSizeBytes'],
      ),
      compressionAlgo: serializer.fromJson<String>(json['compressionAlgo']),
      compressedData: serializer.fromJson<Uint8List>(json['compressedData']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'sha256': serializer.toJson<String>(sha256),
      'mimeType': serializer.toJson<String>(mimeType),
      'originalSizeBytes': serializer.toJson<int>(originalSizeBytes),
      'compressedSizeBytes': serializer.toJson<int>(compressedSizeBytes),
      'compressionAlgo': serializer.toJson<String>(compressionAlgo),
      'compressedData': serializer.toJson<Uint8List>(compressedData),
      'createdAt': serializer.toJson<int>(createdAt),
    };
  }

  Attachment copyWith({
    String? sha256,
    String? mimeType,
    int? originalSizeBytes,
    int? compressedSizeBytes,
    String? compressionAlgo,
    Uint8List? compressedData,
    int? createdAt,
  }) => Attachment(
    sha256: sha256 ?? this.sha256,
    mimeType: mimeType ?? this.mimeType,
    originalSizeBytes: originalSizeBytes ?? this.originalSizeBytes,
    compressedSizeBytes: compressedSizeBytes ?? this.compressedSizeBytes,
    compressionAlgo: compressionAlgo ?? this.compressionAlgo,
    compressedData: compressedData ?? this.compressedData,
    createdAt: createdAt ?? this.createdAt,
  );
  Attachment copyWithCompanion(AttachmentsCompanion data) {
    return Attachment(
      sha256: data.sha256.present ? data.sha256.value : this.sha256,
      mimeType: data.mimeType.present ? data.mimeType.value : this.mimeType,
      originalSizeBytes: data.originalSizeBytes.present
          ? data.originalSizeBytes.value
          : this.originalSizeBytes,
      compressedSizeBytes: data.compressedSizeBytes.present
          ? data.compressedSizeBytes.value
          : this.compressedSizeBytes,
      compressionAlgo: data.compressionAlgo.present
          ? data.compressionAlgo.value
          : this.compressionAlgo,
      compressedData: data.compressedData.present
          ? data.compressedData.value
          : this.compressedData,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Attachment(')
          ..write('sha256: $sha256, ')
          ..write('mimeType: $mimeType, ')
          ..write('originalSizeBytes: $originalSizeBytes, ')
          ..write('compressedSizeBytes: $compressedSizeBytes, ')
          ..write('compressionAlgo: $compressionAlgo, ')
          ..write('compressedData: $compressedData, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    sha256,
    mimeType,
    originalSizeBytes,
    compressedSizeBytes,
    compressionAlgo,
    $driftBlobEquality.hash(compressedData),
    createdAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Attachment &&
          other.sha256 == this.sha256 &&
          other.mimeType == this.mimeType &&
          other.originalSizeBytes == this.originalSizeBytes &&
          other.compressedSizeBytes == this.compressedSizeBytes &&
          other.compressionAlgo == this.compressionAlgo &&
          $driftBlobEquality.equals(
            other.compressedData,
            this.compressedData,
          ) &&
          other.createdAt == this.createdAt);
}

class AttachmentsCompanion extends UpdateCompanion<Attachment> {
  final Value<String> sha256;
  final Value<String> mimeType;
  final Value<int> originalSizeBytes;
  final Value<int> compressedSizeBytes;
  final Value<String> compressionAlgo;
  final Value<Uint8List> compressedData;
  final Value<int> createdAt;
  final Value<int> rowid;
  const AttachmentsCompanion({
    this.sha256 = const Value.absent(),
    this.mimeType = const Value.absent(),
    this.originalSizeBytes = const Value.absent(),
    this.compressedSizeBytes = const Value.absent(),
    this.compressionAlgo = const Value.absent(),
    this.compressedData = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  AttachmentsCompanion.insert({
    required String sha256,
    required String mimeType,
    required int originalSizeBytes,
    required int compressedSizeBytes,
    required String compressionAlgo,
    required Uint8List compressedData,
    required int createdAt,
    this.rowid = const Value.absent(),
  }) : sha256 = Value(sha256),
       mimeType = Value(mimeType),
       originalSizeBytes = Value(originalSizeBytes),
       compressedSizeBytes = Value(compressedSizeBytes),
       compressionAlgo = Value(compressionAlgo),
       compressedData = Value(compressedData),
       createdAt = Value(createdAt);
  static Insertable<Attachment> custom({
    Expression<String>? sha256,
    Expression<String>? mimeType,
    Expression<int>? originalSizeBytes,
    Expression<int>? compressedSizeBytes,
    Expression<String>? compressionAlgo,
    Expression<Uint8List>? compressedData,
    Expression<int>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (sha256 != null) 'sha256': sha256,
      if (mimeType != null) 'mime_type': mimeType,
      if (originalSizeBytes != null) 'original_size_bytes': originalSizeBytes,
      if (compressedSizeBytes != null)
        'compressed_size_bytes': compressedSizeBytes,
      if (compressionAlgo != null) 'compression_algo': compressionAlgo,
      if (compressedData != null) 'compressed_data': compressedData,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  AttachmentsCompanion copyWith({
    Value<String>? sha256,
    Value<String>? mimeType,
    Value<int>? originalSizeBytes,
    Value<int>? compressedSizeBytes,
    Value<String>? compressionAlgo,
    Value<Uint8List>? compressedData,
    Value<int>? createdAt,
    Value<int>? rowid,
  }) {
    return AttachmentsCompanion(
      sha256: sha256 ?? this.sha256,
      mimeType: mimeType ?? this.mimeType,
      originalSizeBytes: originalSizeBytes ?? this.originalSizeBytes,
      compressedSizeBytes: compressedSizeBytes ?? this.compressedSizeBytes,
      compressionAlgo: compressionAlgo ?? this.compressionAlgo,
      compressedData: compressedData ?? this.compressedData,
      createdAt: createdAt ?? this.createdAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (sha256.present) {
      map['sha256'] = Variable<String>(sha256.value);
    }
    if (mimeType.present) {
      map['mime_type'] = Variable<String>(mimeType.value);
    }
    if (originalSizeBytes.present) {
      map['original_size_bytes'] = Variable<int>(originalSizeBytes.value);
    }
    if (compressedSizeBytes.present) {
      map['compressed_size_bytes'] = Variable<int>(compressedSizeBytes.value);
    }
    if (compressionAlgo.present) {
      map['compression_algo'] = Variable<String>(compressionAlgo.value);
    }
    if (compressedData.present) {
      map['compressed_data'] = Variable<Uint8List>(compressedData.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AttachmentsCompanion(')
          ..write('sha256: $sha256, ')
          ..write('mimeType: $mimeType, ')
          ..write('originalSizeBytes: $originalSizeBytes, ')
          ..write('compressedSizeBytes: $compressedSizeBytes, ')
          ..write('compressionAlgo: $compressionAlgo, ')
          ..write('compressedData: $compressedData, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ReportsTable extends Reports with TableInfo<$ReportsTable, Report> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ReportsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _profileIdMeta = const VerificationMeta(
    'profileId',
  );
  @override
  late final GeneratedColumn<String> profileId = GeneratedColumn<String>(
    'profile_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL REFERENCES profiles(id) ON DELETE CASCADE',
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _reportDateMeta = const VerificationMeta(
    'reportDate',
  );
  @override
  late final GeneratedColumn<int> reportDate = GeneratedColumn<int>(
    'report_date',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sourceTypeMeta = const VerificationMeta(
    'sourceType',
  );
  @override
  late final GeneratedColumn<String> sourceType = GeneratedColumn<String>(
    'source_type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sourceNameMeta = const VerificationMeta(
    'sourceName',
  );
  @override
  late final GeneratedColumn<String> sourceName = GeneratedColumn<String>(
    'source_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _attachmentSha256Meta = const VerificationMeta(
    'attachmentSha256',
  );
  @override
  late final GeneratedColumn<String> attachmentSha256 = GeneratedColumn<String>(
    'attachment_sha256',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    $customConstraints:
        'NULL REFERENCES attachments(sha256) ON DELETE SET NULL',
  );
  static const VerificationMeta _fhirPayloadMeta = const VerificationMeta(
    'fhirPayload',
  );
  @override
  late final GeneratedColumn<Uint8List> fhirPayload =
      GeneratedColumn<Uint8List>(
        'fhir_payload',
        aliasedName,
        false,
        type: DriftSqlType.blob,
        requiredDuringInsert: true,
      );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    profileId,
    title,
    reportDate,
    sourceType,
    sourceName,
    attachmentSha256,
    fhirPayload,
    createdAt,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'reports';
  @override
  VerificationContext validateIntegrity(
    Insertable<Report> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('profile_id')) {
      context.handle(
        _profileIdMeta,
        profileId.isAcceptableOrUnknown(data['profile_id']!, _profileIdMeta),
      );
    } else if (isInserting) {
      context.missing(_profileIdMeta);
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('report_date')) {
      context.handle(
        _reportDateMeta,
        reportDate.isAcceptableOrUnknown(data['report_date']!, _reportDateMeta),
      );
    } else if (isInserting) {
      context.missing(_reportDateMeta);
    }
    if (data.containsKey('source_type')) {
      context.handle(
        _sourceTypeMeta,
        sourceType.isAcceptableOrUnknown(data['source_type']!, _sourceTypeMeta),
      );
    } else if (isInserting) {
      context.missing(_sourceTypeMeta);
    }
    if (data.containsKey('source_name')) {
      context.handle(
        _sourceNameMeta,
        sourceName.isAcceptableOrUnknown(data['source_name']!, _sourceNameMeta),
      );
    } else if (isInserting) {
      context.missing(_sourceNameMeta);
    }
    if (data.containsKey('attachment_sha256')) {
      context.handle(
        _attachmentSha256Meta,
        attachmentSha256.isAcceptableOrUnknown(
          data['attachment_sha256']!,
          _attachmentSha256Meta,
        ),
      );
    }
    if (data.containsKey('fhir_payload')) {
      context.handle(
        _fhirPayloadMeta,
        fhirPayload.isAcceptableOrUnknown(
          data['fhir_payload']!,
          _fhirPayloadMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_fhirPayloadMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  Report map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Report(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      profileId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}profile_id'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      reportDate: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}report_date'],
      )!,
      sourceType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source_type'],
      )!,
      sourceName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source_name'],
      )!,
      attachmentSha256: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}attachment_sha256'],
      ),
      fhirPayload: attachedDatabase.typeMapping.read(
        DriftSqlType.blob,
        data['${effectivePrefix}fhir_payload'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $ReportsTable createAlias(String alias) {
    return $ReportsTable(attachedDatabase, alias);
  }
}

class Report extends DataClass implements Insertable<Report> {
  final String id;
  final String profileId;
  final String title;
  final int reportDate;
  final String sourceType;
  final String sourceName;
  final String? attachmentSha256;
  final Uint8List fhirPayload;
  final int createdAt;
  final int updatedAt;
  const Report({
    required this.id,
    required this.profileId,
    required this.title,
    required this.reportDate,
    required this.sourceType,
    required this.sourceName,
    this.attachmentSha256,
    required this.fhirPayload,
    required this.createdAt,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['profile_id'] = Variable<String>(profileId);
    map['title'] = Variable<String>(title);
    map['report_date'] = Variable<int>(reportDate);
    map['source_type'] = Variable<String>(sourceType);
    map['source_name'] = Variable<String>(sourceName);
    if (!nullToAbsent || attachmentSha256 != null) {
      map['attachment_sha256'] = Variable<String>(attachmentSha256);
    }
    map['fhir_payload'] = Variable<Uint8List>(fhirPayload);
    map['created_at'] = Variable<int>(createdAt);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  ReportsCompanion toCompanion(bool nullToAbsent) {
    return ReportsCompanion(
      id: Value(id),
      profileId: Value(profileId),
      title: Value(title),
      reportDate: Value(reportDate),
      sourceType: Value(sourceType),
      sourceName: Value(sourceName),
      attachmentSha256: attachmentSha256 == null && nullToAbsent
          ? const Value.absent()
          : Value(attachmentSha256),
      fhirPayload: Value(fhirPayload),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
    );
  }

  factory Report.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Report(
      id: serializer.fromJson<String>(json['id']),
      profileId: serializer.fromJson<String>(json['profileId']),
      title: serializer.fromJson<String>(json['title']),
      reportDate: serializer.fromJson<int>(json['reportDate']),
      sourceType: serializer.fromJson<String>(json['sourceType']),
      sourceName: serializer.fromJson<String>(json['sourceName']),
      attachmentSha256: serializer.fromJson<String?>(json['attachmentSha256']),
      fhirPayload: serializer.fromJson<Uint8List>(json['fhirPayload']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'profileId': serializer.toJson<String>(profileId),
      'title': serializer.toJson<String>(title),
      'reportDate': serializer.toJson<int>(reportDate),
      'sourceType': serializer.toJson<String>(sourceType),
      'sourceName': serializer.toJson<String>(sourceName),
      'attachmentSha256': serializer.toJson<String?>(attachmentSha256),
      'fhirPayload': serializer.toJson<Uint8List>(fhirPayload),
      'createdAt': serializer.toJson<int>(createdAt),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  Report copyWith({
    String? id,
    String? profileId,
    String? title,
    int? reportDate,
    String? sourceType,
    String? sourceName,
    Value<String?> attachmentSha256 = const Value.absent(),
    Uint8List? fhirPayload,
    int? createdAt,
    int? updatedAt,
  }) => Report(
    id: id ?? this.id,
    profileId: profileId ?? this.profileId,
    title: title ?? this.title,
    reportDate: reportDate ?? this.reportDate,
    sourceType: sourceType ?? this.sourceType,
    sourceName: sourceName ?? this.sourceName,
    attachmentSha256: attachmentSha256.present
        ? attachmentSha256.value
        : this.attachmentSha256,
    fhirPayload: fhirPayload ?? this.fhirPayload,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  Report copyWithCompanion(ReportsCompanion data) {
    return Report(
      id: data.id.present ? data.id.value : this.id,
      profileId: data.profileId.present ? data.profileId.value : this.profileId,
      title: data.title.present ? data.title.value : this.title,
      reportDate: data.reportDate.present
          ? data.reportDate.value
          : this.reportDate,
      sourceType: data.sourceType.present
          ? data.sourceType.value
          : this.sourceType,
      sourceName: data.sourceName.present
          ? data.sourceName.value
          : this.sourceName,
      attachmentSha256: data.attachmentSha256.present
          ? data.attachmentSha256.value
          : this.attachmentSha256,
      fhirPayload: data.fhirPayload.present
          ? data.fhirPayload.value
          : this.fhirPayload,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Report(')
          ..write('id: $id, ')
          ..write('profileId: $profileId, ')
          ..write('title: $title, ')
          ..write('reportDate: $reportDate, ')
          ..write('sourceType: $sourceType, ')
          ..write('sourceName: $sourceName, ')
          ..write('attachmentSha256: $attachmentSha256, ')
          ..write('fhirPayload: $fhirPayload, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    profileId,
    title,
    reportDate,
    sourceType,
    sourceName,
    attachmentSha256,
    $driftBlobEquality.hash(fhirPayload),
    createdAt,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Report &&
          other.id == this.id &&
          other.profileId == this.profileId &&
          other.title == this.title &&
          other.reportDate == this.reportDate &&
          other.sourceType == this.sourceType &&
          other.sourceName == this.sourceName &&
          other.attachmentSha256 == this.attachmentSha256 &&
          $driftBlobEquality.equals(other.fhirPayload, this.fhirPayload) &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt);
}

class ReportsCompanion extends UpdateCompanion<Report> {
  final Value<String> id;
  final Value<String> profileId;
  final Value<String> title;
  final Value<int> reportDate;
  final Value<String> sourceType;
  final Value<String> sourceName;
  final Value<String?> attachmentSha256;
  final Value<Uint8List> fhirPayload;
  final Value<int> createdAt;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const ReportsCompanion({
    this.id = const Value.absent(),
    this.profileId = const Value.absent(),
    this.title = const Value.absent(),
    this.reportDate = const Value.absent(),
    this.sourceType = const Value.absent(),
    this.sourceName = const Value.absent(),
    this.attachmentSha256 = const Value.absent(),
    this.fhirPayload = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ReportsCompanion.insert({
    required String id,
    required String profileId,
    required String title,
    required int reportDate,
    required String sourceType,
    required String sourceName,
    this.attachmentSha256 = const Value.absent(),
    required Uint8List fhirPayload,
    required int createdAt,
    required int updatedAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       profileId = Value(profileId),
       title = Value(title),
       reportDate = Value(reportDate),
       sourceType = Value(sourceType),
       sourceName = Value(sourceName),
       fhirPayload = Value(fhirPayload),
       createdAt = Value(createdAt),
       updatedAt = Value(updatedAt);
  static Insertable<Report> custom({
    Expression<String>? id,
    Expression<String>? profileId,
    Expression<String>? title,
    Expression<int>? reportDate,
    Expression<String>? sourceType,
    Expression<String>? sourceName,
    Expression<String>? attachmentSha256,
    Expression<Uint8List>? fhirPayload,
    Expression<int>? createdAt,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (profileId != null) 'profile_id': profileId,
      if (title != null) 'title': title,
      if (reportDate != null) 'report_date': reportDate,
      if (sourceType != null) 'source_type': sourceType,
      if (sourceName != null) 'source_name': sourceName,
      if (attachmentSha256 != null) 'attachment_sha256': attachmentSha256,
      if (fhirPayload != null) 'fhir_payload': fhirPayload,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ReportsCompanion copyWith({
    Value<String>? id,
    Value<String>? profileId,
    Value<String>? title,
    Value<int>? reportDate,
    Value<String>? sourceType,
    Value<String>? sourceName,
    Value<String?>? attachmentSha256,
    Value<Uint8List>? fhirPayload,
    Value<int>? createdAt,
    Value<int>? updatedAt,
    Value<int>? rowid,
  }) {
    return ReportsCompanion(
      id: id ?? this.id,
      profileId: profileId ?? this.profileId,
      title: title ?? this.title,
      reportDate: reportDate ?? this.reportDate,
      sourceType: sourceType ?? this.sourceType,
      sourceName: sourceName ?? this.sourceName,
      attachmentSha256: attachmentSha256 ?? this.attachmentSha256,
      fhirPayload: fhirPayload ?? this.fhirPayload,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (profileId.present) {
      map['profile_id'] = Variable<String>(profileId.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (reportDate.present) {
      map['report_date'] = Variable<int>(reportDate.value);
    }
    if (sourceType.present) {
      map['source_type'] = Variable<String>(sourceType.value);
    }
    if (sourceName.present) {
      map['source_name'] = Variable<String>(sourceName.value);
    }
    if (attachmentSha256.present) {
      map['attachment_sha256'] = Variable<String>(attachmentSha256.value);
    }
    if (fhirPayload.present) {
      map['fhir_payload'] = Variable<Uint8List>(fhirPayload.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ReportsCompanion(')
          ..write('id: $id, ')
          ..write('profileId: $profileId, ')
          ..write('title: $title, ')
          ..write('reportDate: $reportDate, ')
          ..write('sourceType: $sourceType, ')
          ..write('sourceName: $sourceName, ')
          ..write('attachmentSha256: $attachmentSha256, ')
          ..write('fhirPayload: $fhirPayload, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ObservationsIndexTable extends ObservationsIndex
    with TableInfo<$ObservationsIndexTable, ObservationsIndexData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ObservationsIndexTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _profileIdMeta = const VerificationMeta(
    'profileId',
  );
  @override
  late final GeneratedColumn<String> profileId = GeneratedColumn<String>(
    'profile_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL REFERENCES profiles(id) ON DELETE CASCADE',
  );
  static const VerificationMeta _reportIdMeta = const VerificationMeta(
    'reportId',
  );
  @override
  late final GeneratedColumn<String> reportId = GeneratedColumn<String>(
    'report_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    $customConstraints: 'NULL REFERENCES reports(id) ON DELETE CASCADE',
  );
  static const VerificationMeta _canonicalCodeMeta = const VerificationMeta(
    'canonicalCode',
  );
  @override
  late final GeneratedColumn<String> canonicalCode = GeneratedColumn<String>(
    'canonical_code',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _displayNameMeta = const VerificationMeta(
    'displayName',
  );
  @override
  late final GeneratedColumn<String> displayName = GeneratedColumn<String>(
    'display_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _valueNumericMeta = const VerificationMeta(
    'valueNumeric',
  );
  @override
  late final GeneratedColumn<double> valueNumeric = GeneratedColumn<double>(
    'value_numeric',
    aliasedName,
    true,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _valueTextMeta = const VerificationMeta(
    'valueText',
  );
  @override
  late final GeneratedColumn<String> valueText = GeneratedColumn<String>(
    'value_text',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _unitMeta = const VerificationMeta('unit');
  @override
  late final GeneratedColumn<String> unit = GeneratedColumn<String>(
    'unit',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _originalValueMeta = const VerificationMeta(
    'originalValue',
  );
  @override
  late final GeneratedColumn<double> originalValue = GeneratedColumn<double>(
    'original_value',
    aliasedName,
    true,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _originalUnitMeta = const VerificationMeta(
    'originalUnit',
  );
  @override
  late final GeneratedColumn<String> originalUnit = GeneratedColumn<String>(
    'original_unit',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _normalizationStatusMeta =
      const VerificationMeta('normalizationStatus');
  @override
  late final GeneratedColumn<String> normalizationStatus =
      GeneratedColumn<String>(
        'normalization_status',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
        defaultValue: const Constant('normalized'),
      );
  static const VerificationMeta _refLowMeta = const VerificationMeta('refLow');
  @override
  late final GeneratedColumn<double> refLow = GeneratedColumn<double>(
    'ref_low',
    aliasedName,
    true,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _refHighMeta = const VerificationMeta(
    'refHigh',
  );
  @override
  late final GeneratedColumn<double> refHigh = GeneratedColumn<double>(
    'ref_high',
    aliasedName,
    true,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _interpretationMeta = const VerificationMeta(
    'interpretation',
  );
  @override
  late final GeneratedColumn<String> interpretation = GeneratedColumn<String>(
    'interpretation',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _specimenMeta = const VerificationMeta(
    'specimen',
  );
  @override
  late final GeneratedColumn<String> specimen = GeneratedColumn<String>(
    'specimen',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _panelNameMeta = const VerificationMeta(
    'panelName',
  );
  @override
  late final GeneratedColumn<String> panelName = GeneratedColumn<String>(
    'panel_name',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _effectiveDateMeta = const VerificationMeta(
    'effectiveDate',
  );
  @override
  late final GeneratedColumn<int> effectiveDate = GeneratedColumn<int>(
    'effective_date',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sourceTypeMeta = const VerificationMeta(
    'sourceType',
  );
  @override
  late final GeneratedColumn<String> sourceType = GeneratedColumn<String>(
    'source_type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sourceNameMeta = const VerificationMeta(
    'sourceName',
  );
  @override
  late final GeneratedColumn<String> sourceName = GeneratedColumn<String>(
    'source_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _fhirPayloadMeta = const VerificationMeta(
    'fhirPayload',
  );
  @override
  late final GeneratedColumn<Uint8List> fhirPayload =
      GeneratedColumn<Uint8List>(
        'fhir_payload',
        aliasedName,
        false,
        type: DriftSqlType.blob,
        requiredDuringInsert: true,
      );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    profileId,
    reportId,
    canonicalCode,
    displayName,
    valueNumeric,
    valueText,
    unit,
    originalValue,
    originalUnit,
    normalizationStatus,
    refLow,
    refHigh,
    interpretation,
    specimen,
    panelName,
    effectiveDate,
    sourceType,
    sourceName,
    fhirPayload,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'observations_index';
  @override
  VerificationContext validateIntegrity(
    Insertable<ObservationsIndexData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('profile_id')) {
      context.handle(
        _profileIdMeta,
        profileId.isAcceptableOrUnknown(data['profile_id']!, _profileIdMeta),
      );
    } else if (isInserting) {
      context.missing(_profileIdMeta);
    }
    if (data.containsKey('report_id')) {
      context.handle(
        _reportIdMeta,
        reportId.isAcceptableOrUnknown(data['report_id']!, _reportIdMeta),
      );
    }
    if (data.containsKey('canonical_code')) {
      context.handle(
        _canonicalCodeMeta,
        canonicalCode.isAcceptableOrUnknown(
          data['canonical_code']!,
          _canonicalCodeMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_canonicalCodeMeta);
    }
    if (data.containsKey('display_name')) {
      context.handle(
        _displayNameMeta,
        displayName.isAcceptableOrUnknown(
          data['display_name']!,
          _displayNameMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_displayNameMeta);
    }
    if (data.containsKey('value_numeric')) {
      context.handle(
        _valueNumericMeta,
        valueNumeric.isAcceptableOrUnknown(
          data['value_numeric']!,
          _valueNumericMeta,
        ),
      );
    }
    if (data.containsKey('value_text')) {
      context.handle(
        _valueTextMeta,
        valueText.isAcceptableOrUnknown(data['value_text']!, _valueTextMeta),
      );
    }
    if (data.containsKey('unit')) {
      context.handle(
        _unitMeta,
        unit.isAcceptableOrUnknown(data['unit']!, _unitMeta),
      );
    }
    if (data.containsKey('original_value')) {
      context.handle(
        _originalValueMeta,
        originalValue.isAcceptableOrUnknown(
          data['original_value']!,
          _originalValueMeta,
        ),
      );
    }
    if (data.containsKey('original_unit')) {
      context.handle(
        _originalUnitMeta,
        originalUnit.isAcceptableOrUnknown(
          data['original_unit']!,
          _originalUnitMeta,
        ),
      );
    }
    if (data.containsKey('normalization_status')) {
      context.handle(
        _normalizationStatusMeta,
        normalizationStatus.isAcceptableOrUnknown(
          data['normalization_status']!,
          _normalizationStatusMeta,
        ),
      );
    }
    if (data.containsKey('ref_low')) {
      context.handle(
        _refLowMeta,
        refLow.isAcceptableOrUnknown(data['ref_low']!, _refLowMeta),
      );
    }
    if (data.containsKey('ref_high')) {
      context.handle(
        _refHighMeta,
        refHigh.isAcceptableOrUnknown(data['ref_high']!, _refHighMeta),
      );
    }
    if (data.containsKey('interpretation')) {
      context.handle(
        _interpretationMeta,
        interpretation.isAcceptableOrUnknown(
          data['interpretation']!,
          _interpretationMeta,
        ),
      );
    }
    if (data.containsKey('specimen')) {
      context.handle(
        _specimenMeta,
        specimen.isAcceptableOrUnknown(data['specimen']!, _specimenMeta),
      );
    }
    if (data.containsKey('panel_name')) {
      context.handle(
        _panelNameMeta,
        panelName.isAcceptableOrUnknown(data['panel_name']!, _panelNameMeta),
      );
    }
    if (data.containsKey('effective_date')) {
      context.handle(
        _effectiveDateMeta,
        effectiveDate.isAcceptableOrUnknown(
          data['effective_date']!,
          _effectiveDateMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_effectiveDateMeta);
    }
    if (data.containsKey('source_type')) {
      context.handle(
        _sourceTypeMeta,
        sourceType.isAcceptableOrUnknown(data['source_type']!, _sourceTypeMeta),
      );
    } else if (isInserting) {
      context.missing(_sourceTypeMeta);
    }
    if (data.containsKey('source_name')) {
      context.handle(
        _sourceNameMeta,
        sourceName.isAcceptableOrUnknown(data['source_name']!, _sourceNameMeta),
      );
    } else if (isInserting) {
      context.missing(_sourceNameMeta);
    }
    if (data.containsKey('fhir_payload')) {
      context.handle(
        _fhirPayloadMeta,
        fhirPayload.isAcceptableOrUnknown(
          data['fhir_payload']!,
          _fhirPayloadMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_fhirPayloadMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  ObservationsIndexData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ObservationsIndexData(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      profileId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}profile_id'],
      )!,
      reportId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}report_id'],
      ),
      canonicalCode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}canonical_code'],
      )!,
      displayName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}display_name'],
      )!,
      valueNumeric: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}value_numeric'],
      ),
      valueText: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}value_text'],
      ),
      unit: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}unit'],
      ),
      originalValue: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}original_value'],
      ),
      originalUnit: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}original_unit'],
      ),
      normalizationStatus: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}normalization_status'],
      )!,
      refLow: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}ref_low'],
      ),
      refHigh: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}ref_high'],
      ),
      interpretation: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}interpretation'],
      ),
      specimen: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}specimen'],
      ),
      panelName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}panel_name'],
      ),
      effectiveDate: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}effective_date'],
      )!,
      sourceType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source_type'],
      )!,
      sourceName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source_name'],
      )!,
      fhirPayload: attachedDatabase.typeMapping.read(
        DriftSqlType.blob,
        data['${effectivePrefix}fhir_payload'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $ObservationsIndexTable createAlias(String alias) {
    return $ObservationsIndexTable(attachedDatabase, alias);
  }
}

class ObservationsIndexData extends DataClass
    implements Insertable<ObservationsIndexData> {
  final String id;
  final String profileId;
  final String? reportId;
  final String canonicalCode;
  final String displayName;
  final double? valueNumeric;
  final String? valueText;
  final String? unit;
  final double? originalValue;
  final String? originalUnit;
  final String normalizationStatus;
  final double? refLow;
  final double? refHigh;
  final String? interpretation;
  final String? specimen;
  final String? panelName;
  final int effectiveDate;
  final String sourceType;
  final String sourceName;
  final Uint8List fhirPayload;
  final int createdAt;
  const ObservationsIndexData({
    required this.id,
    required this.profileId,
    this.reportId,
    required this.canonicalCode,
    required this.displayName,
    this.valueNumeric,
    this.valueText,
    this.unit,
    this.originalValue,
    this.originalUnit,
    required this.normalizationStatus,
    this.refLow,
    this.refHigh,
    this.interpretation,
    this.specimen,
    this.panelName,
    required this.effectiveDate,
    required this.sourceType,
    required this.sourceName,
    required this.fhirPayload,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['profile_id'] = Variable<String>(profileId);
    if (!nullToAbsent || reportId != null) {
      map['report_id'] = Variable<String>(reportId);
    }
    map['canonical_code'] = Variable<String>(canonicalCode);
    map['display_name'] = Variable<String>(displayName);
    if (!nullToAbsent || valueNumeric != null) {
      map['value_numeric'] = Variable<double>(valueNumeric);
    }
    if (!nullToAbsent || valueText != null) {
      map['value_text'] = Variable<String>(valueText);
    }
    if (!nullToAbsent || unit != null) {
      map['unit'] = Variable<String>(unit);
    }
    if (!nullToAbsent || originalValue != null) {
      map['original_value'] = Variable<double>(originalValue);
    }
    if (!nullToAbsent || originalUnit != null) {
      map['original_unit'] = Variable<String>(originalUnit);
    }
    map['normalization_status'] = Variable<String>(normalizationStatus);
    if (!nullToAbsent || refLow != null) {
      map['ref_low'] = Variable<double>(refLow);
    }
    if (!nullToAbsent || refHigh != null) {
      map['ref_high'] = Variable<double>(refHigh);
    }
    if (!nullToAbsent || interpretation != null) {
      map['interpretation'] = Variable<String>(interpretation);
    }
    if (!nullToAbsent || specimen != null) {
      map['specimen'] = Variable<String>(specimen);
    }
    if (!nullToAbsent || panelName != null) {
      map['panel_name'] = Variable<String>(panelName);
    }
    map['effective_date'] = Variable<int>(effectiveDate);
    map['source_type'] = Variable<String>(sourceType);
    map['source_name'] = Variable<String>(sourceName);
    map['fhir_payload'] = Variable<Uint8List>(fhirPayload);
    map['created_at'] = Variable<int>(createdAt);
    return map;
  }

  ObservationsIndexCompanion toCompanion(bool nullToAbsent) {
    return ObservationsIndexCompanion(
      id: Value(id),
      profileId: Value(profileId),
      reportId: reportId == null && nullToAbsent
          ? const Value.absent()
          : Value(reportId),
      canonicalCode: Value(canonicalCode),
      displayName: Value(displayName),
      valueNumeric: valueNumeric == null && nullToAbsent
          ? const Value.absent()
          : Value(valueNumeric),
      valueText: valueText == null && nullToAbsent
          ? const Value.absent()
          : Value(valueText),
      unit: unit == null && nullToAbsent ? const Value.absent() : Value(unit),
      originalValue: originalValue == null && nullToAbsent
          ? const Value.absent()
          : Value(originalValue),
      originalUnit: originalUnit == null && nullToAbsent
          ? const Value.absent()
          : Value(originalUnit),
      normalizationStatus: Value(normalizationStatus),
      refLow: refLow == null && nullToAbsent
          ? const Value.absent()
          : Value(refLow),
      refHigh: refHigh == null && nullToAbsent
          ? const Value.absent()
          : Value(refHigh),
      interpretation: interpretation == null && nullToAbsent
          ? const Value.absent()
          : Value(interpretation),
      specimen: specimen == null && nullToAbsent
          ? const Value.absent()
          : Value(specimen),
      panelName: panelName == null && nullToAbsent
          ? const Value.absent()
          : Value(panelName),
      effectiveDate: Value(effectiveDate),
      sourceType: Value(sourceType),
      sourceName: Value(sourceName),
      fhirPayload: Value(fhirPayload),
      createdAt: Value(createdAt),
    );
  }

  factory ObservationsIndexData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ObservationsIndexData(
      id: serializer.fromJson<String>(json['id']),
      profileId: serializer.fromJson<String>(json['profileId']),
      reportId: serializer.fromJson<String?>(json['reportId']),
      canonicalCode: serializer.fromJson<String>(json['canonicalCode']),
      displayName: serializer.fromJson<String>(json['displayName']),
      valueNumeric: serializer.fromJson<double?>(json['valueNumeric']),
      valueText: serializer.fromJson<String?>(json['valueText']),
      unit: serializer.fromJson<String?>(json['unit']),
      originalValue: serializer.fromJson<double?>(json['originalValue']),
      originalUnit: serializer.fromJson<String?>(json['originalUnit']),
      normalizationStatus: serializer.fromJson<String>(
        json['normalizationStatus'],
      ),
      refLow: serializer.fromJson<double?>(json['refLow']),
      refHigh: serializer.fromJson<double?>(json['refHigh']),
      interpretation: serializer.fromJson<String?>(json['interpretation']),
      specimen: serializer.fromJson<String?>(json['specimen']),
      panelName: serializer.fromJson<String?>(json['panelName']),
      effectiveDate: serializer.fromJson<int>(json['effectiveDate']),
      sourceType: serializer.fromJson<String>(json['sourceType']),
      sourceName: serializer.fromJson<String>(json['sourceName']),
      fhirPayload: serializer.fromJson<Uint8List>(json['fhirPayload']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'profileId': serializer.toJson<String>(profileId),
      'reportId': serializer.toJson<String?>(reportId),
      'canonicalCode': serializer.toJson<String>(canonicalCode),
      'displayName': serializer.toJson<String>(displayName),
      'valueNumeric': serializer.toJson<double?>(valueNumeric),
      'valueText': serializer.toJson<String?>(valueText),
      'unit': serializer.toJson<String?>(unit),
      'originalValue': serializer.toJson<double?>(originalValue),
      'originalUnit': serializer.toJson<String?>(originalUnit),
      'normalizationStatus': serializer.toJson<String>(normalizationStatus),
      'refLow': serializer.toJson<double?>(refLow),
      'refHigh': serializer.toJson<double?>(refHigh),
      'interpretation': serializer.toJson<String?>(interpretation),
      'specimen': serializer.toJson<String?>(specimen),
      'panelName': serializer.toJson<String?>(panelName),
      'effectiveDate': serializer.toJson<int>(effectiveDate),
      'sourceType': serializer.toJson<String>(sourceType),
      'sourceName': serializer.toJson<String>(sourceName),
      'fhirPayload': serializer.toJson<Uint8List>(fhirPayload),
      'createdAt': serializer.toJson<int>(createdAt),
    };
  }

  ObservationsIndexData copyWith({
    String? id,
    String? profileId,
    Value<String?> reportId = const Value.absent(),
    String? canonicalCode,
    String? displayName,
    Value<double?> valueNumeric = const Value.absent(),
    Value<String?> valueText = const Value.absent(),
    Value<String?> unit = const Value.absent(),
    Value<double?> originalValue = const Value.absent(),
    Value<String?> originalUnit = const Value.absent(),
    String? normalizationStatus,
    Value<double?> refLow = const Value.absent(),
    Value<double?> refHigh = const Value.absent(),
    Value<String?> interpretation = const Value.absent(),
    Value<String?> specimen = const Value.absent(),
    Value<String?> panelName = const Value.absent(),
    int? effectiveDate,
    String? sourceType,
    String? sourceName,
    Uint8List? fhirPayload,
    int? createdAt,
  }) => ObservationsIndexData(
    id: id ?? this.id,
    profileId: profileId ?? this.profileId,
    reportId: reportId.present ? reportId.value : this.reportId,
    canonicalCode: canonicalCode ?? this.canonicalCode,
    displayName: displayName ?? this.displayName,
    valueNumeric: valueNumeric.present ? valueNumeric.value : this.valueNumeric,
    valueText: valueText.present ? valueText.value : this.valueText,
    unit: unit.present ? unit.value : this.unit,
    originalValue: originalValue.present
        ? originalValue.value
        : this.originalValue,
    originalUnit: originalUnit.present ? originalUnit.value : this.originalUnit,
    normalizationStatus: normalizationStatus ?? this.normalizationStatus,
    refLow: refLow.present ? refLow.value : this.refLow,
    refHigh: refHigh.present ? refHigh.value : this.refHigh,
    interpretation: interpretation.present
        ? interpretation.value
        : this.interpretation,
    specimen: specimen.present ? specimen.value : this.specimen,
    panelName: panelName.present ? panelName.value : this.panelName,
    effectiveDate: effectiveDate ?? this.effectiveDate,
    sourceType: sourceType ?? this.sourceType,
    sourceName: sourceName ?? this.sourceName,
    fhirPayload: fhirPayload ?? this.fhirPayload,
    createdAt: createdAt ?? this.createdAt,
  );
  ObservationsIndexData copyWithCompanion(ObservationsIndexCompanion data) {
    return ObservationsIndexData(
      id: data.id.present ? data.id.value : this.id,
      profileId: data.profileId.present ? data.profileId.value : this.profileId,
      reportId: data.reportId.present ? data.reportId.value : this.reportId,
      canonicalCode: data.canonicalCode.present
          ? data.canonicalCode.value
          : this.canonicalCode,
      displayName: data.displayName.present
          ? data.displayName.value
          : this.displayName,
      valueNumeric: data.valueNumeric.present
          ? data.valueNumeric.value
          : this.valueNumeric,
      valueText: data.valueText.present ? data.valueText.value : this.valueText,
      unit: data.unit.present ? data.unit.value : this.unit,
      originalValue: data.originalValue.present
          ? data.originalValue.value
          : this.originalValue,
      originalUnit: data.originalUnit.present
          ? data.originalUnit.value
          : this.originalUnit,
      normalizationStatus: data.normalizationStatus.present
          ? data.normalizationStatus.value
          : this.normalizationStatus,
      refLow: data.refLow.present ? data.refLow.value : this.refLow,
      refHigh: data.refHigh.present ? data.refHigh.value : this.refHigh,
      interpretation: data.interpretation.present
          ? data.interpretation.value
          : this.interpretation,
      specimen: data.specimen.present ? data.specimen.value : this.specimen,
      panelName: data.panelName.present ? data.panelName.value : this.panelName,
      effectiveDate: data.effectiveDate.present
          ? data.effectiveDate.value
          : this.effectiveDate,
      sourceType: data.sourceType.present
          ? data.sourceType.value
          : this.sourceType,
      sourceName: data.sourceName.present
          ? data.sourceName.value
          : this.sourceName,
      fhirPayload: data.fhirPayload.present
          ? data.fhirPayload.value
          : this.fhirPayload,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ObservationsIndexData(')
          ..write('id: $id, ')
          ..write('profileId: $profileId, ')
          ..write('reportId: $reportId, ')
          ..write('canonicalCode: $canonicalCode, ')
          ..write('displayName: $displayName, ')
          ..write('valueNumeric: $valueNumeric, ')
          ..write('valueText: $valueText, ')
          ..write('unit: $unit, ')
          ..write('originalValue: $originalValue, ')
          ..write('originalUnit: $originalUnit, ')
          ..write('normalizationStatus: $normalizationStatus, ')
          ..write('refLow: $refLow, ')
          ..write('refHigh: $refHigh, ')
          ..write('interpretation: $interpretation, ')
          ..write('specimen: $specimen, ')
          ..write('panelName: $panelName, ')
          ..write('effectiveDate: $effectiveDate, ')
          ..write('sourceType: $sourceType, ')
          ..write('sourceName: $sourceName, ')
          ..write('fhirPayload: $fhirPayload, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hashAll([
    id,
    profileId,
    reportId,
    canonicalCode,
    displayName,
    valueNumeric,
    valueText,
    unit,
    originalValue,
    originalUnit,
    normalizationStatus,
    refLow,
    refHigh,
    interpretation,
    specimen,
    panelName,
    effectiveDate,
    sourceType,
    sourceName,
    $driftBlobEquality.hash(fhirPayload),
    createdAt,
  ]);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ObservationsIndexData &&
          other.id == this.id &&
          other.profileId == this.profileId &&
          other.reportId == this.reportId &&
          other.canonicalCode == this.canonicalCode &&
          other.displayName == this.displayName &&
          other.valueNumeric == this.valueNumeric &&
          other.valueText == this.valueText &&
          other.unit == this.unit &&
          other.originalValue == this.originalValue &&
          other.originalUnit == this.originalUnit &&
          other.normalizationStatus == this.normalizationStatus &&
          other.refLow == this.refLow &&
          other.refHigh == this.refHigh &&
          other.interpretation == this.interpretation &&
          other.specimen == this.specimen &&
          other.panelName == this.panelName &&
          other.effectiveDate == this.effectiveDate &&
          other.sourceType == this.sourceType &&
          other.sourceName == this.sourceName &&
          $driftBlobEquality.equals(other.fhirPayload, this.fhirPayload) &&
          other.createdAt == this.createdAt);
}

class ObservationsIndexCompanion
    extends UpdateCompanion<ObservationsIndexData> {
  final Value<String> id;
  final Value<String> profileId;
  final Value<String?> reportId;
  final Value<String> canonicalCode;
  final Value<String> displayName;
  final Value<double?> valueNumeric;
  final Value<String?> valueText;
  final Value<String?> unit;
  final Value<double?> originalValue;
  final Value<String?> originalUnit;
  final Value<String> normalizationStatus;
  final Value<double?> refLow;
  final Value<double?> refHigh;
  final Value<String?> interpretation;
  final Value<String?> specimen;
  final Value<String?> panelName;
  final Value<int> effectiveDate;
  final Value<String> sourceType;
  final Value<String> sourceName;
  final Value<Uint8List> fhirPayload;
  final Value<int> createdAt;
  final Value<int> rowid;
  const ObservationsIndexCompanion({
    this.id = const Value.absent(),
    this.profileId = const Value.absent(),
    this.reportId = const Value.absent(),
    this.canonicalCode = const Value.absent(),
    this.displayName = const Value.absent(),
    this.valueNumeric = const Value.absent(),
    this.valueText = const Value.absent(),
    this.unit = const Value.absent(),
    this.originalValue = const Value.absent(),
    this.originalUnit = const Value.absent(),
    this.normalizationStatus = const Value.absent(),
    this.refLow = const Value.absent(),
    this.refHigh = const Value.absent(),
    this.interpretation = const Value.absent(),
    this.specimen = const Value.absent(),
    this.panelName = const Value.absent(),
    this.effectiveDate = const Value.absent(),
    this.sourceType = const Value.absent(),
    this.sourceName = const Value.absent(),
    this.fhirPayload = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ObservationsIndexCompanion.insert({
    required String id,
    required String profileId,
    this.reportId = const Value.absent(),
    required String canonicalCode,
    required String displayName,
    this.valueNumeric = const Value.absent(),
    this.valueText = const Value.absent(),
    this.unit = const Value.absent(),
    this.originalValue = const Value.absent(),
    this.originalUnit = const Value.absent(),
    this.normalizationStatus = const Value.absent(),
    this.refLow = const Value.absent(),
    this.refHigh = const Value.absent(),
    this.interpretation = const Value.absent(),
    this.specimen = const Value.absent(),
    this.panelName = const Value.absent(),
    required int effectiveDate,
    required String sourceType,
    required String sourceName,
    required Uint8List fhirPayload,
    required int createdAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       profileId = Value(profileId),
       canonicalCode = Value(canonicalCode),
       displayName = Value(displayName),
       effectiveDate = Value(effectiveDate),
       sourceType = Value(sourceType),
       sourceName = Value(sourceName),
       fhirPayload = Value(fhirPayload),
       createdAt = Value(createdAt);
  static Insertable<ObservationsIndexData> custom({
    Expression<String>? id,
    Expression<String>? profileId,
    Expression<String>? reportId,
    Expression<String>? canonicalCode,
    Expression<String>? displayName,
    Expression<double>? valueNumeric,
    Expression<String>? valueText,
    Expression<String>? unit,
    Expression<double>? originalValue,
    Expression<String>? originalUnit,
    Expression<String>? normalizationStatus,
    Expression<double>? refLow,
    Expression<double>? refHigh,
    Expression<String>? interpretation,
    Expression<String>? specimen,
    Expression<String>? panelName,
    Expression<int>? effectiveDate,
    Expression<String>? sourceType,
    Expression<String>? sourceName,
    Expression<Uint8List>? fhirPayload,
    Expression<int>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (profileId != null) 'profile_id': profileId,
      if (reportId != null) 'report_id': reportId,
      if (canonicalCode != null) 'canonical_code': canonicalCode,
      if (displayName != null) 'display_name': displayName,
      if (valueNumeric != null) 'value_numeric': valueNumeric,
      if (valueText != null) 'value_text': valueText,
      if (unit != null) 'unit': unit,
      if (originalValue != null) 'original_value': originalValue,
      if (originalUnit != null) 'original_unit': originalUnit,
      if (normalizationStatus != null)
        'normalization_status': normalizationStatus,
      if (refLow != null) 'ref_low': refLow,
      if (refHigh != null) 'ref_high': refHigh,
      if (interpretation != null) 'interpretation': interpretation,
      if (specimen != null) 'specimen': specimen,
      if (panelName != null) 'panel_name': panelName,
      if (effectiveDate != null) 'effective_date': effectiveDate,
      if (sourceType != null) 'source_type': sourceType,
      if (sourceName != null) 'source_name': sourceName,
      if (fhirPayload != null) 'fhir_payload': fhirPayload,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ObservationsIndexCompanion copyWith({
    Value<String>? id,
    Value<String>? profileId,
    Value<String?>? reportId,
    Value<String>? canonicalCode,
    Value<String>? displayName,
    Value<double?>? valueNumeric,
    Value<String?>? valueText,
    Value<String?>? unit,
    Value<double?>? originalValue,
    Value<String?>? originalUnit,
    Value<String>? normalizationStatus,
    Value<double?>? refLow,
    Value<double?>? refHigh,
    Value<String?>? interpretation,
    Value<String?>? specimen,
    Value<String?>? panelName,
    Value<int>? effectiveDate,
    Value<String>? sourceType,
    Value<String>? sourceName,
    Value<Uint8List>? fhirPayload,
    Value<int>? createdAt,
    Value<int>? rowid,
  }) {
    return ObservationsIndexCompanion(
      id: id ?? this.id,
      profileId: profileId ?? this.profileId,
      reportId: reportId ?? this.reportId,
      canonicalCode: canonicalCode ?? this.canonicalCode,
      displayName: displayName ?? this.displayName,
      valueNumeric: valueNumeric ?? this.valueNumeric,
      valueText: valueText ?? this.valueText,
      unit: unit ?? this.unit,
      originalValue: originalValue ?? this.originalValue,
      originalUnit: originalUnit ?? this.originalUnit,
      normalizationStatus: normalizationStatus ?? this.normalizationStatus,
      refLow: refLow ?? this.refLow,
      refHigh: refHigh ?? this.refHigh,
      interpretation: interpretation ?? this.interpretation,
      specimen: specimen ?? this.specimen,
      panelName: panelName ?? this.panelName,
      effectiveDate: effectiveDate ?? this.effectiveDate,
      sourceType: sourceType ?? this.sourceType,
      sourceName: sourceName ?? this.sourceName,
      fhirPayload: fhirPayload ?? this.fhirPayload,
      createdAt: createdAt ?? this.createdAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (profileId.present) {
      map['profile_id'] = Variable<String>(profileId.value);
    }
    if (reportId.present) {
      map['report_id'] = Variable<String>(reportId.value);
    }
    if (canonicalCode.present) {
      map['canonical_code'] = Variable<String>(canonicalCode.value);
    }
    if (displayName.present) {
      map['display_name'] = Variable<String>(displayName.value);
    }
    if (valueNumeric.present) {
      map['value_numeric'] = Variable<double>(valueNumeric.value);
    }
    if (valueText.present) {
      map['value_text'] = Variable<String>(valueText.value);
    }
    if (unit.present) {
      map['unit'] = Variable<String>(unit.value);
    }
    if (originalValue.present) {
      map['original_value'] = Variable<double>(originalValue.value);
    }
    if (originalUnit.present) {
      map['original_unit'] = Variable<String>(originalUnit.value);
    }
    if (normalizationStatus.present) {
      map['normalization_status'] = Variable<String>(normalizationStatus.value);
    }
    if (refLow.present) {
      map['ref_low'] = Variable<double>(refLow.value);
    }
    if (refHigh.present) {
      map['ref_high'] = Variable<double>(refHigh.value);
    }
    if (interpretation.present) {
      map['interpretation'] = Variable<String>(interpretation.value);
    }
    if (specimen.present) {
      map['specimen'] = Variable<String>(specimen.value);
    }
    if (panelName.present) {
      map['panel_name'] = Variable<String>(panelName.value);
    }
    if (effectiveDate.present) {
      map['effective_date'] = Variable<int>(effectiveDate.value);
    }
    if (sourceType.present) {
      map['source_type'] = Variable<String>(sourceType.value);
    }
    if (sourceName.present) {
      map['source_name'] = Variable<String>(sourceName.value);
    }
    if (fhirPayload.present) {
      map['fhir_payload'] = Variable<Uint8List>(fhirPayload.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ObservationsIndexCompanion(')
          ..write('id: $id, ')
          ..write('profileId: $profileId, ')
          ..write('reportId: $reportId, ')
          ..write('canonicalCode: $canonicalCode, ')
          ..write('displayName: $displayName, ')
          ..write('valueNumeric: $valueNumeric, ')
          ..write('valueText: $valueText, ')
          ..write('unit: $unit, ')
          ..write('originalValue: $originalValue, ')
          ..write('originalUnit: $originalUnit, ')
          ..write('normalizationStatus: $normalizationStatus, ')
          ..write('refLow: $refLow, ')
          ..write('refHigh: $refHigh, ')
          ..write('interpretation: $interpretation, ')
          ..write('specimen: $specimen, ')
          ..write('panelName: $panelName, ')
          ..write('effectiveDate: $effectiveDate, ')
          ..write('sourceType: $sourceType, ')
          ..write('sourceName: $sourceName, ')
          ..write('fhirPayload: $fhirPayload, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $LayoutTemplatesTable extends LayoutTemplates
    with TableInfo<$LayoutTemplatesTable, LayoutTemplate> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $LayoutTemplatesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _vendorNameMeta = const VerificationMeta(
    'vendorName',
  );
  @override
  late final GeneratedColumn<String> vendorName = GeneratedColumn<String>(
    'vendor_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _layoutHashMeta = const VerificationMeta(
    'layoutHash',
  );
  @override
  late final GeneratedColumn<String> layoutHash = GeneratedColumn<String>(
    'layout_hash',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
  );
  static const VerificationMeta _templatePayloadMeta = const VerificationMeta(
    'templatePayload',
  );
  @override
  late final GeneratedColumn<Uint8List> templatePayload =
      GeneratedColumn<Uint8List>(
        'template_payload',
        aliasedName,
        false,
        type: DriftSqlType.blob,
        requiredDuringInsert: true,
      );
  static const VerificationMeta _confirmedCountMeta = const VerificationMeta(
    'confirmedCount',
  );
  @override
  late final GeneratedColumn<int> confirmedCount = GeneratedColumn<int>(
    'confirmed_count',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(1),
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    vendorName,
    layoutHash,
    templatePayload,
    confirmedCount,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'layout_templates';
  @override
  VerificationContext validateIntegrity(
    Insertable<LayoutTemplate> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('vendor_name')) {
      context.handle(
        _vendorNameMeta,
        vendorName.isAcceptableOrUnknown(data['vendor_name']!, _vendorNameMeta),
      );
    } else if (isInserting) {
      context.missing(_vendorNameMeta);
    }
    if (data.containsKey('layout_hash')) {
      context.handle(
        _layoutHashMeta,
        layoutHash.isAcceptableOrUnknown(data['layout_hash']!, _layoutHashMeta),
      );
    } else if (isInserting) {
      context.missing(_layoutHashMeta);
    }
    if (data.containsKey('template_payload')) {
      context.handle(
        _templatePayloadMeta,
        templatePayload.isAcceptableOrUnknown(
          data['template_payload']!,
          _templatePayloadMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_templatePayloadMeta);
    }
    if (data.containsKey('confirmed_count')) {
      context.handle(
        _confirmedCountMeta,
        confirmedCount.isAcceptableOrUnknown(
          data['confirmed_count']!,
          _confirmedCountMeta,
        ),
      );
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  LayoutTemplate map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return LayoutTemplate(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      vendorName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}vendor_name'],
      )!,
      layoutHash: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}layout_hash'],
      )!,
      templatePayload: attachedDatabase.typeMapping.read(
        DriftSqlType.blob,
        data['${effectivePrefix}template_payload'],
      )!,
      confirmedCount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}confirmed_count'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $LayoutTemplatesTable createAlias(String alias) {
    return $LayoutTemplatesTable(attachedDatabase, alias);
  }
}

class LayoutTemplate extends DataClass implements Insertable<LayoutTemplate> {
  final String id;
  final String vendorName;
  final String layoutHash;
  final Uint8List templatePayload;
  final int confirmedCount;
  final int updatedAt;
  const LayoutTemplate({
    required this.id,
    required this.vendorName,
    required this.layoutHash,
    required this.templatePayload,
    required this.confirmedCount,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['vendor_name'] = Variable<String>(vendorName);
    map['layout_hash'] = Variable<String>(layoutHash);
    map['template_payload'] = Variable<Uint8List>(templatePayload);
    map['confirmed_count'] = Variable<int>(confirmedCount);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  LayoutTemplatesCompanion toCompanion(bool nullToAbsent) {
    return LayoutTemplatesCompanion(
      id: Value(id),
      vendorName: Value(vendorName),
      layoutHash: Value(layoutHash),
      templatePayload: Value(templatePayload),
      confirmedCount: Value(confirmedCount),
      updatedAt: Value(updatedAt),
    );
  }

  factory LayoutTemplate.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return LayoutTemplate(
      id: serializer.fromJson<String>(json['id']),
      vendorName: serializer.fromJson<String>(json['vendorName']),
      layoutHash: serializer.fromJson<String>(json['layoutHash']),
      templatePayload: serializer.fromJson<Uint8List>(json['templatePayload']),
      confirmedCount: serializer.fromJson<int>(json['confirmedCount']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'vendorName': serializer.toJson<String>(vendorName),
      'layoutHash': serializer.toJson<String>(layoutHash),
      'templatePayload': serializer.toJson<Uint8List>(templatePayload),
      'confirmedCount': serializer.toJson<int>(confirmedCount),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  LayoutTemplate copyWith({
    String? id,
    String? vendorName,
    String? layoutHash,
    Uint8List? templatePayload,
    int? confirmedCount,
    int? updatedAt,
  }) => LayoutTemplate(
    id: id ?? this.id,
    vendorName: vendorName ?? this.vendorName,
    layoutHash: layoutHash ?? this.layoutHash,
    templatePayload: templatePayload ?? this.templatePayload,
    confirmedCount: confirmedCount ?? this.confirmedCount,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  LayoutTemplate copyWithCompanion(LayoutTemplatesCompanion data) {
    return LayoutTemplate(
      id: data.id.present ? data.id.value : this.id,
      vendorName: data.vendorName.present
          ? data.vendorName.value
          : this.vendorName,
      layoutHash: data.layoutHash.present
          ? data.layoutHash.value
          : this.layoutHash,
      templatePayload: data.templatePayload.present
          ? data.templatePayload.value
          : this.templatePayload,
      confirmedCount: data.confirmedCount.present
          ? data.confirmedCount.value
          : this.confirmedCount,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('LayoutTemplate(')
          ..write('id: $id, ')
          ..write('vendorName: $vendorName, ')
          ..write('layoutHash: $layoutHash, ')
          ..write('templatePayload: $templatePayload, ')
          ..write('confirmedCount: $confirmedCount, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    vendorName,
    layoutHash,
    $driftBlobEquality.hash(templatePayload),
    confirmedCount,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LayoutTemplate &&
          other.id == this.id &&
          other.vendorName == this.vendorName &&
          other.layoutHash == this.layoutHash &&
          $driftBlobEquality.equals(
            other.templatePayload,
            this.templatePayload,
          ) &&
          other.confirmedCount == this.confirmedCount &&
          other.updatedAt == this.updatedAt);
}

class LayoutTemplatesCompanion extends UpdateCompanion<LayoutTemplate> {
  final Value<String> id;
  final Value<String> vendorName;
  final Value<String> layoutHash;
  final Value<Uint8List> templatePayload;
  final Value<int> confirmedCount;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const LayoutTemplatesCompanion({
    this.id = const Value.absent(),
    this.vendorName = const Value.absent(),
    this.layoutHash = const Value.absent(),
    this.templatePayload = const Value.absent(),
    this.confirmedCount = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  LayoutTemplatesCompanion.insert({
    required String id,
    required String vendorName,
    required String layoutHash,
    required Uint8List templatePayload,
    this.confirmedCount = const Value.absent(),
    required int updatedAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       vendorName = Value(vendorName),
       layoutHash = Value(layoutHash),
       templatePayload = Value(templatePayload),
       updatedAt = Value(updatedAt);
  static Insertable<LayoutTemplate> custom({
    Expression<String>? id,
    Expression<String>? vendorName,
    Expression<String>? layoutHash,
    Expression<Uint8List>? templatePayload,
    Expression<int>? confirmedCount,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (vendorName != null) 'vendor_name': vendorName,
      if (layoutHash != null) 'layout_hash': layoutHash,
      if (templatePayload != null) 'template_payload': templatePayload,
      if (confirmedCount != null) 'confirmed_count': confirmedCount,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  LayoutTemplatesCompanion copyWith({
    Value<String>? id,
    Value<String>? vendorName,
    Value<String>? layoutHash,
    Value<Uint8List>? templatePayload,
    Value<int>? confirmedCount,
    Value<int>? updatedAt,
    Value<int>? rowid,
  }) {
    return LayoutTemplatesCompanion(
      id: id ?? this.id,
      vendorName: vendorName ?? this.vendorName,
      layoutHash: layoutHash ?? this.layoutHash,
      templatePayload: templatePayload ?? this.templatePayload,
      confirmedCount: confirmedCount ?? this.confirmedCount,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (vendorName.present) {
      map['vendor_name'] = Variable<String>(vendorName.value);
    }
    if (layoutHash.present) {
      map['layout_hash'] = Variable<String>(layoutHash.value);
    }
    if (templatePayload.present) {
      map['template_payload'] = Variable<Uint8List>(templatePayload.value);
    }
    if (confirmedCount.present) {
      map['confirmed_count'] = Variable<int>(confirmedCount.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('LayoutTemplatesCompanion(')
          ..write('id: $id, ')
          ..write('vendorName: $vendorName, ')
          ..write('layoutHash: $layoutHash, ')
          ..write('templatePayload: $templatePayload, ')
          ..write('confirmedCount: $confirmedCount, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SyncStateTable extends SyncState
    with TableInfo<$SyncStateTable, SyncStateData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SyncStateTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _keyMeta = const VerificationMeta('key');
  @override
  late final GeneratedColumn<String> key = GeneratedColumn<String>(
    'key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _valueMeta = const VerificationMeta('value');
  @override
  late final GeneratedColumn<String> value = GeneratedColumn<String>(
    'value',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [key, value, updatedAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'sync_state';
  @override
  VerificationContext validateIntegrity(
    Insertable<SyncStateData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('key')) {
      context.handle(
        _keyMeta,
        key.isAcceptableOrUnknown(data['key']!, _keyMeta),
      );
    } else if (isInserting) {
      context.missing(_keyMeta);
    }
    if (data.containsKey('value')) {
      context.handle(
        _valueMeta,
        value.isAcceptableOrUnknown(data['value']!, _valueMeta),
      );
    } else if (isInserting) {
      context.missing(_valueMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {key};
  @override
  SyncStateData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SyncStateData(
      key: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}key'],
      )!,
      value: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}value'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $SyncStateTable createAlias(String alias) {
    return $SyncStateTable(attachedDatabase, alias);
  }
}

class SyncStateData extends DataClass implements Insertable<SyncStateData> {
  final String key;
  final String value;
  final int updatedAt;
  const SyncStateData({
    required this.key,
    required this.value,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['key'] = Variable<String>(key);
    map['value'] = Variable<String>(value);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  SyncStateCompanion toCompanion(bool nullToAbsent) {
    return SyncStateCompanion(
      key: Value(key),
      value: Value(value),
      updatedAt: Value(updatedAt),
    );
  }

  factory SyncStateData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SyncStateData(
      key: serializer.fromJson<String>(json['key']),
      value: serializer.fromJson<String>(json['value']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'key': serializer.toJson<String>(key),
      'value': serializer.toJson<String>(value),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  SyncStateData copyWith({String? key, String? value, int? updatedAt}) =>
      SyncStateData(
        key: key ?? this.key,
        value: value ?? this.value,
        updatedAt: updatedAt ?? this.updatedAt,
      );
  SyncStateData copyWithCompanion(SyncStateCompanion data) {
    return SyncStateData(
      key: data.key.present ? data.key.value : this.key,
      value: data.value.present ? data.value.value : this.value,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SyncStateData(')
          ..write('key: $key, ')
          ..write('value: $value, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(key, value, updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SyncStateData &&
          other.key == this.key &&
          other.value == this.value &&
          other.updatedAt == this.updatedAt);
}

class SyncStateCompanion extends UpdateCompanion<SyncStateData> {
  final Value<String> key;
  final Value<String> value;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const SyncStateCompanion({
    this.key = const Value.absent(),
    this.value = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SyncStateCompanion.insert({
    required String key,
    required String value,
    required int updatedAt,
    this.rowid = const Value.absent(),
  }) : key = Value(key),
       value = Value(value),
       updatedAt = Value(updatedAt);
  static Insertable<SyncStateData> custom({
    Expression<String>? key,
    Expression<String>? value,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (key != null) 'key': key,
      if (value != null) 'value': value,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SyncStateCompanion copyWith({
    Value<String>? key,
    Value<String>? value,
    Value<int>? updatedAt,
    Value<int>? rowid,
  }) {
    return SyncStateCompanion(
      key: key ?? this.key,
      value: value ?? this.value,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (key.present) {
      map['key'] = Variable<String>(key.value);
    }
    if (value.present) {
      map['value'] = Variable<String>(value.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SyncStateCompanion(')
          ..write('key: $key, ')
          ..write('value: $value, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $MetricMatchRulesTable extends MetricMatchRules
    with TableInfo<$MetricMatchRulesTable, MetricMatchRule> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $MetricMatchRulesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _normalizedLabelMeta = const VerificationMeta(
    'normalizedLabel',
  );
  @override
  late final GeneratedColumn<String> normalizedLabel = GeneratedColumn<String>(
    'normalized_label',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _printedLabelMeta = const VerificationMeta(
    'printedLabel',
  );
  @override
  late final GeneratedColumn<String> printedLabel = GeneratedColumn<String>(
    'printed_label',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _specimenMeta = const VerificationMeta(
    'specimen',
  );
  @override
  late final GeneratedColumn<String> specimen = GeneratedColumn<String>(
    'specimen',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _targetCodeMeta = const VerificationMeta(
    'targetCode',
  );
  @override
  late final GeneratedColumn<String> targetCode = GeneratedColumn<String>(
    'target_code',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _targetNameMeta = const VerificationMeta(
    'targetName',
  );
  @override
  late final GeneratedColumn<String> targetName = GeneratedColumn<String>(
    'target_name',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _decisionMeta = const VerificationMeta(
    'decision',
  );
  @override
  late final GeneratedColumn<String> decision = GeneratedColumn<String>(
    'decision',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sourceMeta = const VerificationMeta('source');
  @override
  late final GeneratedColumn<String> source = GeneratedColumn<String>(
    'source',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    normalizedLabel,
    printedLabel,
    specimen,
    targetCode,
    targetName,
    decision,
    source,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'metric_match_rules';
  @override
  VerificationContext validateIntegrity(
    Insertable<MetricMatchRule> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('normalized_label')) {
      context.handle(
        _normalizedLabelMeta,
        normalizedLabel.isAcceptableOrUnknown(
          data['normalized_label']!,
          _normalizedLabelMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_normalizedLabelMeta);
    }
    if (data.containsKey('printed_label')) {
      context.handle(
        _printedLabelMeta,
        printedLabel.isAcceptableOrUnknown(
          data['printed_label']!,
          _printedLabelMeta,
        ),
      );
    }
    if (data.containsKey('specimen')) {
      context.handle(
        _specimenMeta,
        specimen.isAcceptableOrUnknown(data['specimen']!, _specimenMeta),
      );
    } else if (isInserting) {
      context.missing(_specimenMeta);
    }
    if (data.containsKey('target_code')) {
      context.handle(
        _targetCodeMeta,
        targetCode.isAcceptableOrUnknown(data['target_code']!, _targetCodeMeta),
      );
    }
    if (data.containsKey('target_name')) {
      context.handle(
        _targetNameMeta,
        targetName.isAcceptableOrUnknown(data['target_name']!, _targetNameMeta),
      );
    }
    if (data.containsKey('decision')) {
      context.handle(
        _decisionMeta,
        decision.isAcceptableOrUnknown(data['decision']!, _decisionMeta),
      );
    } else if (isInserting) {
      context.missing(_decisionMeta);
    }
    if (data.containsKey('source')) {
      context.handle(
        _sourceMeta,
        source.isAcceptableOrUnknown(data['source']!, _sourceMeta),
      );
    } else if (isInserting) {
      context.missing(_sourceMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  List<Set<GeneratedColumn>> get uniqueKeys => [
    {normalizedLabel, specimen},
  ];
  @override
  MetricMatchRule map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return MetricMatchRule(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      normalizedLabel: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}normalized_label'],
      )!,
      printedLabel: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}printed_label'],
      ),
      specimen: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}specimen'],
      )!,
      targetCode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}target_code'],
      ),
      targetName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}target_name'],
      ),
      decision: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}decision'],
      )!,
      source: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $MetricMatchRulesTable createAlias(String alias) {
    return $MetricMatchRulesTable(attachedDatabase, alias);
  }
}

class MetricMatchRule extends DataClass implements Insertable<MetricMatchRule> {
  final String id;
  final String normalizedLabel;
  final String? printedLabel;
  final String specimen;
  final String? targetCode;
  final String? targetName;
  final String decision;
  final String source;
  final int createdAt;
  const MetricMatchRule({
    required this.id,
    required this.normalizedLabel,
    this.printedLabel,
    required this.specimen,
    this.targetCode,
    this.targetName,
    required this.decision,
    required this.source,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['normalized_label'] = Variable<String>(normalizedLabel);
    if (!nullToAbsent || printedLabel != null) {
      map['printed_label'] = Variable<String>(printedLabel);
    }
    map['specimen'] = Variable<String>(specimen);
    if (!nullToAbsent || targetCode != null) {
      map['target_code'] = Variable<String>(targetCode);
    }
    if (!nullToAbsent || targetName != null) {
      map['target_name'] = Variable<String>(targetName);
    }
    map['decision'] = Variable<String>(decision);
    map['source'] = Variable<String>(source);
    map['created_at'] = Variable<int>(createdAt);
    return map;
  }

  MetricMatchRulesCompanion toCompanion(bool nullToAbsent) {
    return MetricMatchRulesCompanion(
      id: Value(id),
      normalizedLabel: Value(normalizedLabel),
      printedLabel: printedLabel == null && nullToAbsent
          ? const Value.absent()
          : Value(printedLabel),
      specimen: Value(specimen),
      targetCode: targetCode == null && nullToAbsent
          ? const Value.absent()
          : Value(targetCode),
      targetName: targetName == null && nullToAbsent
          ? const Value.absent()
          : Value(targetName),
      decision: Value(decision),
      source: Value(source),
      createdAt: Value(createdAt),
    );
  }

  factory MetricMatchRule.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return MetricMatchRule(
      id: serializer.fromJson<String>(json['id']),
      normalizedLabel: serializer.fromJson<String>(json['normalizedLabel']),
      printedLabel: serializer.fromJson<String?>(json['printedLabel']),
      specimen: serializer.fromJson<String>(json['specimen']),
      targetCode: serializer.fromJson<String?>(json['targetCode']),
      targetName: serializer.fromJson<String?>(json['targetName']),
      decision: serializer.fromJson<String>(json['decision']),
      source: serializer.fromJson<String>(json['source']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'normalizedLabel': serializer.toJson<String>(normalizedLabel),
      'printedLabel': serializer.toJson<String?>(printedLabel),
      'specimen': serializer.toJson<String>(specimen),
      'targetCode': serializer.toJson<String?>(targetCode),
      'targetName': serializer.toJson<String?>(targetName),
      'decision': serializer.toJson<String>(decision),
      'source': serializer.toJson<String>(source),
      'createdAt': serializer.toJson<int>(createdAt),
    };
  }

  MetricMatchRule copyWith({
    String? id,
    String? normalizedLabel,
    Value<String?> printedLabel = const Value.absent(),
    String? specimen,
    Value<String?> targetCode = const Value.absent(),
    Value<String?> targetName = const Value.absent(),
    String? decision,
    String? source,
    int? createdAt,
  }) => MetricMatchRule(
    id: id ?? this.id,
    normalizedLabel: normalizedLabel ?? this.normalizedLabel,
    printedLabel: printedLabel.present ? printedLabel.value : this.printedLabel,
    specimen: specimen ?? this.specimen,
    targetCode: targetCode.present ? targetCode.value : this.targetCode,
    targetName: targetName.present ? targetName.value : this.targetName,
    decision: decision ?? this.decision,
    source: source ?? this.source,
    createdAt: createdAt ?? this.createdAt,
  );
  MetricMatchRule copyWithCompanion(MetricMatchRulesCompanion data) {
    return MetricMatchRule(
      id: data.id.present ? data.id.value : this.id,
      normalizedLabel: data.normalizedLabel.present
          ? data.normalizedLabel.value
          : this.normalizedLabel,
      printedLabel: data.printedLabel.present
          ? data.printedLabel.value
          : this.printedLabel,
      specimen: data.specimen.present ? data.specimen.value : this.specimen,
      targetCode: data.targetCode.present
          ? data.targetCode.value
          : this.targetCode,
      targetName: data.targetName.present
          ? data.targetName.value
          : this.targetName,
      decision: data.decision.present ? data.decision.value : this.decision,
      source: data.source.present ? data.source.value : this.source,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('MetricMatchRule(')
          ..write('id: $id, ')
          ..write('normalizedLabel: $normalizedLabel, ')
          ..write('printedLabel: $printedLabel, ')
          ..write('specimen: $specimen, ')
          ..write('targetCode: $targetCode, ')
          ..write('targetName: $targetName, ')
          ..write('decision: $decision, ')
          ..write('source: $source, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    normalizedLabel,
    printedLabel,
    specimen,
    targetCode,
    targetName,
    decision,
    source,
    createdAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MetricMatchRule &&
          other.id == this.id &&
          other.normalizedLabel == this.normalizedLabel &&
          other.printedLabel == this.printedLabel &&
          other.specimen == this.specimen &&
          other.targetCode == this.targetCode &&
          other.targetName == this.targetName &&
          other.decision == this.decision &&
          other.source == this.source &&
          other.createdAt == this.createdAt);
}

class MetricMatchRulesCompanion extends UpdateCompanion<MetricMatchRule> {
  final Value<String> id;
  final Value<String> normalizedLabel;
  final Value<String?> printedLabel;
  final Value<String> specimen;
  final Value<String?> targetCode;
  final Value<String?> targetName;
  final Value<String> decision;
  final Value<String> source;
  final Value<int> createdAt;
  final Value<int> rowid;
  const MetricMatchRulesCompanion({
    this.id = const Value.absent(),
    this.normalizedLabel = const Value.absent(),
    this.printedLabel = const Value.absent(),
    this.specimen = const Value.absent(),
    this.targetCode = const Value.absent(),
    this.targetName = const Value.absent(),
    this.decision = const Value.absent(),
    this.source = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  MetricMatchRulesCompanion.insert({
    required String id,
    required String normalizedLabel,
    this.printedLabel = const Value.absent(),
    required String specimen,
    this.targetCode = const Value.absent(),
    this.targetName = const Value.absent(),
    required String decision,
    required String source,
    required int createdAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       normalizedLabel = Value(normalizedLabel),
       specimen = Value(specimen),
       decision = Value(decision),
       source = Value(source),
       createdAt = Value(createdAt);
  static Insertable<MetricMatchRule> custom({
    Expression<String>? id,
    Expression<String>? normalizedLabel,
    Expression<String>? printedLabel,
    Expression<String>? specimen,
    Expression<String>? targetCode,
    Expression<String>? targetName,
    Expression<String>? decision,
    Expression<String>? source,
    Expression<int>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (normalizedLabel != null) 'normalized_label': normalizedLabel,
      if (printedLabel != null) 'printed_label': printedLabel,
      if (specimen != null) 'specimen': specimen,
      if (targetCode != null) 'target_code': targetCode,
      if (targetName != null) 'target_name': targetName,
      if (decision != null) 'decision': decision,
      if (source != null) 'source': source,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  MetricMatchRulesCompanion copyWith({
    Value<String>? id,
    Value<String>? normalizedLabel,
    Value<String?>? printedLabel,
    Value<String>? specimen,
    Value<String?>? targetCode,
    Value<String?>? targetName,
    Value<String>? decision,
    Value<String>? source,
    Value<int>? createdAt,
    Value<int>? rowid,
  }) {
    return MetricMatchRulesCompanion(
      id: id ?? this.id,
      normalizedLabel: normalizedLabel ?? this.normalizedLabel,
      printedLabel: printedLabel ?? this.printedLabel,
      specimen: specimen ?? this.specimen,
      targetCode: targetCode ?? this.targetCode,
      targetName: targetName ?? this.targetName,
      decision: decision ?? this.decision,
      source: source ?? this.source,
      createdAt: createdAt ?? this.createdAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (normalizedLabel.present) {
      map['normalized_label'] = Variable<String>(normalizedLabel.value);
    }
    if (printedLabel.present) {
      map['printed_label'] = Variable<String>(printedLabel.value);
    }
    if (specimen.present) {
      map['specimen'] = Variable<String>(specimen.value);
    }
    if (targetCode.present) {
      map['target_code'] = Variable<String>(targetCode.value);
    }
    if (targetName.present) {
      map['target_name'] = Variable<String>(targetName.value);
    }
    if (decision.present) {
      map['decision'] = Variable<String>(decision.value);
    }
    if (source.present) {
      map['source'] = Variable<String>(source.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('MetricMatchRulesCompanion(')
          ..write('id: $id, ')
          ..write('normalizedLabel: $normalizedLabel, ')
          ..write('printedLabel: $printedLabel, ')
          ..write('specimen: $specimen, ')
          ..write('targetCode: $targetCode, ')
          ..write('targetName: $targetName, ')
          ..write('decision: $decision, ')
          ..write('source: $source, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $VisitPrepsTable extends VisitPreps
    with TableInfo<$VisitPrepsTable, VisitPrepRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $VisitPrepsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _profileIdMeta = const VerificationMeta(
    'profileId',
  );
  @override
  late final GeneratedColumn<String> profileId = GeneratedColumn<String>(
    'profile_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL REFERENCES profiles(id) ON DELETE CASCADE',
  );
  static const VerificationMeta _visitDateMeta = const VerificationMeta(
    'visitDate',
  );
  @override
  late final GeneratedColumn<int> visitDate = GeneratedColumn<int>(
    'visit_date',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _periodStartMeta = const VerificationMeta(
    'periodStart',
  );
  @override
  late final GeneratedColumn<int> periodStart = GeneratedColumn<int>(
    'period_start',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _periodEndMeta = const VerificationMeta(
    'periodEnd',
  );
  @override
  late final GeneratedColumn<int> periodEnd = GeneratedColumn<int>(
    'period_end',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _questionsJsonMeta = const VerificationMeta(
    'questionsJson',
  );
  @override
  late final GeneratedColumn<String> questionsJson = GeneratedColumn<String>(
    'questions_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _notesMeta = const VerificationMeta('notes');
  @override
  late final GeneratedColumn<String> notes = GeneratedColumn<String>(
    'notes',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    profileId,
    visitDate,
    periodStart,
    periodEnd,
    questionsJson,
    notes,
    createdAt,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'visit_preps';
  @override
  VerificationContext validateIntegrity(
    Insertable<VisitPrepRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('profile_id')) {
      context.handle(
        _profileIdMeta,
        profileId.isAcceptableOrUnknown(data['profile_id']!, _profileIdMeta),
      );
    } else if (isInserting) {
      context.missing(_profileIdMeta);
    }
    if (data.containsKey('visit_date')) {
      context.handle(
        _visitDateMeta,
        visitDate.isAcceptableOrUnknown(data['visit_date']!, _visitDateMeta),
      );
    } else if (isInserting) {
      context.missing(_visitDateMeta);
    }
    if (data.containsKey('period_start')) {
      context.handle(
        _periodStartMeta,
        periodStart.isAcceptableOrUnknown(
          data['period_start']!,
          _periodStartMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_periodStartMeta);
    }
    if (data.containsKey('period_end')) {
      context.handle(
        _periodEndMeta,
        periodEnd.isAcceptableOrUnknown(data['period_end']!, _periodEndMeta),
      );
    } else if (isInserting) {
      context.missing(_periodEndMeta);
    }
    if (data.containsKey('questions_json')) {
      context.handle(
        _questionsJsonMeta,
        questionsJson.isAcceptableOrUnknown(
          data['questions_json']!,
          _questionsJsonMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_questionsJsonMeta);
    }
    if (data.containsKey('notes')) {
      context.handle(
        _notesMeta,
        notes.isAcceptableOrUnknown(data['notes']!, _notesMeta),
      );
    } else if (isInserting) {
      context.missing(_notesMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  VisitPrepRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return VisitPrepRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      profileId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}profile_id'],
      )!,
      visitDate: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}visit_date'],
      )!,
      periodStart: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}period_start'],
      )!,
      periodEnd: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}period_end'],
      )!,
      questionsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}questions_json'],
      )!,
      notes: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}notes'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $VisitPrepsTable createAlias(String alias) {
    return $VisitPrepsTable(attachedDatabase, alias);
  }
}

class VisitPrepRow extends DataClass implements Insertable<VisitPrepRow> {
  final String id;
  final String profileId;
  final int visitDate;
  final int periodStart;
  final int periodEnd;
  final String questionsJson;
  final String notes;
  final int createdAt;
  final int updatedAt;
  const VisitPrepRow({
    required this.id,
    required this.profileId,
    required this.visitDate,
    required this.periodStart,
    required this.periodEnd,
    required this.questionsJson,
    required this.notes,
    required this.createdAt,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['profile_id'] = Variable<String>(profileId);
    map['visit_date'] = Variable<int>(visitDate);
    map['period_start'] = Variable<int>(periodStart);
    map['period_end'] = Variable<int>(periodEnd);
    map['questions_json'] = Variable<String>(questionsJson);
    map['notes'] = Variable<String>(notes);
    map['created_at'] = Variable<int>(createdAt);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  VisitPrepsCompanion toCompanion(bool nullToAbsent) {
    return VisitPrepsCompanion(
      id: Value(id),
      profileId: Value(profileId),
      visitDate: Value(visitDate),
      periodStart: Value(periodStart),
      periodEnd: Value(periodEnd),
      questionsJson: Value(questionsJson),
      notes: Value(notes),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
    );
  }

  factory VisitPrepRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return VisitPrepRow(
      id: serializer.fromJson<String>(json['id']),
      profileId: serializer.fromJson<String>(json['profileId']),
      visitDate: serializer.fromJson<int>(json['visitDate']),
      periodStart: serializer.fromJson<int>(json['periodStart']),
      periodEnd: serializer.fromJson<int>(json['periodEnd']),
      questionsJson: serializer.fromJson<String>(json['questionsJson']),
      notes: serializer.fromJson<String>(json['notes']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'profileId': serializer.toJson<String>(profileId),
      'visitDate': serializer.toJson<int>(visitDate),
      'periodStart': serializer.toJson<int>(periodStart),
      'periodEnd': serializer.toJson<int>(periodEnd),
      'questionsJson': serializer.toJson<String>(questionsJson),
      'notes': serializer.toJson<String>(notes),
      'createdAt': serializer.toJson<int>(createdAt),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  VisitPrepRow copyWith({
    String? id,
    String? profileId,
    int? visitDate,
    int? periodStart,
    int? periodEnd,
    String? questionsJson,
    String? notes,
    int? createdAt,
    int? updatedAt,
  }) => VisitPrepRow(
    id: id ?? this.id,
    profileId: profileId ?? this.profileId,
    visitDate: visitDate ?? this.visitDate,
    periodStart: periodStart ?? this.periodStart,
    periodEnd: periodEnd ?? this.periodEnd,
    questionsJson: questionsJson ?? this.questionsJson,
    notes: notes ?? this.notes,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  VisitPrepRow copyWithCompanion(VisitPrepsCompanion data) {
    return VisitPrepRow(
      id: data.id.present ? data.id.value : this.id,
      profileId: data.profileId.present ? data.profileId.value : this.profileId,
      visitDate: data.visitDate.present ? data.visitDate.value : this.visitDate,
      periodStart: data.periodStart.present
          ? data.periodStart.value
          : this.periodStart,
      periodEnd: data.periodEnd.present ? data.periodEnd.value : this.periodEnd,
      questionsJson: data.questionsJson.present
          ? data.questionsJson.value
          : this.questionsJson,
      notes: data.notes.present ? data.notes.value : this.notes,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('VisitPrepRow(')
          ..write('id: $id, ')
          ..write('profileId: $profileId, ')
          ..write('visitDate: $visitDate, ')
          ..write('periodStart: $periodStart, ')
          ..write('periodEnd: $periodEnd, ')
          ..write('questionsJson: $questionsJson, ')
          ..write('notes: $notes, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    profileId,
    visitDate,
    periodStart,
    periodEnd,
    questionsJson,
    notes,
    createdAt,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is VisitPrepRow &&
          other.id == this.id &&
          other.profileId == this.profileId &&
          other.visitDate == this.visitDate &&
          other.periodStart == this.periodStart &&
          other.periodEnd == this.periodEnd &&
          other.questionsJson == this.questionsJson &&
          other.notes == this.notes &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt);
}

class VisitPrepsCompanion extends UpdateCompanion<VisitPrepRow> {
  final Value<String> id;
  final Value<String> profileId;
  final Value<int> visitDate;
  final Value<int> periodStart;
  final Value<int> periodEnd;
  final Value<String> questionsJson;
  final Value<String> notes;
  final Value<int> createdAt;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const VisitPrepsCompanion({
    this.id = const Value.absent(),
    this.profileId = const Value.absent(),
    this.visitDate = const Value.absent(),
    this.periodStart = const Value.absent(),
    this.periodEnd = const Value.absent(),
    this.questionsJson = const Value.absent(),
    this.notes = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  VisitPrepsCompanion.insert({
    required String id,
    required String profileId,
    required int visitDate,
    required int periodStart,
    required int periodEnd,
    required String questionsJson,
    required String notes,
    required int createdAt,
    required int updatedAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       profileId = Value(profileId),
       visitDate = Value(visitDate),
       periodStart = Value(periodStart),
       periodEnd = Value(periodEnd),
       questionsJson = Value(questionsJson),
       notes = Value(notes),
       createdAt = Value(createdAt),
       updatedAt = Value(updatedAt);
  static Insertable<VisitPrepRow> custom({
    Expression<String>? id,
    Expression<String>? profileId,
    Expression<int>? visitDate,
    Expression<int>? periodStart,
    Expression<int>? periodEnd,
    Expression<String>? questionsJson,
    Expression<String>? notes,
    Expression<int>? createdAt,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (profileId != null) 'profile_id': profileId,
      if (visitDate != null) 'visit_date': visitDate,
      if (periodStart != null) 'period_start': periodStart,
      if (periodEnd != null) 'period_end': periodEnd,
      if (questionsJson != null) 'questions_json': questionsJson,
      if (notes != null) 'notes': notes,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  VisitPrepsCompanion copyWith({
    Value<String>? id,
    Value<String>? profileId,
    Value<int>? visitDate,
    Value<int>? periodStart,
    Value<int>? periodEnd,
    Value<String>? questionsJson,
    Value<String>? notes,
    Value<int>? createdAt,
    Value<int>? updatedAt,
    Value<int>? rowid,
  }) {
    return VisitPrepsCompanion(
      id: id ?? this.id,
      profileId: profileId ?? this.profileId,
      visitDate: visitDate ?? this.visitDate,
      periodStart: periodStart ?? this.periodStart,
      periodEnd: periodEnd ?? this.periodEnd,
      questionsJson: questionsJson ?? this.questionsJson,
      notes: notes ?? this.notes,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (profileId.present) {
      map['profile_id'] = Variable<String>(profileId.value);
    }
    if (visitDate.present) {
      map['visit_date'] = Variable<int>(visitDate.value);
    }
    if (periodStart.present) {
      map['period_start'] = Variable<int>(periodStart.value);
    }
    if (periodEnd.present) {
      map['period_end'] = Variable<int>(periodEnd.value);
    }
    if (questionsJson.present) {
      map['questions_json'] = Variable<String>(questionsJson.value);
    }
    if (notes.present) {
      map['notes'] = Variable<String>(notes.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('VisitPrepsCompanion(')
          ..write('id: $id, ')
          ..write('profileId: $profileId, ')
          ..write('visitDate: $visitDate, ')
          ..write('periodStart: $periodStart, ')
          ..write('periodEnd: $periodEnd, ')
          ..write('questionsJson: $questionsJson, ')
          ..write('notes: $notes, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $PendingImportsTable extends PendingImports
    with TableInfo<$PendingImportsTable, PendingImportRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PendingImportsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _profileIdMeta = const VerificationMeta(
    'profileId',
  );
  @override
  late final GeneratedColumn<String> profileId = GeneratedColumn<String>(
    'profile_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL REFERENCES profiles(id) ON DELETE CASCADE',
  );
  static const VerificationMeta _fileNameMeta = const VerificationMeta(
    'fileName',
  );
  @override
  late final GeneratedColumn<String> fileName = GeneratedColumn<String>(
    'file_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _pdfSha256Meta = const VerificationMeta(
    'pdfSha256',
  );
  @override
  late final GeneratedColumn<String> pdfSha256 = GeneratedColumn<String>(
    'pdf_sha256',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _compressedPdfMeta = const VerificationMeta(
    'compressedPdf',
  );
  @override
  late final GeneratedColumn<Uint8List> compressedPdf =
      GeneratedColumn<Uint8List>(
        'compressed_pdf',
        aliasedName,
        false,
        type: DriftSqlType.blob,
        requiredDuringInsert: true,
      );
  static const VerificationMeta _compressedDocumentMeta =
      const VerificationMeta('compressedDocument');
  @override
  late final GeneratedColumn<Uint8List> compressedDocument =
      GeneratedColumn<Uint8List>(
        'compressed_document',
        aliasedName,
        false,
        type: DriftSqlType.blob,
        requiredDuringInsert: true,
      );
  static const VerificationMeta _compressedDraftMeta = const VerificationMeta(
    'compressedDraft',
  );
  @override
  late final GeneratedColumn<Uint8List> compressedDraft =
      GeneratedColumn<Uint8List>(
        'compressed_draft',
        aliasedName,
        false,
        type: DriftSqlType.blob,
        requiredDuringInsert: true,
      );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    profileId,
    fileName,
    pdfSha256,
    compressedPdf,
    compressedDocument,
    compressedDraft,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'pending_imports';
  @override
  VerificationContext validateIntegrity(
    Insertable<PendingImportRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('profile_id')) {
      context.handle(
        _profileIdMeta,
        profileId.isAcceptableOrUnknown(data['profile_id']!, _profileIdMeta),
      );
    } else if (isInserting) {
      context.missing(_profileIdMeta);
    }
    if (data.containsKey('file_name')) {
      context.handle(
        _fileNameMeta,
        fileName.isAcceptableOrUnknown(data['file_name']!, _fileNameMeta),
      );
    } else if (isInserting) {
      context.missing(_fileNameMeta);
    }
    if (data.containsKey('pdf_sha256')) {
      context.handle(
        _pdfSha256Meta,
        pdfSha256.isAcceptableOrUnknown(data['pdf_sha256']!, _pdfSha256Meta),
      );
    } else if (isInserting) {
      context.missing(_pdfSha256Meta);
    }
    if (data.containsKey('compressed_pdf')) {
      context.handle(
        _compressedPdfMeta,
        compressedPdf.isAcceptableOrUnknown(
          data['compressed_pdf']!,
          _compressedPdfMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_compressedPdfMeta);
    }
    if (data.containsKey('compressed_document')) {
      context.handle(
        _compressedDocumentMeta,
        compressedDocument.isAcceptableOrUnknown(
          data['compressed_document']!,
          _compressedDocumentMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_compressedDocumentMeta);
    }
    if (data.containsKey('compressed_draft')) {
      context.handle(
        _compressedDraftMeta,
        compressedDraft.isAcceptableOrUnknown(
          data['compressed_draft']!,
          _compressedDraftMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_compressedDraftMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  PendingImportRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PendingImportRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      profileId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}profile_id'],
      )!,
      fileName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}file_name'],
      )!,
      pdfSha256: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}pdf_sha256'],
      )!,
      compressedPdf: attachedDatabase.typeMapping.read(
        DriftSqlType.blob,
        data['${effectivePrefix}compressed_pdf'],
      )!,
      compressedDocument: attachedDatabase.typeMapping.read(
        DriftSqlType.blob,
        data['${effectivePrefix}compressed_document'],
      )!,
      compressedDraft: attachedDatabase.typeMapping.read(
        DriftSqlType.blob,
        data['${effectivePrefix}compressed_draft'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $PendingImportsTable createAlias(String alias) {
    return $PendingImportsTable(attachedDatabase, alias);
  }
}

class PendingImportRow extends DataClass
    implements Insertable<PendingImportRow> {
  final String id;
  final String profileId;
  final String fileName;
  final String pdfSha256;
  final Uint8List compressedPdf;
  final Uint8List compressedDocument;
  final Uint8List compressedDraft;
  final int updatedAt;
  const PendingImportRow({
    required this.id,
    required this.profileId,
    required this.fileName,
    required this.pdfSha256,
    required this.compressedPdf,
    required this.compressedDocument,
    required this.compressedDraft,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['profile_id'] = Variable<String>(profileId);
    map['file_name'] = Variable<String>(fileName);
    map['pdf_sha256'] = Variable<String>(pdfSha256);
    map['compressed_pdf'] = Variable<Uint8List>(compressedPdf);
    map['compressed_document'] = Variable<Uint8List>(compressedDocument);
    map['compressed_draft'] = Variable<Uint8List>(compressedDraft);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  PendingImportsCompanion toCompanion(bool nullToAbsent) {
    return PendingImportsCompanion(
      id: Value(id),
      profileId: Value(profileId),
      fileName: Value(fileName),
      pdfSha256: Value(pdfSha256),
      compressedPdf: Value(compressedPdf),
      compressedDocument: Value(compressedDocument),
      compressedDraft: Value(compressedDraft),
      updatedAt: Value(updatedAt),
    );
  }

  factory PendingImportRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PendingImportRow(
      id: serializer.fromJson<String>(json['id']),
      profileId: serializer.fromJson<String>(json['profileId']),
      fileName: serializer.fromJson<String>(json['fileName']),
      pdfSha256: serializer.fromJson<String>(json['pdfSha256']),
      compressedPdf: serializer.fromJson<Uint8List>(json['compressedPdf']),
      compressedDocument: serializer.fromJson<Uint8List>(
        json['compressedDocument'],
      ),
      compressedDraft: serializer.fromJson<Uint8List>(json['compressedDraft']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'profileId': serializer.toJson<String>(profileId),
      'fileName': serializer.toJson<String>(fileName),
      'pdfSha256': serializer.toJson<String>(pdfSha256),
      'compressedPdf': serializer.toJson<Uint8List>(compressedPdf),
      'compressedDocument': serializer.toJson<Uint8List>(compressedDocument),
      'compressedDraft': serializer.toJson<Uint8List>(compressedDraft),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  PendingImportRow copyWith({
    String? id,
    String? profileId,
    String? fileName,
    String? pdfSha256,
    Uint8List? compressedPdf,
    Uint8List? compressedDocument,
    Uint8List? compressedDraft,
    int? updatedAt,
  }) => PendingImportRow(
    id: id ?? this.id,
    profileId: profileId ?? this.profileId,
    fileName: fileName ?? this.fileName,
    pdfSha256: pdfSha256 ?? this.pdfSha256,
    compressedPdf: compressedPdf ?? this.compressedPdf,
    compressedDocument: compressedDocument ?? this.compressedDocument,
    compressedDraft: compressedDraft ?? this.compressedDraft,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  PendingImportRow copyWithCompanion(PendingImportsCompanion data) {
    return PendingImportRow(
      id: data.id.present ? data.id.value : this.id,
      profileId: data.profileId.present ? data.profileId.value : this.profileId,
      fileName: data.fileName.present ? data.fileName.value : this.fileName,
      pdfSha256: data.pdfSha256.present ? data.pdfSha256.value : this.pdfSha256,
      compressedPdf: data.compressedPdf.present
          ? data.compressedPdf.value
          : this.compressedPdf,
      compressedDocument: data.compressedDocument.present
          ? data.compressedDocument.value
          : this.compressedDocument,
      compressedDraft: data.compressedDraft.present
          ? data.compressedDraft.value
          : this.compressedDraft,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PendingImportRow(')
          ..write('id: $id, ')
          ..write('profileId: $profileId, ')
          ..write('fileName: $fileName, ')
          ..write('pdfSha256: $pdfSha256, ')
          ..write('compressedPdf: $compressedPdf, ')
          ..write('compressedDocument: $compressedDocument, ')
          ..write('compressedDraft: $compressedDraft, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    profileId,
    fileName,
    pdfSha256,
    $driftBlobEquality.hash(compressedPdf),
    $driftBlobEquality.hash(compressedDocument),
    $driftBlobEquality.hash(compressedDraft),
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PendingImportRow &&
          other.id == this.id &&
          other.profileId == this.profileId &&
          other.fileName == this.fileName &&
          other.pdfSha256 == this.pdfSha256 &&
          $driftBlobEquality.equals(other.compressedPdf, this.compressedPdf) &&
          $driftBlobEquality.equals(
            other.compressedDocument,
            this.compressedDocument,
          ) &&
          $driftBlobEquality.equals(
            other.compressedDraft,
            this.compressedDraft,
          ) &&
          other.updatedAt == this.updatedAt);
}

class PendingImportsCompanion extends UpdateCompanion<PendingImportRow> {
  final Value<String> id;
  final Value<String> profileId;
  final Value<String> fileName;
  final Value<String> pdfSha256;
  final Value<Uint8List> compressedPdf;
  final Value<Uint8List> compressedDocument;
  final Value<Uint8List> compressedDraft;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const PendingImportsCompanion({
    this.id = const Value.absent(),
    this.profileId = const Value.absent(),
    this.fileName = const Value.absent(),
    this.pdfSha256 = const Value.absent(),
    this.compressedPdf = const Value.absent(),
    this.compressedDocument = const Value.absent(),
    this.compressedDraft = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  PendingImportsCompanion.insert({
    required String id,
    required String profileId,
    required String fileName,
    required String pdfSha256,
    required Uint8List compressedPdf,
    required Uint8List compressedDocument,
    required Uint8List compressedDraft,
    required int updatedAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       profileId = Value(profileId),
       fileName = Value(fileName),
       pdfSha256 = Value(pdfSha256),
       compressedPdf = Value(compressedPdf),
       compressedDocument = Value(compressedDocument),
       compressedDraft = Value(compressedDraft),
       updatedAt = Value(updatedAt);
  static Insertable<PendingImportRow> custom({
    Expression<String>? id,
    Expression<String>? profileId,
    Expression<String>? fileName,
    Expression<String>? pdfSha256,
    Expression<Uint8List>? compressedPdf,
    Expression<Uint8List>? compressedDocument,
    Expression<Uint8List>? compressedDraft,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (profileId != null) 'profile_id': profileId,
      if (fileName != null) 'file_name': fileName,
      if (pdfSha256 != null) 'pdf_sha256': pdfSha256,
      if (compressedPdf != null) 'compressed_pdf': compressedPdf,
      if (compressedDocument != null) 'compressed_document': compressedDocument,
      if (compressedDraft != null) 'compressed_draft': compressedDraft,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  PendingImportsCompanion copyWith({
    Value<String>? id,
    Value<String>? profileId,
    Value<String>? fileName,
    Value<String>? pdfSha256,
    Value<Uint8List>? compressedPdf,
    Value<Uint8List>? compressedDocument,
    Value<Uint8List>? compressedDraft,
    Value<int>? updatedAt,
    Value<int>? rowid,
  }) {
    return PendingImportsCompanion(
      id: id ?? this.id,
      profileId: profileId ?? this.profileId,
      fileName: fileName ?? this.fileName,
      pdfSha256: pdfSha256 ?? this.pdfSha256,
      compressedPdf: compressedPdf ?? this.compressedPdf,
      compressedDocument: compressedDocument ?? this.compressedDocument,
      compressedDraft: compressedDraft ?? this.compressedDraft,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (profileId.present) {
      map['profile_id'] = Variable<String>(profileId.value);
    }
    if (fileName.present) {
      map['file_name'] = Variable<String>(fileName.value);
    }
    if (pdfSha256.present) {
      map['pdf_sha256'] = Variable<String>(pdfSha256.value);
    }
    if (compressedPdf.present) {
      map['compressed_pdf'] = Variable<Uint8List>(compressedPdf.value);
    }
    if (compressedDocument.present) {
      map['compressed_document'] = Variable<Uint8List>(
        compressedDocument.value,
      );
    }
    if (compressedDraft.present) {
      map['compressed_draft'] = Variable<Uint8List>(compressedDraft.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PendingImportsCompanion(')
          ..write('id: $id, ')
          ..write('profileId: $profileId, ')
          ..write('fileName: $fileName, ')
          ..write('pdfSha256: $pdfSha256, ')
          ..write('compressedPdf: $compressedPdf, ')
          ..write('compressedDocument: $compressedDocument, ')
          ..write('compressedDraft: $compressedDraft, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$AppDatabase extends GeneratedDatabase {
  _$AppDatabase(QueryExecutor e) : super(e);
  $AppDatabaseManager get managers => $AppDatabaseManager(this);
  late final $ProfilesTable profiles = $ProfilesTable(this);
  late final $AttachmentsTable attachments = $AttachmentsTable(this);
  late final $ReportsTable reports = $ReportsTable(this);
  late final $ObservationsIndexTable observationsIndex =
      $ObservationsIndexTable(this);
  late final $LayoutTemplatesTable layoutTemplates = $LayoutTemplatesTable(
    this,
  );
  late final $SyncStateTable syncState = $SyncStateTable(this);
  late final $MetricMatchRulesTable metricMatchRules = $MetricMatchRulesTable(
    this,
  );
  late final $VisitPrepsTable visitPreps = $VisitPrepsTable(this);
  late final $PendingImportsTable pendingImports = $PendingImportsTable(this);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    profiles,
    attachments,
    reports,
    observationsIndex,
    layoutTemplates,
    syncState,
    metricMatchRules,
    visitPreps,
    pendingImports,
  ];
  @override
  StreamQueryUpdateRules get streamUpdateRules => const StreamQueryUpdateRules([
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'profiles',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('reports', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'attachments',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('reports', kind: UpdateKind.update)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'profiles',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('observations_index', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'reports',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('observations_index', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'profiles',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('visit_preps', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'profiles',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('pending_imports', kind: UpdateKind.delete)],
    ),
  ]);
}

typedef $$ProfilesTableCreateCompanionBuilder = ProfilesCompanion Function({
  required String id,
  required String displayName,
  Value<String?> birthDate,
  required Uint8List fhirPayload,
  required int createdAt,
  required int updatedAt,
  Value<int> rowid,
});
typedef $$ProfilesTableUpdateCompanionBuilder = ProfilesCompanion Function({
  Value<String> id,
  Value<String> displayName,
  Value<String?> birthDate,
  Value<Uint8List> fhirPayload,
  Value<int> createdAt,
  Value<int> updatedAt,
  Value<int> rowid,
});

final class $$ProfilesTableReferences
    extends BaseReferences<_$AppDatabase, $ProfilesTable, Profile> {
  $$ProfilesTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static MultiTypedResultKey<$ReportsTable, List<Report>> _reportsRefsTable(
    _$AppDatabase db,
  ) => MultiTypedResultKey.fromTable(
    db.reports,
    aliasName: 'profiles__id__reports__profile_id',
  );

  $$ReportsTableProcessedTableManager get reportsRefs {
    final manager = $$ReportsTableTableManager(
      $_db,
      $_db.reports,
    ).filter((f) => f.profileId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(_reportsRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<
    $ObservationsIndexTable,
    List<ObservationsIndexData>
  >
  _observationsIndexRefsTable(_$AppDatabase db) =>
      MultiTypedResultKey.fromTable(
        db.observationsIndex,
        aliasName: 'profiles__id__observations_index__profile_id',
      );

  $$ObservationsIndexTableProcessedTableManager get observationsIndexRefs {
    final manager = $$ObservationsIndexTableTableManager(
      $_db,
      $_db.observationsIndex,
    ).filter((f) => f.profileId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(
      _observationsIndexRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$VisitPrepsTable, List<VisitPrepRow>>
  _visitPrepsRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.visitPreps,
    aliasName: 'profiles__id__visit_preps__profile_id',
  );

  $$VisitPrepsTableProcessedTableManager get visitPrepsRefs {
    final manager = $$VisitPrepsTableTableManager(
      $_db,
      $_db.visitPreps,
    ).filter((f) => f.profileId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(_visitPrepsRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$PendingImportsTable, List<PendingImportRow>>
  _pendingImportsRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.pendingImports,
    aliasName: 'profiles__id__pending_imports__profile_id',
  );

  $$PendingImportsTableProcessedTableManager get pendingImportsRefs {
    final manager = $$PendingImportsTableTableManager(
      $_db,
      $_db.pendingImports,
    ).filter((f) => f.profileId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(_pendingImportsRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$ProfilesTableFilterComposer
    extends Composer<_$AppDatabase, $ProfilesTable> {
  $$ProfilesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get displayName => $composableBuilder(
    column: $table.displayName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get birthDate => $composableBuilder(
    column: $table.birthDate,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<Uint8List> get fhirPayload => $composableBuilder(
    column: $table.fhirPayload,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  Expression<bool> reportsRefs(
    Expression<bool> Function($$ReportsTableFilterComposer f) f,
  ) {
    final $$ReportsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.reports,
      getReferencedColumn: (t) => t.profileId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ReportsTableFilterComposer(
            $db: $db,
            $table: $db.reports,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> observationsIndexRefs(
    Expression<bool> Function($$ObservationsIndexTableFilterComposer f) f,
  ) {
    final $$ObservationsIndexTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.observationsIndex,
      getReferencedColumn: (t) => t.profileId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ObservationsIndexTableFilterComposer(
            $db: $db,
            $table: $db.observationsIndex,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> visitPrepsRefs(
    Expression<bool> Function($$VisitPrepsTableFilterComposer f) f,
  ) {
    final $$VisitPrepsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.visitPreps,
      getReferencedColumn: (t) => t.profileId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$VisitPrepsTableFilterComposer(
            $db: $db,
            $table: $db.visitPreps,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> pendingImportsRefs(
    Expression<bool> Function($$PendingImportsTableFilterComposer f) f,
  ) {
    final $$PendingImportsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.pendingImports,
      getReferencedColumn: (t) => t.profileId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PendingImportsTableFilterComposer(
            $db: $db,
            $table: $db.pendingImports,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$ProfilesTableOrderingComposer
    extends Composer<_$AppDatabase, $ProfilesTable> {
  $$ProfilesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get displayName => $composableBuilder(
    column: $table.displayName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get birthDate => $composableBuilder(
    column: $table.birthDate,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<Uint8List> get fhirPayload => $composableBuilder(
    column: $table.fhirPayload,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ProfilesTableAnnotationComposer
    extends Composer<_$AppDatabase, $ProfilesTable> {
  $$ProfilesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get displayName => $composableBuilder(
    column: $table.displayName,
    builder: (column) => column,
  );

  GeneratedColumn<String> get birthDate =>
      $composableBuilder(column: $table.birthDate, builder: (column) => column);

  GeneratedColumn<Uint8List> get fhirPayload => $composableBuilder(
    column: $table.fhirPayload,
    builder: (column) => column,
  );

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  Expression<T> reportsRefs<T extends Object>(
    Expression<T> Function($$ReportsTableAnnotationComposer a) f,
  ) {
    final $$ReportsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.reports,
      getReferencedColumn: (t) => t.profileId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ReportsTableAnnotationComposer(
            $db: $db,
            $table: $db.reports,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> observationsIndexRefs<T extends Object>(
    Expression<T> Function($$ObservationsIndexTableAnnotationComposer a) f,
  ) {
    final $$ObservationsIndexTableAnnotationComposer composer =
        $composerBuilder(
          composer: this,
          getCurrentColumn: (t) => t.id,
          referencedTable: $db.observationsIndex,
          getReferencedColumn: (t) => t.profileId,
          builder:
              (
                joinBuilder, {
                $addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer,
              }) => $$ObservationsIndexTableAnnotationComposer(
                $db: $db,
                $table: $db.observationsIndex,
                $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                joinBuilder: joinBuilder,
                $removeJoinBuilderFromRootComposer:
                    $removeJoinBuilderFromRootComposer,
              ),
        );
    return f(composer);
  }

  Expression<T> visitPrepsRefs<T extends Object>(
    Expression<T> Function($$VisitPrepsTableAnnotationComposer a) f,
  ) {
    final $$VisitPrepsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.visitPreps,
      getReferencedColumn: (t) => t.profileId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$VisitPrepsTableAnnotationComposer(
            $db: $db,
            $table: $db.visitPreps,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> pendingImportsRefs<T extends Object>(
    Expression<T> Function($$PendingImportsTableAnnotationComposer a) f,
  ) {
    final $$PendingImportsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.pendingImports,
      getReferencedColumn: (t) => t.profileId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PendingImportsTableAnnotationComposer(
            $db: $db,
            $table: $db.pendingImports,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$ProfilesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $ProfilesTable,
          Profile,
          $$ProfilesTableFilterComposer,
          $$ProfilesTableOrderingComposer,
          $$ProfilesTableAnnotationComposer,
          $$ProfilesTableCreateCompanionBuilder,
          $$ProfilesTableUpdateCompanionBuilder,
          (Profile, $$ProfilesTableReferences),
          Profile,
          PrefetchHooks Function({
            bool reportsRefs,
            bool observationsIndexRefs,
            bool visitPrepsRefs,
            bool pendingImportsRefs,
          })
        > {
  $$ProfilesTableTableManager(_$AppDatabase db, $ProfilesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ProfilesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ProfilesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ProfilesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> displayName = const Value.absent(),
                Value<String?> birthDate = const Value.absent(),
                Value<Uint8List> fhirPayload = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ProfilesCompanion(
                id: id,
                displayName: displayName,
                birthDate: birthDate,
                fhirPayload: fhirPayload,
                createdAt: createdAt,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String displayName,
                Value<String?> birthDate = const Value.absent(),
                required Uint8List fhirPayload,
                required int createdAt,
                required int updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => ProfilesCompanion.insert(
                id: id,
                displayName: displayName,
                birthDate: birthDate,
                fhirPayload: fhirPayload,
                createdAt: createdAt,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ProfilesTable, Profile>(table),
                  $$ProfilesTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback:
              ({
                reportsRefs = false,
                observationsIndexRefs = false,
                visitPrepsRefs = false,
                pendingImportsRefs = false,
              }) {
                return PrefetchHooks(
                  db: db,
                  explicitlyWatchedTables: [
                    if (reportsRefs) db.reports,
                    if (observationsIndexRefs) db.observationsIndex,
                    if (visitPrepsRefs) db.visitPreps,
                    if (pendingImportsRefs) db.pendingImports,
                  ],
                  addJoins: null,
                  getPrefetchedDataCallback: (items) async {
                    return [
                      if (reportsRefs)
                        await $_getPrefetchedDataByColumns<
                          Profile,
                          $ProfilesTable,
                          Report,
                          $ReportsTable
                        >(
                          currentTable: table,
                          referencedTable: $$ProfilesTableReferences
                              ._reportsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$ProfilesTableReferences(
                                db,
                                table,
                                p0,
                              ).reportsRefs,
                          currentColumn: 'id',
                          referencedColumn: 'profile_id',
                          typedResults: items,
                        ),
                      if (observationsIndexRefs)
                        await $_getPrefetchedDataByColumns<
                          Profile,
                          $ProfilesTable,
                          ObservationsIndexData,
                          $ObservationsIndexTable
                        >(
                          currentTable: table,
                          referencedTable: $$ProfilesTableReferences
                              ._observationsIndexRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$ProfilesTableReferences(
                                db,
                                table,
                                p0,
                              ).observationsIndexRefs,
                          currentColumn: 'id',
                          referencedColumn: 'profile_id',
                          typedResults: items,
                        ),
                      if (visitPrepsRefs)
                        await $_getPrefetchedDataByColumns<
                          Profile,
                          $ProfilesTable,
                          VisitPrepRow,
                          $VisitPrepsTable
                        >(
                          currentTable: table,
                          referencedTable: $$ProfilesTableReferences
                              ._visitPrepsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$ProfilesTableReferences(
                                db,
                                table,
                                p0,
                              ).visitPrepsRefs,
                          currentColumn: 'id',
                          referencedColumn: 'profile_id',
                          typedResults: items,
                        ),
                      if (pendingImportsRefs)
                        await $_getPrefetchedDataByColumns<
                          Profile,
                          $ProfilesTable,
                          PendingImportRow,
                          $PendingImportsTable
                        >(
                          currentTable: table,
                          referencedTable: $$ProfilesTableReferences
                              ._pendingImportsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$ProfilesTableReferences(
                                db,
                                table,
                                p0,
                              ).pendingImportsRefs,
                          currentColumn: 'id',
                          referencedColumn: 'profile_id',
                          typedResults: items,
                        ),
                    ];
                  },
                );
              },
        ),
      );
}

typedef $$ProfilesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $ProfilesTable,
      Profile,
      $$ProfilesTableFilterComposer,
      $$ProfilesTableOrderingComposer,
      $$ProfilesTableAnnotationComposer,
      $$ProfilesTableCreateCompanionBuilder,
      $$ProfilesTableUpdateCompanionBuilder,
      (Profile, $$ProfilesTableReferences),
      Profile,
      PrefetchHooks Function({
        bool reportsRefs,
        bool observationsIndexRefs,
        bool visitPrepsRefs,
        bool pendingImportsRefs,
      })
    >;
typedef $$AttachmentsTableCreateCompanionBuilder =
    AttachmentsCompanion Function({
      required String sha256,
      required String mimeType,
      required int originalSizeBytes,
      required int compressedSizeBytes,
      required String compressionAlgo,
      required Uint8List compressedData,
      required int createdAt,
      Value<int> rowid,
    });
typedef $$AttachmentsTableUpdateCompanionBuilder =
    AttachmentsCompanion Function({
      Value<String> sha256,
      Value<String> mimeType,
      Value<int> originalSizeBytes,
      Value<int> compressedSizeBytes,
      Value<String> compressionAlgo,
      Value<Uint8List> compressedData,
      Value<int> createdAt,
      Value<int> rowid,
    });

final class $$AttachmentsTableReferences
    extends BaseReferences<_$AppDatabase, $AttachmentsTable, Attachment> {
  $$AttachmentsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static MultiTypedResultKey<$ReportsTable, List<Report>> _reportsRefsTable(
    _$AppDatabase db,
  ) => MultiTypedResultKey.fromTable(
    db.reports,
    aliasName: 'attachments__sha256__reports__attachment_sha256',
  );

  $$ReportsTableProcessedTableManager get reportsRefs {
    final manager = $$ReportsTableTableManager($_db, $_db.reports).filter(
      (f) =>
          f.attachmentSha256.sha256.sqlEquals($_itemColumn<String>('sha256')!),
    );

    final cache = $_typedResult.readTableOrNull(_reportsRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$AttachmentsTableFilterComposer
    extends Composer<_$AppDatabase, $AttachmentsTable> {
  $$AttachmentsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get sha256 => $composableBuilder(
    column: $table.sha256,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get mimeType => $composableBuilder(
    column: $table.mimeType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get originalSizeBytes => $composableBuilder(
    column: $table.originalSizeBytes,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get compressedSizeBytes => $composableBuilder(
    column: $table.compressedSizeBytes,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get compressionAlgo => $composableBuilder(
    column: $table.compressionAlgo,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<Uint8List> get compressedData => $composableBuilder(
    column: $table.compressedData,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  Expression<bool> reportsRefs(
    Expression<bool> Function($$ReportsTableFilterComposer f) f,
  ) {
    final $$ReportsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.sha256,
      referencedTable: $db.reports,
      getReferencedColumn: (t) => t.attachmentSha256,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ReportsTableFilterComposer(
            $db: $db,
            $table: $db.reports,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$AttachmentsTableOrderingComposer
    extends Composer<_$AppDatabase, $AttachmentsTable> {
  $$AttachmentsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get sha256 => $composableBuilder(
    column: $table.sha256,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get mimeType => $composableBuilder(
    column: $table.mimeType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get originalSizeBytes => $composableBuilder(
    column: $table.originalSizeBytes,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get compressedSizeBytes => $composableBuilder(
    column: $table.compressedSizeBytes,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get compressionAlgo => $composableBuilder(
    column: $table.compressionAlgo,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<Uint8List> get compressedData => $composableBuilder(
    column: $table.compressedData,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$AttachmentsTableAnnotationComposer
    extends Composer<_$AppDatabase, $AttachmentsTable> {
  $$AttachmentsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get sha256 =>
      $composableBuilder(column: $table.sha256, builder: (column) => column);

  GeneratedColumn<String> get mimeType =>
      $composableBuilder(column: $table.mimeType, builder: (column) => column);

  GeneratedColumn<int> get originalSizeBytes => $composableBuilder(
    column: $table.originalSizeBytes,
    builder: (column) => column,
  );

  GeneratedColumn<int> get compressedSizeBytes => $composableBuilder(
    column: $table.compressedSizeBytes,
    builder: (column) => column,
  );

  GeneratedColumn<String> get compressionAlgo => $composableBuilder(
    column: $table.compressionAlgo,
    builder: (column) => column,
  );

  GeneratedColumn<Uint8List> get compressedData => $composableBuilder(
    column: $table.compressedData,
    builder: (column) => column,
  );

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  Expression<T> reportsRefs<T extends Object>(
    Expression<T> Function($$ReportsTableAnnotationComposer a) f,
  ) {
    final $$ReportsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.sha256,
      referencedTable: $db.reports,
      getReferencedColumn: (t) => t.attachmentSha256,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ReportsTableAnnotationComposer(
            $db: $db,
            $table: $db.reports,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$AttachmentsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $AttachmentsTable,
          Attachment,
          $$AttachmentsTableFilterComposer,
          $$AttachmentsTableOrderingComposer,
          $$AttachmentsTableAnnotationComposer,
          $$AttachmentsTableCreateCompanionBuilder,
          $$AttachmentsTableUpdateCompanionBuilder,
          (Attachment, $$AttachmentsTableReferences),
          Attachment,
          PrefetchHooks Function({bool reportsRefs})
        > {
  $$AttachmentsTableTableManager(_$AppDatabase db, $AttachmentsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$AttachmentsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$AttachmentsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$AttachmentsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> sha256 = const Value.absent(),
                Value<String> mimeType = const Value.absent(),
                Value<int> originalSizeBytes = const Value.absent(),
                Value<int> compressedSizeBytes = const Value.absent(),
                Value<String> compressionAlgo = const Value.absent(),
                Value<Uint8List> compressedData = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AttachmentsCompanion(
                sha256: sha256,
                mimeType: mimeType,
                originalSizeBytes: originalSizeBytes,
                compressedSizeBytes: compressedSizeBytes,
                compressionAlgo: compressionAlgo,
                compressedData: compressedData,
                createdAt: createdAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String sha256,
                required String mimeType,
                required int originalSizeBytes,
                required int compressedSizeBytes,
                required String compressionAlgo,
                required Uint8List compressedData,
                required int createdAt,
                Value<int> rowid = const Value.absent(),
              }) => AttachmentsCompanion.insert(
                sha256: sha256,
                mimeType: mimeType,
                originalSizeBytes: originalSizeBytes,
                compressedSizeBytes: compressedSizeBytes,
                compressionAlgo: compressionAlgo,
                compressedData: compressedData,
                createdAt: createdAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$AttachmentsTable, Attachment>(table),
                  $$AttachmentsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({reportsRefs = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [if (reportsRefs) db.reports],
              addJoins: null,
              getPrefetchedDataCallback: (items) async {
                return [
                  if (reportsRefs)
                    await $_getPrefetchedDataByColumns<
                      Attachment,
                      $AttachmentsTable,
                      Report,
                      $ReportsTable
                    >(
                      currentTable: table,
                      referencedTable: $$AttachmentsTableReferences
                          ._reportsRefsTable(db),
                      managerFromTypedResult: (p0) =>
                          $$AttachmentsTableReferences(
                            db,
                            table,
                            p0,
                          ).reportsRefs,
                      currentColumn: 'sha256',
                      referencedColumn: 'attachment_sha256',
                      typedResults: items,
                    ),
                ];
              },
            );
          },
        ),
      );
}

typedef $$AttachmentsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $AttachmentsTable,
      Attachment,
      $$AttachmentsTableFilterComposer,
      $$AttachmentsTableOrderingComposer,
      $$AttachmentsTableAnnotationComposer,
      $$AttachmentsTableCreateCompanionBuilder,
      $$AttachmentsTableUpdateCompanionBuilder,
      (Attachment, $$AttachmentsTableReferences),
      Attachment,
      PrefetchHooks Function({bool reportsRefs})
    >;
typedef $$ReportsTableCreateCompanionBuilder = ReportsCompanion Function({
  required String id,
  required String profileId,
  required String title,
  required int reportDate,
  required String sourceType,
  required String sourceName,
  Value<String?> attachmentSha256,
  required Uint8List fhirPayload,
  required int createdAt,
  required int updatedAt,
  Value<int> rowid,
});
typedef $$ReportsTableUpdateCompanionBuilder = ReportsCompanion Function({
  Value<String> id,
  Value<String> profileId,
  Value<String> title,
  Value<int> reportDate,
  Value<String> sourceType,
  Value<String> sourceName,
  Value<String?> attachmentSha256,
  Value<Uint8List> fhirPayload,
  Value<int> createdAt,
  Value<int> updatedAt,
  Value<int> rowid,
});

final class $$ReportsTableReferences
    extends BaseReferences<_$AppDatabase, $ReportsTable, Report> {
  $$ReportsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $ProfilesTable _profileIdTable(_$AppDatabase db) =>
      db.profiles.createAlias('reports__profile_id__profiles__id');

  $$ProfilesTableProcessedTableManager get profileId {
    final $_column = $_itemColumn<String>('profile_id')!;

    final manager = $$ProfilesTableTableManager(
      $_db,
      $_db.profiles,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_profileIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static $AttachmentsTable _attachmentSha256Table(_$AppDatabase db) => db
      .attachments
      .createAlias('reports__attachment_sha256__attachments__sha256');

  $$AttachmentsTableProcessedTableManager? get attachmentSha256 {
    final $_column = $_itemColumn<String>('attachment_sha256');
    if ($_column == null) return null;
    final manager = $$AttachmentsTableTableManager(
      $_db,
      $_db.attachments,
    ).filter((f) => f.sha256.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_attachmentSha256Table($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static MultiTypedResultKey<
    $ObservationsIndexTable,
    List<ObservationsIndexData>
  >
  _observationsIndexRefsTable(_$AppDatabase db) =>
      MultiTypedResultKey.fromTable(
        db.observationsIndex,
        aliasName: 'reports__id__observations_index__report_id',
      );

  $$ObservationsIndexTableProcessedTableManager get observationsIndexRefs {
    final manager = $$ObservationsIndexTableTableManager(
      $_db,
      $_db.observationsIndex,
    ).filter((f) => f.reportId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(
      _observationsIndexRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$ReportsTableFilterComposer
    extends Composer<_$AppDatabase, $ReportsTable> {
  $$ReportsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get reportDate => $composableBuilder(
    column: $table.reportDate,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sourceType => $composableBuilder(
    column: $table.sourceType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sourceName => $composableBuilder(
    column: $table.sourceName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<Uint8List> get fhirPayload => $composableBuilder(
    column: $table.fhirPayload,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  $$ProfilesTableFilterComposer get profileId {
    final $$ProfilesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.profileId,
      referencedTable: $db.profiles,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ProfilesTableFilterComposer(
            $db: $db,
            $table: $db.profiles,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$AttachmentsTableFilterComposer get attachmentSha256 {
    final $$AttachmentsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.attachmentSha256,
      referencedTable: $db.attachments,
      getReferencedColumn: (t) => t.sha256,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$AttachmentsTableFilterComposer(
            $db: $db,
            $table: $db.attachments,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  Expression<bool> observationsIndexRefs(
    Expression<bool> Function($$ObservationsIndexTableFilterComposer f) f,
  ) {
    final $$ObservationsIndexTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.observationsIndex,
      getReferencedColumn: (t) => t.reportId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ObservationsIndexTableFilterComposer(
            $db: $db,
            $table: $db.observationsIndex,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$ReportsTableOrderingComposer
    extends Composer<_$AppDatabase, $ReportsTable> {
  $$ReportsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get reportDate => $composableBuilder(
    column: $table.reportDate,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sourceType => $composableBuilder(
    column: $table.sourceType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sourceName => $composableBuilder(
    column: $table.sourceName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<Uint8List> get fhirPayload => $composableBuilder(
    column: $table.fhirPayload,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$ProfilesTableOrderingComposer get profileId {
    final $$ProfilesTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.profileId,
      referencedTable: $db.profiles,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ProfilesTableOrderingComposer(
            $db: $db,
            $table: $db.profiles,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$AttachmentsTableOrderingComposer get attachmentSha256 {
    final $$AttachmentsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.attachmentSha256,
      referencedTable: $db.attachments,
      getReferencedColumn: (t) => t.sha256,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$AttachmentsTableOrderingComposer(
            $db: $db,
            $table: $db.attachments,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ReportsTableAnnotationComposer
    extends Composer<_$AppDatabase, $ReportsTable> {
  $$ReportsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<int> get reportDate => $composableBuilder(
    column: $table.reportDate,
    builder: (column) => column,
  );

  GeneratedColumn<String> get sourceType => $composableBuilder(
    column: $table.sourceType,
    builder: (column) => column,
  );

  GeneratedColumn<String> get sourceName => $composableBuilder(
    column: $table.sourceName,
    builder: (column) => column,
  );

  GeneratedColumn<Uint8List> get fhirPayload => $composableBuilder(
    column: $table.fhirPayload,
    builder: (column) => column,
  );

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  $$ProfilesTableAnnotationComposer get profileId {
    final $$ProfilesTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.profileId,
      referencedTable: $db.profiles,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ProfilesTableAnnotationComposer(
            $db: $db,
            $table: $db.profiles,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$AttachmentsTableAnnotationComposer get attachmentSha256 {
    final $$AttachmentsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.attachmentSha256,
      referencedTable: $db.attachments,
      getReferencedColumn: (t) => t.sha256,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$AttachmentsTableAnnotationComposer(
            $db: $db,
            $table: $db.attachments,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  Expression<T> observationsIndexRefs<T extends Object>(
    Expression<T> Function($$ObservationsIndexTableAnnotationComposer a) f,
  ) {
    final $$ObservationsIndexTableAnnotationComposer composer =
        $composerBuilder(
          composer: this,
          getCurrentColumn: (t) => t.id,
          referencedTable: $db.observationsIndex,
          getReferencedColumn: (t) => t.reportId,
          builder:
              (
                joinBuilder, {
                $addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer,
              }) => $$ObservationsIndexTableAnnotationComposer(
                $db: $db,
                $table: $db.observationsIndex,
                $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                joinBuilder: joinBuilder,
                $removeJoinBuilderFromRootComposer:
                    $removeJoinBuilderFromRootComposer,
              ),
        );
    return f(composer);
  }
}

class $$ReportsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $ReportsTable,
          Report,
          $$ReportsTableFilterComposer,
          $$ReportsTableOrderingComposer,
          $$ReportsTableAnnotationComposer,
          $$ReportsTableCreateCompanionBuilder,
          $$ReportsTableUpdateCompanionBuilder,
          (Report, $$ReportsTableReferences),
          Report,
          PrefetchHooks Function({
            bool profileId,
            bool attachmentSha256,
            bool observationsIndexRefs,
          })
        > {
  $$ReportsTableTableManager(_$AppDatabase db, $ReportsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ReportsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ReportsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ReportsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> profileId = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<int> reportDate = const Value.absent(),
                Value<String> sourceType = const Value.absent(),
                Value<String> sourceName = const Value.absent(),
                Value<String?> attachmentSha256 = const Value.absent(),
                Value<Uint8List> fhirPayload = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ReportsCompanion(
                id: id,
                profileId: profileId,
                title: title,
                reportDate: reportDate,
                sourceType: sourceType,
                sourceName: sourceName,
                attachmentSha256: attachmentSha256,
                fhirPayload: fhirPayload,
                createdAt: createdAt,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String profileId,
                required String title,
                required int reportDate,
                required String sourceType,
                required String sourceName,
                Value<String?> attachmentSha256 = const Value.absent(),
                required Uint8List fhirPayload,
                required int createdAt,
                required int updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => ReportsCompanion.insert(
                id: id,
                profileId: profileId,
                title: title,
                reportDate: reportDate,
                sourceType: sourceType,
                sourceName: sourceName,
                attachmentSha256: attachmentSha256,
                fhirPayload: fhirPayload,
                createdAt: createdAt,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ReportsTable, Report>(table),
                  $$ReportsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback:
              ({
                profileId = false,
                attachmentSha256 = false,
                observationsIndexRefs = false,
              }) {
                return PrefetchHooks(
                  db: db,
                  explicitlyWatchedTables: [
                    if (observationsIndexRefs) db.observationsIndex,
                  ],
                  addJoins:
                      <
                        T extends TableManagerState<
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic
                        >
                      >(state) {
                        if (profileId) {
                          state = state.withJoin(
                            currentTable: table,
                            currentColumn: table.profileId,
                            referencedTable: $$ReportsTableReferences
                                ._profileIdTable(db),
                            referencedColumn: $$ReportsTableReferences
                                ._profileIdTable(db)
                                .id,
                          ) as T;
                        }
                        if (attachmentSha256) {
                          state = state.withJoin(
                            currentTable: table,
                            currentColumn: table.attachmentSha256,
                            referencedTable: $$ReportsTableReferences
                                ._attachmentSha256Table(db),
                            referencedColumn: $$ReportsTableReferences
                                ._attachmentSha256Table(db)
                                .sha256,
                          ) as T;
                        }

                        return state;
                      },
                  getPrefetchedDataCallback: (items) async {
                    return [
                      if (observationsIndexRefs)
                        await $_getPrefetchedDataByColumns<
                          Report,
                          $ReportsTable,
                          ObservationsIndexData,
                          $ObservationsIndexTable
                        >(
                          currentTable: table,
                          referencedTable: $$ReportsTableReferences
                              ._observationsIndexRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$ReportsTableReferences(
                                db,
                                table,
                                p0,
                              ).observationsIndexRefs,
                          currentColumn: 'id',
                          referencedColumn: 'report_id',
                          typedResults: items,
                        ),
                    ];
                  },
                );
              },
        ),
      );
}

typedef $$ReportsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $ReportsTable,
      Report,
      $$ReportsTableFilterComposer,
      $$ReportsTableOrderingComposer,
      $$ReportsTableAnnotationComposer,
      $$ReportsTableCreateCompanionBuilder,
      $$ReportsTableUpdateCompanionBuilder,
      (Report, $$ReportsTableReferences),
      Report,
      PrefetchHooks Function({
        bool profileId,
        bool attachmentSha256,
        bool observationsIndexRefs,
      })
    >;
typedef $$ObservationsIndexTableCreateCompanionBuilder =
    ObservationsIndexCompanion Function({
      required String id,
      required String profileId,
      Value<String?> reportId,
      required String canonicalCode,
      required String displayName,
      Value<double?> valueNumeric,
      Value<String?> valueText,
      Value<String?> unit,
      Value<double?> originalValue,
      Value<String?> originalUnit,
      Value<String> normalizationStatus,
      Value<double?> refLow,
      Value<double?> refHigh,
      Value<String?> interpretation,
      Value<String?> specimen,
      Value<String?> panelName,
      required int effectiveDate,
      required String sourceType,
      required String sourceName,
      required Uint8List fhirPayload,
      required int createdAt,
      Value<int> rowid,
    });
typedef $$ObservationsIndexTableUpdateCompanionBuilder =
    ObservationsIndexCompanion Function({
      Value<String> id,
      Value<String> profileId,
      Value<String?> reportId,
      Value<String> canonicalCode,
      Value<String> displayName,
      Value<double?> valueNumeric,
      Value<String?> valueText,
      Value<String?> unit,
      Value<double?> originalValue,
      Value<String?> originalUnit,
      Value<String> normalizationStatus,
      Value<double?> refLow,
      Value<double?> refHigh,
      Value<String?> interpretation,
      Value<String?> specimen,
      Value<String?> panelName,
      Value<int> effectiveDate,
      Value<String> sourceType,
      Value<String> sourceName,
      Value<Uint8List> fhirPayload,
      Value<int> createdAt,
      Value<int> rowid,
    });

final class $$ObservationsIndexTableReferences
    extends
        BaseReferences<
          _$AppDatabase,
          $ObservationsIndexTable,
          ObservationsIndexData
        > {
  $$ObservationsIndexTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $ProfilesTable _profileIdTable(_$AppDatabase db) =>
      db.profiles.createAlias('observations_index__profile_id__profiles__id');

  $$ProfilesTableProcessedTableManager get profileId {
    final $_column = $_itemColumn<String>('profile_id')!;

    final manager = $$ProfilesTableTableManager(
      $_db,
      $_db.profiles,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_profileIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static $ReportsTable _reportIdTable(_$AppDatabase db) =>
      db.reports.createAlias('observations_index__report_id__reports__id');

  $$ReportsTableProcessedTableManager? get reportId {
    final $_column = $_itemColumn<String>('report_id');
    if ($_column == null) return null;
    final manager = $$ReportsTableTableManager(
      $_db,
      $_db.reports,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_reportIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$ObservationsIndexTableFilterComposer
    extends Composer<_$AppDatabase, $ObservationsIndexTable> {
  $$ObservationsIndexTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get canonicalCode => $composableBuilder(
    column: $table.canonicalCode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get displayName => $composableBuilder(
    column: $table.displayName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get valueNumeric => $composableBuilder(
    column: $table.valueNumeric,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get valueText => $composableBuilder(
    column: $table.valueText,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get unit => $composableBuilder(
    column: $table.unit,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get originalValue => $composableBuilder(
    column: $table.originalValue,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get originalUnit => $composableBuilder(
    column: $table.originalUnit,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get normalizationStatus => $composableBuilder(
    column: $table.normalizationStatus,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get refLow => $composableBuilder(
    column: $table.refLow,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get refHigh => $composableBuilder(
    column: $table.refHigh,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get interpretation => $composableBuilder(
    column: $table.interpretation,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get specimen => $composableBuilder(
    column: $table.specimen,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get panelName => $composableBuilder(
    column: $table.panelName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get effectiveDate => $composableBuilder(
    column: $table.effectiveDate,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sourceType => $composableBuilder(
    column: $table.sourceType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sourceName => $composableBuilder(
    column: $table.sourceName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<Uint8List> get fhirPayload => $composableBuilder(
    column: $table.fhirPayload,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  $$ProfilesTableFilterComposer get profileId {
    final $$ProfilesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.profileId,
      referencedTable: $db.profiles,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ProfilesTableFilterComposer(
            $db: $db,
            $table: $db.profiles,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$ReportsTableFilterComposer get reportId {
    final $$ReportsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.reportId,
      referencedTable: $db.reports,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ReportsTableFilterComposer(
            $db: $db,
            $table: $db.reports,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ObservationsIndexTableOrderingComposer
    extends Composer<_$AppDatabase, $ObservationsIndexTable> {
  $$ObservationsIndexTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get canonicalCode => $composableBuilder(
    column: $table.canonicalCode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get displayName => $composableBuilder(
    column: $table.displayName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get valueNumeric => $composableBuilder(
    column: $table.valueNumeric,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get valueText => $composableBuilder(
    column: $table.valueText,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get unit => $composableBuilder(
    column: $table.unit,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get originalValue => $composableBuilder(
    column: $table.originalValue,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get originalUnit => $composableBuilder(
    column: $table.originalUnit,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get normalizationStatus => $composableBuilder(
    column: $table.normalizationStatus,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get refLow => $composableBuilder(
    column: $table.refLow,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get refHigh => $composableBuilder(
    column: $table.refHigh,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get interpretation => $composableBuilder(
    column: $table.interpretation,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get specimen => $composableBuilder(
    column: $table.specimen,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get panelName => $composableBuilder(
    column: $table.panelName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get effectiveDate => $composableBuilder(
    column: $table.effectiveDate,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sourceType => $composableBuilder(
    column: $table.sourceType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sourceName => $composableBuilder(
    column: $table.sourceName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<Uint8List> get fhirPayload => $composableBuilder(
    column: $table.fhirPayload,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$ProfilesTableOrderingComposer get profileId {
    final $$ProfilesTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.profileId,
      referencedTable: $db.profiles,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ProfilesTableOrderingComposer(
            $db: $db,
            $table: $db.profiles,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$ReportsTableOrderingComposer get reportId {
    final $$ReportsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.reportId,
      referencedTable: $db.reports,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ReportsTableOrderingComposer(
            $db: $db,
            $table: $db.reports,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ObservationsIndexTableAnnotationComposer
    extends Composer<_$AppDatabase, $ObservationsIndexTable> {
  $$ObservationsIndexTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get canonicalCode => $composableBuilder(
    column: $table.canonicalCode,
    builder: (column) => column,
  );

  GeneratedColumn<String> get displayName => $composableBuilder(
    column: $table.displayName,
    builder: (column) => column,
  );

  GeneratedColumn<double> get valueNumeric => $composableBuilder(
    column: $table.valueNumeric,
    builder: (column) => column,
  );

  GeneratedColumn<String> get valueText =>
      $composableBuilder(column: $table.valueText, builder: (column) => column);

  GeneratedColumn<String> get unit =>
      $composableBuilder(column: $table.unit, builder: (column) => column);

  GeneratedColumn<double> get originalValue => $composableBuilder(
    column: $table.originalValue,
    builder: (column) => column,
  );

  GeneratedColumn<String> get originalUnit => $composableBuilder(
    column: $table.originalUnit,
    builder: (column) => column,
  );

  GeneratedColumn<String> get normalizationStatus => $composableBuilder(
    column: $table.normalizationStatus,
    builder: (column) => column,
  );

  GeneratedColumn<double> get refLow =>
      $composableBuilder(column: $table.refLow, builder: (column) => column);

  GeneratedColumn<double> get refHigh =>
      $composableBuilder(column: $table.refHigh, builder: (column) => column);

  GeneratedColumn<String> get interpretation => $composableBuilder(
    column: $table.interpretation,
    builder: (column) => column,
  );

  GeneratedColumn<String> get specimen =>
      $composableBuilder(column: $table.specimen, builder: (column) => column);

  GeneratedColumn<String> get panelName =>
      $composableBuilder(column: $table.panelName, builder: (column) => column);

  GeneratedColumn<int> get effectiveDate => $composableBuilder(
    column: $table.effectiveDate,
    builder: (column) => column,
  );

  GeneratedColumn<String> get sourceType => $composableBuilder(
    column: $table.sourceType,
    builder: (column) => column,
  );

  GeneratedColumn<String> get sourceName => $composableBuilder(
    column: $table.sourceName,
    builder: (column) => column,
  );

  GeneratedColumn<Uint8List> get fhirPayload => $composableBuilder(
    column: $table.fhirPayload,
    builder: (column) => column,
  );

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  $$ProfilesTableAnnotationComposer get profileId {
    final $$ProfilesTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.profileId,
      referencedTable: $db.profiles,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ProfilesTableAnnotationComposer(
            $db: $db,
            $table: $db.profiles,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$ReportsTableAnnotationComposer get reportId {
    final $$ReportsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.reportId,
      referencedTable: $db.reports,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ReportsTableAnnotationComposer(
            $db: $db,
            $table: $db.reports,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ObservationsIndexTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $ObservationsIndexTable,
          ObservationsIndexData,
          $$ObservationsIndexTableFilterComposer,
          $$ObservationsIndexTableOrderingComposer,
          $$ObservationsIndexTableAnnotationComposer,
          $$ObservationsIndexTableCreateCompanionBuilder,
          $$ObservationsIndexTableUpdateCompanionBuilder,
          (ObservationsIndexData, $$ObservationsIndexTableReferences),
          ObservationsIndexData,
          PrefetchHooks Function({bool profileId, bool reportId})
        > {
  $$ObservationsIndexTableTableManager(
    _$AppDatabase db,
    $ObservationsIndexTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ObservationsIndexTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ObservationsIndexTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ObservationsIndexTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> profileId = const Value.absent(),
                Value<String?> reportId = const Value.absent(),
                Value<String> canonicalCode = const Value.absent(),
                Value<String> displayName = const Value.absent(),
                Value<double?> valueNumeric = const Value.absent(),
                Value<String?> valueText = const Value.absent(),
                Value<String?> unit = const Value.absent(),
                Value<double?> originalValue = const Value.absent(),
                Value<String?> originalUnit = const Value.absent(),
                Value<String> normalizationStatus = const Value.absent(),
                Value<double?> refLow = const Value.absent(),
                Value<double?> refHigh = const Value.absent(),
                Value<String?> interpretation = const Value.absent(),
                Value<String?> specimen = const Value.absent(),
                Value<String?> panelName = const Value.absent(),
                Value<int> effectiveDate = const Value.absent(),
                Value<String> sourceType = const Value.absent(),
                Value<String> sourceName = const Value.absent(),
                Value<Uint8List> fhirPayload = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ObservationsIndexCompanion(
                id: id,
                profileId: profileId,
                reportId: reportId,
                canonicalCode: canonicalCode,
                displayName: displayName,
                valueNumeric: valueNumeric,
                valueText: valueText,
                unit: unit,
                originalValue: originalValue,
                originalUnit: originalUnit,
                normalizationStatus: normalizationStatus,
                refLow: refLow,
                refHigh: refHigh,
                interpretation: interpretation,
                specimen: specimen,
                panelName: panelName,
                effectiveDate: effectiveDate,
                sourceType: sourceType,
                sourceName: sourceName,
                fhirPayload: fhirPayload,
                createdAt: createdAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String profileId,
                Value<String?> reportId = const Value.absent(),
                required String canonicalCode,
                required String displayName,
                Value<double?> valueNumeric = const Value.absent(),
                Value<String?> valueText = const Value.absent(),
                Value<String?> unit = const Value.absent(),
                Value<double?> originalValue = const Value.absent(),
                Value<String?> originalUnit = const Value.absent(),
                Value<String> normalizationStatus = const Value.absent(),
                Value<double?> refLow = const Value.absent(),
                Value<double?> refHigh = const Value.absent(),
                Value<String?> interpretation = const Value.absent(),
                Value<String?> specimen = const Value.absent(),
                Value<String?> panelName = const Value.absent(),
                required int effectiveDate,
                required String sourceType,
                required String sourceName,
                required Uint8List fhirPayload,
                required int createdAt,
                Value<int> rowid = const Value.absent(),
              }) => ObservationsIndexCompanion.insert(
                id: id,
                profileId: profileId,
                reportId: reportId,
                canonicalCode: canonicalCode,
                displayName: displayName,
                valueNumeric: valueNumeric,
                valueText: valueText,
                unit: unit,
                originalValue: originalValue,
                originalUnit: originalUnit,
                normalizationStatus: normalizationStatus,
                refLow: refLow,
                refHigh: refHigh,
                interpretation: interpretation,
                specimen: specimen,
                panelName: panelName,
                effectiveDate: effectiveDate,
                sourceType: sourceType,
                sourceName: sourceName,
                fhirPayload: fhirPayload,
                createdAt: createdAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ObservationsIndexTable, ObservationsIndexData>(
                    table,
                  ),
                  $$ObservationsIndexTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({profileId = false, reportId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (profileId) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.profileId,
                        referencedTable: $$ObservationsIndexTableReferences
                            ._profileIdTable(db),
                        referencedColumn: $$ObservationsIndexTableReferences
                            ._profileIdTable(db)
                            .id,
                      ) as T;
                    }
                    if (reportId) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.reportId,
                        referencedTable: $$ObservationsIndexTableReferences
                            ._reportIdTable(db),
                        referencedColumn: $$ObservationsIndexTableReferences
                            ._reportIdTable(db)
                            .id,
                      ) as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$ObservationsIndexTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $ObservationsIndexTable,
      ObservationsIndexData,
      $$ObservationsIndexTableFilterComposer,
      $$ObservationsIndexTableOrderingComposer,
      $$ObservationsIndexTableAnnotationComposer,
      $$ObservationsIndexTableCreateCompanionBuilder,
      $$ObservationsIndexTableUpdateCompanionBuilder,
      (ObservationsIndexData, $$ObservationsIndexTableReferences),
      ObservationsIndexData,
      PrefetchHooks Function({bool profileId, bool reportId})
    >;
typedef $$LayoutTemplatesTableCreateCompanionBuilder =
    LayoutTemplatesCompanion Function({
      required String id,
      required String vendorName,
      required String layoutHash,
      required Uint8List templatePayload,
      Value<int> confirmedCount,
      required int updatedAt,
      Value<int> rowid,
    });
typedef $$LayoutTemplatesTableUpdateCompanionBuilder =
    LayoutTemplatesCompanion Function({
      Value<String> id,
      Value<String> vendorName,
      Value<String> layoutHash,
      Value<Uint8List> templatePayload,
      Value<int> confirmedCount,
      Value<int> updatedAt,
      Value<int> rowid,
    });

class $$LayoutTemplatesTableFilterComposer
    extends Composer<_$AppDatabase, $LayoutTemplatesTable> {
  $$LayoutTemplatesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get vendorName => $composableBuilder(
    column: $table.vendorName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get layoutHash => $composableBuilder(
    column: $table.layoutHash,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<Uint8List> get templatePayload => $composableBuilder(
    column: $table.templatePayload,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get confirmedCount => $composableBuilder(
    column: $table.confirmedCount,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$LayoutTemplatesTableOrderingComposer
    extends Composer<_$AppDatabase, $LayoutTemplatesTable> {
  $$LayoutTemplatesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get vendorName => $composableBuilder(
    column: $table.vendorName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get layoutHash => $composableBuilder(
    column: $table.layoutHash,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<Uint8List> get templatePayload => $composableBuilder(
    column: $table.templatePayload,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get confirmedCount => $composableBuilder(
    column: $table.confirmedCount,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$LayoutTemplatesTableAnnotationComposer
    extends Composer<_$AppDatabase, $LayoutTemplatesTable> {
  $$LayoutTemplatesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get vendorName => $composableBuilder(
    column: $table.vendorName,
    builder: (column) => column,
  );

  GeneratedColumn<String> get layoutHash => $composableBuilder(
    column: $table.layoutHash,
    builder: (column) => column,
  );

  GeneratedColumn<Uint8List> get templatePayload => $composableBuilder(
    column: $table.templatePayload,
    builder: (column) => column,
  );

  GeneratedColumn<int> get confirmedCount => $composableBuilder(
    column: $table.confirmedCount,
    builder: (column) => column,
  );

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$LayoutTemplatesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $LayoutTemplatesTable,
          LayoutTemplate,
          $$LayoutTemplatesTableFilterComposer,
          $$LayoutTemplatesTableOrderingComposer,
          $$LayoutTemplatesTableAnnotationComposer,
          $$LayoutTemplatesTableCreateCompanionBuilder,
          $$LayoutTemplatesTableUpdateCompanionBuilder,
          (
            LayoutTemplate,
            BaseReferences<
              _$AppDatabase,
              $LayoutTemplatesTable,
              LayoutTemplate
            >,
          ),
          LayoutTemplate,
          PrefetchHooks Function()
        > {
  $$LayoutTemplatesTableTableManager(
    _$AppDatabase db,
    $LayoutTemplatesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$LayoutTemplatesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$LayoutTemplatesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$LayoutTemplatesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> vendorName = const Value.absent(),
                Value<String> layoutHash = const Value.absent(),
                Value<Uint8List> templatePayload = const Value.absent(),
                Value<int> confirmedCount = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => LayoutTemplatesCompanion(
                id: id,
                vendorName: vendorName,
                layoutHash: layoutHash,
                templatePayload: templatePayload,
                confirmedCount: confirmedCount,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String vendorName,
                required String layoutHash,
                required Uint8List templatePayload,
                Value<int> confirmedCount = const Value.absent(),
                required int updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => LayoutTemplatesCompanion.insert(
                id: id,
                vendorName: vendorName,
                layoutHash: layoutHash,
                templatePayload: templatePayload,
                confirmedCount: confirmedCount,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$LayoutTemplatesTable, LayoutTemplate>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $LayoutTemplatesTable,
                    LayoutTemplate
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$LayoutTemplatesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $LayoutTemplatesTable,
      LayoutTemplate,
      $$LayoutTemplatesTableFilterComposer,
      $$LayoutTemplatesTableOrderingComposer,
      $$LayoutTemplatesTableAnnotationComposer,
      $$LayoutTemplatesTableCreateCompanionBuilder,
      $$LayoutTemplatesTableUpdateCompanionBuilder,
      (
        LayoutTemplate,
        BaseReferences<_$AppDatabase, $LayoutTemplatesTable, LayoutTemplate>,
      ),
      LayoutTemplate,
      PrefetchHooks Function()
    >;
typedef $$SyncStateTableCreateCompanionBuilder = SyncStateCompanion Function({
  required String key,
  required String value,
  required int updatedAt,
  Value<int> rowid,
});
typedef $$SyncStateTableUpdateCompanionBuilder = SyncStateCompanion Function({
  Value<String> key,
  Value<String> value,
  Value<int> updatedAt,
  Value<int> rowid,
});

class $$SyncStateTableFilterComposer
    extends Composer<_$AppDatabase, $SyncStateTable> {
  $$SyncStateTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get value => $composableBuilder(
    column: $table.value,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SyncStateTableOrderingComposer
    extends Composer<_$AppDatabase, $SyncStateTable> {
  $$SyncStateTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get value => $composableBuilder(
    column: $table.value,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SyncStateTableAnnotationComposer
    extends Composer<_$AppDatabase, $SyncStateTable> {
  $$SyncStateTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get key =>
      $composableBuilder(column: $table.key, builder: (column) => column);

  GeneratedColumn<String> get value =>
      $composableBuilder(column: $table.value, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$SyncStateTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $SyncStateTable,
          SyncStateData,
          $$SyncStateTableFilterComposer,
          $$SyncStateTableOrderingComposer,
          $$SyncStateTableAnnotationComposer,
          $$SyncStateTableCreateCompanionBuilder,
          $$SyncStateTableUpdateCompanionBuilder,
          (
            SyncStateData,
            BaseReferences<_$AppDatabase, $SyncStateTable, SyncStateData>,
          ),
          SyncStateData,
          PrefetchHooks Function()
        > {
  $$SyncStateTableTableManager(_$AppDatabase db, $SyncStateTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SyncStateTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SyncStateTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SyncStateTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> key = const Value.absent(),
                Value<String> value = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SyncStateCompanion(
                key: key,
                value: value,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String key,
                required String value,
                required int updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => SyncStateCompanion.insert(
                key: key,
                value: value,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SyncStateTable, SyncStateData>(table),
                  BaseReferences<_$AppDatabase, $SyncStateTable, SyncStateData>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SyncStateTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $SyncStateTable,
      SyncStateData,
      $$SyncStateTableFilterComposer,
      $$SyncStateTableOrderingComposer,
      $$SyncStateTableAnnotationComposer,
      $$SyncStateTableCreateCompanionBuilder,
      $$SyncStateTableUpdateCompanionBuilder,
      (
        SyncStateData,
        BaseReferences<_$AppDatabase, $SyncStateTable, SyncStateData>,
      ),
      SyncStateData,
      PrefetchHooks Function()
    >;
typedef $$MetricMatchRulesTableCreateCompanionBuilder =
    MetricMatchRulesCompanion Function({
      required String id,
      required String normalizedLabel,
      Value<String?> printedLabel,
      required String specimen,
      Value<String?> targetCode,
      Value<String?> targetName,
      required String decision,
      required String source,
      required int createdAt,
      Value<int> rowid,
    });
typedef $$MetricMatchRulesTableUpdateCompanionBuilder =
    MetricMatchRulesCompanion Function({
      Value<String> id,
      Value<String> normalizedLabel,
      Value<String?> printedLabel,
      Value<String> specimen,
      Value<String?> targetCode,
      Value<String?> targetName,
      Value<String> decision,
      Value<String> source,
      Value<int> createdAt,
      Value<int> rowid,
    });

class $$MetricMatchRulesTableFilterComposer
    extends Composer<_$AppDatabase, $MetricMatchRulesTable> {
  $$MetricMatchRulesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get normalizedLabel => $composableBuilder(
    column: $table.normalizedLabel,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get printedLabel => $composableBuilder(
    column: $table.printedLabel,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get specimen => $composableBuilder(
    column: $table.specimen,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get targetCode => $composableBuilder(
    column: $table.targetCode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get targetName => $composableBuilder(
    column: $table.targetName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get decision => $composableBuilder(
    column: $table.decision,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get source => $composableBuilder(
    column: $table.source,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$MetricMatchRulesTableOrderingComposer
    extends Composer<_$AppDatabase, $MetricMatchRulesTable> {
  $$MetricMatchRulesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get normalizedLabel => $composableBuilder(
    column: $table.normalizedLabel,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get printedLabel => $composableBuilder(
    column: $table.printedLabel,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get specimen => $composableBuilder(
    column: $table.specimen,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get targetCode => $composableBuilder(
    column: $table.targetCode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get targetName => $composableBuilder(
    column: $table.targetName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get decision => $composableBuilder(
    column: $table.decision,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get source => $composableBuilder(
    column: $table.source,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$MetricMatchRulesTableAnnotationComposer
    extends Composer<_$AppDatabase, $MetricMatchRulesTable> {
  $$MetricMatchRulesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get normalizedLabel => $composableBuilder(
    column: $table.normalizedLabel,
    builder: (column) => column,
  );

  GeneratedColumn<String> get printedLabel => $composableBuilder(
    column: $table.printedLabel,
    builder: (column) => column,
  );

  GeneratedColumn<String> get specimen =>
      $composableBuilder(column: $table.specimen, builder: (column) => column);

  GeneratedColumn<String> get targetCode => $composableBuilder(
    column: $table.targetCode,
    builder: (column) => column,
  );

  GeneratedColumn<String> get targetName => $composableBuilder(
    column: $table.targetName,
    builder: (column) => column,
  );

  GeneratedColumn<String> get decision =>
      $composableBuilder(column: $table.decision, builder: (column) => column);

  GeneratedColumn<String> get source =>
      $composableBuilder(column: $table.source, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);
}

class $$MetricMatchRulesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $MetricMatchRulesTable,
          MetricMatchRule,
          $$MetricMatchRulesTableFilterComposer,
          $$MetricMatchRulesTableOrderingComposer,
          $$MetricMatchRulesTableAnnotationComposer,
          $$MetricMatchRulesTableCreateCompanionBuilder,
          $$MetricMatchRulesTableUpdateCompanionBuilder,
          (
            MetricMatchRule,
            BaseReferences<
              _$AppDatabase,
              $MetricMatchRulesTable,
              MetricMatchRule
            >,
          ),
          MetricMatchRule,
          PrefetchHooks Function()
        > {
  $$MetricMatchRulesTableTableManager(
    _$AppDatabase db,
    $MetricMatchRulesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$MetricMatchRulesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$MetricMatchRulesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$MetricMatchRulesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> normalizedLabel = const Value.absent(),
                Value<String?> printedLabel = const Value.absent(),
                Value<String> specimen = const Value.absent(),
                Value<String?> targetCode = const Value.absent(),
                Value<String?> targetName = const Value.absent(),
                Value<String> decision = const Value.absent(),
                Value<String> source = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => MetricMatchRulesCompanion(
                id: id,
                normalizedLabel: normalizedLabel,
                printedLabel: printedLabel,
                specimen: specimen,
                targetCode: targetCode,
                targetName: targetName,
                decision: decision,
                source: source,
                createdAt: createdAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String normalizedLabel,
                Value<String?> printedLabel = const Value.absent(),
                required String specimen,
                Value<String?> targetCode = const Value.absent(),
                Value<String?> targetName = const Value.absent(),
                required String decision,
                required String source,
                required int createdAt,
                Value<int> rowid = const Value.absent(),
              }) => MetricMatchRulesCompanion.insert(
                id: id,
                normalizedLabel: normalizedLabel,
                printedLabel: printedLabel,
                specimen: specimen,
                targetCode: targetCode,
                targetName: targetName,
                decision: decision,
                source: source,
                createdAt: createdAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$MetricMatchRulesTable, MetricMatchRule>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $MetricMatchRulesTable,
                    MetricMatchRule
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$MetricMatchRulesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $MetricMatchRulesTable,
      MetricMatchRule,
      $$MetricMatchRulesTableFilterComposer,
      $$MetricMatchRulesTableOrderingComposer,
      $$MetricMatchRulesTableAnnotationComposer,
      $$MetricMatchRulesTableCreateCompanionBuilder,
      $$MetricMatchRulesTableUpdateCompanionBuilder,
      (
        MetricMatchRule,
        BaseReferences<_$AppDatabase, $MetricMatchRulesTable, MetricMatchRule>,
      ),
      MetricMatchRule,
      PrefetchHooks Function()
    >;
typedef $$VisitPrepsTableCreateCompanionBuilder = VisitPrepsCompanion Function({
  required String id,
  required String profileId,
  required int visitDate,
  required int periodStart,
  required int periodEnd,
  required String questionsJson,
  required String notes,
  required int createdAt,
  required int updatedAt,
  Value<int> rowid,
});
typedef $$VisitPrepsTableUpdateCompanionBuilder = VisitPrepsCompanion Function({
  Value<String> id,
  Value<String> profileId,
  Value<int> visitDate,
  Value<int> periodStart,
  Value<int> periodEnd,
  Value<String> questionsJson,
  Value<String> notes,
  Value<int> createdAt,
  Value<int> updatedAt,
  Value<int> rowid,
});

final class $$VisitPrepsTableReferences
    extends BaseReferences<_$AppDatabase, $VisitPrepsTable, VisitPrepRow> {
  $$VisitPrepsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $ProfilesTable _profileIdTable(_$AppDatabase db) =>
      db.profiles.createAlias('visit_preps__profile_id__profiles__id');

  $$ProfilesTableProcessedTableManager get profileId {
    final $_column = $_itemColumn<String>('profile_id')!;

    final manager = $$ProfilesTableTableManager(
      $_db,
      $_db.profiles,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_profileIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$VisitPrepsTableFilterComposer
    extends Composer<_$AppDatabase, $VisitPrepsTable> {
  $$VisitPrepsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get visitDate => $composableBuilder(
    column: $table.visitDate,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get periodStart => $composableBuilder(
    column: $table.periodStart,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get periodEnd => $composableBuilder(
    column: $table.periodEnd,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get questionsJson => $composableBuilder(
    column: $table.questionsJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get notes => $composableBuilder(
    column: $table.notes,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  $$ProfilesTableFilterComposer get profileId {
    final $$ProfilesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.profileId,
      referencedTable: $db.profiles,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ProfilesTableFilterComposer(
            $db: $db,
            $table: $db.profiles,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$VisitPrepsTableOrderingComposer
    extends Composer<_$AppDatabase, $VisitPrepsTable> {
  $$VisitPrepsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get visitDate => $composableBuilder(
    column: $table.visitDate,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get periodStart => $composableBuilder(
    column: $table.periodStart,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get periodEnd => $composableBuilder(
    column: $table.periodEnd,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get questionsJson => $composableBuilder(
    column: $table.questionsJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get notes => $composableBuilder(
    column: $table.notes,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$ProfilesTableOrderingComposer get profileId {
    final $$ProfilesTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.profileId,
      referencedTable: $db.profiles,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ProfilesTableOrderingComposer(
            $db: $db,
            $table: $db.profiles,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$VisitPrepsTableAnnotationComposer
    extends Composer<_$AppDatabase, $VisitPrepsTable> {
  $$VisitPrepsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get visitDate =>
      $composableBuilder(column: $table.visitDate, builder: (column) => column);

  GeneratedColumn<int> get periodStart => $composableBuilder(
    column: $table.periodStart,
    builder: (column) => column,
  );

  GeneratedColumn<int> get periodEnd =>
      $composableBuilder(column: $table.periodEnd, builder: (column) => column);

  GeneratedColumn<String> get questionsJson => $composableBuilder(
    column: $table.questionsJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get notes =>
      $composableBuilder(column: $table.notes, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  $$ProfilesTableAnnotationComposer get profileId {
    final $$ProfilesTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.profileId,
      referencedTable: $db.profiles,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ProfilesTableAnnotationComposer(
            $db: $db,
            $table: $db.profiles,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$VisitPrepsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $VisitPrepsTable,
          VisitPrepRow,
          $$VisitPrepsTableFilterComposer,
          $$VisitPrepsTableOrderingComposer,
          $$VisitPrepsTableAnnotationComposer,
          $$VisitPrepsTableCreateCompanionBuilder,
          $$VisitPrepsTableUpdateCompanionBuilder,
          (VisitPrepRow, $$VisitPrepsTableReferences),
          VisitPrepRow,
          PrefetchHooks Function({bool profileId})
        > {
  $$VisitPrepsTableTableManager(_$AppDatabase db, $VisitPrepsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$VisitPrepsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$VisitPrepsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$VisitPrepsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> profileId = const Value.absent(),
                Value<int> visitDate = const Value.absent(),
                Value<int> periodStart = const Value.absent(),
                Value<int> periodEnd = const Value.absent(),
                Value<String> questionsJson = const Value.absent(),
                Value<String> notes = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => VisitPrepsCompanion(
                id: id,
                profileId: profileId,
                visitDate: visitDate,
                periodStart: periodStart,
                periodEnd: periodEnd,
                questionsJson: questionsJson,
                notes: notes,
                createdAt: createdAt,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String profileId,
                required int visitDate,
                required int periodStart,
                required int periodEnd,
                required String questionsJson,
                required String notes,
                required int createdAt,
                required int updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => VisitPrepsCompanion.insert(
                id: id,
                profileId: profileId,
                visitDate: visitDate,
                periodStart: periodStart,
                periodEnd: periodEnd,
                questionsJson: questionsJson,
                notes: notes,
                createdAt: createdAt,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$VisitPrepsTable, VisitPrepRow>(table),
                  $$VisitPrepsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({profileId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (profileId) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.profileId,
                        referencedTable: $$VisitPrepsTableReferences
                            ._profileIdTable(db),
                        referencedColumn: $$VisitPrepsTableReferences
                            ._profileIdTable(db)
                            .id,
                      ) as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$VisitPrepsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $VisitPrepsTable,
      VisitPrepRow,
      $$VisitPrepsTableFilterComposer,
      $$VisitPrepsTableOrderingComposer,
      $$VisitPrepsTableAnnotationComposer,
      $$VisitPrepsTableCreateCompanionBuilder,
      $$VisitPrepsTableUpdateCompanionBuilder,
      (VisitPrepRow, $$VisitPrepsTableReferences),
      VisitPrepRow,
      PrefetchHooks Function({bool profileId})
    >;
typedef $$PendingImportsTableCreateCompanionBuilder =
    PendingImportsCompanion Function({
      required String id,
      required String profileId,
      required String fileName,
      required String pdfSha256,
      required Uint8List compressedPdf,
      required Uint8List compressedDocument,
      required Uint8List compressedDraft,
      required int updatedAt,
      Value<int> rowid,
    });
typedef $$PendingImportsTableUpdateCompanionBuilder =
    PendingImportsCompanion Function({
      Value<String> id,
      Value<String> profileId,
      Value<String> fileName,
      Value<String> pdfSha256,
      Value<Uint8List> compressedPdf,
      Value<Uint8List> compressedDocument,
      Value<Uint8List> compressedDraft,
      Value<int> updatedAt,
      Value<int> rowid,
    });

final class $$PendingImportsTableReferences
    extends
        BaseReferences<_$AppDatabase, $PendingImportsTable, PendingImportRow> {
  $$PendingImportsTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $ProfilesTable _profileIdTable(_$AppDatabase db) =>
      db.profiles.createAlias('pending_imports__profile_id__profiles__id');

  $$ProfilesTableProcessedTableManager get profileId {
    final $_column = $_itemColumn<String>('profile_id')!;

    final manager = $$ProfilesTableTableManager(
      $_db,
      $_db.profiles,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_profileIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$PendingImportsTableFilterComposer
    extends Composer<_$AppDatabase, $PendingImportsTable> {
  $$PendingImportsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get fileName => $composableBuilder(
    column: $table.fileName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get pdfSha256 => $composableBuilder(
    column: $table.pdfSha256,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<Uint8List> get compressedPdf => $composableBuilder(
    column: $table.compressedPdf,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<Uint8List> get compressedDocument => $composableBuilder(
    column: $table.compressedDocument,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<Uint8List> get compressedDraft => $composableBuilder(
    column: $table.compressedDraft,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  $$ProfilesTableFilterComposer get profileId {
    final $$ProfilesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.profileId,
      referencedTable: $db.profiles,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ProfilesTableFilterComposer(
            $db: $db,
            $table: $db.profiles,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$PendingImportsTableOrderingComposer
    extends Composer<_$AppDatabase, $PendingImportsTable> {
  $$PendingImportsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get fileName => $composableBuilder(
    column: $table.fileName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get pdfSha256 => $composableBuilder(
    column: $table.pdfSha256,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<Uint8List> get compressedPdf => $composableBuilder(
    column: $table.compressedPdf,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<Uint8List> get compressedDocument => $composableBuilder(
    column: $table.compressedDocument,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<Uint8List> get compressedDraft => $composableBuilder(
    column: $table.compressedDraft,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$ProfilesTableOrderingComposer get profileId {
    final $$ProfilesTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.profileId,
      referencedTable: $db.profiles,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ProfilesTableOrderingComposer(
            $db: $db,
            $table: $db.profiles,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$PendingImportsTableAnnotationComposer
    extends Composer<_$AppDatabase, $PendingImportsTable> {
  $$PendingImportsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get fileName =>
      $composableBuilder(column: $table.fileName, builder: (column) => column);

  GeneratedColumn<String> get pdfSha256 =>
      $composableBuilder(column: $table.pdfSha256, builder: (column) => column);

  GeneratedColumn<Uint8List> get compressedPdf => $composableBuilder(
    column: $table.compressedPdf,
    builder: (column) => column,
  );

  GeneratedColumn<Uint8List> get compressedDocument => $composableBuilder(
    column: $table.compressedDocument,
    builder: (column) => column,
  );

  GeneratedColumn<Uint8List> get compressedDraft => $composableBuilder(
    column: $table.compressedDraft,
    builder: (column) => column,
  );

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  $$ProfilesTableAnnotationComposer get profileId {
    final $$ProfilesTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.profileId,
      referencedTable: $db.profiles,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ProfilesTableAnnotationComposer(
            $db: $db,
            $table: $db.profiles,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$PendingImportsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $PendingImportsTable,
          PendingImportRow,
          $$PendingImportsTableFilterComposer,
          $$PendingImportsTableOrderingComposer,
          $$PendingImportsTableAnnotationComposer,
          $$PendingImportsTableCreateCompanionBuilder,
          $$PendingImportsTableUpdateCompanionBuilder,
          (PendingImportRow, $$PendingImportsTableReferences),
          PendingImportRow,
          PrefetchHooks Function({bool profileId})
        > {
  $$PendingImportsTableTableManager(
    _$AppDatabase db,
    $PendingImportsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PendingImportsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PendingImportsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PendingImportsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> profileId = const Value.absent(),
                Value<String> fileName = const Value.absent(),
                Value<String> pdfSha256 = const Value.absent(),
                Value<Uint8List> compressedPdf = const Value.absent(),
                Value<Uint8List> compressedDocument = const Value.absent(),
                Value<Uint8List> compressedDraft = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PendingImportsCompanion(
                id: id,
                profileId: profileId,
                fileName: fileName,
                pdfSha256: pdfSha256,
                compressedPdf: compressedPdf,
                compressedDocument: compressedDocument,
                compressedDraft: compressedDraft,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String profileId,
                required String fileName,
                required String pdfSha256,
                required Uint8List compressedPdf,
                required Uint8List compressedDocument,
                required Uint8List compressedDraft,
                required int updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => PendingImportsCompanion.insert(
                id: id,
                profileId: profileId,
                fileName: fileName,
                pdfSha256: pdfSha256,
                compressedPdf: compressedPdf,
                compressedDocument: compressedDocument,
                compressedDraft: compressedDraft,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$PendingImportsTable, PendingImportRow>(table),
                  $$PendingImportsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({profileId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (profileId) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.profileId,
                        referencedTable: $$PendingImportsTableReferences
                            ._profileIdTable(db),
                        referencedColumn: $$PendingImportsTableReferences
                            ._profileIdTable(db)
                            .id,
                      ) as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$PendingImportsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $PendingImportsTable,
      PendingImportRow,
      $$PendingImportsTableFilterComposer,
      $$PendingImportsTableOrderingComposer,
      $$PendingImportsTableAnnotationComposer,
      $$PendingImportsTableCreateCompanionBuilder,
      $$PendingImportsTableUpdateCompanionBuilder,
      (PendingImportRow, $$PendingImportsTableReferences),
      PendingImportRow,
      PrefetchHooks Function({bool profileId})
    >;

class $AppDatabaseManager {
  final _$AppDatabase _db;
  $AppDatabaseManager(this._db);
  $$ProfilesTableTableManager get profiles =>
      $$ProfilesTableTableManager(_db, _db.profiles);
  $$AttachmentsTableTableManager get attachments =>
      $$AttachmentsTableTableManager(_db, _db.attachments);
  $$ReportsTableTableManager get reports =>
      $$ReportsTableTableManager(_db, _db.reports);
  $$ObservationsIndexTableTableManager get observationsIndex =>
      $$ObservationsIndexTableTableManager(_db, _db.observationsIndex);
  $$LayoutTemplatesTableTableManager get layoutTemplates =>
      $$LayoutTemplatesTableTableManager(_db, _db.layoutTemplates);
  $$SyncStateTableTableManager get syncState =>
      $$SyncStateTableTableManager(_db, _db.syncState);
  $$MetricMatchRulesTableTableManager get metricMatchRules =>
      $$MetricMatchRulesTableTableManager(_db, _db.metricMatchRules);
  $$VisitPrepsTableTableManager get visitPreps =>
      $$VisitPrepsTableTableManager(_db, _db.visitPreps);
  $$PendingImportsTableTableManager get pendingImports =>
      $$PendingImportsTableTableManager(_db, _db.pendingImports);
}
