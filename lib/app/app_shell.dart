import 'dart:async';

import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/app/route_wrappers.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/core/theme/system_ui.dart';
import 'package:phr/core/widgets/adaptive_layout.dart';
import 'package:phr/core/widgets/app_shell_scope.dart';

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

  void _onSelectBranch(int index) {
    widget.navigationShell.goBranch(
      index,
      initialLocation: index == widget.navigationShell.currentIndex,
    );
  }

  @override
  Widget build(BuildContext context) {
    final layout = context.layoutTokens;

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
                                  ? 'Collapse navigation'
                                  : 'Expand navigation',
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
                                label: const Text('Import PDF'),
                              )
                            else
                              FloatingActionButton(
                                key: const ValueKey(
                                  'shell_rail_import_pdf_fab',
                                ),
                                heroTag: 'shell_rail_import_pdf_fab',
                                tooltip: 'Import PDF',
                                onPressed: () =>
                                    unawaited(launchPdfImport(context, ref)),
                                child: const Icon(Icons.add_rounded),
                              ),
                          ],
                        ),
                      ),
                      destinations: [
                        for (final dest in kAppDestinations)
                          NavigationRailDestination(
                            icon: Icon(dest.icon),
                            selectedIcon: Icon(dest.selectedIcon),
                            label: Text(dest.label),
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
                for (final dest in kAppDestinations)
                  NavigationDestination(
                    icon: Icon(dest.icon),
                    selectedIcon: Icon(dest.selectedIcon),
                    label: dest.label,
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
