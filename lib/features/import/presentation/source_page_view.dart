import 'dart:async';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/core/widgets/pdf_page_preview.dart';
import 'package:phr/features/import/domain/source_highlight_locator.dart';
import 'package:phr/features/ingestion/domain/pdf_document_models.dart';

/// Renders one page of an imported PDF with paging controls, pinch zoom and a
/// highlight over the row that produced an entry.
///
/// The highlight is drawn only on [initialPage], which opens zoomed in on the
/// highlighted row. The parent must give this widget a bounded height. When
/// that height is small, only the page image is shown.
class SourcePageView extends StatefulWidget {
  const SourcePageView({
    super.key,
    required this.document,
    required this.renderPage,
    required this.initialPage,
    this.highlightSnippet,
    this.highlightLabel,
  });

  final IngestedPdfDocument document;
  final Future<Result<RenderedPagePreview>> Function(int pageNumber) renderPage;
  final int initialPage;
  final String? highlightSnippet;
  final String? highlightLabel;

  @override
  State<SourcePageView> createState() => _SourcePageViewState();
}

class _SourcePageViewState extends State<SourcePageView> {
  /// Below this height the highlight chip and page controls are hidden so the
  /// page image keeps the space, for example when the keyboard is open.
  static const double _minHeightForControls = 160;

  /// The highest zoom the page opens at, so a short highlighted row keeps some
  /// of its surroundings in view.
  static const double _maxHighlightZoom = 3;

  /// The share of the viewport the highlighted row fills after zooming.
  static const double _highlightFill = 0.9;

  late int _currentPage;
  final _transformation = TransformationController();
  ({ui.Image image, Size viewport})? _zoomApplied;
  bool _loadingImage = false;
  String? _imageError;
  ui.Image? _decodedImage;
  (int, int, String?, String?)? _cachedHighlightKey;
  NormalizedHighlightBox? _cachedHighlight;

  NormalizedHighlightBox? _highlightFor(IngestedPdfPage page) {
    if (_currentPage != widget.initialPage) return null;
    final key = (
      _currentPage,
      page.pageNumber,
      widget.highlightSnippet,
      widget.highlightLabel,
    );
    if (_cachedHighlightKey == key) return _cachedHighlight;
    final box = SourceHighlightLocator.locateHighlight(
      page: page,
      snippet: widget.highlightSnippet,
      label: widget.highlightLabel,
    );
    _cachedHighlightKey = key;
    _cachedHighlight = box;
    return box;
  }

  @override
  void initState() {
    super.initState();
    final pageCount = widget.document.pages.length;
    _currentPage = widget.initialPage.clamp(1, pageCount < 1 ? 1 : pageCount);
    unawaited(_loadPageImage(_currentPage));
  }

  @override
  void didUpdateWidget(SourcePageView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.document != widget.document ||
        oldWidget.initialPage != widget.initialPage ||
        oldWidget.highlightSnippet != widget.highlightSnippet ||
        oldWidget.highlightLabel != widget.highlightLabel) {
      _cachedHighlightKey = null;
      _cachedHighlight = null;
    }
  }

  @override
  void dispose() {
    _transformation.dispose();
    _decodedImage?.dispose();
    super.dispose();
  }

  Future<void> _loadPageImage(int pageNumber) async {
    setState(() {
      _loadingImage = true;
      _imageError = null;
    });

    final renderedResult = await widget.renderPage(pageNumber);
    if (!mounted) return;

    if (renderedResult is Failure<RenderedPagePreview>) {
      setState(() {
        _loadingImage = false;
        _imageError = renderedResult.error.message;
      });
      return;
    }

    final preview = (renderedResult as Success<RenderedPagePreview>).value;
    if (preview.width <= 0 ||
        preview.height <= 0 ||
        preview.rgbaBytes.isEmpty) {
      setState(() {
        _loadingImage = false;
        _imageError = 'Page preview is empty.';
      });
      return;
    }

    final image = await decodeRgbaPreview(
      rgbaBytes: preview.rgbaBytes,
      width: preview.width,
      height: preview.height,
    );

    if (!mounted || pageNumber != _currentPage) {
      image.dispose();
      return;
    }

    final previous = _decodedImage;
    setState(() {
      _decodedImage = image;
      _loadingImage = false;
    });
    previous?.dispose();
  }

  void _goToPage(int pageNumber) {
    final pageCount = widget.document.pages.length;
    final clamped = pageNumber.clamp(1, pageCount < 1 ? 1 : pageCount);
    if (clamped == _currentPage) return;
    setState(() => _currentPage = clamped);
    unawaited(_loadPageImage(clamped));
  }

  /// Zooms onto [highlightBox] once per decoded image and viewport size, so a
  /// pinch the user made is kept until the page or the space changes. Pages
  /// without a highlight show whole.
  void _scheduleZoom(Size viewport, NormalizedHighlightBox? highlightBox) {
    final image = _decodedImage;
    if (image == null || _loadingImage || _imageError != null) return;
    if (viewport.isEmpty) return;
    final applied = _zoomApplied;
    if (applied != null &&
        applied.image == image &&
        applied.viewport == viewport) {
      return;
    }
    _zoomApplied = (image: image, viewport: viewport);
    final target = highlightBox == null
        ? Matrix4.identity()
        : _zoomOntoHighlight(
            viewport: viewport,
            imageAspectRatio: image.width / image.height,
            highlight: highlightBox,
            maxScale: _maxHighlightZoom,
            fill: _highlightFill,
          );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _transformation.value = target;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final clinical = context.clinicalColors;
    final layout = context.layoutTokens;

    final pageCount = widget.document.pages.length;
    final currentPageObj = widget.document.pages.firstWhere(
      (p) => p.pageNumber == _currentPage,
      orElse: () => widget.document.pages.first,
    );
    final highlightBox = _highlightFor(currentPageObj);

    return LayoutBuilder(
      builder: (context, constraints) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (constraints.maxHeight >= _minHeightForControls) ...[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (highlightBox != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: clinical.reviewBg,
                      borderRadius: BorderRadius.circular(layout.chipRadius),
                    ),
                    child: Text(
                      'Highlighted on page',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: clinical.reviewFg,
                      ),
                    ),
                  )
                else
                  const SizedBox.shrink(),
                PdfPagePaginationControls(
                  currentPage: _currentPage,
                  pageCount: pageCount,
                  onGoToPage: _goToPage,
                ),
              ],
            ),
            const SizedBox(height: 10),
          ],
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: clinical.tonalCard,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: colors.outlineVariant),
              ),
              clipBehavior: Clip.antiAlias,
              child: LayoutBuilder(
                builder: (context, viewportConstraints) {
                  _scheduleZoom(viewportConstraints.biggest, highlightBox);
                  return PdfPageImageViewport(
                    isLoading: _loadingImage,
                    errorMessage: _imageError,
                    image: _decodedImage,
                    transformationController: _transformation,
                    overlayBuilder: highlightBox == null
                        ? null
                        : (context, constraints) => Positioned(
                            key: const ValueKey('source_highlight_overlay'),
                            left: highlightBox.left * constraints.maxWidth,
                            top: highlightBox.top * constraints.maxHeight,
                            width:
                                (highlightBox.right - highlightBox.left) *
                                constraints.maxWidth,
                            height:
                                (highlightBox.bottom - highlightBox.top) *
                                constraints.maxHeight,
                            child: IgnorePointer(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: _highlighterColor,
                                  backgroundBlendMode: BlendMode.multiply,
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                            ),
                          ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Multiplied over the white page, so the printed text stays dark under it.
const Color _highlighterColor = Color(0xFFFFE27A);

/// The transform that centres [highlight] in [viewport] and scales it to fill
/// [fill] of the viewport's width or height, between 1 and [maxScale]. The
/// page is drawn fitted and centred in the viewport with [imageAspectRatio],
/// and the result never pans past the viewport's edges.
Matrix4 _zoomOntoHighlight({
  required Size viewport,
  required double imageAspectRatio,
  required NormalizedHighlightBox highlight,
  required double maxScale,
  required double fill,
}) {
  final fitsWidth = viewport.width / viewport.height < imageAspectRatio;
  final imageSize = fitsWidth
      ? Size(viewport.width, viewport.width / imageAspectRatio)
      : Size(viewport.height * imageAspectRatio, viewport.height);
  final imageOrigin = Offset(
    (viewport.width - imageSize.width) / 2,
    (viewport.height - imageSize.height) / 2,
  );
  final box = Rect.fromLTRB(
    imageOrigin.dx + highlight.left * imageSize.width,
    imageOrigin.dy + highlight.top * imageSize.height,
    imageOrigin.dx + highlight.right * imageSize.width,
    imageOrigin.dy + highlight.bottom * imageSize.height,
  );
  if (box.isEmpty) return Matrix4.identity();
  final scale = [
    viewport.width * fill / box.width,
    viewport.height * fill / box.height,
    maxScale,
  ].reduce((a, b) => a < b ? a : b).clamp(1.0, maxScale);
  final dx = (viewport.width / 2 - scale * box.center.dx).clamp(
    viewport.width - scale * viewport.width,
    0.0,
  );
  final dy = (viewport.height / 2 - scale * box.center.dy).clamp(
    viewport.height - scale * viewport.height,
    0.0,
  );
  return Matrix4.identity()
    ..setEntry(0, 0, scale)
    ..setEntry(1, 1, scale)
    ..setEntry(0, 3, dx)
    ..setEntry(1, 3, dy);
}
