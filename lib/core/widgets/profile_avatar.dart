import 'package:material_ui/material_ui.dart';

class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({
    super.key,
    required this.initials,
    this.size = 48,
    this.borderRadius = 16,
    this.backgroundColor,
    this.foregroundColor,
  });

  final String initials;
  final double size;
  final double borderRadius;
  final Color? backgroundColor;
  final Color? foregroundColor;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final bg = backgroundColor ?? colors.primaryContainer;
    final fg = foregroundColor ?? colors.onPrimaryContainer;

    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: ShapeDecoration(
        color: bg,
        shape: MaterialShapeBorder(shape: MaterialShapes.square),
      ),
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            initials,
            style: Theme.of(context).textTheme.titleMediumEmphasized
                ?.copyWith(color: fg, fontWeight: FontWeight.w800),
          ),
        ),
      ),
    );
  }
}
