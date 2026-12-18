import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../core/design_system/app_colors.dart';
import '../../domain/templates/template_models.dart';

/// Proportional print-canvas preview matching the physical 2×6, 6×2, or 4×6
/// aspect ratio, photo slots, and optional event-owned background/overlays.
class TemplateLayoutThumbnail extends StatelessWidget {
  const TemplateLayoutThumbnail({
    required this.template,
    this.maxWidth = 170,
    this.maxHeight = 170,
    this.backgroundFile,
    this.overlayFiles = const <String, File>{},
    this.showSlotNumbers = true,
    this.showBrandingHint = true,
    super.key,
  });

  final TemplateDefinition template;
  final double maxWidth;
  final double maxHeight;
  final File? backgroundFile;
  final Map<String, File> overlayFiles;
  final bool showSlotNumbers;
  final bool showBrandingHint;

  @override
  Widget build(BuildContext context) {
    final aspect = template.canvasWidthPx / template.canvasHeightPx;
    double renderWidth = maxHeight * aspect;
    double renderHeight = maxHeight;
    if (renderWidth > maxWidth) {
      renderWidth = maxWidth;
      renderHeight = maxWidth / aspect;
    }

    final sortedOverlays = [...template.overlayLayers]
      ..sort((a, b) => a.zIndex.compareTo(b.zIndex));

    return Center(
      child: Container(
        width: renderWidth,
        height: renderHeight,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: AppColors.hairlineBorder, width: 1.2),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.08),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        clipBehavior: Clip.hardEdge,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final sx = constraints.maxWidth / template.canvasWidthPx;
            final sy = constraints.maxHeight / template.canvasHeightPx;
            return Stack(
              fit: StackFit.expand,
              children: [
                if (backgroundFile != null)
                  Image.file(backgroundFile!, fit: BoxFit.cover),
                for (final slot in template.photoSlots)
                  Positioned(
                    left: slot.xPx * sx,
                    top: slot.yPx * sy,
                    width: slot.widthPx * sx,
                    height: slot.heightPx * sy,
                    child: Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFF232421),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.35),
                          width: 0.6,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: showSlotNumbers
                          ? Text(
                              '${slot.slotIndex + 1}',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.85),
                                fontSize: (constraints.maxWidth * 0.095)
                                    .clamp(8.0, 14.0),
                                fontWeight: FontWeight.w600,
                              ),
                            )
                          : null,
                    ),
                  ),
                for (final layer in sortedOverlays)
                  if (overlayFiles[layer.assetId] != null)
                    Positioned(
                      left: layer.xPx * sx,
                      top: layer.yPx * sy,
                      width: layer.widthPx * sx,
                      height: layer.heightPx * sy,
                      child: Opacity(
                        opacity: layer.opacity.clamp(0.0, 1.0),
                        child: Image.file(
                          overlayFiles[layer.assetId]!,
                          fit: BoxFit.fill,
                        ),
                      ),
                    ),
                if (showBrandingHint &&
                    backgroundFile == null &&
                    template.overlayLayers.isEmpty)
                  _BrandingSpaceHint(template: template, sx: sx, sy: sy),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _BrandingSpaceHint extends StatelessWidget {
  const _BrandingSpaceHint({
    required this.template,
    required this.sx,
    required this.sy,
  });

  final TemplateDefinition template;
  final double sx;
  final double sy;

  @override
  Widget build(BuildContext context) {
    // Draw a subtle brand bar hint in the largest empty margin if present.
    var minY = template.canvasHeightPx;
    var maxY = 0;
    var maxX = 0;
    for (final slot in template.photoSlots) {
      if (slot.yPx < minY) minY = slot.yPx;
      if (slot.yPx + slot.heightPx > maxY) maxY = slot.yPx + slot.heightPx;
      if (slot.xPx + slot.widthPx > maxX) maxX = slot.xPx + slot.widthPx;
    }
    final bottomSpace = template.canvasHeightPx - maxY;
    final topSpace = minY;
    final rightSpace = template.canvasWidthPx - maxX;

    if (bottomSpace >= 120 && bottomSpace >= topSpace && bottomSpace >= rightSpace) {
      return Positioned(
        left: 0,
        right: 0,
        bottom: 0,
        height: bottomSpace * sy,
        child: Center(
          child: Text(
            'BRANDING',
            style: TextStyle(
              color: AppColors.mutedOliveDark.withValues(alpha: 0.55),
              fontSize: 6.5,
              letterSpacing: 1.0,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      );
    }
    if (rightSpace >= 300) {
      return Positioned(
        top: 0,
        bottom: 0,
        right: 0,
        width: rightSpace * sx,
        child: Center(
          child: Text(
            'BRAND',
            style: TextStyle(
              color: AppColors.mutedOliveDark.withValues(alpha: 0.55),
              fontSize: 6.5,
              letterSpacing: 1.0,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      );
    }
    if (topSpace >= 120) {
      return Positioned(
        left: 0,
        right: 0,
        top: 0,
        height: topSpace * sy,
        child: Center(
          child: Text(
            'BRANDING',
            style: TextStyle(
              color: AppColors.mutedOliveDark.withValues(alpha: 0.55),
              fontSize: 6.5,
              letterSpacing: 1.0,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      );
    }
    return const SizedBox.shrink();
  }
}
