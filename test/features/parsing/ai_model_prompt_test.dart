import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:phr/app/app.dart';
import 'package:phr/app/route_wrappers.dart';
import 'package:phr/app/router.dart';
import 'package:phr/app/phr_provider_scope.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/fhir/drift_fhir_record_repository.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/notifications/background_processing_service.dart';
import 'package:phr/core/notifications/notifications_providers.dart';
import 'package:phr/core/storage/attachment_blob_store.dart';
import 'package:phr/core/storage/compressed_payload_codec.dart';
import 'package:phr/core/storage/database/app_database.dart';
import 'package:phr/core/storage/database/sqlcipher_loader.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/parsing/data/drift_ai_model_decision_store.dart';
import 'package:phr/features/parsing/domain/ai_model_prompt_policy.dart';
import 'package:phr/features/parsing/domain/device_capability.dart';
import 'package:phr/features/parsing/domain/local_model_models.dart';
import 'package:phr/features/parsing/domain/model_compatibility_evaluator.dart';
import 'package:phr/features/parsing/domain/model_download.dart';
import 'package:phr/features/parsing/presentation/ai_model_prompt_controller.dart';
import 'package:phr/features/parsing/presentation/on_device_ai_controller.dart';
import 'package:phr/features/profiles/data/drift_profile_repository.dart';
import 'package:phr/features/profiles/domain/profile_models.dart';
import 'package:phr/features/profiles/domain/profile_service.dart';
import 'package:phr/features/profiles/presentation/profiles_controller.dart';

import '../../support/host_sqlcipher.dart';
import '../../support/host_zstd_codec.dart';

class _FakeManager implements LocalModelManager {
  final installed = <String>{};
  final declined = <String>{};

  @override
  List<LocalModelSpec> get catalog => LocalModelCatalog.builtIn;

  @override
  Future<Result<String?>> getActiveModelId() async => const Success(null);

  @override
  Future<Result<void>> setActiveModelId(String? modelId) async =>
      const Success(null);

  @override
  Future<Result<String?>> getInstalledModelPath(String modelId) async =>
      Success(installed.contains(modelId) ? '/models/$modelId.gguf' : null);

  @override
  String partPathFor(LocalModelSpec spec) => '/models/${spec.fileName}.part';

  @override
  Future<Result<LocalModelInstallResult>> verifyAndInstall(
    LocalModelSpec spec,
  ) => throw UnimplementedError();

  @override
  Future<Result<void>> discardPartial(String modelId) async =>
      const Success(null);

  @override
  Future<Result<void>> recordDeclined(String modelId) async =>
      const Success(null);

  @override
  Future<Result<bool>> isDeclined(String modelId) async =>
      Success(declined.contains(modelId));

  @override
  Future<Result<bool>> deleteModel(String modelId) async =>
      Success(installed.remove(modelId));
}

class _FakeScheduler implements ModelDownloadScheduler {
  final enqueued = <(String, bool)>[];
  Failure<void>? failure;

  @override
  Future<Result<void>> enqueue(
    LocalModelSpec spec, {
    required String partPath,
    required bool unmeteredOnly,
  }) async {
    if (failure != null) return failure!;
    enqueued.add((spec.id, unmeteredOnly));
    return const Success(null);
  }

  @override
  Future<Result<void>> cancel(String modelId) async => const Success(null);

  @override
  Future<Result<ModelDownloadStatus>> status(String modelId) async => Success(
    ModelDownloadStatus(modelId: modelId, state: ModelDownloadState.none),
  );

  @override
  Stream<ModelDownloadStatus> get updates => const Stream.empty();
}

class _FailingSaveStore implements AiModelDecisionStore {
  _FailingSaveStore(this._inner);

  final AiModelDecisionStore _inner;
  bool failSave = false;
  bool failLoad = false;

  @override
  Future<Result<AiModelOnboardingDecision?>> load() async => failLoad
      ? const Failure(StorageFailure('Could not read the choice'))
      : _inner.load();

  @override
  Future<Result<void>> save(AiModelOnboardingDecision decision) async =>
      failSave
      ? const Failure(StorageFailure('Could not save your choice'))
      : _inner.save(decision);
}

class _FailingProfiles implements ProfileRepository {
  @override
  Future<Result<List<ProfileSummary>>> listProfiles() async =>
      const Failure(StorageFailure('Could not read profiles'));

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

void main() {
  late Directory tempDir;
  late AppDatabase db;
  late DriftProfileRepository profileRepo;
  late DriftFhirRecordRepository fhirRepo;
  late _FakeManager manager;
  late _FakeScheduler scheduler;
  late _FailingSaveStore store;
  ProfileRepository? profilesOverride;
  var supported = true;
  var ramMb = 8192;

  setUpAll(verifyHostSqlCipher);

  setUp(() async {
    supported = true;
    profilesOverride = null;
    ramMb = 8192;
    manager = _FakeManager();

    scheduler = _FakeScheduler();
    tempDir = await Directory.systemTemp.createTemp('phr_ai_prompt_');
    db = AppDatabase(
      await openEncryptedExecutor(
        file: File(p.join(tempDir.path, 'prompt.db')),
        passphrase: 'ai-prompt-test-key',
        runInBackground: false,
      ),
    );
    final codec = HostZstdCompressionCodec();
    final payloadCodec = CompressedPayloadCodec(codec);
    fhirRepo = DriftFhirRecordRepository(
      db: db,
      payloadCodec: payloadCodec,
      normalizer: MetricNormalizer(),
    );
    store = _FailingSaveStore(DriftAiModelDecisionStore(db));
    profileRepo = DriftProfileRepository(
      db: db,
      payloadCodec: payloadCodec,
      attachmentStore: AttachmentBlobStore(db, codec),
    );
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  Widget buildApp() => PhrProviderScope(
    overrides: [
      profileRepositoryPortProvider.overrideWithValue(
        profilesOverride ?? profileRepo,
      ),
      fhirRecordRepositoryPortProvider.overrideWithValue(fhirRepo),
      aiModelDecisionStorePortProvider.overrideWithValue(store),
      aiModelPromptSupportedPortProvider.overrideWithValue(
        () async => supported,
      ),
      onDeviceAiRecommendationPortProvider.overrideWithValue(
        () async => Success(
          const ModelCompatibilityEvaluator().evaluateProfile(
            capability: DeviceCapability(
              totalRamMb: ramMb,
              availableRamMb: ramMb ~/ 2,
              freeStorageMb: 50000,
              cpuCores: 8,
            ),
            catalog: manager.catalog,
            installedModelIds: manager.installed,
          ),
        ),
      ),
      onDeviceAiModelManagerPortProvider.overrideWith((ref) async => manager),
      onDeviceAiSchedulerPortProvider.overrideWithValue(scheduler),
      backgroundProcessingServiceProvider.overrideWithValue(
        const NoopBackgroundProcessingService(),
      ),
    ],
    child: const PhrApp(),
  );

  Future<void> launch(WidgetTester tester) async {
    tester.view.physicalSize = const Size(384, 832);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
  }

  Future<void> restart(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
  }

  Future<void> createProfileThroughUi(WidgetTester tester) async {
    await tester.enterText(find.byType(TextFormField).first, 'Priya Sharma');
    await tester.tap(find.text('Female'));
    await tester.pumpAndSettle();
    final create = find.widgetWithText(FilledButton, 'Create Profile');
    await tester.ensureVisible(create);
    await tester.pumpAndSettle();
    await tester.tap(create);
    await tester.pumpAndSettle();
  }

  Future<void> seedProfile() async {
    final result = await ProfileService(repository: profileRepo).createProfile(
      const ProfileInput(
        displayName: 'Priya Sharma',
        gender: ProfileGender.female,
      ),
    );
    expect(result.isSuccess, isTrue);
  }

  String location(WidgetTester tester) {
    final context = tester.element(find.byType(Navigator).first);
    return GoRouter.of(context).state.matchedLocation;
  }

  testWidgets('new user sees the prompt after creating the first profile', (
    tester,
  ) async {
    await launch(tester);
    expect(find.text('Create Your Profile'), findsOneWidget);

    await createProfileThroughUi(tester);

    expect(location(tester), '/onboarding/ai-model');
    expect(find.text('Read your lab reports on this phone'), findsOneWidget);
    expect(find.text('Qwen 2.5 3B Instruct · 2.1 GB'), findsOneWidget);
    expect(find.text('Download now'), findsOneWidget);
    expect(find.text('Wait for Wi-Fi'), findsOneWidget);
    expect(find.text('Continue without AI'), findsOneWidget);
  });

  testWidgets('Download now enqueues on any network and records the decision', (
    tester,
  ) async {
    await launch(tester);
    await createProfileThroughUi(tester);

    await tester.tap(find.text('Download now'));
    await tester.pumpAndSettle();

    expect(scheduler.enqueued, [('qwen2_5_3b_q4', false)]);
    expect(location(tester), '/overview');
    expect(find.text('Import PDF'), findsOneWidget);
    final stored = await DriftAiModelDecisionStore(db).load();
    expect(
      (stored as Success<AiModelOnboardingDecision?>).value,
      AiModelOnboardingDecision.downloadNow,
    );
  });

  testWidgets('Wait for Wi-Fi enqueues unmetered only', (tester) async {
    await launch(tester);
    await createProfileThroughUi(tester);

    await tester.tap(find.text('Wait for Wi-Fi'));
    await tester.pumpAndSettle();

    expect(scheduler.enqueued, [('qwen2_5_3b_q4', true)]);
    expect(location(tester), '/overview');
  });

  testWidgets('a full-storage failure is shown and the prompt still ends', (
    tester,
  ) async {
    scheduler.failure = const Failure(
      ValidationFailure('Not enough free storage'),
    );
    await launch(tester);
    await createProfileThroughUi(tester);

    await tester.tap(find.text('Download now'));
    await tester.pumpAndSettle();

    expect(find.text('Not enough free storage'), findsOneWidget);
    expect(location(tester), '/overview');
    await restart(tester);
    expect(location(tester), '/overview');
  });

  testWidgets(
    'Continue without AI queues nothing and the prompt does not return after restart',
    (tester) async {
      await launch(tester);
      await createProfileThroughUi(tester);

      await tester.tap(find.text('Continue without AI'));
      await tester.pumpAndSettle();
      expect(scheduler.enqueued, isEmpty);
      expect(location(tester), '/overview');

      await restart(tester);

      expect(location(tester), '/overview');
      expect(find.text('Read your lab reports on this phone'), findsNothing);
    },
  );

  testWidgets(
    'existing user without a decision sees the prompt once on launch',
    (tester) async {
      await seedProfile();
      await launch(tester);

      expect(location(tester), '/onboarding/ai-model');

      await tester.tap(find.text('Continue without AI'));
      await tester.pumpAndSettle();
      expect(location(tester), '/overview');

      await restart(tester);
      expect(location(tester), '/overview');
    },
  );

  testWidgets('prompt is skipped on unsupported devices and under 4 GB RAM', (
    tester,
  ) async {
    await seedProfile();
    supported = false;
    await launch(tester);
    expect(location(tester), '/overview');

    supported = true;
    ramMb = 3072;
    await restart(tester);
    expect(location(tester), '/overview');
  });

  testWidgets(
    'the home screen never renders before the prompt for an existing user',
    (tester) async {
      await seedProfile();
      tester.view.physicalSize = const Size(384, 832);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(buildApp());
      var sawPrompt = false;
      for (var i = 0; i < 300 && !sawPrompt; i++) {
        await tester.pump(const Duration(milliseconds: 10));
        expect(find.byType(OverviewTab), findsNothing);
        expect(find.text('Import PDF'), findsNothing);
        sawPrompt = find
            .text('Read your lab reports on this phone')
            .evaluate()
            .isNotEmpty;
      }
      expect(sawPrompt, isTrue);
    },
  );

  testWidgets(
    'a failed save of the choice is shown and does not trap the user',
    (tester) async {
      store.failSave = true;
      await launch(tester);
      await createProfileThroughUi(tester);

      await tester.tap(find.text('Continue without AI'));
      await tester.pumpAndSettle();

      expect(find.text('Could not save your choice'), findsOneWidget);
      expect(location(tester), '/overview');
    },
  );

  testWidgets('a failed save does not stop the download being queued', (
    tester,
  ) async {
    store.failSave = true;
    await launch(tester);
    await createProfileThroughUi(tester);

    await tester.tap(find.text('Wait for Wi-Fi'));
    await tester.pumpAndSettle();

    expect(scheduler.enqueued, [('qwen2_5_3b_q4', true)]);
    expect(location(tester), '/overview');
  });

  testWidgets('a failing choice store skips the prompt instead of blocking', (
    tester,
  ) async {
    await seedProfile();
    store.failLoad = true;
    await launch(tester);

    expect(location(tester), '/overview');
  });

  testWidgets(
    'a profiles load error releases the hold instead of the spinner',
    (tester) async {
      profilesOverride = _FailingProfiles();
      await launch(tester);

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(location(tester), '/overview');
    },
  );

  testWidgets(
    'deleting the model later in the session does not bring the prompt back',
    (tester) async {
      manager.installed.add('qwen2_5_3b_q4');
      await seedProfile();
      await launch(tester);
      expect(location(tester), '/overview');

      manager.installed.clear();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(Navigator).first),
      );
      container.read(routerProvider).go('/settings');
      await tester.pumpAndSettle();

      expect(location(tester), '/settings');
    },
  );
}
