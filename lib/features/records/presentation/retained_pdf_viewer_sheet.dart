import 'dart:async';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/core/fhir/fhir_resources.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/core/widgets/pdf_page_preview.dart';
import 'package:phr/features/ingestion/domain/pdf_document_models.dart';
import 'package:phr/features/records/domain/records_models.dart';
import 'package:phr/features/records/domain/records_service.dart';

Future<void> showRetainedPdfViewerSheet(
  BuildContext context, {
  required FhirDiagnosticReport report,
  required RecordsService recordsService,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (sheetContext) =>
        _RetainedPdfViewerSheet(report: report, recordsService: recordsService),
  );
}

class _RetainedPdfViewerSheet extends StatefulWidget {
  const _RetainedPdfViewerSheet({
    required this.report,
    required this.recordsService,
  });

  final FhirDiagnosticReport report;
  final RecordsService recordsService;

  @override
  State<_RetainedPdfViewerSheet> createState() =>
      _RetainedPdfViewerSheetState();
}

class _RetainedPdfViewerSheetState extends State<_RetainedPdfViewerSheet> {
  final TransformationController _transformationController =
      TransformationController();

  bool _loadingDocument = true;
  bool _loadingPage = false;
  bool _zoomedIn = false;
  String? _errorMessage;
  RetainedPdfDocument? _document;
  int _currentPage = 1;
  ui.Image? _decodedImage;

  @override
  void initState() {
    super.initState();
    unawaited(_loadDocument());
  }

  @override
  void dispose() {
    _transformationController.dispose();
    _decodedImage?.dispose();
    super.dispose();
  }

  Future<void> _loadDocument() async {
    setState(() {
      _loadingDocument = true;
      _errorMessage = null;
    });

    final loaded = await widget.recordsService.loadRetainedPdf(widget.report);
    if (!mounted) return;

    if (loaded is Failure<RetainedPdfDocument>) {
      setState(() {
        _loadingDocument = false;
        _errorMessage = loaded.error.message;
      });
      return;
    }

    final doc = (loaded as Success<RetainedPdfDocument>).value;
    setState(() {
      _document = doc;
      _loadingDocument = false;
      _currentPage = 1;
    });
    await _loadPage(1);
  }

  Future<void> _loadPage(int pageNumber) async {
    final doc = _document;
    if (doc == null) return;

    setState(() {
      _loadingPage = true;
      _errorMessage = null;
    });

    final rendered = await widget.recordsService.renderRetainedPdfPage(
      pdfBytes: doc.pdfBytes,
      pageNumber: pageNumber,
    );
    if (!mounted) return;

    if (rendered is Failure<RenderedPagePreview>) {
      setState(() {
        _loadingPage = false;
        _errorMessage = rendered.error.message;
      });
      return;
    }

    final preview = (rendered as Success<RenderedPagePreview>).value;
    if (preview.width <= 0 ||
        preview.height <= 0 ||
        preview.rgbaBytes.isEmpty) {
      setState(() {
        _loadingPage = false;
        _errorMessage = 'Page preview is empty.';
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
      _loadingPage = false;
    });
    previous?.dispose();
  }

  void _goToPage(int pageNumber) {
    final doc = _document;
    if (doc == null) return;
    final clamped = pageNumber.clamp(1, doc.pageCount < 1 ? 1 : doc.pageCount);
    if (clamped == _currentPage) return;
    setState(() {
      _currentPage = clamped;
      _zoomedIn = false;
    });
    _transformationController.value = Matrix4.identity();
    unawaited(_loadPage(clamped));
  }

  void _toggleZoom() {
    setState(() {
      _zoomedIn = !_zoomedIn;
    });
    _transformationController.value = _zoomedIn
        ? (Matrix4.identity()..scaleByDouble(1.5, 1.5, 1.0, 1.0))
        : Matrix4.identity();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final layout = context.layoutTokens;

    final doc = _document;
    final pageCount = doc?.pageCount ?? 1;
    final subtitle = doc == null
        ? widget.report.title
        : '${widget.report.title} · ${formatAttachmentSize(doc.sizeBytes)}';

    return FractionallySizedBox(
      heightFactor: 0.88,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          layout.pageHorizontalPadding,
          0,
          layout.pageHorizontalPadding,
          16 + MediaQuery.paddingOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Original PDF', style: theme.textTheme.titleLarge),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Close'),
                ),
              ],
            ),
            if (doc != null) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ActionChip(
                    onPressed: _toggleZoom,
                    avatar: Icon(
                      _zoomedIn
                          ? Icons.zoom_out_rounded
                          : Icons.zoom_in_rounded,
                      size: 18,
                    ),
                    label: Text(_zoomedIn ? 'Zoom: 150%' : 'Zoom: 100%'),
                  ),
                  PdfPagePaginationControls(
                    currentPage: _currentPage,
                    pageCount: pageCount,
                    onGoToPage: _goToPage,
                  ),
                ],
              ),
            ],
            const SizedBox(height: 10),
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: colors.surfaceContainer,
                  borderRadius: BorderRadius.circular(18),
                ),
                clipBehavior: Clip.antiAlias,
                child: PdfPageImageViewport(
                  isLoading: _loadingDocument || _loadingPage,
                  errorMessage: _errorMessage,
                  image: _decodedImage,
                  transformationController: _transformationController,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
