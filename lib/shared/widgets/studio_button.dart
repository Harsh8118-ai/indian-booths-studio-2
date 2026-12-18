import 'package:material_ui/material_ui.dart';

import '../../core/design_system/app_colors.dart';
import '../../core/design_system/app_spacing.dart';

enum StudioButtonVariant { primary, secondary, tonal, destructive, text }

/// Accessible, booth-grade button with consistent height and loading state.
class StudioButton extends StatelessWidget {
  const StudioButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.variant = StudioButtonVariant.primary,
    this.icon,
    this.isExpanded = false,
    this.isLoading = false,
    this.largeKiosk = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final StudioButtonVariant variant;
  final IconData? icon;
  final bool isExpanded;
  final bool isLoading;
  final bool largeKiosk;

  @override
  Widget build(BuildContext context) {
    final effectiveOnPressed = isLoading ? null : onPressed;
    final minHeight =
        largeKiosk ? AppSpacing.kioskButtonHeight : AppSpacing.minTouchTarget;

    final child = isLoading
        ? const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Icon(icon, size: largeKiosk ? 22 : 18),
                const SizedBox(width: AppSpacing.xs),
              ],
              Flexible(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          );

    final Widget button = switch (variant) {
      StudioButtonVariant.primary => FilledButton(
          onPressed: effectiveOnPressed,
          style: FilledButton.styleFrom(
            minimumSize: Size(88, minHeight),
          ),
          child: child,
        ),
      StudioButtonVariant.tonal => FilledButton.tonal(
          onPressed: effectiveOnPressed,
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.mutedOliveSoft,
            foregroundColor: AppColors.mutedOliveDark,
            minimumSize: Size(88, minHeight),
          ),
          child: child,
        ),
      StudioButtonVariant.secondary => OutlinedButton(
          onPressed: effectiveOnPressed,
          style: OutlinedButton.styleFrom(
            minimumSize: Size(88, minHeight),
          ),
          child: child,
        ),
      StudioButtonVariant.destructive => FilledButton(
          onPressed: effectiveOnPressed,
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.statusError,
            foregroundColor: Colors.white,
            minimumSize: Size(88, minHeight),
          ),
          child: child,
        ),
      StudioButtonVariant.text => TextButton(
          onPressed: effectiveOnPressed,
          style: TextButton.styleFrom(
            minimumSize: Size(64, minHeight),
          ),
          child: child,
        ),
    };

    if (!isExpanded) return button;
    return SizedBox(width: double.infinity, child: button);
  }
}
