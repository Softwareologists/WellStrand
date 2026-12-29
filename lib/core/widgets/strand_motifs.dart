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
        child: CustomPaint(
          size: Size(width, height),
          painter: _StrandWatermarkPainter(
            strokeColor: colors.primary.withValues(alpha: effectiveOpacity),
            beaconColor: colors.tertiary.withValues(alpha: effectiveOpacity),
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
