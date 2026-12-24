import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/app/route_wrappers.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/normalization/match_rule_providers.dart';
import 'package:phr/core/normalization/match_rules.dart';
import 'package:phr/core/normalization/specimen.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/core/widgets/adaptive_layout.dart';
import 'package:phr/core/widgets/segmented_list_group.dart';

/// Lists the test name matches the user saved during import and lets them
/// remove each one.
class MatchRulesScreen extends ConsumerWidget {
  const MatchRulesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rulesAsync = ref.watch(matchRulesProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Test name matches')),
      body: ReadableWidthContainer(
        child: rulesAsync.when(
          loading: () => const Center(child: LoadingIndicator()),
          error: (error, _) => Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    error is AppFailure
                        ? error.message
                        : 'Failed to load test name matches: $error',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: () => ref.invalidate(matchRulesProvider),
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),
          ),
          data: (rules) {
            if (rules.isEmpty) {
              return const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'No saved matches yet. When you accept or reject a '
                    'suggested match during import, it appears here.',
                    textAlign: TextAlign.center,
                  ),
                ),
              );
            }
            return ListView(
              padding: EdgeInsets.fromLTRB(
                16,
                16,
                16,
                16 + MediaQuery.paddingOf(context).bottom,
              ),
              children: [
                SegmentedListGroup(
                  children: [
                    for (final rule in rules)
                      ListTile(
                        key: ValueKey('match_rule_${rule.id}'),
                        title: Text(rule.printedLabel ?? rule.normalizedLabel),
                        subtitle: Text(_subtitle(rule)),
                        trailing: IconButton(
                          icon: const Icon(Icons.delete_outline_rounded),
                          tooltip: 'Remove',
                          onPressed: () => _confirmRemove(context, ref, rule),
                        ),
                      ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  static String _subtitle(MatchRule rule) {
    final base = rule.decision == MatchDecision.accept
        ? 'Joined with ${rule.targetName ?? rule.targetCode ?? 'another test'}'
        : 'Kept separate';
    return rule.specimen == Specimen.blood
        ? base
        : '$base · ${rule.specimen.label}';
  }

  Future<void> _confirmRemove(
    BuildContext context,
    WidgetRef ref,
    MatchRule rule,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Remove this match?'),
        content: const Text(
          'Past readings with this name go back to their own trend.',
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
    final messenger = ScaffoldMessenger.of(context);
    final result = await ref.read(matchRuleServiceProvider).removeRule(rule.id);
    if (result is Failure<void>) {
      messenger.showSnackBar(
        const SnackBar(content: Text("Couldn't remove the match")),
      );
      return;
    }
    ref.invalidate(matchRulesProvider);
    await refreshAfterHealthDataImport(ref);
  }
}
