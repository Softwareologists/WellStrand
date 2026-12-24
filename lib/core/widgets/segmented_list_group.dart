import 'package:material_ui/material_ui.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/core/theme/motion_tokens.dart';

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
          _SegmentedListItem(
            color: resolvedColor,
            index: i,
            count: count,
            outer: outer,
            inner: inner,
            child: children[i],
          ),
        ],
      ],
    );
  }
}

class _SegmentedListItem extends StatefulWidget {
  const _SegmentedListItem({
    required this.color,
    required this.index,
    required this.count,
    required this.outer,
    required this.inner,
    required this.child,
  });

  final Color color;
  final int index;
  final int count;
  final double outer;
  final double inner;
  final Widget child;

  @override
  State<_SegmentedListItem> createState() => _SegmentedListItemState();
}

class _SegmentedListItemState extends State<_SegmentedListItem> {
  bool _hovered = false;
  bool _pressed = false;

  BorderRadius _radius() {
    final boost = _pressed ? 6.0 : (_hovered ? 3.0 : 0.0);
    final inner = (widget.inner + boost).clamp(0.0, widget.outer);
    final outer = widget.outer;
    if (widget.count == 1) {
      return BorderRadius.circular(outer);
    }
    if (widget.index == 0) {
      return BorderRadius.vertical(
        top: Radius.circular(outer),
        bottom: Radius.circular(inner),
      );
    }
    if (widget.index == widget.count - 1) {
      return BorderRadius.vertical(
        top: Radius.circular(inner),
        bottom: Radius.circular(outer),
      );
    }
    return BorderRadius.circular(inner);
  }

  @override
  Widget build(BuildContext context) {
    final radius = _radius();
    final duration = MotionTokens.fastSpatialDuration(context);

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => setState(() => _pressed = true),
        onPointerUp: (_) => setState(() => _pressed = false),
        onPointerCancel: (_) => setState(() => _pressed = false),
        child: Material(
          color: widget.color,
          borderRadius: radius,
          clipBehavior: Clip.antiAlias,
          animationDuration: duration,
          child: widget.child,
        ),
      ),
    );
  }
}
