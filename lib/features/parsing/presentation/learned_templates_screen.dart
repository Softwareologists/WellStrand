import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/errors/app_failure.dart';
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
    final vendorsAsync = ref.watch(learnedTemplatesControllerProvider);
    final vendors = vendorsAsync.value ?? const [];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Learned Lab Templates'),
        actions: [
          if (vendors.isNotEmpty)
            TextButton(
              onPressed: () => _confirmResetAll(context, ref),
              child: const Text('Reset All'),
            ),
        ],
      ),
      body: ReadableWidthContainer(
        child: vendorsAsync.when(
          loading: () => const Center(child: LoadingIndicator()),
          error: (error, _) {
            final message = error is AppFailure
                ? error.message
                : 'Failed to load learned templates: $error';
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
                      child: const Text('Retry'),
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
                      const PhrIllustration(
                        kind: PhrIllustrationKind.emptyTemplates,
                        height: 132,
                        semanticsLabel: 'No learned lab templates yet',
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'No learned lab templates yet',
                        style: Theme.of(context)
                            .textTheme
                            .titleMediumEmphasized,
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Confirming a parsed lab report saves its layout here for instant future parsing.',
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
                final pageCount = vendor.pageTemplates.length;
                final layoutLabel = pageCount == 1
                    ? '1 page layout'
                    : '$pageCount page layouts';

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                      title: Text(
                        vendor.vendorName,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      subtitle: Text(
                        '$layoutLabel • Confirmed ${vendor.confirmedCount}x',
                      ),
                      trailing: IconButton(
                        tooltip: 'Reset vendor',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () =>
                            _confirmDeleteVendor(context, ref, vendor),
                      ),
                    ),
                    SegmentedListGroup(
                      children: [
                        for (final pt in vendor.templatesList)
                          ListTile(
                            title: Text(
                              pt.headerColumns.isNotEmpty
                                  ? pt.headerColumns.join(' | ')
                                  : '${pt.delimiter.wireValue} (${pt.expectedColumnCount} cols)',
                            ),
                            subtitle: Text(
                              'Confirmed ${pt.confirmedCount}x • #${_shortHash(pt.pageLayoutHash)}',
                            ),
                            trailing: IconButton(
                              tooltip: 'Remove page layout',
                              icon: const Icon(Icons.close),
                              onPressed: () => _confirmDeletePageTemplate(
                                context,
                                ref,
                                vendor: vendor,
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
    required LearnedPageTemplate pageTemplate,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Remove Page Layout'),
        content: Text(
          'Remove layout #${_shortHash(pageTemplate.pageLayoutHash)} from ${vendor.vendorName}?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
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
      successMessage: 'Removed page layout from ${vendor.vendorName}.',
    );
  }

  Future<void> _confirmDeleteVendor(
    BuildContext context,
    WidgetRef ref,
    VendorLayoutTemplates vendor,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Reset Vendor Templates'),
        content: Text(
          'Remove all learned page layouts for ${vendor.vendorName}? Future reports will use full parsing until re-confirmed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Reset'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    final result = await ref
        .read(learnedTemplatesControllerProvider.notifier)
        .deleteVendor(vendor.id);
    if (!context.mounted) return;
    _showResultSnackBar(
      context,
      result,
      successMessage: 'Removed templates for ${vendor.vendorName}.',
    );
  }

  Future<void> _confirmResetAll(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Reset All Templates'),
        content: const Text(
          'Clear all learned lab layout templates? Future reports will be parsed from scratch until re-confirmed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Reset All'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    final result = await ref
        .read(learnedTemplatesControllerProvider.notifier)
        .resetAllTemplates();
    if (!context.mounted) return;
    _showResultSnackBar(
      context,
      result,
      successMessage: 'Cleared all learned lab templates.',
    );
  }

  void _showResultSnackBar(
    BuildContext context,
    Result<void> result, {
    required String successMessage,
  }) {
    final text = result.when(
      success: (_) => successMessage,
      failure: (error) => error.message,
    );
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }
}
