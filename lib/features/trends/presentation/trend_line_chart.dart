import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/core/theme/motion_tokens.dart';
import 'package:phr/core/utils/date_formatters.dart';
import 'package:phr/core/utils/formatters.dart';
import 'package:phr/features/trends/domain/trend_models.dart';

class TrendSparkline extends StatelessWidget {
  const TrendSparkline({super.key, required this.points, this.stepped = false});

  final List<TrendSparkPoint> points;
  final bool stepped;

  @override
  Widget build(BuildContext context) {
    if (points.length < 2) {
      return const SizedBox.shrink();
    }

    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final clinical = context.clinicalColors;

    final dataSpots = <FlSpot>[];
    final yValues = <double>[];
    for (var i = 0; i < points.length; i++) {
      final p = points[i];
      dataSpots.add(FlSpot(i.toDouble(), p.value));
      yValues.add(p.value);
      if (p.refLow != null) yValues.add(p.refLow!);
      if (p.refHigh != null) yValues.add(p.refHigh!);
    }

    var minY = yValues.reduce(math.min);
    var maxY = yValues.reduce(math.max);
    final spanY = maxY - minY;
    final padY = spanY > 0 ? spanY * 0.15 : math.max(maxY.abs() * 0.15, 1.0);
    minY -= padY;
    maxY += padY;

    final bandPair = _buildSparkBandSpots(points, minY: minY, maxY: maxY);
    final hasBand = bandPair.low.isNotEmpty;

    final bars = <LineChartBarData>[
      if (hasBand) ...[
        LineChartBarData(
          spots: bandPair.low,
          isCurved: false,
          barWidth: 0,
          color: Colors.transparent,
          dotData: const FlDotData(show: false),
        ),
        LineChartBarData(
          spots: bandPair.high,
          isCurved: false,
          barWidth: 0,
          color: Colors.transparent,
          dotData: const FlDotData(show: false),
        ),
      ],
      LineChartBarData(
        spots: dataSpots,
        isCurved: false,
        isStepLineChart: stepped,
        lineChartStepData: const LineChartStepData(
          stepDirection: LineChartStepData.stepDirectionForward,
        ),
        color: colors.primary,
        barWidth: 2.2,
        isStrokeCapRound: true,
        isStrokeJoinRound: true,
        dotData: FlDotData(
          show: true,
          checkToShowDot: (spot, barData) =>
              spot.x.round() == points.length - 1,
          getDotPainter: (spot, percent, barData, index) {
            final status = points.last.status;
            return _ClinicalMarkerDotPainter(
              status: status,
              normalColor: colors.tertiary,
              alertColor: clinical.alertFg,
              noRangeColor: colors.onSurfaceVariant,
              strokeColor: colors.surfaceContainerLow,
              radius: 4.2,
              selected: false,
            );
          },
        ),
      ),
    ];

    final latestStatus = points.last.status.name;
    return Semantics(
      image: true,
      label: 'Trend chart with ${points.length} readings, latest $latestStatus',
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
        child: SizedBox(
          width: 96,
          height: 38,
          child: LineChart(
            LineChartData(
              minX: -0.15,
              maxX: (points.length - 1) + 0.35,
              minY: minY,
              maxY: maxY,
              clipData: const FlClipData.none(),
              gridData: const FlGridData(show: false),
              borderData: FlBorderData(show: false),
              titlesData: const FlTitlesData(show: false),
              lineTouchData: const LineTouchData(enabled: false),
              betweenBarsData: hasBand
                  ? [
                      BetweenBarsData(
                        fromIndex: 0,
                        toIndex: 1,
                        color: clinical.normalFg.withValues(alpha: 0.14),
                      ),
                    ]
                  : const [],
              lineBarsData: bars,
            ),
            duration: Duration.zero,
          ),
        ),
      ),
    );
  }

  static ({List<FlSpot> low, List<FlSpot> high}) _buildSparkBandSpots(
    List<TrendSparkPoint> points, {
    required double minY,
    required double maxY,
  }) {
    final low = <FlSpot>[];
    final high = <FlSpot>[];
    for (var i = 0; i < points.length; i++) {
      final p = points[i];
      if (p.refLow == null && p.refHigh == null) {
        if (low.isNotEmpty && low.last != FlSpot.nullSpot) {
          low.add(FlSpot.nullSpot);
          high.add(FlSpot.nullSpot);
        }
        continue;
      }
      final xStart = i == 0 ? 0.0 : i - 0.5;
      final xEnd = i == points.length - 1
          ? (points.length - 1).toDouble()
          : i + 0.5;
      final l = p.refLow ?? minY;
      final h = p.refHigh ?? maxY;
      low.add(FlSpot(xStart, l));
      low.add(FlSpot(xEnd, l));
      high.add(FlSpot(xStart, h));
      high.add(FlSpot(xEnd, h));
    }
    while (low.isNotEmpty && low.last == FlSpot.nullSpot) {
      low.removeLast();
      high.removeLast();
    }
    return (low: low, high: high);
  }
}

/// A second line drawn against its own right-hand axis.
class ChartOverlay {
  const ChartOverlay({
    required this.label,
    required this.unit,
    required this.points,
  });

  final String label;
  final String unit;
  final List<({double x, double value})> points;

  double get minValue => points.map((p) => p.value).reduce(math.min);
  double get maxValue => points.map((p) => p.value).reduce(math.max);
}

class MetricTrendChart extends StatelessWidget {
  const MetricTrendChart({
    super.key,
    required this.detail,
    required this.selectedIndex,
    required this.onSelectPoint,
    this.overlay,
  });

  final ChartOverlay? overlay;
  final MetricTrendDetail detail;
  final int? selectedIndex;
  final ValueChanged<int> onSelectPoint;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final clinical = context.clinicalColors;
    final points = detail.visiblePoints;
    final gradeLabels = detail.gradeLabels;

    if (points.isEmpty) {
      return const SizedBox.shrink();
    }

    final bandSpots = _buildSteppedBandSpots(detail.bandSegments);
    final hasBand = bandSpots.low.isNotEmpty;
    final dataBarIndex = hasBand ? 2 : 0;

    final dataSpots = [for (final p in points) FlSpot(p.x, p.value)];

    final bandEdgeColor = clinical.normalFg.withValues(alpha: 0.38);
    final bandFillColor = clinical.normalFg.withValues(alpha: 0.11);

    final bars = <LineChartBarData>[
      if (hasBand) ...[
        LineChartBarData(
          spots: bandSpots.low,
          isCurved: false,
          barWidth: 1,
          dashArray: const [4, 3],
          color: bandEdgeColor,
          dotData: const FlDotData(show: false),
        ),
        LineChartBarData(
          spots: bandSpots.high,
          isCurved: false,
          barWidth: 1,
          dashArray: const [4, 3],
          color: bandEdgeColor,
          dotData: const FlDotData(show: false),
        ),
      ],
      LineChartBarData(
        spots: dataSpots,
        isCurved: false,
        isStepLineChart: gradeLabels != null,
        lineChartStepData: const LineChartStepData(
          stepDirection: LineChartStepData.stepDirectionForward,
        ),
        color: colors.primary,
        barWidth: points.length > 1 ? 2.2 : 0,
        isStrokeCapRound: true,
        isStrokeJoinRound: true,
        dotData: FlDotData(
          show: true,
          getDotPainter: (spot, percent, barData, index) {
            final status = points[index].status;
            return _ClinicalMarkerDotPainter(
              status: status,
              normalColor: colors.primary,
              alertColor: clinical.alertFg,
              noRangeColor: colors.onSurfaceVariant,
              strokeColor: colors.surfaceContainerLow,
              radius: selectedIndex == index ? 6.0 : 4.5,
              selected: selectedIndex == index,
            );
          },
        ),
      ),
    ];

    final span = detail.maxX - detail.minX;
    final overlayData = overlay;
    var overlayLow = 0.0;
    var overlaySpan = 1.0;
    final showOverlay = overlayData != null && overlayData.points.isNotEmpty;
    if (showOverlay) {
      overlayLow = overlayData.minValue;
      final raw = overlayData.maxValue - overlayLow;
      overlaySpan = raw > 0
          ? raw
          : math.max(overlayData.maxValue.abs() * 0.1, 1.0);
      final chartSpan = detail.maxY - detail.minY;
      final showOverlayDots = _shouldShowOverlayDots(
        overlayData.points,
        axisSpan: span,
      );
      bars.add(
        LineChartBarData(
          spots: [
            for (final p in overlayData.points)
              FlSpot(
                p.x,
                detail.minY + (p.value - overlayLow) / overlaySpan * chartSpan,
              ),
          ],
          isCurved: false,
          color: colors.tertiary,
          barWidth: 1.8,
          isStrokeCapRound: true,
          dotData: FlDotData(
            show: showOverlayDots,
            getDotPainter: (spot, percent, barData, index) =>
                FlDotCirclePainter(
                  radius: 2.8,
                  color: colors.tertiary,
                  strokeWidth: 1.2,
                  strokeColor: colors.surfaceContainerLow,
                ),
          ),
        ),
      );
    }

    final xTicks = _computeXTicks(
      minX: detail.minX,
      maxX: detail.maxX,
      singlePoint: points.length == 1 ? points.first.x : null,
    );
    final xInterval = span > 0
        ? (points.length == 1 ? span / 2 : span / 3)
        : null;

    final validSelected =
        selectedIndex != null &&
        selectedIndex! >= 0 &&
        selectedIndex! < points.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.arrowLeft): () {
              final next = selectedIndex == null
                  ? points.length - 1
                  : (selectedIndex! - 1).clamp(0, points.length - 1);
              onSelectPoint(next);
            },
            const SingleActivator(LogicalKeyboardKey.arrowRight): () {
              final next = selectedIndex == null
                  ? 0
                  : (selectedIndex! + 1).clamp(0, points.length - 1);
              onSelectPoint(next);
            },
          },
          child: Focus(
            key: const ValueKey('trend_chart_focus'),
            child: Semantics(
              image: true,
              label:
                  '${detail.displayName} trend chart with ${formatCount(points.length, 'reading')}'
                  '${detail.activeUnit.trim().isEmpty ? '' : ' in ${detail.activeUnit}'}',
              child: SizedBox(
                height: 220,
                child: LineChart(
                  LineChartData(
                    minX: detail.minX,
                    maxX: detail.maxX,
                    minY: detail.minY,
                    maxY: detail.maxY,
                    clipData: const FlClipData.none(),
                    gridData: FlGridData(
                      show: true,
                      drawVerticalLine: false,
                      horizontalInterval: detail.yInterval,
                      getDrawingHorizontalLine: (_) =>
                          FlLine(color: colors.outlineVariant, strokeWidth: 1),
                    ),
                    borderData: FlBorderData(show: false),
                    titlesData: FlTitlesData(
                      topTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false),
                      ),
                      rightTitles: showOverlay
                          ? AxisTitles(
                              sideTitles: SideTitles(
                                showTitles: true,
                                reservedSize:
                                    46 *
                                    MediaQuery.textScalerOf(context)
                                        .scale(1.0)
                                        .clamp(1.0, 1.8),
                                interval: detail.yInterval,
                                getTitlesWidget: (value, meta) =>
                                    SideTitleWidget(
                                      meta: meta,
                                      space: 6,
                                      child: Text(
                                        _formatOverlayTick(
                                          overlayLow +
                                              (value - detail.minY) /
                                                  (detail.maxY - detail.minY) *
                                                  overlaySpan,
                                        ),
                                        style: theme.textTheme.bodySmall
                                            ?.copyWith(
                                              fontSize: 11.5,
                                              color: colors.tertiary,
                                              fontFeatures: const [
                                                FontFeature.tabularFigures(),
                                              ],
                                            ),
                                      ),
                                    ),
                              ),
                            )
                          : const AxisTitles(
                              sideTitles: SideTitles(showTitles: false),
                            ),
                      leftTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize:
                              (gradeLabels != null ? 76 : 42) *
                              MediaQuery.textScalerOf(context)
                                  .scale(1.0)
                                  .clamp(1.0, 1.8),
                          interval: detail.yInterval,
                          getTitlesWidget: (value, meta) {
                            final index = value.round();
                            if (gradeLabels != null &&
                                (index < 0 || index >= gradeLabels.length)) {
                              return const SizedBox.shrink();
                            }
                            return SideTitleWidget(
                              meta: meta,
                              space: 6,
                              child: Text(
                                gradeLabels != null
                                    ? gradeLabels[index]
                                    : _formatAxisNumber(value),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontSize: 11.5,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      bottomTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize:
                              26 *
                              MediaQuery.textScalerOf(context)
                                  .scale(1.0)
                                  .clamp(1.0, 1.8),
                          interval: xInterval,
                          getTitlesWidget: (value, meta) {
                            final label = _matchXTickLabel(
                              value,
                              xTicks,
                              interval: xInterval,
                            );
                            if (label == null) {
                              return const SizedBox.shrink();
                            }
                            return SideTitleWidget(
                              meta: meta,
                              space: 6,
                              child: Text(
                                label,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontSize: 11.5,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    extraLinesData: ExtraLinesData(
                      verticalLines: [
                        if (validSelected)
                          VerticalLine(
                            x: points[selectedIndex!].x,
                            color: colors.primary.withValues(alpha: 0.45),
                            strokeWidth: 1.2,
                            dashArray: const [3, 3],
                          ),
                      ],
                    ),
                    lineTouchData: LineTouchData(
                      enabled: true,
                      handleBuiltInTouches: false,
                      touchSpotThreshold: 24,
                      touchCallback: (event, response) {
                        if (event is! FlTapUpEvent) return;
                        final spots = response?.lineBarSpots;
                        if (spots == null || spots.isEmpty) return;
                        for (final spot in spots) {
                          if (spot.barIndex == dataBarIndex) {
                            onSelectPoint(spot.spotIndex);
                            return;
                          }
                        }
                      },
                    ),
                    betweenBarsData: hasBand
                        ? [
                            BetweenBarsData(
                              fromIndex: 0,
                              toIndex: 1,
                              color: bandFillColor,
                            ),
                          ]
                        : const [],
                    lineBarsData: bars,
                  ),
                  duration: MotionTokens.durationOrZero(
                    context,
                    const Duration(milliseconds: 200),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (detail.hasAnyReferenceRange ||
            detail.gradeLabels != null ||
            showOverlay) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 14,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (hasBand)
                _LegendItem(
                  swatch: Container(
                    width: 14,
                    height: 9,
                    decoration: BoxDecoration(
                      color: bandFillColor,
                      border: Border.all(color: bandEdgeColor),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  label: 'Normal range',
                ),
              if (showOverlay)
                _LegendItem(
                  swatch: Container(
                    width: 14,
                    height: 3,
                    color: colors.tertiary,
                  ),
                  label:
                      '${overlayData.label}${overlayData.unit.isEmpty ? '' : ' (${overlayData.unit})'}, '
                      'right axis · ${_formatOverlayDateRange(overlayData.points)}',
                ),
              if (detail.hasAnyReferenceRange ||
                  detail.gradeLabels != null) ...[
                _LegendItem(
                  swatch: _LegendGlyph(
                    status: TrendPointStatus.normal,
                    color: colors.primary,
                  ),
                  label: 'In range',
                ),
                _LegendItem(
                  swatch: _LegendGlyph(
                    status: TrendPointStatus.high,
                    color: clinical.alertFg,
                  ),
                  label: 'High',
                ),
                _LegendItem(
                  swatch: _LegendGlyph(
                    status: TrendPointStatus.low,
                    color: clinical.alertFg,
                  ),
                  label: 'Low',
                ),
              ],
            ],
          ),
        ],
      ],
    );
  }

  static ({List<FlSpot> low, List<FlSpot> high}) _buildSteppedBandSpots(
    List<ReferenceBandSegment> segments,
  ) {
    final low = <FlSpot>[];
    final high = <FlSpot>[];
    for (final seg in segments) {
      if (!seg.hasBand) {
        if (low.isNotEmpty && low.last != FlSpot.nullSpot) {
          low.add(FlSpot.nullSpot);
          high.add(FlSpot.nullSpot);
        }
        continue;
      }
      low.add(FlSpot(seg.xStart, seg.low!));
      low.add(FlSpot(seg.xEnd, seg.low!));
      high.add(FlSpot(seg.xStart, seg.high!));
      high.add(FlSpot(seg.xEnd, seg.high!));
    }
    while (low.isNotEmpty && low.last == FlSpot.nullSpot) {
      low.removeLast();
      high.removeLast();
    }
    return (low: low, high: high);
  }

  static List<({double x, String? label})> _computeXTicks({
    required double minX,
    required double maxX,
    double? singlePoint,
  }) {
    if (singlePoint != null) {
      return [(x: singlePoint, label: _formatMonthYear(singlePoint))];
    }
    final span = maxX - minX;
    if (span <= 0) return const [];
    final useDayMonth = span < 60 * 86400000.0;
    final ticks = <({double x, String? label})>[];
    String? lastLabel;
    const count = 4;
    for (var i = 0; i < count; i++) {
      final x = minX + (span * i / (count - 1));
      final formatted = useDayMonth ? _formatDayMonth(x) : _formatMonthYear(x);
      final label = formatted == lastLabel ? null : formatted;
      if (label != null) {
        lastLabel = label;
      }
      ticks.add((x: x, label: label));
    }
    return ticks;
  }

  static String? _matchXTickLabel(
    double value,
    List<({double x, String? label})> ticks, {
    double? interval,
  }) {
    if (ticks.isEmpty) return null;
    if (ticks.length == 1) {
      final single = ticks.first;
      if (interval != null && interval > 0) {
        final half = interval * 0.5;
        return (value >= single.x - half && value < single.x + half)
            ? single.label
            : null;
      }
      return (value - single.x).abs() < 1e-3 ? single.label : null;
    }
    final step =
        interval ?? ((ticks.last.x - ticks.first.x) / (ticks.length - 1));
    if (step <= 0) return null;
    final half = step * 0.5;
    for (final tick in ticks) {
      if (value >= tick.x - half && value < tick.x + half) {
        return tick.label;
      }
    }
    return null;
  }

  static String _formatDayMonth(double epochMs) {
    return formatShortDayMonth(
      DateTime.fromMillisecondsSinceEpoch(epochMs.round(), isUtc: true),
      utc: true,
    );
  }

  static String _formatMonthYear(double epochMs) {
    return formatShortMonthYear(
      DateTime.fromMillisecondsSinceEpoch(epochMs.round(), isUtc: true),
    );
  }

  static bool _shouldShowOverlayDots(
    List<({double x, double value})> points, {
    required double axisSpan,
  }) {
    if (points.length == 1) return true;
    if (points.length > 31 || axisSpan <= 0) return false;
    final firstX = points.first.x;
    final lastX = points.last.x;
    final avgStep = (lastX - firstX).abs() / (points.length - 1);
    return avgStep / axisSpan >= 0.045;
  }

  static String _formatOverlayDateRange(
    List<({double x, double value})> points,
  ) {
    var minX = points.first.x;
    var maxX = points.first.x;
    for (final p in points) {
      if (p.x < minX) minX = p.x;
      if (p.x > maxX) maxX = p.x;
    }
    final first = DateTime.fromMillisecondsSinceEpoch(minX.round());
    final last = DateTime.fromMillisecondsSinceEpoch(maxX.round());
    final sameDay =
        first.year == last.year &&
        first.month == last.month &&
        first.day == last.day;
    if (sameDay) {
      return formatShortDate(first);
    }
    if (first.year == last.year) {
      return '${formatShortDayMonth(first)} – ${formatShortDayMonth(last)}';
    }
    return '${formatShortDate(first)} – ${formatShortDate(last)}';
  }

  static String _formatOverlayTick(double value) {
    if (value.abs() >= 100) return value.round().toString();
    return value.toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '');
  }

  static String _formatAxisNumber(double value) {
    if ((value - value.roundToDouble()).abs() < 1e-6) {
      return value.round().toString();
    }
    return value.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
  }
}

class _ClinicalMarkerDotPainter extends FlDotPainter {
  const _ClinicalMarkerDotPainter({
    required this.status,
    required this.normalColor,
    required this.alertColor,
    required this.noRangeColor,
    required this.strokeColor,
    required this.radius,
    required this.selected,
  });

  final TrendPointStatus status;
  final Color normalColor;
  final Color alertColor;
  final Color noRangeColor;
  final Color strokeColor;
  final double radius;
  final bool selected;

  @override
  Color get mainColor {
    if (status.isAbnormal) return alertColor;
    if (status == TrendPointStatus.noRange) return noRangeColor;
    return normalColor;
  }

  @override
  void draw(Canvas canvas, FlSpot spot, Offset offsetInCanvas) {
    if (selected) {
      final haloPaint = Paint()
        ..color = mainColor.withValues(alpha: 0.18)
        ..style = PaintingStyle.fill;
      canvas.drawCircle(offsetInCanvas, radius + 5, haloPaint);
    }

    final fillPaint = Paint()
      ..color = mainColor
      ..style = PaintingStyle.fill;
    final strokePaint = Paint()
      ..color = strokeColor
      ..strokeWidth = 1.6
      ..style = PaintingStyle.stroke;

    if (status.isHigh || status.isLow) {
      final r = radius + 0.8;
      final path = ui.Path();
      if (status.isHigh) {
        path.moveTo(offsetInCanvas.dx, offsetInCanvas.dy - r);
        path.lineTo(offsetInCanvas.dx + r, offsetInCanvas.dy + r * 0.85);
        path.lineTo(offsetInCanvas.dx - r, offsetInCanvas.dy + r * 0.85);
      } else {
        path.moveTo(offsetInCanvas.dx, offsetInCanvas.dy + r);
        path.lineTo(offsetInCanvas.dx + r, offsetInCanvas.dy - r * 0.85);
        path.lineTo(offsetInCanvas.dx - r, offsetInCanvas.dy - r * 0.85);
      }
      path.close();
      canvas.drawPath(path, fillPaint);
      canvas.drawPath(path, strokePaint);
      return;
    }

    canvas.drawCircle(offsetInCanvas, radius, fillPaint);
    canvas.drawCircle(offsetInCanvas, radius, strokePaint);
  }

  @override
  Size getSize(FlSpot spot) => Size.fromRadius(radius + 2);

  @override
  FlDotPainter lerp(FlDotPainter a, FlDotPainter b, double t) {
    if (a is! _ClinicalMarkerDotPainter || b is! _ClinicalMarkerDotPainter) {
      return b;
    }
    return _ClinicalMarkerDotPainter(
      status: t < 0.5 ? a.status : b.status,
      normalColor: Color.lerp(a.normalColor, b.normalColor, t) ?? b.normalColor,
      alertColor: Color.lerp(a.alertColor, b.alertColor, t) ?? b.alertColor,
      noRangeColor:
          Color.lerp(a.noRangeColor, b.noRangeColor, t) ?? b.noRangeColor,
      strokeColor: Color.lerp(a.strokeColor, b.strokeColor, t) ?? b.strokeColor,
      radius: a.radius + (b.radius - a.radius) * t,
      selected: t < 0.5 ? a.selected : b.selected,
    );
  }

  @override
  List<Object?> get props => [
    status,
    normalColor,
    alertColor,
    noRangeColor,
    strokeColor,
    radius,
    selected,
  ];
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({required this.swatch, required this.label});

  final Widget swatch;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        swatch,
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            label,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(fontSize: 11.5),
          ),
        ),
      ],
    );
  }
}

class _LegendGlyph extends StatelessWidget {
  const _LegendGlyph({required this.status, required this.color});

  final TrendPointStatus status;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: const Size(10, 10),
      painter: _LegendGlyphPainter(status: status, color: color),
    );
  }
}

class _LegendGlyphPainter extends CustomPainter {
  const _LegendGlyphPainter({required this.status, required this.color});

  final TrendPointStatus status;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    final cx = size.width / 2;
    final cy = size.height / 2;
    if (status.isHigh) {
      final path = ui.Path()
        ..moveTo(cx, 1)
        ..lineTo(size.width - 1, size.height - 1)
        ..lineTo(1, size.height - 1)
        ..close();
      canvas.drawPath(path, paint);
      return;
    }
    if (status.isLow) {
      final path = ui.Path()
        ..moveTo(cx, size.height - 1)
        ..lineTo(size.width - 1, 1)
        ..lineTo(1, 1)
        ..close();
      canvas.drawPath(path, paint);
      return;
    }
    canvas.drawCircle(Offset(cx, cy), 4, paint);
  }

  @override
  bool shouldRepaint(_LegendGlyphPainter oldDelegate) =>
      oldDelegate.status != status || oldDelegate.color != color;
}
