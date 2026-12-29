import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/brand.dart';
import 'package:phr/core/l10n/l10n.dart';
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
    this.cloudBackupBadge,
    this.loincVersion,
    this.onOpenLoincNotice,
    this.onOpenMatchRules,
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
  final String? cloudBackupBadge;
  final String? loincVersion;
  final VoidCallback? onOpenLoincNotice;
  final VoidCallback? onOpenMatchRules;
  final VoidCallback? onOpenPrivacyPolicy;
  final VoidCallback? onOpenLicenses;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final layout = context.layoutTokens;

    final profileBadge = l10n.settingsProfileCount(profileCount);
    final resolvedCloudBadge = cloudBackupBadge ?? l10n.settingsNotSetUp;
    final cloudIsUnset = resolvedCloudBadge == l10n.settingsNotSetUp;
    final retentionMode = retentionModeAsync.value;
    final keepOriginalPdfs =
        retentionMode == null ||
        retentionMode == PdfRetentionMode.keepCompressed;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.settingsTitle)),
      body: ReadableWidthContainer(
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            layout.pageHorizontalPadding,
            8,
            layout.pageHorizontalPadding,
            24 + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            SectionHeader(
              title: l10n.settingsSectionFamily,
              padding: const EdgeInsets.only(left: 4, bottom: 8),
            ),
            SegmentedListGroup(
              children: [
                _SettingsRow(
                  icon: Icons.group_outlined,
                  title: l10n.settingsManageProfilesTitle,
                  subtitle: l10n.settingsManageProfilesSubtitle,
                  badgeText: profileBadge,
                  badgeBg: colors.primaryContainer,
                  badgeFg: colors.onPrimaryContainer,
                  onTap: onManageProfiles,
                ),
              ],
            ),
            if (onOpenCloudBackup != null) ...[
              const SizedBox(height: 18),
              SectionHeader(
                title: l10n.settingsSectionAutoBackup,
                padding: const EdgeInsets.only(left: 4, bottom: 8),
              ),
              SegmentedListGroup(
                children: [
                  _SettingsRow(
                    key: const ValueKey('settings_cloud_backup_row'),
                    icon: Icons.cloud_outlined,
                    title: l10n.settingsCloudBackupTitle,
                    subtitle: defaultTargetPlatform == TargetPlatform.iOS
                        ? l10n.settingsCloudBackupSubtitleIos
                        : l10n.settingsCloudBackupSubtitleAndroid,
                    badgeText: resolvedCloudBadge,
                    badgeBg: cloudIsUnset
                        ? colors.surfaceContainerHigh
                        : colors.primaryContainer,
                    badgeFg: cloudIsUnset
                        ? colors.onSurfaceVariant
                        : colors.onPrimaryContainer,
                    onTap: onOpenCloudBackup!,
                  ),
                ],
              ),
            ],
            const SizedBox(height: 18),
            SectionHeader(
              title: l10n.settingsSectionLabImport,
              padding: const EdgeInsets.only(left: 4, bottom: 8),
            ),
            SegmentedListGroup(
              children: [
                _SettingsRow(
                  icon: Icons.table_chart_outlined,
                  title: l10n.settingsLearnedTemplatesTitle,
                  subtitle: l10n.settingsLearnedTemplatesSubtitle,
                  onTap: onOpenLearnedTemplates,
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
                    l10n.settingsKeepOriginalPdfsTitle,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    l10n.settingsKeepOriginalPdfsSubtitle,
                    style: theme.textTheme.bodySmall,
                  ),
                  value: keepOriginalPdfs,
                  onChanged: retentionMode == null ? null : onToggleKeepPdfs,
                ),
              ],
            ),
            const SizedBox(height: 18),
            SectionHeader(
              title: l10n.settingsSectionDisplayUnits,
              padding: const EdgeInsets.only(left: 4, bottom: 8),
            ),
            SegmentedListGroup(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        l10n.settingsPreferredUnitSystemTitle,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        l10n.settingsPreferredUnitSystemSubtitle,
                        style: theme.textTheme.bodySmall,
                      ),
                      const SizedBox(height: 12),
                      ConnectedButtonGroup<UnitSystem>(
                        key: const ValueKey('settings_unit_system_segmented'),
                        options: [
                          ConnectedButtonOption<UnitSystem>(
                            value: UnitSystem.conventional,
                            label: l10n.settingsUnitConventional,
                          ),
                          ConnectedButtonOption<UnitSystem>(
                            value: UnitSystem.si,
                            label: l10n.settingsUnitSi,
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
                    title: l10n.settingsResetCustomUnitsTitle(
                      unitPreferences.metricUnitOverrides.length,
                    ),
                    subtitle: l10n.settingsResetCustomUnitsSubtitle,
                    onTap: () => _confirmClearUnitOverrides(context),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            SectionHeader(
              title: l10n.settingsSectionSharingData,
              padding: const EdgeInsets.only(left: 4, bottom: 8),
            ),
            SegmentedListGroup(
              children: [
                _SettingsRow(
                  icon: defaultTargetPlatform == TargetPlatform.iOS
                      ? Icons.ios_share_rounded
                      : Icons.share_rounded,
                  title: l10n.settingsExportShareTitle,
                  subtitle: l10n.settingsExportShareSubtitle,
                  onTap: onOpenExport,
                ),
                _SettingsRow(
                  key: const ValueKey('settings_local_backup_row'),
                  icon: Icons.save_alt_rounded,
                  title: l10n.settingsLocalBackupTitle,
                  subtitle: l10n.settingsLocalBackupSubtitle,
                  onTap: onOpenLocalBackup,
                ),
              ],
            ),
            const SizedBox(height: 18),
            SectionHeader(
              title: l10n.settingsSectionConnectedHealth,
              padding: const EdgeInsets.only(left: 4, bottom: 8),
            ),
            SegmentedListGroup(
              children: [
                _SettingsRow(
                  key: const ValueKey('settings_health_sync_row'),
                  icon: Icons.sync_rounded,
                  title: l10n.settingsHealthSyncTitle,
                  subtitle: defaultTargetPlatform == TargetPlatform.iOS
                      ? l10n.settingsHealthSyncSubtitleIos
                      : l10n.settingsHealthSyncSubtitleAndroid,
                  badgeText: healthSyncBadge,
                  badgeBg: colors.surfaceContainerHigh,
                  badgeFg: colors.onSurfaceVariant,
                  onTap: onOpenHealthSync,
                ),
              ],
            ),
            const SizedBox(height: 18),
            SectionHeader(
              title: l10n.settingsSectionSecurity,
              padding: const EdgeInsets.only(left: 4, bottom: 8),
            ),
            SegmentedListGroup(
              children: [
                _SettingsRow(
                  key: const ValueKey('settings_app_lock_row'),
                  icon: Icons.lock_outline_rounded,
                  title: l10n.settingsAppLockTitle,
                  subtitle: l10n.settingsAppLockSubtitle,
                  badgeText: appLockEnabled ? l10n.commonOn : l10n.commonOff,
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
            SectionHeader(
              title: l10n.settingsSectionAbout,
              padding: const EdgeInsets.only(left: 4, bottom: 8),
            ),
            SegmentedListGroup(
              children: [
                _SettingsRow(
                  key: const ValueKey('settings_match_rules_row'),
                  icon: Icons.compare_arrows_rounded,
                  title: l10n.settingsMatchRulesTitle,
                  subtitle: l10n.settingsMatchRulesSubtitle,
                  onTap: onOpenMatchRules,
                ),
                _SettingsRow(
                  key: const ValueKey('settings_loinc_row'),
                  icon: Icons.menu_book_outlined,
                  title: l10n.settingsLoincTitle,
                  subtitle: loincVersion != null
                      ? l10n.settingsLoincVersion(loincVersion!)
                      : l10n.settingsLoincNotBundled,
                  onTap: onOpenLoincNotice,
                ),
                _SettingsRow(
                  key: const ValueKey('settings_privacy_policy_row'),
                  icon: Icons.privacy_tip_outlined,
                  title: l10n.settingsPrivacyPolicyTitle,
                  subtitle: l10n.settingsPrivacyPolicySubtitle(Brand.name),
                  onTap: onOpenPrivacyPolicy,
                ),
                _SettingsRow(
                  key: const ValueKey('settings_licenses_row'),
                  icon: Icons.article_outlined,
                  title: l10n.settingsLicensesTitle,
                  subtitle: l10n.settingsLicensesSubtitle(Brand.name),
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
                    l10n.settingsFooterTagline,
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
      builder: (dialogContext) {
        final l10n = dialogContext.l10n;
        return AlertDialog(
          title: Text(l10n.settingsResetCustomUnitsDialogTitle),
          content: Text(l10n.settingsResetCustomUnitsDialogBody),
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
