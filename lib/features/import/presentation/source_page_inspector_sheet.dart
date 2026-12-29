import 'package:material_ui/material_ui.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/import/presentation/source_page_view.dart';
import 'package:phr/features/ingestion/domain/pdf_document_models.dart';

Future<void> showSourcePageInspectorSheet(
  BuildContext context, {
  required IngestedPdfDocument document,
  required Future<Result<RenderedPagePreview>> Function(int pageNumber)
  renderPage,
  int initialPage = 1,
  String? highlightSnippet,
  String? highlightLabel,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (sheetContext) => _SourcePageInspectorSheet(
      document: document,
      renderPage: renderPage,
      initialPage: initialPage,
      highlightSnippet: highlightSnippet,
      highlightLabel: highlightLabel,
    ),
  );
}

class _SourcePageInspectorSheet extends StatelessWidget {
  const _SourcePageInspectorSheet({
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
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final layout = context.layoutTokens;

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
                      Text(
                        l10n.importSourcePdfTitle,
                        style: theme.textTheme.titleLarge,
                      ),
                      Text(
                        document.fileName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(l10n.commonClose),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Expanded(
              child: SourcePageView(
                document: document,
                renderPage: renderPage,
                initialPage: initialPage,
                highlightSnippet: highlightSnippet,
                highlightLabel: highlightLabel,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
