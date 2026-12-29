import 'package:phr/core/pdf/pdf_strings.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/pdf_report/domain/pdf_report_models.dart';

abstract class PdfReportRenderer {
  Future<Result<GeneratedPdfReport>> render(
    UnifiedReportData data, {
    PdfReportStrings strings = const PdfReportStrings.english(),
  });
}
