import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/core/widgets/profile_avatar.dart';
import 'package:phr/features/profiles/domain/profile_models.dart';
import 'package:phr/features/profiles/presentation/profile_editor_dialog.dart';
import 'package:phr/features/profiles/presentation/profiles_controller.dart';

Future<void> showProfileSwitcherSheet(
  BuildContext context, {
  required VoidCallback onManageAllProfiles,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (sheetContext) => _ProfileSwitcherSheet(
      onManageAllProfiles: () {
        Navigator.of(sheetContext).pop();
        onManageAllProfiles();
      },
    ),
  );
}

class _ProfileSwitcherSheet extends ConsumerWidget {
  const _ProfileSwitcherSheet({required this.onManageAllProfiles});

  final VoidCallback onManageAllProfiles;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final snapshot = ref.watch(profilesControllerProvider).value;
    final profiles = snapshot?.profiles ?? const <ProfileSummary>[];
    final activeId = snapshot?.activeProfile?.id;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final layout = context.layoutTokens;

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          layout.pageHorizontalPadding,
          0,
          layout.pageHorizontalPadding,
          20,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.profilesSwitchProfileTitle,
                    style: theme.textTheme.titleLarge,
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(l10n.commonDone),
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (final profile in profiles) ...[
              _SwitcherProfileTile(
                profile: profile,
                isActive: profile.id == activeId,
                onSelect: () async {
                  final result = await ref
                      .read(profilesControllerProvider.notifier)
                      .switchActiveProfile(profile.id);
                  if (!context.mounted) return;
                  result.when(
                    success: (_) => Navigator.of(context).pop(),
                    failure: (error) => ScaffoldMessenger.of(context)
                        .showSnackBar(
                          SnackBar(
                            content: Text(error.localizedMessage(context.l10n)),
                          ),
                        ),
                  );
                },
                onEdit: () =>
                    showProfileEditorSheet(context, existing: profile),
              ),
              const SizedBox(height: 10),
            ],
            const SizedBox(height: 6),
            FilledButton.icon(
              onPressed: () => showProfileEditorSheet(context),
              icon: const Icon(Icons.person_add_alt_1_outlined),
              label: Text(l10n.profilesAddFamilyMember),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                backgroundColor: colors.surfaceContainerHigh,
              ),
              onPressed: onManageAllProfiles,
              child: Text(l10n.profilesManageAllProfiles),
            ),
          ],
        ),
      ),
    );
  }
}

class _SwitcherProfileTile extends StatelessWidget {
  const _SwitcherProfileTile({
    required this.profile,
    required this.isActive,
    required this.onSelect,
    required this.onEdit,
  });

  final ProfileSummary profile;
  final bool isActive;
  final VoidCallback onSelect;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final clinical = context.clinicalColors;
    final layout = context.layoutTokens;

    final l10n = context.l10n;
    final meta = _buildMeta(l10n, profile);

    return Material(
      color: isActive ? colors.primaryContainer : colors.surfaceContainer,
      borderRadius: BorderRadius.circular(layout.cardRadius),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        borderRadius: BorderRadius.circular(layout.cardRadius),
        onTap: isActive ? null : onSelect,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  ProfileAvatar(
                    initials: profile.initials,
                    size: 44,
                    borderRadius: 14,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          profile.displayName,
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: isActive
                                ? colors.onPrimaryContainer
                                : colors.onSurface,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          meta,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: isActive
                                ? colors.onPrimaryContainer.withValues(
                                    alpha: 0.85,
                                  )
                                : colors.onSurfaceVariant,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (isActive)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: clinical.primaryActionBg,
                        borderRadius: BorderRadius.circular(layout.chipRadius),
                      ),
                      child: Text(
                        l10n.profilesActiveBadge,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: clinical.primaryActionFg,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    )
                  else
                    Text(
                      l10n.profilesSwitchChevron,
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: colors.primary,
                      ),
                    ),
                ],
              ),
              if (isActive) ...[
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    backgroundColor: colors.surfaceContainerLow,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                  ),
                  onPressed: onEdit,
                  icon: const Icon(Icons.edit_outlined, size: 16),
                  label: Text(l10n.profilesEditDetails),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  String _buildMeta(AppLocalizations l10n, ProfileSummary summary) {
    final parts = <String>[];
    final rel = summary.relationship;
    if (rel != null) {
      parts.add(switch (rel) {
        ProfileRelationship.self => l10n.profilesRelSelf,
        ProfileRelationship.spouse => l10n.profilesRelSpouse,
        ProfileRelationship.parent => l10n.profilesRelParent,
        ProfileRelationship.child => l10n.profilesRelChild,
        ProfileRelationship.other => l10n.profilesRelOther,
      });
    }
    final age = summary.ageYearsAt(DateTime.now());
    if (age != null) parts.add(l10n.profilesAgeYears(age));
    parts.add(l10n.profilesReportCount(summary.reportCount));
    return parts.join(' · ');
  }
}
