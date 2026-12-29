part of 'pw_pdf_report_renderer.dart';

extension _PwPdfTrendChart on PwPdfReportRenderer {
  pw.Widget _buildVectorTrendChart(
    List<PdfReportPoint> points,
    PdfReportStrings strings,
  ) {
    final values = <double>[
      for (final p in points) p.numericValue!,
      for (final p in points)
        if (p.refLow != null) p.refLow!,
      for (final p in points)
        if (p.refHigh != null) p.refHigh!,
    ];
    var rawMin = values.reduce(math.min);
    var rawMax = values.reduce(math.max);
    final rawSpan = rawMax - rawMin;
    final padY = rawSpan > 0
        ? rawSpan * 0.14
        : math.max(rawMax.abs() * 0.15, 1.0);
    rawMin -= padY;
    rawMax += padY;
    if (values.every((v) => v >= 0) && rawMin < 0) {
      rawMin = 0;
    }
    final bounds = _niceAxisBounds(rawMin, rawMax);
    final minY = bounds.minY;
    final maxY = bounds.maxY;
    final safeSpanY = math.max(maxY - minY, 1e-6);
    final midY = (minY + maxY) / 2.0;

    final minX = points.first.date.millisecondsSinceEpoch.toDouble();
    final maxX = points.last.date.millisecondsSinceEpoch.toDouble();
    final hasTimeSpan = maxX > minX;
    final spanX = hasTimeSpan ? (maxX - minX) : 1.0;

    String fmtAxis(double v) {
      if ((v - v.roundToDouble()).abs() < 0.001) {
        return v.round().toString();
      }
      return v.toStringAsFixed(1);
    }

    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        pw.SizedBox(
          height: 80,
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              pw.Container(
                width: 42,
                padding: const pw.EdgeInsets.only(right: 5, top: 4, bottom: 4),
                child: pw.Column(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text(
                      fmtAxis(maxY),
                      style: const pw.TextStyle(fontSize: 7, color: _muted),
                    ),
                    pw.Text(
                      fmtAxis(midY),
                      style: const pw.TextStyle(fontSize: 7, color: _muted),
                    ),
                    pw.Text(
                      fmtAxis(minY),
                      style: const pw.TextStyle(fontSize: 7, color: _muted),
                    ),
                  ],
                ),
              ),
              pw.Expanded(
                child: pw.CustomPaint(
                  size: const PdfPoint(432, 80),
                  painter: (canvas, size) {
                    // PdfGraphics has origin (0, 0) at bottom-left.
                    canvas
                      ..setFillColor(_surfaceAlt)
                      ..drawRect(0, 0, size.x, size.y)
                      ..fillPath();

                    const yBottom = 7.0;
                    final yTop = size.y - 7.0;

                    double mapX(int index) {
                      final ratio = hasTimeSpan
                          ? (points[index].date.millisecondsSinceEpoch
                                        .toDouble() -
                                    minX) /
                                spanX
                          : index / math.max(points.length - 1, 1);
                      return 10 + ratio * (size.x - 20);
                    }

                    double mapY(double v) {
                      final ratio = (v - minY) / safeSpanY;
                      return yBottom + ratio * (yTop - yBottom);
                    }

                    PdfReportPoint? refPoint;
                    for (var i = points.length - 1; i >= 0; i--) {
                      if (points[i].refLow != null ||
                          points[i].refHigh != null) {
                        refPoint = points[i];
                        break;
                      }
                    }
                    final bandLow = refPoint?.refLow;
                    final bandHigh = refPoint?.refHigh;
                    if (bandLow != null || bandHigh != null) {
                      final y0 = (bandLow != null ? mapY(bandLow) : yBottom)
                          .clamp(yBottom, yTop);
                      final y1 = (bandHigh != null ? mapY(bandHigh) : yTop)
                          .clamp(yBottom, yTop);
                      if (y1 > y0) {
                        canvas
                          ..setFillColor(_bandFill)
                          ..drawRect(0, y0, size.x, y1 - y0)
                          ..fillPath();
                      }
                      if (bandLow != null) {
                        _drawDashedHorizontalLine(canvas, size.x, y0);
                      }
                      if (bandHigh != null) {
                        _drawDashedHorizontalLine(canvas, size.x, y1);
                      }
                    }

                    canvas
                      ..setStrokeColor(_border)
                      ..setLineWidth(0.4);
                    for (final gy in [yBottom, (yBottom + yTop) / 2, yTop]) {
                      canvas
                        ..moveTo(0, gy)
                        ..lineTo(size.x, gy)
                        ..strokePath();
                    }

                    canvas
                      ..setStrokeColor(_border)
                      ..setLineWidth(0.7)
                      ..drawRect(0, 0, size.x, size.y)
                      ..strokePath();

                    canvas
                      ..setStrokeColor(_primary)
                      ..setLineWidth(1.6)
                      ..moveTo(mapX(0), mapY(points.first.numericValue!));
                    for (var i = 1; i < points.length; i++) {
                      canvas.lineTo(mapX(i), mapY(points[i].numericValue!));
                    }
                    canvas.strokePath();

                    for (var i = 0; i < points.length; i++) {
                      final pt = points[i];
                      final px = mapX(i);
                      final py = mapY(pt.numericValue!);
                      if (pt.isAbnormal) {
                        const r = 4.2;
                        canvas
                          ..setFillColor(_alertFg)
                          ..moveTo(px, py + r)
                          ..lineTo(px + r, py)
                          ..lineTo(px, py - r)
                          ..lineTo(px - r, py)
                          ..closePath()
                          ..fillPath();
                      } else {
                        canvas
                          ..setFillColor(_primary)
                          ..drawEllipse(px, py, 2.7, 2.7)
                          ..fillPath();
                      }
                    }
                  },
                ),
              ),
            ],
          ),
        ),
        pw.SizedBox(height: 3),
        pw.Padding(
          padding: const pw.EdgeInsets.only(left: 42),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                _formatHumanDate(points.first.date, locale: strings.locale),
                style: const pw.TextStyle(fontSize: 7, color: _muted),
              ),
              _buildChartLegend(strings),
              pw.Text(
                _formatHumanDate(points.last.date, locale: strings.locale),
                style: const pw.TextStyle(fontSize: 7, color: _muted),
              ),
            ],
          ),
        ),
      ],
    );
  }

  pw.Widget _buildChartLegend(PdfReportStrings strings) {
    return pw.Row(
      mainAxisSize: pw.MainAxisSize.min,
      children: [
        pw.CustomPaint(
          size: const PdfPoint(14, 8),
          painter: (canvas, size) {
            canvas
              ..setStrokeColor(_muted)
              ..setLineWidth(0.9)
              ..moveTo(0, 4)
              ..lineTo(5, 4)
              ..strokePath()
              ..moveTo(8, 4)
              ..lineTo(13, 4)
              ..strokePath();
          },
        ),
        pw.SizedBox(width: 3),
        pw.Text(
          _safe(strings.legendNormalRange),
          style: const pw.TextStyle(fontSize: 6.7, color: _muted),
        ),
        pw.SizedBox(width: 8),
        pw.CustomPaint(
          size: const PdfPoint(8, 8),
          painter: (canvas, size) {
            canvas
              ..setFillColor(_primary)
              ..drawEllipse(4, 4, 2.5, 2.5)
              ..fillPath();
          },
        ),
        pw.SizedBox(width: 3),
        pw.Text(
          _safe(strings.legendNormal),
          style: const pw.TextStyle(fontSize: 6.7, color: _muted),
        ),
        pw.SizedBox(width: 8),
        pw.CustomPaint(
          size: const PdfPoint(9, 8),
          painter: (canvas, size) {
            canvas
              ..setFillColor(_alertFg)
              ..moveTo(4.5, 7.5)
              ..lineTo(8, 4)
              ..lineTo(4.5, 0.5)
              ..lineTo(1, 4)
              ..closePath()
              ..fillPath();
          },
        ),
        pw.SizedBox(width: 3),
        pw.Text(
          _safe(strings.legendOutOfRange),
          style: const pw.TextStyle(fontSize: 6.7, color: _muted),
        ),
      ],
    );
  }
}

void _drawDashedHorizontalLine(PdfGraphics canvas, double width, double y) {
  canvas
    ..setStrokeColor(_muted)
    ..setLineWidth(0.7);
  for (double x = 0; x < width; x += 6) {
    canvas
      ..moveTo(x, y)
      ..lineTo(math.min(x + 3.5, width), y)
      ..strokePath();
  }
}

({double minY, double maxY}) _niceAxisBounds(double rawMin, double rawMax) {
  final span = math.max(rawMax - rawMin, 1e-6);
  final roughStep = span / 3.5;
  final mag = math
      .pow(10, (math.log(roughStep) / math.ln10).floor())
      .toDouble();
  const candidates = [1.0, 2.0, 2.5, 5.0, 10.0];
  var step = candidates.last * mag;
  for (final m in candidates) {
    final s = m * mag;
    if (s >= roughStep) {
      step = s;
      break;
    }
  }
  return (
    minY: (rawMin / step).floorToDouble() * step,
    maxY: (rawMax / step).ceilToDouble() * step,
  );
}
