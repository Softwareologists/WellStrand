import 'package:material_ui/material_ui.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/core/theme/motion_tokens.dart';

class ConnectedButtonOption<T> {
  const ConnectedButtonOption({
    required this.value,
    required this.label,
    this.icon,
    this.key,
  });

  final T value;
  final String label;
  final IconData? icon;
  final Key? key;
}

/// Material 3 Expressive connected button group with pill outer ends, 8dp inner
/// corners that morph to a full pill when selected, 2dp gap, >=48dp height, and
/// reduced-motion support.
class ConnectedButtonGroup<T> extends StatelessWidget {
  const ConnectedButtonGroup({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
    this.enabled = true,
  });

  final List<ConnectedButtonOption<T>> options;
  final T selected;
  final ValueChanged<T>? onSelected;
  final bool enabled;

  static const double _gap = 2;
  static const double _innerRadius = 8;

  @override
  Widget build(BuildContext context) {
    if (options.isEmpty) {
      return const SizedBox.shrink();
    }

    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final layout = context.layoutTokens;
    final duration = MotionTokens.fastSpatialDuration(context);
    final curve = MotionTokens.spatialCurve(context);
    final interactive = enabled && onSelected != null;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < options.length; i++) ...[
          if (i > 0) const SizedBox(width: _gap),
          Flexible(
            child: _ConnectedButtonSegment<T>(
              option: options[i],
              isSelected: options[i].value == selected,
              isFirst: i == 0,
              isLast: i == options.length - 1,
              interactive: interactive,
              minHeight: layout.minTouchTarget,
              pillRadius: layout.chipRadius,
              innerRadius: _innerRadius,
              duration: duration,
              curve: curve,
              selectedBg: colors.primaryContainer,
              selectedFg: colors.onPrimaryContainer,
              unselectedBg: colors.surfaceContainerHigh,
              unselectedFg: colors.onSurfaceVariant,
              textStyle: theme.textTheme.labelMedium,
              selectedTextStyle: theme.textTheme.labelMediumEmphasized,
              onTap: interactive ? () => onSelected!(options[i].value) : null,
            ),
          ),
        ],
      ],
    );
  }
}

class _ConnectedButtonSegment<T> extends StatefulWidget {
  const _ConnectedButtonSegment({
    required this.option,
    required this.isSelected,
    required this.isFirst,
    required this.isLast,
    required this.interactive,
    required this.minHeight,
    required this.pillRadius,
    required this.innerRadius,
    required this.duration,
    required this.curve,
    required this.selectedBg,
    required this.selectedFg,
    required this.unselectedBg,
    required this.unselectedFg,
    required this.textStyle,
    required this.selectedTextStyle,
    required this.onTap,
  });

  final ConnectedButtonOption<T> option;
  final bool isSelected;
  final bool isFirst;
  final bool isLast;
  final bool interactive;
  final double minHeight;
  final double pillRadius;
  final double innerRadius;
  final Duration duration;
  final Curve curve;
  final Color selectedBg;
  final Color selectedFg;
  final Color unselectedBg;
  final Color unselectedFg;
  final TextStyle? textStyle;
  final TextStyle? selectedTextStyle;
  final VoidCallback? onTap;

  @override
  State<_ConnectedButtonSegment<T>> createState() =>
      _ConnectedButtonSegmentState<T>();
}

class _ConnectedButtonSegmentState<T>
    extends State<_ConnectedButtonSegment<T>> {
  bool _pressed = false;

  BorderRadius _resolvedRadius() {
    if (widget.isSelected) {
      return BorderRadius.circular(widget.pillRadius);
    }
    final inner = _pressed ? widget.pillRadius * 0.5 : widget.innerRadius;
    final left = widget.isFirst ? widget.pillRadius : inner;
    final right = widget.isLast ? widget.pillRadius : inner;
    return BorderRadius.horizontal(
      left: Radius.circular(left),
      right: Radius.circular(right),
    );
  }

  @override
  Widget build(BuildContext context) {
    final radius = _resolvedRadius();
    final bg = widget.isSelected ? widget.selectedBg : widget.unselectedBg;
    final fg = widget.interactive
        ? (widget.isSelected ? widget.selectedFg : widget.unselectedFg)
        : widget.unselectedFg.withValues(alpha: 0.45);
    final labelStyle =
        (widget.isSelected
                ? (widget.selectedTextStyle ?? widget.textStyle)
                : widget.textStyle)
            ?.copyWith(
              color: fg,
              fontWeight: widget.isSelected ? FontWeight.w700 : FontWeight.w600,
            );

    return Semantics(
      button: true,
      selected: widget.isSelected,
      enabled: widget.interactive,
      label: widget.option.label,
      excludeSemantics: true,
      child: AnimatedContainer(
        duration: widget.duration,
        curve: widget.curve,
        constraints: BoxConstraints(minHeight: widget.minHeight, minWidth: 48),
        decoration: BoxDecoration(color: bg, borderRadius: radius),
        clipBehavior: Clip.antiAlias,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            key: widget.option.key,
            borderRadius: radius,
            onTap: widget.onTap,
            onHighlightChanged: (highlighted) {
              if (_pressed != highlighted) {
                setState(() => _pressed = highlighted);
              }
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (widget.option.icon != null) ...[
                    Icon(widget.option.icon, size: 18, color: fg),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        widget.option.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: labelStyle,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
