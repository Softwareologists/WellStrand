import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/app/phr_provider_scope.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/normalization/unit_preferences.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/parsing/domain/device_capability.dart';
import 'package:phr/features/parsing/domain/local_llm_extractor.dart';
import 'package:phr/features/parsing/domain/local_model_models.dart';
import 'package:phr/features/parsing/domain/model_compatibility_evaluator.dart';
import 'package:phr/features/parsing/domain/model_download.dart';
import 'package:phr/features/parsing/presentation/ai_model_prompt_controller.dart';
import 'package:phr/features/parsing/presentation/on_device_ai_controller.dart';
import 'package:phr/features/parsing/presentation/on_device_ai_screen.dart';
import 'package:phr/features/settings/presentation/settings_screen.dart';

const _small = 'qwen2_5_1_5b_q4';
const _medium = 'qwen2_5_3b_q4';
const _gemma = 'gemma_3n_e4b_q4';

final _calls = <String>[];

class _FakeManager implements LocalModelManager {
  final installed = <String>{};
  final declined = <String>{};
  String? active;
  bool declineFails = false;

  @override
  List<LocalModelSpec> get catalog => LocalModelCatalog.builtIn;

  @override
  Future<Result<String?>> getActiveModelId() async => Success(active);

  @override
  Future<Result<void>> setActiveModelId(String? modelId) async {
    _calls.add('setActive:$modelId');
    active = modelId;
    return const Success(null);
  }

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
  Future<Result<void>> discardPartial(String modelId) async {
    _calls.add('discard:$modelId');
    return const Success(null);
  }

  @override
  Future<Result<void>> recordDeclined(String modelId) async {
    _calls.add('declined:$modelId');
    if (declineFails) return const Failure(StorageFailure('Could not save'));
    declined.add(modelId);
    return const Success(null);
  }

  @override
  Future<Result<bool>> isDeclined(String modelId) async =>
      Success(declined.contains(modelId));

  @override
  Future<Result<bool>> deleteModel(String modelId) async {
    _calls.add('delete:$modelId');
    return Success(installed.remove(modelId));
  }
}

class _FakeScheduler implements ModelDownloadScheduler {
  final enqueued = <(String, bool)>[];
  final cancelled = <String>[];
  // ignore: close_sinks
  final controller = StreamController<ModelDownloadStatus>.broadcast();
  Failure<void>? enqueueFailure;

  @override
  Future<Result<void>> enqueue(
    LocalModelSpec spec, {
    required String partPath,
    required bool unmeteredOnly,
  }) async {
    if (enqueueFailure != null) return enqueueFailure!;
    enqueued.add((spec.id, unmeteredOnly));
    return const Success(null);
  }

  @override
  Future<Result<void>> cancel(String modelId) async {
    cancelled.add(modelId);
    return const Success(null);
  }

  @override
  Future<Result<ModelDownloadStatus>> status(String modelId) async => Success(
    ModelDownloadStatus(modelId: modelId, state: ModelDownloadState.none),
  );

  @override
  Stream<ModelDownloadStatus> get updates => controller.stream;
}

class _FakeRuntime implements OnDeviceAiRuntime {
  final activations = <(String?, String?)>[];

  @override
  Future<void> setActiveModel(LocalModelSpec? spec, String? path) async {
    _calls.add('runtime:${spec?.id}');
    activations.add((spec?.id, path));
  }

  @override
  Future<void> unload(LlmUnloadReason reason) async =>
      _calls.add('unload:${reason.name}');
}

void main() {
  late _FakeManager manager;
  late _FakeScheduler scheduler;
  late _FakeRuntime runtime;
  var failRecommendation = false;
  var runtimeSupported = true;
  late Future<List<ModelDownloadStatus>> Function() reconcile;

  setUp(() {
    _calls.clear();
    failRecommendation = false;
    runtimeSupported = true;
    reconcile = () async => const [];
    manager = _FakeManager();
    scheduler = _FakeScheduler();
    runtime = _FakeRuntime();
  });

  tearDown(() => scheduler.controller.close());

  Future<void> openScreen(WidgetTester tester) async {
    const capability = DeviceCapability(
      totalRamMb: 6144,
      availableRamMb: 1500,
      freeStorageMb: 20000,
      cpuCores: 8,
    );
    await tester.pumpWidget(
      PhrProviderScope(
        overrides: [
          onDeviceAiModelManagerPortProvider.overrideWith(
            (ref) async => manager,
          ),
          onDeviceAiSchedulerPortProvider.overrideWithValue(scheduler),
          onDeviceAiRuntimePortProvider.overrideWithValue(runtime),
          onDeviceAiRecommendationPortProvider.overrideWithValue(
            () async => failRecommendation
                ? const Failure(StorageFailure('Could not read capabilities'))
                : Success(
                    const ModelCompatibilityEvaluator().evaluateProfile(
                      capability: capability,
                      catalog: manager.catalog,
                      installedModelIds: manager.installed,
                    ),
                  ),
          ),
          onDeviceAiReconcilePortProvider.overrideWithValue(() => reconcile()),
          aiModelPromptSupportedPortProvider.overrideWithValue(
            () async => runtimeSupported,
          ),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => SettingsScreen(
              profileCount: 1,
              retentionModeAsync: const AsyncValue.data(null),
              unitPreferences: const UnitPreferences(
                defaultSystem: UnitSystem.conventional,
              ),
              onUnitSystemChanged: (_) {},
              onClearUnitOverrides: () {},
              onManageProfiles: () {},
              onOpenCloudBackup: () {},
              onOpenLearnedTemplates: () {},
              onToggleKeepPdfs: (_) {},
              onOpenExport: () {},
              onOpenOnDeviceAi: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const OnDeviceAiScreen(),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final row = find.byKey(const ValueKey('settings_on_device_ai_row'));
    await tester.scrollUntilVisible(row, 200);
    await tester.tap(row);
    await tester.pumpAndSettle();
  }

  Finder key(String k) => find.byKey(ValueKey(k));

  Future<void> chooseDownload(WidgetTester tester, String label) async {
    await tester.tap(key('model_download_$_small'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  testWidgets('lists catalog models with install state and recommendation', (
    tester,
  ) async {
    await openScreen(tester);

    expect(
      find.text(
        'Recommended for this phone: ${userFacingModelName(LocalModelCatalog.builtIn[1])}',
      ),
      findsOneWidget,
    );
    expect(key('model_download_$_small'), findsOneWidget);
    expect(key('model_download_$_medium'), findsOneWidget);
    expect(key('model_download_$_gemma'), findsNothing);
    expect(find.textContaining('Requires at least 8 GB RAM'), findsOneWidget);
  });

  testWidgets('Wait for Wi-Fi enqueues with unmeteredOnly', (tester) async {
    await openScreen(tester);
    await chooseDownload(tester, 'Wait for Wi-Fi');

    expect(scheduler.enqueued, [(_small, true)]);
    expect(find.text('Waiting for Wi-Fi'), findsOneWidget);
    expect(key('model_cancel_$_small'), findsOneWidget);
  });

  testWidgets('Download now enqueues on any network and shows progress', (
    tester,
  ) async {
    await openScreen(tester);
    await chooseDownload(tester, 'Download now');
    scheduler.controller.add(
      const ModelDownloadStatus(
        modelId: _small,
        state: ModelDownloadState.running,
        receivedBytes: 500,
        totalBytes: 1000,
      ),
    );
    await tester.pumpAndSettle();

    expect(scheduler.enqueued, [(_small, false)]);
    final bar = tester.widget<LinearProgressIndicator>(
      find.byType(LinearProgressIndicator),
    );
    expect(bar.value, 0.5);
  });

  testWidgets('shows the storage failure message from enqueue', (tester) async {
    scheduler.enqueueFailure = const Failure(
      ValidationFailure('Not enough free storage'),
    );
    await openScreen(tester);
    await chooseDownload(tester, 'Download now');

    expect(find.text('Not enough free storage'), findsOneWidget);
    expect(key('model_download_$_small'), findsOneWidget);
  });

  testWidgets('Cancel stops the download and records a decline', (
    tester,
  ) async {
    await openScreen(tester);
    await chooseDownload(tester, 'Wait for Wi-Fi');
    await tester.tap(key('model_cancel_$_small'));
    await tester.pumpAndSettle();

    expect(scheduler.cancelled, [_small]);
    expect(_calls, contains('discard:$_small'));
    expect(manager.declined, {_small});
    expect(key('model_download_$_small'), findsOneWidget);
  });

  testWidgets('a download that finishes while the screen is open shows as '
      'active', (tester) async {
    await openScreen(tester);
    expect(key('model_download_$_medium'), findsOneWidget);

    reconcile = () async {
      manager.installed.add(_medium);
      manager.active = _medium;
      return const [];
    };
    scheduler.controller.add(
      const ModelDownloadStatus(
        modelId: _medium,
        state: ModelDownloadState.completed,
      ),
    );
    await tester.pumpAndSettle();

    expect(key('model_delete_$_medium'), findsOneWidget);
    expect(key('model_download_$_medium'), findsNothing);
    expect(find.textContaining('Active'), findsOneWidget);
  });

  testWidgets('offers no download when the runtime is unsupported', (
    tester,
  ) async {
    runtimeSupported = false;
    await openScreen(tester);

    expect(key('model_download_$_small'), findsNothing);
    expect(key('model_download_$_medium'), findsNothing);
    expect(
      find.text('This phone cannot run an on-device model.'),
      findsOneWidget,
    );
  });

  testWidgets('Tapping an installed model makes it active', (tester) async {
    manager.installed.addAll({_small, _medium});
    manager.active = _small;
    await openScreen(tester);
    await tester.tap(key('model_row_$_medium'));
    await tester.pumpAndSettle();

    expect(manager.active, _medium);
    expect(runtime.activations, [(_medium, '/models/$_medium.gguf')]);
  });

  testWidgets('Delete removes the model and clears the active marker', (
    tester,
  ) async {
    manager.installed.add(_medium);
    manager.active = _medium;
    await openScreen(tester);
    await tester.tap(key('model_delete_$_medium'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(manager.installed, {_medium});

    await tester.tap(key('model_delete_$_medium'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();

    expect(manager.installed, isEmpty);
    expect(manager.active, isNull);
    expect(manager.declined, {_medium});
    expect(runtime.activations, [(null, null)]);
    expect(_calls, [
      'unload:deleted',
      'delete:$_medium',
      'setActive:null',
      'runtime:null',
      'declined:$_medium',
    ]);
    expect(key('model_download_$_medium'), findsOneWidget);
  });

  testWidgets('a failed download shows Download again with the error', (
    tester,
  ) async {
    await openScreen(tester);
    await chooseDownload(tester, 'Download now');
    scheduler.controller.add(
      const ModelDownloadStatus(
        modelId: _small,
        state: ModelDownloadState.failed,
        error: 'Checksum mismatch',
      ),
    );
    await tester.pumpAndSettle();

    expect(key('model_download_$_small'), findsOneWidget);
    expect(key('model_cancel_$_small'), findsNothing);
    expect(find.textContaining('Checksum mismatch'), findsOneWidget);
  });

  testWidgets('reopening the screen shows the current install state', (
    tester,
  ) async {
    await openScreen(tester);
    expect(key('model_delete_$_medium'), findsNothing);

    await tester.pageBack();
    await tester.pumpAndSettle();
    manager.installed.add(_medium);
    await tester.tap(find.byKey(const ValueKey('settings_on_device_ai_row')));
    await tester.pumpAndSettle();

    expect(key('model_delete_$_medium'), findsOneWidget);
  });

  testWidgets('a failed refresh after delete keeps the model list', (
    tester,
  ) async {
    manager.installed.add(_medium);
    await openScreen(tester);
    failRecommendation = true;
    await tester.tap(key('model_delete_$_medium'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();

    expect(key('model_delete_$_medium'), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
    expect(find.text('Could not read capabilities'), findsOneWidget);
  });

  testWidgets('a failed decline record after cancel is shown', (tester) async {
    await openScreen(tester);
    await chooseDownload(tester, 'Wait for Wi-Fi');
    manager.declineFails = true;
    await tester.tap(key('model_cancel_$_small'));
    await tester.pumpAndSettle();

    expect(find.text('Could not save'), findsOneWidget);
  });
}
