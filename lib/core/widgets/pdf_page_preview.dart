import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

Future<ui.Image> decodeRgbaPreview({
  required List<int> rgbaBytes,
  required int width,
  required int height,
}) {
  final completer = Completer<ui.Image>();
  ui.decodeImageFromPixels(
    Uint8List.fromList(rgbaBytes),
    width,
    height,
    ui.PixelFormat.rgba8888,
    completer.complete,
  );
  return completer.future;
}

class PdfPagePaginationControls extends StatelessWidget {
  const PdfPagePaginationControls({
    super.key,
    required this.currentPage,
    required this.pageCount,
    required this.onGoToPage,
  });

  final int currentPage;
  final int pageCount;
  final ValueChanged<int> onGoToPage;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (pageCount > 1) ...[
          IconButton(
            tooltip: 'Previous page',
            onPressed: currentPage > 1
                ? () => onGoToPage(currentPage - 1)
                : null,
            icon: const Icon(Icons.chevron_left_rounded),
          ),
          Text(
            'Page $currentPage of $pageCount',
            style: theme.textTheme.labelMedium?.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          IconButton(
            tooltip: 'Next page',
            onPressed: currentPage < pageCount
                ? () => onGoToPage(currentPage + 1)
                : null,
            icon: const Icon(Icons.chevron_right_rounded),
          ),
        ] else
          Text(
            'Page 1 of 1',
            style: theme.textTheme.labelMedium?.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
      ],
    );
  }
}

class PdfPageImageViewport extends StatelessWidget {
  const PdfPageImageViewport({
    super.key,
    required this.isLoading,
    required this.errorMessage,
    required this.image,
    this.transformationController,
    this.overlayBuilder,
  });

  final bool isLoading;
  final String? errorMessage;
  final ui.Image? image;
  final TransformationController? transformationController;
  final Widget Function(BuildContext context, BoxConstraints constraints)?
  overlayBuilder;

  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      return const Center(child: LoadingIndicator());
    }
    if (errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(errorMessage!, textAlign: TextAlign.center),
        ),
      );
    }
    final decoded = image;
    if (decoded == null) {
      return Center(
        child: Text(
          'Page preview unavailable.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      );
    }
    return InteractiveViewer(
      transformationController: transformationController,
      minScale: 1,
      maxScale: 4,
      child: Center(
        child: AspectRatio(
          aspectRatio: decoded.width / decoded.height,
          child: overlayBuilder == null
              ? RawImage(image: decoded, fit: BoxFit.fill)
              : LayoutBuilder(
                  builder: (context, constraints) => Stack(
                    fit: StackFit.expand,
                    children: [
                      RawImage(image: decoded, fit: BoxFit.fill),
                      overlayBuilder!(context, constraints),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}
