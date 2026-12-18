import '../events/event_models.dart';
import 'template_models.dart';

/// Deterministic, print-resolution layouts shipped with the app.
class TemplateCatalog {
  const TemplateCatalog._();

  static List<TemplateDefinition> builtIns({
    PrintFormat format = PrintFormat.standard4x6,
    int photoCount = 4,
  }) {
    if (photoCount < 1 || photoCount > 8) {
      throw ArgumentError.value(photoCount, 'photoCount', 'Must be between 1 and 8.');
    }
    final width = format.widthPx;
    final height = format.heightPx;
    final margin = format == PrintFormat.standard4x6 ? 54 : 30;
    final gap = format == PrintFormat.standard4x6 ? 24 : 18;
    final availableWidth = width - margin * 2;
    final availableHeight = height - margin * 2;
    final columns = format == PrintFormat.standard4x6 && photoCount <= 4 ? 2 : 1;
    final rows = (photoCount + columns - 1) ~/ columns;
    final slotWidth = (availableWidth - gap * (columns - 1)) ~/ columns;
    final slotHeight = (availableHeight - gap * (rows - 1)) ~/ rows;
    final slots = List<PhotoSlotSpec>.generate(photoCount, (index) {
      final row = index ~/ columns;
      final column = index % columns;
      return PhotoSlotSpec(
        slotIndex: index,
        xPx: margin + column * (slotWidth + gap),
        yPx: margin + row * (slotHeight + gap),
        widthPx: slotWidth,
        heightPx: slotHeight,
        fitMode: PhotoSlotFitMode.cover,
      );
    });
    return [
      TemplateDefinition(
        id: 'builtin-${format.name}-$photoCount',
        name: format == PrintFormat.standard4x6
            ? 'Classic 4×6 • $photoCount Photos'
            : 'Classic Strip • $photoCount Photos',
        printFormat: format,
        canvasWidthPx: width,
        canvasHeightPx: height,
        photoSlots: slots,
      ),
    ];
  }

  static TemplateDefinition byId(String id, {int photoCount = 4}) {
    final format = id.contains('strip2x6')
        ? PrintFormat.strip2x6
        : PrintFormat.standard4x6;
    return builtIns(format: format, photoCount: photoCount).single;
  }
}
