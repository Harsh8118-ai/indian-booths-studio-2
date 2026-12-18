import '../events/event_models.dart';

enum PhotoSlotFitMode { cover, contain }

enum OverlayAssetRole { frame, logo, decorative, sticker, sponsor }

/// A non-destructive image layer positioned in print-canvas pixel coordinates.
/// [relativePath] is always relative to its owning event workspace.
class TemplateOverlayLayer {
  const TemplateOverlayLayer({
    required this.assetId,
    required this.relativePath,
    required this.role,
    required this.xPx,
    required this.yPx,
    required this.widthPx,
    required this.heightPx,
    this.opacity = 1,
    this.rotationDegrees = 0,
    this.zIndex = 0,
  });

  final String assetId;
  final String relativePath;
  final OverlayAssetRole role;
  final int xPx;
  final int yPx;
  final int widthPx;
  final int heightPx;
  final double opacity;
  final double rotationDegrees;
  final int zIndex;
}

class PhotoSlotSpec {
  const PhotoSlotSpec({
    required this.slotIndex,
    required this.xPx,
    required this.yPx,
    required this.widthPx,
    required this.heightPx,
    this.rotationDegrees = 0,
    this.fitMode = PhotoSlotFitMode.cover,
  });

  final int slotIndex;
  final int xPx;
  final int yPx;
  final int widthPx;
  final int heightPx;
  final double rotationDegrees;
  final PhotoSlotFitMode fitMode;
}

class TemplateDefinition {
  const TemplateDefinition({
    required this.id,
    required this.name,
    required this.printFormat,
    required this.canvasWidthPx,
    required this.canvasHeightPx,
    required this.photoSlots,
    this.dpi = 300,
    this.eventId,
    this.backgroundAssetPath,
    this.overlayAssetPath,
    this.overlayLayers = const [],
    this.isBuiltin = true,
  });

  final String id;
  final String name;
  final PrintFormat printFormat;
  final int canvasWidthPx;
  final int canvasHeightPx;
  final int dpi;
  final List<PhotoSlotSpec> photoSlots;
  final String? eventId;
  final String? backgroundAssetPath;
  final String? overlayAssetPath;
  final List<TemplateOverlayLayer> overlayLayers;
  final bool isBuiltin;

  bool get isLandscape => canvasWidthPx > canvasHeightPx;

  String get formatCategoryLabel {
    if (printFormat == PrintFormat.strip2x6) {
      return isLandscape ? '6×2" Horizontal' : '2×6" Strip';
    }
    return isLandscape ? '4×6" Landscape' : '4×6" Portrait';
  }
}
