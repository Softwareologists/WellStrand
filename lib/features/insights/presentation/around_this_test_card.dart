import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/features/insights/presentation/insights_controller.dart';

/// Hidden until at least one home reading qualifies for the draw date.
class AroundThisTestCard extends ConsumerWidget {
  const AroundThisTestCard({
    super.key,
    required this.profileId,
    required this.drawDate,
    this.includeCycleDay = false,
  });

  final String profileId;
  final DateTime drawDate;
  final bool includeCycleDay;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final around = ref
        .watch(
          aroundThisTestProvider((
            profileId: profileId,
            drawDate: drawDate,
            includeCycleDay: includeCycleDay,
          )),
        )
        .value;
    if (around == null || around.lines.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final layout = context.layoutTokens;

    return Padding(
      padding: EdgeInsets.only(top: layout.sectionSpacing),
      child: Card(
        key: const ValueKey('around_this_test_card'),
        child: Padding(
          padding: EdgeInsets.all(layout.cardPadding),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.l10n.insightsAroundThisTestTitle,
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              for (final line in around.lines)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(line.label, style: theme.textTheme.bodyMedium),
                            Text(line.window, style: theme.textTheme.bodySmall),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        line.formattedValue,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
