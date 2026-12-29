import 'package:phr/core/normalization/unit_preferences.dart';
import 'package:phr/core/pdf/pdf_strings.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/pdf_report/domain/pdf_report_models.dart';
import 'package:phr/features/pdf_report/domain/pdf_report_renderer.dart';
import 'package:phr/features/pdf_report/domain/unified_report_aggregator.dart';

class PdfReportService {
  const PdfReportService({required this.aggregator, required this.renderer});

  final UnifiedReportAggregator aggregator;
  final PdfReportRenderer renderer;

  Future<Result<PdfReportAvailableFilters>> loadAvailableFilters(
    String profileId,
  ) {
    return aggregator.loadAvailableFilters(profileId);
  }

  Future<Result<GeneratedPdfReport>> generateReport({
    required PdfReportFilter filter,
    required UnitPreferences preferences,
    PdfReportStrings strings = const PdfReportStrings.english(),
  }) async {
    final dataResult = await aggregator.aggregate(
      filter: filter,
      preferences: preferences,
    );
    if (dataResult is Failure<UnifiedReportData>) {
      return Failure(dataResult.error);
    }
    final data = (dataResult as Success<UnifiedReportData>).value;
    return renderer.render(data, strings: strings);
  }
}
