import 'package:equatable/equatable.dart';

/// Typed codes for user-facing failures so `domain/` and `data/` remain pure
/// Dart while `presentation/` resolves localized messages through
/// `AppLocalizations`.
enum AppFailureCode {
  // Security / App Lock
  appLockPinLength,
  appLockPinSameAsCurrent,
  appLockNotEnabled,
  appLockUnavailable,
  appLockCredentialsNotFound,
  appLockIncorrectPin,
  appLockTooManyAttempts,
  appLockBiometricsNotEnabled,
  appLockBiometricsUnavailable,
  appLockBiometricsCancelled,
  appLockBiometricsFailed,
  appLockEnablePinFirst,

  // Backup & Restore
  autoBackupUnavailable,
  autoBackupPassphraseTooShort,
  autoBackupWriteFailed,
  autoBackupNoneToOpen,
  autoBackupRestoreInProgress,
  autoBackupRestoreFailed,
  backupFileTooSmall,
  backupUnsupportedVersion,
  backupUnsupportedEncryption,
  backupInvalidKeyParams,
  backupPassphraseEmpty,
  backupPassphraseRequiredToRestore,
  backupWrongPassphraseOrCorrupted,
  backupUnexpectedStructure,
  backupMissingFhirBundle,
  backupMalformedAttachment,
  backupRestoreFailed,
  fhirExpectedJsonObject,

  // Profiles & Records
  profileNotFound,
  profileNameRequired,
  profileDobInvalidFormat,
  profileDobInvalidDate,
  profileDobInFuture,
  reportNotFound,
  reportDoesNotExist,
  pdfNotRetained,
  pdfViewerUnavailable,
  pdfRetentionUnavailable,

  // Import & Ingestion
  importActiveProfileRequired,
  importReportTitleRequired,
  importReportDateRequired,
  importAtLeastOneResult,
  importTestNameRequired,
  importNoPdfForPreview,
  importNoReportReady,
  pdfInvalidHeader,
  pdfZeroPages,
  pdfRenderPageFailed,
  pdfEmptyDocument,
  pdfNoReadableLines,
  ocrUnsupportedPlatform,
  ocrUnavailableBuild,

  // QR Transfer
  qrChunkSizeInvalid,
  qrMissingFrame,
  qrPayloadNotBundle,

  // Health Sync & Platform
  healthPermissionNotGranted,
  healthCheckpointExpired,
  fileSaveFailed,
  fileOpenFailed,
  fileUnreadableBytes,
  pdfShareFailed,
  pdfGenerateFailed,
  visitPdfGenerateFailed,
  visitSaveFailed,
  visitListFailed,
  visitLoadLastFailed,
}

sealed class AppFailure extends Equatable {
  const AppFailure(
    this.message, {
    this.cause,
    this.code,
    this.params = const {},
  });

  final String message;
  final Object? cause;
  final AppFailureCode? code;
  final Map<String, Object> params;

  @override
  List<Object?> get props => [message, cause, code, params];
}

final class StorageFailure extends AppFailure {
  const StorageFailure(super.message, {super.cause, super.code, super.params});
}

final class ParsingFailure extends AppFailure {
  const ParsingFailure(super.message, {super.cause, super.code, super.params});
}

final class NetworkFailure extends AppFailure {
  const NetworkFailure(super.message, {super.cause, super.code, super.params});
}

final class AuthFailure extends AppFailure {
  const AuthFailure(super.message, {super.cause, super.code, super.params});
}

final class ValidationFailure extends AppFailure {
  const ValidationFailure(
    super.message, {
    super.cause,
    super.code,
    super.params,
  });
}

final class PlatformFailure extends AppFailure {
  const PlatformFailure(super.message, {super.cause, super.code, super.params});
}

final class CancelledFailure extends AppFailure {
  const CancelledFailure(
    super.message, {
    super.cause,
    super.code,
    super.params,
  });
}
