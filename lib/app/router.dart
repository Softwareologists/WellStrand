import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/app/app_shell.dart';
import 'package:phr/app/route_wrappers.dart';
import 'package:phr/features/backup/presentation/auto_backup_controller.dart';
import 'package:phr/features/parsing/presentation/ai_model_prompt_controller.dart';
import 'package:phr/features/parsing/presentation/ai_model_prompt_screen.dart';
import 'package:phr/features/parsing/presentation/learned_templates_screen.dart';
import 'package:phr/features/parsing/presentation/on_device_ai_screen.dart';
import 'package:phr/features/profiles/domain/profile_models.dart';
import 'package:phr/features/profiles/presentation/manage_profiles_screen.dart';
import 'package:phr/features/profiles/presentation/onboarding_profile_screen.dart';
import 'package:phr/features/profiles/presentation/profiles_controller.dart';
import 'package:phr/features/security/presentation/app_lock_settings_screen.dart';
import 'package:phr/features/settings/presentation/match_rules_screen.dart';
import 'package:phr/features/settings/presentation/privacy_policy_screen.dart';

class _RouterRefreshNotifier extends ChangeNotifier {
  void trigger() => notifyListeners();
}

/// Shows the prompt only once the profiles have loaded and exist, so a fresh
/// install never flashes it before the redirect to profile creation.
class _AiModelPromptGate extends ConsumerWidget {
  const _AiModelPromptGate();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasProfiles =
        ref.watch(profilesControllerProvider).value?.profiles.isNotEmpty ??
        false;
    if (!hasProfiles) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return const AiModelPromptScreen();
  }
}

final routerProvider = Provider<GoRouter>((ref) {
  final refreshNotifier = _RouterRefreshNotifier();
  ref.listen<AsyncValue<ProfilesSnapshot>>(profilesControllerProvider, (
    previous,
    next,
  ) {
    final prevHas = previous?.value?.profiles.isNotEmpty;
    final nextHas = next.value?.profiles.isNotEmpty;
    if (prevHas != nextHas || next.hasError) {
      refreshNotifier.trigger();
    }
  });

  ref.listen(pendingRestoreProvider, (previous, next) {
    refreshNotifier.trigger();
  });

  var promptResolvedOnce = false;
  ref.listen<AsyncValue<bool>>(aiModelPromptNeededProvider, (previous, next) {
    if (next.isLoading) return;
    promptResolvedOnce = true;
    refreshNotifier.trigger();
  });

  final router = GoRouter(
    initialLocation: '/overview',
    refreshListenable: refreshNotifier,
    redirect: (context, state) {
      final profilesState = ref.read(profilesControllerProvider);
      if (profilesState.isLoading && !promptResolvedOnce) {
        final held = state.matchedLocation.startsWith('/onboarding');
        return held ? null : '/onboarding/ai-model';
      }
      if (profilesState.hasError) {
        return state.matchedLocation == '/onboarding/ai-model'
            ? '/overview'
            : null;
      }
      if (profilesState.isLoading) return null;
      final snapshot = profilesState.value;
      if (snapshot == null) return null;

      final hasProfiles = snapshot.profiles.isNotEmpty;
      final location = state.matchedLocation;

      final pendingRestore = ref.read(pendingRestoreProvider);
      if (!hasProfiles &&
          pendingRestore != null &&
          location != '/onboarding/restore') {
        return '/onboarding/restore';
      }
      if (!hasProfiles && pendingRestore != null) return null;
      if (!hasProfiles && location != '/onboarding') {
        return '/onboarding';
      }
      if (!hasProfiles) return null;

      final prompt = ref.read(aiModelPromptNeededProvider);
      final inOnboarding =
          location == '/onboarding' ||
          location == '/onboarding/restore' ||
          location == '/onboarding/ai-model';
      if (prompt.isLoading && !promptResolvedOnce && !inOnboarding) {
        return '/onboarding/ai-model';
      }
      final promptNeeded = !prompt.isLoading && (prompt.value ?? false);
      if (promptNeeded && !inOnboarding) return '/onboarding/ai-model';
      if (inOnboarding && !promptNeeded && !prompt.isLoading) {
        return '/overview';
      }
      if (location == '/onboarding' || location == '/onboarding/restore') {
        return '/onboarding/ai-model';
      }
      return null;
    },
    routes: [
      GoRoute(
        path: '/onboarding',
        builder: (context, state) => const OnboardingProfileScreen(),
      ),
      GoRoute(
        path: '/onboarding/restore',
        builder: (context, state) => const RestoreBackupRoute(),
      ),
      GoRoute(
        path: '/onboarding/ai-model',
        builder: (context, state) => const _AiModelPromptGate(),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return AppShell(navigationShell: navigationShell);
        },
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/overview',
                builder: (context, state) => const OverviewTab(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/records',
                builder: (context, state) => const RecordsTab(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/trends',
                builder: (context, state) => const TrendsTab(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/settings',
                builder: (context, state) => const SettingsTab(),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/visit',
        builder: (context, state) => const VisitPrepRoute(),
      ),
      GoRoute(
        path: '/profiles',
        builder: (context, state) => const ManageProfilesScreen(),
      ),
      GoRoute(
        path: '/templates',
        builder: (context, state) => const LearnedTemplatesScreen(),
      ),
      GoRoute(
        path: '/settings/on-device-ai',
        builder: (context, state) => const OnDeviceAiScreen(),
      ),
      GoRoute(
        path: '/settings/security',
        builder: (context, state) => const AppLockSettingsScreen(),
      ),
      GoRoute(
        path: '/settings/backup',
        builder: (context, state) => const BackupRestoreRoute(),
      ),
      GoRoute(
        path: '/settings/cloud-backup',
        builder: (context, state) => const CloudBackupRoute(),
      ),
      GoRoute(
        path: '/settings/match-rules',
        builder: (context, state) => const MatchRulesScreen(),
      ),
      GoRoute(
        path: '/settings/privacy',
        builder: (context, state) => const PrivacyPolicyScreen(),
      ),
      GoRoute(
        path: '/settings/health-sync',
        builder: (context, state) => const HealthSyncRoute(),
      ),
      GoRoute(
        path: '/qr/send',
        builder: (context, state) => QrSendRoute(args: state.extra),
      ),
      GoRoute(
        path: '/qr/receive',
        builder: (context, state) => const QrReceiveRoute(),
      ),
      GoRoute(
        path: '/export/pdf',
        builder: (context, state) => PdfReportRoute(args: state.extra),
      ),
      GoRoute(
        path: '/records/:reportId',
        builder: (context, state) =>
            ReportDetailRoute(reportId: state.pathParameters['reportId']!),
      ),
      GoRoute(
        path: '/trends/metric/:code',
        builder: (context, state) => MetricTrendDetailRoute(
          canonicalCode: Uri.decodeComponent(state.pathParameters['code']!),
        ),
      ),
      GoRoute(
        path: '/import',
        builder: (context, state) => ImportPdfRoute(
          initialProfile: state.extra is ProfileSummary
              ? state.extra as ProfileSummary
              : null,
        ),
      ),
    ],
  );

  ref.onDispose(() {
    refreshNotifier.dispose();
    router.dispose();
  });

  return router;
});
