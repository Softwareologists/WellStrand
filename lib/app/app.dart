import 'dart:async';

import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/app/router.dart';
import 'package:phr/app/theme.dart';
import 'package:phr/core/brand.dart';
import 'package:phr/core/theme/system_ui.dart';
import 'package:phr/features/backup/presentation/auto_backup_controller.dart';
import 'package:phr/features/import/presentation/pdf_import_controller.dart';
import 'package:phr/features/parsing/data/parsing_providers.dart';
import 'package:phr/features/parsing/domain/local_llm_extractor.dart';
import 'package:phr/features/security/presentation/app_lock_controller.dart';
import 'package:phr/features/security/presentation/app_lock_screen.dart';

class PhrApp extends ConsumerStatefulWidget {
  const PhrApp({super.key});

  @override
  ConsumerState<PhrApp> createState() => _PhrAppState();
}

class _PhrAppState extends ConsumerState<PhrApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ref.read(localLlmRuntimeProvider);
    ref.read(modelDownloadReconcilerProvider);
    ref.read(autoBackupServiceProvider)?.start();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Future<bool> didPopRoute() {
    final lockService = ref.read(appLockServicePortProvider);
    if (lockService != null) {
      final lockAsync = ref.read(appLockControllerProvider);
      if (lockAsync.isLoading || lockAsync.value?.isLocked == true) {
        return Future<bool>.value(true);
      }
    }
    return super.didPopRoute();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final notifier = ref.read(appLockControllerProvider.notifier);
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        notifier.onAppBackgrounded();
        ref.read(pdfImportControllerProvider.notifier).setAppInBackground(true);
        unawaited(
          ref.read(localLlmRuntimeProvider).unload(LlmUnloadReason.background),
        );
      case AppLifecycleState.resumed:
        notifier.onAppResumed();
        ref
            .read(pdfImportControllerProvider.notifier)
            .setAppInBackground(false);
        ref.read(localLlmRuntimeProvider).enterForeground();
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        // Ignore inactive so OS biometric prompts do not trigger background locking.
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(routerProvider);

    return MaterialApp.router(
      title: Brand.name,
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      supportedLocales: const [Locale('en')],
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      highContrastTheme: AppTheme.highContrastLight(),
      highContrastDarkTheme: AppTheme.highContrastDark(),
      routerConfig: router,
      builder: (context, child) {
        final lockService = ref.watch(appLockServicePortProvider);
        final lockAsync = ref.watch(appLockControllerProvider);
        if (lockService != null && lockAsync.isLoading) {
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: edgeToEdgeOverlayStyle(Theme.of(context).brightness),
            child: const Scaffold(body: Center(child: LoadingIndicator())),
          );
        }
        final locked = lockAsync.value?.isLocked == true;
        return Stack(
          children: [
            TickerMode(
              enabled: !locked,
              child: Offstage(
                offstage: locked,
                child: child ?? const SizedBox.shrink(),
              ),
            ),
            if (locked)
              Navigator(
                pages: const [MaterialPage<void>(child: AppLockScreen())],
                onDidRemovePage: (_) {},
              ),
          ],
        );
      },
    );
  }
}
