import 'package:material_ui/material_ui.dart';

/// Exposes whether an enclosing shell already renders a leading Import PDF FAB
/// in its navigation rail, so tab screens suppress duplicate bottom-right FABs
/// only inside the rail shell while keeping them in standalone widget tests.
class AppShellScope extends InheritedWidget {
  const AppShellScope({
    super.key,
    required this.hasRailImportFab,
    required super.child,
  });

  final bool hasRailImportFab;

  static bool hasRailFab(BuildContext context) {
    return context
            .dependOnInheritedWidgetOfExactType<AppShellScope>()
            ?.hasRailImportFab ??
        false;
  }

  @override
  bool updateShouldNotify(AppShellScope oldWidget) =>
      hasRailImportFab != oldWidget.hasRailImportFab;
}
