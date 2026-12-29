import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/core/widgets/profile_avatar.dart';
import 'package:phr/features/profiles/domain/profile_formatters.dart';
import 'package:phr/features/profiles/domain/profile_models.dart';
import 'package:phr/features/profiles/presentation/profile_editor_dialog.dart';
import 'package:phr/features/profiles/presentation/profiles_controller.dart';
import 'package:phr/core/widgets/adaptive_layout.dart';

class ManageProfilesScreen extends ConsumerWidget {
  const ManageProfilesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final snapshotAsync = ref.watch(profilesControllerProvider);
    final layout = context.layoutTokens;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.settingsManageProfilesTitle)),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'manage_profiles_add_fab',
        onPressed: () => showProfileEditorSheet(context),
        icon: const Icon(Icons.person_add_alt_1_outlined),
        label: Text(l10n.profilesAddProfile),
      ),
      body: ReadableWidthContainer(
        child: snapshotAsync.when(
          loading: () => const Center(child: LoadingIndicator()),
          error: (error, _) {
            final message = error is AppFailure
                ? error.localizedMessage(l10n)
                : l10n.profilesLoadError('$error');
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
                          .read(profilesControllerProvider.notifier)
                          .refresh(),
                      child: Text(l10n.commonRetry),
                    ),
                  ],
                ),
              ),
            );
          },
          data: (snapshot) {
            final profiles = snapshot.profiles;
            final activeId = snapshot.activeProfile?.id;
            if (profiles.isEmpty) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(l10n.profilesEmpty),
                ),
              );
            }

            return ListView.separated(
              padding: EdgeInsets.fromLTRB(
                layout.pageHorizontalPadding,
                12,
                layout.pageHorizontalPadding,
                96 + MediaQuery.paddingOf(context).bottom,
              ),
              itemCount: profiles.length,
              separatorBuilder: (_, _) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                final profile = profiles[index];
                final isActive = profile.id == activeId;
                return _ManageProfileCard(
                  profile: profile,
                  isActive: isActive,
                  onSwitch: () => _switchProfile(context, ref, profile),
                  onEdit: () =>
                      showProfileEditorSheet(context, existing: profile),
                  onDelete: () => _confirmDelete(context, ref, profile),
                );
              },
            );
          },
        ),
      ),
    );
  }

  Future<void> _switchProfile(
    BuildContext context,
    WidgetRef ref,
    ProfileSummary profile,
  ) async {
    final result = await ref
        .read(profilesControllerProvider.notifier)
        .switchActiveProfile(profile.id);
    if (!context.mounted) return;
    result.when(
      success: (_) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.l10n.profilesSwitchedTo(profile.displayName)),
          ),
        );
      },
      failure: (error) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.localizedMessage(context.l10n))),
        );
      },
    );
  }

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    ProfileSummary profile,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final l10n = dialogContext.l10n;
        return AlertDialog(
          title: Text(l10n.profilesDeleteTitle),
          content: Text(
            l10n.profilesDeleteConfirm(
              profile.displayName,
              l10n.profilesReportCount(profile.reportCount),
              l10n.profilesHealthMetricCount(profile.observationCount),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(l10n.commonCancel),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(dialogContext).colorScheme.error,
                foregroundColor: Theme.of(dialogContext).colorScheme.onError,
              ),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(l10n.commonDelete),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !context.mounted) return;

    final result = await ref
        .read(profilesControllerProvider.notifier)
        .deleteProfile(profile.id);
    if (!context.mounted) return;

    result.when(
      success: (_) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.l10n.profilesDeleted(profile.displayName)),
          ),
        );
      },
      failure: (error) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.localizedMessage(context.l10n))),
        );
      },
    );
  }
}

class _ManageProfileCard extends StatelessWidget {
  const _ManageProfileCard({
    required this.profile,
    required this.isActive,
    required this.onSwitch,
    required this.onEdit,
    required this.onDelete,
  });

  final ProfileSummary profile;
  final bool isActive;
  final VoidCallback onSwitch;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final clinical = context.clinicalColors;
    final layout = context.layoutTokens;

    final reportText = l10n.profilesReportCount(profile.reportCount);
    final metricText = l10n.profilesMetricCount(profile.observationCount);

    return Card(
      child: Padding(
        padding: EdgeInsets.all(layout.cardPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ProfileAvatar(initials: profile.initials),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        profile.displayName,
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        formatProfileMetaLine(profile),
                        style: theme.textTheme.bodySmall,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '$reportText · $metricText',
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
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
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (!isActive)
                  FilledButton.tonal(
                    onPressed: onSwitch,
                    child: Text(l10n.commonSwitch),
                  ),
                OutlinedButton.icon(
                  onPressed: onEdit,
                  icon: const Icon(Icons.edit_outlined, size: 17),
                  label: Text(l10n.commonEdit),
                ),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: clinical.alertFg,
                  ),
                  onPressed: onDelete,
                  icon: const Icon(Icons.delete_outline_rounded, size: 17),
                  label: Text(l10n.commonDelete),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
