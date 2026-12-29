import 'dart:typed_data';

import 'package:equatable/equatable.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/ingestion/domain/pdf_document_models.dart';
import 'package:phr/features/parsing/domain/parsed_report_draft.dart';

class PendingImportDraftState extends Equatable {
  const PendingImportDraftState({
    required this.draft,
    required this.retainPdf,
    required this.filterLowConfidenceOnly,
    required this.nextManualIdCounter,
    required this.savedMatchCount,
  });

  final ParsedReportDraft draft;
  final bool retainPdf;
  final bool filterLowConfidenceOnly;
  final int nextManualIdCounter;
  final int savedMatchCount;

  @override
  List<Object?> get props => [
    draft,
    retainPdf,
    filterLowConfidenceOnly,
    nextManualIdCounter,
    savedMatchCount,
  ];
}

class PendingImportSession extends Equatable {
  const PendingImportSession({
    required this.profileId,
    required this.fileName,
    required this.pdfBytes,
    required this.document,
    required this.draftState,
    required this.updatedAt,
  });

  final String profileId;
  final String fileName;
  final Uint8List pdfBytes;
  final IngestedPdfDocument document;
  final PendingImportDraftState draftState;
  final DateTime updatedAt;

  @override
  List<Object?> get props => [
    profileId,
    fileName,
    pdfBytes,
    document,
    draftState,
    updatedAt,
  ];
}

abstract class PendingImportStore {
  Future<Result<PendingImportSession?>> load();

  Future<Result<void>> save(PendingImportSession session);

  Future<Result<void>> updateDraft(PendingImportDraftState draftState);

  Future<Result<void>> clear();
}
