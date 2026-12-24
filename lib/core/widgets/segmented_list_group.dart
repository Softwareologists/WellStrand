import 'package:material_ui/material_ui.dart';
import 'package:phr/core/theme/design_tokens.dart';

class SegmentedListGroup extends StatelessWidget {
  const SegmentedListGroup({
    super.key,
    required this.children,
    this.itemColor,
    this.outerRadius,
    this.innerRadius,
    this.gap,
  });

  final List<Widget> children;
  final Color? itemColor;
  final double? outerRadius;
  final double? innerRadius;
  final double? gap;

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) {
      return const SizedBox.shrink();
    }

    final colors = Theme.of(context).colorScheme;
    final layout = context.layoutTokens;
    final resolvedColor = itemColor ?? colors.surfaceContainerLow;
    final outer = outerRadius ?? layout.segmentedOuterRadius;
    final inner = innerRadius ?? layout.segmentedInnerRadius;
    final resolvedGap = gap ?? layout.segmentedGap;
    final count = children.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < count; i++) ...[
          if (i > 0) SizedBox(height: resolvedGap),
          Material(
            color: resolvedColor,
            borderRadius: _radiusForIndex(
              index: i,
              count: count,
              outer: outer,
              inner: inner,
            ),
            clipBehavior: Clip.antiAlias,
            child: children[i],
          ),
        ],
      ],
    );
  }

  static BorderRadius _radiusForIndex({
    required int index,
    required int count,
    required double outer,
    required double inner,
  }) {
    if (count == 1) {
      return BorderRadius.circular(outer);
    }
    if (index == 0) {
      return BorderRadius.vertical(
        top: Radius.circular(outer),
        bottom: Radius.circular(inner),
      );
    }
    if (index == count - 1) {
      return BorderRadius.vertical(
        top: Radius.circular(inner),
        bottom: Radius.circular(outer),
      );
    }
    return BorderRadius.circular(inner);
  }
}
