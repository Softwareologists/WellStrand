import 'package:phr/core/brand.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/core/pdf/pdf_strings.dart';

PdfReportStrings pdfReportStringsFromL10n(AppLocalizations l10n) =>
    PdfReportStrings(
      locale: l10n.localeName,
      footerGeneratedBy: l10n.pdfFooterGeneratedBy(Brand.name),
      footerPageOfTotalTemplate: l10n
          .pdfFooterPageOfTotal(11111, 22222)
          .replaceFirst('11111', '{page}')
          .replaceFirst('22222', '{total}'),
      runningHeaderPrefix: 'PHR | ',
      eyebrow: l10n.pdfReportEyebrow,
      modeLatestSnapshot: l10n.pdfReportModeLatestSnapshot,
      modeTrendSummary: l10n.pdfReportModeTrendSummary,
      periodLabel: l10n.pdfReportPeriodLine('{range}').split(':').first.trim(),
      unitsLabel: l10n.pdfReportUnitsLine('{units}').split(':').first.trim(),
      generatedLabel: l10n
          .pdfReportGeneratedLine('{date}')
          .split(':')
          .first
          .trim(),
      statMetrics: l10n.pdfReportStatMetrics,
      statOutOfRange: l10n.pdfReportStatOutOfRange,
      statOutOfRangeLatest: l10n.pdfReportStatOutOfRangeLatest,
      totalReadingsInPeriodSuffix: l10n
          .pdfReportStatTotalReadingsInPeriod(11111)
          .replaceFirst('11111', '')
          .trim(),
      statReadingsInPeriod: l10n.pdfReportStatReadingsInPeriod,
      statLatestReadings: l10n.pdfReportStatLatestReadings,
      statDataSources: l10n.pdfReportStatDataSources,
      calloutHeaderPrefix: l10n.pdfReportOutOfRangeHeading,
      sourcesHeader: l10n.pdfReportSourcesHeader,
      colSource: l10n.pdfReportColSource,
      colType: l10n.pdfReportColType,
      colReadings: l10n.pdfReportColReadings,
      colDateCoverage: l10n.pdfReportColDateCoverage,
      colMetric: l10n.pdfReportColMetric,
      colLatestValue: l10n.pdfReportColLatestValue,
      colReference: l10n.pdfReportColReference,
      colStatus: l10n.pdfReportColStatus,
      colDate: l10n.pdfReportColDate,
      colValue: l10n.pdfReportColValue,
      emptyTitle: l10n.pdfReportEmptyTitle,
      emptyBodyTemplate: l10n.pdfReportEmptyBody('{range}', '{profileName}'),
      convertedToPrefix: l10n.pdfReportConvertedTo('').trim(),
      showingLatestReadingsTemplate: l10n
          .pdfReportShowingLatestReadings(11111, 22222)
          .replaceFirst('11111', '{shown}')
          .replaceFirst('22222', '{total}'),
      origPrefix: l10n.pdfReportOrigPrefix('').trim(),
      statLatest: l10n.pdfReportStatLatest,
      statMin: l10n.pdfReportStatMin,
      statMax: l10n.pdfReportStatMax,
      statAvg: l10n.pdfReportStatAvg,
      statVsPrev: l10n.pdfReportStatVsPrev,
      legendNormalRange: l10n.pdfReportLegendNormalRange,
      legendNormal: l10n.pdfReportLegendNormal,
      legendOutOfRange: l10n.pdfReportLegendOutOfRange,
      statusCritHigh: l10n.pdfReportStatusCritHigh,
      statusCritLow: l10n.pdfReportStatusCritLow,
      statusHigh: l10n.pdfReportStatusHigh,
      statusLow: l10n.pdfReportStatusLow,
      statusAbnormal: l10n.pdfReportStatusAbnormal,
      statusNormal: l10n.pdfReportStatusNormal,
      statusFlagged: l10n.pdfReportStatusFlagged,
      dobPrefix: l10n.pdfReportDobLabel('').trim(),
      metricSingular: l10n.profilesMetricCount(1),
      metricPlural: l10n.profilesMetricCount(2).replaceFirst('2', '{count}'),
    );

VisitPdfStrings visitPdfStringsFromL10n(AppLocalizations l10n) =>
    VisitPdfStrings(
      locale: l10n.localeName,
      footerGeneratedBy: l10n.pdfFooterGeneratedBy(Brand.name),
      footerPageOfTotalTemplate: l10n
          .pdfFooterPageOfTotal(11111, 22222)
          .replaceFirst('11111', '{page}')
          .replaceFirst('22222', '{total}'),
      eyebrow: l10n.visitPdfEyebrow,
      visitDateLabel: l10n.visitPdfVisitDateLine('').split(':').first.trim(),
      coveringLabel: l10n.visitPdfCoveringLine('', '').split(':').first.trim(),
      sectionWhatChanged: l10n.visitPrepWhatChangedTitle,
      sectionNewResults: l10n.visitPdfSectionNewResults,
      sectionBetweenVisits: l10n.visitPrepBetweenVisitsTitle,
      sectionQuestions: l10n.visitPrepQuestionsTitle,
      sectionNotes: l10n.visitPrepNotesTitle,
      colTest: l10n.visitPdfColTest,
      colResult: l10n.visitPdfColResult,
      colRange: l10n.visitPdfColRange,
      colPrevious: l10n.visitPdfColPrevious,
      colLatest: l10n.visitPdfColLatest,
      colStatus: l10n.pdfReportColStatus,
      colMetric: l10n.pdfReportColMetric,
      colAverage: l10n.visitPdfColAverage,
      colMin: l10n.visitPdfColMin,
      colMax: l10n.visitPdfColMax,
      colDays: l10n.visitPdfColDays,
      statusCritLow: l10n.visitPdfStatusCritLow,
      statusCritHigh: l10n.visitPdfStatusCritHigh,
      statusLow: l10n.pdfReportStatusLow,
      statusHigh: l10n.pdfReportStatusHigh,
      statusAbnormal: l10n.pdfReportStatusAbnormal,
      statusNormal: l10n.pdfReportStatusNormal,
      statusNoRange: l10n.visitPdfStatusNoRange,
      gapTemplate: l10n.visitPdfGapText('{metric}', '{date}'),
      docTitleTemplate: l10n.visitPdfDocTitle(Brand.name, '{profileName}'),
      shareSubject: l10n.visitPrepPdfShareSubject,
    );
