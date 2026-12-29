import 'dart:math';

import 'package:phr/core/brand.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/fhir/fhir_provenance.dart';
import 'package:phr/core/fhir/fhir_resources.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/profiles/domain/profile_models.dart';

class ProfileService {
  ProfileService({
    required this._repository,
    DateTime Function()? nowProvider,
    String Function()? idGenerator,
  }) : _nowProvider = nowProvider ?? DateTime.now,
       _idGenerator = idGenerator ?? _defaultIdGenerator;

  final ProfileRepository _repository;
  final DateTime Function() _nowProvider;
  final String Function() _idGenerator;

  static final RegExp _isoDatePattern = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');
  static final Random _random = Random();

  static String _defaultIdGenerator() {
    final millis = DateTime.now().microsecondsSinceEpoch;
    final suffix = _random.nextInt(1 << 20).toRadixString(16);
    return 'profile-$millis-$suffix';
  }

  Future<Result<ProfilesSnapshot>> loadSnapshot() async {
    final profilesResult = await _repository.listProfiles();
    if (profilesResult is Failure<List<ProfileSummary>>) {
      return Failure(profilesResult.error);
    }
    final profiles = (profilesResult as Success<List<ProfileSummary>>).value;
    if (profiles.isEmpty) {
      await _repository.setActiveProfileId(null);
      return const Success(
        ProfilesSnapshot(profiles: [], activeProfileId: null),
      );
    }

    final activeResult = await _repository.getActiveProfileId();
    if (activeResult is Failure<String?>) {
      return Failure(activeResult.error);
    }
    String? activeId = (activeResult as Success<String?>).value;
    final hasMatch =
        activeId != null && profiles.any((profile) => profile.id == activeId);
    if (!hasMatch) {
      activeId = profiles.first.id;
      final persistResult = await _repository.setActiveProfileId(activeId);
      if (persistResult is Failure<void>) {
        return Failure(persistResult.error);
      }
    }

    return Success(
      ProfilesSnapshot(profiles: profiles, activeProfileId: activeId),
    );
  }

  Future<Result<ProfilesSnapshot>> createProfile(
    ProfileInput input, {
    bool makeActive = true,
  }) async {
    final validated = _validateInput(input);
    if (validated is Failure<_ValidatedProfileInput>) {
      return Failure(validated.error);
    }
    final clean = (validated as Success<_ValidatedProfileInput>).value;

    final existingResult = await _repository.listProfiles();
    if (existingResult is Failure<List<ProfileSummary>>) {
      return Failure(existingResult.error);
    }
    final existing = (existingResult as Success<List<ProfileSummary>>).value;

    final patient = FhirPatient(
      id: _idGenerator(),
      displayName: clean.displayName,
      birthDate: clean.birthDate,
      gender: clean.gender?.wireValue,
      relationship: clean.relationship?.wireValue,
      provenance: const SourceProvenance(
        sourceType: RecordSourceType.manual,
        sourceName: '${Brand.name} Profile',
      ),
    );

    final createResult = await _repository.createProfile(patient);
    if (createResult is Failure<void>) {
      return Failure(createResult.error);
    }

    if (makeActive || existing.isEmpty) {
      final activeResult = await _repository.setActiveProfileId(patient.id);
      if (activeResult is Failure<void>) {
        return Failure(activeResult.error);
      }
    }

    return loadSnapshot();
  }

  Future<Result<ProfilesSnapshot>> updateProfile(
    String profileId,
    ProfileInput input,
  ) async {
    final validated = _validateInput(input);
    if (validated is Failure<_ValidatedProfileInput>) {
      return Failure(validated.error);
    }
    final clean = (validated as Success<_ValidatedProfileInput>).value;

    final existingResult = await _repository.getProfileSummary(profileId);
    if (existingResult is Failure<ProfileSummary?>) {
      return Failure(existingResult.error);
    }
    final existing = (existingResult as Success<ProfileSummary?>).value;
    if (existing == null) {
      return Failure(
        ValidationFailure(
          'Profile not found: $profileId',
          code: AppFailureCode.profileNotFound,
        ),
      );
    }

    final updated = existing.patient.copyWith(
      displayName: clean.displayName,
      birthDate: clean.birthDate,
      clearBirthDate: clean.birthDate == null,
      gender: clean.gender?.wireValue,
      clearGender: clean.gender == null,
      relationship: clean.relationship?.wireValue,
      clearRelationship: clean.relationship == null,
    );

    final saveResult = await _repository.updateProfile(updated);
    if (saveResult is Failure<void>) {
      return Failure(saveResult.error);
    }

    return loadSnapshot();
  }

  Future<Result<ProfilesSnapshot>> switchActiveProfile(String profileId) async {
    final existingResult = await _repository.getProfileSummary(profileId);
    if (existingResult is Failure<ProfileSummary?>) {
      return Failure(existingResult.error);
    }
    final existing = (existingResult as Success<ProfileSummary?>).value;
    if (existing == null) {
      return Failure(
        ValidationFailure(
          'Profile not found: $profileId',
          code: AppFailureCode.profileNotFound,
        ),
      );
    }

    final setResult = await _repository.setActiveProfileId(profileId);
    if (setResult is Failure<void>) {
      return Failure(setResult.error);
    }

    return loadSnapshot();
  }

  Future<Result<ProfilesSnapshot>> deleteProfile(String profileId) async {
    final existingResult = await _repository.getProfileSummary(profileId);
    if (existingResult is Failure<ProfileSummary?>) {
      return Failure(existingResult.error);
    }
    if ((existingResult as Success<ProfileSummary?>).value == null) {
      return Failure(
        ValidationFailure(
          'Profile not found: $profileId',
          code: AppFailureCode.profileNotFound,
        ),
      );
    }

    final deleteResult = await _repository.deleteProfile(profileId);
    if (deleteResult is Failure<void>) {
      return Failure(deleteResult.error);
    }

    return loadSnapshot();
  }

  Result<_ValidatedProfileInput> _validateInput(ProfileInput input) {
    final trimmedName = input.displayName.trim();
    if (trimmedName.isEmpty) {
      return const Failure(
        ValidationFailure(
          'Profile name is required.',
          code: AppFailureCode.profileNameRequired,
        ),
      );
    }

    String? normalizedBirthDate;
    final rawDob = input.birthDate?.trim();
    if (rawDob != null && rawDob.isNotEmpty) {
      final match = _isoDatePattern.firstMatch(rawDob);
      if (match == null) {
        return const Failure(
          ValidationFailure(
            'Date of birth must be in YYYY-MM-DD format.',
            code: AppFailureCode.profileDobInvalidFormat,
          ),
        );
      }
      final year = int.parse(match.group(1)!);
      final month = int.parse(match.group(2)!);
      final day = int.parse(match.group(3)!);
      final parsed = DateTime.utc(year, month, day);
      if (parsed.year != year || parsed.month != month || parsed.day != day) {
        return const Failure(
          ValidationFailure(
            'Date of birth is not a valid calendar date.',
            code: AppFailureCode.profileDobInvalidDate,
          ),
        );
      }
      final now = _nowProvider();
      final today = DateTime.utc(now.year, now.month, now.day);
      if (parsed.isAfter(today)) {
        return const Failure(
          ValidationFailure(
            'Date of birth cannot be in the future.',
            code: AppFailureCode.profileDobInFuture,
          ),
        );
      }
      normalizedBirthDate = rawDob;
    }

    return Success(
      _ValidatedProfileInput(
        displayName: trimmedName,
        birthDate: normalizedBirthDate,
        gender: input.gender,
        relationship: input.relationship,
      ),
    );
  }
}

class _ValidatedProfileInput {
  const _ValidatedProfileInput({
    required this.displayName,
    required this.birthDate,
    required this.gender,
    required this.relationship,
  });

  final String displayName;
  final String? birthDate;
  final ProfileGender? gender;
  final ProfileRelationship? relationship;
}
