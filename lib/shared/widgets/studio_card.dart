import 'package:material_ui/material_ui.dart';

import '../../core/design_system/app_colors.dart';
import '../../core/design_system/app_spacing.dart';

/// Clean, hairline-bordered studio card surface.
class StudioCard extends StatelessWidget {
  const StudioCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpacing.lg),
    this.backgroundColor,
    this.borderColor,
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? backgroundColor;
  final Color? borderColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final borderRadius = BorderRadius.circular(AppSpacing.radiusLg);
    final content = Padding(
      padding: padding,
      child: child,
    );

    return Material(
      color: backgroundColor ?? AppColors.ivoryElevated,
      shape: RoundedRectangleBorder(
        borderRadius: borderRadius,
        side: BorderSide(
          color: borderColor ?? AppColors.hairlineBorder,
          width: AppSpacing.cardBorderWidth,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: onTap == null
          ? content
          : InkWell(
              onTap: onTap,
              child: content,
            ),
    );
  }
}
