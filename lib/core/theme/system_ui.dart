import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:material_ui/material_ui.dart';

/// Transparent edge-to-edge system bars whose icons contrast with a theme of
/// [themeBrightness].
///
/// [navigationBarContrastEnforced] lets Android draw its translucent scrim
/// behind 3-button navigation (gesture navigation stays transparent); turn it
/// off only where an opaque surface such as a docked `NavigationBar` already
/// sits behind the system navigation bar.
SystemUiOverlayStyle edgeToEdgeOverlayStyle(
  Brightness themeBrightness, {
  bool navigationBarContrastEnforced = true,
}) {
  final isDark = themeBrightness == Brightness.dark;
  final iconBrightness = isDark ? Brightness.light : Brightness.dark;
  return SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: iconBrightness,
    statusBarBrightness: themeBrightness,
    systemStatusBarContrastEnforced: false,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarDividerColor: Colors.transparent,
    systemNavigationBarIconBrightness: iconBrightness,
    systemNavigationBarContrastEnforced: navigationBarContrastEnforced,
  );
}
