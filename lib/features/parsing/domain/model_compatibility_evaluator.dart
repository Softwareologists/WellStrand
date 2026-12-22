import 'dart:math' as math;

import 'package:equatable/equatable.dart';
import 'package:phr/core/feature_flags.dart';
import 'package:phr/features/parsing/domain/device_capability.dart';
import 'package:phr/features/parsing/domain/local_model_models.dart';

enum ModelCompatibilityStatus { recommended, supported, unsupported }

enum ModelIncompatibilityReason {
  insufficientTotalRam,
  lowRamDeviceRestriction,
  insufficientAvailableRam,
  insufficientStorage,
}

class ModelCompatibilityAssessment extends Equatable {
  const ModelCompatibilityAssessment({
    required this.spec,
    required this.status,
    this.reason,
    this.reasonMessage,
  });

  final LocalModelSpec spec;
  final ModelCompatibilityStatus status;
  final ModelIncompatibilityReason? reason;
  final String? reasonMessage;

  bool get isRecommended => status == ModelCompatibilityStatus.recommended;

  bool get isSelectable => status != ModelCompatibilityStatus.unsupported;

  bool get isUnsupported => status == ModelCompatibilityStatus.unsupported;

  @override
  List<Object?> get props => [spec, status, reason, reasonMessage];
}

enum DeviceExtractionProfile { byokOnly, lightweight, balanced, flagship }

class DeviceProfileRecommendation extends Equatable {
  const DeviceProfileRecommendation({
    required this.profile,
    required this.assessments,
    required this.summaryMessage,
    this.recommendedModel,
  });

  final DeviceExtractionProfile profile;
  final List<ModelCompatibilityAssessment> assessments;
  final LocalModelSpec? recommendedModel;
  final String summaryMessage;

  bool get supportsLocalProcessing =>
      profile != DeviceExtractionProfile.byokOnly;

  bool get requiresByok => profile == DeviceExtractionProfile.byokOnly;

  @override
  List<Object?> get props => [
    profile,
    assessments,
    recommendedModel,
    summaryMessage,
  ];
}

class ModelCompatibilityEvaluator {
  const ModelCompatibilityEvaluator();

  static const int minLocalProcessingRamMb = 4096;
  static const int minSystemReservedRamMb = 2048;
  static const double systemReservedRamFraction = 0.30;

  static int estimatedSystemRamMb(int totalRamMb) => math.max(
    minSystemReservedRamMb,
    (totalRamMb * systemReservedRamFraction).round(),
  );

  /// Mobile OSes reclaim cached app RAM on demand, so model eligibility uses
  /// total RAM minus baseline system usage rather than momentary free RAM.
  static int estimatedUsableRamMb(DeviceCapability capability) => math.max(
    0,
    capability.totalRamMb - estimatedSystemRamMb(capability.totalRamMb),
  );

  List<ModelCompatibilityAssessment> evaluateCatalog({
    required DeviceCapability capability,
    List<LocalModelSpec>? catalog,
    Set<String> installedModelIds = const {},
  }) {
    final models = catalog ?? LocalModelCatalog.builtIn;
    final preliminary = <ModelCompatibilityAssessment>[];

    for (final spec in models) {
      preliminary.add(
        _evaluateHardGates(
          spec: spec,
          capability: capability,
          isAlreadyInstalled: installedModelIds.contains(spec.id),
        ),
      );
    }

    final bestId = _pickBestModelId(preliminary);
    if (bestId == null) {
      return preliminary;
    }

    return preliminary.map((assessment) {
      if (assessment.spec.id == bestId && assessment.isSelectable) {
        return ModelCompatibilityAssessment(
          spec: assessment.spec,
          status: ModelCompatibilityStatus.recommended,
        );
      }
      return assessment;
    }).toList();
  }

  ModelCompatibilityAssessment evaluateModel({
    required LocalModelSpec spec,
    required DeviceCapability capability,
    List<LocalModelSpec>? catalog,
    bool isAlreadyInstalled = false,
  }) {
    final models = catalog ?? LocalModelCatalog.builtIn;
    final inCatalog = models.any((item) => item.id == spec.id);
    if (!inCatalog) {
      return _evaluateHardGates(
        spec: spec,
        capability: capability,
        isAlreadyInstalled: isAlreadyInstalled,
      );
    }

    final assessments = evaluateCatalog(
      capability: capability,
      catalog: models,
      installedModelIds: isAlreadyInstalled ? {spec.id} : const {},
    );
    return assessments.firstWhere((item) => item.spec.id == spec.id);
  }

  LocalModelSpec? recommendModel({
    required DeviceCapability capability,
    List<LocalModelSpec>? catalog,
    Set<String> installedModelIds = const {},
  }) {
    final assessments = evaluateCatalog(
      capability: capability,
      catalog: catalog,
      installedModelIds: installedModelIds,
    );
    for (final assessment in assessments) {
      if (assessment.isRecommended) {
        return assessment.spec;
      }
    }
    return null;
  }

  DeviceProfileRecommendation evaluateProfile({
    required DeviceCapability capability,
    List<LocalModelSpec>? catalog,
    Set<String> installedModelIds = const {},
  }) {
    final assessments = evaluateCatalog(
      capability: capability,
      catalog: catalog,
      installedModelIds: installedModelIds,
    );
    LocalModelSpec? recommended;
    for (final assessment in assessments) {
      if (assessment.isRecommended) {
        recommended = assessment.spec;
        break;
      }
    }

    if (recommended == null) {
      return DeviceProfileRecommendation(
        profile: DeviceExtractionProfile.byokOnly,
        assessments: assessments,
        summaryMessage:
            'On-device AI requires >= 4 GB RAM and sufficient usable memory and free storage.$_byokExtractionAdvice',
      );
    }

    final profile = switch (recommended.tier) {
      ModelRamTier.ultraLight => DeviceExtractionProfile.byokOnly,
      ModelRamTier.lightweight => DeviceExtractionProfile.lightweight,
      ModelRamTier.balanced ||
      ModelRamTier.highCapacity => DeviceExtractionProfile.balanced,
      ModelRamTier.flagship => DeviceExtractionProfile.flagship,
    };

    final summaryMessage = switch (profile) {
      DeviceExtractionProfile.byokOnly =>
        kCloudAiEnabled
            ? 'Configure a BYOK provider for AI extraction on this device.'
            : 'On-device AI is not available on this device.',
      DeviceExtractionProfile.lightweight =>
        'Lightweight 4 GB profile: ${recommended.displayName} with spatial-causal-hybrid pipeline.',
      DeviceExtractionProfile.balanced =>
        'Balanced 6 GB profile: ${recommended.displayName} with spatial-causal-hybrid pipeline.',
      DeviceExtractionProfile.flagship =>
        'Flagship 8 GB+ profile: ${recommended.displayName} multimodal extraction with spatial-hybrid pipeline.',
    };

    return DeviceProfileRecommendation(
      profile: profile,
      assessments: assessments,
      recommendedModel: recommended,
      summaryMessage: summaryMessage,
    );
  }

  ModelCompatibilityAssessment _evaluateHardGates({
    required LocalModelSpec spec,
    required DeviceCapability capability,
    required bool isAlreadyInstalled,
  }) {
    if (capability.totalRamMb < minLocalProcessingRamMb) {
      return ModelCompatibilityAssessment(
        spec: spec,
        status: ModelCompatibilityStatus.unsupported,
        reason: ModelIncompatibilityReason.insufficientTotalRam,
        reasonMessage:
            'On-device AI requires at least 4 GB RAM (device has ${_formatGb(capability.totalRamMb)}).$_byokInsteadAdvice',
      );
    }

    if (capability.isLowRamDevice) {
      return ModelCompatibilityAssessment(
        spec: spec,
        status: ModelCompatibilityStatus.unsupported,
        reason: ModelIncompatibilityReason.lowRamDeviceRestriction,
        reasonMessage:
            'On-device AI is disabled on low-RAM devices.$_byokInsteadAdvice',
      );
    }

    if (capability.totalRamMb < spec.minRamMb) {
      return ModelCompatibilityAssessment(
        spec: spec,
        status: ModelCompatibilityStatus.unsupported,
        reason: ModelIncompatibilityReason.insufficientTotalRam,
        reasonMessage:
            'Requires at least ${_formatGb(spec.minRamMb)} RAM (device has ${_formatGb(capability.totalRamMb)}).',
      );
    }

    final usableRamMb = estimatedUsableRamMb(capability);
    final requiredUsableRamMb = math.max(
      spec.minAvailableRamMb,
      spec.estimatedPeakRamMb,
    );
    if (usableRamMb < requiredUsableRamMb) {
      return ModelCompatibilityAssessment(
        spec: spec,
        status: ModelCompatibilityStatus.unsupported,
        reason: ModelIncompatibilityReason.insufficientAvailableRam,
        reasonMessage:
            'Requires at least ${_formatGb(requiredUsableRamMb)} usable RAM after system usage (about ${_formatGb(usableRamMb)} available on this device).',
      );
    }

    if (!isAlreadyInstalled &&
        capability.freeStorageMb < spec.minFreeStorageMb) {
      return ModelCompatibilityAssessment(
        spec: spec,
        status: ModelCompatibilityStatus.unsupported,
        reason: ModelIncompatibilityReason.insufficientStorage,
        reasonMessage:
            'Requires at least ${_formatGb(spec.minFreeStorageMb)} free storage (${_formatGb(capability.freeStorageMb)} available).',
      );
    }

    return ModelCompatibilityAssessment(
      spec: spec,
      status: ModelCompatibilityStatus.supported,
    );
  }

  String? _pickBestModelId(List<ModelCompatibilityAssessment> assessments) {
    final selectable = assessments.where((a) => a.isSelectable).toList();
    if (selectable.isEmpty) return null;

    selectable.sort((a, b) {
      final rankCompare = b.spec.qualityRank.compareTo(a.spec.qualityRank);
      if (rankCompare != 0) return rankCompare;
      return b.spec.minRamMb.compareTo(a.spec.minRamMb);
    });
    return selectable.first.spec.id;
  }

  static const String _byokExtractionAdvice = kCloudAiEnabled
      ? ' Configure a BYOK provider for AI extraction.'
      : '';

  static const String _byokInsteadAdvice = kCloudAiEnabled
      ? ' Configure a BYOK provider instead.'
      : '';

  static String _formatGb(int mb) {
    final gb = mb / 1024.0;
    if (gb == gb.roundToDouble()) {
      return '${gb.toInt()} GB';
    }
    return '${gb.toStringAsFixed(1)} GB';
  }
}
