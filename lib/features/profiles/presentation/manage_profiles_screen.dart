import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/core/errors/app_failure.dart';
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
    final snapshotAsync = ref.watch(profilesControllerProvider);
    final layout = context.layoutTokens;

    return Scaffold(
      appBar: AppBar(title: const Text('Manage Profiles')),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'manage_profiles_add_fab',
        onPressed: () => showProfileEditorSheet(context),
        icon: const Icon(Icons.person_add_alt_1_outlined),
        label: const Text('Add Profile'),
      ),
      body: ReadableWidthContainer(
        child: snapshotAsync.when(
          loading: () => const Center(child: LoadingIndicator()),
          error: (error, _) {
            final message = error is AppFailure
                ? error.message
                : 'Failed to load profiles: $error';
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
                      child: const Text('Retry'),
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
              return const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('No family profiles yet.'),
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
          SnackBar(content: Text('Switched to ${profile.displayName}.')),
        );
      },
      failure: (error) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      },
    );
  }

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    ProfileSummary profile,
  ) async {
    final reportLabel = profile.reportCount == 1
        ? '1 report'
        : '${profile.reportCount} reports';
    final obsLabel = profile.observationCount == 1
        ? '1 health metric'
        : '${profile.observationCount} health metrics';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete Profile'),
        content: Text(
          'Permanently delete ${profile.displayName}, $reportLabel, and $obsLabel? This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    final result = await ref
        .read(profilesControllerProvider.notifier)
        .deleteProfile(profile.id);
    if (!context.mounted) return;

    result.when(
      success: (_) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Deleted ${profile.displayName}.')),
        );
      },
      failure: (error) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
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
    final theme = Theme.of(context);
    final clinical = context.clinicalColors;
    final layout = context.layoutTokens;

    final reportText = profile.reportCount == 1
        ? '1 report'
        : '${profile.reportCount} reports';
    final metricText = profile.observationCount == 1
        ? '1 metric'
        : '${profile.observationCount} metrics';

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
                      'Active',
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
                    child: const Text('Switch'),
                  ),
                OutlinedButton.icon(
                  onPressed: onEdit,
                  icon: const Icon(Icons.edit_outlined, size: 17),
                  label: const Text('Edit'),
                ),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: clinical.alertFg,
                  ),
                  onPressed: onDelete,
                  icon: const Icon(Icons.delete_outline_rounded, size: 17),
                  label: const Text('Delete'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
