import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show GlobalMaterialLocalizations;
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegates.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        ...GlobalMaterialLocalizations.delegates,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[Locale('en')];

  /// Application title shown by the operating system.
  ///
  /// In en, this message translates to:
  /// **'WellStrand'**
  String get appTitle;

  /// No description provided for @commonCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get commonCancel;

  /// No description provided for @commonClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get commonClose;

  /// No description provided for @commonContinue.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get commonContinue;

  /// No description provided for @commonDiscard.
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get commonDiscard;

  /// No description provided for @commonDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get commonDone;

  /// No description provided for @commonDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get commonDelete;

  /// No description provided for @commonEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get commonEdit;

  /// No description provided for @commonNotNow.
  ///
  /// In en, this message translates to:
  /// **'Not now'**
  String get commonNotNow;

  /// No description provided for @commonOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get commonOff;

  /// No description provided for @commonOn.
  ///
  /// In en, this message translates to:
  /// **'On'**
  String get commonOn;

  /// No description provided for @commonRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get commonRemove;

  /// No description provided for @commonReset.
  ///
  /// In en, this message translates to:
  /// **'Reset'**
  String get commonReset;

  /// No description provided for @commonRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get commonRetry;

  /// No description provided for @commonSaveChanges.
  ///
  /// In en, this message translates to:
  /// **'Save Changes'**
  String get commonSaveChanges;

  /// No description provided for @commonSwitch.
  ///
  /// In en, this message translates to:
  /// **'Switch'**
  String get commonSwitch;

  /// No description provided for @commonImportPdf.
  ///
  /// In en, this message translates to:
  /// **'Import PDF'**
  String get commonImportPdf;

  /// No description provided for @statusNormal.
  ///
  /// In en, this message translates to:
  /// **'Normal'**
  String get statusNormal;

  /// No description provided for @statusReview.
  ///
  /// In en, this message translates to:
  /// **'Review'**
  String get statusReview;

  /// No description provided for @statusVeryHigh.
  ///
  /// In en, this message translates to:
  /// **'Very High'**
  String get statusVeryHigh;

  /// No description provided for @statusHigh.
  ///
  /// In en, this message translates to:
  /// **'High'**
  String get statusHigh;

  /// No description provided for @statusVeryLow.
  ///
  /// In en, this message translates to:
  /// **'Very Low'**
  String get statusVeryLow;

  /// No description provided for @statusLow.
  ///
  /// In en, this message translates to:
  /// **'Low'**
  String get statusLow;

  /// No description provided for @statusOutOfRange.
  ///
  /// In en, this message translates to:
  /// **'Out of Range'**
  String get statusOutOfRange;

  /// No description provided for @statusRecorded.
  ///
  /// In en, this message translates to:
  /// **'Recorded'**
  String get statusRecorded;

  /// No description provided for @pdfPreviewPreviousPageTooltip.
  ///
  /// In en, this message translates to:
  /// **'Previous page'**
  String get pdfPreviewPreviousPageTooltip;

  /// No description provided for @pdfPreviewNextPageTooltip.
  ///
  /// In en, this message translates to:
  /// **'Next page'**
  String get pdfPreviewNextPageTooltip;

  /// No description provided for @pdfPreviewPageOfTotal.
  ///
  /// In en, this message translates to:
  /// **'Page {currentPage} of {pageCount}'**
  String pdfPreviewPageOfTotal(int currentPage, int pageCount);

  /// No description provided for @pdfPreviewUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Page preview unavailable.'**
  String get pdfPreviewUnavailable;

  /// No description provided for @shellNavOverview.
  ///
  /// In en, this message translates to:
  /// **'Overview'**
  String get shellNavOverview;

  /// No description provided for @shellNavRecords.
  ///
  /// In en, this message translates to:
  /// **'Records'**
  String get shellNavRecords;

  /// No description provided for @shellNavTrends.
  ///
  /// In en, this message translates to:
  /// **'Trends'**
  String get shellNavTrends;

  /// No description provided for @shellNavSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get shellNavSettings;

  /// No description provided for @shellCollapseNavigationTooltip.
  ///
  /// In en, this message translates to:
  /// **'Collapse navigation'**
  String get shellCollapseNavigationTooltip;

  /// No description provided for @shellExpandNavigationTooltip.
  ///
  /// In en, this message translates to:
  /// **'Expand navigation'**
  String get shellExpandNavigationTooltip;

  /// No description provided for @shellResumeImportTitle.
  ///
  /// In en, this message translates to:
  /// **'Unfinished lab import'**
  String get shellResumeImportTitle;

  /// No description provided for @shellResumeImportDefaultReport.
  ///
  /// In en, this message translates to:
  /// **'Lab report'**
  String get shellResumeImportDefaultReport;

  /// No description provided for @shellResumeImportBody.
  ///
  /// In en, this message translates to:
  /// **'You have an unfinished review for \"{reportLabel}\" ({count} {count, plural, =1{result} other{results}}). Would you like to continue reviewing or discard it?'**
  String shellResumeImportBody(String reportLabel, int count);

  /// No description provided for @shellResumeImportBodyForProfile.
  ///
  /// In en, this message translates to:
  /// **'You have an unfinished review for \"{reportLabel}\" ({count} {count, plural, =1{result} other{results}}) for {profileName}. Would you like to continue reviewing or discard it?'**
  String shellResumeImportBodyForProfile(
    String reportLabel,
    int count,
    String profileName,
  );

  /// No description provided for @shellResumeImportSavedMatchesNote.
  ///
  /// In en, this message translates to:
  /// **'Any test name matches you chose stay saved if you discard.'**
  String get shellResumeImportSavedMatchesNote;

  /// No description provided for @importSavedTemplateLearned.
  ///
  /// In en, this message translates to:
  /// **'Saved {reportTitle} · Lab format remembered'**
  String importSavedTemplateLearned(String reportTitle);

  /// No description provided for @importSavedWithCount.
  ///
  /// In en, this message translates to:
  /// **'Saved {reportTitle} ({count, plural, =1{1 result} other{{count} results}})'**
  String importSavedWithCount(String reportTitle, int count);

  /// No description provided for @importDiscardTitle.
  ///
  /// In en, this message translates to:
  /// **'Discard Import?'**
  String get importDiscardTitle;

  /// No description provided for @importDiscardBodySavedMatches.
  ///
  /// In en, this message translates to:
  /// **'Any extracted results and edits will be discarded. The test name matches you chose stay saved.'**
  String get importDiscardBodySavedMatches;

  /// No description provided for @importDiscardBodyNothingSaved.
  ///
  /// In en, this message translates to:
  /// **'Any extracted results and edits will be discarded. Nothing has been saved.'**
  String get importDiscardBodyNothingSaved;

  /// No description provided for @importKeepEditing.
  ///
  /// In en, this message translates to:
  /// **'Keep Editing'**
  String get importKeepEditing;

  /// No description provided for @cloudBackupTargetIcloud.
  ///
  /// In en, this message translates to:
  /// **'iCloud'**
  String get cloudBackupTargetIcloud;

  /// No description provided for @cloudBackupTargetGoogle.
  ///
  /// In en, this message translates to:
  /// **'your Google account'**
  String get cloudBackupTargetGoogle;

  /// No description provided for @cloudBackupPromptTitle.
  ///
  /// In en, this message translates to:
  /// **'Back up your records to {target}?'**
  String cloudBackupPromptTitle(String target);

  /// No description provided for @cloudBackupSetPassphrase.
  ///
  /// In en, this message translates to:
  /// **'Set passphrase'**
  String get cloudBackupSetPassphrase;

  /// No description provided for @routeSelectProfileImport.
  ///
  /// In en, this message translates to:
  /// **'Select a profile before importing a lab report.'**
  String get routeSelectProfileImport;

  /// No description provided for @routeLoadProfilesError.
  ///
  /// In en, this message translates to:
  /// **'Unable to load profiles: {error}'**
  String routeLoadProfilesError(String error);

  /// No description provided for @routeSelectReportPlaceholder.
  ///
  /// In en, this message translates to:
  /// **'Select a report to view results'**
  String get routeSelectReportPlaceholder;

  /// No description provided for @routeReportDetailTitle.
  ///
  /// In en, this message translates to:
  /// **'Report Detail'**
  String get routeReportDetailTitle;

  /// No description provided for @routeSelectProfileReportDetail.
  ///
  /// In en, this message translates to:
  /// **'Select a profile to view report details.'**
  String get routeSelectProfileReportDetail;

  /// No description provided for @routeVisitPrepTitle.
  ///
  /// In en, this message translates to:
  /// **'Prepare for a visit'**
  String get routeVisitPrepTitle;

  /// No description provided for @routeSelectProfileVisitPrep.
  ///
  /// In en, this message translates to:
  /// **'Select a profile to prepare a visit.'**
  String get routeSelectProfileVisitPrep;

  /// No description provided for @routeSelectMetricPlaceholder.
  ///
  /// In en, this message translates to:
  /// **'Select a metric to inspect its trend'**
  String get routeSelectMetricPlaceholder;

  /// No description provided for @routeMetricTrendTitle.
  ///
  /// In en, this message translates to:
  /// **'Metric Trend'**
  String get routeMetricTrendTitle;

  /// No description provided for @routeSelectProfileMetricTrend.
  ///
  /// In en, this message translates to:
  /// **'Select a profile to view metric trends.'**
  String get routeSelectProfileMetricTrend;

  /// No description provided for @routeLoincDialogTitle.
  ///
  /// In en, this message translates to:
  /// **'LOINC'**
  String get routeLoincDialogTitle;

  /// No description provided for @routeHealthSyncTitle.
  ///
  /// In en, this message translates to:
  /// **'Health Sync'**
  String get routeHealthSyncTitle;

  /// No description provided for @routeSelectProfileHealthSync.
  ///
  /// In en, this message translates to:
  /// **'Select a profile before syncing health data.'**
  String get routeSelectProfileHealthSync;

  /// No description provided for @routeQrTransferTitle.
  ///
  /// In en, this message translates to:
  /// **'Dynamic QR Transfer'**
  String get routeQrTransferTitle;

  /// No description provided for @routeSelectProfileQr.
  ///
  /// In en, this message translates to:
  /// **'Select a profile before sharing via QR.'**
  String get routeSelectProfileQr;

  /// No description provided for @routeDoctorSummaryPdfTitle.
  ///
  /// In en, this message translates to:
  /// **'Doctor Summary PDF'**
  String get routeDoctorSummaryPdfTitle;

  /// No description provided for @routeSelectProfilePdf.
  ///
  /// In en, this message translates to:
  /// **'Select a profile before generating a PDF report.'**
  String get routeSelectProfilePdf;

  /// No description provided for @settingsNotSetUp.
  ///
  /// In en, this message translates to:
  /// **'Not set up'**
  String get settingsNotSetUp;

  /// No description provided for @settingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsTitle;

  /// No description provided for @settingsSectionFamily.
  ///
  /// In en, this message translates to:
  /// **'Family'**
  String get settingsSectionFamily;

  /// No description provided for @settingsManageProfilesTitle.
  ///
  /// In en, this message translates to:
  /// **'Manage Profiles'**
  String get settingsManageProfilesTitle;

  /// No description provided for @settingsManageProfilesSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Add, edit, switch, or remove family profiles'**
  String get settingsManageProfilesSubtitle;

  /// No description provided for @settingsProfileCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 profile} other{{count} profiles}}'**
  String settingsProfileCount(int count);

  /// No description provided for @settingsSectionAutoBackup.
  ///
  /// In en, this message translates to:
  /// **'Automatic Backup'**
  String get settingsSectionAutoBackup;

  /// No description provided for @settingsCloudBackupTitle.
  ///
  /// In en, this message translates to:
  /// **'Cloud Backup'**
  String get settingsCloudBackupTitle;

  /// No description provided for @settingsCloudBackupSubtitleIos.
  ///
  /// In en, this message translates to:
  /// **'Automatic backup to iCloud'**
  String get settingsCloudBackupSubtitleIos;

  /// No description provided for @settingsCloudBackupSubtitleAndroid.
  ///
  /// In en, this message translates to:
  /// **'Automatic backup to your Google account'**
  String get settingsCloudBackupSubtitleAndroid;

  /// No description provided for @settingsSectionLabImport.
  ///
  /// In en, this message translates to:
  /// **'Lab Import'**
  String get settingsSectionLabImport;

  /// No description provided for @settingsLearnedTemplatesTitle.
  ///
  /// In en, this message translates to:
  /// **'Learned Lab Formats'**
  String get settingsLearnedTemplatesTitle;

  /// No description provided for @settingsLearnedTemplatesSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Saved lab report layouts for faster imports'**
  String get settingsLearnedTemplatesSubtitle;

  /// No description provided for @settingsKeepOriginalPdfsTitle.
  ///
  /// In en, this message translates to:
  /// **'Keep Original PDFs'**
  String get settingsKeepOriginalPdfsTitle;

  /// No description provided for @settingsKeepOriginalPdfsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Save original PDF files after import'**
  String get settingsKeepOriginalPdfsSubtitle;

  /// No description provided for @settingsSectionDisplayUnits.
  ///
  /// In en, this message translates to:
  /// **'Display & Units'**
  String get settingsSectionDisplayUnits;

  /// No description provided for @settingsPreferredUnitSystemTitle.
  ///
  /// In en, this message translates to:
  /// **'Preferred Unit System'**
  String get settingsPreferredUnitSystemTitle;

  /// No description provided for @settingsPreferredUnitSystemSubtitle.
  ///
  /// In en, this message translates to:
  /// **'US conventional (mg/dL) or international SI (mmol/L)'**
  String get settingsPreferredUnitSystemSubtitle;

  /// No description provided for @settingsUnitConventional.
  ///
  /// In en, this message translates to:
  /// **'Conventional'**
  String get settingsUnitConventional;

  /// No description provided for @settingsUnitSi.
  ///
  /// In en, this message translates to:
  /// **'SI (Metric)'**
  String get settingsUnitSi;

  /// No description provided for @settingsResetCustomUnitsTitle.
  ///
  /// In en, this message translates to:
  /// **'Reset custom units ({count})'**
  String settingsResetCustomUnitsTitle(int count);

  /// No description provided for @settingsResetCustomUnitsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Use preferred unit system for all metrics'**
  String get settingsResetCustomUnitsSubtitle;

  /// No description provided for @settingsResetCustomUnitsDialogTitle.
  ///
  /// In en, this message translates to:
  /// **'Reset custom units?'**
  String get settingsResetCustomUnitsDialogTitle;

  /// No description provided for @settingsResetCustomUnitsDialogBody.
  ///
  /// In en, this message translates to:
  /// **'All metrics will return to your preferred unit system.'**
  String get settingsResetCustomUnitsDialogBody;

  /// No description provided for @settingsSectionSharingData.
  ///
  /// In en, this message translates to:
  /// **'Sharing & Data'**
  String get settingsSectionSharingData;

  /// No description provided for @settingsExportShareTitle.
  ///
  /// In en, this message translates to:
  /// **'Export & Share'**
  String get settingsExportShareTitle;

  /// No description provided for @settingsExportShareSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Doctor PDF, Dynamic QR, or Health File'**
  String get settingsExportShareSubtitle;

  /// No description provided for @settingsLocalBackupTitle.
  ///
  /// In en, this message translates to:
  /// **'Local Backup & Restore'**
  String get settingsLocalBackupTitle;

  /// No description provided for @settingsLocalBackupSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Encrypted backup files and FHIR R4 portability'**
  String get settingsLocalBackupSubtitle;

  /// No description provided for @settingsSectionConnectedHealth.
  ///
  /// In en, this message translates to:
  /// **'Connected Health'**
  String get settingsSectionConnectedHealth;

  /// No description provided for @settingsHealthSyncTitle.
  ///
  /// In en, this message translates to:
  /// **'Health Sync'**
  String get settingsHealthSyncTitle;

  /// No description provided for @settingsHealthSyncSubtitleIos.
  ///
  /// In en, this message translates to:
  /// **'Sync vitals and activity with Apple Health'**
  String get settingsHealthSyncSubtitleIos;

  /// No description provided for @settingsHealthSyncSubtitleAndroid.
  ///
  /// In en, this message translates to:
  /// **'Sync vitals and activity with Health Connect'**
  String get settingsHealthSyncSubtitleAndroid;

  /// No description provided for @settingsSectionSecurity.
  ///
  /// In en, this message translates to:
  /// **'Security'**
  String get settingsSectionSecurity;

  /// No description provided for @settingsAppLockTitle.
  ///
  /// In en, this message translates to:
  /// **'App Lock'**
  String get settingsAppLockTitle;

  /// No description provided for @settingsAppLockSubtitle.
  ///
  /// In en, this message translates to:
  /// **'PIN and biometric protection for your health records'**
  String get settingsAppLockSubtitle;

  /// No description provided for @settingsSectionAbout.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get settingsSectionAbout;

  /// No description provided for @settingsMatchRulesTitle.
  ///
  /// In en, this message translates to:
  /// **'Test name matches'**
  String get settingsMatchRulesTitle;

  /// No description provided for @settingsMatchRulesSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Names you joined or kept apart'**
  String get settingsMatchRulesSubtitle;

  /// No description provided for @settingsLoincTitle.
  ///
  /// In en, this message translates to:
  /// **'Lab test terminology'**
  String get settingsLoincTitle;

  /// No description provided for @settingsLoincVersion.
  ///
  /// In en, this message translates to:
  /// **'LOINC {version}'**
  String settingsLoincVersion(String version);

  /// No description provided for @settingsLoincNotBundled.
  ///
  /// In en, this message translates to:
  /// **'LOINC data not bundled'**
  String get settingsLoincNotBundled;

  /// No description provided for @settingsPrivacyPolicyTitle.
  ///
  /// In en, this message translates to:
  /// **'Privacy Policy'**
  String get settingsPrivacyPolicyTitle;

  /// No description provided for @settingsPrivacyPolicySubtitle.
  ///
  /// In en, this message translates to:
  /// **'How {appName} keeps your records private'**
  String settingsPrivacyPolicySubtitle(String appName);

  /// No description provided for @settingsLicensesTitle.
  ///
  /// In en, this message translates to:
  /// **'Open source licenses'**
  String get settingsLicensesTitle;

  /// No description provided for @settingsLicensesSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Software {appName} is built with'**
  String settingsLicensesSubtitle(String appName);

  /// No description provided for @settingsFooterTagline.
  ///
  /// In en, this message translates to:
  /// **'Private, local-first health vault'**
  String get settingsFooterTagline;

  /// No description provided for @settingsMatchRulesLoadError.
  ///
  /// In en, this message translates to:
  /// **'Failed to load test name matches: {error}'**
  String settingsMatchRulesLoadError(String error);

  /// No description provided for @settingsMatchRulesEmpty.
  ///
  /// In en, this message translates to:
  /// **'No saved matches yet. When you accept or reject a suggested match during import, it appears here.'**
  String get settingsMatchRulesEmpty;

  /// No description provided for @settingsMatchRulesJoinedWith.
  ///
  /// In en, this message translates to:
  /// **'Joined with {target}'**
  String settingsMatchRulesJoinedWith(String target);

  /// No description provided for @settingsMatchRulesAnotherTest.
  ///
  /// In en, this message translates to:
  /// **'another test'**
  String get settingsMatchRulesAnotherTest;

  /// No description provided for @settingsMatchRulesKeptSeparate.
  ///
  /// In en, this message translates to:
  /// **'Kept separate'**
  String get settingsMatchRulesKeptSeparate;

  /// No description provided for @settingsMatchRulesRemoveTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove this match?'**
  String get settingsMatchRulesRemoveTitle;

  /// No description provided for @settingsMatchRulesRemoveBody.
  ///
  /// In en, this message translates to:
  /// **'Past readings with this name go back to their own trend.'**
  String get settingsMatchRulesRemoveBody;

  /// No description provided for @settingsMatchRulesRemoveError.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t remove the match'**
  String get settingsMatchRulesRemoveError;

  /// No description provided for @settingsPrivacyPolicyLoadError.
  ///
  /// In en, this message translates to:
  /// **'Could not load the privacy policy.'**
  String get settingsPrivacyPolicyLoadError;

  /// No description provided for @securityVaultLockedSemantics.
  ///
  /// In en, this message translates to:
  /// **'{appName} vault locked'**
  String securityVaultLockedSemantics(String appName);

  /// No description provided for @securityAppLockedTitle.
  ///
  /// In en, this message translates to:
  /// **'{appName} Locked'**
  String securityAppLockedTitle(String appName);

  /// No description provided for @securityUnlockPaused.
  ///
  /// In en, this message translates to:
  /// **'Unlock temporarily paused'**
  String get securityUnlockPaused;

  /// No description provided for @securityEnterPinPrompt.
  ///
  /// In en, this message translates to:
  /// **'Enter your 6-digit PIN to view your health records'**
  String get securityEnterPinPrompt;

  /// No description provided for @securityTooManyAttempts.
  ///
  /// In en, this message translates to:
  /// **'Too many failed attempts. Try again in {seconds}s.'**
  String securityTooManyAttempts(int seconds);

  /// No description provided for @securityLoadSettingsError.
  ///
  /// In en, this message translates to:
  /// **'Unable to load security settings: {error}'**
  String securityLoadSettingsError(String error);

  /// No description provided for @securityProtectRecordsTitle.
  ///
  /// In en, this message translates to:
  /// **'Protect Your Health Records'**
  String get securityProtectRecordsTitle;

  /// No description provided for @securityProtectRecordsBody.
  ///
  /// In en, this message translates to:
  /// **'Require a 6-digit PIN or device biometrics when opening {appName} or returning from the background.'**
  String securityProtectRecordsBody(String appName);

  /// No description provided for @securitySetupPinLock.
  ///
  /// In en, this message translates to:
  /// **'Set Up PIN Lock'**
  String get securitySetupPinLock;

  /// No description provided for @securityBlockScreenshotsTitle.
  ///
  /// In en, this message translates to:
  /// **'Block screenshots & app switcher preview'**
  String get securityBlockScreenshotsTitle;

  /// No description provided for @securityBlockScreenshotsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Hides health records from screenshots, screen recordings, and Recents'**
  String get securityBlockScreenshotsSubtitle;

  /// No description provided for @securityBiometricUnlockTitle.
  ///
  /// In en, this message translates to:
  /// **'Biometric Unlock'**
  String get securityBiometricUnlockTitle;

  /// No description provided for @securityBiometricAvailableSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Unlock with Face ID or fingerprint'**
  String get securityBiometricAvailableSubtitle;

  /// No description provided for @securityBiometricUnavailableSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Unavailable on this device'**
  String get securityBiometricUnavailableSubtitle;

  /// No description provided for @securityAutoLockTitle.
  ///
  /// In en, this message translates to:
  /// **'Auto-Lock'**
  String get securityAutoLockTitle;

  /// No description provided for @securityAutoLockTimeoutTitle.
  ///
  /// In en, this message translates to:
  /// **'Auto-Lock Timeout'**
  String get securityAutoLockTimeoutTitle;

  /// No description provided for @securityTimeoutImmediate.
  ///
  /// In en, this message translates to:
  /// **'Immediately'**
  String get securityTimeoutImmediate;

  /// No description provided for @securityTimeout30s.
  ///
  /// In en, this message translates to:
  /// **'After 30 seconds'**
  String get securityTimeout30s;

  /// No description provided for @securityTimeout1m.
  ///
  /// In en, this message translates to:
  /// **'After 1 minute'**
  String get securityTimeout1m;

  /// No description provided for @securityTimeout5m.
  ///
  /// In en, this message translates to:
  /// **'After 5 minutes'**
  String get securityTimeout5m;

  /// No description provided for @securityTimeout15m.
  ///
  /// In en, this message translates to:
  /// **'After 15 minutes'**
  String get securityTimeout15m;

  /// No description provided for @securityTimeoutNever.
  ///
  /// In en, this message translates to:
  /// **'Never'**
  String get securityTimeoutNever;

  /// No description provided for @securityChangePinTitle.
  ///
  /// In en, this message translates to:
  /// **'Change PIN'**
  String get securityChangePinTitle;

  /// No description provided for @securityChangePinSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Update your 6-digit unlock PIN'**
  String get securityChangePinSubtitle;

  /// No description provided for @securityLockNowTitle.
  ///
  /// In en, this message translates to:
  /// **'Lock Now'**
  String get securityLockNowTitle;

  /// No description provided for @securityLockNowSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Immediately require unlock'**
  String get securityLockNowSubtitle;

  /// No description provided for @securityTurnOffAppLock.
  ///
  /// In en, this message translates to:
  /// **'Turn Off App Lock'**
  String get securityTurnOffAppLock;

  /// No description provided for @securityAppLockEnabled.
  ///
  /// In en, this message translates to:
  /// **'App lock enabled'**
  String get securityAppLockEnabled;

  /// No description provided for @securityPinUpdated.
  ///
  /// In en, this message translates to:
  /// **'PIN updated'**
  String get securityPinUpdated;

  /// No description provided for @securityAppLockTurnedOff.
  ///
  /// In en, this message translates to:
  /// **'App lock turned off'**
  String get securityAppLockTurnedOff;

  /// No description provided for @securityCreatePinTitle.
  ///
  /// In en, this message translates to:
  /// **'Create a 6-digit PIN'**
  String get securityCreatePinTitle;

  /// No description provided for @securityConfirmPinTitle.
  ///
  /// In en, this message translates to:
  /// **'Confirm your PIN'**
  String get securityConfirmPinTitle;

  /// No description provided for @securityEnterCurrentPinTitle.
  ///
  /// In en, this message translates to:
  /// **'Enter Current PIN'**
  String get securityEnterCurrentPinTitle;

  /// No description provided for @securityEnterNewPinTitle.
  ///
  /// In en, this message translates to:
  /// **'Enter New PIN'**
  String get securityEnterNewPinTitle;

  /// No description provided for @securityConfirmNewPinTitle.
  ///
  /// In en, this message translates to:
  /// **'Confirm New PIN'**
  String get securityConfirmNewPinTitle;

  /// No description provided for @securityCreatePinSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Choose a 6-digit PIN to lock your health records'**
  String get securityCreatePinSubtitle;

  /// No description provided for @securityConfirmPinSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Re-enter your 6-digit PIN to confirm'**
  String get securityConfirmPinSubtitle;

  /// No description provided for @securityEnterCurrentPinSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Verify your current 6-digit PIN'**
  String get securityEnterCurrentPinSubtitle;

  /// No description provided for @securityEnterNewPinSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Choose a new 6-digit PIN'**
  String get securityEnterNewPinSubtitle;

  /// No description provided for @securityConfirmNewPinSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Re-enter your new 6-digit PIN to confirm'**
  String get securityConfirmNewPinSubtitle;

  /// No description provided for @securityDisablePinSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Confirm your current PIN to turn off app lock'**
  String get securityDisablePinSubtitle;

  /// No description provided for @securityPinsMismatchError.
  ///
  /// In en, this message translates to:
  /// **'PINs did not match. Try again.'**
  String get securityPinsMismatchError;

  /// No description provided for @securityNewPinSameError.
  ///
  /// In en, this message translates to:
  /// **'New PIN must be different from current PIN.'**
  String get securityNewPinSameError;

  /// No description provided for @securityNewPinsMismatchError.
  ///
  /// In en, this message translates to:
  /// **'New PINs did not match. Try again.'**
  String get securityNewPinsMismatchError;

  /// No description provided for @securityPinEntrySemantics.
  ///
  /// In en, this message translates to:
  /// **'PIN entry, {entered} of {total} digits entered'**
  String securityPinEntrySemantics(int entered, int total);

  /// No description provided for @securityUnlockBiometricsTooltip.
  ///
  /// In en, this message translates to:
  /// **'Unlock with biometrics'**
  String get securityUnlockBiometricsTooltip;

  /// No description provided for @securityBackspaceTooltip.
  ///
  /// In en, this message translates to:
  /// **'Backspace'**
  String get securityBackspaceTooltip;

  /// No description provided for @profilesAddProfile.
  ///
  /// In en, this message translates to:
  /// **'Add Profile'**
  String get profilesAddProfile;

  /// No description provided for @profilesLoadError.
  ///
  /// In en, this message translates to:
  /// **'Failed to load profiles: {error}'**
  String profilesLoadError(String error);

  /// No description provided for @profilesEmpty.
  ///
  /// In en, this message translates to:
  /// **'No family profiles yet.'**
  String get profilesEmpty;

  /// No description provided for @profilesSwitchedTo.
  ///
  /// In en, this message translates to:
  /// **'Switched to {name}.'**
  String profilesSwitchedTo(String name);

  /// No description provided for @profilesDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete Profile'**
  String get profilesDeleteTitle;

  /// No description provided for @profilesDeleteConfirm.
  ///
  /// In en, this message translates to:
  /// **'Permanently delete {name}, {reports}, and {metrics}? This cannot be undone.'**
  String profilesDeleteConfirm(String name, String reports, String metrics);

  /// No description provided for @profilesReportCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 report} other{{count} reports}}'**
  String profilesReportCount(int count);

  /// No description provided for @profilesHealthMetricCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 health metric} other{{count} health metrics}}'**
  String profilesHealthMetricCount(int count);

  /// No description provided for @profilesMetricCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 metric} other{{count} metrics}}'**
  String profilesMetricCount(int count);

  /// No description provided for @profilesAgeYears.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 yr} other{{count} yrs}}'**
  String profilesAgeYears(int count);

  /// No description provided for @profilesDeleted.
  ///
  /// In en, this message translates to:
  /// **'Deleted {name}.'**
  String profilesDeleted(String name);

  /// No description provided for @profilesActiveBadge.
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get profilesActiveBadge;

  /// No description provided for @profilesSwitchProfileTitle.
  ///
  /// In en, this message translates to:
  /// **'Switch Profile'**
  String get profilesSwitchProfileTitle;

  /// No description provided for @profilesAddFamilyMember.
  ///
  /// In en, this message translates to:
  /// **'Add Family Member'**
  String get profilesAddFamilyMember;

  /// No description provided for @profilesManageAllProfiles.
  ///
  /// In en, this message translates to:
  /// **'Manage All Profiles'**
  String get profilesManageAllProfiles;

  /// No description provided for @profilesSwitchChevron.
  ///
  /// In en, this message translates to:
  /// **'Switch ›'**
  String get profilesSwitchChevron;

  /// No description provided for @profilesEditDetails.
  ///
  /// In en, this message translates to:
  /// **'Edit Details'**
  String get profilesEditDetails;

  /// No description provided for @profilesEditProfileTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit Profile'**
  String get profilesEditProfileTitle;

  /// No description provided for @profilesOnboardingSemantics.
  ///
  /// In en, this message translates to:
  /// **'{appName} private health vault'**
  String profilesOnboardingSemantics(String appName);

  /// No description provided for @profilesOnboardingEyebrow.
  ///
  /// In en, this message translates to:
  /// **'WELCOME TO {appNameUpper}'**
  String profilesOnboardingEyebrow(String appNameUpper);

  /// No description provided for @profilesOnboardingTitle.
  ///
  /// In en, this message translates to:
  /// **'Create Your Profile'**
  String get profilesOnboardingTitle;

  /// No description provided for @profilesCreateProfile.
  ///
  /// In en, this message translates to:
  /// **'Create Profile'**
  String get profilesCreateProfile;

  /// No description provided for @profilesOnboardingSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Keep lab reports and health trends organized for yourself and your family.'**
  String get profilesOnboardingSubtitle;

  /// No description provided for @profilesFullNameRequiredLabel.
  ///
  /// In en, this message translates to:
  /// **'Full Name *'**
  String get profilesFullNameRequiredLabel;

  /// No description provided for @profilesFullNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Full Name'**
  String get profilesFullNameLabel;

  /// No description provided for @profilesFullNameEmptyError.
  ///
  /// In en, this message translates to:
  /// **'Please enter a profile name.'**
  String get profilesFullNameEmptyError;

  /// No description provided for @profilesDobLabel.
  ///
  /// In en, this message translates to:
  /// **'Date of Birth (Optional)'**
  String get profilesDobLabel;

  /// No description provided for @profilesDobSelectDate.
  ///
  /// In en, this message translates to:
  /// **'Select date'**
  String get profilesDobSelectDate;

  /// No description provided for @profilesDobSemantics.
  ///
  /// In en, this message translates to:
  /// **'Date of Birth, {date}'**
  String profilesDobSemantics(String date);

  /// No description provided for @profilesDobClearTooltip.
  ///
  /// In en, this message translates to:
  /// **'Clear date of birth'**
  String get profilesDobClearTooltip;

  /// No description provided for @profilesGenderLabel.
  ///
  /// In en, this message translates to:
  /// **'Sex / Gender (Optional)'**
  String get profilesGenderLabel;

  /// No description provided for @profilesGenderFemale.
  ///
  /// In en, this message translates to:
  /// **'Female'**
  String get profilesGenderFemale;

  /// No description provided for @profilesGenderMale.
  ///
  /// In en, this message translates to:
  /// **'Male'**
  String get profilesGenderMale;

  /// No description provided for @profilesGenderOther.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get profilesGenderOther;

  /// No description provided for @profilesRelationshipLabel.
  ///
  /// In en, this message translates to:
  /// **'Relationship'**
  String get profilesRelationshipLabel;

  /// No description provided for @profilesRelSelf.
  ///
  /// In en, this message translates to:
  /// **'Self'**
  String get profilesRelSelf;

  /// No description provided for @profilesRelSpouse.
  ///
  /// In en, this message translates to:
  /// **'Spouse'**
  String get profilesRelSpouse;

  /// No description provided for @profilesRelParent.
  ///
  /// In en, this message translates to:
  /// **'Parent'**
  String get profilesRelParent;

  /// No description provided for @profilesRelChild.
  ///
  /// In en, this message translates to:
  /// **'Child'**
  String get profilesRelChild;

  /// No description provided for @profilesRelOther.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get profilesRelOther;

  /// No description provided for @exportWhatToInclude.
  ///
  /// In en, this message translates to:
  /// **'What to include'**
  String get exportWhatToInclude;

  /// No description provided for @exportScopeLatestSummary.
  ///
  /// In en, this message translates to:
  /// **'Latest Summary'**
  String get exportScopeLatestSummary;

  /// No description provided for @exportScopeLast12Months.
  ///
  /// In en, this message translates to:
  /// **'Last 12 Months'**
  String get exportScopeLast12Months;

  /// No description provided for @exportScopeAllRecords.
  ///
  /// In en, this message translates to:
  /// **'All Records'**
  String get exportScopeAllRecords;

  /// No description provided for @exportShareViaQrTitle.
  ///
  /// In en, this message translates to:
  /// **'Share via Dynamic QR'**
  String get exportShareViaQrTitle;

  /// No description provided for @exportShareViaQrSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Send health records directly to another phone or clinic screen, offline.'**
  String get exportShareViaQrSubtitle;

  /// No description provided for @exportDoctorPdfTitle.
  ///
  /// In en, this message translates to:
  /// **'Doctor Summary PDF'**
  String get exportDoctorPdfTitle;

  /// No description provided for @exportDoctorPdfSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Printable summary & trends for WhatsApp, email, or clinic visits.'**
  String get exportDoctorPdfSubtitle;

  /// No description provided for @exportHealthFileTitle.
  ///
  /// In en, this message translates to:
  /// **'Health Record File'**
  String get exportHealthFileTitle;

  /// No description provided for @exportHealthFileSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Save or copy a portable health record file for {name}.'**
  String exportHealthFileSubtitle(String name);

  /// No description provided for @exportLocalBackupTitle.
  ///
  /// In en, this message translates to:
  /// **'Encrypted Local Backup'**
  String get exportLocalBackupTitle;

  /// No description provided for @exportLocalBackupSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Back up or restore all profiles with a passphrase.'**
  String get exportLocalBackupSubtitle;

  /// No description provided for @exportScanQrButton.
  ///
  /// In en, this message translates to:
  /// **'Scan QR to Receive Records'**
  String get exportScanQrButton;

  /// No description provided for @exportSavedFileStatus.
  ///
  /// In en, this message translates to:
  /// **'Saved {name}\'s health file ({reports}, {metrics}) to {path}.'**
  String exportSavedFileStatus(
    String name,
    String reports,
    String metrics,
    String path,
  );

  /// No description provided for @exportCopiedFileStatus.
  ///
  /// In en, this message translates to:
  /// **'Copied {name}\'s health file ({reports}, {metrics}) to clipboard.'**
  String exportCopiedFileStatus(String name, String reports, String metrics);

  /// No description provided for @exportCancelled.
  ///
  /// In en, this message translates to:
  /// **'Export cancelled.'**
  String get exportCancelled;

  /// No description provided for @recordsActiveFilterClear.
  ///
  /// In en, this message translates to:
  /// **'{count} active · Clear'**
  String recordsActiveFilterClear(int count);

  /// No description provided for @recordsFilterByDateTitle.
  ///
  /// In en, this message translates to:
  /// **'Filter by date'**
  String get recordsFilterByDateTitle;

  /// No description provided for @recordsDateRangeAny.
  ///
  /// In en, this message translates to:
  /// **'Any time'**
  String get recordsDateRangeAny;

  /// No description provided for @recordsDateRangeLast30Days.
  ///
  /// In en, this message translates to:
  /// **'Last 30 days'**
  String get recordsDateRangeLast30Days;

  /// No description provided for @recordsDateRangeLast6Months.
  ///
  /// In en, this message translates to:
  /// **'Last 6 months'**
  String get recordsDateRangeLast6Months;

  /// No description provided for @recordsDateRangeLastYear.
  ///
  /// In en, this message translates to:
  /// **'Last year'**
  String get recordsDateRangeLastYear;

  /// No description provided for @recordsDateRangeCustom.
  ///
  /// In en, this message translates to:
  /// **'Custom date range...'**
  String get recordsDateRangeCustom;

  /// No description provided for @recordsSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search tests, aliases (FBS, A1c), labs...'**
  String get recordsSearchHint;

  /// No description provided for @recordsClearSearchTooltip.
  ///
  /// In en, this message translates to:
  /// **'Clear search'**
  String get recordsClearSearchTooltip;

  /// No description provided for @recordsFlaggedOnly.
  ///
  /// In en, this message translates to:
  /// **'Flagged only'**
  String get recordsFlaggedOnly;

  /// No description provided for @recordsAllSources.
  ///
  /// In en, this message translates to:
  /// **'All sources'**
  String get recordsAllSources;

  /// No description provided for @recordsSourceLabPdf.
  ///
  /// In en, this message translates to:
  /// **'Lab PDF'**
  String get recordsSourceLabPdf;

  /// No description provided for @recordsSourceVendorDevice.
  ///
  /// In en, this message translates to:
  /// **'Device / App'**
  String get recordsSourceVendorDevice;

  /// No description provided for @recordsSourceHealthConnect.
  ///
  /// In en, this message translates to:
  /// **'Health Connect'**
  String get recordsSourceHealthConnect;

  /// No description provided for @recordsSourceHealthKit.
  ///
  /// In en, this message translates to:
  /// **'Apple Health'**
  String get recordsSourceHealthKit;

  /// No description provided for @recordsSourceFhirImport.
  ///
  /// In en, this message translates to:
  /// **'FHIR Import'**
  String get recordsSourceFhirImport;

  /// No description provided for @recordsSourceManual.
  ///
  /// In en, this message translates to:
  /// **'Manual'**
  String get recordsSourceManual;

  /// No description provided for @recordsLoadError.
  ///
  /// In en, this message translates to:
  /// **'Unable to load medical records: {error}'**
  String recordsLoadError(String error);

  /// No description provided for @recordsEmptySemantics.
  ///
  /// In en, this message translates to:
  /// **'No medical records yet'**
  String get recordsEmptySemantics;

  /// No description provided for @recordsEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No records yet'**
  String get recordsEmptyTitle;

  /// No description provided for @recordsEmptyTitleForProfile.
  ///
  /// In en, this message translates to:
  /// **'No records yet for {name}'**
  String recordsEmptyTitleForProfile(String name);

  /// No description provided for @recordsEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Import a lab report PDF to organize test results and track changes over time.'**
  String get recordsEmptyBody;

  /// No description provided for @recordsNoMatchesTitle.
  ///
  /// In en, this message translates to:
  /// **'No matching records'**
  String get recordsNoMatchesTitle;

  /// No description provided for @recordsNoMatchesBody.
  ///
  /// In en, this message translates to:
  /// **'Try another metric name, alias (like FBS or A1c), vendor, or clear your filters.'**
  String get recordsNoMatchesBody;

  /// No description provided for @recordsClearFilters.
  ///
  /// In en, this message translates to:
  /// **'Clear filters'**
  String get recordsClearFilters;

  /// No description provided for @recordsNormalCount.
  ///
  /// In en, this message translates to:
  /// **'{count} Normal'**
  String recordsNormalCount(int count);

  /// No description provided for @recordsOutOfRangeCount.
  ///
  /// In en, this message translates to:
  /// **'{count} Out of Range'**
  String recordsOutOfRangeCount(int count);

  /// No description provided for @recordsMatchedPrefix.
  ///
  /// In en, this message translates to:
  /// **'Matched: '**
  String get recordsMatchedPrefix;

  /// No description provided for @recordsPdfBadge.
  ///
  /// In en, this message translates to:
  /// **'PDF'**
  String get recordsPdfBadge;

  /// No description provided for @recordsOverviewExport.
  ///
  /// In en, this message translates to:
  /// **'Export'**
  String get recordsOverviewExport;

  /// No description provided for @recordsOverviewLabReportsLabel.
  ///
  /// In en, this message translates to:
  /// **'Lab Reports'**
  String get recordsOverviewLabReportsLabel;

  /// No description provided for @recordsOverviewHealthMetricsLabel.
  ///
  /// In en, this message translates to:
  /// **'Health Metrics'**
  String get recordsOverviewHealthMetricsLabel;

  /// No description provided for @recordsLatestReportTitle.
  ///
  /// In en, this message translates to:
  /// **'Latest Report'**
  String get recordsLatestReportTitle;

  /// No description provided for @recordsSeeAllChevron.
  ///
  /// In en, this message translates to:
  /// **'See all ›'**
  String get recordsSeeAllChevron;

  /// No description provided for @recordsLatestReportEmpty.
  ///
  /// In en, this message translates to:
  /// **'No reports yet for {name}. Everything stays private on this device.'**
  String recordsLatestReportEmpty(String name);

  /// No description provided for @recordsEmptyStepImportTitle.
  ///
  /// In en, this message translates to:
  /// **'Import a lab PDF'**
  String get recordsEmptyStepImportTitle;

  /// No description provided for @recordsEmptyStepImportSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Extracted privately on this device'**
  String get recordsEmptyStepImportSubtitle;

  /// No description provided for @recordsEmptyStepReviewTitle.
  ///
  /// In en, this message translates to:
  /// **'Review against the source'**
  String get recordsEmptyStepReviewTitle;

  /// No description provided for @recordsEmptyStepReviewSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Verify flagged values side by side'**
  String get recordsEmptyStepReviewSubtitle;

  /// No description provided for @recordsEmptyStepTrackTitle.
  ///
  /// In en, this message translates to:
  /// **'Track trends over time'**
  String get recordsEmptyStepTrackTitle;

  /// No description provided for @recordsEmptyStepTrackSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Automatic units and reference ranges'**
  String get recordsEmptyStepTrackSubtitle;

  /// No description provided for @recordsMetricsToWatchTitle.
  ///
  /// In en, this message translates to:
  /// **'Metrics to Watch'**
  String get recordsMetricsToWatchTitle;

  /// No description provided for @recordsTrendsChevron.
  ///
  /// In en, this message translates to:
  /// **'Trends ›'**
  String get recordsTrendsChevron;

  /// No description provided for @recordsStatusAbnormal.
  ///
  /// In en, this message translates to:
  /// **'Abnormal'**
  String get recordsStatusAbnormal;

  /// No description provided for @recordsStatusBelowRange.
  ///
  /// In en, this message translates to:
  /// **'Below range'**
  String get recordsStatusBelowRange;

  /// No description provided for @recordsStatusAboveRange.
  ///
  /// In en, this message translates to:
  /// **'Above range'**
  String get recordsStatusAboveRange;

  /// No description provided for @recordsReadingCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 reading} other{{count} readings}}'**
  String recordsReadingCount(int count);

  /// No description provided for @recordsSourceCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 source} other{{count} sources}}'**
  String recordsSourceCount(int count);

  /// No description provided for @recordsDeleteReportTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete report?'**
  String get recordsDeleteReportTitle;

  /// No description provided for @recordsDeleteReportMenu.
  ///
  /// In en, this message translates to:
  /// **'Delete report'**
  String get recordsDeleteReportMenu;

  /// No description provided for @recordsDeleteReportBody.
  ///
  /// In en, this message translates to:
  /// **'Permanently delete {title} from {date} and its {results}? This cannot be undone.'**
  String recordsDeleteReportBody(String title, String date, String results);

  /// No description provided for @recordsDeleteReportPlatformSuffix.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{{appName} will also remove the copy it saved to {platform}.} other{{appName} will also remove the copies it saved to {platform}.}}'**
  String recordsDeleteReportPlatformSuffix(
    int count,
    String appName,
    String platform,
  );

  /// No description provided for @recordsResultCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 result} other{{count} results}}'**
  String recordsResultCount(int count);

  /// No description provided for @recordsReportDeleted.
  ///
  /// In en, this message translates to:
  /// **'Report deleted.'**
  String get recordsReportDeleted;

  /// No description provided for @recordsReportDeletedWithPlatform.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Report deleted. {appName} will remove its {platform} copy at the next sync.} other{Report deleted. {appName} will remove its {platform} copies at the next sync.}}'**
  String recordsReportDeletedWithPlatform(
    int count,
    String appName,
    String platform,
  );

  /// No description provided for @recordsLoadReportError.
  ///
  /// In en, this message translates to:
  /// **'Unable to load report: {error}'**
  String recordsLoadReportError(String error);

  /// No description provided for @recordsReportNotFound.
  ///
  /// In en, this message translates to:
  /// **'Report not found'**
  String get recordsReportNotFound;

  /// No description provided for @recordsBack.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get recordsBack;

  /// No description provided for @recordsFilterAllCount.
  ///
  /// In en, this message translates to:
  /// **'All ({count})'**
  String recordsFilterAllCount(int count);

  /// No description provided for @recordsFilterOutOfRangeCount.
  ///
  /// In en, this message translates to:
  /// **'Out of Range ({count})'**
  String recordsFilterOutOfRangeCount(int count);

  /// No description provided for @recordsFilterNormalCount.
  ///
  /// In en, this message translates to:
  /// **'Normal ({count})'**
  String recordsFilterNormalCount(int count);

  /// No description provided for @recordsFilterNoResults.
  ///
  /// In en, this message translates to:
  /// **'No results match the selected filter.'**
  String get recordsFilterNoResults;

  /// No description provided for @recordsEditReportTooltip.
  ///
  /// In en, this message translates to:
  /// **'Edit report'**
  String get recordsEditReportTooltip;

  /// No description provided for @recordsEditReportTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit report'**
  String get recordsEditReportTitle;

  /// No description provided for @recordsReportUpdated.
  ///
  /// In en, this message translates to:
  /// **'Report updated'**
  String get recordsReportUpdated;

  /// No description provided for @recordsEditReportTitleLabel.
  ///
  /// In en, this message translates to:
  /// **'Report title *'**
  String get recordsEditReportTitleLabel;

  /// No description provided for @recordsEditReportSourceLabel.
  ///
  /// In en, this message translates to:
  /// **'Lab or source'**
  String get recordsEditReportSourceLabel;

  /// No description provided for @recordsEditReportDateLabel.
  ///
  /// In en, this message translates to:
  /// **'Report date'**
  String get recordsEditReportDateLabel;

  /// No description provided for @recordsEditResultsHeader.
  ///
  /// In en, this message translates to:
  /// **'Results ({count})'**
  String recordsEditResultsHeader(int count);

  /// No description provided for @recordsEditAddResult.
  ///
  /// In en, this message translates to:
  /// **'Add result'**
  String get recordsEditAddResult;

  /// No description provided for @recordsEditCodeMatchLabel.
  ///
  /// In en, this message translates to:
  /// **'Matched test'**
  String get recordsEditCodeMatchLabel;

  /// No description provided for @recordsEditCodeUnmatched.
  ///
  /// In en, this message translates to:
  /// **'Unmatched (custom)'**
  String get recordsEditCodeUnmatched;

  /// No description provided for @recordsEditCodeChange.
  ///
  /// In en, this message translates to:
  /// **'Change'**
  String get recordsEditCodeChange;

  /// No description provided for @recordsEditCodePickerTitle.
  ///
  /// In en, this message translates to:
  /// **'Match test code'**
  String get recordsEditCodePickerTitle;

  /// No description provided for @recordsEditCodeSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search test name or LOINC code'**
  String get recordsEditCodeSearchHint;

  /// No description provided for @recordsEditCodeKeepUnmatched.
  ///
  /// In en, this message translates to:
  /// **'Keep unmatched (custom)'**
  String get recordsEditCodeKeepUnmatched;

  /// No description provided for @recordsEditRememberMatch.
  ///
  /// In en, this message translates to:
  /// **'Apply to all reports with this test name'**
  String get recordsEditRememberMatch;

  /// No description provided for @recordsEditDiscardTitle.
  ///
  /// In en, this message translates to:
  /// **'Discard changes?'**
  String get recordsEditDiscardTitle;

  /// No description provided for @recordsEditDiscardBody.
  ///
  /// In en, this message translates to:
  /// **'Your edits to this report have not been saved.'**
  String get recordsEditDiscardBody;

  /// No description provided for @recordsEditResultRemoved.
  ///
  /// In en, this message translates to:
  /// **'Result removed'**
  String get recordsEditResultRemoved;

  /// No description provided for @recordsEditNoResultsError.
  ///
  /// In en, this message translates to:
  /// **'Keep at least one result before saving.'**
  String get recordsEditNoResultsError;

  /// No description provided for @recordsViewOriginalPdf.
  ///
  /// In en, this message translates to:
  /// **'View Original PDF'**
  String get recordsViewOriginalPdf;

  /// No description provided for @recordsOriginalPdfNotKeptTitle.
  ///
  /// In en, this message translates to:
  /// **'Original PDF not kept'**
  String get recordsOriginalPdfNotKeptTitle;

  /// No description provided for @recordsOriginalPdfNotKeptSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Extracted results remain stored in structured FHIR format.'**
  String get recordsOriginalPdfNotKeptSubtitle;

  /// No description provided for @recordsOriginalPdfTitle.
  ///
  /// In en, this message translates to:
  /// **'Original PDF'**
  String get recordsOriginalPdfTitle;

  /// No description provided for @recordsPagePreviewEmpty.
  ///
  /// In en, this message translates to:
  /// **'Page preview is empty.'**
  String get recordsPagePreviewEmpty;

  /// No description provided for @recordsZoomPercent.
  ///
  /// In en, this message translates to:
  /// **'Zoom: {percent}%'**
  String recordsZoomPercent(int percent);

  /// No description provided for @recordsPanelFlaggedCount.
  ///
  /// In en, this message translates to:
  /// **'{count} flagged'**
  String recordsPanelFlaggedCount(int count);

  /// No description provided for @recordsLabLabel.
  ///
  /// In en, this message translates to:
  /// **'Lab label: {label}'**
  String recordsLabLabel(String label);

  /// No description provided for @recordsHideDetailsTooltip.
  ///
  /// In en, this message translates to:
  /// **'Hide details'**
  String get recordsHideDetailsTooltip;

  /// No description provided for @recordsShowDetailsTooltip.
  ///
  /// In en, this message translates to:
  /// **'Show details'**
  String get recordsShowDetailsTooltip;

  /// No description provided for @recordsExpectedValue.
  ///
  /// In en, this message translates to:
  /// **'Expected: {text}'**
  String recordsExpectedValue(String text);

  /// No description provided for @recordsReportedValue.
  ///
  /// In en, this message translates to:
  /// **'Reported: {value}'**
  String recordsReportedValue(String value);

  /// No description provided for @recordsRefValue.
  ///
  /// In en, this message translates to:
  /// **'Ref: {range}'**
  String recordsRefValue(String range);

  /// No description provided for @recordsMetaLoincCode.
  ///
  /// In en, this message translates to:
  /// **'LOINC Code'**
  String get recordsMetaLoincCode;

  /// No description provided for @recordsMetaNormalized.
  ///
  /// In en, this message translates to:
  /// **'Normalized'**
  String get recordsMetaNormalized;

  /// No description provided for @recordsMetaReferenceText.
  ///
  /// In en, this message translates to:
  /// **'Reference Text'**
  String get recordsMetaReferenceText;

  /// No description provided for @recordsMetaSource.
  ///
  /// In en, this message translates to:
  /// **'Source'**
  String get recordsMetaSource;

  /// No description provided for @trendsLoadError.
  ///
  /// In en, this message translates to:
  /// **'Unable to load trends: {error}'**
  String trendsLoadError(String error);

  /// No description provided for @trendsEmptySemantics.
  ///
  /// In en, this message translates to:
  /// **'No health trends yet'**
  String get trendsEmptySemantics;

  /// No description provided for @trendsEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No health trends yet'**
  String get trendsEmptyTitle;

  /// No description provided for @trendsEmptyTitleForProfile.
  ///
  /// In en, this message translates to:
  /// **'No health trends yet for {name}'**
  String trendsEmptyTitleForProfile(String name);

  /// No description provided for @trendsEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Health metrics from imported lab reports and connected apps will appear here over time.'**
  String get trendsEmptyBody;

  /// No description provided for @trendsFilterAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get trendsFilterAll;

  /// No description provided for @trendsFilterOutOfRange.
  ///
  /// In en, this message translates to:
  /// **'Out of range'**
  String get trendsFilterOutOfRange;

  /// No description provided for @trendsFilterOutOfRangeCount.
  ///
  /// In en, this message translates to:
  /// **'Out of range · {count}'**
  String trendsFilterOutOfRangeCount(int count);

  /// No description provided for @trendsNoOutOfRangeTitle.
  ///
  /// In en, this message translates to:
  /// **'No out-of-range metrics'**
  String get trendsNoOutOfRangeTitle;

  /// No description provided for @trendsNoOutOfRangeBody.
  ///
  /// In en, this message translates to:
  /// **'All latest readings are within normal reference limits.'**
  String get trendsNoOutOfRangeBody;

  /// No description provided for @trendsShowAllMetrics.
  ///
  /// In en, this message translates to:
  /// **'Show all metrics'**
  String get trendsShowAllMetrics;

  /// No description provided for @trendsQualitativeFlaggedSemantics.
  ///
  /// In en, this message translates to:
  /// **'{label}, flagged'**
  String trendsQualitativeFlaggedSemantics(String label);

  /// No description provided for @trendsUnitCannotBePlotted.
  ///
  /// In en, this message translates to:
  /// **'Unit cannot be plotted'**
  String get trendsUnitCannotBePlotted;

  /// No description provided for @trendsImportMoreToSeeTrend.
  ///
  /// In en, this message translates to:
  /// **'Import more reports to see a trend'**
  String get trendsImportMoreToSeeTrend;

  /// No description provided for @trendsDetailLoadError.
  ///
  /// In en, this message translates to:
  /// **'Unable to load metric trend: {error}'**
  String trendsDetailLoadError(String error);

  /// No description provided for @trendsNoReadingsForMetric.
  ///
  /// In en, this message translates to:
  /// **'No readings found for this metric'**
  String get trendsNoReadingsForMetric;

  /// No description provided for @trendsMixedUnitsFootnote.
  ///
  /// In en, this message translates to:
  /// **'Values reported in other units are converted to {unit}. Reference ranges come from each lab\'s report.'**
  String trendsMixedUnitsFootnote(String unit);

  /// No description provided for @trendsRangeNotProvided.
  ///
  /// In en, this message translates to:
  /// **'Not provided'**
  String get trendsRangeNotProvided;

  /// No description provided for @trendsStandaloneReading.
  ///
  /// In en, this message translates to:
  /// **'Standalone reading'**
  String get trendsStandaloneReading;

  /// No description provided for @trendsLatestHeader.
  ///
  /// In en, this message translates to:
  /// **'LATEST · {date}'**
  String trendsLatestHeader(String date);

  /// No description provided for @trendsNoChangeSince.
  ///
  /// In en, this message translates to:
  /// **'No change since {date}'**
  String trendsNoChangeSince(String date);

  /// No description provided for @trendsDeltaSince.
  ///
  /// In en, this message translates to:
  /// **'{arrow} {delta} since {date}'**
  String trendsDeltaSince(String arrow, String delta, String date);

  /// No description provided for @trendsRangeLabel.
  ///
  /// In en, this message translates to:
  /// **'Range {range}'**
  String trendsRangeLabel(String range);

  /// No description provided for @trendsUnconvertibleBanner.
  ///
  /// In en, this message translates to:
  /// **'These readings use units that cannot be converted for charting. Review the original values below.'**
  String get trendsUnconvertibleBanner;

  /// No description provided for @trendsNoReadingsInPeriod.
  ///
  /// In en, this message translates to:
  /// **'No readings in this period'**
  String get trendsNoReadingsInPeriod;

  /// No description provided for @trendsShowAll.
  ///
  /// In en, this message translates to:
  /// **'Show all'**
  String get trendsShowAll;

  /// No description provided for @trendsSingleReadingHint.
  ///
  /// In en, this message translates to:
  /// **'Only one reading so far. Import another report with {metric} to see a trend.'**
  String trendsSingleReadingHint(String metric);

  /// No description provided for @trendsNoRefRangeHint.
  ///
  /// In en, this message translates to:
  /// **'These reports didn\'t include a reference range, so readings aren\'t marked high or low.'**
  String get trendsNoRefRangeHint;

  /// No description provided for @trendsTextResultsNote.
  ///
  /// In en, this message translates to:
  /// **'Text results aren\'t plotted. Values the lab flagged are highlighted.'**
  String get trendsTextResultsNote;

  /// No description provided for @trendsReadingsHeader.
  ///
  /// In en, this message translates to:
  /// **'Readings'**
  String get trendsReadingsHeader;

  /// No description provided for @trendsNewestFirst.
  ///
  /// In en, this message translates to:
  /// **'Newest first'**
  String get trendsNewestFirst;

  /// No description provided for @trendsReportedLower.
  ///
  /// In en, this message translates to:
  /// **'reported {value}'**
  String trendsReportedLower(String value);

  /// No description provided for @trendsNotPlottedHeader.
  ///
  /// In en, this message translates to:
  /// **'Not plotted'**
  String get trendsNotPlottedHeader;

  /// No description provided for @trendsInspectAsReported.
  ///
  /// In en, this message translates to:
  /// **'As reported'**
  String get trendsInspectAsReported;

  /// No description provided for @trendsInspectAsReportedConverted.
  ///
  /// In en, this message translates to:
  /// **'{value} (converted)'**
  String trendsInspectAsReportedConverted(String value);

  /// No description provided for @trendsInspectLabRange.
  ///
  /// In en, this message translates to:
  /// **'Lab\'s range'**
  String get trendsInspectLabRange;

  /// No description provided for @trendsInspectSource.
  ///
  /// In en, this message translates to:
  /// **'Source'**
  String get trendsInspectSource;

  /// No description provided for @trendsInspectReport.
  ///
  /// In en, this message translates to:
  /// **'Report'**
  String get trendsInspectReport;

  /// No description provided for @trendsInspectOrigin.
  ///
  /// In en, this message translates to:
  /// **'Origin'**
  String get trendsInspectOrigin;

  /// No description provided for @trendsInspectOpenReport.
  ///
  /// In en, this message translates to:
  /// **'Open report'**
  String get trendsInspectOpenReport;

  /// No description provided for @insightsAroundThisTestTitle.
  ///
  /// In en, this message translates to:
  /// **'Around this test'**
  String get insightsAroundThisTestTitle;

  /// No description provided for @insightsCompareWithTitle.
  ///
  /// In en, this message translates to:
  /// **'Compare with'**
  String get insightsCompareWithTitle;

  /// No description provided for @insightsWeightLabel.
  ///
  /// In en, this message translates to:
  /// **'Weight'**
  String get insightsWeightLabel;

  /// No description provided for @insightsHba1cTitle.
  ///
  /// In en, this message translates to:
  /// **'HbA1c and home glucose'**
  String get insightsHba1cTitle;

  /// No description provided for @insightsHba1cEstimateBody.
  ///
  /// In en, this message translates to:
  /// **'Your HbA1c of {percent}% corresponds to an estimated average glucose of {eag}.'**
  String insightsHba1cEstimateBody(String percent, String eag);

  /// No description provided for @insightsHba1cHomeAvgBody.
  ///
  /// In en, this message translates to:
  /// **'Your home readings over the 90 days before averaged {average}, from readings on {days} days.'**
  String insightsHba1cHomeAvgBody(String average, int days);

  /// No description provided for @insightsLabChangeTitle.
  ///
  /// In en, this message translates to:
  /// **'Between your last two tests'**
  String get insightsLabChangeTitle;

  /// No description provided for @insightsDateToDate.
  ///
  /// In en, this message translates to:
  /// **'{start} to {end}'**
  String insightsDateToDate(String start, String end);

  /// No description provided for @insightsValueToValue.
  ///
  /// In en, this message translates to:
  /// **'{previous} to {latest}'**
  String insightsValueToValue(String previous, String latest);

  /// No description provided for @parsingTitle.
  ///
  /// In en, this message translates to:
  /// **'Learned Lab Templates'**
  String get parsingTitle;

  /// No description provided for @parsingResetAll.
  ///
  /// In en, this message translates to:
  /// **'Reset All'**
  String get parsingResetAll;

  /// No description provided for @parsingLoadError.
  ///
  /// In en, this message translates to:
  /// **'Failed to load learned templates: {error}'**
  String parsingLoadError(String error);

  /// No description provided for @parsingEmptySemantics.
  ///
  /// In en, this message translates to:
  /// **'No learned lab templates yet'**
  String get parsingEmptySemantics;

  /// No description provided for @parsingEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No learned lab templates yet'**
  String get parsingEmptyTitle;

  /// No description provided for @parsingEmptySubtitle.
  ///
  /// In en, this message translates to:
  /// **'Confirming a parsed lab report saves its layout here for instant future parsing.'**
  String get parsingEmptySubtitle;

  /// No description provided for @parsingPageLayoutCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 page layout} other{{count} page layouts}}'**
  String parsingPageLayoutCount(int count);

  /// No description provided for @parsingConfirmedSummary.
  ///
  /// In en, this message translates to:
  /// **'{layouts} • Confirmed {count}x'**
  String parsingConfirmedSummary(String layouts, int count);

  /// No description provided for @parsingResetVendorTooltip.
  ///
  /// In en, this message translates to:
  /// **'Reset vendor'**
  String get parsingResetVendorTooltip;

  /// No description provided for @parsingColumnsLabel.
  ///
  /// In en, this message translates to:
  /// **'{delimiter} ({count} cols)'**
  String parsingColumnsLabel(String delimiter, int count);

  /// No description provided for @parsingLayoutMeta.
  ///
  /// In en, this message translates to:
  /// **'Confirmed {count}x • #{hash}'**
  String parsingLayoutMeta(int count, String hash);

  /// No description provided for @parsingRemovePageLayoutTooltip.
  ///
  /// In en, this message translates to:
  /// **'Remove page layout'**
  String get parsingRemovePageLayoutTooltip;

  /// No description provided for @parsingRemovePageLayoutTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove Page Layout'**
  String get parsingRemovePageLayoutTitle;

  /// No description provided for @parsingRemovePageLayoutBody.
  ///
  /// In en, this message translates to:
  /// **'Remove layout #{hash} from {vendor}?'**
  String parsingRemovePageLayoutBody(String hash, String vendor);

  /// No description provided for @parsingRemovedPageLayout.
  ///
  /// In en, this message translates to:
  /// **'Removed page layout from {vendor}.'**
  String parsingRemovedPageLayout(String vendor);

  /// No description provided for @parsingResetVendorTitle.
  ///
  /// In en, this message translates to:
  /// **'Reset Vendor Templates'**
  String get parsingResetVendorTitle;

  /// No description provided for @parsingResetVendorBody.
  ///
  /// In en, this message translates to:
  /// **'Remove all learned page layouts for {vendor}? Future reports will use full parsing until re-confirmed.'**
  String parsingResetVendorBody(String vendor);

  /// No description provided for @parsingRemovedVendor.
  ///
  /// In en, this message translates to:
  /// **'Removed templates for {vendor}.'**
  String parsingRemovedVendor(String vendor);

  /// No description provided for @parsingResetAllTitle.
  ///
  /// In en, this message translates to:
  /// **'Reset All Templates'**
  String get parsingResetAllTitle;

  /// No description provided for @parsingResetAllBody.
  ///
  /// In en, this message translates to:
  /// **'Clear all learned lab layout templates? Future reports will be parsed from scratch until re-confirmed.'**
  String get parsingResetAllBody;

  /// No description provided for @parsingClearedAll.
  ///
  /// In en, this message translates to:
  /// **'Cleared all learned lab templates.'**
  String get parsingClearedAll;

  /// No description provided for @importReadyToReview.
  ///
  /// In en, this message translates to:
  /// **'Lab report ready to review'**
  String get importReadyToReview;

  /// No description provided for @importProcessingDefault.
  ///
  /// In en, this message translates to:
  /// **'Processing lab report'**
  String get importProcessingDefault;

  /// No description provided for @importView.
  ///
  /// In en, this message translates to:
  /// **'View'**
  String get importView;

  /// No description provided for @importCheckResultTitle.
  ///
  /// In en, this message translates to:
  /// **'Check result'**
  String get importCheckResultTitle;

  /// No description provided for @importFlaggedPosition.
  ///
  /// In en, this message translates to:
  /// **'{position} of {total} flagged'**
  String importFlaggedPosition(int position, int total);

  /// No description provided for @importFlaggedTotal.
  ///
  /// In en, this message translates to:
  /// **'{total} flagged'**
  String importFlaggedTotal(int total);

  /// No description provided for @importSaveMatchError.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save the match'**
  String get importSaveMatchError;

  /// No description provided for @importDiscardChangesTitle.
  ///
  /// In en, this message translates to:
  /// **'Discard changes?'**
  String get importDiscardChangesTitle;

  /// No description provided for @importKeepEditingLower.
  ///
  /// In en, this message translates to:
  /// **'Keep editing'**
  String get importKeepEditingLower;

  /// No description provided for @importSaveOrDiscardHint.
  ///
  /// In en, this message translates to:
  /// **'Save or discard changes to move on'**
  String get importSaveOrDiscardHint;

  /// No description provided for @importPreviousFlaggedTooltip.
  ///
  /// In en, this message translates to:
  /// **'Previous flagged'**
  String get importPreviousFlaggedTooltip;

  /// No description provided for @importNextFlaggedTooltip.
  ///
  /// In en, this message translates to:
  /// **'Next flagged'**
  String get importNextFlaggedTooltip;

  /// No description provided for @importAccept.
  ///
  /// In en, this message translates to:
  /// **'Accept'**
  String get importAccept;

  /// No description provided for @importKeepSeparate.
  ///
  /// In en, this message translates to:
  /// **'Keep separate'**
  String get importKeepSeparate;

  /// No description provided for @importApprove.
  ///
  /// In en, this message translates to:
  /// **'Approve'**
  String get importApprove;

  /// No description provided for @importSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get importSave;

  /// No description provided for @importTypeNumeric.
  ///
  /// In en, this message translates to:
  /// **'Numeric'**
  String get importTypeNumeric;

  /// No description provided for @importTypeQualitative.
  ///
  /// In en, this message translates to:
  /// **'Text / Qualitative'**
  String get importTypeQualitative;

  /// No description provided for @importTestNameRequiredLabel.
  ///
  /// In en, this message translates to:
  /// **'Test Name *'**
  String get importTestNameRequiredLabel;

  /// No description provided for @importTestNameEmptyError.
  ///
  /// In en, this message translates to:
  /// **'Please enter a test name.'**
  String get importTestNameEmptyError;

  /// No description provided for @importValueRequiredLabel.
  ///
  /// In en, this message translates to:
  /// **'Value *'**
  String get importValueRequiredLabel;

  /// No description provided for @importRequiredError.
  ///
  /// In en, this message translates to:
  /// **'Required'**
  String get importRequiredError;

  /// No description provided for @importInvalidNumberError.
  ///
  /// In en, this message translates to:
  /// **'Invalid number'**
  String get importInvalidNumberError;

  /// No description provided for @importUnitLabel.
  ///
  /// In en, this message translates to:
  /// **'Unit'**
  String get importUnitLabel;

  /// No description provided for @importRefLowLabel.
  ///
  /// In en, this message translates to:
  /// **'Ref Low'**
  String get importRefLowLabel;

  /// No description provided for @importRefHighLabel.
  ///
  /// In en, this message translates to:
  /// **'Ref High'**
  String get importRefHighLabel;

  /// No description provided for @importRefHighRangeError.
  ///
  /// In en, this message translates to:
  /// **'Must be >= Ref Low'**
  String get importRefHighRangeError;

  /// No description provided for @importRefTextOptionalLabel.
  ///
  /// In en, this message translates to:
  /// **'Reference Text (Optional)'**
  String get importRefTextOptionalLabel;

  /// No description provided for @importResultRequiredLabel.
  ///
  /// In en, this message translates to:
  /// **'Result *'**
  String get importResultRequiredLabel;

  /// No description provided for @importResultEmptyError.
  ///
  /// In en, this message translates to:
  /// **'Please enter a result.'**
  String get importResultEmptyError;

  /// No description provided for @importExpectedOptionalLabel.
  ///
  /// In en, this message translates to:
  /// **'Expected / Reference (Optional)'**
  String get importExpectedOptionalLabel;

  /// No description provided for @importSourcePageLabel.
  ///
  /// In en, this message translates to:
  /// **'Source Page'**
  String get importSourcePageLabel;

  /// No description provided for @importPageNumber.
  ///
  /// In en, this message translates to:
  /// **'Page {page}'**
  String importPageNumber(int page);

  /// No description provided for @importAddTestResultTitle.
  ///
  /// In en, this message translates to:
  /// **'Add Test Result'**
  String get importAddTestResultTitle;

  /// No description provided for @importEditTestResultTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit Test Result'**
  String get importEditTestResultTitle;

  /// No description provided for @importAddResult.
  ///
  /// In en, this message translates to:
  /// **'Add Result'**
  String get importAddResult;

  /// No description provided for @importApplyChanges.
  ///
  /// In en, this message translates to:
  /// **'Apply Changes'**
  String get importApplyChanges;

  /// No description provided for @importMatchedTo.
  ///
  /// In en, this message translates to:
  /// **'Matched to {name}'**
  String importMatchedTo(String name);

  /// No description provided for @importMatchedToWithCode.
  ///
  /// In en, this message translates to:
  /// **'Matched to {name} ({code})'**
  String importMatchedToWithCode(String name, String code);

  /// No description provided for @importWillRemove.
  ///
  /// In en, this message translates to:
  /// **'Will remove'**
  String get importWillRemove;

  /// No description provided for @importChooseMatch.
  ///
  /// In en, this message translates to:
  /// **'Choose match'**
  String get importChooseMatch;

  /// No description provided for @importCheckValue.
  ///
  /// In en, this message translates to:
  /// **'Check value'**
  String get importCheckValue;

  /// No description provided for @importUndo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get importUndo;

  /// No description provided for @importCheck.
  ///
  /// In en, this message translates to:
  /// **'Check'**
  String get importCheck;

  /// No description provided for @importRemoveResultTooltip.
  ///
  /// In en, this message translates to:
  /// **'Remove result'**
  String get importRemoveResultTooltip;

  /// No description provided for @importMissingValue.
  ///
  /// In en, this message translates to:
  /// **'Missing value'**
  String get importMissingValue;

  /// No description provided for @importAiPickSuffix.
  ///
  /// In en, this message translates to:
  /// **'{label} · AI pick'**
  String importAiPickSuffix(String label);

  /// No description provided for @importLooksLikeSingle.
  ///
  /// In en, this message translates to:
  /// **'Looks like: {label}'**
  String importLooksLikeSingle(String label);

  /// No description provided for @importLooksLikePrefix.
  ///
  /// In en, this message translates to:
  /// **'Looks like:'**
  String get importLooksLikePrefix;

  /// No description provided for @importChangeMatchSemantics.
  ///
  /// In en, this message translates to:
  /// **'Change match for {testName}'**
  String importChangeMatchSemantics(String testName);

  /// No description provided for @importChange.
  ///
  /// In en, this message translates to:
  /// **'Change'**
  String get importChange;

  /// No description provided for @importSourcePdfTitle.
  ///
  /// In en, this message translates to:
  /// **'Source PDF'**
  String get importSourcePdfTitle;

  /// No description provided for @importCancelTooltip.
  ///
  /// In en, this message translates to:
  /// **'Cancel import'**
  String get importCancelTooltip;

  /// No description provided for @importReviewTitle.
  ///
  /// In en, this message translates to:
  /// **'Review Lab Report'**
  String get importReviewTitle;

  /// No description provided for @importReviewForProfile.
  ///
  /// In en, this message translates to:
  /// **'For {name}'**
  String importReviewForProfile(String name);

  /// No description provided for @importSourceAction.
  ///
  /// In en, this message translates to:
  /// **'Source'**
  String get importSourceAction;

  /// No description provided for @importPreparingPdf.
  ///
  /// In en, this message translates to:
  /// **'Preparing PDF...'**
  String get importPreparingPdf;

  /// No description provided for @importUnableToExtractTitle.
  ///
  /// In en, this message translates to:
  /// **'Unable to Extract Results'**
  String get importUnableToExtractTitle;

  /// No description provided for @importCouldNotReadPdf.
  ///
  /// In en, this message translates to:
  /// **'Could not read results from this PDF.'**
  String get importCouldNotReadPdf;

  /// No description provided for @importChooseAnotherPdf.
  ///
  /// In en, this message translates to:
  /// **'Choose Another PDF'**
  String get importChooseAnotherPdf;

  /// No description provided for @importEnterManually.
  ///
  /// In en, this message translates to:
  /// **'Enter Results Manually'**
  String get importEnterManually;

  /// No description provided for @importTestResultsHeader.
  ///
  /// In en, this message translates to:
  /// **'Test Results ({count})'**
  String importTestResultsHeader(int count);

  /// No description provided for @importNoResultsYetTitle.
  ///
  /// In en, this message translates to:
  /// **'No test results yet'**
  String get importNoResultsYetTitle;

  /// No description provided for @importNoResultsYetSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Tap Add Result above to enter values from your lab report.'**
  String get importNoResultsYetSubtitle;

  /// No description provided for @importKeepOriginalPdfTitle.
  ///
  /// In en, this message translates to:
  /// **'Keep original PDF'**
  String get importKeepOriginalPdfTitle;

  /// No description provided for @importKeepOriginalPdfSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Save a compressed copy of this PDF with the report'**
  String get importKeepOriginalPdfSubtitle;

  /// No description provided for @importAccuracyDisclaimer.
  ///
  /// In en, this message translates to:
  /// **'Automated extraction can make mistakes — check every value against your original report before saving.'**
  String get importAccuracyDisclaimer;

  /// No description provided for @importReportDetailsTitle.
  ///
  /// In en, this message translates to:
  /// **'Report Details'**
  String get importReportDetailsTitle;

  /// No description provided for @importReportTitleRequiredLabel.
  ///
  /// In en, this message translates to:
  /// **'Report Title *'**
  String get importReportTitleRequiredLabel;

  /// No description provided for @importVendorNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Lab / Source Name'**
  String get importVendorNameLabel;

  /// No description provided for @importReportDateRequiredLabel.
  ///
  /// In en, this message translates to:
  /// **'Report Date *'**
  String get importReportDateRequiredLabel;

  /// No description provided for @importClearReportDateTooltip.
  ///
  /// In en, this message translates to:
  /// **'Clear report date'**
  String get importClearReportDateTooltip;

  /// No description provided for @importConfirmAndSave.
  ///
  /// In en, this message translates to:
  /// **'Confirm & Save'**
  String get importConfirmAndSave;

  /// No description provided for @backupPassphraseTooShort.
  ///
  /// In en, this message translates to:
  /// **'Choose a backup passphrase of at least 8 characters.'**
  String get backupPassphraseTooShort;

  /// No description provided for @backupPassphrasesMismatch.
  ///
  /// In en, this message translates to:
  /// **'Backup passphrases do not match.'**
  String get backupPassphrasesMismatch;

  /// No description provided for @backupCreationCancelled.
  ///
  /// In en, this message translates to:
  /// **'Backup creation cancelled.'**
  String get backupCreationCancelled;

  /// No description provided for @backupSavedStatus.
  ///
  /// In en, this message translates to:
  /// **'Saved backup ({path}): {profiles}, {reports}, {metrics}, {pdfs}.'**
  String backupSavedStatus(
    String path,
    String profiles,
    String reports,
    String metrics,
    String pdfs,
  );

  /// No description provided for @backupCreatedStatus.
  ///
  /// In en, this message translates to:
  /// **'Created backup ({size}): {profiles}, {reports}, {metrics}.'**
  String backupCreatedStatus(
    String size,
    String profiles,
    String reports,
    String metrics,
  );

  /// No description provided for @backupPdfCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 PDF} other{{count} PDFs}}'**
  String backupPdfCount(int count);

  /// No description provided for @backupEnterPassphraseFirst.
  ///
  /// In en, this message translates to:
  /// **'Enter your backup passphrase first.'**
  String get backupEnterPassphraseFirst;

  /// No description provided for @backupPickerUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Backup file picker is unavailable on this platform.'**
  String get backupPickerUnavailable;

  /// No description provided for @backupReplaceAllTitle.
  ///
  /// In en, this message translates to:
  /// **'Replace all existing records?'**
  String get backupReplaceAllTitle;

  /// No description provided for @backupReplaceAllBody.
  ///
  /// In en, this message translates to:
  /// **'Replace All deletes every profile, report, and reading currently on this device and replaces them with the backup file.'**
  String get backupReplaceAllBody;

  /// No description provided for @backupReplaceAll.
  ///
  /// In en, this message translates to:
  /// **'Replace All'**
  String get backupReplaceAll;

  /// No description provided for @backupRestoreCancelled.
  ///
  /// In en, this message translates to:
  /// **'Restore cancelled.'**
  String get backupRestoreCancelled;

  /// No description provided for @backupRestoredStatus.
  ///
  /// In en, this message translates to:
  /// **'Restored {fileName}: {profiles}, {reports}, {metrics}, {pdfs}.'**
  String backupRestoredStatus(
    String fileName,
    String profiles,
    String reports,
    String metrics,
    String pdfs,
  );

  /// No description provided for @backupFhirExportedStatus.
  ///
  /// In en, this message translates to:
  /// **'Exported FHIR R4 file ({path}): {reports}, {metrics}.'**
  String backupFhirExportedStatus(String path, String reports, String metrics);

  /// No description provided for @backupFhirExportCancelled.
  ///
  /// In en, this message translates to:
  /// **'FHIR export cancelled.'**
  String get backupFhirExportCancelled;

  /// No description provided for @backupFhirExportUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Unable to export FHIR R4 file on this device.'**
  String get backupFhirExportUnavailable;

  /// No description provided for @backupInvalidUtf8Json.
  ///
  /// In en, this message translates to:
  /// **'Selected file is not valid UTF-8 JSON.'**
  String get backupInvalidUtf8Json;

  /// No description provided for @backupImportCancelled.
  ///
  /// In en, this message translates to:
  /// **'Import cancelled.'**
  String get backupImportCancelled;

  /// No description provided for @backupFhirImportedStatus.
  ///
  /// In en, this message translates to:
  /// **'Imported FHIR records: {profiles}, {reports}, {metrics} ({skipped} existing skipped).'**
  String backupFhirImportedStatus(
    String profiles,
    String reports,
    String metrics,
    int skipped,
  );

  /// No description provided for @backupPasteFhirTitle.
  ///
  /// In en, this message translates to:
  /// **'Import FHIR R4 JSON'**
  String get backupPasteFhirTitle;

  /// No description provided for @backupPasteFhirConfirm.
  ///
  /// In en, this message translates to:
  /// **'Import'**
  String get backupPasteFhirConfirm;

  /// No description provided for @backupPasteFhirHint.
  ///
  /// In en, this message translates to:
  /// **'Paste a FHIR R4 Bundle JSON document'**
  String get backupPasteFhirHint;

  /// No description provided for @backupIllustrationSemantics.
  ///
  /// In en, this message translates to:
  /// **'Encrypted backup and offline transfer'**
  String get backupIllustrationSemantics;

  /// No description provided for @backupCreateCardTitle.
  ///
  /// In en, this message translates to:
  /// **'Create Encrypted Backup'**
  String get backupCreateCardTitle;

  /// No description provided for @backupCreateCardSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Save all family profiles, reports, and lab results in a passphrase-protected backup file.'**
  String get backupCreateCardSubtitle;

  /// No description provided for @backupIncludePdfsTitle.
  ///
  /// In en, this message translates to:
  /// **'Include original PDFs'**
  String get backupIncludePdfsTitle;

  /// No description provided for @backupIncludePdfsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Keep PDF attachments inside the backup file'**
  String get backupIncludePdfsSubtitle;

  /// No description provided for @backupPassphraseLabel.
  ///
  /// In en, this message translates to:
  /// **'Backup passphrase'**
  String get backupPassphraseLabel;

  /// No description provided for @backupPassphraseHelper.
  ///
  /// In en, this message translates to:
  /// **'At least 8 characters'**
  String get backupPassphraseHelper;

  /// No description provided for @backupShowPassphraseTooltip.
  ///
  /// In en, this message translates to:
  /// **'Show passphrase'**
  String get backupShowPassphraseTooltip;

  /// No description provided for @backupHidePassphraseTooltip.
  ///
  /// In en, this message translates to:
  /// **'Hide passphrase'**
  String get backupHidePassphraseTooltip;

  /// No description provided for @backupConfirmPassphraseLabel.
  ///
  /// In en, this message translates to:
  /// **'Confirm passphrase'**
  String get backupConfirmPassphraseLabel;

  /// No description provided for @backupCreateFileButton.
  ///
  /// In en, this message translates to:
  /// **'Create Backup File'**
  String get backupCreateFileButton;

  /// No description provided for @backupRestoreCardTitle.
  ///
  /// In en, this message translates to:
  /// **'Restore from Backup'**
  String get backupRestoreCardTitle;

  /// No description provided for @backupRestoreCardSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Choose how restored records combine with data already on this device.'**
  String get backupRestoreCardSubtitle;

  /// No description provided for @backupModeMerge.
  ///
  /// In en, this message translates to:
  /// **'Merge'**
  String get backupModeMerge;

  /// No description provided for @backupModeOverwrite.
  ///
  /// In en, this message translates to:
  /// **'Overwrite'**
  String get backupModeOverwrite;

  /// No description provided for @backupSelectFileButton.
  ///
  /// In en, this message translates to:
  /// **'Select Backup File'**
  String get backupSelectFileButton;

  /// No description provided for @backupFhirCardTitle.
  ///
  /// In en, this message translates to:
  /// **'FHIR R4 Health Records'**
  String get backupFhirCardTitle;

  /// No description provided for @backupFhirCardSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Export or import standard HL7 FHIR R4 bundles for interoperability with clinics and other apps.'**
  String get backupFhirCardSubtitle;

  /// No description provided for @backupExportFhirButton.
  ///
  /// In en, this message translates to:
  /// **'Export FHIR'**
  String get backupExportFhirButton;

  /// No description provided for @backupImportFhirButton.
  ///
  /// In en, this message translates to:
  /// **'Import FHIR'**
  String get backupImportFhirButton;

  /// No description provided for @cloudBackupEarlierTitle.
  ///
  /// In en, this message translates to:
  /// **'Earlier backup'**
  String get cloudBackupEarlierTitle;

  /// No description provided for @cloudBackupFromDateTitle.
  ///
  /// In en, this message translates to:
  /// **'Backup from {date}'**
  String cloudBackupFromDateTitle(String date);

  /// No description provided for @cloudBackupPassphraseTooShort.
  ///
  /// In en, this message translates to:
  /// **'The passphrase needs at least 8 characters.'**
  String get cloudBackupPassphraseTooShort;

  /// No description provided for @cloudBackupPassphrasesMismatch.
  ///
  /// In en, this message translates to:
  /// **'The passphrases do not match.'**
  String get cloudBackupPassphrasesMismatch;

  /// No description provided for @cloudBackupPassphraseSaved.
  ///
  /// In en, this message translates to:
  /// **'Backup passphrase saved.'**
  String get cloudBackupPassphraseSaved;

  /// No description provided for @cloudBackupDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete backup?'**
  String get cloudBackupDeleteTitle;

  /// No description provided for @cloudBackupDeleteBody.
  ///
  /// In en, this message translates to:
  /// **'This deletes the backup file on this phone. Your phone removes its cloud copy at its next backup, and a new file appears at the next change.'**
  String get cloudBackupDeleteBody;

  /// No description provided for @cloudBackupDeleteButton.
  ///
  /// In en, this message translates to:
  /// **'Delete backup'**
  String get cloudBackupDeleteButton;

  /// No description provided for @cloudBackupDeleteError.
  ///
  /// In en, this message translates to:
  /// **'Unable to delete backup.'**
  String get cloudBackupDeleteError;

  /// No description provided for @cloudBackupDeleteEarlierTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete this backup?'**
  String get cloudBackupDeleteEarlierTitle;

  /// No description provided for @cloudBackupDeleteEarlierBody.
  ///
  /// In en, this message translates to:
  /// **'This can\'t be undone.'**
  String get cloudBackupDeleteEarlierBody;

  /// No description provided for @cloudBackupRestoredEarlier.
  ///
  /// In en, this message translates to:
  /// **'Restored {title}.'**
  String cloudBackupRestoredEarlier(String title);

  /// No description provided for @cloudBackupWrongPassphrase.
  ///
  /// In en, this message translates to:
  /// **'That passphrase doesn\'t open this backup'**
  String get cloudBackupWrongPassphrase;

  /// No description provided for @cloudBackupOverviewBody.
  ///
  /// In en, this message translates to:
  /// **'Your records are backed up automatically in an encrypted file. Only your backup passphrase opens it. The file leaves out original PDFs and settings, and your phone uploads it with its own backup.'**
  String get cloudBackupOverviewBody;

  /// No description provided for @cloudBackupChangePassphrase.
  ///
  /// In en, this message translates to:
  /// **'Change passphrase'**
  String get cloudBackupChangePassphrase;

  /// No description provided for @cloudBackupSetPassphraseTitle.
  ///
  /// In en, this message translates to:
  /// **'Set a backup passphrase'**
  String get cloudBackupSetPassphraseTitle;

  /// No description provided for @cloudBackupUpdateButton.
  ///
  /// In en, this message translates to:
  /// **'Update'**
  String get cloudBackupUpdateButton;

  /// No description provided for @cloudBackupSaveButton.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get cloudBackupSaveButton;

  /// No description provided for @cloudBackupPhoneBackupNote.
  ///
  /// In en, this message translates to:
  /// **'Your phone\'s own backup must be on for the file to reach the cloud.'**
  String get cloudBackupPhoneBackupNote;

  /// No description provided for @cloudBackupOpenSettingsButton.
  ///
  /// In en, this message translates to:
  /// **'Open backup settings'**
  String get cloudBackupOpenSettingsButton;

  /// No description provided for @cloudBackupIcloudInstructions.
  ///
  /// In en, this message translates to:
  /// **'Settings › your name › iCloud › iCloud Backup'**
  String get cloudBackupIcloudInstructions;

  /// No description provided for @cloudBackupAndroidLimitWarning.
  ///
  /// In en, this message translates to:
  /// **'Backup is larger than Android\'s 25 MB limit, so Android won\'t upload it.'**
  String get cloudBackupAndroidLimitWarning;

  /// No description provided for @cloudBackupEarlierSectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Earlier backups'**
  String get cloudBackupEarlierSectionTitle;

  /// No description provided for @cloudBackupRestoreButton.
  ///
  /// In en, this message translates to:
  /// **'Restore'**
  String get cloudBackupRestoreButton;

  /// No description provided for @cloudBackupRestoreEarlierDialogTitle.
  ///
  /// In en, this message translates to:
  /// **'Restore your records from an earlier backup?'**
  String get cloudBackupRestoreEarlierDialogTitle;

  /// No description provided for @cloudBackupThisPassphraseLabel.
  ///
  /// In en, this message translates to:
  /// **'This backup\'s passphrase'**
  String get cloudBackupThisPassphraseLabel;

  /// No description provided for @restoreError.
  ///
  /// In en, this message translates to:
  /// **'Could not restore the backup. Try again.'**
  String get restoreError;

  /// No description provided for @restoreStartFreshError.
  ///
  /// In en, this message translates to:
  /// **'Could not start fresh. Try again.'**
  String get restoreStartFreshError;

  /// No description provided for @restoreFromDatePrompt.
  ///
  /// In en, this message translates to:
  /// **'Restore your records from {date}?'**
  String restoreFromDatePrompt(String date);

  /// No description provided for @restoreStartFreshButton.
  ///
  /// In en, this message translates to:
  /// **'Start fresh'**
  String get restoreStartFreshButton;

  /// No description provided for @healthSyncSyncedWithIssues.
  ///
  /// In en, this message translates to:
  /// **'Synced with {count, plural, =1{1 issue} other{{count} issues}}.'**
  String healthSyncSyncedWithIssues(int count);

  /// No description provided for @healthSyncCompleteDuplicates.
  ///
  /// In en, this message translates to:
  /// **'Sync complete ({count, plural, =1{1 duplicate} other{{count} duplicates}} skipped).'**
  String healthSyncCompleteDuplicates(int count);

  /// No description provided for @healthSyncComplete.
  ///
  /// In en, this message translates to:
  /// **'Sync complete.'**
  String get healthSyncComplete;

  /// No description provided for @healthSyncNotConfigured.
  ///
  /// In en, this message translates to:
  /// **'Health Sync is not configured on this device.'**
  String get healthSyncNotConfigured;

  /// No description provided for @healthSyncSectionMetrics.
  ///
  /// In en, this message translates to:
  /// **'Health Metrics'**
  String get healthSyncSectionMetrics;

  /// No description provided for @healthSyncSectionClinical.
  ///
  /// In en, this message translates to:
  /// **'Clinical Records'**
  String get healthSyncSectionClinical;

  /// No description provided for @healthSyncStatusConnected.
  ///
  /// In en, this message translates to:
  /// **'Connected'**
  String get healthSyncStatusConnected;

  /// No description provided for @healthSyncStatusNotInstalled.
  ///
  /// In en, this message translates to:
  /// **'Not installed'**
  String get healthSyncStatusNotInstalled;

  /// No description provided for @healthSyncStatusUpdateRequired.
  ///
  /// In en, this message translates to:
  /// **'Update required'**
  String get healthSyncStatusUpdateRequired;

  /// No description provided for @healthSyncStatusUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Unavailable'**
  String get healthSyncStatusUnavailable;

  /// No description provided for @healthSyncNotSyncedYet.
  ///
  /// In en, this message translates to:
  /// **'Not synced yet'**
  String get healthSyncNotSyncedYet;

  /// No description provided for @healthSyncLastSyncedSummary.
  ///
  /// In en, this message translates to:
  /// **'Last synced {timestamp} • {imported} imported, {exported} exported{extra}'**
  String healthSyncLastSyncedSummary(
    String timestamp,
    int imported,
    int exported,
    String extra,
  );

  /// No description provided for @healthSyncUpdatedSuffix.
  ///
  /// In en, this message translates to:
  /// **', {count} updated'**
  String healthSyncUpdatedSuffix(int count);

  /// No description provided for @healthSyncDeletedSuffix.
  ///
  /// In en, this message translates to:
  /// **', {count} deleted'**
  String healthSyncDeletedSuffix(int count);

  /// No description provided for @healthSyncSyncing.
  ///
  /// In en, this message translates to:
  /// **'Syncing…'**
  String get healthSyncSyncing;

  /// No description provided for @healthSyncSyncNow.
  ///
  /// In en, this message translates to:
  /// **'Sync Now'**
  String get healthSyncSyncNow;

  /// No description provided for @healthSyncGrantPermissions.
  ///
  /// In en, this message translates to:
  /// **'Grant Permissions'**
  String get healthSyncGrantPermissions;

  /// No description provided for @healthSyncGuidanceNotInstalled.
  ///
  /// In en, this message translates to:
  /// **'{platform} is not installed on this device. Install {platform} from the app store to sync vitals and activity.'**
  String healthSyncGuidanceNotInstalled(String platform);

  /// No description provided for @healthSyncGuidanceUpdateRequired.
  ///
  /// In en, this message translates to:
  /// **'{platform} needs an update before {appName} can sync health metrics.'**
  String healthSyncGuidanceUpdateRequired(String platform, String appName);

  /// No description provided for @healthSyncGuidanceUnsupported.
  ///
  /// In en, this message translates to:
  /// **'{platform} is unavailable on this device.'**
  String healthSyncGuidanceUnsupported(String platform);

  /// No description provided for @healthSyncAllMetricsTitle.
  ///
  /// In en, this message translates to:
  /// **'All metrics'**
  String get healthSyncAllMetricsTitle;

  /// No description provided for @healthSyncAllMetricsImporting.
  ///
  /// In en, this message translates to:
  /// **'{enabled} of {total} importing'**
  String healthSyncAllMetricsImporting(int enabled, int total);

  /// No description provided for @healthSyncAllMetricsBoth.
  ///
  /// In en, this message translates to:
  /// **'{importing} of {totalImport} importing • {exporting} of {totalExport} exporting'**
  String healthSyncAllMetricsBoth(
    int importing,
    int totalImport,
    int exporting,
    int totalExport,
  );

  /// No description provided for @healthSyncImportAll.
  ///
  /// In en, this message translates to:
  /// **'Import all'**
  String get healthSyncImportAll;

  /// No description provided for @healthSyncExportAll.
  ///
  /// In en, this message translates to:
  /// **'Export all'**
  String get healthSyncExportAll;

  /// No description provided for @healthSyncChipFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed'**
  String get healthSyncChipFailed;

  /// No description provided for @healthSyncChipPermissionNeeded.
  ///
  /// In en, this message translates to:
  /// **'Permission needed'**
  String get healthSyncChipPermissionNeeded;

  /// No description provided for @healthSyncAppleReadHint.
  ///
  /// In en, this message translates to:
  /// **'No new data from Apple Health. If you expected some, check that reading is allowed in Settings > Health > Data Access & Devices > {appName}.'**
  String healthSyncAppleReadHint(String appName);

  /// No description provided for @healthSyncImport.
  ///
  /// In en, this message translates to:
  /// **'Import'**
  String get healthSyncImport;

  /// No description provided for @healthSyncExport.
  ///
  /// In en, this message translates to:
  /// **'Export'**
  String get healthSyncExport;

  /// No description provided for @healthSyncImportOnly.
  ///
  /// In en, this message translates to:
  /// **'Import only'**
  String get healthSyncImportOnly;

  /// No description provided for @healthSyncMenstruationPrivacyNote.
  ///
  /// In en, this message translates to:
  /// **'Used only to show the cycle day next to hormone and iron results. Stays on this device.'**
  String get healthSyncMenstruationPrivacyNote;

  /// No description provided for @healthSyncClinicalHookSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Read clinical FHIR observations when supported by your device'**
  String get healthSyncClinicalHookSubtitle;

  /// No description provided for @healthSyncBackfillTitle.
  ///
  /// In en, this message translates to:
  /// **'Sync history from'**
  String get healthSyncBackfillTitle;

  /// No description provided for @healthSyncBackfillSheetTitle.
  ///
  /// In en, this message translates to:
  /// **'How far back to sync?'**
  String get healthSyncBackfillSheetTitle;

  /// No description provided for @healthSyncBackfillSheetSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Choose how much past health data to import. Expanding this range backfills older records on the next sync.'**
  String get healthSyncBackfillSheetSubtitle;

  /// No description provided for @healthSyncBackfillEarliestReport.
  ///
  /// In en, this message translates to:
  /// **'Earliest imported report'**
  String get healthSyncBackfillEarliestReport;

  /// No description provided for @healthSyncBackfillEarliestReportDate.
  ///
  /// In en, this message translates to:
  /// **'Earliest imported report ({date})'**
  String healthSyncBackfillEarliestReportDate(String date);

  /// No description provided for @healthSyncBackfillEarliestReportFallback.
  ///
  /// In en, this message translates to:
  /// **'Earliest imported report (last 1 year until a report is imported)'**
  String get healthSyncBackfillEarliestReportFallback;

  /// No description provided for @healthSyncBackfillDays90.
  ///
  /// In en, this message translates to:
  /// **'Last 90 days'**
  String get healthSyncBackfillDays90;

  /// No description provided for @healthSyncBackfillOneYear.
  ///
  /// In en, this message translates to:
  /// **'Last 1 year'**
  String get healthSyncBackfillOneYear;

  /// No description provided for @healthSyncBackfillTwoYears.
  ///
  /// In en, this message translates to:
  /// **'Last 2 years'**
  String get healthSyncBackfillTwoYears;

  /// No description provided for @healthSyncBackfillAllAvailable.
  ///
  /// In en, this message translates to:
  /// **'All available history'**
  String get healthSyncBackfillAllAvailable;

  /// No description provided for @healthSyncBackfillCustomDate.
  ///
  /// In en, this message translates to:
  /// **'Custom start date'**
  String get healthSyncBackfillCustomDate;

  /// No description provided for @healthSyncBackfillSinceDate.
  ///
  /// In en, this message translates to:
  /// **'Since {date}'**
  String healthSyncBackfillSinceDate(String date);

  /// No description provided for @qrReceiveTitle.
  ///
  /// In en, this message translates to:
  /// **'Receive via QR'**
  String get qrReceiveTitle;

  /// No description provided for @qrReceiveScannerError.
  ///
  /// In en, this message translates to:
  /// **'Scanner error: {error}'**
  String qrReceiveScannerError(String error);

  /// No description provided for @qrReceiveImportedSummary.
  ///
  /// In en, this message translates to:
  /// **'Imported {profiles}, {reports}, {metrics}.'**
  String qrReceiveImportedSummary(
    String profiles,
    String reports,
    String metrics,
  );

  /// No description provided for @qrReceivePasteTitle.
  ///
  /// In en, this message translates to:
  /// **'Paste QR Frame'**
  String get qrReceivePasteTitle;

  /// No description provided for @qrReceivePasteConfirm.
  ///
  /// In en, this message translates to:
  /// **'Ingest'**
  String get qrReceivePasteConfirm;

  /// No description provided for @qrReceivePasteHint.
  ///
  /// In en, this message translates to:
  /// **'Paste one or more VAQR1 frame lines'**
  String get qrReceivePasteHint;

  /// No description provided for @qrReceiveCameraActive.
  ///
  /// In en, this message translates to:
  /// **'Camera scanner active — hold steady over the sender\'s QR screen'**
  String get qrReceiveCameraActive;

  /// No description provided for @qrReceiveWaiting.
  ///
  /// In en, this message translates to:
  /// **'Waiting for QR transfer frames'**
  String get qrReceiveWaiting;

  /// No description provided for @qrReceiveProgress.
  ///
  /// In en, this message translates to:
  /// **'{received} of {total, plural, =1{1 frame} other{{total} frames}} received'**
  String qrReceiveProgress(int received, int total);

  /// No description provided for @qrReceiveNoFrames.
  ///
  /// In en, this message translates to:
  /// **'No frames received yet'**
  String get qrReceiveNoFrames;

  /// No description provided for @qrReceiveFrameReceivedSemantics.
  ///
  /// In en, this message translates to:
  /// **'Frame {index} received'**
  String qrReceiveFrameReceivedSemantics(int index);

  /// No description provided for @qrReceiveFramePendingSemantics.
  ///
  /// In en, this message translates to:
  /// **'Frame {index} pending'**
  String qrReceiveFramePendingSemantics(int index);

  /// No description provided for @qrReceivePasteButton.
  ///
  /// In en, this message translates to:
  /// **'Paste Frame Text'**
  String get qrReceivePasteButton;

  /// No description provided for @qrReceiveActiveProfile.
  ///
  /// In en, this message translates to:
  /// **'Active profile'**
  String get qrReceiveActiveProfile;

  /// No description provided for @qrReceiveReadyToImport.
  ///
  /// In en, this message translates to:
  /// **'Ready to Import'**
  String get qrReceiveReadyToImport;

  /// No description provided for @qrReceiveProfileLine.
  ///
  /// In en, this message translates to:
  /// **'Profile: {names}'**
  String qrReceiveProfileLine(String names);

  /// No description provided for @qrReceiveBundleCounts.
  ///
  /// In en, this message translates to:
  /// **'{reports} · {metrics}'**
  String qrReceiveBundleCounts(String reports, String metrics);

  /// No description provided for @qrReceiveLabMetricCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 lab metric} other{{count} lab metrics}}'**
  String qrReceiveLabMetricCount(int count);

  /// No description provided for @qrReceiveImportRecords.
  ///
  /// In en, this message translates to:
  /// **'Import Records'**
  String get qrReceiveImportRecords;

  /// No description provided for @qrSendSharingOffline.
  ///
  /// In en, this message translates to:
  /// **'Sharing {name}\'s health records offline'**
  String qrSendSharingOffline(String name);

  /// No description provided for @qrSendInstructions.
  ///
  /// In en, this message translates to:
  /// **'Point the receiving phone camera at this screen until all frames complete.'**
  String get qrSendInstructions;

  /// No description provided for @qrSendFrameCounter.
  ///
  /// In en, this message translates to:
  /// **'Frame {current} of {total}'**
  String qrSendFrameCounter(int current, int total);

  /// No description provided for @qrSendPreviousFrameTooltip.
  ///
  /// In en, this message translates to:
  /// **'Previous frame'**
  String get qrSendPreviousFrameTooltip;

  /// No description provided for @qrSendNextFrameTooltip.
  ///
  /// In en, this message translates to:
  /// **'Next frame'**
  String get qrSendNextFrameTooltip;

  /// No description provided for @qrSendPause.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get qrSendPause;

  /// No description provided for @qrSendPlay.
  ///
  /// In en, this message translates to:
  /// **'Play'**
  String get qrSendPlay;

  /// No description provided for @qrSendSpeedSlow.
  ///
  /// In en, this message translates to:
  /// **'Slow'**
  String get qrSendSpeedSlow;

  /// No description provided for @qrSendSpeedNormal.
  ///
  /// In en, this message translates to:
  /// **'Normal'**
  String get qrSendSpeedNormal;

  /// No description provided for @qrSendSpeedFast.
  ///
  /// In en, this message translates to:
  /// **'Fast'**
  String get qrSendSpeedFast;

  /// No description provided for @explanationsExplainReport.
  ///
  /// In en, this message translates to:
  /// **'Explain this report'**
  String get explanationsExplainReport;

  /// No description provided for @explanationsUnableToExplain.
  ///
  /// In en, this message translates to:
  /// **'Unable to load report summary right now.'**
  String get explanationsUnableToExplain;

  /// No description provided for @explanationsReportSummaryTitle.
  ///
  /// In en, this message translates to:
  /// **'Report summary'**
  String get explanationsReportSummaryTitle;

  /// No description provided for @explanationsStatusUrgent.
  ///
  /// In en, this message translates to:
  /// **'Prompt review'**
  String get explanationsStatusUrgent;

  /// No description provided for @explanationsStatusReview.
  ///
  /// In en, this message translates to:
  /// **'Needs review'**
  String get explanationsStatusReview;

  /// No description provided for @explanationsStatusInRange.
  ///
  /// In en, this message translates to:
  /// **'All in range'**
  String get explanationsStatusInRange;

  /// No description provided for @explanationsStatusOverview.
  ///
  /// In en, this message translates to:
  /// **'Overview'**
  String get explanationsStatusOverview;

  /// No description provided for @explanationsShowMoreHighlights.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Show 1 more point} other{Show {count} more points}}'**
  String explanationsShowMoreHighlights(int count);

  /// No description provided for @explanationsShowFewerHighlights.
  ///
  /// In en, this message translates to:
  /// **'Show fewer'**
  String get explanationsShowFewerHighlights;

  /// No description provided for @explanationsPillNotableShifts.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 in-range shift} other{{count} in-range shifts}}'**
  String explanationsPillNotableShifts(int count);

  /// No description provided for @explanationsPillImproved.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 back in range} other{{count} back in range}}'**
  String explanationsPillImproved(int count);

  /// No description provided for @explanationsPillMissingRanges.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 missing range} other{{count} missing ranges}}'**
  String explanationsPillMissingRanges(int count);

  /// No description provided for @explanationsDisclaimer.
  ///
  /// In en, this message translates to:
  /// **'This is not medical advice. Consult your doctor.'**
  String get explanationsDisclaimer;

  /// No description provided for @explanationsWhatMeasuresTitle.
  ///
  /// In en, this message translates to:
  /// **'What this test measures'**
  String get explanationsWhatMeasuresTitle;

  /// No description provided for @explanationsYourResultTitle.
  ///
  /// In en, this message translates to:
  /// **'Your result'**
  String get explanationsYourResultTitle;

  /// No description provided for @explanationsWhatResultsMeanTitle.
  ///
  /// In en, this message translates to:
  /// **'What results can mean'**
  String get explanationsWhatResultsMeanTitle;

  /// No description provided for @explanationsResultLowRange.
  ///
  /// In en, this message translates to:
  /// **'Your result is {value}, below the reference range of {range}.'**
  String explanationsResultLowRange(String value, String range);

  /// No description provided for @explanationsResultHighRange.
  ///
  /// In en, this message translates to:
  /// **'Your result is {value}, above the reference range of {range}.'**
  String explanationsResultHighRange(String value, String range);

  /// No description provided for @explanationsResultNormalRange.
  ///
  /// In en, this message translates to:
  /// **'Your result is {value}, within the reference range of {range}.'**
  String explanationsResultNormalRange(String value, String range);

  /// No description provided for @explanationsResultLow.
  ///
  /// In en, this message translates to:
  /// **'Your result is {value}, which is below the lab\'s reference range.'**
  String explanationsResultLow(String value);

  /// No description provided for @explanationsResultHigh.
  ///
  /// In en, this message translates to:
  /// **'Your result is {value}, which is above the lab\'s reference range.'**
  String explanationsResultHigh(String value);

  /// No description provided for @explanationsResultAbnormal.
  ///
  /// In en, this message translates to:
  /// **'Your result is {value}, which the lab flagged as outside the reference range.'**
  String explanationsResultAbnormal(String value);

  /// No description provided for @explanationsResultNormal.
  ///
  /// In en, this message translates to:
  /// **'Your result is {value}, which the lab marked as normal.'**
  String explanationsResultNormal(String value);

  /// No description provided for @explanationsResultUnknown.
  ///
  /// In en, this message translates to:
  /// **'Your result is {value}.'**
  String explanationsResultUnknown(String value);

  /// No description provided for @explanationsMedlinePlusAttribution.
  ///
  /// In en, this message translates to:
  /// **'Source: MedlinePlus, National Library of Medicine'**
  String get explanationsMedlinePlusAttribution;

  /// No description provided for @pdfReportLoadOptionsError.
  ///
  /// In en, this message translates to:
  /// **'Unable to load report options: {error}'**
  String pdfReportLoadOptionsError(String error);

  /// No description provided for @pdfReportExportingFor.
  ///
  /// In en, this message translates to:
  /// **'Exporting for {name}'**
  String pdfReportExportingFor(String name);

  /// No description provided for @pdfReportSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Combines lab PDFs, medical devices, and health platform vitals with normalized units and full provenance.'**
  String get pdfReportSubtitle;

  /// No description provided for @pdfReportFormatSection.
  ///
  /// In en, this message translates to:
  /// **'Report Format'**
  String get pdfReportFormatSection;

  /// No description provided for @pdfReportModeLatestSnapshot.
  ///
  /// In en, this message translates to:
  /// **'Latest Snapshot'**
  String get pdfReportModeLatestSnapshot;

  /// No description provided for @pdfReportModeTrendSummary.
  ///
  /// In en, this message translates to:
  /// **'Trend Summary'**
  String get pdfReportModeTrendSummary;

  /// No description provided for @pdfReportDateRangeSection.
  ///
  /// In en, this message translates to:
  /// **'Date Range'**
  String get pdfReportDateRangeSection;

  /// No description provided for @pdfReportRangeLast30Days.
  ///
  /// In en, this message translates to:
  /// **'Last 30 Days'**
  String get pdfReportRangeLast30Days;

  /// No description provided for @pdfReportRangeLast90Days.
  ///
  /// In en, this message translates to:
  /// **'Last 90 Days'**
  String get pdfReportRangeLast90Days;

  /// No description provided for @pdfReportRangeLast6Months.
  ///
  /// In en, this message translates to:
  /// **'Last 6 Months'**
  String get pdfReportRangeLast6Months;

  /// No description provided for @pdfReportRangeLast12Months.
  ///
  /// In en, this message translates to:
  /// **'Last 12 Months'**
  String get pdfReportRangeLast12Months;

  /// No description provided for @pdfReportRangeAllTime.
  ///
  /// In en, this message translates to:
  /// **'All Time'**
  String get pdfReportRangeAllTime;

  /// No description provided for @pdfReportRangeCustom.
  ///
  /// In en, this message translates to:
  /// **'Custom'**
  String get pdfReportRangeCustom;

  /// No description provided for @pdfReportRangeCustomFormatted.
  ///
  /// In en, this message translates to:
  /// **'Custom ({start} - {end})'**
  String pdfReportRangeCustomFormatted(String start, String end);

  /// No description provided for @pdfReportIncludedSourcesSection.
  ///
  /// In en, this message translates to:
  /// **'Included Sources'**
  String get pdfReportIncludedSourcesSection;

  /// No description provided for @pdfReportOutOfRangeOnlyTitle.
  ///
  /// In en, this message translates to:
  /// **'Out-of-range metrics only'**
  String get pdfReportOutOfRangeOnlyTitle;

  /// No description provided for @pdfReportOutOfRangeOnlySubtitle.
  ///
  /// In en, this message translates to:
  /// **'Focus the report on flagged or abnormal findings'**
  String get pdfReportOutOfRangeOnlySubtitle;

  /// No description provided for @pdfReportMetricsAll.
  ///
  /// In en, this message translates to:
  /// **'Metrics (All {count})'**
  String pdfReportMetricsAll(int count);

  /// No description provided for @pdfReportMetricsSelected.
  ///
  /// In en, this message translates to:
  /// **'Metrics ({count} selected)'**
  String pdfReportMetricsSelected(int count);

  /// No description provided for @pdfReportSelectAll.
  ///
  /// In en, this message translates to:
  /// **'Select all'**
  String get pdfReportSelectAll;

  /// No description provided for @pdfReportGenerating.
  ///
  /// In en, this message translates to:
  /// **'Generating...'**
  String get pdfReportGenerating;

  /// No description provided for @pdfReportGenerateButton.
  ///
  /// In en, this message translates to:
  /// **'Generate PDF'**
  String get pdfReportGenerateButton;

  /// No description provided for @pdfReportPageCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 page} other{{count} pages}}'**
  String pdfReportPageCount(int count);

  /// No description provided for @pdfReportSaveButton.
  ///
  /// In en, this message translates to:
  /// **'Save PDF'**
  String get pdfReportSaveButton;

  /// No description provided for @pdfReportShareButton.
  ///
  /// In en, this message translates to:
  /// **'Share PDF'**
  String get pdfReportShareButton;

  /// No description provided for @pdfReportSummaryLine.
  ///
  /// In en, this message translates to:
  /// **'{pages} · {size} · {metrics} · {sources}'**
  String pdfReportSummaryLine(
    String pages,
    String size,
    String metrics,
    String sources,
  );

  /// No description provided for @visitPrepCardSubtitle.
  ///
  /// In en, this message translates to:
  /// **'What changed and questions for your doctor'**
  String get visitPrepCardSubtitle;

  /// No description provided for @visitPrepLoadError.
  ///
  /// In en, this message translates to:
  /// **'Unable to prepare a visit right now.'**
  String get visitPrepLoadError;

  /// No description provided for @visitPrepChangeDateTooltip.
  ///
  /// In en, this message translates to:
  /// **'Change visit date'**
  String get visitPrepChangeDateTooltip;

  /// No description provided for @visitPrepVisitHeader.
  ///
  /// In en, this message translates to:
  /// **'Visit {date}'**
  String visitPrepVisitHeader(String date);

  /// No description provided for @visitPrepChangePeriodTooltip.
  ///
  /// In en, this message translates to:
  /// **'Change period'**
  String get visitPrepChangePeriodTooltip;

  /// No description provided for @visitPrepToday.
  ///
  /// In en, this message translates to:
  /// **'today'**
  String get visitPrepToday;

  /// No description provided for @visitPrepReasonSinceLast.
  ///
  /// In en, this message translates to:
  /// **' (since your last prepared visit)'**
  String get visitPrepReasonSinceLast;

  /// No description provided for @visitPrepReasonFirstVisit.
  ///
  /// In en, this message translates to:
  /// **' (the last 6 months)'**
  String get visitPrepReasonFirstVisit;

  /// No description provided for @visitPrepCovers.
  ///
  /// In en, this message translates to:
  /// **'Covers {start} – {end}{reason}'**
  String visitPrepCovers(String start, String end, String reason);

  /// No description provided for @visitPrepSavedVisitsTitle.
  ///
  /// In en, this message translates to:
  /// **'Saved visits'**
  String get visitPrepSavedVisitsTitle;

  /// No description provided for @visitPrepNewVisitButton.
  ///
  /// In en, this message translates to:
  /// **'New visit'**
  String get visitPrepNewVisitButton;

  /// No description provided for @visitPrepSavedVisitTitle.
  ///
  /// In en, this message translates to:
  /// **'Visit on {date}'**
  String visitPrepSavedVisitTitle(String date);

  /// No description provided for @visitPrepSavedVisitSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Covering {start} – {end}'**
  String visitPrepSavedVisitSubtitle(String start, String end);

  /// No description provided for @visitPrepWhatChangedTitle.
  ///
  /// In en, this message translates to:
  /// **'What changed'**
  String get visitPrepWhatChangedTitle;

  /// No description provided for @visitPrepSummaryTitle.
  ///
  /// In en, this message translates to:
  /// **'Visit summary'**
  String get visitPrepSummaryTitle;

  /// No description provided for @visitPrepSummaryChangedCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 change} other{{count} changes}}'**
  String visitPrepSummaryChangedCount(int count);

  /// No description provided for @visitPrepSummaryQuestionsCount.
  ///
  /// In en, this message translates to:
  /// **'{selected} of {total} questions'**
  String visitPrepSummaryQuestionsCount(int selected, int total);

  /// No description provided for @visitPrepShowMoreChanges.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Show 1 more change} other{Show {count} more changes}}'**
  String visitPrepShowMoreChanges(int count);

  /// No description provided for @visitPrepShowFewerChanges.
  ///
  /// In en, this message translates to:
  /// **'Show fewer'**
  String get visitPrepShowFewerChanges;

  /// No description provided for @visitPrepPillHba1cGap.
  ///
  /// In en, this message translates to:
  /// **'HbA1c vs home glucose'**
  String get visitPrepPillHba1cGap;

  /// No description provided for @visitPrepPillTrends.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 trend to watch} other{{count} trends to watch}}'**
  String visitPrepPillTrends(int count);

  /// No description provided for @visitPrepEditQuestionTooltip.
  ///
  /// In en, this message translates to:
  /// **'Edit question'**
  String get visitPrepEditQuestionTooltip;

  /// No description provided for @visitPrepQuestionKindLabChange.
  ///
  /// In en, this message translates to:
  /// **'Lab change'**
  String get visitPrepQuestionKindLabChange;

  /// No description provided for @visitPrepQuestionKindFollowUp.
  ///
  /// In en, this message translates to:
  /// **'Follow-up'**
  String get visitPrepQuestionKindFollowUp;

  /// No description provided for @visitPrepQuestionKindHomeTrend.
  ///
  /// In en, this message translates to:
  /// **'Home trend'**
  String get visitPrepQuestionKindHomeTrend;

  /// No description provided for @visitPrepQuestionKindGlucoseCheck.
  ///
  /// In en, this message translates to:
  /// **'Glucose check'**
  String get visitPrepQuestionKindGlucoseCheck;

  /// No description provided for @visitPrepQuestionKindTrend.
  ///
  /// In en, this message translates to:
  /// **'In-range trend'**
  String get visitPrepQuestionKindTrend;

  /// No description provided for @visitPrepQuestionKindBetweenVisits.
  ///
  /// In en, this message translates to:
  /// **'Between visits'**
  String get visitPrepQuestionKindBetweenVisits;

  /// No description provided for @visitPrepQuestionKindTrackingGap.
  ///
  /// In en, this message translates to:
  /// **'Tracking gap'**
  String get visitPrepQuestionKindTrackingGap;

  /// No description provided for @visitPrepQuestionKindRoutine.
  ///
  /// In en, this message translates to:
  /// **'Routine'**
  String get visitPrepQuestionKindRoutine;

  /// No description provided for @visitPrepQuestionKindCustom.
  ///
  /// In en, this message translates to:
  /// **'Your question'**
  String get visitPrepQuestionKindCustom;

  /// No description provided for @visitPrepBetweenVisitsTitle.
  ///
  /// In en, this message translates to:
  /// **'Between visits'**
  String get visitPrepBetweenVisitsTitle;

  /// No description provided for @visitPrepDayCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 day} other{{count} days}}'**
  String visitPrepDayCount(int count);

  /// No description provided for @visitPrepSameEveryDay.
  ///
  /// In en, this message translates to:
  /// **'Same every day'**
  String get visitPrepSameEveryDay;

  /// No description provided for @visitPrepQuestionsTitle.
  ///
  /// In en, this message translates to:
  /// **'Questions for my doctor'**
  String get visitPrepQuestionsTitle;

  /// No description provided for @visitPrepQuestionsHint.
  ///
  /// In en, this message translates to:
  /// **'Tap to cross off · long-press to edit'**
  String get visitPrepQuestionsHint;

  /// No description provided for @visitPrepAddQuestionHint.
  ///
  /// In en, this message translates to:
  /// **'Add your own question'**
  String get visitPrepAddQuestionHint;

  /// No description provided for @visitPrepAddQuestionTooltip.
  ///
  /// In en, this message translates to:
  /// **'Add question'**
  String get visitPrepAddQuestionTooltip;

  /// No description provided for @visitPrepIncludedInPdf.
  ///
  /// In en, this message translates to:
  /// **'Included in PDF'**
  String get visitPrepIncludedInPdf;

  /// No description provided for @visitPrepLeftOutOfPdf.
  ///
  /// In en, this message translates to:
  /// **'Left out of PDF'**
  String get visitPrepLeftOutOfPdf;

  /// No description provided for @visitPrepNotesTitle.
  ///
  /// In en, this message translates to:
  /// **'My notes'**
  String get visitPrepNotesTitle;

  /// No description provided for @visitPrepNotesPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Notes stay on this device.'**
  String get visitPrepNotesPrivacy;

  /// No description provided for @visitPrepNotesHint.
  ///
  /// In en, this message translates to:
  /// **'Anything you want to remember to say'**
  String get visitPrepNotesHint;

  /// No description provided for @visitPrepExportPdfButton.
  ///
  /// In en, this message translates to:
  /// **'Export PDF'**
  String get visitPrepExportPdfButton;

  /// No description provided for @visitPrepShareButton.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get visitPrepShareButton;

  /// No description provided for @visitPrepDisclaimer.
  ///
  /// In en, this message translates to:
  /// **'For personal visit preparation only — not medical advice or diagnosis. Discuss your results with your healthcare provider.'**
  String get visitPrepDisclaimer;

  /// No description provided for @nlgListPair.
  ///
  /// In en, this message translates to:
  /// **'{first} and {second}'**
  String nlgListPair(String first, String second);

  /// No description provided for @nlgListSeries.
  ///
  /// In en, this message translates to:
  /// **'{head}, and {last}'**
  String nlgListSeries(String head, String last);

  /// No description provided for @nlgValueSpan.
  ///
  /// In en, this message translates to:
  /// **'{prev} to {curr}'**
  String nlgValueSpan(String prev, String curr);

  /// No description provided for @nlgRangeLay.
  ///
  /// In en, this message translates to:
  /// **'{kind, select, upperInc{normal {limit} or below} upperExc{normal under {limit}} lowerInc{normal {limit} or above} lowerExc{normal over {limit}} pair{normal {low}–{high}} other{normal {fallback}}}'**
  String nlgRangeLay(
    String kind,
    String limit,
    String low,
    String high,
    String fallback,
  );

  /// No description provided for @nlgAreaLabel.
  ///
  /// In en, this message translates to:
  /// **'{areaKey, select, cardiacMarkers{heart markers} renalFiltration{kidney function} electrolyteFluid{electrolyte levels} hematologicCells{blood cell levels} glycemicControl{blood sugar} hepaticFunction{liver tests} lipidMetabolism{cholesterol levels} thyroidRegulation{thyroid tests} urinaryFindings{urine test results} coagulation{clotting tests} inflammationMarkers{inflammation tests} ironStudies{iron levels} vitaminsNutrients{vitamin levels} pancreaticEnzymes{pancreas enzymes} uricAcid{uric acid} metabolicMarkers{metabolic tests} otherClinical{other lab results} labResults{lab results} hemoglobin{hemoglobin} whiteBloodCells{white blood cells} platelets{platelets} triglycerides{triglycerides} lipidLevels{cholesterol and triglycerides} lipidLevelsCompact{blood lipids} cholesterol{cholesterol levels} hba1c{HbA1c} bloodGlucose{blood glucose} other{{custom}}}'**
  String nlgAreaLabel(String areaKey, String custom);

  /// No description provided for @nlgAreaOtherPrefix.
  ///
  /// In en, this message translates to:
  /// **'other {area}'**
  String nlgAreaOtherPrefix(String area);

  /// No description provided for @nlgTopicFrame.
  ///
  /// In en, this message translates to:
  /// **'{cause, select, cardiacMarkers{Heart tests:} renalFiltration{Kidney tests:} electrolyteFluid{Electrolytes:} hematologicCells{Blood cell levels:} glycemicControl{Blood sugar:} hepaticFunction{Liver tests:} lipidMetabolism{Cholesterol:} lipids{Cholesterol and triglycerides:} triglycerides{Triglycerides:} thyroidRegulation{Thyroid tests:} urinaryFindings{Urine tests:} coagulation{Clotting tests:} inflammationMarkers{Inflammation tests:} ironStudies{Iron tests:} vitaminsNutrients{Vitamin levels:} pancreaticEnzymes{Pancreas enzymes:} uricAcid{Uric acid:} metabolicMarkers{Metabolic tests:} other{Other lab results:}}'**
  String nlgTopicFrame(String cause);

  /// No description provided for @nlgReportEmptySummary.
  ///
  /// In en, this message translates to:
  /// **'No lab results were recorded in this report.'**
  String get nlgReportEmptySummary;

  /// No description provided for @nlgReportUnknownOnlySummary.
  ///
  /// In en, this message translates to:
  /// **'Reference ranges were missing, so range status could not be checked.'**
  String get nlgReportUnknownOnlySummary;

  /// No description provided for @nlgReportNormalWithUnknownSummary.
  ///
  /// In en, this message translates to:
  /// **'{normalCount, plural, =1{1 result is} other{{normalCount} results are}} within range, while {unknownCount, plural, =1{1 lacked a range} other{{unknownCount} lacked ranges}}.'**
  String nlgReportNormalWithUnknownSummary(int normalCount, int unknownCount);

  /// No description provided for @nlgReportNonActionableOnlyWithNormalAndUnknown.
  ///
  /// In en, this message translates to:
  /// **'{normalCount, plural, =1{1 result is} other{{normalCount} results are}} within range, {unknownCount, plural, =1{1 lacked a range} other{{unknownCount} lacked ranges}}, and {noteCount, plural, =1{a non-urgent note is} other{non-urgent notes are}} listed below.'**
  String nlgReportNonActionableOnlyWithNormalAndUnknown(
    int normalCount,
    int unknownCount,
    int noteCount,
  );

  /// No description provided for @nlgReportNonActionableOnlyWithUnknown.
  ///
  /// In en, this message translates to:
  /// **'{unknownCount, plural, =1{1 result lacked a range} other{{unknownCount} results lacked ranges}}; {noteCount, plural, =1{a non-urgent note is} other{non-urgent notes are}} listed below.'**
  String nlgReportNonActionableOnlyWithUnknown(int unknownCount, int noteCount);

  /// No description provided for @nlgReportNonActionableOnlyWithNormal.
  ///
  /// In en, this message translates to:
  /// **'{normalCount, plural, =1{The other result is within range} other{All other {normalCount} results are within range}}; {noteCount, plural, =1{a non-urgent note is} other{non-urgent notes are}} listed below.'**
  String nlgReportNonActionableOnlyWithNormal(int normalCount, int noteCount);

  /// No description provided for @nlgReportNonActionableOnlySummary.
  ///
  /// In en, this message translates to:
  /// **'No results needed action; {noteCount, plural, =1{a non-urgent note is} other{non-urgent notes are}} listed below.'**
  String nlgReportNonActionableOnlySummary(int noteCount);

  /// No description provided for @nlgReportNonActionableWithImprovedSummary.
  ///
  /// In en, this message translates to:
  /// **'No results needed action; {noteCount, plural, =1{a non-urgent note is} other{non-urgent notes are}} listed below. {improvedCount, plural, =1{A previously out-of-range result returned to normal.} other{Previously out-of-range results returned to normal.}}{unknownCount, plural, =0{} =1{ 1 result lacked a range.} other{ {unknownCount} results lacked ranges.}}'**
  String nlgReportNonActionableWithImprovedSummary(
    int noteCount,
    int improvedCount,
    int unknownCount,
  );

  /// No description provided for @nlgReportUnknownWithImprovedNoNormal.
  ///
  /// In en, this message translates to:
  /// **'Reference ranges were missing, so range status could not be checked. {improvedCount, plural, =1{A previously out-of-range result returned to normal.} other{Previously out-of-range results returned to normal.}}'**
  String nlgReportUnknownWithImprovedNoNormal(int improvedCount);

  /// No description provided for @nlgReportUnknownWithImprovedSummary.
  ///
  /// In en, this message translates to:
  /// **'{normalCount, plural, =1{1 result is} other{{normalCount} results are}} within range, while {unknownCount, plural, =1{1 lacked a range} other{{unknownCount} lacked ranges}}. {improvedCount, plural, =1{A previously out-of-range result returned to normal.} other{Previously out-of-range results returned to normal.}}'**
  String nlgReportUnknownWithImprovedSummary(
    int normalCount,
    int unknownCount,
    int improvedCount,
  );

  /// No description provided for @nlgReportCriticalSummary.
  ///
  /// In en, this message translates to:
  /// **'Urgent consultation needed — {areas} {number, select, many{are} other{is}} {direction, select, low{critically low} high{critically high} other{critically outside range}}{extraCount, plural, =0{} =1{, with another area outside range below} other{, with other areas outside range below}}.'**
  String nlgReportCriticalSummary(
    String areas,
    String number,
    String direction,
    int extraCount,
  );

  /// No description provided for @nlgReportCriticalAreasMore.
  ///
  /// In en, this message translates to:
  /// **'{areas}, and other areas'**
  String nlgReportCriticalAreasMore(String areas);

  /// No description provided for @nlgReportOutsideSummary.
  ///
  /// In en, this message translates to:
  /// **'{areas} {qualMode, select, qual{{number, select, many{were} other{was}} abnormal} other{{number, select, many{are} other{is}} outside range}} — review with your doctor.'**
  String nlgReportOutsideSummary(String areas, String qualMode, String number);

  /// No description provided for @nlgReportImprovedSummarySolo.
  ///
  /// In en, this message translates to:
  /// **'A result that was previously outside range is back to normal.'**
  String get nlgReportImprovedSummarySolo;

  /// No description provided for @nlgReportImprovedSummaryMulti.
  ///
  /// In en, this message translates to:
  /// **'{improvedCount, plural, =1{A result that was previously outside range is back to normal; all {totalCount} results are in range.} other{Previously out-of-range results are back to normal; all {totalCount} results are in range.}}'**
  String nlgReportImprovedSummaryMulti(int improvedCount, int totalCount);

  /// No description provided for @nlgReportNotableShiftSummarySingle.
  ///
  /// In en, this message translates to:
  /// **'{totalCount, plural, =1{Your result is within range} other{All {totalCount} results are within range}}, though {metric} shifted close to the {edge, select, lower{lower} other{upper}} limit.'**
  String nlgReportNotableShiftSummarySingle(
    int totalCount,
    String metric,
    String edge,
  );

  /// No description provided for @nlgReportNotableShiftSummaryMulti.
  ///
  /// In en, this message translates to:
  /// **'{totalCount, plural, =1{Your result is within range} other{All {totalCount} results are within range}}, though {metrics} shifted close to a range limit.'**
  String nlgReportNotableShiftSummaryMulti(int totalCount, String metrics);

  /// No description provided for @nlgReportNotableShiftSummaryMore.
  ///
  /// In en, this message translates to:
  /// **'{totalCount, plural, =1{Your result is within range} other{All {totalCount} results are within range}}, though {metrics}, and other results shifted close to a range limit.'**
  String nlgReportNotableShiftSummaryMore(int totalCount, String metrics);

  /// No description provided for @nlgReportAllNormalSummary.
  ///
  /// In en, this message translates to:
  /// **'{totalCount, plural, =1{{prior, select, yes{Your result remained within range.} other{Your result is within range.}}} other{All {totalCount} results {prior, select, yes{remained} other{are}} within range.}}'**
  String nlgReportAllNormalSummary(int totalCount, String prior);

  /// No description provided for @nlgReportNoFlagsBullet.
  ///
  /// In en, this message translates to:
  /// **'No results were outside range.'**
  String get nlgReportNoFlagsBullet;

  /// No description provided for @nlgReportNonActionableBullet.
  ///
  /// In en, this message translates to:
  /// **'{reason, select, protectiveHighHdl{Protective {metric} {number, select, many{are} other{is}} above range at {value}{rangeClause}, generally favorable.} lowCreatinine{{metric} {number, select, many{are} other{is}} below range at {value}{rangeClause}, often seen with lower muscle mass — typically non-urgent.} other{{metric} {number, select, many{are} other{is}} slightly {side, select, low{below} other{above}} range at {value}{rangeClause} — typically non-urgent.}}'**
  String nlgReportNonActionableBullet(
    String reason,
    String metric,
    String number,
    String value,
    String rangeClause,
    String side,
  );

  /// No description provided for @nlgReportSingleCriticalQual.
  ///
  /// In en, this message translates to:
  /// **'{subject} tested {value} and {number, select, many{were} other{was}} flagged critical{prevClause}.'**
  String nlgReportSingleCriticalQual(
    String subject,
    String value,
    String number,
    String prevClause,
  );

  /// No description provided for @nlgReportSingleCritical.
  ///
  /// In en, this message translates to:
  /// **'{variant, select, worseningUp{{subject} rose critically high from {span}{rangeClause}.} worseningDown{{subject} dropped critically low from {span}{rangeClause}.} worseningHighDropped{{subject} dropped critically high from {span}{rangeClause}.} worseningLowRose{{subject} rose critically low from {span}{rangeClause}.} partialHigh{{subject} improved from {span}, though still critically high{rangeClause}.} partialLow{{subject} improved from {span}, though still critically low{rangeClause}.} high{{subject} {number, select, many{are} other{is}} critically high at {value}{rangeClause}.} low{{subject} {number, select, many{are} other{is}} critically low at {value}{rangeClause}.} other{{subject} {number, select, many{are} other{is}} critically outside range at {value}{rangeClause}.}}'**
  String nlgReportSingleCritical(
    String variant,
    String subject,
    String number,
    String value,
    String span,
    String rangeClause,
  );

  /// No description provided for @nlgReportSingleUrineQual.
  ///
  /// In en, this message translates to:
  /// **'{variant, select, smallBlood{A small amount of blood was detected in urine{prevClause}.} qtySingle{{value} {analyte} was detected in urine{prevClause}.} qtyPlural{{value} {analyte} were detected in urine{prevClause}.} other{{analyte} tested {value} in urine{prevClause}.}}'**
  String nlgReportSingleUrineQual(
    String variant,
    String value,
    String analyte,
    String prevClause,
  );

  /// No description provided for @nlgReportSingleQual.
  ///
  /// In en, this message translates to:
  /// **'{variant, select, persistent{{subject} remained {value}.} changed{{subject} changed from {prevValue} to {value}.} other{{subject} tested {value}.}}'**
  String nlgReportSingleQual(
    String variant,
    String subject,
    String prevValue,
    String value,
  );

  /// No description provided for @nlgReportSingleNumeric.
  ///
  /// In en, this message translates to:
  /// **'{variant, select, persistentHigh{{subject} stayed above range at {value}{rangeClause}.} persistentLow{{subject} stayed below range at {value}{rangeClause}.} worseningHighFurther{{subject} rose further above range from {span}{rangeClause}.} worseningHigh{{subject} rose above range from {span}{rangeClause}.} worseningLowFurther{{subject} fell further below range from {span}{rangeClause}.} worseningLow{{subject} fell below range from {span}{rangeClause}.} partialHigh{{subject} improved from {span}, still above range{rangeClause}.} partialLow{{subject} improved from {span}, still below range{rangeClause}.} high{{subject} {number, select, many{are} other{is}} above range at {value}{rangeClause}.} low{{subject} {number, select, many{are} other{is}} below range at {value}{rangeClause}.} other{{subject} {number, select, many{are} other{is}} outside range at {value}{rangeClause}.}}'**
  String nlgReportSingleNumeric(
    String variant,
    String subject,
    String number,
    String value,
    String span,
    String rangeClause,
  );

  /// No description provided for @nlgReportBucketClause.
  ///
  /// In en, this message translates to:
  /// **'{severity, select, critical{{items} {number, select, many{are} other{is}} critically {direction, select, high{high} low{low} other{abnormal}}} other{{direction, select, abnormal{{items} {number, select, many{were} other{was}} abnormal} high{{items} {number, select, many{are} other{is}} high} other{{items} {number, select, many{are} other{is}} low}}}}'**
  String nlgReportBucketClause(
    String severity,
    String direction,
    String items,
    String number,
  );

  /// No description provided for @nlgReportUrineTestsSentence.
  ///
  /// In en, this message translates to:
  /// **'{variant, select, tested{Urine tests were {body}.} other{Urine tests {body}.}}'**
  String nlgReportUrineTestsSentence(String variant, String body);

  /// No description provided for @nlgReportClusterBullet.
  ///
  /// In en, this message translates to:
  /// **'{lead} {body}.'**
  String nlgReportClusterBullet(String lead, String body);

  /// No description provided for @nlgReportOverflowBullet.
  ///
  /// In en, this message translates to:
  /// **'{severity, select, critical{Also critically flagged: {items}.} other{Also outside range: {items}.}}'**
  String nlgReportOverflowBullet(String severity, String items);

  /// No description provided for @nlgReportImprovedBulletSolo.
  ///
  /// In en, this message translates to:
  /// **'{variant, select, span{{subject} improved from {span}, back in range.} other{{subject} ({value}) returned to normal.}}'**
  String nlgReportImprovedBulletSolo(
    String variant,
    String subject,
    String span,
    String value,
  );

  /// No description provided for @nlgReportImprovedBulletMulti.
  ///
  /// In en, this message translates to:
  /// **'{items}{moreCount, plural, =0{} other{, and {moreCount} more}} returned to normal.'**
  String nlgReportImprovedBulletMulti(String items, int moreCount);

  /// No description provided for @nlgReportNotableShiftBulletSolo.
  ///
  /// In en, this message translates to:
  /// **'{variant, select, span{{subject} stayed in range, shifting from {span}{rangeClause}.} other{{subject} stayed in range at {value}{rangeClause}.}}'**
  String nlgReportNotableShiftBulletSolo(
    String variant,
    String subject,
    String span,
    String value,
    String rangeClause,
  );

  /// No description provided for @nlgReportNotableShiftBulletMulti.
  ///
  /// In en, this message translates to:
  /// **'{more, select, yes{In-range shifts near limits: {items}, and others.} other{In-range shifts near limits: {items}.}}'**
  String nlgReportNotableShiftBulletMulti(String more, String items);

  /// No description provided for @nlgReportAroundBullet.
  ///
  /// In en, this message translates to:
  /// **'Around this test: {groups}.'**
  String nlgReportAroundBullet(String groups);

  /// No description provided for @nlgAroundWindowTag.
  ///
  /// In en, this message translates to:
  /// **'{windowKind, select, prior7Days{prior 7 days} prior30Days{prior 30 days} within7Days{within 7 days} within30Days{within 30 days} nearest{nearest} drawDay{draw day} other{{rawWindow}}}'**
  String nlgAroundWindowTag(String windowKind, String rawWindow);

  /// No description provided for @nlgAroundMetricLabel.
  ///
  /// In en, this message translates to:
  /// **'{metricKind, select, sleep{sleep} bloodPressure{blood pressure} steps{steps} restingHeartRate{resting heart rate} heartRate{heart rate} oxygenSaturation{oxygen saturation} respiratoryRate{respiratory rate} bloodGlucose{blood glucose} exercise{exercise} weight{weight} cycleDay{cycle day} other{{rawLabel}}}'**
  String nlgAroundMetricLabel(String metricKind, String rawLabel);

  /// No description provided for @nlgVisitExtraSignalTail.
  ///
  /// In en, this message translates to:
  /// **', alongside {extras}'**
  String nlgVisitExtraSignalTail(String extras);

  /// No description provided for @nlgVisitExtraHba1cGap.
  ///
  /// In en, this message translates to:
  /// **'an HbA1c–home glucose gap'**
  String get nlgVisitExtraHba1cGap;

  /// No description provided for @nlgVisitExtraHomeSummary.
  ///
  /// In en, this message translates to:
  /// **'{kind, select, singleWeight{a notable weight change} singleVital{a notable home vital change} singleMeasurement{a notable home measurement change} multiVitals{notable home vital changes} multiMeasurements{notable home health changes} other{notable home vital changes}}'**
  String nlgVisitExtraHomeSummary(String kind);

  /// No description provided for @nlgVisitCriticalSummary.
  ///
  /// In en, this message translates to:
  /// **'Urgent review needed for {areas}{hasOthers, select, yes{, plus other areas outside range} other{}}{extraTail}.'**
  String nlgVisitCriticalSummary(
    String areas,
    String hasOthers,
    String extraTail,
  );

  /// No description provided for @nlgVisitCriticalAreasMore.
  ///
  /// In en, this message translates to:
  /// **'{areas}, and other critical areas'**
  String nlgVisitCriticalAreasMore(String areas);

  /// No description provided for @nlgVisitShiftsAndUnretestedSummary.
  ///
  /// In en, this message translates to:
  /// **'{hasExtra, select, yes{{shiftAreas}, and other areas need review at this visit{extraTail}.} other{{shiftAreas} shifted outside range; earlier {unretAreas} still {unretNumber, select, many{need} other{needs}} follow-up{extraTail}.}}'**
  String nlgVisitShiftsAndUnretestedSummary(
    String hasExtra,
    String shiftAreas,
    String unretAreas,
    String unretNumber,
    String extraTail,
  );

  /// No description provided for @nlgVisitShiftsOnlySummary.
  ///
  /// In en, this message translates to:
  /// **'{hasExtra, select, yes{{areas}, and other areas shifted outside range{extraTail} — review at this visit.} other{{areas} shifted outside range{extraTail} — review at this visit.}}'**
  String nlgVisitShiftsOnlySummary(
    String hasExtra,
    String areas,
    String extraTail,
  );

  /// No description provided for @nlgVisitUnretestedOnlySummary.
  ///
  /// In en, this message translates to:
  /// **'{hasExtra, select, yes{Earlier {areas}, and other areas were outside range and haven\'t been rechecked{extraTail}.} other{Earlier {areas} {number, select, many{were outside range and haven\'t been rechecked} other{was outside range and hasn\'t been rechecked}}{extraTail}.}}'**
  String nlgVisitUnretestedOnlySummary(
    String hasExtra,
    String areas,
    String number,
    String extraTail,
  );

  /// No description provided for @nlgVisitHba1cOnlySummary.
  ///
  /// In en, this message translates to:
  /// **'Your HbA1c and home glucose averages differ — review at this visit.'**
  String get nlgVisitHba1cOnlySummary;

  /// No description provided for @nlgVisitTrendsOnlySummary.
  ///
  /// In en, this message translates to:
  /// **'{labState, select, nonUrgent{Your labs needed no follow-up} outsideNotDue{An out-of-range lab result needs no retest yet} retestedLater{An out-of-range lab result was retested after this period} unranged{Some lab results have no range to compare with} other{Your results stayed in range}}, though {names} shifted — worth watching.'**
  String nlgVisitTrendsOnlySummary(String labState, String names);

  /// No description provided for @nlgVisitHomesOnlySummary.
  ///
  /// In en, this message translates to:
  /// **'{labState, select, nonUrgent{Your labs needed no follow-up} outsideNotDue{An out-of-range lab result needs no retest yet} retestedLater{An out-of-range lab result was retested after this period} unranged{Some lab results have no range to compare with} none{No lab results in this period} other{Your labs stayed in range}}, while {names} shifted — worth talking about.'**
  String nlgVisitHomesOnlySummary(String labState, String names);

  /// No description provided for @nlgVisitQuietSummary.
  ///
  /// In en, this message translates to:
  /// **'{labState, select, nonUrgent{Your labs needed no follow-up since your last visit.} outsideNotDue{An out-of-range lab result needs no retest yet.} retestedLater{An out-of-range lab result was retested after this period.} unranged{Some lab results have no range to compare with.} none{No lab changes in this period.} other{Your lab results stayed steady since your last visit.}}'**
  String nlgVisitQuietSummary(String labState);

  /// No description provided for @nlgVisitSingleCriticalQual.
  ///
  /// In en, this message translates to:
  /// **'{subject} tested {value} and {number, select, many{were} other{was}} flagged critical — do I need urgent follow-up?'**
  String nlgVisitSingleCriticalQual(
    String subject,
    String value,
    String number,
  );

  /// No description provided for @nlgVisitSingleCriticalUrine.
  ///
  /// In en, this message translates to:
  /// **'{base} and flagged critical{prevClause} — do I need urgent follow-up?'**
  String nlgVisitSingleCriticalUrine(String base, String prevClause);

  /// No description provided for @nlgVisitSingleCriticalNumeric.
  ///
  /// In en, this message translates to:
  /// **'{variant, select, worseningUp0{{subject} rose critically high from {span} — do I need urgent follow-up?} worseningUp1{How urgently should we act since {subject} rose critically high from {span}?} worseningDown0{{subject} dropped critically low from {span} — do I need urgent follow-up?} worseningDown1{How urgently should we act since {subject} dropped critically low from {span}?} worseningHighDropped0{{subject} dropped critically high from {span} — do I need urgent follow-up?} worseningHighDropped1{How urgently should we act since {subject} dropped critically high from {span}?} worseningLowRose0{{subject} rose critically low from {span} — do I need urgent follow-up?} worseningLowRose1{How urgently should we act since {subject} rose critically low from {span}?} partialHigh{{subject} improved from {span}, though still critically high — how urgently should we act?} partialLow{{subject} improved from {span}, though still critically low — how urgently should we act?} high0{{subject} {number, select, many{are} other{is}} critically high at {value} — do I need urgent follow-up?} high1{Do I need urgent follow-up for {subject} at {value} (critically high)?} low0{{subject} {number, select, many{are} other{is}} critically low at {value} — do I need urgent follow-up?} low1{Do I need urgent follow-up for {subject} at {value} (critically low)?} other{{subject} {number, select, many{are} other{is}} critically outside range at {value} — do I need urgent follow-up?}}'**
  String nlgVisitSingleCriticalNumeric(
    String variant,
    String subject,
    String number,
    String value,
    String span,
  );

  /// No description provided for @nlgVisitSingleUrine.
  ///
  /// In en, this message translates to:
  /// **'{slot, select, s0{{capBase}{prevClause} — should we check why?} s1{Could we check why {base}{prevClause}?} other{Should we follow up because {base}{prevClause}?}}'**
  String nlgVisitSingleUrine(
    String slot,
    String capBase,
    String base,
    String prevClause,
  );

  /// No description provided for @nlgVisitSingleQual.
  ///
  /// In en, this message translates to:
  /// **'{variant, select, persistent{{subject} remained {value} — should we check why?} changed{{subject} changed from {prevValue} to {value} — should we check why?} other{Should we check why {subject} tested {value}?}}'**
  String nlgVisitSingleQual(
    String variant,
    String subject,
    String prevValue,
    String value,
  );

  /// No description provided for @nlgVisitSingleShiftWorsening.
  ///
  /// In en, this message translates to:
  /// **'{slot, select, up0{{subject} rose {span} — should we follow up?} up1{Could we review {subject}, which rose {span}?} up2{Should we check why {subject} rose {span}?} up3Span{What might explain {subject} rising {span}?} up3Compact{Why did {subject} shift {span}?} down0{{subject} fell {span} — should we follow up?} down1{Could we review {subject}, which fell {span}?} down2{Should we check why {subject} fell {span}?} down3Span{What might explain {subject} dropping {span}?} other{Why did {subject} shift {span}?}}'**
  String nlgVisitSingleShiftWorsening(String slot, String subject, String span);

  /// No description provided for @nlgVisitSingleShiftPartial.
  ///
  /// In en, this message translates to:
  /// **'{slot, select, high0{{subject} improved from {span}, still high — should we follow up?} high1{Since {subject} improved from {span} but {number, select, many{are} other{is}} still high, should we keep checking {number, select, many{them} other{it}}?} low0{{subject} improved from {span}, still low — should we follow up?} other{Since {subject} improved from {span} but {number, select, many{are} other{is}} still low, should we keep checking {number, select, many{them} other{it}}?}}'**
  String nlgVisitSingleShiftPartial(
    String slot,
    String subject,
    String span,
    String number,
  );

  /// No description provided for @nlgVisitSingleShiftDefault.
  ///
  /// In en, this message translates to:
  /// **'{variant, select, persistent{{subject} stayed {side, select, above{above} below{below} other{outside}} range at {value} — should we follow up?} s0{Could we check why {subject} {number, select, many{are} other{is}} {side, select, above{above} below{below} other{outside}} range at {value}?} other{{subject} {number, select, many{are} other{is}} {side, select, above{above} below{below} other{outside}} range at {value} — should we follow up?}}'**
  String nlgVisitSingleShiftDefault(
    String variant,
    String subject,
    String number,
    String side,
    String value,
  );

  /// No description provided for @nlgVisitMultiQuestion.
  ///
  /// In en, this message translates to:
  /// **'{variant, select, critical{{capBody} — do I need urgent follow-up?} s1{Could we review why {body}?} s2{{capBody} — should we look into that?} s3{Should we check why {body}?} tail0{{capBody} — should we follow up?} tail1{{capBody} — should we look into that?} other{{capBody} — should we talk about that?}}'**
  String nlgVisitMultiQuestion(String variant, String capBody, String body);

  /// No description provided for @nlgVisitSingleUnretestedCritical.
  ///
  /// In en, this message translates to:
  /// **'{slot, select, s0{{subject} {clause}{dateClause} — should we recheck {number, select, many{them} other{it}} right away?} other{Do we need to repeat {subject} right away since {number, select, many{they} other{it}} {clause}{dateClause}?}}'**
  String nlgVisitSingleUnretestedCritical(
    String slot,
    String subject,
    String clause,
    String dateClause,
    String number,
  );

  /// No description provided for @nlgVisitSingleUnretestedQual.
  ///
  /// In en, this message translates to:
  /// **'{subject} tested {value} — should we recheck {number, select, many{them} other{it}}?'**
  String nlgVisitSingleUnretestedQual(
    String subject,
    String value,
    String number,
  );

  /// No description provided for @nlgVisitSingleUnretestedNumeric.
  ///
  /// In en, this message translates to:
  /// **'{slot, select, s0{Should we recheck my {side, select, high{high} low{low} other{abnormal}} {metric} ({value})?} s0Compact{Should we recheck my {side, select, high{high} low{low} other{abnormal}} {metric}?} otherCompact{Could we repeat {subject}?} other{Could we repeat {subject}, which {number, select, many{were} other{was}} {side, select, high{high at {value}} low{low at {value}} other{outside range at {value}}}?}}'**
  String nlgVisitSingleUnretestedNumeric(
    String slot,
    String side,
    String metric,
    String value,
    String subject,
    String number,
  );

  /// No description provided for @nlgVisitMultiUnretested.
  ///
  /// In en, this message translates to:
  /// **'{variant, select, critical{{capItems} were critically flagged — should we recheck them right away?} s0{Should we recheck {items}?} other{Could we repeat {items}?}}'**
  String nlgVisitMultiUnretested(String variant, String capItems, String items);

  /// No description provided for @nlgVisitOverflowQuestion.
  ///
  /// In en, this message translates to:
  /// **'{severity, select, critical{Do we also need to urgently check {items}?} other{Could we also check {items}?}}'**
  String nlgVisitOverflowQuestion(String severity, String items);

  /// No description provided for @nlgVisitHba1cQuestion.
  ///
  /// In en, this message translates to:
  /// **'{variant, select, full{My HbA1c of {pct}% points to an average glucose around {eag} {unit}, while my {windowDays}-day home average is {home} {unit} — why might they differ?} other{My HbA1c of {pct}% and {windowDays}-day home glucose average of {home} {unit} differ — why might that be?}}'**
  String nlgVisitHba1cQuestion(
    String variant,
    String pct,
    String eag,
    String home,
    String unit,
    int windowDays,
  );

  /// No description provided for @nlgVisitTrendQuestionSingle.
  ///
  /// In en, this message translates to:
  /// **'{slot, select, s0{My {clause} — is that trend worth watching?} other{Could we talk about my {metric}, which {relClause}?}}'**
  String nlgVisitTrendQuestionSingle(
    String slot,
    String clause,
    String metric,
    String relClause,
  );

  /// No description provided for @nlgVisitTrendQuestionSameDir.
  ///
  /// In en, this message translates to:
  /// **'My {items} {direction, select, up{trended up} down{trended down} other{shifted}} while still in range — is either trend worth watching?'**
  String nlgVisitTrendQuestionSameDir(String items, String direction);

  /// No description provided for @nlgVisitTrendQuestionMixed.
  ///
  /// In en, this message translates to:
  /// **'{variant, select, full{While still in range, {items} — should we keep an eye on either?} other{While still in range, my {items} — should we watch either?}}'**
  String nlgVisitTrendQuestionMixed(String variant, String items);

  /// No description provided for @nlgVisitHomeQuestionSingle.
  ///
  /// In en, this message translates to:
  /// **'{variant, select, benign{{capClause} — does that look good?} s0{{capClause} — should we talk about that?} s1{Could we talk about my {metric}, which {verb}{spanClause}?} other{{capClause} — is that worth discussing?}}'**
  String nlgVisitHomeQuestionSingle(
    String variant,
    String capClause,
    String metric,
    String verb,
    String spanClause,
  );

  /// No description provided for @nlgVisitHomeQuestionMulti.
  ///
  /// In en, this message translates to:
  /// **'{slot, select, s0{{capBody} — should we talk about those?} other{Could we talk about why {body}?}}'**
  String nlgVisitHomeQuestionMulti(String slot, String capBody, String body);

  /// No description provided for @nlgVisitBetweenVisitsQuestion.
  ///
  /// In en, this message translates to:
  /// **'{variant, select, compact{Between visits, how {count, plural, =1{does} other{do}} {items} look?} other{{capItems} between visits — {count, plural, =1{does that} other{do those}} look on track?}}'**
  String nlgVisitBetweenVisitsQuestion(
    String variant,
    String items,
    String capItems,
    int count,
  );

  /// No description provided for @nlgVisitGapQuestion.
  ///
  /// In en, this message translates to:
  /// **'{variant, select, withDate{I haven\'t logged my {metric} since {lastDate} — should I start tracking {number, select, many{them} other{it}} again?} other{I haven\'t logged my {metric} recently — should I start tracking {number, select, many{them} other{it}} again?}}'**
  String nlgVisitGapQuestion(
    String variant,
    String metric,
    String lastDate,
    String number,
  );

  /// No description provided for @nlgVisitRoutineQuestion.
  ///
  /// In en, this message translates to:
  /// **'Are there any routine checks to keep in mind before the next visit?'**
  String get nlgVisitRoutineQuestion;

  /// No description provided for @pdfFooterGeneratedBy.
  ///
  /// In en, this message translates to:
  /// **'Generated by {appName}. Verify clinical decisions against original lab reports.'**
  String pdfFooterGeneratedBy(String appName);

  /// No description provided for @pdfFooterPageOfTotal.
  ///
  /// In en, this message translates to:
  /// **'Page {page} of {total}'**
  String pdfFooterPageOfTotal(int page, int total);

  /// No description provided for @pdfReportRunningHeader.
  ///
  /// In en, this message translates to:
  /// **'PHR | {modeUpper}'**
  String pdfReportRunningHeader(String modeUpper);

  /// No description provided for @pdfReportEyebrow.
  ///
  /// In en, this message translates to:
  /// **'PHR HEALTH SUMMARY'**
  String get pdfReportEyebrow;

  /// No description provided for @pdfReportPeriodLine.
  ///
  /// In en, this message translates to:
  /// **'Period: {range}'**
  String pdfReportPeriodLine(String range);

  /// No description provided for @pdfReportUnitsLine.
  ///
  /// In en, this message translates to:
  /// **'Units: {units}'**
  String pdfReportUnitsLine(String units);

  /// No description provided for @pdfReportGeneratedLine.
  ///
  /// In en, this message translates to:
  /// **'Generated: {date}'**
  String pdfReportGeneratedLine(String date);

  /// No description provided for @pdfReportStatMetrics.
  ///
  /// In en, this message translates to:
  /// **'Metrics'**
  String get pdfReportStatMetrics;

  /// No description provided for @pdfReportStatOutOfRange.
  ///
  /// In en, this message translates to:
  /// **'Out of Range'**
  String get pdfReportStatOutOfRange;

  /// No description provided for @pdfReportStatOutOfRangeLatest.
  ///
  /// In en, this message translates to:
  /// **'Out of Range (Latest)'**
  String get pdfReportStatOutOfRangeLatest;

  /// No description provided for @pdfReportStatTotalReadingsInPeriod.
  ///
  /// In en, this message translates to:
  /// **'{count} total readings in period'**
  String pdfReportStatTotalReadingsInPeriod(int count);

  /// No description provided for @pdfReportStatReadingsInPeriod.
  ///
  /// In en, this message translates to:
  /// **'Readings in Period'**
  String get pdfReportStatReadingsInPeriod;

  /// No description provided for @pdfReportStatLatestReadings.
  ///
  /// In en, this message translates to:
  /// **'Latest Readings'**
  String get pdfReportStatLatestReadings;

  /// No description provided for @pdfReportStatDataSources.
  ///
  /// In en, this message translates to:
  /// **'Data Sources'**
  String get pdfReportStatDataSources;

  /// No description provided for @pdfReportCalloutHeader.
  ///
  /// In en, this message translates to:
  /// **'OUT OF RANGE ({count})'**
  String pdfReportCalloutHeader(int count);

  /// No description provided for @pdfReportOutOfRangeHeading.
  ///
  /// In en, this message translates to:
  /// **'OUT OF RANGE'**
  String get pdfReportOutOfRangeHeading;

  /// No description provided for @pdfReportSourcesHeader.
  ///
  /// In en, this message translates to:
  /// **'DATA SOURCES'**
  String get pdfReportSourcesHeader;

  /// No description provided for @pdfReportColSource.
  ///
  /// In en, this message translates to:
  /// **'Source'**
  String get pdfReportColSource;

  /// No description provided for @pdfReportColType.
  ///
  /// In en, this message translates to:
  /// **'Type'**
  String get pdfReportColType;

  /// No description provided for @pdfReportColReadings.
  ///
  /// In en, this message translates to:
  /// **'Readings'**
  String get pdfReportColReadings;

  /// No description provided for @pdfReportColDateCoverage.
  ///
  /// In en, this message translates to:
  /// **'Date Coverage'**
  String get pdfReportColDateCoverage;

  /// No description provided for @pdfReportColMetric.
  ///
  /// In en, this message translates to:
  /// **'Metric'**
  String get pdfReportColMetric;

  /// No description provided for @pdfReportColLatestValue.
  ///
  /// In en, this message translates to:
  /// **'Latest Value'**
  String get pdfReportColLatestValue;

  /// No description provided for @pdfReportColReference.
  ///
  /// In en, this message translates to:
  /// **'Reference'**
  String get pdfReportColReference;

  /// No description provided for @pdfReportColStatus.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get pdfReportColStatus;

  /// No description provided for @pdfReportColDate.
  ///
  /// In en, this message translates to:
  /// **'Date'**
  String get pdfReportColDate;

  /// No description provided for @pdfReportColValue.
  ///
  /// In en, this message translates to:
  /// **'Value'**
  String get pdfReportColValue;

  /// No description provided for @pdfReportEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No matching results found'**
  String get pdfReportEmptyTitle;

  /// No description provided for @pdfReportEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'No results matched the selected period ({range}), sources, or metrics for {profileName}.'**
  String pdfReportEmptyBody(String range, String profileName);

  /// No description provided for @pdfReportConvertedTo.
  ///
  /// In en, this message translates to:
  /// **'Converted to {unit}'**
  String pdfReportConvertedTo(String unit);

  /// No description provided for @pdfReportShowingLatestReadings.
  ///
  /// In en, this message translates to:
  /// **'Showing latest {shown} of {total} readings:'**
  String pdfReportShowingLatestReadings(int shown, int total);

  /// No description provided for @pdfReportOrigPrefix.
  ///
  /// In en, this message translates to:
  /// **'Orig: {value}'**
  String pdfReportOrigPrefix(String value);

  /// No description provided for @pdfReportStatLatest.
  ///
  /// In en, this message translates to:
  /// **'Latest'**
  String get pdfReportStatLatest;

  /// No description provided for @pdfReportStatMin.
  ///
  /// In en, this message translates to:
  /// **'Min'**
  String get pdfReportStatMin;

  /// No description provided for @pdfReportStatMax.
  ///
  /// In en, this message translates to:
  /// **'Max'**
  String get pdfReportStatMax;

  /// No description provided for @pdfReportStatAvg.
  ///
  /// In en, this message translates to:
  /// **'Avg'**
  String get pdfReportStatAvg;

  /// No description provided for @pdfReportStatVsPrev.
  ///
  /// In en, this message translates to:
  /// **'Vs. Prev'**
  String get pdfReportStatVsPrev;

  /// No description provided for @pdfReportLegendNormalRange.
  ///
  /// In en, this message translates to:
  /// **'Normal range'**
  String get pdfReportLegendNormalRange;

  /// No description provided for @pdfReportLegendNormal.
  ///
  /// In en, this message translates to:
  /// **'Normal'**
  String get pdfReportLegendNormal;

  /// No description provided for @pdfReportLegendOutOfRange.
  ///
  /// In en, this message translates to:
  /// **'Out of range'**
  String get pdfReportLegendOutOfRange;

  /// No description provided for @pdfReportStatusCritHigh.
  ///
  /// In en, this message translates to:
  /// **'Crit High'**
  String get pdfReportStatusCritHigh;

  /// No description provided for @pdfReportStatusCritLow.
  ///
  /// In en, this message translates to:
  /// **'Crit Low'**
  String get pdfReportStatusCritLow;

  /// No description provided for @pdfReportStatusHigh.
  ///
  /// In en, this message translates to:
  /// **'High'**
  String get pdfReportStatusHigh;

  /// No description provided for @pdfReportStatusLow.
  ///
  /// In en, this message translates to:
  /// **'Low'**
  String get pdfReportStatusLow;

  /// No description provided for @pdfReportStatusAbnormal.
  ///
  /// In en, this message translates to:
  /// **'Abnormal'**
  String get pdfReportStatusAbnormal;

  /// No description provided for @pdfReportStatusNormal.
  ///
  /// In en, this message translates to:
  /// **'Normal'**
  String get pdfReportStatusNormal;

  /// No description provided for @pdfReportStatusFlagged.
  ///
  /// In en, this message translates to:
  /// **'Flagged'**
  String get pdfReportStatusFlagged;

  /// No description provided for @pdfReportDobLabel.
  ///
  /// In en, this message translates to:
  /// **'DOB: {dob}'**
  String pdfReportDobLabel(String dob);

  /// No description provided for @pdfReportDobWithAgeLabel.
  ///
  /// In en, this message translates to:
  /// **'DOB: {dob} ({age}y)'**
  String pdfReportDobWithAgeLabel(String dob, int age);

  /// No description provided for @pdfReportDocTitle.
  ///
  /// In en, this message translates to:
  /// **'{appName} {mode} - {profileName}'**
  String pdfReportDocTitle(String appName, String mode, String profileName);

  /// No description provided for @pdfReportGeneratedSuccess.
  ///
  /// In en, this message translates to:
  /// **'Generated {pages}-page {mode} PDF.'**
  String pdfReportGeneratedSuccess(int pages, String mode);

  /// No description provided for @pdfReportSavedTo.
  ///
  /// In en, this message translates to:
  /// **'Saved PDF to {path}.'**
  String pdfReportSavedTo(String path);

  /// No description provided for @pdfReportSaveCancelled.
  ///
  /// In en, this message translates to:
  /// **'Save cancelled.'**
  String get pdfReportSaveCancelled;

  /// No description provided for @pdfReportSharedSheet.
  ///
  /// In en, this message translates to:
  /// **'Opened share sheet for {fileName}.'**
  String pdfReportSharedSheet(String fileName);

  /// No description provided for @pdfReportShareCancelled.
  ///
  /// In en, this message translates to:
  /// **'Share cancelled.'**
  String get pdfReportShareCancelled;

  /// No description provided for @visitPdfDocTitle.
  ///
  /// In en, this message translates to:
  /// **'{appName} visit preparation - {profileName}'**
  String visitPdfDocTitle(String appName, String profileName);

  /// No description provided for @visitPdfEyebrow.
  ///
  /// In en, this message translates to:
  /// **'PHR VISIT PREPARATION'**
  String get visitPdfEyebrow;

  /// No description provided for @visitPdfVisitDateLine.
  ///
  /// In en, this message translates to:
  /// **'Visit date: {date}'**
  String visitPdfVisitDateLine(String date);

  /// No description provided for @visitPdfCoveringLine.
  ///
  /// In en, this message translates to:
  /// **'Covering: {start} - {end}'**
  String visitPdfCoveringLine(String start, String end);

  /// No description provided for @visitPdfSectionNewResults.
  ///
  /// In en, this message translates to:
  /// **'New results outside range'**
  String get visitPdfSectionNewResults;

  /// No description provided for @visitPdfColTest.
  ///
  /// In en, this message translates to:
  /// **'Test'**
  String get visitPdfColTest;

  /// No description provided for @visitPdfColResult.
  ///
  /// In en, this message translates to:
  /// **'Result'**
  String get visitPdfColResult;

  /// No description provided for @visitPdfColRange.
  ///
  /// In en, this message translates to:
  /// **'Range'**
  String get visitPdfColRange;

  /// No description provided for @visitPdfColPrevious.
  ///
  /// In en, this message translates to:
  /// **'Previous'**
  String get visitPdfColPrevious;

  /// No description provided for @visitPdfColLatest.
  ///
  /// In en, this message translates to:
  /// **'Latest'**
  String get visitPdfColLatest;

  /// No description provided for @visitPdfColAverage.
  ///
  /// In en, this message translates to:
  /// **'Average'**
  String get visitPdfColAverage;

  /// No description provided for @visitPdfColMin.
  ///
  /// In en, this message translates to:
  /// **'Min'**
  String get visitPdfColMin;

  /// No description provided for @visitPdfColMax.
  ///
  /// In en, this message translates to:
  /// **'Max'**
  String get visitPdfColMax;

  /// No description provided for @visitPdfColDays.
  ///
  /// In en, this message translates to:
  /// **'Days'**
  String get visitPdfColDays;

  /// No description provided for @visitPdfStatusNoRange.
  ///
  /// In en, this message translates to:
  /// **'No range'**
  String get visitPdfStatusNoRange;

  /// No description provided for @visitPdfStatusCritHigh.
  ///
  /// In en, this message translates to:
  /// **'Critical high'**
  String get visitPdfStatusCritHigh;

  /// No description provided for @visitPdfStatusCritLow.
  ///
  /// In en, this message translates to:
  /// **'Critical low'**
  String get visitPdfStatusCritLow;

  /// No description provided for @visitPdfGapText.
  ///
  /// In en, this message translates to:
  /// **'No {metric} readings since {date}'**
  String visitPdfGapText(String metric, String date);

  /// No description provided for @visitPrepSavedOutcome.
  ///
  /// In en, this message translates to:
  /// **'Visit saved.'**
  String get visitPrepSavedOutcome;

  /// No description provided for @visitPrepSaveError.
  ///
  /// In en, this message translates to:
  /// **'Unable to save this visit. Try again.'**
  String get visitPrepSaveError;

  /// No description provided for @visitPrepShareUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Saving and sharing PDFs is unavailable on this device.'**
  String get visitPrepShareUnavailable;

  /// No description provided for @visitPrepCreatePdfError.
  ///
  /// In en, this message translates to:
  /// **'Unable to create the PDF. Try again.'**
  String get visitPrepCreatePdfError;

  /// No description provided for @visitPrepPdfExportCancelled.
  ///
  /// In en, this message translates to:
  /// **'Visit saved. PDF export cancelled.'**
  String get visitPrepPdfExportCancelled;

  /// No description provided for @visitPrepPdfExported.
  ///
  /// In en, this message translates to:
  /// **'Visit saved and PDF exported.'**
  String get visitPrepPdfExported;

  /// No description provided for @visitPrepPdfExportFailed.
  ///
  /// In en, this message translates to:
  /// **'Visit saved, but the PDF could not be exported: {error}'**
  String visitPrepPdfExportFailed(String error);

  /// No description provided for @visitPrepPdfShareFailed.
  ///
  /// In en, this message translates to:
  /// **'Visit saved, but the PDF could not be shared: {error}'**
  String visitPrepPdfShareFailed(String error);

  /// No description provided for @visitPrepPdfShareSubject.
  ///
  /// In en, this message translates to:
  /// **'Visit preparation'**
  String get visitPrepPdfShareSubject;

  /// No description provided for @failureAppLockPinLength.
  ///
  /// In en, this message translates to:
  /// **'PIN must be {length} digits.'**
  String failureAppLockPinLength(int length);

  /// No description provided for @failureAppLockPinSameAsCurrent.
  ///
  /// In en, this message translates to:
  /// **'New PIN must be different from current PIN.'**
  String get failureAppLockPinSameAsCurrent;

  /// No description provided for @failureAppLockNotEnabled.
  ///
  /// In en, this message translates to:
  /// **'App lock is not enabled.'**
  String get failureAppLockNotEnabled;

  /// No description provided for @failureAppLockUnavailable.
  ///
  /// In en, this message translates to:
  /// **'App lock is unavailable.'**
  String get failureAppLockUnavailable;

  /// No description provided for @failureAppLockCredentialsNotFound.
  ///
  /// In en, this message translates to:
  /// **'PIN credentials could not be found.'**
  String get failureAppLockCredentialsNotFound;

  /// No description provided for @failureAppLockIncorrectPin.
  ///
  /// In en, this message translates to:
  /// **'Incorrect PIN.'**
  String get failureAppLockIncorrectPin;

  /// No description provided for @failureAppLockTooManyAttempts.
  ///
  /// In en, this message translates to:
  /// **'Too many failed attempts. Try again in {seconds}s.'**
  String failureAppLockTooManyAttempts(int seconds);

  /// No description provided for @failureAppLockBiometricsNotEnabled.
  ///
  /// In en, this message translates to:
  /// **'Biometric unlock is not enabled.'**
  String get failureAppLockBiometricsNotEnabled;

  /// No description provided for @failureAppLockBiometricsUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Biometric unlock is unavailable on this device.'**
  String get failureAppLockBiometricsUnavailable;

  /// No description provided for @failureAppLockBiometricsCancelled.
  ///
  /// In en, this message translates to:
  /// **'Biometric unlock cancelled.'**
  String get failureAppLockBiometricsCancelled;

  /// No description provided for @failureAppLockBiometricsFailed.
  ///
  /// In en, this message translates to:
  /// **'Biometric authentication failed.'**
  String get failureAppLockBiometricsFailed;

  /// No description provided for @failureAppLockEnablePinFirst.
  ///
  /// In en, this message translates to:
  /// **'Enable PIN lock first.'**
  String get failureAppLockEnablePinFirst;

  /// No description provided for @failureAutoBackupUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Automatic backup is not available.'**
  String get failureAutoBackupUnavailable;

  /// No description provided for @failureAutoBackupWriteFailed.
  ///
  /// In en, this message translates to:
  /// **'Backup write failed.'**
  String get failureAutoBackupWriteFailed;

  /// No description provided for @failureAutoBackupNoneToOpen.
  ///
  /// In en, this message translates to:
  /// **'There is no backup to open.'**
  String get failureAutoBackupNoneToOpen;

  /// No description provided for @failureAutoBackupRestoreInProgress.
  ///
  /// In en, this message translates to:
  /// **'Another restore is already running.'**
  String get failureAutoBackupRestoreInProgress;

  /// No description provided for @failureAutoBackupRestoreFailed.
  ///
  /// In en, this message translates to:
  /// **'Restore failed.'**
  String get failureAutoBackupRestoreFailed;

  /// No description provided for @failureBackupFileTooSmall.
  ///
  /// In en, this message translates to:
  /// **'Backup file is incomplete or too small.'**
  String get failureBackupFileTooSmall;

  /// No description provided for @failureBackupUnsupportedVersion.
  ///
  /// In en, this message translates to:
  /// **'Unsupported backup format version: {version}.'**
  String failureBackupUnsupportedVersion(String version);

  /// No description provided for @failureBackupUnsupportedEncryption.
  ///
  /// In en, this message translates to:
  /// **'Backup uses unsupported encryption parameters.'**
  String get failureBackupUnsupportedEncryption;

  /// No description provided for @failureBackupInvalidKeyParams.
  ///
  /// In en, this message translates to:
  /// **'Backup header contains invalid key parameters.'**
  String get failureBackupInvalidKeyParams;

  /// No description provided for @failureBackupPassphraseEmpty.
  ///
  /// In en, this message translates to:
  /// **'Backup passphrase cannot be empty.'**
  String get failureBackupPassphraseEmpty;

  /// No description provided for @failureBackupPassphraseRequiredToRestore.
  ///
  /// In en, this message translates to:
  /// **'Enter the backup passphrase to restore.'**
  String get failureBackupPassphraseRequiredToRestore;

  /// No description provided for @failureBackupWrongPassphraseOrCorrupted.
  ///
  /// In en, this message translates to:
  /// **'Incorrect passphrase or corrupted backup file.'**
  String get failureBackupWrongPassphraseOrCorrupted;

  /// No description provided for @failureBackupUnexpectedStructure.
  ///
  /// In en, this message translates to:
  /// **'Backup payload has unexpected structure.'**
  String get failureBackupUnexpectedStructure;

  /// No description provided for @failureBackupMissingFhirBundle.
  ///
  /// In en, this message translates to:
  /// **'Backup payload is missing FHIR Bundle.'**
  String get failureBackupMissingFhirBundle;

  /// No description provided for @failureBackupMalformedAttachment.
  ///
  /// In en, this message translates to:
  /// **'Backup contains malformed attachment entry.'**
  String get failureBackupMalformedAttachment;

  /// No description provided for @failureBackupRestoreFailed.
  ///
  /// In en, this message translates to:
  /// **'Restoring the backup failed: {error}'**
  String failureBackupRestoreFailed(String error);

  /// No description provided for @failureFhirExpectedJsonObject.
  ///
  /// In en, this message translates to:
  /// **'Expected a JSON object for FHIR Bundle.'**
  String get failureFhirExpectedJsonObject;

  /// No description provided for @failureProfileNotFound.
  ///
  /// In en, this message translates to:
  /// **'Profile not found.'**
  String get failureProfileNotFound;

  /// No description provided for @failureProfileNameRequired.
  ///
  /// In en, this message translates to:
  /// **'Profile name is required.'**
  String get failureProfileNameRequired;

  /// No description provided for @failureProfileDobInvalidFormat.
  ///
  /// In en, this message translates to:
  /// **'Date of birth must be in YYYY-MM-DD format.'**
  String get failureProfileDobInvalidFormat;

  /// No description provided for @failureProfileDobInvalidDate.
  ///
  /// In en, this message translates to:
  /// **'Date of birth is not a valid calendar date.'**
  String get failureProfileDobInvalidDate;

  /// No description provided for @failureProfileDobInFuture.
  ///
  /// In en, this message translates to:
  /// **'Date of birth cannot be in the future.'**
  String get failureProfileDobInFuture;

  /// No description provided for @failureReportNotFound.
  ///
  /// In en, this message translates to:
  /// **'Report not found.'**
  String get failureReportNotFound;

  /// No description provided for @failureReportDoesNotExist.
  ///
  /// In en, this message translates to:
  /// **'The report does not exist.'**
  String get failureReportDoesNotExist;

  /// No description provided for @failurePdfNotRetained.
  ///
  /// In en, this message translates to:
  /// **'Original PDF was not retained for this report.'**
  String get failurePdfNotRetained;

  /// No description provided for @failurePdfViewerUnavailable.
  ///
  /// In en, this message translates to:
  /// **'PDF viewer is unavailable in this configuration.'**
  String get failurePdfViewerUnavailable;

  /// No description provided for @failurePdfRetentionUnavailable.
  ///
  /// In en, this message translates to:
  /// **'PDF retention settings unavailable.'**
  String get failurePdfRetentionUnavailable;

  /// No description provided for @failureImportActiveProfileRequired.
  ///
  /// In en, this message translates to:
  /// **'Active profile is required before saving.'**
  String get failureImportActiveProfileRequired;

  /// No description provided for @failureImportReportTitleRequired.
  ///
  /// In en, this message translates to:
  /// **'Please enter a report title before saving.'**
  String get failureImportReportTitleRequired;

  /// No description provided for @failureImportReportDateRequired.
  ///
  /// In en, this message translates to:
  /// **'Pick a report date to save.'**
  String get failureImportReportDateRequired;

  /// No description provided for @failureImportAtLeastOneResult.
  ///
  /// In en, this message translates to:
  /// **'Add at least one test result before saving.'**
  String get failureImportAtLeastOneResult;

  /// No description provided for @failureImportTestNameRequired.
  ///
  /// In en, this message translates to:
  /// **'Every test result must have a name.'**
  String get failureImportTestNameRequired;

  /// No description provided for @failureImportNoPdfForPreview.
  ///
  /// In en, this message translates to:
  /// **'No PDF loaded for preview.'**
  String get failureImportNoPdfForPreview;

  /// No description provided for @failureImportNoReportReady.
  ///
  /// In en, this message translates to:
  /// **'No extracted report is ready to save.'**
  String get failureImportNoReportReady;

  /// No description provided for @failurePdfInvalidHeader.
  ///
  /// In en, this message translates to:
  /// **'File is empty or does not have a valid PDF header.'**
  String get failurePdfInvalidHeader;

  /// No description provided for @failurePdfZeroPages.
  ///
  /// In en, this message translates to:
  /// **'PDF document contains zero pages.'**
  String get failurePdfZeroPages;

  /// No description provided for @failurePdfRenderPageFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to render PDF page {page}.'**
  String failurePdfRenderPageFailed(int page);

  /// No description provided for @failurePdfEmptyDocument.
  ///
  /// In en, this message translates to:
  /// **'Cannot extract report from empty PDF document.'**
  String get failurePdfEmptyDocument;

  /// No description provided for @failurePdfNoReadableLines.
  ///
  /// In en, this message translates to:
  /// **'No readable text lines found in PDF document.'**
  String get failurePdfNoReadableLines;

  /// No description provided for @failureOcrUnsupportedPlatform.
  ///
  /// In en, this message translates to:
  /// **'ML Kit OCR is only supported on Android and iOS.'**
  String get failureOcrUnsupportedPlatform;

  /// No description provided for @failureOcrUnavailableBuild.
  ///
  /// In en, this message translates to:
  /// **'This build does not include text recognition.'**
  String get failureOcrUnavailableBuild;

  /// No description provided for @failureQrChunkSizeInvalid.
  ///
  /// In en, this message translates to:
  /// **'QR chunk size must be positive.'**
  String get failureQrChunkSizeInvalid;

  /// No description provided for @failureQrMissingFrame.
  ///
  /// In en, this message translates to:
  /// **'Missing frame {frame} during assembly.'**
  String failureQrMissingFrame(int frame);

  /// No description provided for @failureQrPayloadNotBundle.
  ///
  /// In en, this message translates to:
  /// **'Decoded transfer payload is not a FHIR Bundle.'**
  String get failureQrPayloadNotBundle;

  /// No description provided for @failureHealthPermissionNotGranted.
  ///
  /// In en, this message translates to:
  /// **'Permission has not been granted.'**
  String get failureHealthPermissionNotGranted;

  /// No description provided for @failureHealthCheckpointExpired.
  ///
  /// In en, this message translates to:
  /// **'Sync checkpoint kept expiring.'**
  String get failureHealthCheckpointExpired;

  /// No description provided for @failureFileSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to save file.'**
  String get failureFileSaveFailed;

  /// No description provided for @failureFileOpenFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to open file.'**
  String get failureFileOpenFailed;

  /// No description provided for @failureFileUnreadableBytes.
  ///
  /// In en, this message translates to:
  /// **'Selected file did not return readable bytes.'**
  String get failureFileUnreadableBytes;

  /// No description provided for @failurePdfShareFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to share PDF.'**
  String get failurePdfShareFailed;

  /// No description provided for @failurePdfGenerateFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to generate PDF report: {error}'**
  String failurePdfGenerateFailed(String error);

  /// No description provided for @failureVisitPdfGenerateFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to generate the visit PDF: {error}'**
  String failureVisitPdfGenerateFailed(String error);

  /// No description provided for @failureVisitSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to save the visit.'**
  String get failureVisitSaveFailed;

  /// No description provided for @failureVisitListFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to read saved visits.'**
  String get failureVisitListFailed;

  /// No description provided for @failureVisitLoadLastFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to read the last visit.'**
  String get failureVisitLoadLastFailed;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
