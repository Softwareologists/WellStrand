import 'dart:typed_data';

import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/fhir/fhir_record_repository.dart';
import 'package:phr/core/fhir/fhir_resources.dart';
import 'package:phr/core/fhir/fhir_types.dart';
import 'package:phr/core/normalization/loinc_knowledge_base.dart';
import 'package:phr/core/normalization/clinical_panel_order.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/storage/attachment_store.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/ingestion/domain/pdf_document_models.dart';
import 'package:phr/features/ingestion/domain/pdf_engine.dart';
import 'package:phr/features/records/domain/records_models.dart';

class RecordsService {
  RecordsService({
    required this.recordRepository,
    required this.metricNormalizer,
    this.attachmentStore,
    this.pdfEngine,
    this.knowledgeBase,
    DateTime Function()? nowProvider,
  }) : _nowProvider = nowProvider ?? DateTime.now;

  final LoincKnowledgeBase? knowledgeBase;

  static const List<String> _monthNames = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  final FhirRecordRepository recordRepository;
  final MetricNormalizer metricNormalizer;
  final AttachmentStore? attachmentStore;
  final PdfEngine? pdfEngine;
  final DateTime Function() _nowProvider;

  Future<Result<List<RecordTimelineEntry>>> loadTimeline(
    String profileId,
  ) async {
    final reportsResult = await recordRepository.listReportsForProfile(
      profileId,
    );
    if (reportsResult is Failure<List<FhirDiagnosticReport>>) {
      return Failure(reportsResult.error);
    }
    final obsResult = await recordRepository.listObservationsForProfile(
      profileId,
    );
    if (obsResult is Failure<List<IndexedObservation>>) {
      return Failure(obsResult.error);
    }

    final reports =
        (reportsResult as Success<List<FhirDiagnosticReport>>).value;
    final observations = (obsResult as Success<List<IndexedObservation>>).value;

    final obsByReport = <String, List<IndexedObservation>>{};
    for (final obs in observations) {
      final reportId = obs.observation.reportId;
      if (reportId == null || reportId.isEmpty) continue;
      obsByReport.putIfAbsent(reportId, () => <IndexedObservation>[]).add(obs);
    }

    final entries = <RecordTimelineEntry>[];
    for (final report in reports) {
      final reportObs = List<IndexedObservation>.unmodifiable(
        obsByReport[report.id] ?? const <IndexedObservation>[],
      );
      var normalCount = 0;
      var abnormalCount = 0;
      for (final obs in reportObs) {
        if (obs.interpretation == ObservationInterpretation.normal) {
          normalCount += 1;
        } else if (isAbnormalInterpretation(obs.interpretation)) {
          abnormalCount += 1;
        }
      }
      entries.add(
        RecordTimelineEntry(
          report: report,
          observations: reportObs,
          normalCount: normalCount,
          abnormalCount: abnormalCount,
        ),
      );
    }

    entries.sort(
      (a, b) =>
          b.report.effectiveDateTime.compareTo(a.report.effectiveDateTime),
    );
    return Success(entries);
  }

  List<RecordTimelineEntry> filterEntries(
    List<RecordTimelineEntry> entries,
    RecordsSearchFilter filter,
  ) {
    final rawQuery = filter.query.trim();
    final lowerQuery = rawQuery.toLowerCase();
    final normalizedQuery = _normalizeSearchToken(rawQuery);
    final aliasMatchedCodes = rawQuery.isEmpty
        ? const <String>{}
        : metricNormalizer.matchingCanonicalCodes(rawQuery);

    final filtered = <RecordTimelineEntry>[];
    for (final entry in entries) {
      if (filter.sourceType != null &&
          entry.report.provenance.sourceType != filter.sourceType) {
        continue;
      }
      if (filter.flaggedOnly && entry.abnormalCount == 0) {
        continue;
      }
      if (!_matchesDateRange(entry.report.effectiveDateTime, filter)) {
        continue;
      }

      if (rawQuery.isEmpty) {
        filtered.add(entry.withMatchedObservations(const []));
        continue;
      }

      final headerMatches = _reportHeaderMatches(
        entry.report,
        lowerQuery: lowerQuery,
        normalizedQuery: normalizedQuery,
      );
      final matchedObs = <IndexedObservation>[];
      for (final obs in entry.observations) {
        if (_observationMatches(
          obs,
          lowerQuery: lowerQuery,
          normalizedQuery: normalizedQuery,
          aliasMatchedCodes: aliasMatchedCodes,
        )) {
          matchedObs.add(obs);
        }
      }

      if (headerMatches || matchedObs.isNotEmpty) {
        filtered.add(entry.withMatchedObservations(matchedObs));
      }
    }
    return filtered;
  }

  List<RecordMonthGroup> groupByMonth(List<RecordTimelineEntry> entries) {
    final groups = <RecordMonthGroup>[];
    final byKey = <String, List<RecordTimelineEntry>>{};
    final keyOrder = <String>[];

    for (final entry in entries) {
      final local = entry.report.effectiveDateTime.toLocal();
      final key = '${local.year}-${local.month}';
      if (!byKey.containsKey(key)) {
        keyOrder.add(key);
        byKey[key] = <RecordTimelineEntry>[];
      }
      byKey[key]!.add(entry);
    }

    for (final key in keyOrder) {
      final items = byKey[key]!;
      final local = items.first.report.effectiveDateTime.toLocal();
      final label = '${_monthNames[local.month - 1]} ${local.year}';
      groups.add(
        RecordMonthGroup(
          year: local.year,
          month: local.month,
          label: label,
          entries: List<RecordTimelineEntry>.unmodifiable(items),
        ),
      );
    }
    return groups;
  }

  Future<Result<ReportDetailData?>> loadReportDetail({
    required String profileId,
    required String reportId,
  }) async {
    final loaded = await recordRepository.getReportWithObservations(
      reportId,
      profileId: profileId,
    );
    if (loaded is Failure<ReportWithObservations?>) {
      return Failure(loaded.error);
    }
    final data = (loaded as Success<ReportWithObservations?>).value;
    if (data == null) return const Success(null);

    StoredAttachmentMeta? attachmentMeta;
    final sha = data.report.attachmentSha256;
    if (sha != null && sha.isNotEmpty && attachmentStore != null) {
      final metaResult = await attachmentStore!.getMetadata(sha);
      if (metaResult is Success<StoredAttachmentMeta?>) {
        attachmentMeta = metaResult.value;
      }
    }

    var normalCount = 0;
    var abnormalCount = 0;
    final byPanel = <String, List<IndexedObservation>>{};
    for (final obs in data.observations) {
      if (obs.interpretation == ObservationInterpretation.normal) {
        normalCount += 1;
      } else if (isAbnormalInterpretation(obs.interpretation)) {
        abnormalCount += 1;
      }
      final panelName = _resolvePanelName(obs);
      byPanel.putIfAbsent(panelName, () => <IndexedObservation>[]).add(obs);
    }

    final sortedPanelNames = byPanel.keys.toList()..sort(_comparePanelNames);
    final panels = <ReportObservationPanel>[];
    for (final name in sortedPanelNames) {
      final items = byPanel[name]!;
      panels.add(_buildPanel(name, items));
    }

    return Success(
      ReportDetailData(
        report: data.report,
        observations: List<IndexedObservation>.unmodifiable(data.observations),
        panels: List<ReportObservationPanel>.unmodifiable(panels),
        normalCount: normalCount,
        abnormalCount: abnormalCount,
        attachmentMeta: attachmentMeta,
      ),
    );
  }

  List<ReportObservationPanel> filterPanels(
    List<ReportObservationPanel> panels,
    ReportDetailFilter filter,
  ) {
    if (filter == ReportDetailFilter.all) return panels;

    final filteredPanels = <ReportObservationPanel>[];
    for (final panel in panels) {
      final items = panel.observations.where((obs) {
        final abnormal = isAbnormalInterpretation(obs.interpretation);
        return switch (filter) {
          ReportDetailFilter.all => true,
          ReportDetailFilter.outOfRange => abnormal,
          ReportDetailFilter.normal => !abnormal,
        };
      }).toList();
      if (items.isNotEmpty) {
        filteredPanels.add(_buildPanel(panel.panelName, items));
      }
    }
    return filteredPanels;
  }

  Future<Result<RetainedPdfDocument>> loadRetainedPdf(
    FhirDiagnosticReport report,
  ) async {
    final sha = report.attachmentSha256;
    if (sha == null || sha.isEmpty) {
      return const Failure(
        ValidationFailure(
          'Original PDF was not retained for this report.',
          code: AppFailureCode.pdfNotRetained,
        ),
      );
    }
    final store = attachmentStore;
    final engine = pdfEngine;
    if (store == null || engine == null) {
      return const Failure(
        StorageFailure(
          'PDF viewer is unavailable in this configuration.',
          code: AppFailureCode.pdfViewerUnavailable,
        ),
      );
    }

    final bytesResult = await store.get(sha);
    if (bytesResult is Failure<Uint8List>) {
      return Failure(bytesResult.error);
    }
    final pdfBytes = (bytesResult as Success<Uint8List>).value;

    final pagesResult = await engine.extractPages(pdfBytes);
    if (pagesResult is Failure<List<IngestedPdfPage>>) {
      return Failure(pagesResult.error);
    }
    final pages = (pagesResult as Success<List<IngestedPdfPage>>).value;

    return Success(
      RetainedPdfDocument(
        fileName: '${report.title}.pdf',
        sizeBytes: pdfBytes.length,
        pageCount: pages.isEmpty ? 1 : pages.length,
        pdfBytes: pdfBytes,
      ),
    );
  }

  Future<Result<RenderedPagePreview>> renderRetainedPdfPage({
    required Uint8List pdfBytes,
    required int pageNumber,
    int targetDpi = 150,
  }) {
    final engine = pdfEngine;
    if (engine == null) {
      return Future.value(
        const Failure(
          StorageFailure(
            'PDF viewer is unavailable in this configuration.',
            code: AppFailureCode.pdfViewerUnavailable,
          ),
        ),
      );
    }
    return engine.renderPage(
      pdfBytes,
      pageNumber: pageNumber,
      targetDpi: targetDpi,
    );
  }

  bool _matchesDateRange(
    DateTime effectiveDateTime,
    RecordsSearchFilter filter,
  ) {
    if (filter.dateRange == RecordsDateRange.any) return true;
    final now = _nowProvider().toUtc();
    final date = effectiveDateTime.toUtc();

    switch (filter.dateRange) {
      case RecordsDateRange.any:
        return true;
      case RecordsDateRange.last30Days:
        final cutoff = now.subtract(const Duration(days: 30));
        return !date.isBefore(cutoff);
      case RecordsDateRange.last6Months:
        final cutoff = _subtractMonths(now, 6);
        return !date.isBefore(cutoff);
      case RecordsDateRange.lastYear:
        final cutoff = _subtractMonths(now, 12);
        return !date.isBefore(cutoff);
      case RecordsDateRange.custom:
        final localDate = effectiveDateTime.toLocal();
        final start = filter.customStartDate;
        if (start != null) {
          final startFloor = DateTime(start.year, start.month, start.day);
          if (localDate.isBefore(startFloor)) return false;
        }
        final end = filter.customEndDate;
        if (end != null) {
          final endCeil = DateTime(
            end.year,
            end.month,
            end.day,
            23,
            59,
            59,
            999,
          );
          if (localDate.isAfter(endCeil)) return false;
        }
        return true;
    }
  }

  static DateTime _subtractMonths(DateTime utcNow, int months) {
    final totalMonths = (utcNow.year * 12) + (utcNow.month - 1) - months;
    final targetYear = totalMonths ~/ 12;
    final targetMonth = (totalMonths % 12) + 1;
    final lastDayOfMonth = DateTime.utc(targetYear, targetMonth + 1, 0).day;
    final clampedDay = utcNow.day > lastDayOfMonth
        ? lastDayOfMonth
        : utcNow.day;
    return DateTime.utc(
      targetYear,
      targetMonth,
      clampedDay,
      utcNow.hour,
      utcNow.minute,
      utcNow.second,
    );
  }

  bool _reportHeaderMatches(
    FhirDiagnosticReport report, {
    required String lowerQuery,
    required String normalizedQuery,
  }) {
    final candidates = [
      report.title,
      report.provenance.sourceName,
      recordSourceTypeLabel(report.provenance.sourceType),
      report.provenance.sourceType.wireValue,
    ];
    for (final candidate in candidates) {
      if (_containsQuery(candidate, lowerQuery, normalizedQuery)) {
        return true;
      }
    }
    return false;
  }

  bool _observationMatches(
    IndexedObservation obs, {
    required String lowerQuery,
    required String normalizedQuery,
    required Set<String> aliasMatchedCodes,
  }) {
    if (aliasMatchedCodes.contains(obs.canonicalCode.toLowerCase())) {
      return true;
    }
    final candidates = [
      obs.canonicalDisplayName,
      obs.canonicalCode,
      obs.observation.code.text,
      obs.observation.valueString,
    ];
    for (final candidate in candidates) {
      if (candidate != null &&
          _containsQuery(candidate, lowerQuery, normalizedQuery)) {
        return true;
      }
    }
    final aliases = metricNormalizer.aliasesForCode(obs.canonicalCode);
    for (final alias in aliases) {
      if (_containsQuery(alias, lowerQuery, normalizedQuery)) {
        return true;
      }
    }
    return false;
  }

  String _resolvePanelName(IndexedObservation obs) => resolvePanelName(
    definition: metricNormalizer.definitionForCode(obs.canonicalCode),
    sectionPanel: obs.sectionPanel,
    loincClass: knowledgeBase?.byCode(obs.canonicalCode)?.loincClass,
    category: obs.observation.category,
  );

  static int _comparePanelNames(String a, String b) =>
      compareClinicalPanelNames(a, b);

  static ReportObservationPanel _buildPanel(
    String name,
    List<IndexedObservation> observations,
  ) {
    var normalCount = 0;
    var abnormalCount = 0;
    for (final obs in observations) {
      if (obs.interpretation == ObservationInterpretation.normal) {
        normalCount += 1;
      } else if (isAbnormalInterpretation(obs.interpretation)) {
        abnormalCount += 1;
      }
    }
    return ReportObservationPanel(
      panelName: name,
      observations: List<IndexedObservation>.unmodifiable(observations),
      normalCount: normalCount,
      abnormalCount: abnormalCount,
    );
  }

  static bool _containsQuery(
    String value,
    String lowerQuery,
    String normalizedQuery,
  ) {
    if (lowerQuery.isNotEmpty && value.toLowerCase().contains(lowerQuery)) {
      return true;
    }
    if (normalizedQuery.isNotEmpty &&
        _normalizeSearchToken(value).contains(normalizedQuery)) {
      return true;
    }
    return false;
  }

  static String _normalizeSearchToken(String text) {
    return text.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
  }
}
