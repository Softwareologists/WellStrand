import 'dart:async';

import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/app/route_wrappers.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/core/theme/system_ui.dart';
import 'package:phr/core/widgets/adaptive_layout.dart';
import 'package:phr/core/widgets/app_shell_scope.dart';
import 'package:phr/features/import/presentation/pdf_import_controller.dart';
import 'package:phr/features/profiles/presentation/profiles_controller.dart';
import 'package:phr/features/security/presentation/app_lock_controller.dart';

enum _ResumeImportAction { resume, discard }

class AppDestination {
  const AppDestination({
    required this.label,
    required this.icon,
    required this.selectedIcon,
  });

  final String label;
  final IconData icon;
  final IconData selectedIcon;
}

const List<AppDestination> kAppDestinations = [
  AppDestination(
    label: 'Overview',
    icon: Icons.home_outlined,
    selectedIcon: Icons.home_rounded,
  ),
  AppDestination(
    label: 'Records',
    icon: Icons.description_outlined,
    selectedIcon: Icons.description_rounded,
  ),
  AppDestination(
    label: 'Trends',
    icon: Icons.show_chart_rounded,
    selectedIcon: Icons.show_chart_rounded,
  ),
  AppDestination(
    label: 'Settings',
    icon: Icons.settings_outlined,
    selectedIcon: Icons.settings_rounded,
  ),
];

class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  bool? _railExtendedOverride;
  bool _resumeDialogOpen = false;
  bool _resumeCheckScheduled = false;

  void _onSelectBranch(int index) {
    widget.navigationShell.goBranch(
      index,
      initialLocation: index == widget.navigationShell.currentIndex,
    );
  }

  String _destinationLabel(AppLocalizations l10n, int index) => switch (index) {
    0 => l10n.shellNavOverview,
    1 => l10n.shellNavRecords,
    2 => l10n.shellNavTrends,
    3 => l10n.shellNavSettings,
    _ => kAppDestinations[index].label,
  };

  Future<void> _maybeShowResumeImportDialog() async {
    if (_resumeDialogOpen || !mounted) return;
    final l10n = context.l10n;
    final importState = ref.read(pdfImportControllerProvider);
    if (importState.stage != PdfImportStage.reviewing ||
        !importState.pendingResumePrompt) {
      return;
    }
    final snapshot = ref.read(profilesControllerProvider).value;
    if (snapshot == null || snapshot.profiles.isEmpty) return;

    final lockService = ref.read(appLockServicePortProvider);
    if (lockService != null) {
      final lockAsync = ref.read(appLockControllerProvider);
      if (lockAsync.isLoading || lockAsync.value?.isLocked == true) return;
    }

    final notifier = ref.read(pdfImportControllerProvider.notifier);
    final targetId =
        importState.targetProfile?.id ?? importState.targetProfileId;
    final targetProfile = targetId == null
        ? snapshot.activeProfile
        : snapshot.profiles.where((p) => p.id == targetId).firstOrNull;
    if (targetProfile == null) {
      notifier.discard();
      return;
    }

    notifier.markResumePromptHandled();
    notifier.attachTargetProfile(targetProfile);
    _resumeDialogOpen = true;
    try {
      final title = importState.draft?.reportTitle.trim();
      final reportLabel = (title != null && title.isNotEmpty)
          ? title
          : (importState.fileName ?? l10n.shellResumeImportDefaultReport);
      final resultCount = importState.draft?.observations.length ?? 0;
      final baseMessage = snapshot.profiles.length > 1
          ? l10n.shellResumeImportBodyForProfile(
              reportLabel,
              resultCount,
              targetProfile.displayName,
            )
          : l10n.shellResumeImportBody(reportLabel, resultCount);
      final contentMessage = importState.savedMatchCount > 0
          ? '$baseMessage ${l10n.shellResumeImportSavedMatchesNote}'
          : baseMessage;

      final action = await showDialog<_ResumeImportAction>(
        context: context,
        builder: (dialogContext) {
          final dialogL10n = dialogContext.l10n;
          return AlertDialog(
            title: Text(dialogL10n.shellResumeImportTitle),
            content: Text(contentMessage),
            actions: [
              TextButton(
                key: const ValueKey('resume_import_discard_button'),
                onPressed: () =>
                    Navigator.of(dialogContext)
                        .pop(_ResumeImportAction.discard),
                child: Text(dialogL10n.commonDiscard),
              ),
              FilledButton(
                key: const ValueKey('resume_import_continue_button'),
                onPressed: () =>
                    Navigator.of(dialogContext).pop(_ResumeImportAction.resume),
                child: Text(dialogL10n.commonContinue),
              ),
            ],
          );
        },
      );
      if (!mounted) return;
      switch (action) {
        case _ResumeImportAction.discard:
          notifier.discard();
        case _ResumeImportAction.resume:
          unawaited(launchPdfImport(context, ref));
        case null:
          break;
      }
    } finally {
      _resumeDialogOpen = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final layout = context.layoutTokens;
    final importState = ref.watch(pdfImportControllerProvider);
    final profilesSnapshot = ref.watch(profilesControllerProvider).value;
    final lockService = ref.watch(appLockServicePortProvider);
    final lockAsync = lockService != null
        ? ref.watch(appLockControllerProvider)
        : null;
    final isUnlocked =
        lockService == null ||
        (lockAsync != null &&
            !lockAsync.isLoading &&
            lockAsync.value?.isLocked != true);
    if (!_resumeDialogOpen &&
        !_resumeCheckScheduled &&
        importState.stage == PdfImportStage.reviewing &&
        importState.pendingResumePrompt &&
        profilesSnapshot != null &&
        profilesSnapshot.profiles.isNotEmpty &&
        isUnlocked) {
      _resumeCheckScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _resumeCheckScheduled = false;
        if (mounted) unawaited(_maybeShowResumeImportDialog());
      });
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final useRail = constraints.maxWidth >= layout.railBreakpoint;
        if (useRail) {
          final defaultExtended =
              constraints.maxWidth >= layout.extendedRailBreakpoint &&
              verticalDisplayFeatureOf(context) == null;
          final extended = _railExtendedOverride ?? defaultExtended;
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: edgeToEdgeOverlayStyle(Theme.of(context).brightness),
            child: Scaffold(
              body: Row(
                children: [
                  SafeArea(
                    right: false,
                    child: NavigationRail(
                      selectedIndex: widget.navigationShell.currentIndex,
                      onDestinationSelected: _onSelectBranch,
                      extended: extended,
                      labelType: extended
                          ? NavigationRailLabelType.none
                          : NavigationRailLabelType.all,
                      leading: Padding(
                        padding: const EdgeInsets.only(top: 8, bottom: 12),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: extended
                              ? CrossAxisAlignment.start
                              : CrossAxisAlignment.center,
                          children: [
                            IconButton(
                              key: const ValueKey('shell_rail_toggle_button'),
                              tooltip: extended
                                  ? l10n.shellCollapseNavigationTooltip
                                  : l10n.shellExpandNavigationTooltip,
                              onPressed: () {
                                setState(() {
                                  _railExtendedOverride = !extended;
                                });
                              },
                              icon: Icon(
                                extended
                                    ? Icons.menu_open_rounded
                                    : Icons.menu_rounded,
                              ),
                            ),
                            const SizedBox(height: 12),
                            if (extended)
                              FloatingActionButton.extended(
                                key: const ValueKey(
                                  'shell_rail_import_pdf_fab',
                                ),
                                heroTag: 'shell_rail_import_pdf_fab',
                                onPressed: () =>
                                    unawaited(launchPdfImport(context, ref)),
                                icon: const Icon(Icons.add_rounded),
                                label: Text(l10n.commonImportPdf),
                              )
                            else
                              FloatingActionButton(
                                key: const ValueKey(
                                  'shell_rail_import_pdf_fab',
                                ),
                                heroTag: 'shell_rail_import_pdf_fab',
                                tooltip: l10n.commonImportPdf,
                                onPressed: () =>
                                    unawaited(launchPdfImport(context, ref)),
                                child: const Icon(Icons.add_rounded),
                              ),
                          ],
                        ),
                      ),
                      destinations: [
                        for (var i = 0; i < kAppDestinations.length; i++)
                          NavigationRailDestination(
                            icon: Icon(kAppDestinations[i].icon),
                            selectedIcon: Icon(
                              kAppDestinations[i].selectedIcon,
                            ),
                            label: Text(_destinationLabel(l10n, i)),
                          ),
                      ],
                    ),
                  ),
                  VerticalDivider(
                    width: 1,
                    color: Theme.of(context).colorScheme.outlineVariant,
                  ),
                  Expanded(
                    child: MediaQuery.removePadding(
                      context: context,
                      removeLeft: true,
                      child: AppShellScope(
                        hasRailImportFab: true,
                        child: widget.navigationShell,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        return Scaffold(
          body: AppShellScope(
            hasRailImportFab: false,
            child: widget.navigationShell,
          ),
          bottomNavigationBar: AnnotatedRegion<SystemUiOverlayStyle>(
            value: edgeToEdgeOverlayStyle(
              Theme.of(context).brightness,
              navigationBarContrastEnforced: false,
            ),
            child: NavigationBar(
              selectedIndex: widget.navigationShell.currentIndex,
              onDestinationSelected: _onSelectBranch,
              destinations: [
                for (var i = 0; i < kAppDestinations.length; i++)
                  NavigationDestination(
                    icon: Icon(kAppDestinations[i].icon),
                    selectedIcon: Icon(kAppDestinations[i].selectedIcon),
                    label: _destinationLabel(l10n, i),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
