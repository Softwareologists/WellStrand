import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/l10n/app_localizations.dart';

extension AppFailureL10nX on AppFailure {
  /// Returns the localized user-facing message when [code] is set, falling
  /// back to the diagnostic English [message] otherwise.
  String localizedMessage(AppLocalizations l10n) {
    final failureCode = code;
    if (failureCode == null) return message;
    return switch (failureCode) {
      AppFailureCode.appLockPinLength => l10n.failureAppLockPinLength(
        _intParam('length', 6),
      ),
      AppFailureCode.appLockPinSameAsCurrent =>
        l10n.failureAppLockPinSameAsCurrent,
      AppFailureCode.appLockNotEnabled => l10n.failureAppLockNotEnabled,
      AppFailureCode.appLockUnavailable => l10n.failureAppLockUnavailable,
      AppFailureCode.appLockCredentialsNotFound =>
        l10n.failureAppLockCredentialsNotFound,
      AppFailureCode.appLockIncorrectPin => l10n.failureAppLockIncorrectPin,
      AppFailureCode.appLockTooManyAttempts =>
        l10n.failureAppLockTooManyAttempts(_intParam('seconds', 0)),
      AppFailureCode.appLockBiometricsNotEnabled =>
        l10n.failureAppLockBiometricsNotEnabled,
      AppFailureCode.appLockBiometricsUnavailable =>
        l10n.failureAppLockBiometricsUnavailable,
      AppFailureCode.appLockBiometricsCancelled =>
        l10n.failureAppLockBiometricsCancelled,
      AppFailureCode.appLockBiometricsFailed =>
        l10n.failureAppLockBiometricsFailed,
      AppFailureCode.appLockEnablePinFirst => l10n.failureAppLockEnablePinFirst,
      AppFailureCode.autoBackupUnavailable => l10n.failureAutoBackupUnavailable,
      AppFailureCode.autoBackupPassphraseTooShort =>
        l10n.cloudBackupPassphraseTooShort,
      AppFailureCode.autoBackupWriteFailed => l10n.failureAutoBackupWriteFailed,
      AppFailureCode.autoBackupNoneToOpen => l10n.failureAutoBackupNoneToOpen,
      AppFailureCode.autoBackupRestoreInProgress =>
        l10n.failureAutoBackupRestoreInProgress,
      AppFailureCode.autoBackupRestoreFailed =>
        l10n.failureAutoBackupRestoreFailed,
      AppFailureCode.backupFileTooSmall => l10n.failureBackupFileTooSmall,
      AppFailureCode.backupUnsupportedVersion =>
        l10n.failureBackupUnsupportedVersion(_strParam('version')),
      AppFailureCode.backupUnsupportedEncryption =>
        l10n.failureBackupUnsupportedEncryption,
      AppFailureCode.backupInvalidKeyParams =>
        l10n.failureBackupInvalidKeyParams,
      AppFailureCode.backupPassphraseEmpty => l10n.failureBackupPassphraseEmpty,
      AppFailureCode.backupPassphraseRequiredToRestore =>
        l10n.failureBackupPassphraseRequiredToRestore,
      AppFailureCode.backupWrongPassphraseOrCorrupted =>
        l10n.failureBackupWrongPassphraseOrCorrupted,
      AppFailureCode.backupUnexpectedStructure =>
        l10n.failureBackupUnexpectedStructure,
      AppFailureCode.backupMissingFhirBundle =>
        l10n.failureBackupMissingFhirBundle,
      AppFailureCode.backupMalformedAttachment =>
        l10n.failureBackupMalformedAttachment,
      AppFailureCode.backupRestoreFailed => l10n.failureBackupRestoreFailed(
        _strParam('error'),
      ),
      AppFailureCode.fhirExpectedJsonObject =>
        l10n.failureFhirExpectedJsonObject,
      AppFailureCode.profileNotFound => l10n.failureProfileNotFound,
      AppFailureCode.profileNameRequired => l10n.failureProfileNameRequired,
      AppFailureCode.profileDobInvalidFormat =>
        l10n.failureProfileDobInvalidFormat,
      AppFailureCode.profileDobInvalidDate => l10n.failureProfileDobInvalidDate,
      AppFailureCode.profileDobInFuture => l10n.failureProfileDobInFuture,
      AppFailureCode.reportNotFound => l10n.failureReportNotFound,
      AppFailureCode.reportDoesNotExist => l10n.failureReportDoesNotExist,
      AppFailureCode.pdfNotRetained => l10n.failurePdfNotRetained,
      AppFailureCode.pdfViewerUnavailable => l10n.failurePdfViewerUnavailable,
      AppFailureCode.pdfRetentionUnavailable =>
        l10n.failurePdfRetentionUnavailable,
      AppFailureCode.importActiveProfileRequired =>
        l10n.failureImportActiveProfileRequired,
      AppFailureCode.importReportTitleRequired =>
        l10n.failureImportReportTitleRequired,
      AppFailureCode.importReportDateRequired =>
        l10n.failureImportReportDateRequired,
      AppFailureCode.importAtLeastOneResult =>
        l10n.failureImportAtLeastOneResult,
      AppFailureCode.importTestNameRequired =>
        l10n.failureImportTestNameRequired,
      AppFailureCode.importNoPdfForPreview => l10n.failureImportNoPdfForPreview,
      AppFailureCode.importNoReportReady => l10n.failureImportNoReportReady,
      AppFailureCode.pdfInvalidHeader => l10n.failurePdfInvalidHeader,
      AppFailureCode.pdfZeroPages => l10n.failurePdfZeroPages,
      AppFailureCode.pdfRenderPageFailed => l10n.failurePdfRenderPageFailed(
        _intParam('page', 1),
      ),
      AppFailureCode.pdfEmptyDocument => l10n.failurePdfEmptyDocument,
      AppFailureCode.pdfNoReadableLines => l10n.failurePdfNoReadableLines,
      AppFailureCode.ocrUnsupportedPlatform =>
        l10n.failureOcrUnsupportedPlatform,
      AppFailureCode.ocrUnavailableBuild => l10n.failureOcrUnavailableBuild,
      AppFailureCode.qrChunkSizeInvalid => l10n.failureQrChunkSizeInvalid,
      AppFailureCode.qrMissingFrame => l10n.failureQrMissingFrame(
        _intParam('frame', 0),
      ),
      AppFailureCode.qrPayloadNotBundle => l10n.failureQrPayloadNotBundle,
      AppFailureCode.healthPermissionNotGranted =>
        l10n.failureHealthPermissionNotGranted,
      AppFailureCode.healthCheckpointExpired =>
        l10n.failureHealthCheckpointExpired,
      AppFailureCode.fileSaveFailed => l10n.failureFileSaveFailed,
      AppFailureCode.fileOpenFailed => l10n.failureFileOpenFailed,
      AppFailureCode.fileUnreadableBytes => l10n.failureFileUnreadableBytes,
      AppFailureCode.pdfShareFailed => l10n.failurePdfShareFailed,
      AppFailureCode.pdfGenerateFailed => l10n.failurePdfGenerateFailed(
        _strParam('error'),
      ),
      AppFailureCode.visitPdfGenerateFailed =>
        l10n.failureVisitPdfGenerateFailed(_strParam('error')),
      AppFailureCode.visitSaveFailed => l10n.failureVisitSaveFailed,
      AppFailureCode.visitListFailed => l10n.failureVisitListFailed,
      AppFailureCode.visitLoadLastFailed => l10n.failureVisitLoadLastFailed,
    };
  }

  int _intParam(String key, int fallback) {
    final value = params[key];
    return value is int ? value : fallback;
  }

  String _strParam(String key) => '${params[key] ?? ''}';
}
