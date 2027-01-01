// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'WellStrand';

  @override
  String get commonCancel => 'Cancel';

  @override
  String get commonClose => 'Close';

  @override
  String get commonContinue => 'Continue';

  @override
  String get commonDiscard => 'Discard';

  @override
  String get commonDone => 'Done';

  @override
  String get commonDelete => 'Delete';

  @override
  String get commonEdit => 'Edit';

  @override
  String get commonNotNow => 'Not now';

  @override
  String get commonOff => 'Off';

  @override
  String get commonOn => 'On';

  @override
  String get commonRemove => 'Remove';

  @override
  String get commonReset => 'Reset';

  @override
  String get commonRetry => 'Retry';

  @override
  String get commonSaveChanges => 'Save Changes';

  @override
  String get commonSwitch => 'Switch';

  @override
  String get commonImportPdf => 'Import PDF';

  @override
  String get statusNormal => 'Normal';

  @override
  String get statusReview => 'Review';

  @override
  String get statusVeryHigh => 'Very High';

  @override
  String get statusHigh => 'High';

  @override
  String get statusVeryLow => 'Very Low';

  @override
  String get statusLow => 'Low';

  @override
  String get statusOutOfRange => 'Out of Range';

  @override
  String get statusRecorded => 'Recorded';

  @override
  String get pdfPreviewPreviousPageTooltip => 'Previous page';

  @override
  String get pdfPreviewNextPageTooltip => 'Next page';

  @override
  String pdfPreviewPageOfTotal(int currentPage, int pageCount) {
    return 'Page $currentPage of $pageCount';
  }

  @override
  String get pdfPreviewUnavailable => 'Page preview unavailable.';

  @override
  String get shellNavOverview => 'Overview';

  @override
  String get shellNavRecords => 'Records';

  @override
  String get shellNavTrends => 'Trends';

  @override
  String get shellNavSettings => 'Settings';

  @override
  String get shellCollapseNavigationTooltip => 'Collapse navigation';

  @override
  String get shellExpandNavigationTooltip => 'Expand navigation';

  @override
  String get shellResumeImportTitle => 'Unfinished lab import';

  @override
  String get shellResumeImportDefaultReport => 'Lab report';

  @override
  String shellResumeImportBody(String reportLabel, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'results',
      one: 'result',
    );
    return 'You have an unfinished review for \"$reportLabel\" ($count $_temp0). Would you like to continue reviewing or discard it?';
  }

  @override
  String shellResumeImportBodyForProfile(
    String reportLabel,
    int count,
    String profileName,
  ) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'results',
      one: 'result',
    );
    return 'You have an unfinished review for \"$reportLabel\" ($count $_temp0) for $profileName. Would you like to continue reviewing or discard it?';
  }

  @override
  String get shellResumeImportSavedMatchesNote =>
      'Any test name matches you chose stay saved if you discard.';

  @override
  String importSavedTemplateLearned(String reportTitle) {
    return 'Saved $reportTitle · Lab format remembered';
  }

  @override
  String importSavedWithCount(String reportTitle, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count results',
      one: '1 result',
    );
    return 'Saved $reportTitle ($_temp0)';
  }

  @override
  String get importDiscardTitle => 'Discard Import?';

  @override
  String get importDiscardBodySavedMatches =>
      'Any extracted results and edits will be discarded. The test name matches you chose stay saved.';

  @override
  String get importDiscardBodyNothingSaved =>
      'Any extracted results and edits will be discarded. Nothing has been saved.';

  @override
  String get importKeepEditing => 'Keep Editing';

  @override
  String get cloudBackupTargetIcloud => 'iCloud';

  @override
  String get cloudBackupTargetGoogle => 'your Google account';

  @override
  String cloudBackupPromptTitle(String target) {
    return 'Back up your records to $target?';
  }

  @override
  String get cloudBackupSetPassphrase => 'Set passphrase';

  @override
  String get routeSelectProfileImport =>
      'Select a profile before importing a lab report.';

  @override
  String routeLoadProfilesError(String error) {
    return 'Unable to load profiles: $error';
  }

  @override
  String get routeSelectReportPlaceholder => 'Select a report to view results';

  @override
  String get routeReportDetailTitle => 'Report Detail';

  @override
  String get routeSelectProfileReportDetail =>
      'Select a profile to view report details.';

  @override
  String get routeVisitPrepTitle => 'Prepare for a visit';

  @override
  String get routeSelectProfileVisitPrep =>
      'Select a profile to prepare a visit.';

  @override
  String get routeSelectMetricPlaceholder =>
      'Select a metric to inspect its trend';

  @override
  String get routeMetricTrendTitle => 'Metric Trend';

  @override
  String get routeSelectProfileMetricTrend =>
      'Select a profile to view metric trends.';

  @override
  String get routeLoincDialogTitle => 'LOINC';

  @override
  String get routeHealthSyncTitle => 'Health Sync';

  @override
  String get routeSelectProfileHealthSync =>
      'Select a profile before syncing health data.';

  @override
  String get routeQrTransferTitle => 'Dynamic QR Transfer';

  @override
  String get routeSelectProfileQr => 'Select a profile before sharing via QR.';

  @override
  String get routeDoctorSummaryPdfTitle => 'Doctor Summary PDF';

  @override
  String get routeSelectProfilePdf =>
      'Select a profile before generating a PDF report.';

  @override
  String get settingsNotSetUp => 'Not set up';

  @override
  String get settingsTitle => 'Settings';

  @override
  String get settingsSectionFamily => 'Family';

  @override
  String get settingsManageProfilesTitle => 'Manage Profiles';

  @override
  String get settingsManageProfilesSubtitle =>
      'Add, edit, switch, or remove family profiles';

  @override
  String settingsProfileCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count profiles',
      one: '1 profile',
    );
    return '$_temp0';
  }

  @override
  String get settingsSectionAutoBackup => 'Automatic Backup';

  @override
  String get settingsCloudBackupTitle => 'Cloud Backup';

  @override
  String get settingsCloudBackupSubtitleIos => 'Automatic backup to iCloud';

  @override
  String get settingsCloudBackupSubtitleAndroid =>
      'Automatic backup to your Google account';

  @override
  String get settingsSectionLabImport => 'Lab Import';

  @override
  String get settingsLearnedTemplatesTitle => 'Learned Lab Formats';

  @override
  String get settingsLearnedTemplatesSubtitle =>
      'Saved lab report layouts for faster imports';

  @override
  String get settingsKeepOriginalPdfsTitle => 'Keep Original PDFs';

  @override
  String get settingsKeepOriginalPdfsSubtitle =>
      'Save original PDF files after import';

  @override
  String get settingsSectionDisplayUnits => 'Display & Units';

  @override
  String get settingsPreferredUnitSystemTitle => 'Preferred Unit System';

  @override
  String get settingsPreferredUnitSystemSubtitle =>
      'US conventional (mg/dL) or international SI (mmol/L)';

  @override
  String get settingsUnitConventional => 'Conventional';

  @override
  String get settingsUnitSi => 'SI (Metric)';

  @override
  String settingsResetCustomUnitsTitle(int count) {
    return 'Reset custom units ($count)';
  }

  @override
  String get settingsResetCustomUnitsSubtitle =>
      'Use preferred unit system for all metrics';

  @override
  String get settingsResetCustomUnitsDialogTitle => 'Reset custom units?';

  @override
  String get settingsResetCustomUnitsDialogBody =>
      'All metrics will return to your preferred unit system.';

  @override
  String get settingsSectionSharingData => 'Sharing & Data';

  @override
  String get settingsExportShareTitle => 'Export & Share';

  @override
  String get settingsExportShareSubtitle =>
      'Doctor PDF, Dynamic QR, or Health File';

  @override
  String get settingsLocalBackupTitle => 'Local Backup & Restore';

  @override
  String get settingsLocalBackupSubtitle =>
      'Encrypted backup files and FHIR R4 portability';

  @override
  String get settingsSectionConnectedHealth => 'Connected Health';

  @override
  String get settingsHealthSyncTitle => 'Health Sync';

  @override
  String get settingsHealthSyncSubtitleIos =>
      'Sync vitals and activity with Apple Health';

  @override
  String get settingsHealthSyncSubtitleAndroid =>
      'Sync vitals and activity with Health Connect';

  @override
  String get settingsSectionSecurity => 'Security';

  @override
  String get settingsAppLockTitle => 'App Lock';

  @override
  String get settingsAppLockSubtitle =>
      'PIN and biometric protection for your health records';

  @override
  String get settingsSectionAbout => 'About';

  @override
  String get settingsMatchRulesTitle => 'Test name matches';

  @override
  String get settingsMatchRulesSubtitle => 'Names you joined or kept apart';

  @override
  String get settingsLoincTitle => 'Lab test terminology';

  @override
  String settingsLoincVersion(String version) {
    return 'LOINC $version';
  }

  @override
  String get settingsLoincNotBundled => 'LOINC data not bundled';

  @override
  String get settingsPrivacyPolicyTitle => 'Privacy Policy';

  @override
  String settingsPrivacyPolicySubtitle(String appName) {
    return 'How $appName keeps your records private';
  }

  @override
  String get settingsLicensesTitle => 'Open source licenses';

  @override
  String settingsLicensesSubtitle(String appName) {
    return 'Software $appName is built with';
  }

  @override
  String get settingsFooterTagline => 'Private, local-first health vault';

  @override
  String settingsMatchRulesLoadError(String error) {
    return 'Failed to load test name matches: $error';
  }

  @override
  String get settingsMatchRulesEmpty =>
      'No saved matches yet. When you accept or reject a suggested match during import, it appears here.';

  @override
  String settingsMatchRulesJoinedWith(String target) {
    return 'Joined with $target';
  }

  @override
  String get settingsMatchRulesAnotherTest => 'another test';

  @override
  String get settingsMatchRulesKeptSeparate => 'Kept separate';

  @override
  String get settingsMatchRulesRemoveTitle => 'Remove this match?';

  @override
  String get settingsMatchRulesRemoveBody =>
      'Past readings with this name go back to their own trend.';

  @override
  String get settingsMatchRulesRemoveError => 'Couldn\'t remove the match';

  @override
  String get settingsPrivacyPolicyLoadError =>
      'Could not load the privacy policy.';

  @override
  String securityVaultLockedSemantics(String appName) {
    return '$appName vault locked';
  }

  @override
  String securityAppLockedTitle(String appName) {
    return '$appName Locked';
  }

  @override
  String get securityUnlockPaused => 'Unlock temporarily paused';

  @override
  String get securityEnterPinPrompt =>
      'Enter your 6-digit PIN to view your health records';

  @override
  String securityTooManyAttempts(int seconds) {
    return 'Too many failed attempts. Try again in ${seconds}s.';
  }

  @override
  String securityLoadSettingsError(String error) {
    return 'Unable to load security settings: $error';
  }

  @override
  String get securityProtectRecordsTitle => 'Protect Your Health Records';

  @override
  String securityProtectRecordsBody(String appName) {
    return 'Require a 6-digit PIN or device biometrics when opening $appName or returning from the background.';
  }

  @override
  String get securitySetupPinLock => 'Set Up PIN Lock';

  @override
  String get securityBlockScreenshotsTitle =>
      'Block screenshots & app switcher preview';

  @override
  String get securityBlockScreenshotsSubtitle =>
      'Hides health records from screenshots, screen recordings, and Recents';

  @override
  String get securityBiometricUnlockTitle => 'Biometric Unlock';

  @override
  String get securityBiometricAvailableSubtitle =>
      'Unlock with Face ID or fingerprint';

  @override
  String get securityBiometricUnavailableSubtitle =>
      'Unavailable on this device';

  @override
  String get securityAutoLockTitle => 'Auto-Lock';

  @override
  String get securityAutoLockTimeoutTitle => 'Auto-Lock Timeout';

  @override
  String get securityTimeoutImmediate => 'Immediately';

  @override
  String get securityTimeout30s => 'After 30 seconds';

  @override
  String get securityTimeout1m => 'After 1 minute';

  @override
  String get securityTimeout5m => 'After 5 minutes';

  @override
  String get securityTimeout15m => 'After 15 minutes';

  @override
  String get securityTimeoutNever => 'Never';

  @override
  String get securityChangePinTitle => 'Change PIN';

  @override
  String get securityChangePinSubtitle => 'Update your 6-digit unlock PIN';

  @override
  String get securityLockNowTitle => 'Lock Now';

  @override
  String get securityLockNowSubtitle => 'Immediately require unlock';

  @override
  String get securityTurnOffAppLock => 'Turn Off App Lock';

  @override
  String get securityAppLockEnabled => 'App lock enabled';

  @override
  String get securityPinUpdated => 'PIN updated';

  @override
  String get securityAppLockTurnedOff => 'App lock turned off';

  @override
  String get securityCreatePinTitle => 'Create a 6-digit PIN';

  @override
  String get securityConfirmPinTitle => 'Confirm your PIN';

  @override
  String get securityEnterCurrentPinTitle => 'Enter Current PIN';

  @override
  String get securityEnterNewPinTitle => 'Enter New PIN';

  @override
  String get securityConfirmNewPinTitle => 'Confirm New PIN';

  @override
  String get securityCreatePinSubtitle =>
      'Choose a 6-digit PIN to lock your health records';

  @override
  String get securityConfirmPinSubtitle =>
      'Re-enter your 6-digit PIN to confirm';

  @override
  String get securityEnterCurrentPinSubtitle =>
      'Verify your current 6-digit PIN';

  @override
  String get securityEnterNewPinSubtitle => 'Choose a new 6-digit PIN';

  @override
  String get securityConfirmNewPinSubtitle =>
      'Re-enter your new 6-digit PIN to confirm';

  @override
  String get securityDisablePinSubtitle =>
      'Confirm your current PIN to turn off app lock';

  @override
  String get securityPinsMismatchError => 'PINs did not match. Try again.';

  @override
  String get securityNewPinSameError =>
      'New PIN must be different from current PIN.';

  @override
  String get securityNewPinsMismatchError =>
      'New PINs did not match. Try again.';

  @override
  String securityPinEntrySemantics(int entered, int total) {
    return 'PIN entry, $entered of $total digits entered';
  }

  @override
  String get securityUnlockBiometricsTooltip => 'Unlock with biometrics';

  @override
  String get securityBackspaceTooltip => 'Backspace';

  @override
  String get profilesAddProfile => 'Add Profile';

  @override
  String profilesLoadError(String error) {
    return 'Failed to load profiles: $error';
  }

  @override
  String get profilesEmpty => 'No family profiles yet.';

  @override
  String profilesSwitchedTo(String name) {
    return 'Switched to $name.';
  }

  @override
  String get profilesDeleteTitle => 'Delete Profile';

  @override
  String profilesDeleteConfirm(String name, String reports, String metrics) {
    return 'Permanently delete $name, $reports, and $metrics? This cannot be undone.';
  }

  @override
  String profilesReportCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count reports',
      one: '1 report',
    );
    return '$_temp0';
  }

  @override
  String profilesHealthMetricCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count health metrics',
      one: '1 health metric',
    );
    return '$_temp0';
  }

  @override
  String profilesMetricCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count metrics',
      one: '1 metric',
    );
    return '$_temp0';
  }

  @override
  String profilesAgeYears(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count yrs',
      one: '1 yr',
    );
    return '$_temp0';
  }

  @override
  String profilesDeleted(String name) {
    return 'Deleted $name.';
  }

  @override
  String get profilesActiveBadge => 'Active';

  @override
  String get profilesSwitchProfileTitle => 'Switch Profile';

  @override
  String get profilesAddFamilyMember => 'Add Family Member';

  @override
  String get profilesManageAllProfiles => 'Manage All Profiles';

  @override
  String get profilesSwitchChevron => 'Switch ›';

  @override
  String get profilesEditDetails => 'Edit Details';

  @override
  String get profilesEditProfileTitle => 'Edit Profile';

  @override
  String profilesOnboardingSemantics(String appName) {
    return '$appName private health vault';
  }

  @override
  String profilesOnboardingEyebrow(String appNameUpper) {
    return 'WELCOME TO $appNameUpper';
  }

  @override
  String get profilesOnboardingTitle => 'Create Your Profile';

  @override
  String get profilesCreateProfile => 'Create Profile';

  @override
  String get profilesOnboardingSubtitle =>
      'Keep lab reports and health trends organized for yourself and your family.';

  @override
  String get profilesFullNameRequiredLabel => 'Full Name *';

  @override
  String get profilesFullNameLabel => 'Full Name';

  @override
  String get profilesFullNameEmptyError => 'Please enter a profile name.';

  @override
  String get profilesDobLabel => 'Date of Birth (Optional)';

  @override
  String get profilesDobSelectDate => 'Select date';

  @override
  String profilesDobSemantics(String date) {
    return 'Date of Birth, $date';
  }

  @override
  String get profilesDobClearTooltip => 'Clear date of birth';

  @override
  String get profilesGenderLabel => 'Sex / Gender (Optional)';

  @override
  String get profilesGenderFemale => 'Female';

  @override
  String get profilesGenderMale => 'Male';

  @override
  String get profilesGenderOther => 'Other';

  @override
  String get profilesRelationshipLabel => 'Relationship';

  @override
  String get profilesRelSelf => 'Self';

  @override
  String get profilesRelSpouse => 'Spouse';

  @override
  String get profilesRelParent => 'Parent';

  @override
  String get profilesRelChild => 'Child';

  @override
  String get profilesRelOther => 'Other';

  @override
  String get exportWhatToInclude => 'What to include';

  @override
  String get exportScopeLatestSummary => 'Latest Summary';

  @override
  String get exportScopeLast12Months => 'Last 12 Months';

  @override
  String get exportScopeAllRecords => 'All Records';

  @override
  String get exportShareViaQrTitle => 'Share via Dynamic QR';

  @override
  String get exportShareViaQrSubtitle =>
      'Send health records directly to another phone or clinic screen, offline.';

  @override
  String get exportDoctorPdfTitle => 'Doctor Summary PDF';

  @override
  String get exportDoctorPdfSubtitle =>
      'Printable summary & trends for WhatsApp, email, or clinic visits.';

  @override
  String get exportHealthFileTitle => 'Health Record File';

  @override
  String exportHealthFileSubtitle(String name) {
    return 'Save or copy a portable health record file for $name.';
  }

  @override
  String get exportLocalBackupTitle => 'Encrypted Local Backup';

  @override
  String get exportLocalBackupSubtitle =>
      'Back up or restore all profiles with a passphrase.';

  @override
  String get exportScanQrButton => 'Scan QR to Receive Records';

  @override
  String exportSavedFileStatus(
    String name,
    String reports,
    String metrics,
    String path,
  ) {
    return 'Saved $name\'s health file ($reports, $metrics) to $path.';
  }

  @override
  String exportCopiedFileStatus(String name, String reports, String metrics) {
    return 'Copied $name\'s health file ($reports, $metrics) to clipboard.';
  }

  @override
  String get exportCancelled => 'Export cancelled.';

  @override
  String recordsActiveFilterClear(int count) {
    return '$count active · Clear';
  }

  @override
  String get recordsFilterByDateTitle => 'Filter by date';

  @override
  String get recordsDateRangeAny => 'Any time';

  @override
  String get recordsDateRangeLast30Days => 'Last 30 days';

  @override
  String get recordsDateRangeLast6Months => 'Last 6 months';

  @override
  String get recordsDateRangeLastYear => 'Last year';

  @override
  String get recordsDateRangeCustom => 'Custom date range...';

  @override
  String get recordsSearchHint => 'Search tests, aliases (FBS, A1c), labs...';

  @override
  String get recordsClearSearchTooltip => 'Clear search';

  @override
  String get recordsFlaggedOnly => 'Flagged only';

  @override
  String get recordsAllSources => 'All sources';

  @override
  String get recordsSourceLabPdf => 'Lab PDF';

  @override
  String get recordsSourceVendorDevice => 'Device / App';

  @override
  String get recordsSourceHealthConnect => 'Health Connect';

  @override
  String get recordsSourceHealthKit => 'Apple Health';

  @override
  String get recordsSourceFhirImport => 'FHIR Import';

  @override
  String get recordsSourceManual => 'Manual';

  @override
  String recordsLoadError(String error) {
    return 'Unable to load medical records: $error';
  }

  @override
  String get recordsEmptySemantics => 'No medical records yet';

  @override
  String get recordsEmptyTitle => 'No records yet';

  @override
  String recordsEmptyTitleForProfile(String name) {
    return 'No records yet for $name';
  }

  @override
  String get recordsEmptyBody =>
      'Import a lab report PDF to organize test results and track changes over time.';

  @override
  String get recordsNoMatchesTitle => 'No matching records';

  @override
  String get recordsNoMatchesBody =>
      'Try another metric name, alias (like FBS or A1c), vendor, or clear your filters.';

  @override
  String get recordsClearFilters => 'Clear filters';

  @override
  String recordsNormalCount(int count) {
    return '$count Normal';
  }

  @override
  String recordsOutOfRangeCount(int count) {
    return '$count Out of Range';
  }

  @override
  String get recordsMatchedPrefix => 'Matched: ';

  @override
  String get recordsPdfBadge => 'PDF';

  @override
  String get recordsOverviewExport => 'Export';

  @override
  String get recordsOverviewLabReportsLabel => 'Lab Reports';

  @override
  String get recordsOverviewHealthMetricsLabel => 'Health Metrics';

  @override
  String get recordsLatestReportTitle => 'Latest Report';

  @override
  String get recordsSeeAllChevron => 'See all ›';

  @override
  String recordsLatestReportEmpty(String name) {
    return 'No reports yet for $name. Everything stays private on this device.';
  }

  @override
  String get recordsEmptyStepImportTitle => 'Import a lab PDF';

  @override
  String get recordsEmptyStepImportSubtitle =>
      'Extracted privately on this device';

  @override
  String get recordsEmptyStepReviewTitle => 'Review against the source';

  @override
  String get recordsEmptyStepReviewSubtitle =>
      'Verify flagged values side by side';

  @override
  String get recordsEmptyStepTrackTitle => 'Track trends over time';

  @override
  String get recordsEmptyStepTrackSubtitle =>
      'Automatic units and reference ranges';

  @override
  String get recordsMetricsToWatchTitle => 'Metrics to Watch';

  @override
  String get recordsTrendsChevron => 'Trends ›';

  @override
  String get recordsStatusAbnormal => 'Abnormal';

  @override
  String get recordsStatusBelowRange => 'Below range';

  @override
  String get recordsStatusAboveRange => 'Above range';

  @override
  String recordsReadingCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count readings',
      one: '1 reading',
    );
    return '$_temp0';
  }

  @override
  String recordsSourceCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count sources',
      one: '1 source',
    );
    return '$_temp0';
  }

  @override
  String get recordsDeleteReportTitle => 'Delete report?';

  @override
  String get recordsDeleteReportMenu => 'Delete report';

  @override
  String recordsDeleteReportBody(String title, String date, String results) {
    return 'Permanently delete $title from $date and its $results? This cannot be undone.';
  }

  @override
  String recordsDeleteReportPlatformSuffix(
    int count,
    String appName,
    String platform,
  ) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$appName will also remove the copies it saved to $platform.',
      one: '$appName will also remove the copy it saved to $platform.',
    );
    return '$_temp0';
  }

  @override
  String recordsResultCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count results',
      one: '1 result',
    );
    return '$_temp0';
  }

  @override
  String get recordsReportDeleted => 'Report deleted.';

  @override
  String recordsReportDeletedWithPlatform(
    int count,
    String appName,
    String platform,
  ) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Report deleted. $appName will remove its $platform copies at the next sync.',
      one:
          'Report deleted. $appName will remove its $platform copy at the next sync.',
    );
    return '$_temp0';
  }

  @override
  String recordsLoadReportError(String error) {
    return 'Unable to load report: $error';
  }

  @override
  String get recordsReportNotFound => 'Report not found';

  @override
  String get recordsBack => 'Back';

  @override
  String recordsFilterAllCount(int count) {
    return 'All ($count)';
  }

  @override
  String recordsFilterOutOfRangeCount(int count) {
    return 'Out of Range ($count)';
  }

  @override
  String recordsFilterNormalCount(int count) {
    return 'Normal ($count)';
  }

  @override
  String get recordsFilterNoResults => 'No results match the selected filter.';

  @override
  String get recordsEditReportTooltip => 'Edit report';

  @override
  String get recordsEditReportTitle => 'Edit report';

  @override
  String get recordsReportUpdated => 'Report updated';

  @override
  String get recordsEditReportTitleLabel => 'Report title *';

  @override
  String get recordsEditReportSourceLabel => 'Lab or source';

  @override
  String get recordsEditReportDateLabel => 'Report date';

  @override
  String recordsEditResultsHeader(int count) {
    return 'Results ($count)';
  }

  @override
  String get recordsEditAddResult => 'Add result';

  @override
  String get recordsEditCodeMatchLabel => 'Matched test';

  @override
  String get recordsEditCodeUnmatched => 'Unmatched (custom)';

  @override
  String get recordsEditCodeChange => 'Change';

  @override
  String get recordsEditCodePickerTitle => 'Match test code';

  @override
  String get recordsEditCodeSearchHint => 'Search test name or LOINC code';

  @override
  String get recordsEditCodeKeepUnmatched => 'Keep unmatched (custom)';

  @override
  String get recordsEditRememberMatch =>
      'Apply to all reports with this test name';

  @override
  String get recordsEditDiscardTitle => 'Discard changes?';

  @override
  String get recordsEditDiscardBody =>
      'Your edits to this report have not been saved.';

  @override
  String get recordsEditResultRemoved => 'Result removed';

  @override
  String get recordsEditNoResultsError =>
      'Keep at least one result before saving.';

  @override
  String get recordsViewOriginalPdf => 'View Original PDF';

  @override
  String get recordsOriginalPdfNotKeptTitle => 'Original PDF not kept';

  @override
  String get recordsOriginalPdfNotKeptSubtitle =>
      'Extracted results remain stored in structured FHIR format.';

  @override
  String get recordsOriginalPdfTitle => 'Original PDF';

  @override
  String get recordsPagePreviewEmpty => 'Page preview is empty.';

  @override
  String recordsZoomPercent(int percent) {
    return 'Zoom: $percent%';
  }

  @override
  String recordsPanelFlaggedCount(int count) {
    return '$count flagged';
  }

  @override
  String recordsLabLabel(String label) {
    return 'Lab label: $label';
  }

  @override
  String get recordsHideDetailsTooltip => 'Hide details';

  @override
  String get recordsShowDetailsTooltip => 'Show details';

  @override
  String recordsExpectedValue(String text) {
    return 'Expected: $text';
  }

  @override
  String recordsReportedValue(String value) {
    return 'Reported: $value';
  }

  @override
  String recordsRefValue(String range) {
    return 'Ref: $range';
  }

  @override
  String get recordsMetaLoincCode => 'LOINC Code';

  @override
  String get recordsMetaNormalized => 'Normalized';

  @override
  String get recordsMetaReferenceText => 'Reference Text';

  @override
  String get recordsMetaSource => 'Source';

  @override
  String trendsLoadError(String error) {
    return 'Unable to load trends: $error';
  }

  @override
  String get trendsEmptySemantics => 'No health trends yet';

  @override
  String get trendsEmptyTitle => 'No health trends yet';

  @override
  String trendsEmptyTitleForProfile(String name) {
    return 'No health trends yet for $name';
  }

  @override
  String get trendsEmptyBody =>
      'Health metrics from imported lab reports and connected apps will appear here over time.';

  @override
  String get trendsFilterAll => 'All';

  @override
  String get trendsFilterOutOfRange => 'Out of range';

  @override
  String trendsFilterOutOfRangeCount(int count) {
    return 'Out of range · $count';
  }

  @override
  String get trendsNoOutOfRangeTitle => 'No out-of-range metrics';

  @override
  String get trendsNoOutOfRangeBody =>
      'All latest readings are within normal reference limits.';

  @override
  String get trendsShowAllMetrics => 'Show all metrics';

  @override
  String trendsQualitativeFlaggedSemantics(String label) {
    return '$label, flagged';
  }

  @override
  String get trendsUnitCannotBePlotted => 'Unit cannot be plotted';

  @override
  String get trendsImportMoreToSeeTrend => 'Import more reports to see a trend';

  @override
  String trendsDetailLoadError(String error) {
    return 'Unable to load metric trend: $error';
  }

  @override
  String get trendsNoReadingsForMetric => 'No readings found for this metric';

  @override
  String trendsMixedUnitsFootnote(String unit) {
    return 'Values reported in other units are converted to $unit. Reference ranges come from each lab\'s report.';
  }

  @override
  String get trendsRangeNotProvided => 'Not provided';

  @override
  String get trendsStandaloneReading => 'Standalone reading';

  @override
  String trendsLatestHeader(String date) {
    return 'LATEST · $date';
  }

  @override
  String trendsNoChangeSince(String date) {
    return 'No change since $date';
  }

  @override
  String trendsDeltaSince(String arrow, String delta, String date) {
    return '$arrow $delta since $date';
  }

  @override
  String trendsRangeLabel(String range) {
    return 'Range $range';
  }

  @override
  String get trendsUnconvertibleBanner =>
      'These readings use units that cannot be converted for charting. Review the original values below.';

  @override
  String get trendsNoReadingsInPeriod => 'No readings in this period';

  @override
  String get trendsShowAll => 'Show all';

  @override
  String trendsSingleReadingHint(String metric) {
    return 'Only one reading so far. Import another report with $metric to see a trend.';
  }

  @override
  String get trendsNoRefRangeHint =>
      'These reports didn\'t include a reference range, so readings aren\'t marked high or low.';

  @override
  String get trendsTextResultsNote =>
      'Text results aren\'t plotted. Values the lab flagged are highlighted.';

  @override
  String get trendsReadingsHeader => 'Readings';

  @override
  String get trendsNewestFirst => 'Newest first';

  @override
  String trendsReportedLower(String value) {
    return 'reported $value';
  }

  @override
  String get trendsNotPlottedHeader => 'Not plotted';

  @override
  String get trendsInspectAsReported => 'As reported';

  @override
  String trendsInspectAsReportedConverted(String value) {
    return '$value (converted)';
  }

  @override
  String get trendsInspectLabRange => 'Lab\'s range';

  @override
  String get trendsInspectSource => 'Source';

  @override
  String get trendsInspectReport => 'Report';

  @override
  String get trendsInspectOrigin => 'Origin';

  @override
  String get trendsInspectOpenReport => 'Open report';

  @override
  String get insightsAroundThisTestTitle => 'Around this test';

  @override
  String get insightsCompareWithTitle => 'Compare with';

  @override
  String get insightsWeightLabel => 'Weight';

  @override
  String get insightsHba1cTitle => 'HbA1c and home glucose';

  @override
  String insightsHba1cEstimateBody(String percent, String eag) {
    return 'Your HbA1c of $percent% corresponds to an estimated average glucose of $eag.';
  }

  @override
  String insightsHba1cHomeAvgBody(String average, int days) {
    return 'Your home readings over the 90 days before averaged $average, from readings on $days days.';
  }

  @override
  String get insightsLabChangeTitle => 'Between your last two tests';

  @override
  String insightsDateToDate(String start, String end) {
    return '$start to $end';
  }

  @override
  String insightsValueToValue(String previous, String latest) {
    return '$previous to $latest';
  }

  @override
  String get parsingTitle => 'Learned Lab Templates';

  @override
  String get parsingResetAll => 'Reset All';

  @override
  String parsingLoadError(String error) {
    return 'Failed to load learned templates: $error';
  }

  @override
  String get parsingEmptySemantics => 'No learned lab templates yet';

  @override
  String get parsingEmptyTitle => 'No learned lab templates yet';

  @override
  String get parsingEmptySubtitle =>
      'Confirming a parsed lab report saves its layout here for instant future parsing.';

  @override
  String parsingPageLayoutCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count page layouts',
      one: '1 page layout',
    );
    return '$_temp0';
  }

  @override
  String parsingConfirmedSummary(String layouts, int count) {
    return '$layouts • Confirmed ${count}x';
  }

  @override
  String get parsingResetVendorTooltip => 'Reset vendor';

  @override
  String parsingColumnsLabel(String delimiter, int count) {
    return '$delimiter ($count cols)';
  }

  @override
  String parsingLayoutMeta(int count, String hash) {
    return 'Confirmed ${count}x • #$hash';
  }

  @override
  String get parsingRemovePageLayoutTooltip => 'Remove page layout';

  @override
  String get parsingRemovePageLayoutTitle => 'Remove Page Layout';

  @override
  String parsingRemovePageLayoutBody(String hash, String vendor) {
    return 'Remove layout #$hash from $vendor?';
  }

  @override
  String parsingRemovedPageLayout(String vendor) {
    return 'Removed page layout from $vendor.';
  }

  @override
  String get parsingResetVendorTitle => 'Reset Vendor Templates';

  @override
  String parsingResetVendorBody(String vendor) {
    return 'Remove all learned page layouts for $vendor? Future reports will use full parsing until re-confirmed.';
  }

  @override
  String parsingRemovedVendor(String vendor) {
    return 'Removed templates for $vendor.';
  }

  @override
  String get parsingResetAllTitle => 'Reset All Templates';

  @override
  String get parsingResetAllBody =>
      'Clear all learned lab layout templates? Future reports will be parsed from scratch until re-confirmed.';

  @override
  String get parsingClearedAll => 'Cleared all learned lab templates.';

  @override
  String get importReadyToReview => 'Lab report ready to review';

  @override
  String get importProcessingDefault => 'Processing lab report';

  @override
  String get importView => 'View';

  @override
  String get importCheckResultTitle => 'Check result';

  @override
  String importFlaggedPosition(int position, int total) {
    return '$position of $total flagged';
  }

  @override
  String importFlaggedTotal(int total) {
    return '$total flagged';
  }

  @override
  String get importSaveMatchError => 'Couldn\'t save the match';

  @override
  String get importDiscardChangesTitle => 'Discard changes?';

  @override
  String get importKeepEditingLower => 'Keep editing';

  @override
  String get importSaveOrDiscardHint => 'Save or discard changes to move on';

  @override
  String get importPreviousFlaggedTooltip => 'Previous flagged';

  @override
  String get importNextFlaggedTooltip => 'Next flagged';

  @override
  String get importAccept => 'Accept';

  @override
  String get importKeepSeparate => 'Keep separate';

  @override
  String get importApprove => 'Approve';

  @override
  String get importSave => 'Save';

  @override
  String get importTypeNumeric => 'Numeric';

  @override
  String get importTypeQualitative => 'Text / Qualitative';

  @override
  String get importTestNameRequiredLabel => 'Test Name *';

  @override
  String get importTestNameEmptyError => 'Please enter a test name.';

  @override
  String get importValueRequiredLabel => 'Value *';

  @override
  String get importRequiredError => 'Required';

  @override
  String get importInvalidNumberError => 'Invalid number';

  @override
  String get importUnitLabel => 'Unit';

  @override
  String get importRefLowLabel => 'Ref Low';

  @override
  String get importRefHighLabel => 'Ref High';

  @override
  String get importRefHighRangeError => 'Must be >= Ref Low';

  @override
  String get importRefTextOptionalLabel => 'Reference Text (Optional)';

  @override
  String get importResultRequiredLabel => 'Result *';

  @override
  String get importResultEmptyError => 'Please enter a result.';

  @override
  String get importExpectedOptionalLabel => 'Expected / Reference (Optional)';

  @override
  String get importSourcePageLabel => 'Source Page';

  @override
  String importPageNumber(int page) {
    return 'Page $page';
  }

  @override
  String get importAddTestResultTitle => 'Add Test Result';

  @override
  String get importEditTestResultTitle => 'Edit Test Result';

  @override
  String get importAddResult => 'Add Result';

  @override
  String get importApplyChanges => 'Apply Changes';

  @override
  String importMatchedTo(String name) {
    return 'Matched to $name';
  }

  @override
  String importMatchedToWithCode(String name, String code) {
    return 'Matched to $name ($code)';
  }

  @override
  String get importWillRemove => 'Will remove';

  @override
  String get importChooseMatch => 'Choose match';

  @override
  String get importCheckValue => 'Check value';

  @override
  String get importUndo => 'Undo';

  @override
  String get importCheck => 'Check';

  @override
  String get importRemoveResultTooltip => 'Remove result';

  @override
  String get importMissingValue => 'Missing value';

  @override
  String importAiPickSuffix(String label) {
    return '$label · AI pick';
  }

  @override
  String importLooksLikeSingle(String label) {
    return 'Looks like: $label';
  }

  @override
  String get importLooksLikePrefix => 'Looks like:';

  @override
  String importChangeMatchSemantics(String testName) {
    return 'Change match for $testName';
  }

  @override
  String get importChange => 'Change';

  @override
  String get importSourcePdfTitle => 'Source PDF';

  @override
  String get importCancelTooltip => 'Cancel import';

  @override
  String get importReviewTitle => 'Review Lab Report';

  @override
  String importReviewForProfile(String name) {
    return 'For $name';
  }

  @override
  String get importSourceAction => 'Source';

  @override
  String get importPreparingPdf => 'Preparing PDF...';

  @override
  String get importUnableToExtractTitle => 'Unable to Extract Results';

  @override
  String get importCouldNotReadPdf => 'Could not read results from this PDF.';

  @override
  String get importChooseAnotherPdf => 'Choose Another PDF';

  @override
  String get importEnterManually => 'Enter Results Manually';

  @override
  String importTestResultsHeader(int count) {
    return 'Test Results ($count)';
  }

  @override
  String get importNoResultsYetTitle => 'No test results yet';

  @override
  String get importNoResultsYetSubtitle =>
      'Tap Add Result above to enter values from your lab report.';

  @override
  String get importKeepOriginalPdfTitle => 'Keep original PDF';

  @override
  String get importKeepOriginalPdfSubtitle =>
      'Save a compressed copy of this PDF with the report';

  @override
  String get importAccuracyDisclaimer =>
      'Automated extraction can make mistakes — check every value against your original report before saving.';

  @override
  String get importReportDetailsTitle => 'Report Details';

  @override
  String get importReportTitleRequiredLabel => 'Report Title *';

  @override
  String get importVendorNameLabel => 'Lab / Source Name';

  @override
  String get importReportDateRequiredLabel => 'Report Date *';

  @override
  String get importClearReportDateTooltip => 'Clear report date';

  @override
  String get importConfirmAndSave => 'Confirm & Save';

  @override
  String get backupPassphraseTooShort =>
      'Choose a backup passphrase of at least 8 characters.';

  @override
  String get backupPassphrasesMismatch => 'Backup passphrases do not match.';

  @override
  String get backupCreationCancelled => 'Backup creation cancelled.';

  @override
  String backupSavedStatus(
    String path,
    String profiles,
    String reports,
    String metrics,
    String pdfs,
  ) {
    return 'Saved backup ($path): $profiles, $reports, $metrics, $pdfs.';
  }

  @override
  String backupCreatedStatus(
    String size,
    String profiles,
    String reports,
    String metrics,
  ) {
    return 'Created backup ($size): $profiles, $reports, $metrics.';
  }

  @override
  String backupPdfCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count PDFs',
      one: '1 PDF',
    );
    return '$_temp0';
  }

  @override
  String get backupEnterPassphraseFirst =>
      'Enter your backup passphrase first.';

  @override
  String get backupPickerUnavailable =>
      'Backup file picker is unavailable on this platform.';

  @override
  String get backupReplaceAllTitle => 'Replace all existing records?';

  @override
  String get backupReplaceAllBody =>
      'Replace All deletes every profile, report, and reading currently on this device and replaces them with the backup file.';

  @override
  String get backupReplaceAll => 'Replace All';

  @override
  String get backupRestoreCancelled => 'Restore cancelled.';

  @override
  String backupRestoredStatus(
    String fileName,
    String profiles,
    String reports,
    String metrics,
    String pdfs,
  ) {
    return 'Restored $fileName: $profiles, $reports, $metrics, $pdfs.';
  }

  @override
  String backupFhirExportedStatus(String path, String reports, String metrics) {
    return 'Exported FHIR R4 file ($path): $reports, $metrics.';
  }

  @override
  String get backupFhirExportCancelled => 'FHIR export cancelled.';

  @override
  String get backupFhirExportUnavailable =>
      'Unable to export FHIR R4 file on this device.';

  @override
  String get backupInvalidUtf8Json => 'Selected file is not valid UTF-8 JSON.';

  @override
  String get backupImportCancelled => 'Import cancelled.';

  @override
  String backupFhirImportedStatus(
    String profiles,
    String reports,
    String metrics,
    int skipped,
  ) {
    return 'Imported FHIR records: $profiles, $reports, $metrics ($skipped existing skipped).';
  }

  @override
  String get backupPasteFhirTitle => 'Import FHIR R4 JSON';

  @override
  String get backupPasteFhirConfirm => 'Import';

  @override
  String get backupPasteFhirHint => 'Paste a FHIR R4 Bundle JSON document';

  @override
  String get backupIllustrationSemantics =>
      'Encrypted backup and offline transfer';

  @override
  String get backupCreateCardTitle => 'Create Encrypted Backup';

  @override
  String get backupCreateCardSubtitle =>
      'Save all family profiles, reports, and lab results in a passphrase-protected backup file.';

  @override
  String get backupIncludePdfsTitle => 'Include original PDFs';

  @override
  String get backupIncludePdfsSubtitle =>
      'Keep PDF attachments inside the backup file';

  @override
  String get backupPassphraseLabel => 'Backup passphrase';

  @override
  String get backupPassphraseHelper => 'At least 8 characters';

  @override
  String get backupShowPassphraseTooltip => 'Show passphrase';

  @override
  String get backupHidePassphraseTooltip => 'Hide passphrase';

  @override
  String get backupConfirmPassphraseLabel => 'Confirm passphrase';

  @override
  String get backupCreateFileButton => 'Create Backup File';

  @override
  String get backupRestoreCardTitle => 'Restore from Backup';

  @override
  String get backupRestoreCardSubtitle =>
      'Choose how restored records combine with data already on this device.';

  @override
  String get backupModeMerge => 'Merge';

  @override
  String get backupModeOverwrite => 'Overwrite';

  @override
  String get backupSelectFileButton => 'Select Backup File';

  @override
  String get backupFhirCardTitle => 'FHIR R4 Health Records';

  @override
  String get backupFhirCardSubtitle =>
      'Export or import standard HL7 FHIR R4 bundles for interoperability with clinics and other apps.';

  @override
  String get backupExportFhirButton => 'Export FHIR';

  @override
  String get backupImportFhirButton => 'Import FHIR';

  @override
  String get cloudBackupEarlierTitle => 'Earlier backup';

  @override
  String cloudBackupFromDateTitle(String date) {
    return 'Backup from $date';
  }

  @override
  String get cloudBackupPassphraseTooShort =>
      'The passphrase needs at least 8 characters.';

  @override
  String get cloudBackupPassphrasesMismatch => 'The passphrases do not match.';

  @override
  String get cloudBackupPassphraseSaved => 'Backup passphrase saved.';

  @override
  String get cloudBackupDeleteTitle => 'Delete backup?';

  @override
  String get cloudBackupDeleteBody =>
      'This deletes the backup file on this phone. Your phone removes its cloud copy at its next backup, and a new file appears at the next change.';

  @override
  String get cloudBackupDeleteButton => 'Delete backup';

  @override
  String get cloudBackupDeleteError => 'Unable to delete backup.';

  @override
  String get cloudBackupDeleteEarlierTitle => 'Delete this backup?';

  @override
  String get cloudBackupDeleteEarlierBody => 'This can\'t be undone.';

  @override
  String cloudBackupRestoredEarlier(String title) {
    return 'Restored $title.';
  }

  @override
  String get cloudBackupWrongPassphrase =>
      'That passphrase doesn\'t open this backup';

  @override
  String get cloudBackupOverviewBody =>
      'Your records are backed up automatically in an encrypted file. Only your backup passphrase opens it. The file leaves out original PDFs and settings, and your phone uploads it with its own backup.';

  @override
  String get cloudBackupChangePassphrase => 'Change passphrase';

  @override
  String get cloudBackupSetPassphraseTitle => 'Set a backup passphrase';

  @override
  String get cloudBackupUpdateButton => 'Update';

  @override
  String get cloudBackupSaveButton => 'Save';

  @override
  String get cloudBackupPhoneBackupNote =>
      'Your phone\'s own backup must be on for the file to reach the cloud.';

  @override
  String get cloudBackupOpenSettingsButton => 'Open backup settings';

  @override
  String get cloudBackupIcloudInstructions =>
      'Settings › your name › iCloud › iCloud Backup';

  @override
  String get cloudBackupAndroidLimitWarning =>
      'Backup is larger than Android\'s 25 MB limit, so Android won\'t upload it.';

  @override
  String get cloudBackupEarlierSectionTitle => 'Earlier backups';

  @override
  String get cloudBackupRestoreButton => 'Restore';

  @override
  String get cloudBackupRestoreEarlierDialogTitle =>
      'Restore your records from an earlier backup?';

  @override
  String get cloudBackupThisPassphraseLabel => 'This backup\'s passphrase';

  @override
  String get restoreError => 'Could not restore the backup. Try again.';

  @override
  String get restoreStartFreshError => 'Could not start fresh. Try again.';

  @override
  String restoreFromDatePrompt(String date) {
    return 'Restore your records from $date?';
  }

  @override
  String get restoreStartFreshButton => 'Start fresh';

  @override
  String healthSyncSyncedWithIssues(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count issues',
      one: '1 issue',
    );
    return 'Synced with $_temp0.';
  }

  @override
  String healthSyncCompleteDuplicates(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count duplicates',
      one: '1 duplicate',
    );
    return 'Sync complete ($_temp0 skipped).';
  }

  @override
  String get healthSyncComplete => 'Sync complete.';

  @override
  String get healthSyncNotConfigured =>
      'Health Sync is not configured on this device.';

  @override
  String get healthSyncSectionMetrics => 'Health Metrics';

  @override
  String get healthSyncSectionClinical => 'Clinical Records';

  @override
  String get healthSyncStatusConnected => 'Connected';

  @override
  String get healthSyncStatusNotInstalled => 'Not installed';

  @override
  String get healthSyncStatusUpdateRequired => 'Update required';

  @override
  String get healthSyncStatusUnavailable => 'Unavailable';

  @override
  String get healthSyncNotSyncedYet => 'Not synced yet';

  @override
  String healthSyncLastSyncedSummary(
    String timestamp,
    int imported,
    int exported,
    String extra,
  ) {
    return 'Last synced $timestamp • $imported imported, $exported exported$extra';
  }

  @override
  String healthSyncUpdatedSuffix(int count) {
    return ', $count updated';
  }

  @override
  String healthSyncDeletedSuffix(int count) {
    return ', $count deleted';
  }

  @override
  String get healthSyncSyncing => 'Syncing…';

  @override
  String get healthSyncSyncNow => 'Sync Now';

  @override
  String get healthSyncGrantPermissions => 'Grant Permissions';

  @override
  String healthSyncGuidanceNotInstalled(String platform) {
    return '$platform is not installed on this device. Install $platform from the app store to sync vitals and activity.';
  }

  @override
  String healthSyncGuidanceUpdateRequired(String platform, String appName) {
    return '$platform needs an update before $appName can sync health metrics.';
  }

  @override
  String healthSyncGuidanceUnsupported(String platform) {
    return '$platform is unavailable on this device.';
  }

  @override
  String get healthSyncAllMetricsTitle => 'All metrics';

  @override
  String healthSyncAllMetricsImporting(int enabled, int total) {
    return '$enabled of $total importing';
  }

  @override
  String healthSyncAllMetricsBoth(
    int importing,
    int totalImport,
    int exporting,
    int totalExport,
  ) {
    return '$importing of $totalImport importing • $exporting of $totalExport exporting';
  }

  @override
  String get healthSyncImportAll => 'Import all';

  @override
  String get healthSyncExportAll => 'Export all';

  @override
  String get healthSyncChipFailed => 'Failed';

  @override
  String get healthSyncChipPermissionNeeded => 'Permission needed';

  @override
  String healthSyncAppleReadHint(String appName) {
    return 'No new data from Apple Health. If you expected some, check that reading is allowed in Settings > Health > Data Access & Devices > $appName.';
  }

  @override
  String get healthSyncImport => 'Import';

  @override
  String get healthSyncExport => 'Export';

  @override
  String get healthSyncImportOnly => 'Import only';

  @override
  String get healthSyncMenstruationPrivacyNote =>
      'Used only to show the cycle day next to hormone and iron results. Stays on this device.';

  @override
  String get healthSyncClinicalHookSubtitle =>
      'Read clinical FHIR observations when supported by your device';

  @override
  String get healthSyncBackfillTitle => 'Sync history from';

  @override
  String get healthSyncBackfillSheetTitle => 'How far back to sync?';

  @override
  String get healthSyncBackfillSheetSubtitle =>
      'Choose how much past health data to import. Expanding this range backfills older records on the next sync.';

  @override
  String get healthSyncBackfillEarliestReport => 'Earliest imported report';

  @override
  String healthSyncBackfillEarliestReportDate(String date) {
    return 'Earliest imported report ($date)';
  }

  @override
  String get healthSyncBackfillEarliestReportFallback =>
      'Earliest imported report (last 1 year until a report is imported)';

  @override
  String get healthSyncBackfillDays90 => 'Last 90 days';

  @override
  String get healthSyncBackfillOneYear => 'Last 1 year';

  @override
  String get healthSyncBackfillTwoYears => 'Last 2 years';

  @override
  String get healthSyncBackfillAllAvailable => 'All available history';

  @override
  String get healthSyncBackfillCustomDate => 'Custom start date';

  @override
  String healthSyncBackfillSinceDate(String date) {
    return 'Since $date';
  }

  @override
  String get qrReceiveTitle => 'Receive via QR';

  @override
  String qrReceiveScannerError(String error) {
    return 'Scanner error: $error';
  }

  @override
  String qrReceiveImportedSummary(
    String profiles,
    String reports,
    String metrics,
  ) {
    return 'Imported $profiles, $reports, $metrics.';
  }

  @override
  String get qrReceivePasteTitle => 'Paste QR Frame';

  @override
  String get qrReceivePasteConfirm => 'Ingest';

  @override
  String get qrReceivePasteHint => 'Paste one or more VAQR1 frame lines';

  @override
  String get qrReceiveCameraActive =>
      'Camera scanner active — hold steady over the sender\'s QR screen';

  @override
  String get qrReceiveWaiting => 'Waiting for QR transfer frames';

  @override
  String qrReceiveProgress(int received, int total) {
    String _temp0 = intl.Intl.pluralLogic(
      total,
      locale: localeName,
      other: '$total frames',
      one: '1 frame',
    );
    return '$received of $_temp0 received';
  }

  @override
  String get qrReceiveNoFrames => 'No frames received yet';

  @override
  String qrReceiveFrameReceivedSemantics(int index) {
    return 'Frame $index received';
  }

  @override
  String qrReceiveFramePendingSemantics(int index) {
    return 'Frame $index pending';
  }

  @override
  String get qrReceivePasteButton => 'Paste Frame Text';

  @override
  String get qrReceiveActiveProfile => 'Active profile';

  @override
  String get qrReceiveReadyToImport => 'Ready to Import';

  @override
  String qrReceiveProfileLine(String names) {
    return 'Profile: $names';
  }

  @override
  String qrReceiveBundleCounts(String reports, String metrics) {
    return '$reports · $metrics';
  }

  @override
  String qrReceiveLabMetricCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count lab metrics',
      one: '1 lab metric',
    );
    return '$_temp0';
  }

  @override
  String get qrReceiveImportRecords => 'Import Records';

  @override
  String qrSendSharingOffline(String name) {
    return 'Sharing $name\'s health records offline';
  }

  @override
  String get qrSendInstructions =>
      'Point the receiving phone camera at this screen until all frames complete.';

  @override
  String qrSendFrameCounter(int current, int total) {
    return 'Frame $current of $total';
  }

  @override
  String get qrSendPreviousFrameTooltip => 'Previous frame';

  @override
  String get qrSendNextFrameTooltip => 'Next frame';

  @override
  String get qrSendPause => 'Pause';

  @override
  String get qrSendPlay => 'Play';

  @override
  String get qrSendSpeedSlow => 'Slow';

  @override
  String get qrSendSpeedNormal => 'Normal';

  @override
  String get qrSendSpeedFast => 'Fast';

  @override
  String get explanationsExplainReport => 'Explain this report';

  @override
  String get explanationsUnableToExplain =>
      'Unable to load report summary right now.';

  @override
  String get explanationsReportSummaryTitle => 'Report summary';

  @override
  String get explanationsStatusUrgent => 'Prompt review';

  @override
  String get explanationsStatusReview => 'Needs review';

  @override
  String get explanationsStatusInRange => 'All in range';

  @override
  String get explanationsStatusOverview => 'Overview';

  @override
  String explanationsShowMoreHighlights(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Show $count more points',
      one: 'Show 1 more point',
    );
    return '$_temp0';
  }

  @override
  String get explanationsShowFewerHighlights => 'Show fewer';

  @override
  String explanationsPillNotableShifts(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count in-range shifts',
      one: '1 in-range shift',
    );
    return '$_temp0';
  }

  @override
  String explanationsPillImproved(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count back in range',
      one: '1 back in range',
    );
    return '$_temp0';
  }

  @override
  String explanationsPillMissingRanges(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count missing ranges',
      one: '1 missing range',
    );
    return '$_temp0';
  }

  @override
  String get explanationsDisclaimer =>
      'This is not medical advice. Consult your doctor.';

  @override
  String get explanationsWhatMeasuresTitle => 'What this test measures';

  @override
  String get explanationsYourResultTitle => 'Your result';

  @override
  String get explanationsWhatResultsMeanTitle => 'What results can mean';

  @override
  String explanationsResultLowRange(String value, String range) {
    return 'Your result is $value, below the reference range of $range.';
  }

  @override
  String explanationsResultHighRange(String value, String range) {
    return 'Your result is $value, above the reference range of $range.';
  }

  @override
  String explanationsResultNormalRange(String value, String range) {
    return 'Your result is $value, within the reference range of $range.';
  }

  @override
  String explanationsResultLow(String value) {
    return 'Your result is $value, which is below the lab\'s reference range.';
  }

  @override
  String explanationsResultHigh(String value) {
    return 'Your result is $value, which is above the lab\'s reference range.';
  }

  @override
  String explanationsResultAbnormal(String value) {
    return 'Your result is $value, which the lab flagged as outside the reference range.';
  }

  @override
  String explanationsResultNormal(String value) {
    return 'Your result is $value, which the lab marked as normal.';
  }

  @override
  String explanationsResultUnknown(String value) {
    return 'Your result is $value.';
  }

  @override
  String get explanationsMedlinePlusAttribution =>
      'Source: MedlinePlus, National Library of Medicine';

  @override
  String pdfReportLoadOptionsError(String error) {
    return 'Unable to load report options: $error';
  }

  @override
  String pdfReportExportingFor(String name) {
    return 'Exporting for $name';
  }

  @override
  String get pdfReportSubtitle =>
      'Combines lab PDFs, medical devices, and health platform vitals with normalized units and full provenance.';

  @override
  String get pdfReportFormatSection => 'Report Format';

  @override
  String get pdfReportModeLatestSnapshot => 'Latest Snapshot';

  @override
  String get pdfReportModeTrendSummary => 'Trend Summary';

  @override
  String get pdfReportDateRangeSection => 'Date Range';

  @override
  String get pdfReportRangeLast30Days => 'Last 30 Days';

  @override
  String get pdfReportRangeLast90Days => 'Last 90 Days';

  @override
  String get pdfReportRangeLast6Months => 'Last 6 Months';

  @override
  String get pdfReportRangeLast12Months => 'Last 12 Months';

  @override
  String get pdfReportRangeAllTime => 'All Time';

  @override
  String get pdfReportRangeCustom => 'Custom';

  @override
  String pdfReportRangeCustomFormatted(String start, String end) {
    return 'Custom ($start - $end)';
  }

  @override
  String get pdfReportIncludedSourcesSection => 'Included Sources';

  @override
  String get pdfReportOutOfRangeOnlyTitle => 'Out-of-range metrics only';

  @override
  String get pdfReportOutOfRangeOnlySubtitle =>
      'Focus the report on flagged or abnormal findings';

  @override
  String pdfReportMetricsAll(int count) {
    return 'Metrics (All $count)';
  }

  @override
  String pdfReportMetricsSelected(int count) {
    return 'Metrics ($count selected)';
  }

  @override
  String get pdfReportSelectAll => 'Select all';

  @override
  String get pdfReportGenerating => 'Generating...';

  @override
  String get pdfReportGenerateButton => 'Generate PDF';

  @override
  String pdfReportPageCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count pages',
      one: '1 page',
    );
    return '$_temp0';
  }

  @override
  String get pdfReportSaveButton => 'Save PDF';

  @override
  String get pdfReportShareButton => 'Share PDF';

  @override
  String pdfReportSummaryLine(
    String pages,
    String size,
    String metrics,
    String sources,
  ) {
    return '$pages · $size · $metrics · $sources';
  }

  @override
  String get visitPrepCardSubtitle =>
      'What changed and questions for your doctor';

  @override
  String get visitPrepLoadError => 'Unable to prepare a visit right now.';

  @override
  String get visitPrepChangeDateTooltip => 'Change visit date';

  @override
  String visitPrepVisitHeader(String date) {
    return 'Visit $date';
  }

  @override
  String get visitPrepChangePeriodTooltip => 'Change period';

  @override
  String get visitPrepToday => 'today';

  @override
  String get visitPrepReasonSinceLast => ' (since your last prepared visit)';

  @override
  String get visitPrepReasonFirstVisit => ' (the last 6 months)';

  @override
  String visitPrepCovers(String start, String end, String reason) {
    return 'Covers $start – $end$reason';
  }

  @override
  String get visitPrepSavedVisitsTitle => 'Saved visits';

  @override
  String get visitPrepNewVisitButton => 'New visit';

  @override
  String visitPrepSavedVisitTitle(String date) {
    return 'Visit on $date';
  }

  @override
  String visitPrepSavedVisitSubtitle(String start, String end) {
    return 'Covering $start – $end';
  }

  @override
  String get visitPrepWhatChangedTitle => 'What changed';

  @override
  String get visitPrepSummaryTitle => 'Visit summary';

  @override
  String visitPrepSummaryChangedCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count changes',
      one: '1 change',
    );
    return '$_temp0';
  }

  @override
  String visitPrepSummaryQuestionsCount(int selected, int total) {
    return '$selected of $total questions';
  }

  @override
  String visitPrepShowMoreChanges(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Show $count more changes',
      one: 'Show 1 more change',
    );
    return '$_temp0';
  }

  @override
  String get visitPrepShowFewerChanges => 'Show fewer';

  @override
  String get visitPrepPillHba1cGap => 'HbA1c vs home glucose';

  @override
  String visitPrepPillTrends(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count trends to watch',
      one: '1 trend to watch',
    );
    return '$_temp0';
  }

  @override
  String get visitPrepEditQuestionTooltip => 'Edit question';

  @override
  String get visitPrepQuestionKindLabChange => 'Lab change';

  @override
  String get visitPrepQuestionKindFollowUp => 'Follow-up';

  @override
  String get visitPrepQuestionKindHomeTrend => 'Home trend';

  @override
  String get visitPrepQuestionKindGlucoseCheck => 'Glucose check';

  @override
  String get visitPrepQuestionKindTrend => 'In-range trend';

  @override
  String get visitPrepQuestionKindBetweenVisits => 'Between visits';

  @override
  String get visitPrepQuestionKindTrackingGap => 'Tracking gap';

  @override
  String get visitPrepQuestionKindRoutine => 'Routine';

  @override
  String get visitPrepQuestionKindCustom => 'Your question';

  @override
  String get visitPrepBetweenVisitsTitle => 'Between visits';

  @override
  String visitPrepDayCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count days',
      one: '1 day',
    );
    return '$_temp0';
  }

  @override
  String get visitPrepSameEveryDay => 'Same every day';

  @override
  String get visitPrepQuestionsTitle => 'Questions for my doctor';

  @override
  String get visitPrepQuestionsHint => 'Tap to cross off · long-press to edit';

  @override
  String get visitPrepAddQuestionHint => 'Add your own question';

  @override
  String get visitPrepAddQuestionTooltip => 'Add question';

  @override
  String get visitPrepIncludedInPdf => 'Included in PDF';

  @override
  String get visitPrepLeftOutOfPdf => 'Left out of PDF';

  @override
  String get visitPrepNotesTitle => 'My notes';

  @override
  String get visitPrepNotesPrivacy => 'Notes stay on this device.';

  @override
  String get visitPrepNotesHint => 'Anything you want to remember to say';

  @override
  String get visitPrepExportPdfButton => 'Export PDF';

  @override
  String get visitPrepShareButton => 'Share';

  @override
  String get visitPrepDisclaimer =>
      'For personal visit preparation only — not medical advice or diagnosis. Discuss your results with your healthcare provider.';

  @override
  String nlgListPair(String first, String second) {
    return '$first and $second';
  }

  @override
  String nlgListSeries(String head, String last) {
    return '$head, and $last';
  }

  @override
  String nlgValueSpan(String prev, String curr) {
    return '$prev to $curr';
  }

  @override
  String nlgRangeLay(
    String kind,
    String limit,
    String low,
    String high,
    String fallback,
  ) {
    String _temp0 = intl.Intl.selectLogic(kind, {
      'upperInc': 'normal $limit or below',
      'upperExc': 'normal under $limit',
      'lowerInc': 'normal $limit or above',
      'lowerExc': 'normal over $limit',
      'pair': 'normal $low–$high',
      'other': 'normal $fallback',
    });
    return '$_temp0';
  }

  @override
  String nlgAreaLabel(String areaKey, String custom) {
    String _temp0 = intl.Intl.selectLogic(areaKey, {
      'cardiacMarkers': 'heart markers',
      'renalFiltration': 'kidney function',
      'electrolyteFluid': 'electrolyte levels',
      'hematologicCells': 'blood cell levels',
      'glycemicControl': 'blood sugar',
      'hepaticFunction': 'liver tests',
      'lipidMetabolism': 'cholesterol levels',
      'thyroidRegulation': 'thyroid tests',
      'urinaryFindings': 'urine test results',
      'coagulation': 'clotting tests',
      'inflammationMarkers': 'inflammation tests',
      'ironStudies': 'iron levels',
      'vitaminsNutrients': 'vitamin levels',
      'pancreaticEnzymes': 'pancreas enzymes',
      'uricAcid': 'uric acid',
      'metabolicMarkers': 'metabolic tests',
      'otherClinical': 'other lab results',
      'labResults': 'lab results',
      'hemoglobin': 'hemoglobin',
      'whiteBloodCells': 'white blood cells',
      'platelets': 'platelets',
      'triglycerides': 'triglycerides',
      'lipidLevels': 'cholesterol and triglycerides',
      'lipidLevelsCompact': 'blood lipids',
      'cholesterol': 'cholesterol levels',
      'hba1c': 'HbA1c',
      'bloodGlucose': 'blood glucose',
      'other': '$custom',
    });
    return '$_temp0';
  }

  @override
  String nlgAreaOtherPrefix(String area) {
    return 'other $area';
  }

  @override
  String nlgTopicFrame(String cause) {
    String _temp0 = intl.Intl.selectLogic(cause, {
      'cardiacMarkers': 'Heart tests:',
      'renalFiltration': 'Kidney tests:',
      'electrolyteFluid': 'Electrolytes:',
      'hematologicCells': 'Blood cell levels:',
      'glycemicControl': 'Blood sugar:',
      'hepaticFunction': 'Liver tests:',
      'lipidMetabolism': 'Cholesterol:',
      'lipids': 'Cholesterol and triglycerides:',
      'triglycerides': 'Triglycerides:',
      'thyroidRegulation': 'Thyroid tests:',
      'urinaryFindings': 'Urine tests:',
      'coagulation': 'Clotting tests:',
      'inflammationMarkers': 'Inflammation tests:',
      'ironStudies': 'Iron tests:',
      'vitaminsNutrients': 'Vitamin levels:',
      'pancreaticEnzymes': 'Pancreas enzymes:',
      'uricAcid': 'Uric acid:',
      'metabolicMarkers': 'Metabolic tests:',
      'other': 'Other lab results:',
    });
    return '$_temp0';
  }

  @override
  String get nlgReportEmptySummary =>
      'No lab results were recorded in this report.';

  @override
  String get nlgReportUnknownOnlySummary =>
      'Reference ranges were missing, so range status could not be checked.';

  @override
  String nlgReportNormalWithUnknownSummary(int normalCount, int unknownCount) {
    String _temp0 = intl.Intl.pluralLogic(
      normalCount,
      locale: localeName,
      other: '$normalCount results are',
      one: '1 result is',
    );
    String _temp1 = intl.Intl.pluralLogic(
      unknownCount,
      locale: localeName,
      other: '$unknownCount lacked ranges',
      one: '1 lacked a range',
    );
    return '$_temp0 within range, while $_temp1.';
  }

  @override
  String nlgReportNonActionableOnlyWithNormalAndUnknown(
    int normalCount,
    int unknownCount,
    int noteCount,
  ) {
    String _temp0 = intl.Intl.pluralLogic(
      normalCount,
      locale: localeName,
      other: '$normalCount results are',
      one: '1 result is',
    );
    String _temp1 = intl.Intl.pluralLogic(
      unknownCount,
      locale: localeName,
      other: '$unknownCount lacked ranges',
      one: '1 lacked a range',
    );
    String _temp2 = intl.Intl.pluralLogic(
      noteCount,
      locale: localeName,
      other: 'non-urgent notes are',
      one: 'a non-urgent note is',
    );
    return '$_temp0 within range, $_temp1, and $_temp2 listed below.';
  }

  @override
  String nlgReportNonActionableOnlyWithUnknown(
    int unknownCount,
    int noteCount,
  ) {
    String _temp0 = intl.Intl.pluralLogic(
      unknownCount,
      locale: localeName,
      other: '$unknownCount results lacked ranges',
      one: '1 result lacked a range',
    );
    String _temp1 = intl.Intl.pluralLogic(
      noteCount,
      locale: localeName,
      other: 'non-urgent notes are',
      one: 'a non-urgent note is',
    );
    return '$_temp0; $_temp1 listed below.';
  }

  @override
  String nlgReportNonActionableOnlyWithNormal(int normalCount, int noteCount) {
    String _temp0 = intl.Intl.pluralLogic(
      normalCount,
      locale: localeName,
      other: 'All other $normalCount results are within range',
      one: 'The other result is within range',
    );
    String _temp1 = intl.Intl.pluralLogic(
      noteCount,
      locale: localeName,
      other: 'non-urgent notes are',
      one: 'a non-urgent note is',
    );
    return '$_temp0; $_temp1 listed below.';
  }

  @override
  String nlgReportNonActionableOnlySummary(int noteCount) {
    String _temp0 = intl.Intl.pluralLogic(
      noteCount,
      locale: localeName,
      other: 'non-urgent notes are',
      one: 'a non-urgent note is',
    );
    return 'No results needed action; $_temp0 listed below.';
  }

  @override
  String nlgReportNonActionableWithImprovedSummary(
    int noteCount,
    int improvedCount,
    int unknownCount,
  ) {
    String _temp0 = intl.Intl.pluralLogic(
      noteCount,
      locale: localeName,
      other: 'non-urgent notes are',
      one: 'a non-urgent note is',
    );
    String _temp1 = intl.Intl.pluralLogic(
      improvedCount,
      locale: localeName,
      other: 'Previously out-of-range results returned to normal.',
      one: 'A previously out-of-range result returned to normal.',
    );
    String _temp2 = intl.Intl.pluralLogic(
      unknownCount,
      locale: localeName,
      other: ' $unknownCount results lacked ranges.',
      one: ' 1 result lacked a range.',
      zero: '',
    );
    return 'No results needed action; $_temp0 listed below. $_temp1$_temp2';
  }

  @override
  String nlgReportUnknownWithImprovedNoNormal(int improvedCount) {
    String _temp0 = intl.Intl.pluralLogic(
      improvedCount,
      locale: localeName,
      other: 'Previously out-of-range results returned to normal.',
      one: 'A previously out-of-range result returned to normal.',
    );
    return 'Reference ranges were missing, so range status could not be checked. $_temp0';
  }

  @override
  String nlgReportUnknownWithImprovedSummary(
    int normalCount,
    int unknownCount,
    int improvedCount,
  ) {
    String _temp0 = intl.Intl.pluralLogic(
      normalCount,
      locale: localeName,
      other: '$normalCount results are',
      one: '1 result is',
    );
    String _temp1 = intl.Intl.pluralLogic(
      unknownCount,
      locale: localeName,
      other: '$unknownCount lacked ranges',
      one: '1 lacked a range',
    );
    String _temp2 = intl.Intl.pluralLogic(
      improvedCount,
      locale: localeName,
      other: 'Previously out-of-range results returned to normal.',
      one: 'A previously out-of-range result returned to normal.',
    );
    return '$_temp0 within range, while $_temp1. $_temp2';
  }

  @override
  String nlgReportCriticalSummary(
    String areas,
    String number,
    String direction,
    int extraCount,
  ) {
    String _temp0 = intl.Intl.selectLogic(number, {
      'many': 'are',
      'other': 'is',
    });
    String _temp1 = intl.Intl.selectLogic(direction, {
      'low': 'critically low',
      'high': 'critically high',
      'other': 'critically outside range',
    });
    String _temp2 = intl.Intl.pluralLogic(
      extraCount,
      locale: localeName,
      other: ', with other areas outside range below',
      one: ', with another area outside range below',
      zero: '',
    );
    return 'Urgent consultation needed — $areas $_temp0 $_temp1$_temp2.';
  }

  @override
  String nlgReportCriticalAreasMore(String areas) {
    return '$areas, and other areas';
  }

  @override
  String nlgReportOutsideSummary(String areas, String qualMode, String number) {
    String _temp0 = intl.Intl.selectLogic(number, {
      'many': 'were',
      'other': 'was',
    });
    String _temp1 = intl.Intl.selectLogic(number, {
      'many': 'are',
      'other': 'is',
    });
    String _temp2 = intl.Intl.selectLogic(qualMode, {
      'qual': '$_temp0 abnormal',
      'other': '$_temp1 outside range',
    });
    return '$areas $_temp2 — review with your doctor.';
  }

  @override
  String get nlgReportImprovedSummarySolo =>
      'A result that was previously outside range is back to normal.';

  @override
  String nlgReportImprovedSummaryMulti(int improvedCount, int totalCount) {
    String _temp0 = intl.Intl.pluralLogic(
      improvedCount,
      locale: localeName,
      other:
          'Previously out-of-range results are back to normal; all $totalCount results are in range.',
      one:
          'A result that was previously outside range is back to normal; all $totalCount results are in range.',
    );
    return '$_temp0';
  }

  @override
  String nlgReportNotableShiftSummarySingle(
    int totalCount,
    String metric,
    String edge,
  ) {
    String _temp0 = intl.Intl.pluralLogic(
      totalCount,
      locale: localeName,
      other: 'All $totalCount results are within range',
      one: 'Your result is within range',
    );
    String _temp1 = intl.Intl.selectLogic(edge, {
      'lower': 'lower',
      'other': 'upper',
    });
    return '$_temp0, though $metric shifted close to the $_temp1 limit.';
  }

  @override
  String nlgReportNotableShiftSummaryMulti(int totalCount, String metrics) {
    String _temp0 = intl.Intl.pluralLogic(
      totalCount,
      locale: localeName,
      other: 'All $totalCount results are within range',
      one: 'Your result is within range',
    );
    return '$_temp0, though $metrics shifted close to a range limit.';
  }

  @override
  String nlgReportNotableShiftSummaryMore(int totalCount, String metrics) {
    String _temp0 = intl.Intl.pluralLogic(
      totalCount,
      locale: localeName,
      other: 'All $totalCount results are within range',
      one: 'Your result is within range',
    );
    return '$_temp0, though $metrics, and other results shifted close to a range limit.';
  }

  @override
  String nlgReportAllNormalSummary(int totalCount, String prior) {
    String _temp0 = intl.Intl.selectLogic(prior, {
      'yes': 'remained',
      'other': 'are',
    });
    String _temp1 = intl.Intl.selectLogic(prior, {
      'yes': 'Your result remained within range.',
      'other': 'Your result is within range.',
    });
    String _temp2 = intl.Intl.pluralLogic(
      totalCount,
      locale: localeName,
      other: 'All $totalCount results $_temp0 within range.',
      one: '$_temp1',
    );
    return '$_temp2';
  }

  @override
  String get nlgReportNoFlagsBullet => 'No results were outside range.';

  @override
  String nlgReportNonActionableBullet(
    String reason,
    String metric,
    String number,
    String value,
    String rangeClause,
    String side,
  ) {
    String _temp0 = intl.Intl.selectLogic(number, {
      'many': 'are',
      'other': 'is',
    });
    String _temp1 = intl.Intl.selectLogic(number, {
      'many': 'are',
      'other': 'is',
    });
    String _temp2 = intl.Intl.selectLogic(number, {
      'many': 'are',
      'other': 'is',
    });
    String _temp3 = intl.Intl.selectLogic(side, {
      'low': 'below',
      'other': 'above',
    });
    String _temp4 = intl.Intl.selectLogic(reason, {
      'protectiveHighHdl':
          'Protective $metric $_temp0 above range at $value$rangeClause, generally favorable.',
      'lowCreatinine':
          '$metric $_temp1 below range at $value$rangeClause, often seen with lower muscle mass — typically non-urgent.',
      'other':
          '$metric $_temp2 slightly $_temp3 range at $value$rangeClause — typically non-urgent.',
    });
    return '$_temp4';
  }

  @override
  String nlgReportSingleCriticalQual(
    String subject,
    String value,
    String number,
    String prevClause,
  ) {
    String _temp0 = intl.Intl.selectLogic(number, {
      'many': 'were',
      'other': 'was',
    });
    return '$subject tested $value and $_temp0 flagged critical$prevClause.';
  }

  @override
  String nlgReportSingleCritical(
    String variant,
    String subject,
    String number,
    String value,
    String span,
    String rangeClause,
  ) {
    String _temp0 = intl.Intl.selectLogic(number, {
      'many': 'are',
      'other': 'is',
    });
    String _temp1 = intl.Intl.selectLogic(number, {
      'many': 'are',
      'other': 'is',
    });
    String _temp2 = intl.Intl.selectLogic(number, {
      'many': 'are',
      'other': 'is',
    });
    String _temp3 = intl.Intl.selectLogic(variant, {
      'worseningUp': '$subject rose critically high from $span$rangeClause.',
      'worseningDown':
          '$subject dropped critically low from $span$rangeClause.',
      'worseningHighDropped':
          '$subject dropped critically high from $span$rangeClause.',
      'worseningLowRose':
          '$subject rose critically low from $span$rangeClause.',
      'partialHigh':
          '$subject improved from $span, though still critically high$rangeClause.',
      'partialLow':
          '$subject improved from $span, though still critically low$rangeClause.',
      'high': '$subject $_temp0 critically high at $value$rangeClause.',
      'low': '$subject $_temp1 critically low at $value$rangeClause.',
      'other':
          '$subject $_temp2 critically outside range at $value$rangeClause.',
    });
    return '$_temp3';
  }

  @override
  String nlgReportSingleUrineQual(
    String variant,
    String value,
    String analyte,
    String prevClause,
  ) {
    String _temp0 = intl.Intl.selectLogic(variant, {
      'smallBlood': 'A small amount of blood was detected in urine$prevClause.',
      'qtySingle': '$value $analyte was detected in urine$prevClause.',
      'qtyPlural': '$value $analyte were detected in urine$prevClause.',
      'other': '$analyte tested $value in urine$prevClause.',
    });
    return '$_temp0';
  }

  @override
  String nlgReportSingleQual(
    String variant,
    String subject,
    String prevValue,
    String value,
  ) {
    String _temp0 = intl.Intl.selectLogic(variant, {
      'persistent': '$subject remained $value.',
      'changed': '$subject changed from $prevValue to $value.',
      'other': '$subject tested $value.',
    });
    return '$_temp0';
  }

  @override
  String nlgReportSingleNumeric(
    String variant,
    String subject,
    String number,
    String value,
    String span,
    String rangeClause,
  ) {
    String _temp0 = intl.Intl.selectLogic(number, {
      'many': 'are',
      'other': 'is',
    });
    String _temp1 = intl.Intl.selectLogic(number, {
      'many': 'are',
      'other': 'is',
    });
    String _temp2 = intl.Intl.selectLogic(number, {
      'many': 'are',
      'other': 'is',
    });
    String _temp3 = intl.Intl.selectLogic(variant, {
      'persistentHigh': '$subject stayed above range at $value$rangeClause.',
      'persistentLow': '$subject stayed below range at $value$rangeClause.',
      'worseningHighFurther':
          '$subject rose further above range from $span$rangeClause.',
      'worseningHigh': '$subject rose above range from $span$rangeClause.',
      'worseningLowFurther':
          '$subject fell further below range from $span$rangeClause.',
      'worseningLow': '$subject fell below range from $span$rangeClause.',
      'partialHigh':
          '$subject improved from $span, still above range$rangeClause.',
      'partialLow':
          '$subject improved from $span, still below range$rangeClause.',
      'high': '$subject $_temp0 above range at $value$rangeClause.',
      'low': '$subject $_temp1 below range at $value$rangeClause.',
      'other': '$subject $_temp2 outside range at $value$rangeClause.',
    });
    return '$_temp3';
  }

  @override
  String nlgReportBucketClause(
    String severity,
    String direction,
    String items,
    String number,
  ) {
    String _temp0 = intl.Intl.selectLogic(number, {
      'many': 'are',
      'other': 'is',
    });
    String _temp1 = intl.Intl.selectLogic(direction, {
      'high': 'high',
      'low': 'low',
      'other': 'abnormal',
    });
    String _temp2 = intl.Intl.selectLogic(number, {
      'many': 'were',
      'other': 'was',
    });
    String _temp3 = intl.Intl.selectLogic(number, {
      'many': 'are',
      'other': 'is',
    });
    String _temp4 = intl.Intl.selectLogic(number, {
      'many': 'are',
      'other': 'is',
    });
    String _temp5 = intl.Intl.selectLogic(direction, {
      'abnormal': '$items $_temp2 abnormal',
      'high': '$items $_temp3 high',
      'other': '$items $_temp4 low',
    });
    String _temp6 = intl.Intl.selectLogic(severity, {
      'critical': '$items $_temp0 critically $_temp1',
      'other': '$_temp5',
    });
    return '$_temp6';
  }

  @override
  String nlgReportUrineTestsSentence(String variant, String body) {
    String _temp0 = intl.Intl.selectLogic(variant, {
      'tested': 'Urine tests were $body.',
      'other': 'Urine tests $body.',
    });
    return '$_temp0';
  }

  @override
  String nlgReportClusterBullet(String lead, String body) {
    return '$lead $body.';
  }

  @override
  String nlgReportOverflowBullet(String severity, String items) {
    String _temp0 = intl.Intl.selectLogic(severity, {
      'critical': 'Also critically flagged: $items.',
      'other': 'Also outside range: $items.',
    });
    return '$_temp0';
  }

  @override
  String nlgReportImprovedBulletSolo(
    String variant,
    String subject,
    String span,
    String value,
  ) {
    String _temp0 = intl.Intl.selectLogic(variant, {
      'span': '$subject improved from $span, back in range.',
      'other': '$subject ($value) returned to normal.',
    });
    return '$_temp0';
  }

  @override
  String nlgReportImprovedBulletMulti(String items, int moreCount) {
    String _temp0 = intl.Intl.pluralLogic(
      moreCount,
      locale: localeName,
      other: ', and $moreCount more',
      zero: '',
    );
    return '$items$_temp0 returned to normal.';
  }

  @override
  String nlgReportNotableShiftBulletSolo(
    String variant,
    String subject,
    String span,
    String value,
    String rangeClause,
  ) {
    String _temp0 = intl.Intl.selectLogic(variant, {
      'span': '$subject stayed in range, shifting from $span$rangeClause.',
      'other': '$subject stayed in range at $value$rangeClause.',
    });
    return '$_temp0';
  }

  @override
  String nlgReportNotableShiftBulletMulti(String more, String items) {
    String _temp0 = intl.Intl.selectLogic(more, {
      'yes': 'In-range shifts near limits: $items, and others.',
      'other': 'In-range shifts near limits: $items.',
    });
    return '$_temp0';
  }

  @override
  String nlgReportAroundBullet(String groups) {
    return 'Around this test: $groups.';
  }

  @override
  String nlgAroundWindowTag(String windowKind, String rawWindow) {
    String _temp0 = intl.Intl.selectLogic(windowKind, {
      'prior7Days': 'prior 7 days',
      'prior30Days': 'prior 30 days',
      'within7Days': 'within 7 days',
      'within30Days': 'within 30 days',
      'nearest': 'nearest',
      'drawDay': 'draw day',
      'other': '$rawWindow',
    });
    return '$_temp0';
  }

  @override
  String nlgAroundMetricLabel(String metricKind, String rawLabel) {
    String _temp0 = intl.Intl.selectLogic(metricKind, {
      'sleep': 'sleep',
      'bloodPressure': 'blood pressure',
      'steps': 'steps',
      'restingHeartRate': 'resting heart rate',
      'heartRate': 'heart rate',
      'oxygenSaturation': 'oxygen saturation',
      'respiratoryRate': 'respiratory rate',
      'bloodGlucose': 'blood glucose',
      'exercise': 'exercise',
      'weight': 'weight',
      'cycleDay': 'cycle day',
      'other': '$rawLabel',
    });
    return '$_temp0';
  }

  @override
  String nlgVisitExtraSignalTail(String extras) {
    return ', alongside $extras';
  }

  @override
  String get nlgVisitExtraHba1cGap => 'an HbA1c–home glucose gap';

  @override
  String nlgVisitExtraHomeSummary(String kind) {
    String _temp0 = intl.Intl.selectLogic(kind, {
      'singleWeight': 'a notable weight change',
      'singleVital': 'a notable home vital change',
      'singleMeasurement': 'a notable home measurement change',
      'multiVitals': 'notable home vital changes',
      'multiMeasurements': 'notable home health changes',
      'other': 'notable home vital changes',
    });
    return '$_temp0';
  }

  @override
  String nlgVisitCriticalSummary(
    String areas,
    String hasOthers,
    String extraTail,
  ) {
    String _temp0 = intl.Intl.selectLogic(hasOthers, {
      'yes': ', plus other areas outside range',
      'other': '',
    });
    return 'Urgent review needed for $areas$_temp0$extraTail.';
  }

  @override
  String nlgVisitCriticalAreasMore(String areas) {
    return '$areas, and other critical areas';
  }

  @override
  String nlgVisitShiftsAndUnretestedSummary(
    String hasExtra,
    String shiftAreas,
    String unretAreas,
    String unretNumber,
    String extraTail,
  ) {
    String _temp0 = intl.Intl.selectLogic(unretNumber, {
      'many': 'need',
      'other': 'needs',
    });
    String _temp1 = intl.Intl.selectLogic(hasExtra, {
      'yes':
          '$shiftAreas, and other areas need review at this visit$extraTail.',
      'other':
          '$shiftAreas shifted outside range; earlier $unretAreas still $_temp0 follow-up$extraTail.',
    });
    return '$_temp1';
  }

  @override
  String nlgVisitShiftsOnlySummary(
    String hasExtra,
    String areas,
    String extraTail,
  ) {
    String _temp0 = intl.Intl.selectLogic(hasExtra, {
      'yes':
          '$areas, and other areas shifted outside range$extraTail — review at this visit.',
      'other': '$areas shifted outside range$extraTail — review at this visit.',
    });
    return '$_temp0';
  }

  @override
  String nlgVisitUnretestedOnlySummary(
    String hasExtra,
    String areas,
    String number,
    String extraTail,
  ) {
    String _temp0 = intl.Intl.selectLogic(number, {
      'many': 'were outside range and haven\'t been rechecked',
      'other': 'was outside range and hasn\'t been rechecked',
    });
    String _temp1 = intl.Intl.selectLogic(hasExtra, {
      'yes':
          'Earlier $areas, and other areas were outside range and haven\'t been rechecked$extraTail.',
      'other': 'Earlier $areas $_temp0$extraTail.',
    });
    return '$_temp1';
  }

  @override
  String get nlgVisitHba1cOnlySummary =>
      'Your HbA1c and home glucose averages differ — review at this visit.';

  @override
  String nlgVisitTrendsOnlySummary(String labState, String names) {
    String _temp0 = intl.Intl.selectLogic(labState, {
      'nonUrgent': 'Your labs needed no follow-up',
      'outsideNotDue': 'An out-of-range lab result needs no retest yet',
      'retestedLater':
          'An out-of-range lab result was retested after this period',
      'unranged': 'Some lab results have no range to compare with',
      'other': 'Your results stayed in range',
    });
    return '$_temp0, though $names shifted — worth watching.';
  }

  @override
  String nlgVisitHomesOnlySummary(String labState, String names) {
    String _temp0 = intl.Intl.selectLogic(labState, {
      'nonUrgent': 'Your labs needed no follow-up',
      'outsideNotDue': 'An out-of-range lab result needs no retest yet',
      'retestedLater':
          'An out-of-range lab result was retested after this period',
      'unranged': 'Some lab results have no range to compare with',
      'none': 'No lab results in this period',
      'other': 'Your labs stayed in range',
    });
    return '$_temp0, while $names shifted — worth talking about.';
  }

  @override
  String nlgVisitQuietSummary(String labState) {
    String _temp0 = intl.Intl.selectLogic(labState, {
      'nonUrgent': 'Your labs needed no follow-up since your last visit.',
      'outsideNotDue': 'An out-of-range lab result needs no retest yet.',
      'retestedLater':
          'An out-of-range lab result was retested after this period.',
      'unranged': 'Some lab results have no range to compare with.',
      'none': 'No lab changes in this period.',
      'other': 'Your lab results stayed steady since your last visit.',
    });
    return '$_temp0';
  }

  @override
  String nlgVisitSingleCriticalQual(
    String subject,
    String value,
    String number,
  ) {
    String _temp0 = intl.Intl.selectLogic(number, {
      'many': 'were',
      'other': 'was',
    });
    return '$subject tested $value and $_temp0 flagged critical — do I need urgent follow-up?';
  }

  @override
  String nlgVisitSingleCriticalUrine(String base, String prevClause) {
    return '$base and flagged critical$prevClause — do I need urgent follow-up?';
  }

  @override
  String nlgVisitSingleCriticalNumeric(
    String variant,
    String subject,
    String number,
    String value,
    String span,
  ) {
    String _temp0 = intl.Intl.selectLogic(number, {
      'many': 'are',
      'other': 'is',
    });
    String _temp1 = intl.Intl.selectLogic(number, {
      'many': 'are',
      'other': 'is',
    });
    String _temp2 = intl.Intl.selectLogic(number, {
      'many': 'are',
      'other': 'is',
    });
    String _temp3 = intl.Intl.selectLogic(variant, {
      'worseningUp0':
          '$subject rose critically high from $span — do I need urgent follow-up?',
      'worseningUp1':
          'How urgently should we act since $subject rose critically high from $span?',
      'worseningDown0':
          '$subject dropped critically low from $span — do I need urgent follow-up?',
      'worseningDown1':
          'How urgently should we act since $subject dropped critically low from $span?',
      'worseningHighDropped0':
          '$subject dropped critically high from $span — do I need urgent follow-up?',
      'worseningHighDropped1':
          'How urgently should we act since $subject dropped critically high from $span?',
      'worseningLowRose0':
          '$subject rose critically low from $span — do I need urgent follow-up?',
      'worseningLowRose1':
          'How urgently should we act since $subject rose critically low from $span?',
      'partialHigh':
          '$subject improved from $span, though still critically high — how urgently should we act?',
      'partialLow':
          '$subject improved from $span, though still critically low — how urgently should we act?',
      'high0':
          '$subject $_temp0 critically high at $value — do I need urgent follow-up?',
      'high1':
          'Do I need urgent follow-up for $subject at $value (critically high)?',
      'low0':
          '$subject $_temp1 critically low at $value — do I need urgent follow-up?',
      'low1':
          'Do I need urgent follow-up for $subject at $value (critically low)?',
      'other':
          '$subject $_temp2 critically outside range at $value — do I need urgent follow-up?',
    });
    return '$_temp3';
  }

  @override
  String nlgVisitSingleUrine(
    String slot,
    String capBase,
    String base,
    String prevClause,
  ) {
    String _temp0 = intl.Intl.selectLogic(slot, {
      's0': '$capBase$prevClause — should we check why?',
      's1': 'Could we check why $base$prevClause?',
      'other': 'Should we follow up because $base$prevClause?',
    });
    return '$_temp0';
  }

  @override
  String nlgVisitSingleQual(
    String variant,
    String subject,
    String prevValue,
    String value,
  ) {
    String _temp0 = intl.Intl.selectLogic(variant, {
      'persistent': '$subject remained $value — should we check why?',
      'changed':
          '$subject changed from $prevValue to $value — should we check why?',
      'other': 'Should we check why $subject tested $value?',
    });
    return '$_temp0';
  }

  @override
  String nlgVisitSingleShiftWorsening(
    String slot,
    String subject,
    String span,
  ) {
    String _temp0 = intl.Intl.selectLogic(slot, {
      'up0': '$subject rose $span — should we follow up?',
      'up1': 'Could we review $subject, which rose $span?',
      'up2': 'Should we check why $subject rose $span?',
      'up3Span': 'What might explain $subject rising $span?',
      'up3Compact': 'Why did $subject shift $span?',
      'down0': '$subject fell $span — should we follow up?',
      'down1': 'Could we review $subject, which fell $span?',
      'down2': 'Should we check why $subject fell $span?',
      'down3Span': 'What might explain $subject dropping $span?',
      'other': 'Why did $subject shift $span?',
    });
    return '$_temp0';
  }

  @override
  String nlgVisitSingleShiftPartial(
    String slot,
    String subject,
    String span,
    String number,
  ) {
    String _temp0 = intl.Intl.selectLogic(number, {
      'many': 'are',
      'other': 'is',
    });
    String _temp1 = intl.Intl.selectLogic(number, {
      'many': 'them',
      'other': 'it',
    });
    String _temp2 = intl.Intl.selectLogic(number, {
      'many': 'are',
      'other': 'is',
    });
    String _temp3 = intl.Intl.selectLogic(number, {
      'many': 'them',
      'other': 'it',
    });
    String _temp4 = intl.Intl.selectLogic(slot, {
      'high0':
          '$subject improved from $span, still high — should we follow up?',
      'high1':
          'Since $subject improved from $span but $_temp0 still high, should we keep checking $_temp1?',
      'low0': '$subject improved from $span, still low — should we follow up?',
      'other':
          'Since $subject improved from $span but $_temp2 still low, should we keep checking $_temp3?',
    });
    return '$_temp4';
  }

  @override
  String nlgVisitSingleShiftDefault(
    String variant,
    String subject,
    String number,
    String side,
    String value,
  ) {
    String _temp0 = intl.Intl.selectLogic(side, {
      'above': 'above',
      'below': 'below',
      'other': 'outside',
    });
    String _temp1 = intl.Intl.selectLogic(number, {
      'many': 'are',
      'other': 'is',
    });
    String _temp2 = intl.Intl.selectLogic(side, {
      'above': 'above',
      'below': 'below',
      'other': 'outside',
    });
    String _temp3 = intl.Intl.selectLogic(number, {
      'many': 'are',
      'other': 'is',
    });
    String _temp4 = intl.Intl.selectLogic(side, {
      'above': 'above',
      'below': 'below',
      'other': 'outside',
    });
    String _temp5 = intl.Intl.selectLogic(variant, {
      'persistent':
          '$subject stayed $_temp0 range at $value — should we follow up?',
      's0': 'Could we check why $subject $_temp1 $_temp2 range at $value?',
      'other':
          '$subject $_temp3 $_temp4 range at $value — should we follow up?',
    });
    return '$_temp5';
  }

  @override
  String nlgVisitMultiQuestion(String variant, String capBody, String body) {
    String _temp0 = intl.Intl.selectLogic(variant, {
      'critical': '$capBody — do I need urgent follow-up?',
      's1': 'Could we review why $body?',
      's2': '$capBody — should we look into that?',
      's3': 'Should we check why $body?',
      'tail0': '$capBody — should we follow up?',
      'tail1': '$capBody — should we look into that?',
      'other': '$capBody — should we talk about that?',
    });
    return '$_temp0';
  }

  @override
  String nlgVisitSingleUnretestedCritical(
    String slot,
    String subject,
    String clause,
    String dateClause,
    String number,
  ) {
    String _temp0 = intl.Intl.selectLogic(number, {
      'many': 'them',
      'other': 'it',
    });
    String _temp1 = intl.Intl.selectLogic(number, {
      'many': 'they',
      'other': 'it',
    });
    String _temp2 = intl.Intl.selectLogic(slot, {
      's0':
          '$subject $clause$dateClause — should we recheck $_temp0 right away?',
      'other':
          'Do we need to repeat $subject right away since $_temp1 $clause$dateClause?',
    });
    return '$_temp2';
  }

  @override
  String nlgVisitSingleUnretestedQual(
    String subject,
    String value,
    String number,
  ) {
    String _temp0 = intl.Intl.selectLogic(number, {
      'many': 'them',
      'other': 'it',
    });
    return '$subject tested $value — should we recheck $_temp0?';
  }

  @override
  String nlgVisitSingleUnretestedNumeric(
    String slot,
    String side,
    String metric,
    String value,
    String subject,
    String number,
  ) {
    String _temp0 = intl.Intl.selectLogic(side, {
      'high': 'high',
      'low': 'low',
      'other': 'abnormal',
    });
    String _temp1 = intl.Intl.selectLogic(side, {
      'high': 'high',
      'low': 'low',
      'other': 'abnormal',
    });
    String _temp2 = intl.Intl.selectLogic(number, {
      'many': 'were',
      'other': 'was',
    });
    String _temp3 = intl.Intl.selectLogic(side, {
      'high': 'high at $value',
      'low': 'low at $value',
      'other': 'outside range at $value',
    });
    String _temp4 = intl.Intl.selectLogic(slot, {
      's0': 'Should we recheck my $_temp0 $metric ($value)?',
      's0Compact': 'Should we recheck my $_temp1 $metric?',
      'otherCompact': 'Could we repeat $subject?',
      'other': 'Could we repeat $subject, which $_temp2 $_temp3?',
    });
    return '$_temp4';
  }

  @override
  String nlgVisitMultiUnretested(
    String variant,
    String capItems,
    String items,
  ) {
    String _temp0 = intl.Intl.selectLogic(variant, {
      'critical':
          '$capItems were critically flagged — should we recheck them right away?',
      's0': 'Should we recheck $items?',
      'other': 'Could we repeat $items?',
    });
    return '$_temp0';
  }

  @override
  String nlgVisitOverflowQuestion(String severity, String items) {
    String _temp0 = intl.Intl.selectLogic(severity, {
      'critical': 'Do we also need to urgently check $items?',
      'other': 'Could we also check $items?',
    });
    return '$_temp0';
  }

  @override
  String nlgVisitHba1cQuestion(
    String variant,
    String pct,
    String eag,
    String home,
    String unit,
    int windowDays,
  ) {
    String _temp0 = intl.Intl.selectLogic(variant, {
      'full':
          'My HbA1c of $pct% points to an average glucose around $eag $unit, while my $windowDays-day home average is $home $unit — why might they differ?',
      'other':
          'My HbA1c of $pct% and $windowDays-day home glucose average of $home $unit differ — why might that be?',
    });
    return '$_temp0';
  }

  @override
  String nlgVisitTrendQuestionSingle(
    String slot,
    String clause,
    String metric,
    String relClause,
  ) {
    String _temp0 = intl.Intl.selectLogic(slot, {
      's0': 'My $clause — is that trend worth watching?',
      'other': 'Could we talk about my $metric, which $relClause?',
    });
    return '$_temp0';
  }

  @override
  String nlgVisitTrendQuestionSameDir(String items, String direction) {
    String _temp0 = intl.Intl.selectLogic(direction, {
      'up': 'trended up',
      'down': 'trended down',
      'other': 'shifted',
    });
    return 'My $items $_temp0 while still in range — is either trend worth watching?';
  }

  @override
  String nlgVisitTrendQuestionMixed(String variant, String items) {
    String _temp0 = intl.Intl.selectLogic(variant, {
      'full': 'While still in range, $items — should we keep an eye on either?',
      'other': 'While still in range, my $items — should we watch either?',
    });
    return '$_temp0';
  }

  @override
  String nlgVisitHomeQuestionSingle(
    String variant,
    String capClause,
    String metric,
    String verb,
    String spanClause,
  ) {
    String _temp0 = intl.Intl.selectLogic(variant, {
      'benign': '$capClause — does that look good?',
      's0': '$capClause — should we talk about that?',
      's1': 'Could we talk about my $metric, which $verb$spanClause?',
      'other': '$capClause — is that worth discussing?',
    });
    return '$_temp0';
  }

  @override
  String nlgVisitHomeQuestionMulti(String slot, String capBody, String body) {
    String _temp0 = intl.Intl.selectLogic(slot, {
      's0': '$capBody — should we talk about those?',
      'other': 'Could we talk about why $body?',
    });
    return '$_temp0';
  }

  @override
  String nlgVisitBetweenVisitsQuestion(
    String variant,
    String items,
    String capItems,
    int count,
  ) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'do',
      one: 'does',
    );
    String _temp1 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'do those',
      one: 'does that',
    );
    String _temp2 = intl.Intl.selectLogic(variant, {
      'compact': 'Between visits, how $_temp0 $items look?',
      'other': '$capItems between visits — $_temp1 look on track?',
    });
    return '$_temp2';
  }

  @override
  String nlgVisitGapQuestion(
    String variant,
    String metric,
    String lastDate,
    String number,
  ) {
    String _temp0 = intl.Intl.selectLogic(number, {
      'many': 'them',
      'other': 'it',
    });
    String _temp1 = intl.Intl.selectLogic(number, {
      'many': 'them',
      'other': 'it',
    });
    String _temp2 = intl.Intl.selectLogic(variant, {
      'withDate':
          'I haven\'t logged my $metric since $lastDate — should I start tracking $_temp0 again?',
      'other':
          'I haven\'t logged my $metric recently — should I start tracking $_temp1 again?',
    });
    return '$_temp2';
  }

  @override
  String get nlgVisitRoutineQuestion =>
      'Are there any routine checks to keep in mind before the next visit?';

  @override
  String pdfFooterGeneratedBy(String appName) {
    return 'Generated by $appName. Verify clinical decisions against original lab reports.';
  }

  @override
  String pdfFooterPageOfTotal(int page, int total) {
    return 'Page $page of $total';
  }

  @override
  String pdfReportRunningHeader(String modeUpper) {
    return 'PHR | $modeUpper';
  }

  @override
  String get pdfReportEyebrow => 'PHR HEALTH SUMMARY';

  @override
  String pdfReportPeriodLine(String range) {
    return 'Period: $range';
  }

  @override
  String pdfReportUnitsLine(String units) {
    return 'Units: $units';
  }

  @override
  String pdfReportGeneratedLine(String date) {
    return 'Generated: $date';
  }

  @override
  String get pdfReportStatMetrics => 'Metrics';

  @override
  String get pdfReportStatOutOfRange => 'Out of Range';

  @override
  String get pdfReportStatOutOfRangeLatest => 'Out of Range (Latest)';

  @override
  String pdfReportStatTotalReadingsInPeriod(int count) {
    return '$count total readings in period';
  }

  @override
  String get pdfReportStatReadingsInPeriod => 'Readings in Period';

  @override
  String get pdfReportStatLatestReadings => 'Latest Readings';

  @override
  String get pdfReportStatDataSources => 'Data Sources';

  @override
  String pdfReportCalloutHeader(int count) {
    return 'OUT OF RANGE ($count)';
  }

  @override
  String get pdfReportOutOfRangeHeading => 'OUT OF RANGE';

  @override
  String get pdfReportSourcesHeader => 'DATA SOURCES';

  @override
  String get pdfReportColSource => 'Source';

  @override
  String get pdfReportColType => 'Type';

  @override
  String get pdfReportColReadings => 'Readings';

  @override
  String get pdfReportColDateCoverage => 'Date Coverage';

  @override
  String get pdfReportColMetric => 'Metric';

  @override
  String get pdfReportColLatestValue => 'Latest Value';

  @override
  String get pdfReportColReference => 'Reference';

  @override
  String get pdfReportColStatus => 'Status';

  @override
  String get pdfReportColDate => 'Date';

  @override
  String get pdfReportColValue => 'Value';

  @override
  String get pdfReportEmptyTitle => 'No matching results found';

  @override
  String pdfReportEmptyBody(String range, String profileName) {
    return 'No results matched the selected period ($range), sources, or metrics for $profileName.';
  }

  @override
  String pdfReportConvertedTo(String unit) {
    return 'Converted to $unit';
  }

  @override
  String pdfReportShowingLatestReadings(int shown, int total) {
    return 'Showing latest $shown of $total readings:';
  }

  @override
  String pdfReportOrigPrefix(String value) {
    return 'Orig: $value';
  }

  @override
  String get pdfReportStatLatest => 'Latest';

  @override
  String get pdfReportStatMin => 'Min';

  @override
  String get pdfReportStatMax => 'Max';

  @override
  String get pdfReportStatAvg => 'Avg';

  @override
  String get pdfReportStatVsPrev => 'Vs. Prev';

  @override
  String get pdfReportLegendNormalRange => 'Normal range';

  @override
  String get pdfReportLegendNormal => 'Normal';

  @override
  String get pdfReportLegendOutOfRange => 'Out of range';

  @override
  String get pdfReportStatusCritHigh => 'Crit High';

  @override
  String get pdfReportStatusCritLow => 'Crit Low';

  @override
  String get pdfReportStatusHigh => 'High';

  @override
  String get pdfReportStatusLow => 'Low';

  @override
  String get pdfReportStatusAbnormal => 'Abnormal';

  @override
  String get pdfReportStatusNormal => 'Normal';

  @override
  String get pdfReportStatusFlagged => 'Flagged';

  @override
  String pdfReportDobLabel(String dob) {
    return 'DOB: $dob';
  }

  @override
  String pdfReportDobWithAgeLabel(String dob, int age) {
    return 'DOB: $dob (${age}y)';
  }

  @override
  String pdfReportDocTitle(String appName, String mode, String profileName) {
    return '$appName $mode - $profileName';
  }

  @override
  String pdfReportGeneratedSuccess(int pages, String mode) {
    return 'Generated $pages-page $mode PDF.';
  }

  @override
  String pdfReportSavedTo(String path) {
    return 'Saved PDF to $path.';
  }

  @override
  String get pdfReportSaveCancelled => 'Save cancelled.';

  @override
  String pdfReportSharedSheet(String fileName) {
    return 'Opened share sheet for $fileName.';
  }

  @override
  String get pdfReportShareCancelled => 'Share cancelled.';

  @override
  String visitPdfDocTitle(String appName, String profileName) {
    return '$appName visit preparation - $profileName';
  }

  @override
  String get visitPdfEyebrow => 'PHR VISIT PREPARATION';

  @override
  String visitPdfVisitDateLine(String date) {
    return 'Visit date: $date';
  }

  @override
  String visitPdfCoveringLine(String start, String end) {
    return 'Covering: $start - $end';
  }

  @override
  String get visitPdfSectionNewResults => 'New results outside range';

  @override
  String get visitPdfColTest => 'Test';

  @override
  String get visitPdfColResult => 'Result';

  @override
  String get visitPdfColRange => 'Range';

  @override
  String get visitPdfColPrevious => 'Previous';

  @override
  String get visitPdfColLatest => 'Latest';

  @override
  String get visitPdfColAverage => 'Average';

  @override
  String get visitPdfColMin => 'Min';

  @override
  String get visitPdfColMax => 'Max';

  @override
  String get visitPdfColDays => 'Days';

  @override
  String get visitPdfStatusNoRange => 'No range';

  @override
  String get visitPdfStatusCritHigh => 'Critical high';

  @override
  String get visitPdfStatusCritLow => 'Critical low';

  @override
  String visitPdfGapText(String metric, String date) {
    return 'No $metric readings since $date';
  }

  @override
  String get visitPrepSavedOutcome => 'Visit saved.';

  @override
  String get visitPrepSaveError => 'Unable to save this visit. Try again.';

  @override
  String get visitPrepShareUnavailable =>
      'Saving and sharing PDFs is unavailable on this device.';

  @override
  String get visitPrepCreatePdfError => 'Unable to create the PDF. Try again.';

  @override
  String get visitPrepPdfExportCancelled =>
      'Visit saved. PDF export cancelled.';

  @override
  String get visitPrepPdfExported => 'Visit saved and PDF exported.';

  @override
  String visitPrepPdfExportFailed(String error) {
    return 'Visit saved, but the PDF could not be exported: $error';
  }

  @override
  String visitPrepPdfShareFailed(String error) {
    return 'Visit saved, but the PDF could not be shared: $error';
  }

  @override
  String get visitPrepPdfShareSubject => 'Visit preparation';

  @override
  String failureAppLockPinLength(int length) {
    return 'PIN must be $length digits.';
  }

  @override
  String get failureAppLockPinSameAsCurrent =>
      'New PIN must be different from current PIN.';

  @override
  String get failureAppLockNotEnabled => 'App lock is not enabled.';

  @override
  String get failureAppLockUnavailable => 'App lock is unavailable.';

  @override
  String get failureAppLockCredentialsNotFound =>
      'PIN credentials could not be found.';

  @override
  String get failureAppLockIncorrectPin => 'Incorrect PIN.';

  @override
  String failureAppLockTooManyAttempts(int seconds) {
    return 'Too many failed attempts. Try again in ${seconds}s.';
  }

  @override
  String get failureAppLockBiometricsNotEnabled =>
      'Biometric unlock is not enabled.';

  @override
  String get failureAppLockBiometricsUnavailable =>
      'Biometric unlock is unavailable on this device.';

  @override
  String get failureAppLockBiometricsCancelled => 'Biometric unlock cancelled.';

  @override
  String get failureAppLockBiometricsFailed =>
      'Biometric authentication failed.';

  @override
  String get failureAppLockEnablePinFirst => 'Enable PIN lock first.';

  @override
  String get failureAutoBackupUnavailable =>
      'Automatic backup is not available.';

  @override
  String get failureAutoBackupWriteFailed => 'Backup write failed.';

  @override
  String get failureAutoBackupNoneToOpen => 'There is no backup to open.';

  @override
  String get failureAutoBackupRestoreInProgress =>
      'Another restore is already running.';

  @override
  String get failureAutoBackupRestoreFailed => 'Restore failed.';

  @override
  String get failureBackupFileTooSmall =>
      'Backup file is incomplete or too small.';

  @override
  String failureBackupUnsupportedVersion(String version) {
    return 'Unsupported backup format version: $version.';
  }

  @override
  String get failureBackupUnsupportedEncryption =>
      'Backup uses unsupported encryption parameters.';

  @override
  String get failureBackupInvalidKeyParams =>
      'Backup header contains invalid key parameters.';

  @override
  String get failureBackupPassphraseEmpty =>
      'Backup passphrase cannot be empty.';

  @override
  String get failureBackupPassphraseRequiredToRestore =>
      'Enter the backup passphrase to restore.';

  @override
  String get failureBackupWrongPassphraseOrCorrupted =>
      'Incorrect passphrase or corrupted backup file.';

  @override
  String get failureBackupUnexpectedStructure =>
      'Backup payload has unexpected structure.';

  @override
  String get failureBackupMissingFhirBundle =>
      'Backup payload is missing FHIR Bundle.';

  @override
  String get failureBackupMalformedAttachment =>
      'Backup contains malformed attachment entry.';

  @override
  String failureBackupRestoreFailed(String error) {
    return 'Restoring the backup failed: $error';
  }

  @override
  String get failureFhirExpectedJsonObject =>
      'Expected a JSON object for FHIR Bundle.';

  @override
  String get failureProfileNotFound => 'Profile not found.';

  @override
  String get failureProfileNameRequired => 'Profile name is required.';

  @override
  String get failureProfileDobInvalidFormat =>
      'Date of birth must be in YYYY-MM-DD format.';

  @override
  String get failureProfileDobInvalidDate =>
      'Date of birth is not a valid calendar date.';

  @override
  String get failureProfileDobInFuture =>
      'Date of birth cannot be in the future.';

  @override
  String get failureReportNotFound => 'Report not found.';

  @override
  String get failureReportDoesNotExist => 'The report does not exist.';

  @override
  String get failurePdfNotRetained =>
      'Original PDF was not retained for this report.';

  @override
  String get failurePdfViewerUnavailable =>
      'PDF viewer is unavailable in this configuration.';

  @override
  String get failurePdfRetentionUnavailable =>
      'PDF retention settings unavailable.';

  @override
  String get failureImportActiveProfileRequired =>
      'Active profile is required before saving.';

  @override
  String get failureImportReportTitleRequired =>
      'Please enter a report title before saving.';

  @override
  String get failureImportReportDateRequired => 'Pick a report date to save.';

  @override
  String get failureImportAtLeastOneResult =>
      'Add at least one test result before saving.';

  @override
  String get failureImportTestNameRequired =>
      'Every test result must have a name.';

  @override
  String get failureImportNoPdfForPreview => 'No PDF loaded for preview.';

  @override
  String get failureImportNoReportReady =>
      'No extracted report is ready to save.';

  @override
  String get failurePdfInvalidHeader =>
      'File is empty or does not have a valid PDF header.';

  @override
  String get failurePdfZeroPages => 'PDF document contains zero pages.';

  @override
  String failurePdfRenderPageFailed(int page) {
    return 'Failed to render PDF page $page.';
  }

  @override
  String get failurePdfEmptyDocument =>
      'Cannot extract report from empty PDF document.';

  @override
  String get failurePdfNoReadableLines =>
      'No readable text lines found in PDF document.';

  @override
  String get failureOcrUnsupportedPlatform =>
      'ML Kit OCR is only supported on Android and iOS.';

  @override
  String get failureOcrUnavailableBuild =>
      'This build does not include text recognition.';

  @override
  String get failureQrChunkSizeInvalid => 'QR chunk size must be positive.';

  @override
  String failureQrMissingFrame(int frame) {
    return 'Missing frame $frame during assembly.';
  }

  @override
  String get failureQrPayloadNotBundle =>
      'Decoded transfer payload is not a FHIR Bundle.';

  @override
  String get failureHealthPermissionNotGranted =>
      'Permission has not been granted.';

  @override
  String get failureHealthCheckpointExpired => 'Sync checkpoint kept expiring.';

  @override
  String get failureFileSaveFailed => 'Failed to save file.';

  @override
  String get failureFileOpenFailed => 'Failed to open file.';

  @override
  String get failureFileUnreadableBytes =>
      'Selected file did not return readable bytes.';

  @override
  String get failurePdfShareFailed => 'Failed to share PDF.';

  @override
  String failurePdfGenerateFailed(String error) {
    return 'Failed to generate PDF report: $error';
  }

  @override
  String failureVisitPdfGenerateFailed(String error) {
    return 'Failed to generate the visit PDF: $error';
  }

  @override
  String get failureVisitSaveFailed => 'Failed to save the visit.';

  @override
  String get failureVisitListFailed => 'Failed to read saved visits.';

  @override
  String get failureVisitLoadLastFailed => 'Failed to read the last visit.';
}
