import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:phr/core/brand.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/pdf/pdf_strings.dart';
import 'package:phr/core/pdf/pdf_styles.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/explanations/domain/facts_document.dart';
import 'package:phr/features/visit_prep/domain/visit_prep_models.dart';
import 'package:phr/features/visit_prep/domain/visit_prep_service.dart';

/// Renders the visit preparation with the styles of the health summary PDF.
/// Sections without content are left out.
class PwVisitPdfRenderer implements VisitPdfRenderer {
  const PwVisitPdfRenderer();

  @override
  Future<Result<GeneratedVisitPdf>> render(
    VisitPdfData data, {
    VisitPdfStrings strings = const VisitPdfStrings.english(),
  }) async {
    try {
      final doc = pw.Document(
        title: PdfStyle.safe(strings.docTitle(data.profileName)),
        author: Brand.name,
      );
      doc.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.fromLTRB(30, 22, 30, 24),
          footer: (context) => PdfStyle.footer(
            context,
            generatedByText: strings.footerGeneratedBy,
            pageOfTotal: strings.footerPageOfTotal,
          ),
          build: (context) => [
            _header(data, strings),
            if (data.changes.isNotEmpty)
              ..._section(strings.sectionWhatChanged, [
                _changesTable(data, strings),
              ]),
            if (data.newOutOfRange.isNotEmpty)
              ..._section(strings.sectionNewResults, [
                _newResultsTable(data, strings),
              ]),
            if (data.betweenVisits.isNotEmpty || data.gaps.isNotEmpty)
              ..._section(strings.sectionBetweenVisits, [
                if (data.betweenVisits.isNotEmpty) _betweenTable(data, strings),
                for (final gap in data.gaps)
                  _text(visitGapText(gap, template: strings.gapTemplate)),
              ]),
            if (data.questions.isNotEmpty)
              ..._section(strings.sectionQuestions, [
                for (var i = 0; i < data.questions.length; i++)
                  pw.Padding(
                    padding: const pw.EdgeInsets.only(bottom: 4),
                    child: _text('${i + 1}. ${data.questions[i]}'),
                  ),
              ]),
            if (data.notes.isNotEmpty)
              ..._section(strings.sectionNotes, [
                for (final line in data.notes.split('\n')) _text(line),
              ]),
          ],
        ),
      );
      final bytes = await doc.save();
      return Success(
        GeneratedVisitPdf(
          bytes: Uint8List.fromList(bytes),
          fileName: visitPdfFileName(data.profileName, data.visitDate),
        ),
      );
    } catch (error) {
      return Failure(
        ParsingFailure(
          'Failed to generate the visit PDF: $error',
          cause: error,
          code: AppFailureCode.visitPdfGenerateFailed,
          params: {'error': '$error'},
        ),
      );
    }
  }

  pw.Widget _text(String value, {bool muted = false, double size = 9.5}) =>
      pw.Text(
        PdfStyle.safe(value),
        style: pw.TextStyle(
          fontSize: size,
          color: muted ? PdfStyle.muted : PdfStyle.text,
        ),
      );

  pw.Widget _header(VisitPdfData data, VisitPdfStrings strings) => pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    children: [
      pw.Container(height: 3, color: PdfStyle.primary),
      pw.SizedBox(height: 8),
      pw.Text(
        PdfStyle.safe(strings.eyebrow),
        style: const pw.TextStyle(
          fontSize: 7.8,
          fontWeight: pw.FontWeight.bold,
          color: PdfStyle.primary,
          letterSpacing: 1.0,
        ),
      ),
      pw.SizedBox(height: 2),
      pw.Text(
        PdfStyle.safe(data.profileName),
        style: const pw.TextStyle(
          fontSize: 17,
          fontWeight: pw.FontWeight.bold,
          color: PdfStyle.text,
        ),
      ),
      pw.SizedBox(height: 3),
      _text(
        '${strings.visitDateLabel}: ${formatFactDate(data.visitDate, locale: strings.locale)}',
        muted: true,
      ),
      _text(
        '${strings.coveringLabel}: ${formatFactDate(data.period.start, locale: strings.locale)} - '
        '${formatFactDate(data.period.end, locale: strings.locale)}',
        muted: true,
      ),
    ],
  );

  List<pw.Widget> _section(String title, List<pw.Widget> children) => [
    pw.SizedBox(height: 14),
    pw.Container(
      padding: const pw.EdgeInsets.only(bottom: 3),
      decoration: const pw.BoxDecoration(
        border: pw.Border(
          bottom: pw.BorderSide(color: PdfStyle.border, width: 0.8),
        ),
      ),
      child: pw.Text(
        title.toUpperCase(),
        style: const pw.TextStyle(
          fontSize: 9,
          fontWeight: pw.FontWeight.bold,
          color: PdfStyle.primary,
        ),
      ),
    ),
    pw.SizedBox(height: 6),
    ...children,
  ];

  pw.Widget _changesTable(
    VisitPdfData data,
    VisitPdfStrings strings,
  ) => pw.Table(
    border: pw.TableBorder.all(color: PdfStyle.border, width: 0.5),
    columnWidths: {
      0: const pw.FlexColumnWidth(2),
      1: const pw.FlexColumnWidth(2),
      2: const pw.FlexColumnWidth(2),
      3: const pw.FlexColumnWidth(1),
    },
    children: [
      pw.TableRow(
        decoration: const pw.BoxDecoration(color: PdfStyle.surfaceAlt),
        children: [
          PdfStyle.headerCell(strings.colTest),
          PdfStyle.headerCell(strings.colPrevious),
          PdfStyle.headerCell(strings.colLatest),
          PdfStyle.headerCell(strings.colStatus),
        ],
      ),
      for (final c in data.changes)
        pw.TableRow(
          children: [
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                PdfStyle.cell(c.test, bold: true),
                for (final line in c.context)
                  pw.Padding(
                    padding: const pw.EdgeInsets.fromLTRB(6, 0, 6, 3),
                    child: _text(
                      PdfStyle.humanizeUnits(line),
                      muted: true,
                      size: 7,
                    ),
                  ),
              ],
            ),
            PdfStyle.cell(
              '${PdfStyle.humanizeUnits(c.previous.valueWithUnit)} (${formatFactDate(c.previous.date, locale: strings.locale)})',
            ),
            PdfStyle.cell(
              '${PdfStyle.humanizeUnits(c.latest.valueWithUnit)} (${formatFactDate(c.latest.date, locale: strings.locale)})',
            ),
            PdfStyle.cell(_statusText(c.latest.status, strings)),
          ],
        ),
    ],
  );

  String _statusText(ResultStatus status, VisitPdfStrings strings) =>
      switch (status) {
        ResultStatus.criticalLow => strings.statusCritLow,
        ResultStatus.low => strings.statusLow,
        ResultStatus.criticalHigh => strings.statusCritHigh,
        ResultStatus.high => strings.statusHigh,
        ResultStatus.abnormal => strings.statusAbnormal,
        ResultStatus.normal => strings.statusNormal,
        ResultStatus.unknown => strings.statusNoRange,
      };

  pw.Widget _newResultsTable(
    VisitPdfData data,
    VisitPdfStrings strings,
  ) => pw.Table(
    border: pw.TableBorder.all(color: PdfStyle.border, width: 0.5),
    columnWidths: {
      0: const pw.FlexColumnWidth(2),
      1: const pw.FlexColumnWidth(2),
      2: const pw.FlexColumnWidth(2),
      3: const pw.FlexColumnWidth(1),
    },
    children: [
      pw.TableRow(
        decoration: const pw.BoxDecoration(color: PdfStyle.surfaceAlt),
        children: [
          PdfStyle.headerCell(strings.colTest),
          PdfStyle.headerCell(strings.colResult),
          PdfStyle.headerCell(strings.colRange),
          PdfStyle.headerCell(strings.colStatus),
        ],
      ),
      for (final r in data.newOutOfRange)
        pw.TableRow(
          children: [
            PdfStyle.cell(r.test, bold: true),
            PdfStyle.cell(
              '${PdfStyle.humanizeUnits(r.latest.valueWithUnit)} (${formatFactDate(r.latest.date, locale: strings.locale)})',
            ),
            PdfStyle.cell(PdfStyle.humanizeUnits(r.latest.range)),
            PdfStyle.cell(_statusText(r.latest.status, strings)),
          ],
        ),
    ],
  );

  pw.Widget _betweenTable(VisitPdfData data, VisitPdfStrings strings) =>
      pw.Table(
        border: pw.TableBorder.all(color: PdfStyle.border, width: 0.5),
        children: [
          pw.TableRow(
            decoration: const pw.BoxDecoration(color: PdfStyle.surfaceAlt),
            children: [
              for (final h in [
                strings.colMetric,
                strings.colAverage,
                strings.colMin,
                strings.colMax,
                strings.colDays,
              ])
                PdfStyle.headerCell(h),
            ],
          ),
          for (final m in data.betweenVisits)
            pw.TableRow(
              children: [
                PdfStyle.cell(m.metric, bold: true),
                PdfStyle.cell(
                  PdfStyle.humanizeUnits(visitValueWithUnit(m.average, m.unit)),
                ),
                PdfStyle.cell(
                  PdfStyle.humanizeUnits(visitValueWithUnit(m.min, m.unit)),
                ),
                PdfStyle.cell(
                  PdfStyle.humanizeUnits(visitValueWithUnit(m.max, m.unit)),
                ),
                PdfStyle.cell('${m.days}'),
              ],
            ),
        ],
      );
}
