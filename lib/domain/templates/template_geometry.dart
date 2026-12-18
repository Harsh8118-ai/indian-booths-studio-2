import 'template_models.dart';

class TemplateGeometry {
  const TemplateGeometry._();

  static void validate(TemplateDefinition template) {
    if (template.canvasWidthPx <= 0 || template.canvasHeightPx <= 0) {
      throw ArgumentError('Template canvas dimensions must be positive.');
    }
    if (template.dpi < 72 || template.dpi > 1200) {
      throw ArgumentError.value(template.dpi, 'dpi', 'DPI must be between 72 and 1200.');
    }
    if (template.photoSlots.isEmpty) {
      throw ArgumentError('A template must contain at least one photo slot.');
    }
    final indexes = <int>{};
    for (final slot in template.photoSlots) {
      if (!indexes.add(slot.slotIndex) || slot.slotIndex < 0) {
        throw ArgumentError('Photo slot indexes must be unique and non-negative.');
      }
      if (slot.widthPx <= 0 || slot.heightPx <= 0 ||
          slot.xPx < 0 || slot.yPx < 0 ||
          slot.xPx + slot.widthPx > template.canvasWidthPx ||
          slot.yPx + slot.heightPx > template.canvasHeightPx) {
        throw ArgumentError('Photo slot ${slot.slotIndex} is outside the template canvas.');
      }
    }
    for (final layer in template.overlayLayers) {
      if (layer.assetId.trim().isEmpty || layer.relativePath.trim().isEmpty ||
          layer.widthPx <= 0 || layer.heightPx <= 0 ||
          layer.xPx < 0 || layer.yPx < 0 ||
          layer.xPx + layer.widthPx > template.canvasWidthPx ||
          layer.yPx + layer.heightPx > template.canvasHeightPx ||
          !layer.opacity.isFinite || layer.opacity < 0 || layer.opacity > 1 ||
          !layer.rotationDegrees.isFinite) {
        throw ArgumentError('Overlay layer ${layer.assetId} has invalid geometry or opacity.');
      }
    }
  }
}
