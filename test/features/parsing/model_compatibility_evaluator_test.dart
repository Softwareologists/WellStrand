import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/parsing/data/method_channel_device_capability_service.dart';
import 'package:phr/features/parsing/domain/device_capability.dart';
import 'package:phr/features/parsing/domain/local_model_models.dart';
import 'package:phr/features/parsing/domain/model_compatibility_evaluator.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const evaluator = ModelCompatibilityEvaluator();

  group('ModelCompatibilityEvaluator', () {
    test('enforces BYOK-only profile and rejects all local models on sub-4 GB devices', () {
      for (final ramMb in [1536, 2048, 3072]) {
        final lowCap = DeviceCapability(
          totalRamMb: ramMb,
          availableRamMb: 1200,
          freeStorageMb: 4096,
          isLowRamDevice: ramMb <= 2048,
          platform: 'android',
        );

        final assessments = evaluator.evaluateCatalog(capability: lowCap);
        expect(assessments, isNotEmpty);
        expect(assessments.every((a) => a.isUnsupported), isTrue);
        expect(evaluator.recommendModel(capability: lowCap), isNull);

        final profile = evaluator.evaluateProfile(capability: lowCap);
        expect(profile.profile, equals(DeviceExtractionProfile.byokOnly));
        expect(profile.supportsLocalProcessing, isFalse);
        expect(profile.requiresByok, isTrue);
        expect(profile.recommendedModel, isNull);
        expect(profile.summaryMessage, isNot(contains('BYOK')));
        for (final a in assessments) {
          expect(a.reasonMessage, isNot(contains('BYOK')));
        }
      }
    });

    test('disables all local models on low-RAM flagged devices even with 4 GB reported RAM', () {
      const lowRamFlagged = DeviceCapability(
        totalRamMb: 4096,
        availableRamMb: 2000,
        freeStorageMb: 4096,
        isLowRamDevice: true,
        socModel: 'MT6765',
        cpuCores: 8,
        platform: 'android',
      );

      final assessments = evaluator.evaluateCatalog(capability: lowRamFlagged);
      expect(assessments.every((a) => a.isUnsupported), isTrue);
      expect(
        assessments.every(
          (a) => a.reason == ModelIncompatibilityReason.lowRamDeviceRestriction,
        ),
        isTrue,
      );
      final profile = evaluator.evaluateProfile(capability: lowRamFlagged);
      expect(profile.profile, equals(DeviceExtractionProfile.byokOnly));
      expect(profile.requiresByok, isTrue);
      expect(profile.summaryMessage, isNot(contains('BYOK')));
      for (final a in assessments) {
        expect(a.reasonMessage, isNot(contains('BYOK')));
      }
    });

    test('4 GB lightweight profile recommends Qwen 2.5 1.5B and blocks 6 GB+ models', () {
      const fourGb = DeviceCapability(
        totalRamMb: 4096,
        availableRamMb: 2000,
        freeStorageMb: 4096,
        platform: 'android',
      );

      final assessments = evaluator.evaluateCatalog(capability: fourGb);
      final byId = {for (final a in assessments) a.spec.id: a};

      expect(
        byId['qwen2_5_1_5b_q4']?.status,
        equals(ModelCompatibilityStatus.recommended),
      );
      expect(byId.containsKey('smoldocling_256m_q4'), isFalse);
      expect(
        byId['qwen2_5_3b_q4']?.reason,
        equals(ModelIncompatibilityReason.insufficientTotalRam),
      );
      expect(
        byId['gemma_3n_e4b_q4']?.reason,
        equals(ModelIncompatibilityReason.insufficientTotalRam),
      );

      final profile = evaluator.evaluateProfile(capability: fourGb);
      expect(profile.profile, equals(DeviceExtractionProfile.lightweight));
      expect(profile.supportsLocalProcessing, isTrue);
      expect(profile.requiresByok, isFalse);
      expect(profile.recommendedModel?.id, equals('qwen2_5_1_5b_q4'));
    });

    test('6 GB balanced profile recommends Qwen 2.5 3B even when momentary free RAM is low', () {
      const healthySixGb = DeviceCapability(
        totalRamMb: 6144,
        availableRamMb: 3400,
        freeStorageMb: 8192,
        platform: 'ios',
      );

      final healthy = {
        for (final a in evaluator.evaluateCatalog(capability: healthySixGb))
          a.spec.id: a,
      };
      expect(
        healthy['qwen2_5_3b_q4']?.status,
        equals(ModelCompatibilityStatus.recommended),
      );
      expect(
        healthy['qwen2_5_1_5b_q4']?.status,
        equals(ModelCompatibilityStatus.supported),
      );
      expect(
        healthy['gemma_3n_e4b_q4']?.reason,
        equals(ModelIncompatibilityReason.insufficientTotalRam),
      );
      final healthyProfile = evaluator.evaluateProfile(
        capability: healthySixGb,
      );
      expect(healthyProfile.profile, equals(DeviceExtractionProfile.balanced));
      expect(healthyProfile.recommendedModel?.id, equals('qwen2_5_3b_q4'));

      const lowFreeRamSixGb = DeviceCapability(
        totalRamMb: 6144,
        availableRamMb: 1200,
        freeStorageMb: 8192,
        platform: 'ios',
      );

      final lowFreeRam = {
        for (final a in evaluator.evaluateCatalog(capability: lowFreeRamSixGb))
          a.spec.id: a,
      };
      expect(
        lowFreeRam['qwen2_5_3b_q4']?.status,
        equals(ModelCompatibilityStatus.recommended),
      );
      expect(
        lowFreeRam['qwen2_5_1_5b_q4']?.status,
        equals(ModelCompatibilityStatus.supported),
      );
      final lowFreeRamProfile = evaluator.evaluateProfile(
        capability: lowFreeRamSixGb,
      );
      expect(
        lowFreeRamProfile.profile,
        equals(DeviceExtractionProfile.balanced),
      );
      expect(lowFreeRamProfile.recommendedModel?.id, equals('qwen2_5_3b_q4'));
    });

    test('8 GB flagship profile ignores momentary free RAM when storage is sufficient', () {
      const eightGbLowFreeRam = DeviceCapability(
        totalRamMb: 8192,
        availableRamMb: 1500,
        freeStorageMb: 12288,
        platform: 'android',
      );

      final assessments = evaluator.evaluateCatalog(
        capability: eightGbLowFreeRam,
      );
      expect(
        assessments.firstWhere((a) => a.spec.id == 'gemma_3n_e4b_q4').status,
        equals(ModelCompatibilityStatus.recommended),
      );
      expect(
        evaluator.evaluateProfile(capability: eightGbLowFreeRam).profile,
        equals(DeviceExtractionProfile.flagship),
      );

      const eightGbLowFreeRamAndStorage = DeviceCapability(
        totalRamMb: 8192,
        availableRamMb: 1500,
        freeStorageMb: 3072,
        platform: 'android',
      );

      final lowStorage = {
        for (final a in evaluator.evaluateCatalog(
          capability: eightGbLowFreeRamAndStorage,
        ))
          a.spec.id: a,
      };
      expect(
        lowStorage['gemma_3n_e4b_q4']?.reason,
        equals(ModelIncompatibilityReason.insufficientStorage),
      );
      expect(
        lowStorage['qwen2_5_1_5b_q4']?.status,
        equals(ModelCompatibilityStatus.recommended),
      );
    });

    test('rejects models exceeding estimated usable RAM after system usage', () {
      const fourGb = DeviceCapability(
        totalRamMb: 4096,
        availableRamMb: 3500,
        freeStorageMb: 8192,
        platform: 'android',
      );
      const oversizedSpec = LocalModelSpec(
        id: 'oversized_test_model',
        displayName: 'Oversized Test Model',
        fileName: 'oversized.gguf',
        downloadUrl: 'https://example.invalid/oversized.gguf',
        expectedSizeBytes: 1024,
        sha256:
            '0000000000000000000000000000000000000000000000000000000000000000',
        minRamMb: 4096,
        minAvailableRamMb: 2400,
        minFreeStorageMb: 1024,
        tier: ModelRamTier.lightweight,
      );

      expect(ModelCompatibilityEvaluator.estimatedUsableRamMb(fourGb), 2048);

      final assessment = evaluator.evaluateModel(
        spec: oversizedSpec,
        capability: fourGb,
        catalog: const [oversizedSpec],
      );
      expect(assessment.isUnsupported, isTrue);
      expect(
        assessment.reason,
        equals(ModelIncompatibilityReason.insufficientAvailableRam),
      );
      expect(assessment.reasonMessage, contains('system usage'));
      expect(assessment.reasonMessage, isNot(contains('currently free')));
    });

    test('8 GB flagship profile recommends Gemma 3n E4B, enforces storage gate, and exempts installed models', () {
      const eightGbHealthy = DeviceCapability(
        totalRamMb: 8192,
        availableRamMb: 5200,
        freeStorageMb: 12288,
        socModel: 'SM8650',
        cpuCores: 8,
        platform: 'android',
      );

      final healthy = evaluator.evaluateCatalog(capability: eightGbHealthy);
      expect(
        healthy.firstWhere((a) => a.spec.id == 'gemma_3n_e4b_q4').status,
        equals(ModelCompatibilityStatus.recommended),
      );
      expect(healthy.every((a) => a.isSelectable), isTrue);
      expect(
        evaluator.evaluateProfile(capability: eightGbHealthy).profile,
        equals(DeviceExtractionProfile.flagship),
      );

      const eightGbLowStorage = DeviceCapability(
        totalRamMb: 8192,
        availableRamMb: 5200,
        freeStorageMb: 3072,
        platform: 'android',
      );

      final lowStorage = {
        for (final a in evaluator.evaluateCatalog(
          capability: eightGbLowStorage,
        ))
          a.spec.id: a,
      };
      expect(
        lowStorage['gemma_3n_e4b_q4']?.reason,
        equals(ModelIncompatibilityReason.insufficientStorage),
      );
      expect(
        lowStorage['qwen2_5_1_5b_q4']?.status,
        equals(ModelCompatibilityStatus.recommended),
      );

      final installedExempt = {
        for (final a in evaluator.evaluateCatalog(
          capability: eightGbLowStorage,
          installedModelIds: const {'gemma_3n_e4b_q4'},
        ))
          a.spec.id: a,
      };
      expect(
        installedExempt['gemma_3n_e4b_q4']?.status,
        equals(ModelCompatibilityStatus.recommended),
      );
    });
  });

  group('MethodChannelDeviceCapabilityService', () {
    const channel = MethodChannel(
      'tech.softwareologists.phr/device_capability_test',
    );
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    tearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
    });

    test('parses valid native capability payload', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, equals('getDeviceCapabilities'));
        return <String, Object?>{
          'totalRamMb': 8192,
          'availableRamMb': 4800,
          'freeStorageMb': 16384,
          'isLowRamDevice': false,
          'socModel': 'Tensor G4',
          'cpuCores': 8,
          'platform': 'android',
        };
      });

      final service = MethodChannelDeviceCapabilityService(channel: channel);
      final result = await service.getCapabilities();
      expect(result, isA<Success<DeviceCapability>>());

      final cap = (result as Success<DeviceCapability>).value;
      expect(cap.totalRamMb, equals(8192));
      expect(cap.availableRamMb, equals(4800));
      expect(cap.freeStorageMb, equals(16384));
      expect(cap.isLowRamDevice, isFalse);
      expect(cap.socModel, equals('Tensor G4'));
      expect(cap.cpuCores, equals(8));
      expect(cap.platform, equals('android'));
    });

    test(
      'returns PlatformFailure on invalid metrics or missing plugin',
      () async {
        messenger.setMockMethodCallHandler(
          channel,
          (call) async => <String, Object?>{'totalRamMb': 0},
        );

        final service = MethodChannelDeviceCapabilityService(channel: channel);
        final invalidResult = await service.getCapabilities();
        expect(invalidResult, isA<Failure<DeviceCapability>>());
        expect(
          (invalidResult as Failure<DeviceCapability>).error,
          isA<PlatformFailure>(),
        );

        messenger.setMockMethodCallHandler(channel, null);
        final missingResult = await service.getCapabilities();
        expect(missingResult, isA<Failure<DeviceCapability>>());
        expect(
          (missingResult as Failure<DeviceCapability>).error,
          isA<PlatformFailure>(),
        );
      },
    );
  });

  test('LocalModelCatalog.builtIn satisfies hardware-adaptive tier and integrity invariants', () {
    final models = LocalModelCatalog.builtIn;
    expect(models, hasLength(3));

    final ids = models.map((m) => m.id).toSet();
    expect(ids.length, equals(models.length));

    final shaRegex = RegExp(r'^[0-9a-f]{64}$');
    for (final spec in models) {
      expect(spec.downloadUrl, startsWith('https://'));
      expect(shaRegex.hasMatch(spec.sha256), isTrue, reason: spec.id);
      expect(spec.expectedSizeBytes, greaterThan(0));
      expect(spec.minRamMb, greaterThanOrEqualTo(4096));
      expect(spec.minFreeStorageMb, greaterThanOrEqualTo(1024));
      expect(spec.minAvailableRamMb, greaterThan(0));
    }

    expect(
      models.any((m) => m.modality == ModelModality.visionLanguage),
      isTrue,
    );
    expect(models.any((m) => m.modality == ModelModality.textOnly), isTrue);
  });
}
