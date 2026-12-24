import 'package:material_ui/material_ui.dart';
import 'package:qr/qr.dart';

class QrMatrixView extends StatefulWidget {
  const QrMatrixView({
    super.key,
    required this.data,
    this.size = 260,
    this.quietZoneModules = 4,
  });

  final String data;
  final double size;
  final int quietZoneModules;

  static const Color highContrastBackground = Color(0xFFFFFFFF);
  static const Color highContrastForeground = Color(0xFF000000);

  @override
  State<QrMatrixView> createState() => _QrMatrixViewState();
}

class _QrMatrixViewState extends State<QrMatrixView> {
  late QrImage _qrImage;

  @override
  void initState() {
    super.initState();
    _qrImage = _buildQrImage(widget.data);
  }

  @override
  void didUpdateWidget(QrMatrixView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.data != widget.data) {
      _qrImage = _buildQrImage(widget.data);
    }
  }

  static QrImage _buildQrImage(String data) {
    final qrCode = QrCode.fromData(
      data: data,
      errorCorrectLevel: QrErrorCorrectLevel.M,
    );
    return QrImage(qrCode);
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      image: true,
      label: 'QR code for offline record transfer',
      child: Container(
        key: const ValueKey('qr_high_contrast_card'),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: QrMatrixView.highContrastBackground,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
        ),
        child: SizedBox(
          width: widget.size,
          height: widget.size,
          child: CustomPaint(
            painter: _QrCodePainter(
              qrImage: _qrImage,
              quietZoneModules: widget.quietZoneModules,
            ),
          ),
        ),
      ),
    );
  }
}

class _QrCodePainter extends CustomPainter {
  const _QrCodePainter({required this.qrImage, required this.quietZoneModules});

  final QrImage qrImage;
  final int quietZoneModules;

  @override
  void paint(Canvas canvas, Size size) {
    final bgPaint = Paint()..color = QrMatrixView.highContrastBackground;
    canvas.drawRect(Offset.zero & size, bgPaint);

    final moduleCount = qrImage.moduleCount;
    final totalModules = moduleCount + (quietZoneModules * 2);
    final moduleSize = size.shortestSide / totalModules;

    final fgPaint = Paint()
      ..color = QrMatrixView.highContrastForeground
      ..isAntiAlias = false;

    for (var row = 0; row < moduleCount; row++) {
      for (var col = 0; col < moduleCount; col++) {
        if (!qrImage.isDark(row, col)) continue;
        final left = (col + quietZoneModules) * moduleSize;
        final top = (row + quietZoneModules) * moduleSize;
        canvas.drawRect(
          Rect.fromLTWH(left, top, moduleSize + 0.25, moduleSize + 0.25),
          fgPaint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _QrCodePainter oldDelegate) =>
      oldDelegate.qrImage != qrImage ||
      oldDelegate.quietZoneModules != quietZoneModules;
}
