import 'dart:ui' show PathMetric;

import 'package:material_ui/material_ui.dart';

class StrandWatermark extends StatelessWidget {
  const StrandWatermark({
    super.key,
    this.width = 140,
    this.height = 72,
    this.opacity,
  });

  final double width;
  final double height;
  final double? opacity;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final effectiveOpacity =
        opacity ?? (theme.brightness == Brightness.dark ? 0.34 : 0.25);

    return IgnorePointer(
      child: ExcludeSemantics(
        child: Opacity(
          opacity: effectiveOpacity,
          child: CustomPaint(
            size: Size(width, height),
            painter: _StrandWatermarkPainter(
              strokeColor: colors.primary,
              beaconColor: colors.tertiary,
            ),
          ),
        ),
      ),
    );
  }
}

class _StrandWatermarkPainter extends CustomPainter {
  const _StrandWatermarkPainter({
    required this.strokeColor,
    required this.beaconColor,
  });

  final Color strokeColor;
  final Color beaconColor;

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 136;
    final sy = size.height / 68;
    Offset pt(double x, double y) => Offset(x * sx, y * sy);

    final path = Path()
      ..moveTo(4 * sx, 44 * sy)
      ..lineTo(30 * sx, 22 * sy)
      ..lineTo(58 * sx, 52 * sy)
      ..lineTo(88 * sx, 18 * sy)
      ..lineTo(116 * sx, 36 * sy)
      ..lineTo(130 * sx, 14 * sy);

    final stroke = Paint()
      ..color = strokeColor
      ..strokeWidth = 3.2 * sx
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    canvas.drawPath(path, stroke);

    final nodePaint = Paint()..color = strokeColor;
    for (final point in [pt(30, 22), pt(58, 52), pt(88, 18)]) {
      canvas.drawCircle(point, 4.0 * sx, nodePaint);
    }
    canvas.drawCircle(pt(130, 14), 6.2 * sx, Paint()..color = beaconColor);
  }

  @override
  bool shouldRepaint(covariant _StrandWatermarkPainter oldDelegate) {
    return oldDelegate.strokeColor != strokeColor ||
        oldDelegate.beaconColor != beaconColor;
  }
}

class StrandEmptyGraphic extends StatelessWidget {
  const StrandEmptyGraphic({super.key, this.width = 120, this.height = 46});

  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: CustomPaint(
        size: Size(width, height),
        painter: _StrandEmptyGraphicPainter(
          bandColor: colors.surfaceContainerHigh,
          strokeColor: colors.primary,
          nodeFillColor: colors.surfaceContainerLow,
          beaconColor: colors.tertiary,
        ),
      ),
    );
  }
}

class _StrandEmptyGraphicPainter extends CustomPainter {
  const _StrandEmptyGraphicPainter({
    required this.bandColor,
    required this.strokeColor,
    required this.nodeFillColor,
    required this.beaconColor,
  });

  final Color bandColor;
  final Color strokeColor;
  final Color nodeFillColor;
  final Color beaconColor;

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 110;
    final sy = size.height / 44;
    Offset pt(double x, double y) => Offset(x * sx, y * sy);

    final bandRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(6 * sx, 16 * sy, 98 * sx, 16 * sy),
      Radius.circular(8 * sy),
    );
    canvas.drawRRect(bandRect, Paint()..color = bandColor);

    final rawPath = Path()
      ..moveTo(12 * sx, 28 * sy)
      ..lineTo(32 * sx, 19 * sy)
      ..lineTo(54 * sx, 31 * sy)
      ..lineTo(76 * sx, 14 * sy)
      ..lineTo(96 * sx, 20 * sy);

    final dashed = _dashPath(rawPath, dashLength: 4 * sx, gapLength: 4 * sx);
    canvas.drawPath(
      dashed,
      Paint()
        ..color = strokeColor
        ..strokeWidth = 2.4 * sx
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke,
    );

    final fillPaint = Paint()..color = nodeFillColor;
    final ringPaint = Paint()
      ..color = strokeColor
      ..strokeWidth = 2.0 * sx
      ..style = PaintingStyle.stroke;

    for (final point in [pt(32, 19), pt(54, 31), pt(76, 14)]) {
      canvas.drawCircle(point, 3.4 * sx, fillPaint);
      canvas.drawCircle(point, 3.4 * sx, ringPaint);
    }

    canvas.drawCircle(pt(96, 20), 5.0 * sx, Paint()..color = beaconColor);
  }

  static Path _dashPath(
    Path source, {
    required double dashLength,
    required double gapLength,
  }) {
    final dest = Path();
    for (final PathMetric metric in source.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final next = (distance + dashLength).clamp(0.0, metric.length);
        dest.addPath(metric.extractPath(distance, next), Offset.zero);
        distance += dashLength + gapLength;
      }
    }
    return dest;
  }

  @override
  bool shouldRepaint(covariant _StrandEmptyGraphicPainter oldDelegate) {
    return oldDelegate.bandColor != bandColor ||
        oldDelegate.strokeColor != strokeColor ||
        oldDelegate.nodeFillColor != nodeFillColor ||
        oldDelegate.beaconColor != beaconColor;
  }
}
