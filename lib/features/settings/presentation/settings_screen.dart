import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/brand.dart';
import 'package:phr/core/normalization/unit_preferences.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/core/widgets/adaptive_layout.dart';
import 'package:phr/core/widgets/brand_graphics.dart';
import 'package:phr/core/widgets/connected_button_group.dart';
import 'package:phr/core/widgets/section_header.dart';
import 'package:phr/core/widgets/segmented_list_group.dart';
import 'package:phr/features/ingestion/domain/pdf_retention_policy.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({
    super.key,
    required this.profileCount,
    required this.retentionModeAsync,
    required this.unitPreferences,
    required this.onUnitSystemChanged,
    required this.onClearUnitOverrides,
    required this.onManageProfiles,
    required this.onOpenLearnedTemplates,
    required this.onToggleKeepPdfs,
    required this.onOpenExport,
    this.onOpenCloudBackup,
    this.onOpenLocalBackup,
    this.onOpenHealthSync,
    this.healthSyncBadge,
    this.appLockEnabled = false,
    this.onOpenAppLock,
    this.cloudBackupBadge = 'Not set up',
    this.loincVersion,
    this.onOpenLoincNotice,
    this.onOpenMatchRules,
    this.onOpenOnDeviceAi,
    this.onOpenPrivacyPolicy,
    this.onOpenLicenses,
  });

  final int profileCount;
  final AsyncValue<PdfRetentionMode?> retentionModeAsync;
  final UnitPreferences unitPreferences;
  final ValueChanged<UnitSystem> onUnitSystemChanged;
  final VoidCallback onClearUnitOverrides;
  final VoidCallback onManageProfiles;
  final VoidCallback? onOpenCloudBackup;
  final VoidCallback onOpenLearnedTemplates;
  final ValueChanged<bool> onToggleKeepPdfs;
  final VoidCallback onOpenExport;
  final VoidCallback? onOpenLocalBackup;
  final VoidCallback? onOpenHealthSync;
  final String? healthSyncBadge;
  final bool appLockEnabled;
  final VoidCallback? onOpenAppLock;
  final String cloudBackupBadge;
  final String? loincVersion;
  final VoidCallback? onOpenLoincNotice;
  final VoidCallback? onOpenMatchRules;
  final VoidCallback? onOpenOnDeviceAi;
  final VoidCallback? onOpenPrivacyPolicy;
  final VoidCallback? onOpenLicenses;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final layout = context.layoutTokens;

    final profileBadge = profileCount == 1
        ? '1 profile'
        : '$profileCount profiles';
    final retentionMode = retentionModeAsync.value;
    final keepOriginalPdfs =
        retentionMode == null ||
        retentionMode == PdfRetentionMode.keepCompressed;

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ReadableWidthContainer(
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            layout.pageHorizontalPadding,
            8,
            layout.pageHorizontalPadding,
            24 + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            const SectionHeader(
              title: 'Family',
              padding: EdgeInsets.only(left: 4, bottom: 8),
            ),
            SegmentedListGroup(
              children: [
                _SettingsRow(
                  icon: Icons.group_outlined,
                  title: 'Manage Profiles',
                  subtitle: 'Add, edit, switch, or remove family profiles',
                  badgeText: profileBadge,
                  badgeBg: colors.primaryContainer,
                  badgeFg: colors.onPrimaryContainer,
                  onTap: onManageProfiles,
                ),
              ],
            ),
            if (onOpenCloudBackup != null) ...[
              const SizedBox(height: 18),
              const SectionHeader(
                title: 'Cloud Backup',
                padding: EdgeInsets.only(left: 4, bottom: 8),
              ),
              SegmentedListGroup(
                children: [
                  _SettingsRow(
                    key: const ValueKey('settings_cloud_backup_row'),
                    icon: Icons.cloud_outlined,
                    title: 'Cloud Backup',
                    subtitle: defaultTargetPlatform == TargetPlatform.iOS
                        ? 'Automatic backup to iCloud'
                        : 'Automatic backup to your Google account',
                    badgeText: cloudBackupBadge,
                    badgeBg: cloudBackupBadge == 'Not set up'
                        ? colors.surfaceContainerHigh
                        : colors.primaryContainer,
                    badgeFg: cloudBackupBadge == 'Not set up'
                        ? colors.onSurfaceVariant
                        : colors.onPrimaryContainer,
                    onTap: onOpenCloudBackup!,
                  ),
                ],
              ),
            ],
            const SizedBox(height: 18),
            const SectionHeader(
              title: 'Lab Import',
              padding: EdgeInsets.only(left: 4, bottom: 8),
            ),
            SegmentedListGroup(
              children: [
                _SettingsRow(
                  icon: Icons.table_chart_outlined,
                  title: 'Learned Lab Formats',
                  subtitle: 'Saved lab report layouts for faster imports',
                  onTap: onOpenLearnedTemplates,
                ),
                if (onOpenOnDeviceAi != null)
                  _SettingsRow(
                    key: const ValueKey('settings_on_device_ai_row'),
                    icon: Icons.memory_outlined,
                    title: 'On-device AI',
                    subtitle:
                        'Download and manage the model that reads reports',
                    onTap: onOpenOnDeviceAi!,
                  ),
                SwitchListTile.adaptive(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 6,
                  ),
                  secondary: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: colors.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      Icons.picture_as_pdf_outlined,
                      color: colors.primary,
                      size: 20,
                    ),
                  ),
                  title: Text(
                    'Keep Original PDFs',
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    'Save original PDF files after import',
                    style: theme.textTheme.bodySmall,
                  ),
                  value: keepOriginalPdfs,
                  onChanged: retentionMode == null ? null : onToggleKeepPdfs,
                ),
              ],
            ),
            const SizedBox(height: 18),
            const SectionHeader(
              title: 'Display & Units',
              padding: EdgeInsets.only(left: 4, bottom: 8),
            ),
            SegmentedListGroup(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Preferred Unit System',
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'US conventional (mg/dL) or international SI (mmol/L)',
                        style: theme.textTheme.bodySmall,
                      ),
                      const SizedBox(height: 12),
                      ConnectedButtonGroup<UnitSystem>(
                        key: const ValueKey('settings_unit_system_segmented'),
                        options: const [
                          ConnectedButtonOption<UnitSystem>(
                            value: UnitSystem.conventional,
                            label: 'Conventional',
                          ),
                          ConnectedButtonOption<UnitSystem>(
                            value: UnitSystem.si,
                            label: 'SI (Metric)',
                          ),
                        ],
                        selected: unitPreferences.defaultSystem,
                        onSelected: onUnitSystemChanged,
                      ),
                    ],
                  ),
                ),
                if (unitPreferences.metricUnitOverrides.isNotEmpty)
                  _SettingsRow(
                    key: const ValueKey('settings_reset_custom_units'),
                    icon: Icons.restart_alt_rounded,
                    title:
                        'Reset custom units (${unitPreferences.metricUnitOverrides.length})',
                    subtitle: 'Use preferred unit system for all metrics',
                    onTap: () => _confirmClearUnitOverrides(context),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            const SectionHeader(
              title: 'Sharing & Data',
              padding: EdgeInsets.only(left: 4, bottom: 8),
            ),
            SegmentedListGroup(
              children: [
                _SettingsRow(
                  icon: defaultTargetPlatform == TargetPlatform.iOS
                      ? Icons.ios_share_rounded
                      : Icons.share_rounded,
                  title: 'Export & Share',
                  subtitle: 'Doctor PDF, Dynamic QR, or Health File',
                  onTap: onOpenExport,
                ),
                _SettingsRow(
                  key: const ValueKey('settings_local_backup_row'),
                  icon: Icons.save_alt_rounded,
                  title: 'Local Backup & Restore',
                  subtitle: 'Encrypted backup files and FHIR R4 portability',
                  onTap: onOpenLocalBackup,
                ),
              ],
            ),
            const SizedBox(height: 18),
            const SectionHeader(
              title: 'Health Sync',
              padding: EdgeInsets.only(left: 4, bottom: 8),
            ),
            SegmentedListGroup(
              children: [
                _SettingsRow(
                  key: const ValueKey('settings_health_sync_row'),
                  icon: Icons.sync_rounded,
                  title: 'Health Sync',
                  subtitle: defaultTargetPlatform == TargetPlatform.iOS
                      ? 'Sync vitals and activity with Apple Health'
                      : 'Sync vitals and activity with Health Connect',
                  badgeText: healthSyncBadge,
                  badgeBg: colors.surfaceContainerHigh,
                  badgeFg: colors.onSurfaceVariant,
                  onTap: onOpenHealthSync,
                ),
              ],
            ),
            const SizedBox(height: 18),
            const SectionHeader(
              title: 'Security',
              padding: EdgeInsets.only(left: 4, bottom: 8),
            ),
            SegmentedListGroup(
              children: [
                _SettingsRow(
                  key: const ValueKey('settings_app_lock_row'),
                  icon: Icons.lock_outline_rounded,
                  title: 'App Lock',
                  subtitle:
                      'PIN and biometric protection for your health records',
                  badgeText: appLockEnabled ? 'On' : 'Off',
                  badgeBg: appLockEnabled
                      ? colors.primaryContainer
                      : colors.surfaceContainerHigh,
                  badgeFg: appLockEnabled
                      ? colors.onPrimaryContainer
                      : colors.onSurfaceVariant,
                  onTap: onOpenAppLock,
                ),
              ],
            ),
            const SizedBox(height: 18),
            const SectionHeader(
              title: 'About',
              padding: EdgeInsets.only(left: 4, bottom: 8),
            ),
            SegmentedListGroup(
              children: [
                _SettingsRow(
                  key: const ValueKey('settings_match_rules_row'),
                  icon: Icons.compare_arrows_rounded,
                  title: 'Test name matches',
                  subtitle: 'Names you joined or kept apart',
                  onTap: onOpenMatchRules,
                ),
                _SettingsRow(
                  key: const ValueKey('settings_loinc_row'),
                  icon: Icons.menu_book_outlined,
                  title: 'Lab test terminology',
                  subtitle: loincVersion != null
                      ? 'LOINC $loincVersion'
                      : 'LOINC data not bundled',
                  onTap: onOpenLoincNotice,
                ),
                _SettingsRow(
                  key: const ValueKey('settings_privacy_policy_row'),
                  icon: Icons.privacy_tip_outlined,
                  title: 'Privacy Policy',
                  subtitle: 'How ${Brand.name} keeps your records private',
                  onTap: onOpenPrivacyPolicy,
                ),
                _SettingsRow(
                  key: const ValueKey('settings_licenses_row'),
                  icon: Icons.article_outlined,
                  title: 'Open source licenses',
                  subtitle: 'Software ${Brand.name} is built with',
                  onTap: onOpenLicenses,
                ),
              ],
            ),
            const SizedBox(height: 28),
            Center(
              child: Column(
                children: [
                  const PhrWordmark(markSize: 24, fontSize: 16),
                  const SizedBox(height: 4),
                  Text(
                    'Private, local-first health vault',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmClearUnitOverrides(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Reset custom units?'),
        content: const Text(
          'All metrics will return to your preferred unit system.',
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
    if (confirmed == true) {
      onClearUnitOverrides();
    }
  }
}

class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.badgeText,
    this.badgeBg,
    this.badgeFg,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  final String? badgeText;
  final Color? badgeBg;
  final Color? badgeFg;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final layout = context.layoutTokens;

    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 64),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: colors.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  icon,
                  color: onTap == null
                      ? colors.onSurfaceVariant
                      : colors.primary,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: onTap == null ? colors.onSurfaceVariant : null,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(subtitle, style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (badgeText != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: badgeBg ?? colors.primaryContainer,
                    borderRadius: BorderRadius.circular(layout.chipRadius),
                  ),
                  child: Text(
                    badgeText!,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: badgeFg ?? colors.onPrimaryContainer,
                    ),
                  ),
                )
              else if (onTap != null)
                Icon(
                  Icons.chevron_right_rounded,
                  color: colors.onSurfaceVariant,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
