import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType;

import 'package:material_ui/material_ui.dart';

/// Material 3 window width size classes.
enum WindowSizeClass {
  compact,
  medium,
  expanded;

  static const double mediumBreakpoint = 600;
  static const double expandedBreakpoint = 840;

  static WindowSizeClass fromWidth(double width) {
    if (width >= expandedBreakpoint) return WindowSizeClass.expanded;
    if (width >= mediumBreakpoint) return WindowSizeClass.medium;
    return WindowSizeClass.compact;
  }

  static WindowSizeClass of(BuildContext context) {
    return fromWidth(MediaQuery.sizeOf(context).width);
  }
}

/// Returns a vertical fold or hinge splitting the window left/right, if any.
DisplayFeature? verticalDisplayFeatureOf(BuildContext context) {
  final width = MediaQuery.sizeOf(context).width;
  for (final feature in MediaQuery.displayFeaturesOf(context)) {
    final isSplitType =
        feature.type == DisplayFeatureType.hinge ||
        feature.type == DisplayFeatureType.fold;
    if (!isSplitType) continue;
    final bounds = feature.bounds;
    final isVertical = bounds.height > bounds.width;
    final splitsHorizontally = bounds.left > 0 && bounds.right < width;
    final activeSeparation =
        bounds.width > 0 ||
        feature.state == DisplayFeatureState.postureHalfOpened;
    if (isVertical && splitsHorizontally && activeSeparation) {
      return feature;
    }
  }
  return null;
}

/// Centers content inside a maximum readable width while keeping outer
/// scrollbars flush to the screen edge.
class ReadableWidthContainer extends StatelessWidget {
  const ReadableWidthContainer({
    super.key,
    this.maxWidth = 720,
    required this.child,
  });

  final double maxWidth;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
  }
}

/// Shows [listPane] and [detailPane] side by side on expanded windows or when
/// a vertical foldable hinge splits the screen; otherwise shows [listPane].
class ListDetailPane extends StatelessWidget {
  const ListDetailPane({
    super.key,
    required this.listPane,
    required this.detailPane,
    this.listWidthFraction = 0.42,
    this.minListWidth = 340,
    this.maxListWidth = 440,
    this.breakpoint = WindowSizeClass.expandedBreakpoint,
  });

  final Widget listPane;
  final Widget detailPane;
  final double listWidthFraction;
  final double minListWidth;
  final double maxListWidth;
  final double breakpoint;

  @override
  Widget build(BuildContext context) {
    final hinge = verticalDisplayFeatureOf(context);
    final dividerColor = Theme.of(context).colorScheme.outlineVariant;

    return LayoutBuilder(
      builder: (context, constraints) {
        if (hinge != null && hinge.bounds.left < constraints.maxWidth) {
          final leftWidth = hinge.bounds.left.clamp(0.0, constraints.maxWidth);
          final gapWidth = hinge.bounds.width;
          return Row(
            children: [
              SizedBox(width: leftWidth, child: listPane),
              if (gapWidth > 0)
                SizedBox(
                  width: gapWidth,
                  child: Center(
                    child: VerticalDivider(width: 1, color: dividerColor),
                  ),
                )
              else
                VerticalDivider(width: 1, color: dividerColor),
              Expanded(child: detailPane),
            ],
          );
        }

        if (constraints.maxWidth >= breakpoint) {
          final listWidth = (constraints.maxWidth * listWidthFraction).clamp(
            minListWidth,
            maxListWidth,
          );
          return Row(
            children: [
              SizedBox(width: listWidth, child: listPane),
              VerticalDivider(width: 1, color: dividerColor),
              Expanded(child: detailPane),
            ],
          );
        }

        return listPane;
      },
    );
  }
}
