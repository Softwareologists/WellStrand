part of 'pw_pdf_report_renderer.dart';

extension _PwPdfReportSections on PwPdfReportRenderer {
  pw.Widget _buildRunningHeader(
    pw.Context context,
    UnifiedReportData data,
    PdfReportStrings strings,
  ) {
    if (context.pageNumber == 1) {
      return pw.SizedBox.shrink();
    }
    final modeLabel = data.mode == PdfReportMode.latestSnapshot
        ? strings.modeLatestSnapshot
        : strings.modeTrendSummary;
    return pw.Container(
      margin: const pw.EdgeInsets.only(bottom: 8),
      padding: const pw.EdgeInsets.only(bottom: 4),
      decoration: const pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(color: _border, width: 0.8)),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(
            _safe('${strings.runningHeaderPrefix}${modeLabel.toUpperCase()}'),
            style: const pw.TextStyle(
              fontSize: 8.5,
              fontWeight: pw.FontWeight.bold,
              color: _text,
            ),
          ),
          pw.Text(
            _safe('${data.profileName} | ${data.dateRangeLabel}'),
            style: const pw.TextStyle(fontSize: 8.5, color: _muted),
          ),
        ],
      ),
    );
  }

  pw.Widget _buildFooter(pw.Context context, PdfReportStrings strings) =>
      PdfStyle.footer(
        context,
        generatedByText: strings.footerGeneratedBy,
        pageOfTotal: strings.footerPageOfTotal,
      );

  pw.Widget _buildCoverHeader(
    UnifiedReportData data,
    PdfReportStrings strings,
  ) {
    final metaLine = _patientMetaLine(data, strings);
    final modeLabel = data.mode == PdfReportMode.latestSnapshot
        ? strings.modeLatestSnapshot
        : strings.modeTrendSummary;
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        pw.Container(height: 3, color: _primary),
        pw.Container(
          padding: const pw.EdgeInsets.fromLTRB(12, 9, 12, 9),
          decoration: const pw.BoxDecoration(
            color: PdfColors.white,
            border: pw.Border(
              left: pw.BorderSide(color: _border, width: 0.8),
              right: pw.BorderSide(color: _border, width: 0.8),
              bottom: pw.BorderSide(color: _border, width: 0.9),
            ),
          ),
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      _safe(strings.eyebrow),
                      style: const pw.TextStyle(
                        fontSize: 7.8,
                        fontWeight: pw.FontWeight.bold,
                        color: _primary,
                        letterSpacing: 1.0,
                      ),
                    ),
                    pw.SizedBox(height: 2),
                    pw.Text(
                      _safe(data.profileName),
                      style: const pw.TextStyle(
                        fontSize: 17,
                        fontWeight: pw.FontWeight.bold,
                        color: _text,
                      ),
                    ),
                    if (metaLine != null) ...[
                      pw.SizedBox(height: 2),
                      pw.Text(
                        _safe(metaLine),
                        style: const pw.TextStyle(fontSize: 8.8, color: _muted),
                      ),
                    ],
                  ],
                ),
              ),
              pw.SizedBox(width: 14),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Container(
                    padding: const pw.EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2.5,
                    ),
                    decoration: pw.BoxDecoration(
                      color: _surfaceAlt,
                      borderRadius: pw.BorderRadius.circular(3),
                      border: pw.Border.all(color: _border, width: 0.7),
                    ),
                    child: pw.Text(
                      _safe(modeLabel.toUpperCase()),
                      style: const pw.TextStyle(
                        fontSize: 7.8,
                        fontWeight: pw.FontWeight.bold,
                        color: _muted,
                      ),
                    ),
                  ),
                  pw.SizedBox(height: 5),
                  pw.Text(
                    _safe(
                      '${strings.periodLabel}: ${_humanizeDateRange(data.dateRangeLabel, locale: strings.locale)}',
                    ),
                    style: const pw.TextStyle(
                      fontSize: 8.2,
                      fontWeight: pw.FontWeight.bold,
                      color: _text,
                    ),
                  ),
                  pw.SizedBox(height: 1.5),
                  pw.Text(
                    _safe('${strings.unitsLabel}: ${data.unitSystemLabel}'),
                    style: const pw.TextStyle(fontSize: 8, color: _muted),
                  ),
                  pw.SizedBox(height: 1.5),
                  pw.Text(
                    _safe(
                      '${strings.generatedLabel}: ${_formatHumanDate(data.generatedAt, locale: strings.locale)}',
                    ),
                    style: const pw.TextStyle(fontSize: 7.8, color: _muted),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  pw.Widget _buildExecutiveSummaryStrip(
    UnifiedReportData data,
    PdfReportStrings strings,
  ) {
    final hasFlagged = data.flaggedMetricCount > 0;
    final isTrend = data.mode == PdfReportMode.trendSummary;
    final outOfRangeLabel = isTrend
        ? strings.statOutOfRangeLatest
        : strings.statOutOfRange;
    final outOfRangeSub =
        isTrend && data.totalFlaggedReadingCount > data.flaggedMetricCount
        ? '${data.totalFlaggedReadingCount} ${strings.totalReadingsInPeriodSuffix}'
        : null;

    final boxHeight = outOfRangeSub != null ? 50.0 : 44.0;

    return pw.Row(
      children: [
        pw.Expanded(
          child: _summaryStatBox(
            label: strings.statMetrics,
            value: '${data.totalMetricCount}',
            height: boxHeight,
          ),
        ),
        pw.SizedBox(width: 8),
        pw.Expanded(
          child: _summaryStatBox(
            label: outOfRangeLabel,
            value: '${data.flaggedMetricCount}',
            subLabel: outOfRangeSub,
            height: boxHeight,
            bgColor: hasFlagged ? _alertBg : _surfaceAlt,
            valueColor: hasFlagged ? _alertFg : _text,
            borderColor: hasFlagged ? _borderStrong : _border,
            borderWidth: hasFlagged ? 1.4 : 0.7,
          ),
        ),
        pw.SizedBox(width: 8),
        pw.Expanded(
          child: _summaryStatBox(
            label: isTrend
                ? strings.statReadingsInPeriod
                : strings.statLatestReadings,
            value: '${data.totalReadingCount}',
            height: boxHeight,
          ),
        ),
        pw.SizedBox(width: 8),
        pw.Expanded(
          child: _summaryStatBox(
            label: strings.statDataSources,
            value: '${data.sources.length}',
            height: boxHeight,
          ),
        ),
      ],
    );
  }

  pw.Widget _summaryStatBox({
    required String label,
    required String value,
    String? subLabel,
    double height = 44,
    PdfColor bgColor = _surfaceAlt,
    PdfColor valueColor = _text,
    PdfColor borderColor = _border,
    double borderWidth = 0.7,
  }) {
    return pw.Container(
      height: height,
      padding: const pw.EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: pw.BoxDecoration(
        color: bgColor,
        borderRadius: pw.BorderRadius.circular(4),
        border: pw.Border.all(color: borderColor, width: borderWidth),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        mainAxisAlignment: pw.MainAxisAlignment.center,
        children: [
          pw.Text(
            _safe(label.toUpperCase()),
            style: const pw.TextStyle(
              fontSize: 7.0,
              fontWeight: pw.FontWeight.bold,
              color: _muted,
            ),
          ),
          pw.SizedBox(height: 1.5),
          pw.Text(
            _safe(value),
            style: pw.TextStyle(
              fontSize: 13.5,
              fontWeight: pw.FontWeight.bold,
              color: valueColor,
            ),
          ),
          if (subLabel != null) ...[
            pw.SizedBox(height: 1),
            pw.Text(
              _safe(subLabel),
              style: const pw.TextStyle(fontSize: 6.8, color: _muted),
            ),
          ],
        ],
      ),
    );
  }

  List<pw.Widget> _buildOutOfRangeCallout(
    UnifiedReportData data,
    PdfReportStrings strings,
  ) {
    final flagged = [
      for (final panel in data.panels)
        for (final metric in panel.metrics)
          if (metric.latestPoint.isAbnormal) metric,
    ];
    if (flagged.isEmpty) {
      return const [];
    }

    pw.Widget buildRow(PdfReportMetricSection metric) {
      return pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 1.5),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              _safe(
                '[${_statusLabel(metric.latestPoint, strings).toUpperCase()}] ',
              ),
              style: const pw.TextStyle(
                fontSize: 8.3,
                fontWeight: pw.FontWeight.bold,
                color: _alertFg,
              ),
            ),
            pw.Expanded(
              child: pw.RichText(
                text: pw.TextSpan(
                  style: const pw.TextStyle(fontSize: 8.3, color: _text),
                  children: [
                    pw.TextSpan(
                      text: _safe('${metric.displayName}: '),
                      style: const pw.TextStyle(fontWeight: pw.FontWeight.bold),
                    ),
                    pw.TextSpan(
                      text: _safe(
                        _humanizeUnits(metric.latestPoint.formattedWithUnit),
                      ),
                      style: const pw.TextStyle(fontWeight: pw.FontWeight.bold),
                    ),
                    pw.TextSpan(
                      text: _safe(
                        '  (Ref: ${_humanizeUnits(metric.latestPoint.rangeLabel ?? "-")} | '
                        '${_formatHumanDate(metric.latestPoint.date, locale: strings.locale)} | '
                        '${metric.latestPoint.sourceName})',
                      ),
                      style: const pw.TextStyle(color: _muted),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }

    final header = pw.Text(
      _safe('${strings.calloutHeaderPrefix} (${flagged.length})'),
      style: const pw.TextStyle(
        fontSize: 8.2,
        fontWeight: pw.FontWeight.bold,
        color: _alertFg,
        letterSpacing: 0.4,
      ),
    );

    if (flagged.length <= 10) {
      return [
        pw.Container(
          padding: const pw.EdgeInsets.fromLTRB(10, 6, 10, 6),
          decoration: pw.BoxDecoration(
            color: _alertBg,
            borderRadius: pw.BorderRadius.circular(4),
            border: pw.Border.all(color: _borderStrong, width: 1.2),
          ),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              header,
              pw.SizedBox(height: 3),
              for (final metric in flagged) buildRow(metric),
            ],
          ),
        ),
      ];
    }

    return [
      pw.Container(
        padding: const pw.EdgeInsets.fromLTRB(10, 6, 10, 4),
        decoration: const pw.BoxDecoration(
          color: _alertBg,
          border: pw.Border(
            top: pw.BorderSide(color: _borderStrong, width: 1.2),
            left: pw.BorderSide(color: _borderStrong, width: 1.2),
            right: pw.BorderSide(color: _borderStrong, width: 1.2),
          ),
        ),
        child: header,
      ),
      for (var i = 0; i < flagged.length; i++)
        pw.Container(
          padding: const pw.EdgeInsets.fromLTRB(10, 2, 10, 2),
          decoration: pw.BoxDecoration(
            color: _alertBg,
            border: pw.Border(
              left: const pw.BorderSide(color: _borderStrong, width: 1.2),
              right: const pw.BorderSide(color: _borderStrong, width: 1.2),
              bottom: i == flagged.length - 1
                  ? const pw.BorderSide(color: _borderStrong, width: 1.2)
                  : pw.BorderSide.none,
            ),
          ),
          child: buildRow(flagged[i]),
        ),
    ];
  }

  pw.Widget _buildSourcesSection(
    List<PdfReportSourceSummary> sources,
    PdfReportStrings strings,
  ) {
    return pw.Wrap(
      children: [
        pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              _safe(strings.sourcesHeader),
              style: const pw.TextStyle(
                fontSize: 8.2,
                fontWeight: pw.FontWeight.bold,
                color: _text,
                letterSpacing: 0.5,
              ),
            ),
            pw.SizedBox(height: 4),
            pw.Table(
              border: pw.TableBorder.all(color: _border, width: 0.5),
              columnWidths: const {
                0: pw.FlexColumnWidth(2.2),
                1: pw.FlexColumnWidth(1.4),
                2: pw.FlexColumnWidth(0.9),
                3: pw.FlexColumnWidth(1.8),
              },
              children: [
                pw.TableRow(
                  repeat: true,
                  decoration: const pw.BoxDecoration(color: _primaryLight),
                  children: [
                    _tableHeaderCell(strings.colSource),
                    _tableHeaderCell(strings.colType),
                    _tableHeaderCell(
                      strings.colReadings,
                      align: pw.TextAlign.right,
                    ),
                    _tableHeaderCell(strings.colDateCoverage),
                  ],
                ),
                for (var i = 0; i < sources.length; i++)
                  pw.TableRow(
                    decoration: i.isOdd
                        ? const pw.BoxDecoration(color: _surfaceAlt)
                        : const pw.BoxDecoration(color: PdfColors.white),
                    children: [
                      _tableCell(sources[i].sourceName),
                      _tableCell(sources[i].sourceType.formalLabel),
                      _tableCell(
                        '${sources[i].readingCount}',
                        align: pw.TextAlign.right,
                      ),
                      _tableCell(
                        _dateSpan(
                          sources[i].earliestDate,
                          sources[i].latestDate,
                          locale: strings.locale,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ],
        ),
      ],
    );
  }

  pw.Widget _buildEmptyState(UnifiedReportData data, PdfReportStrings strings) {
    return pw.Container(
      padding: const pw.EdgeInsets.all(18),
      decoration: pw.BoxDecoration(
        color: _surfaceAlt,
        borderRadius: pw.BorderRadius.circular(6),
        border: pw.Border.all(color: _border),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            _safe(strings.emptyTitle),
            style: const pw.TextStyle(
              fontSize: 12,
              fontWeight: pw.FontWeight.bold,
              color: _text,
            ),
          ),
          pw.SizedBox(height: 4),
          pw.Text(
            _safe(
              strings.emptyBody(
                _humanizeDateRange(data.dateRangeLabel, locale: strings.locale),
                data.profileName,
              ),
            ),
            style: const pw.TextStyle(fontSize: 9, color: _muted),
          ),
        ],
      ),
    );
  }

  List<pw.Widget> _buildLatestSnapshotSections(
    List<PdfReportPanelGroup> panels,
    PdfReportStrings strings,
  ) {
    final widgets = <pw.Widget>[];
    for (var i = 0; i < panels.length; i++) {
      final panel = panels[i];
      if (i > 0) widgets.add(pw.SizedBox(height: 8));
      if (panel.metrics.length <= 6) {
        widgets.add(
          pw.Wrap(
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                children: [
                  _buildPanelBanner(
                    panel.panelName,
                    panel.metrics.length,
                    strings,
                  ),
                  pw.SizedBox(height: 3.5),
                  _buildSnapshotTable(panel.metrics, strings),
                ],
              ),
            ],
          ),
        );
      } else {
        widgets.add(
          _buildPanelBanner(panel.panelName, panel.metrics.length, strings),
        );
        widgets.add(pw.SizedBox(height: 3.5));
        widgets.add(_buildSnapshotTable(panel.metrics, strings));
      }
    }
    return widgets;
  }

  pw.Widget _buildPanelBanner(
    String panelName,
    int metricCount,
    PdfReportStrings strings,
  ) {
    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: const pw.BoxDecoration(
        color: _primaryLight,
        border: pw.Border(left: pw.BorderSide(color: _primary, width: 3)),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(
            _safe(panelName),
            style: const pw.TextStyle(
              fontSize: 10,
              fontWeight: pw.FontWeight.bold,
              color: _text,
            ),
          ),
          pw.Text(
            _safe(strings.metricCountLabel(metricCount)),
            style: const pw.TextStyle(fontSize: 8.2, color: _muted),
          ),
        ],
      ),
    );
  }

  pw.Widget _buildSnapshotTable(
    List<PdfReportMetricSection> metrics,
    PdfReportStrings strings,
  ) {
    return pw.Table(
      border: pw.TableBorder.all(color: _border, width: 0.5),
      columnWidths: const {
        0: pw.FlexColumnWidth(2.1),
        1: pw.FlexColumnWidth(1.6),
        2: pw.FlexColumnWidth(1.4),
        3: pw.FlexColumnWidth(0.95),
        4: pw.FlexColumnWidth(1.15),
        5: pw.FlexColumnWidth(1.55),
      },
      children: [
        pw.TableRow(
          repeat: true,
          decoration: const pw.BoxDecoration(color: _surfaceAlt),
          children: [
            _tableHeaderCell(strings.colMetric, verticalPadding: 3.5),
            _tableHeaderCell(strings.colLatestValue, verticalPadding: 3.5),
            _tableHeaderCell(strings.colReference, verticalPadding: 3.5),
            _tableHeaderCell(strings.colStatus, verticalPadding: 3.5),
            _tableHeaderCell(strings.colDate, verticalPadding: 3.5),
            _tableHeaderCell(strings.colSource, verticalPadding: 3.5),
          ],
        ),
        for (var i = 0; i < metrics.length; i++)
          _buildSnapshotRow(metrics[i], strings, shaded: i.isOdd),
      ],
    );
  }

  pw.TableRow _buildSnapshotRow(
    PdfReportMetricSection section,
    PdfReportStrings strings, {
    required bool shaded,
  }) {
    final latest = section.latestPoint;
    final abnormal = latest.isAbnormal;
    final subLabel = latest.wasConverted && latest.reportedDisplay != null
        ? '${strings.origPrefix} ${latest.reportedDisplay}'
        : null;

    return pw.TableRow(
      decoration: abnormal
          ? const pw.BoxDecoration(color: _alertBg)
          : (shaded
                ? const pw.BoxDecoration(color: _surfaceAlt)
                : const pw.BoxDecoration(color: PdfColors.white)),
      children: [
        _tableCell(section.displayName, bold: abnormal, verticalPadding: 3.5),
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 3.5),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                _safe(_humanizeUnits(latest.formattedWithUnit)),
                style: pw.TextStyle(
                  fontSize: 8.2,
                  fontWeight: abnormal
                      ? pw.FontWeight.bold
                      : pw.FontWeight.normal,
                  color: abnormal ? _alertFg : _text,
                ),
              ),
              if (subLabel != null)
                pw.Text(
                  _safe(_humanizeUnits(subLabel)),
                  style: const pw.TextStyle(fontSize: 6.8, color: _muted),
                ),
            ],
          ),
        ),
        _tableCell(
          _humanizeUnits(latest.rangeLabel ?? '-'),
          bold: abnormal,
          verticalPadding: 3.5,
        ),
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 3.5),
          child: pw.Align(
            alignment: pw.Alignment.centerLeft,
            child: _statusBadgeOrDash(latest, strings, fontSize: 7.0),
          ),
        ),
        _tableCell(
          _formatHumanDate(latest.date, locale: strings.locale),
          bold: abnormal,
          verticalPadding: 3.5,
        ),
        _tableCell(latest.sourceName, bold: abnormal, verticalPadding: 3.5),
      ],
    );
  }

  List<pw.Widget> _buildTrendSummarySections(
    List<PdfReportPanelGroup> panels,
    PdfReportStrings strings,
  ) {
    final widgets = <pw.Widget>[];
    for (var i = 0; i < panels.length; i++) {
      final panel = panels[i];
      if (i > 0) widgets.add(pw.SizedBox(height: 8));
      if (panel.metrics.isNotEmpty) {
        widgets.add(
          pw.Wrap(
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                children: [
                  _buildPanelBanner(
                    panel.panelName,
                    panel.metrics.length,
                    strings,
                  ),
                  pw.SizedBox(height: 5),
                  _buildTrendMetricCard(panel.metrics.first, strings),
                ],
              ),
            ],
          ),
        );
        widgets.add(pw.SizedBox(height: 6));
        for (var j = 1; j < panel.metrics.length; j++) {
          widgets.add(
            pw.Wrap(
              children: [_buildTrendMetricCard(panel.metrics[j], strings)],
            ),
          );
          widgets.add(pw.SizedBox(height: 6));
        }
      }
    }
    return widgets;
  }

  pw.Widget _buildTrendMetricCard(
    PdfReportMetricSection section,
    PdfReportStrings strings,
  ) {
    final numericPoints = section.points
        .where((p) => p.numericValue != null)
        .toList();
    final recentPoints = section.points.length > 8
        ? section.points.sublist(section.points.length - 8)
        : section.points;
    final latestAbnormal = section.latestPoint.isAbnormal;
    final isSingleReading = section.points.length == 1;
    final showMultiStats = !section.isQualitativeOnly && !isSingleReading;

    final cardContent = pw.Padding(
      padding: const pw.EdgeInsets.fromLTRB(10, 7, 10, 7),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Expanded(
                child: pw.RichText(
                  text: pw.TextSpan(
                    children: [
                      pw.TextSpan(
                        text: _safe(section.displayName),
                        style: const pw.TextStyle(
                          fontSize: 10.5,
                          fontWeight: pw.FontWeight.bold,
                          color: _text,
                        ),
                      ),
                      if (section.unit.isNotEmpty)
                        pw.TextSpan(
                          text: _safe('  (${_humanizeUnits(section.unit)})'),
                          style: const pw.TextStyle(
                            fontSize: 8.5,
                            color: _muted,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (section.hasMixedUnitSources) ...[
                pw.Container(
                  margin: const pw.EdgeInsets.only(right: 6),
                  padding: const pw.EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: pw.BoxDecoration(
                    color: _surfaceAlt,
                    borderRadius: pw.BorderRadius.circular(3),
                    border: pw.Border.all(color: _border, width: 0.6),
                  ),
                  child: pw.Text(
                    _safe(
                      '${strings.convertedToPrefix} ${_humanizeUnits(section.unit)}',
                    ),
                    style: const pw.TextStyle(
                      fontSize: 7,
                      fontWeight: pw.FontWeight.bold,
                      color: _text,
                    ),
                  ),
                ),
              ],
              if (_statusLabel(section.latestPoint, strings).isNotEmpty)
                _statusBadge(section.latestPoint, strings),
            ],
          ),
          if (showMultiStats) ...[
            pw.SizedBox(height: 6),
            _buildTrendStatsRow(section, strings),
          ],
          if (!section.isQualitativeOnly && numericPoints.length >= 2) ...[
            pw.SizedBox(height: 7),
            _buildVectorTrendChart(numericPoints, strings),
          ],
          pw.SizedBox(height: 7),
          if (section.points.length > 8)
            pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 3),
              child: pw.Text(
                _safe(strings.showingLatestReadings(8, section.points.length)),
                style: const pw.TextStyle(fontSize: 7.5, color: _muted),
              ),
            ),
          pw.Table(
            border: pw.TableBorder.all(color: _border, width: 0.4),
            columnWidths: const {
              0: pw.FlexColumnWidth(1.15),
              1: pw.FlexColumnWidth(1.6),
              2: pw.FlexColumnWidth(1.3),
              3: pw.FlexColumnWidth(0.9),
              4: pw.FlexColumnWidth(1.55),
            },
            children: [
              pw.TableRow(
                decoration: const pw.BoxDecoration(color: _surfaceAlt),
                children: [
                  _tableHeaderCell(
                    strings.colDate,
                    fontSize: 7.5,
                    verticalPadding: 3.5,
                  ),
                  _tableHeaderCell(
                    strings.colValue,
                    fontSize: 7.5,
                    verticalPadding: 3.5,
                  ),
                  _tableHeaderCell(
                    strings.colReference,
                    fontSize: 7.5,
                    verticalPadding: 3.5,
                  ),
                  _tableHeaderCell(
                    strings.colStatus,
                    fontSize: 7.5,
                    verticalPadding: 3.5,
                  ),
                  _tableHeaderCell(
                    strings.colSource,
                    fontSize: 7.5,
                    verticalPadding: 3.5,
                  ),
                ],
              ),
              for (final point in recentPoints.reversed)
                pw.TableRow(
                  decoration: point.isAbnormal
                      ? const pw.BoxDecoration(color: _alertBg)
                      : null,
                  children: [
                    _tableCell(
                      _formatHumanDate(point.date, locale: strings.locale),
                      fontSize: 7.5,
                      bold: point.isAbnormal,
                      verticalPadding: 3.2,
                    ),
                    pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 3.2,
                      ),
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Text(
                            _safe(_humanizeUnits(point.formattedWithUnit)),
                            style: pw.TextStyle(
                              fontSize: 7.5,
                              fontWeight: point.isAbnormal
                                  ? pw.FontWeight.bold
                                  : pw.FontWeight.normal,
                              color: point.isAbnormal ? _alertFg : _text,
                            ),
                          ),
                          if (point.wasConverted &&
                              point.reportedDisplay != null)
                            pw.Text(
                              _safe(
                                _humanizeUnits(
                                  '${strings.origPrefix} ${point.reportedDisplay}',
                                ),
                              ),
                              style: const pw.TextStyle(
                                fontSize: 6.6,
                                color: _muted,
                              ),
                            ),
                        ],
                      ),
                    ),
                    _tableCell(
                      _humanizeUnits(point.rangeLabel ?? '-'),
                      fontSize: 7.5,
                      bold: point.isAbnormal,
                      verticalPadding: 3.2,
                    ),
                    pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 3.0,
                      ),
                      child: pw.Align(
                        alignment: pw.Alignment.centerLeft,
                        child: _statusBadgeOrDash(
                          point,
                          strings,
                          fontSize: 6.8,
                        ),
                      ),
                    ),
                    _tableCell(
                      point.sourceName,
                      fontSize: 7.5,
                      bold: point.isAbnormal,
                      verticalPadding: 3.2,
                    ),
                  ],
                ),
            ],
          ),
        ],
      ),
    );

    if (latestAbnormal) {
      return pw.Container(
        decoration: const pw.BoxDecoration(
          color: PdfColors.white,
          border: pw.Border(
            left: pw.BorderSide(color: _borderStrong, width: 3.0),
            top: pw.BorderSide(color: _border, width: 0.7),
            right: pw.BorderSide(color: _border, width: 0.7),
            bottom: pw.BorderSide(color: _border, width: 0.7),
          ),
        ),
        child: cardContent,
      );
    }

    return pw.Container(
      decoration: pw.BoxDecoration(
        color: PdfColors.white,
        borderRadius: pw.BorderRadius.circular(5),
        border: pw.Border.all(color: _border, width: 0.7),
      ),
      child: cardContent,
    );
  }

  pw.Widget _buildTrendStatsRow(
    PdfReportMetricSection section,
    PdfReportStrings strings,
  ) {
    final s = section.stats;
    final unitText = _humanizeUnits(section.unit);
    final unitSuffix = unitText.isNotEmpty
        ? (unitText == '%' ? '%' : ' $unitText')
        : '';
    final latestText =
        section.latestPoint.numericValue != null && s.formattedLatest != null
        ? _humanizeUnits('${s.formattedLatest}$unitSuffix')
        : _humanizeUnits(section.latestPoint.formattedWithUnit);
    final deltaText = s.formattedDelta != null
        ? _humanizeUnits('${s.formattedDelta}$unitSuffix')
        : '-';
    final items = <({String label, String value})>[
      (label: strings.statLatest, value: latestText),
      (label: strings.statMin, value: s.formattedMin ?? '-'),
      (label: strings.statMax, value: s.formattedMax ?? '-'),
      (label: strings.statAvg, value: s.formattedAverage ?? '-'),
      (label: strings.statVsPrev, value: deltaText),
      (label: strings.colReadings, value: '${s.readingCount}'),
    ];
    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: pw.BoxDecoration(
        color: _surfaceAlt,
        borderRadius: pw.BorderRadius.circular(4),
      ),
      child: pw.Row(
        children: [
          for (var i = 0; i < items.length; i++)
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    _safe(items[i].label.toUpperCase()),
                    style: const pw.TextStyle(fontSize: 6.8, color: _muted),
                  ),
                  pw.SizedBox(height: 1),
                  pw.Text(
                    _safe(items[i].value),
                    style: pw.TextStyle(
                      fontSize: 8.2,
                      fontWeight: pw.FontWeight.bold,
                      color: i == 0 && section.latestPoint.isAbnormal
                          ? _alertFg
                          : _text,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
