import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/fhir/fhir_port_providers.dart';
import 'package:phr/core/fhir/fhir_record_repository.dart';
import 'package:phr/core/fhir/fhir_resources.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/ingestion/domain/pdf_retention_policy.dart';
import 'package:phr/features/profiles/domain/profile_models.dart';
import 'package:phr/features/profiles/domain/profile_service.dart';

export 'package:phr/core/fhir/fhir_port_providers.dart';

final profileRepositoryPortProvider = Provider<ProfileRepository>(
  (ref) => throw UnimplementedError(
    'profileRepositoryPortProvider must be overridden with a ProfileRepository.',
  ),
);

final pdfRetentionRepositoryPortProvider =
    Provider<PdfRetentionSettingsRepository?>((ref) => null);

final profileServicePortProvider = Provider<ProfileService>(
  (ref) => ProfileService(repository: ref.watch(profileRepositoryPortProvider)),
);

class ProfilesController extends AsyncNotifier<ProfilesSnapshot> {
  @override
  Future<ProfilesSnapshot> build() async {
    return _load();
  }

  Future<ProfilesSnapshot> _load() async {
    final service = ref.read(profileServicePortProvider);
    final result = await service.loadSnapshot();
    return result.when(
      success: (snapshot) => snapshot,
      failure: (error) => throw error,
    );
  }

  Future<Result<void>> refresh() async {
    if (!state.hasValue) {
      state = const AsyncLoading();
    }
    final service = ref.read(profileServicePortProvider);
    final result = await service.loadSnapshot();
    return result.when(
      success: (snapshot) {
        state = AsyncData(snapshot);
        return const Success(null);
      },
      failure: (error) {
        state = AsyncError(error, StackTrace.current);
        return Failure(error);
      },
    );
  }

  Future<Result<ProfilesSnapshot>> createProfile(
    ProfileInput input, {
    bool makeActive = true,
  }) async {
    final service = ref.read(profileServicePortProvider);
    final result = await service.createProfile(input, makeActive: makeActive);
    if (result is Success<ProfilesSnapshot>) {
      state = AsyncData(result.value);
    }
    return result;
  }

  Future<Result<ProfilesSnapshot>> updateProfile(
    String profileId,
    ProfileInput input,
  ) async {
    final service = ref.read(profileServicePortProvider);
    final result = await service.updateProfile(profileId, input);
    if (result is Success<ProfilesSnapshot>) {
      state = AsyncData(result.value);
    }
    return result;
  }

  Future<Result<ProfilesSnapshot>> switchActiveProfile(String profileId) async {
    final service = ref.read(profileServicePortProvider);
    final result = await service.switchActiveProfile(profileId);
    if (result is Success<ProfilesSnapshot>) {
      state = AsyncData(result.value);
    }
    return result;
  }

  Future<Result<ProfilesSnapshot>> deleteProfile(String profileId) async {
    final service = ref.read(profileServicePortProvider);
    final result = await service.deleteProfile(profileId);
    if (result is Success<ProfilesSnapshot>) {
      state = AsyncData(result.value);
    }
    return result;
  }
}

final profilesControllerProvider =
    AsyncNotifierProvider<ProfilesController, ProfilesSnapshot>(
      ProfilesController.new,
    );

final activeProfileProvider = Provider<ProfileSummary?>((ref) {
  final snapshot = ref.watch(profilesControllerProvider).value;
  return snapshot?.activeProfile;
});

final activeProfileReportsProvider = FutureProvider<List<FhirDiagnosticReport>>(
  (ref) async {
    final profile = ref.watch(activeProfileProvider);
    if (profile == null) return const [];
    final repo = ref.watch(fhirRecordRepositoryPortProvider);
    final result = await repo.listReportsForProfile(profile.id);
    return result.when(
      success: (reports) => reports,
      failure: (error) => throw error,
    );
  },
);

final activeProfileMetricOverviewsProvider =
    FutureProvider<List<ProfileMetricOverview>>((ref) async {
      final profile = ref.watch(activeProfileProvider);
      if (profile == null) return const [];
      final repo = ref.watch(fhirRecordRepositoryPortProvider);
      final result = await repo.listMetricSeriesOverviews(profile.id);
      return result.when(
        success: (metrics) => metrics,
        failure: (error) => throw error,
      );
    });

class PdfRetentionModeController extends AsyncNotifier<PdfRetentionMode?> {
  @override
  Future<PdfRetentionMode?> build() async {
    final repo = ref.watch(pdfRetentionRepositoryPortProvider);
    if (repo == null) return null;
    final result = await repo.getGlobalMode();
    return result.when(
      success: (mode) => mode,
      failure: (error) => throw error,
    );
  }

  Future<Result<void>> setKeepOriginalPdfs(bool keep) async {
    final repo = ref.read(pdfRetentionRepositoryPortProvider);
    if (repo == null) {
      return const Failure(
        StorageFailure(
          'PDF retention settings unavailable.',
          code: AppFailureCode.pdfRetentionUnavailable,
        ),
      );
    }
    final mode = keep
        ? PdfRetentionMode.keepCompressed
        : PdfRetentionMode.discardAfterVerification;
    final result = await repo.setGlobalMode(mode);
    if (result is Success<void>) {
      state = AsyncData(mode);
    }
    return result;
  }
}

final pdfRetentionModeControllerProvider =
    AsyncNotifierProvider<PdfRetentionModeController, PdfRetentionMode?>(
      PdfRetentionModeController.new,
    );
