import 'package:equatable/equatable.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phr/core/brand.dart';
import 'package:phr/core/fhir/fhir_provenance.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/core/normalization/unit_preferences_providers.dart';
import 'package:phr/core/pdf/pdf_strings.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/pdf_report/domain/pdf_report_models.dart';
import 'package:phr/features/pdf_report/domain/pdf_report_service.dart';
import 'package:phr/features/pdf_report/domain/pdf_share_port.dart';

final pdfReportServicePortProvider = Provider<PdfReportService?>((ref) => null);

final pdfSharePortProvider = Provider<PdfSharePort?>((ref) => null);

class PdfReportInitArgs extends Equatable {
  const PdfReportInitArgs({
    required this.profileId,
    this.initialMode = PdfReportMode.latestSnapshot,
    this.initialDateRange = PdfReportDateRange.last12Months,
  });

  final String profileId;
  final PdfReportMode initialMode;
  final PdfReportDateRange initialDateRange;

  @override
  List<Object?> get props => [profileId, initialMode, initialDateRange];
}

class PdfReportUiState extends Equatable {
  const PdfReportUiState({
    required this.filter,
    required this.availableFilters,
    this.generatedReport,
    this.isGenerating = false,
    this.isSharing = false,
    this.statusMessage,
    this.statusIsError = false,
  });

  final PdfReportFilter filter;
  final PdfReportAvailableFilters availableFilters;
  final GeneratedPdfReport? generatedReport;
  final bool isGenerating;
  final bool isSharing;
  final String? statusMessage;
  final bool statusIsError;

  PdfReportUiState copyWith({
    PdfReportFilter? filter,
    PdfReportAvailableFilters? availableFilters,
    GeneratedPdfReport? generatedReport,
    bool clearGeneratedReport = false,
    bool? isGenerating,
    bool? isSharing,
    String? statusMessage,
    bool clearStatusMessage = false,
    bool? statusIsError,
  }) {
    return PdfReportUiState(
      filter: filter ?? this.filter,
      availableFilters: availableFilters ?? this.availableFilters,
      generatedReport: clearGeneratedReport
          ? null
          : (generatedReport ?? this.generatedReport),
      isGenerating: isGenerating ?? this.isGenerating,
      isSharing: isSharing ?? this.isSharing,
      statusMessage: clearStatusMessage
          ? null
          : (statusMessage ?? this.statusMessage),
      statusIsError: statusIsError ?? this.statusIsError,
    );
  }

  @override
  List<Object?> get props => [
    filter,
    availableFilters,
    generatedReport,
    isGenerating,
    isSharing,
    statusMessage,
    statusIsError,
  ];
}

class PdfReportController extends AsyncNotifier<PdfReportUiState> {
  PdfReportController(this.args);

  final PdfReportInitArgs args;

  bool _disposed = false;

  @override
  Future<PdfReportUiState> build() async {
    _disposed = false;
    ref.onDispose(() => _disposed = true);
    final service = ref.watch(pdfReportServicePortProvider);
    final initialFilter = PdfReportFilter(
      profileId: args.profileId,
      mode: args.initialMode,
      dateRange: args.initialDateRange,
    );
    if (service == null) {
      return PdfReportUiState(
        filter: initialFilter,
        availableFilters: const PdfReportAvailableFilters(
          sourceTypes: {},
          metrics: [],
        ),
      );
    }

    final filtersResult = await service.loadAvailableFilters(args.profileId);
    final available = switch (filtersResult) {
      Success<PdfReportAvailableFilters>(value: final value) => value,
      Failure<PdfReportAvailableFilters>(error: final error) => throw error,
    };

    return PdfReportUiState(filter: initialFilter, availableFilters: available);
  }

  void setMode(PdfReportMode mode) {
    final current = state.value;
    if (current == null || current.isGenerating) return;
    state = AsyncData(
      current.copyWith(
        filter: current.filter.copyWith(mode: mode),
        clearGeneratedReport: true,
        clearStatusMessage: true,
      ),
    );
  }

  void setDateRange(
    PdfReportDateRange dateRange, {
    DateTime? customStart,
    DateTime? customEnd,
  }) {
    final current = state.value;
    if (current == null || current.isGenerating) return;
    state = AsyncData(
      current.copyWith(
        filter: current.filter.copyWith(
          dateRange: dateRange,
          customStart: customStart,
          customEnd: customEnd,
          clearCustomStart: dateRange != PdfReportDateRange.custom,
          clearCustomEnd: dateRange != PdfReportDateRange.custom,
        ),
        clearGeneratedReport: true,
        clearStatusMessage: true,
      ),
    );
  }

  void toggleSourceType(RecordSourceType sourceType) {
    final current = state.value;
    if (current == null || current.isGenerating) return;
    final nextSet = _toggleInclusionSet(
      current: current.filter.includedSourceTypes,
      allItems: current.availableFilters.sourceTypes.toSet(),
      item: sourceType,
    );
    state = AsyncData(
      current.copyWith(
        filter: current.filter.copyWith(includedSourceTypes: nextSet),
        clearGeneratedReport: true,
        clearStatusMessage: true,
      ),
    );
  }

  void toggleCanonicalCode(String code) {
    final current = state.value;
    if (current == null || current.isGenerating) return;
    final allCodes = {
      for (final m in current.availableFilters.metrics) m.canonicalCode,
    };
    final nextSet = _toggleInclusionSet(
      current: current.filter.includedCanonicalCodes,
      allItems: allCodes,
      item: code,
    );
    state = AsyncData(
      current.copyWith(
        filter: current.filter.copyWith(includedCanonicalCodes: nextSet),
        clearGeneratedReport: true,
        clearStatusMessage: true,
      ),
    );
  }

  static Set<T> _toggleInclusionSet<T>({
    required Set<T> current,
    required Set<T> allItems,
    required T item,
  }) {
    final nextSet = Set<T>.from(current);
    if (nextSet.isEmpty) {
      if (allItems.length > 1) {
        nextSet
          ..addAll(allItems)
          ..remove(item);
      } else {
        nextSet.add(item);
      }
    } else if (nextSet.contains(item)) {
      nextSet.remove(item);
    } else {
      nextSet.add(item);
      if (allItems.isNotEmpty && nextSet.length >= allItems.length) {
        nextSet.clear();
      }
    }
    return nextSet;
  }

  void clearMetricSelection() {
    final current = state.value;
    if (current == null || current.isGenerating) return;
    state = AsyncData(
      current.copyWith(
        filter: current.filter.copyWith(includedCanonicalCodes: const {}),
        clearGeneratedReport: true,
        clearStatusMessage: true,
      ),
    );
  }

  void setOutOfRangeOnly(bool value) {
    final current = state.value;
    if (current == null || current.isGenerating) return;
    state = AsyncData(
      current.copyWith(
        filter: current.filter.copyWith(includeOutOfRangeOnly: value),
        clearGeneratedReport: true,
        clearStatusMessage: true,
      ),
    );
  }

  Future<void> generate({
    PdfReportStrings strings = const PdfReportStrings.english(),
    AppLocalizations? l10n,
  }) async {
    final current = state.value;
    final service = ref.read(pdfReportServicePortProvider);
    if (current == null || service == null || current.isGenerating) return;

    final targetFilter = current.filter;
    state = AsyncData(
      current.copyWith(isGenerating: true, clearStatusMessage: true),
    );

    final prefs = ref.read(effectiveUnitPreferencesProvider);
    final result = await service.generateReport(
      filter: targetFilter,
      preferences: prefs,
      strings: strings,
    );
    if (_disposed) return;

    final latest = state.value ?? current;
    if (latest.filter != targetFilter) {
      if (latest.isGenerating) {
        state = AsyncData(latest.copyWith(isGenerating: false));
      }
      return;
    }

    switch (result) {
      case Success<GeneratedPdfReport>(value: final report):
        final modeLabel = l10n == null
            ? report.data.mode.label
            : switch (report.data.mode) {
                PdfReportMode.latestSnapshot =>
                  l10n.pdfReportModeLatestSnapshot,
                PdfReportMode.trendSummary => l10n.pdfReportModeTrendSummary,
              };
        state = AsyncData(
          latest.copyWith(
            generatedReport: report,
            isGenerating: false,
            statusMessage: l10n != null
                ? l10n.pdfReportGeneratedSuccess(report.pageCount, modeLabel)
                : 'Generated ${report.pageCount}-page ${report.data.mode.label} PDF.',
            statusIsError: false,
          ),
        );
      case Failure<GeneratedPdfReport>(error: final error):
        state = AsyncData(
          latest.copyWith(
            isGenerating: false,
            statusMessage: l10n != null
                ? error.localizedMessage(l10n)
                : error.message,
            statusIsError: true,
          ),
        );
    }
  }

  Future<void> savePdf({AppLocalizations? l10n}) async {
    final current = state.value;
    final report = current?.generatedReport;
    final sharePort = ref.read(pdfSharePortProvider);
    if (current == null ||
        report == null ||
        sharePort == null ||
        current.isSharing) {
      return;
    }

    state = AsyncData(
      current.copyWith(isSharing: true, clearStatusMessage: true),
    );

    final result = await sharePort.savePdf(
      suggestedFileName: report.fileName,
      bytes: report.bytes,
    );
    if (_disposed) return;
    final latest = state.value ?? current;
    switch (result) {
      case Success<String?>(value: final savedPath):
        state = AsyncData(
          latest.copyWith(
            isSharing: false,
            statusMessage: savedPath != null
                ? (l10n != null
                      ? l10n.pdfReportSavedTo(savedPath)
                      : 'Saved PDF to $savedPath.')
                : (l10n != null
                      ? l10n.pdfReportSaveCancelled
                      : 'Save cancelled.'),
            statusIsError: false,
          ),
        );
      case Failure<String?>(error: final error):
        state = AsyncData(
          latest.copyWith(
            isSharing: false,
            statusMessage: l10n != null
                ? error.localizedMessage(l10n)
                : error.message,
            statusIsError: true,
          ),
        );
    }
  }

  Future<void> sharePdf({AppLocalizations? l10n}) async {
    final current = state.value;
    final report = current?.generatedReport;
    final sharePort = ref.read(pdfSharePortProvider);
    if (current == null ||
        report == null ||
        sharePort == null ||
        current.isSharing) {
      return;
    }

    state = AsyncData(
      current.copyWith(isSharing: true, clearStatusMessage: true),
    );

    final result = await sharePort.sharePdf(
      fileName: report.fileName,
      bytes: report.bytes,
      subject:
          '${Brand.name} ${report.data.mode.label} - ${report.data.profileName}',
    );
    if (_disposed) return;
    final latest = state.value ?? current;
    switch (result) {
      case Success<bool>(value: final shared):
        state = AsyncData(
          latest.copyWith(
            isSharing: false,
            statusMessage: shared
                ? (l10n != null
                      ? l10n.pdfReportSharedSheet(report.fileName)
                      : 'Opened share sheet for ${report.fileName}.')
                : (l10n != null
                      ? l10n.pdfReportShareCancelled
                      : 'Share cancelled.'),
            statusIsError: false,
          ),
        );
      case Failure<bool>(error: final error):
        state = AsyncData(
          latest.copyWith(
            isSharing: false,
            statusMessage: l10n != null
                ? error.localizedMessage(l10n)
                : error.message,
            statusIsError: true,
          ),
        );
    }
  }
}

final pdfReportControllerProvider = AsyncNotifierProvider.autoDispose
    .family<PdfReportController, PdfReportUiState, PdfReportInitArgs>(
      PdfReportController.new,
    );
