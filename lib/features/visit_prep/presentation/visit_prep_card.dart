import 'package:material_ui/material_ui.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/core/theme/design_tokens.dart';

/// The Overview card that opens the visit preparation.
class VisitPrepCard extends StatelessWidget {
  const VisitPrepCard({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: const ValueKey('visit_prep_card'),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.all(context.layoutTokens.cardPadding),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: colors.tertiaryContainer,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  Icons.event_note_outlined,
                  color: colors.tertiary,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.l10n.routeVisitPrepTitle,
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: 1),
                    Text(
                      context.l10n.visitPrepCardSubtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: colors.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}
