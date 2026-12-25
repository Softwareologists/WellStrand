import 'dart:math' as math;
import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType;

import 'package:flutter/rendering.dart'
    show BoxParentData, RenderBox, RenderObject, SliverPhysicalParentData;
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

bool _isFoldOrHinge(DisplayFeature feature) =>
    feature.type == DisplayFeatureType.hinge ||
    feature.type == DisplayFeatureType.fold;

/// Returns a vertical fold or hinge splitting the window left/right (book
/// posture), if any.
DisplayFeature? verticalDisplayFeatureOf(BuildContext context) {
  final width = MediaQuery.sizeOf(context).width;
  for (final feature in MediaQuery.displayFeaturesOf(context)) {
    if (!_isFoldOrHinge(feature)) continue;
    final bounds = feature.bounds;
    final isVertical = bounds.height > bounds.width;
    final splitsWindow = bounds.left > 0 && bounds.right < width;
    final activeSeparation =
        bounds.width > 0 ||
        feature.state == DisplayFeatureState.postureHalfOpened;
    if (isVertical && splitsWindow && activeSeparation) return feature;
  }
  return null;
}

/// Returns a horizontal fold or hinge splitting the window top/bottom
/// (tabletop posture), if any.
DisplayFeature? horizontalDisplayFeatureOf(BuildContext context) {
  final height = MediaQuery.sizeOf(context).height;
  for (final feature in MediaQuery.displayFeaturesOf(context)) {
    if (!_isFoldOrHinge(feature)) continue;
    final bounds = feature.bounds;
    final isHorizontal = bounds.width > bounds.height;
    final splitsWindow = bounds.top > 0 && bounds.bottom < height;
    final activeSeparation =
        bounds.height > 0 ||
        feature.state == DisplayFeatureState.postureHalfOpened;
    if (isHorizontal && splitsWindow && activeSeparation) return feature;
  }
  return null;
}

/// Adds the window's left, right and bottom safe-area insets to [base], for
/// scroll views whose backgrounds run edge-to-edge but whose content must
/// clear display cutouts, side navigation bars and the bottom system bar.
EdgeInsets safeScrollPadding(BuildContext context, EdgeInsets base) {
  final padding = MediaQuery.paddingOf(context);
  return base +
      EdgeInsets.only(
        left: padding.left,
        right: padding.right,
        bottom: padding.bottom,
      );
}

/// Bottom padding for modal sheet content: clears the keyboard when it is
/// open and the system navigation bar when it is closed, without adding both.
double sheetBottomInset(BuildContext context) {
  return math.max(
    MediaQuery.viewInsetsOf(context).bottom,
    MediaQuery.paddingOf(context).bottom,
  );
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
    return SafeArea(
      top: false,
      bottom: false,
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: child,
        ),
      ),
    );
  }
}

/// Lays out [first] and [second] on either side of a fold or hinge [feature],
/// left/right for a vertical feature and top/bottom for a horizontal one, so
/// neither pane straddles the crease.
///
/// The feature's bounds are in window coordinates, so the split is offset by
/// this widget's own position in the window (for example the width of a
/// navigation rail to its left, or an app bar above it).
class DisplayFeatureSplit extends StatefulWidget {
  const DisplayFeatureSplit({
    super.key,
    required this.feature,
    required this.first,
    required this.second,
    this.separator,
    this.crossAxisAlignment = CrossAxisAlignment.stretch,
    this.minPaneExtent = 0,
    this.fallback,
  });

  final DisplayFeature feature;
  final Widget first;
  final Widget second;

  /// Centered inside the gap the feature occludes, or placed between the panes
  /// when the feature has no thickness.
  final Widget? separator;
  final CrossAxisAlignment crossAxisAlignment;
  final double minPaneExtent;
  final LayoutWidgetBuilder? fallback;

  Axis get direction => feature.bounds.height >= feature.bounds.width
      ? Axis.horizontal
      : Axis.vertical;

  @override
  State<DisplayFeatureSplit> createState() => _DisplayFeatureSplitState();
}

class _DisplayFeatureSplitState extends State<DisplayFeatureSplit> {
  final _layoutKey = GlobalKey();
  Offset? _origin;
  Object? _measuredSignature;

  /// Sums layout offsets up to the window and deliberately ignores paint
  /// transforms, so a route transition's slide or zoom in progress when the
  /// pane is first laid out does not skew where the physical hinge lands.
  static Offset _layoutOriginOf(RenderBox box) {
    var origin = Offset.zero;
    RenderObject? node = box;
    while (node != null) {
      final data = node.parentData;
      if (data is BoxParentData) {
        origin += data.offset;
      } else if (data is SliverPhysicalParentData) {
        origin += data.paintOffset;
      }
      node = node.parent;
    }
    return origin;
  }

  void _measure(Object signature, Offset usedOrigin) {
    if (!mounted) return;
    final box = _layoutKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return;
    final origin = _layoutOriginOf(box);
    if (_measuredSignature == signature && _origin == origin) return;
    _measuredSignature = signature;
    _origin = origin;
    if (origin != usedOrigin) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final window = MediaQuery.sizeOf(context);
    final bounds = widget.feature.bounds;
    final horizontal = widget.direction == Axis.horizontal;

    return LayoutBuilder(
      key: _layoutKey,
      builder: (context, constraints) {
        final signature = (constraints, bounds, window);
        final fallbackOrigin = Offset(
          constraints.hasBoundedWidth
              ? math.max(0.0, window.width - constraints.maxWidth)
              : 0.0,
          constraints.hasBoundedHeight
              ? math.max(0.0, window.height - constraints.maxHeight)
              : 0.0,
        );
        final origin = _measuredSignature == signature && _origin != null
            ? _origin!
            : fallbackOrigin;
        if (_measuredSignature != signature) {
          final usedOrigin = origin;
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => _measure(signature, usedOrigin),
          );
        }
        final extent = horizontal
            ? constraints.maxWidth
            : constraints.maxHeight;
        final featureStart = horizontal
            ? bounds.left - origin.dx
            : bounds.top - origin.dy;
        final thickness = horizontal ? bounds.width : bounds.height;
        final splitsBounds =
            featureStart >= widget.minPaneExtent &&
            extent - (featureStart + thickness) >= widget.minPaneExtent;
        if (!splitsBounds && widget.fallback != null) {
          return widget.fallback!(context, constraints);
        }
        final leading = featureStart.clamp(0.0, extent);
        final gap = thickness.clamp(0.0, extent - leading);
        final separator = widget.separator;

        return Flex(
          direction: widget.direction,
          textDirection: TextDirection.ltr,
          crossAxisAlignment: widget.crossAxisAlignment,
          children: [
            SizedBox(
              width: horizontal ? leading : null,
              height: horizontal ? null : leading,
              child: MediaQuery.removePadding(
                context: context,
                removeRight: horizontal,
                removeBottom: !horizontal,
                child: widget.first,
              ),
            ),
            if (gap > 0)
              SizedBox(
                width: horizontal ? gap : null,
                height: horizontal ? null : gap,
                child: separator == null ? null : Center(child: separator),
              )
            else
              ?separator,
            Expanded(
              child: MediaQuery.removePadding(
                context: context,
                removeLeft: horizontal,
                removeTop: !horizontal,
                child: widget.second,
              ),
            ),
          ],
        );
      },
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

  static bool isTwoPane(
    BuildContext context,
    BoxConstraints constraints, {
    double breakpoint = WindowSizeClass.expandedBreakpoint,
  }) {
    final hinge = verticalDisplayFeatureOf(context);
    if (hinge != null) {
      final windowWidth = MediaQuery.sizeOf(context).width;
      final estimatedOriginX = math.max(
        0.0,
        windowWidth - constraints.maxWidth,
      );
      final leading = hinge.bounds.left - estimatedOriginX;
      final trailing = constraints.maxWidth - (leading + hinge.bounds.width);
      if (leading > 0 && trailing > 0) return true;
    }
    return constraints.maxWidth >= breakpoint;
  }

  @override
  Widget build(BuildContext context) {
    final hinge = verticalDisplayFeatureOf(context);
    final divider = VerticalDivider(
      width: 1,
      color: Theme.of(context).colorScheme.outlineVariant,
    );

    Widget buildStandardLayout(
      BuildContext context,
      BoxConstraints constraints,
    ) {
      if (constraints.maxWidth >= breakpoint) {
        final listWidth = (constraints.maxWidth * listWidthFraction).clamp(
          minListWidth,
          maxListWidth,
        );
        return Row(
          children: [
            SizedBox(
              width: listWidth,
              child: MediaQuery.removePadding(
                context: context,
                removeRight: true,
                child: listPane,
              ),
            ),
            divider,
            Expanded(
              child: MediaQuery.removePadding(
                context: context,
                removeLeft: true,
                child: detailPane,
              ),
            ),
          ],
        );
      }

      return listPane;
    }

    if (hinge != null) {
      return DisplayFeatureSplit(
        feature: hinge,
        first: listPane,
        second: detailPane,
        separator: divider,
        fallback: buildStandardLayout,
      );
    }

    return LayoutBuilder(builder: buildStandardLayout);
  }
}
