import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/core/widgets/brand_graphics.dart';
import 'package:phr/core/widgets/segmented_list_group.dart';
import 'package:phr/features/parsing/domain/layout_template_models.dart';
import 'package:phr/features/parsing/presentation/learned_templates_controller.dart';
import 'package:phr/core/widgets/adaptive_layout.dart';

class LearnedTemplatesScreen extends ConsumerWidget {
  const LearnedTemplatesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final vendorsAsync = ref.watch(learnedTemplatesControllerProvider);
    final vendors = vendorsAsync.value ?? const [];

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.parsingTitle),
        actions: [
          if (vendors.isNotEmpty)
            TextButton(
              onPressed: () => _confirmResetAll(context, ref),
              child: Text(l10n.parsingResetAll),
            ),
        ],
      ),
      body: ReadableWidthContainer(
        child: vendorsAsync.when(
          loading: () => const Center(child: LoadingIndicator()),
          error: (error, _) {
            final message = error is AppFailure
                ? error.localizedMessage(l10n)
                : l10n.parsingLoadError('$error');
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(message, textAlign: TextAlign.center),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: () => ref
                          .read(learnedTemplatesControllerProvider.notifier)
                          .refresh(),
                      child: Text(l10n.commonRetry),
                    ),
                  ],
                ),
              ),
            );
          },
          data: (items) {
            if (items.isEmpty) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      PhrIllustration(
                        kind: PhrIllustrationKind.emptyTemplates,
                        height: 132,
                        semanticsLabel: l10n.parsingEmptySemantics,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        l10n.parsingEmptyTitle,
                        style: Theme.of(context)
                            .textTheme
                            .titleMediumEmphasized,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        l10n.parsingEmptySubtitle,
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              );
            }

            return ListView.separated(
              padding: EdgeInsets.fromLTRB(
                16,
                16,
                16,
                16 + MediaQuery.paddingOf(context).bottom,
              ),
              itemCount: items.length,
              separatorBuilder: (_, _) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                final vendor = items[index];
                final formatTitle = l10n.parsingFormatTitle(index + 1);
                final layoutLabel = l10n.parsingPageLayoutCount(
                  vendor.pageTemplates.length,
                );

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                      title: Text(
                        formatTitle,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      subtitle: Text(
                        l10n.parsingConfirmedSummary(
                          layoutLabel,
                          vendor.confirmedCount,
                        ),
                      ),
                      trailing: IconButton(
                        tooltip: l10n.parsingResetVendorTooltip,
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => _confirmDeleteVendor(
                          context,
                          ref,
                          vendor: vendor,
                          formatTitle: formatTitle,
                        ),
                      ),
                    ),
                    SegmentedListGroup(
                      children: [
                        for (final pt in vendor.templatesList)
                          ListTile(
                            title: Text(
                              pt.headerColumns.isNotEmpty
                                  ? pt.headerColumns.join(' | ')
                                  : l10n.parsingColumnsLabel(
                                      pt.delimiter.wireValue,
                                      pt.expectedColumnCount,
                                    ),
                            ),
                            subtitle: Text(
                              l10n.parsingLayoutMeta(
                                pt.confirmedCount,
                                _shortHash(pt.pageLayoutHash),
                              ),
                            ),
                            trailing: IconButton(
                              tooltip: l10n.parsingRemovePageLayoutTooltip,
                              icon: const Icon(Icons.close),
                              onPressed: () => _confirmDeletePageTemplate(
                                context,
                                ref,
                                vendor: vendor,
                                formatTitle: formatTitle,
                                pageTemplate: pt,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }

  static String _shortHash(String hash) =>
      hash.length >= 8 ? hash.substring(0, 8) : hash;

  Future<void> _confirmDeletePageTemplate(
    BuildContext context,
    WidgetRef ref, {
    required VendorLayoutTemplates vendor,
    required String formatTitle,
    required LearnedPageTemplate pageTemplate,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final l10n = dialogContext.l10n;
        return AlertDialog(
          title: Text(l10n.parsingRemovePageLayoutTitle),
          content: Text(
            l10n.parsingRemovePageLayoutBody(
              _shortHash(pageTemplate.pageLayoutHash),
              formatTitle,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(l10n.commonCancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(l10n.commonRemove),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !context.mounted) return;

    final result = await ref
        .read(learnedTemplatesControllerProvider.notifier)
        .deletePageTemplate(
          vendorId: vendor.id,
          pageLayoutHash: pageTemplate.pageLayoutHash,
        );
    if (!context.mounted) return;
    _showResultSnackBar(
      context,
      result,
      successMessage: context.l10n.parsingRemovedPageLayout(formatTitle),
    );
  }

  Future<void> _confirmDeleteVendor(
    BuildContext context,
    WidgetRef ref, {
    required VendorLayoutTemplates vendor,
    required String formatTitle,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final l10n = dialogContext.l10n;
        return AlertDialog(
          title: Text(l10n.parsingResetVendorTitle),
          content: Text(l10n.parsingResetVendorBody(formatTitle)),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(l10n.commonCancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(l10n.commonReset),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !context.mounted) return;

    final result = await ref
        .read(learnedTemplatesControllerProvider.notifier)
        .deleteVendor(vendor.id);
    if (!context.mounted) return;
    _showResultSnackBar(
      context,
      result,
      successMessage: context.l10n.parsingRemovedVendor(formatTitle),
    );
  }

  Future<void> _confirmResetAll(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final l10n = dialogContext.l10n;
        return AlertDialog(
          title: Text(l10n.parsingResetAllTitle),
          content: Text(l10n.parsingResetAllBody),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(l10n.commonCancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(l10n.parsingResetAll),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !context.mounted) return;

    final result = await ref
        .read(learnedTemplatesControllerProvider.notifier)
        .resetAllTemplates();
    if (!context.mounted) return;
    _showResultSnackBar(
      context,
      result,
      successMessage: context.l10n.parsingClearedAll,
    );
  }

  void _showResultSnackBar(
    BuildContext context,
    Result<void> result, {
    required String successMessage,
  }) {
    final text = result.when(
      success: (_) => successMessage,
      failure: (error) => error.localizedMessage(context.l10n),
    );
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }
}
