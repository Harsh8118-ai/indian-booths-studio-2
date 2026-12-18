import 'package:material_ui/material_ui.dart';

import '../../core/design_system/app_colors.dart';
import '../../core/design_system/app_spacing.dart';

enum StudioBadgeTone { success, warning, error, neutral, accent }

/// Compact status pill used for camera, printer, storage, and event states.
class StudioStatusBadge extends StatelessWidget {
  const StudioStatusBadge({
    super.key,
    required this.label,
    this.tone = StudioBadgeTone.neutral,
    this.icon,
  });

  final String label;
  final StudioBadgeTone tone;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (tone) {
      StudioBadgeTone.success => (
          AppColors.statusSuccessSoft,
          AppColors.statusSuccess,
        ),
      StudioBadgeTone.warning => (
          AppColors.statusWarningSoft,
          AppColors.statusWarning,
        ),
      StudioBadgeTone.error => (
          AppColors.statusErrorSoft,
          AppColors.statusError,
        ),
      StudioBadgeTone.accent => (
          AppColors.mutedOliveSoft,
          AppColors.mutedOliveDark,
        ),
      StudioBadgeTone.neutral => (
          AppColors.statusNeutralSoft,
          AppColors.statusNeutral,
        ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xxs + 2,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppSpacing.radiusPill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: fg),
            const SizedBox(width: AppSpacing.xxs + 2),
          ] else ...[
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: fg, shape: BoxShape.circle),
            ),
            const SizedBox(width: AppSpacing.xxs + 2),
          ],
          Text(
            label,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: fg,
                  fontWeight: FontWeight.w600,
                ),
          ),
        ],
      ),
    );
  }
}
