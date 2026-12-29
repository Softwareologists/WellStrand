import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/app/route_wrappers.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/l10n/l10n.dart';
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
    final l10n = context.l10n;
    final rulesAsync = ref.watch(matchRulesProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.settingsMatchRulesTitle)),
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
                        ? error.localizedMessage(l10n)
                        : l10n.settingsMatchRulesLoadError('$error'),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: () => ref.invalidate(matchRulesProvider),
                    child: Text(l10n.commonRetry),
                  ),
                ],
              ),
            ),
          ),
          data: (rules) {
            if (rules.isEmpty) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    l10n.settingsMatchRulesEmpty,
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
                        subtitle: Text(_subtitle(l10n, rule)),
                        trailing: IconButton(
                          icon: const Icon(Icons.delete_outline_rounded),
                          tooltip: l10n.commonRemove,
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

  static String _subtitle(AppLocalizations l10n, MatchRule rule) {
    final base = rule.decision == MatchDecision.accept
        ? l10n.settingsMatchRulesJoinedWith(
            rule.targetName ??
                rule.targetCode ??
                l10n.settingsMatchRulesAnotherTest,
          )
        : l10n.settingsMatchRulesKeptSeparate;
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
      builder: (dialogContext) {
        final l10n = dialogContext.l10n;
        return AlertDialog(
          title: Text(l10n.settingsMatchRulesRemoveTitle),
          content: Text(l10n.settingsMatchRulesRemoveBody),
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
    final messenger = ScaffoldMessenger.of(context);
    final errorMessage = context.l10n.settingsMatchRulesRemoveError;
    final result = await ref.read(matchRuleServiceProvider).removeRule(rule.id);
    if (result is Failure<void>) {
      messenger.showSnackBar(SnackBar(content: Text(errorMessage)));
      return;
    }
    ref.invalidate(matchRulesProvider);
    await refreshAfterHealthDataImport(ref);
  }
}
