import '../events/event_models.dart';
import 'template_models.dart';

/// Filter categories matching physical print sizes and orientations.
enum TemplateLayoutCategory {
  all('All'),
  strip2x6('2×6 Strip'),
  strip6x2('6×2 Horizontal'),
  portrait4x6('4×6 Portrait'),
  landscape4x6('4×6 Landscape'),
  custom('Custom');

  const TemplateLayoutCategory(this.label);
  final String label;
}

/// Deterministic, 300 DPI print-resolution layouts shipped by default with
/// Indian Booths Studio (covering all standard 2×6, 6×2, and 4×6 booth layouts).
class TemplateCatalog {
  const TemplateCatalog._();

  static String eventScopedId(String builtinId, String eventId) =>
      '$builtinId--$eventId';

  static TemplateLayoutCategory categoryOf(TemplateDefinition template) {
    if (!template.isBuiltin) return TemplateLayoutCategory.custom;
    if (template.printFormat == PrintFormat.strip2x6) {
      return template.isLandscape
          ? TemplateLayoutCategory.strip6x2
          : TemplateLayoutCategory.strip2x6;
    }
    return template.isLandscape
        ? TemplateLayoutCategory.landscape4x6
        : TemplateLayoutCategory.portrait4x6;
  }

  /// Complete default catalog of commercial photo booth layouts (300 DPI).
  static List<TemplateDefinition> allPresets({String? eventId}) {
    final presets = <TemplateDefinition>[
      // ── 2×6" Vertical Strips (600 × 1800 px @ 300 DPI) ────────────────────
      _strip3(
        id: 'strip-3-bottom',
        name: 'Strip 3-Pose • Bottom Footer',
        topMargin: 36,
        bottomMargin: 270,
        eventId: eventId,
      ),
      _strip3(
        id: 'strip-3-split',
        name: 'Strip 3-Pose • Header & Footer',
        topMargin: 190,
        bottomMargin: 220,
        eventId: eventId,
      ),
      _strip3(
        id: 'strip-3-top',
        name: 'Strip 3-Pose • Top Header',
        topMargin: 290,
        bottomMargin: 44,
        eventId: eventId,
      ),
      _strip3(
        id: 'strip-3-editorial',
        name: 'Strip 3-Pose • Editorial Header',
        topMargin: 340,
        bottomMargin: 160,
        eventId: eventId,
      ),
      _strip3(
        id: 'strip-3-tall-footer',
        name: 'Strip 3-Pose • Tall Footer',
        topMargin: 150,
        bottomMargin: 360,
        eventId: eventId,
      ),
      _strip4(
        id: 'strip-4-bottom',
        name: 'Strip 4-Pose • Bottom Footer',
        topMargin: 36,
        bottomMargin: 220,
        eventId: eventId,
      ),
      _strip4(
        id: 'strip-4-split',
        name: 'Strip 4-Pose • Header & Footer',
        topMargin: 170,
        bottomMargin: 170,
        eventId: eventId,
      ),

      // ── 6×2" Horizontal Strip (1800 × 600 px @ 300 DPI) ───────────────────
      _make(
        id: 'hstrip-2-side',
        name: 'Horizontal Strip 2-Pose • Side Branding',
        format: PrintFormat.strip2x6,
        width: 1800,
        height: 600,
        eventId: eventId,
        slots: const [
          PhotoSlotSpec(slotIndex: 0, xPx: 36, yPx: 42, widthPx: 620, heightPx: 516),
          PhotoSlotSpec(slotIndex: 1, xPx: 678, yPx: 42, widthPx: 620, heightPx: 516),
        ],
      ),

      // ── 4×6" Portrait (1200 × 1800 px @ 300 DPI) ──────────────────────────
      _make(
        id: 'p4x6-1-footer',
        name: '4×6 Portrait 1-Pose • Full Frame',
        format: PrintFormat.standard4x6,
        width: 1200,
        height: 1800,
        eventId: eventId,
        slots: const [
          PhotoSlotSpec(slotIndex: 0, xPx: 54, yPx: 54, widthPx: 1092, heightPx: 1410),
        ],
      ),
      _make(
        id: 'p4x6-2-stacked',
        name: '4×6 Portrait 2-Pose • Stacked + Footer',
        format: PrintFormat.standard4x6,
        width: 1200,
        height: 1800,
        eventId: eventId,
        slots: const [
          PhotoSlotSpec(slotIndex: 0, xPx: 54, yPx: 54, widthPx: 1092, heightPx: 710),
          PhotoSlotSpec(slotIndex: 1, xPx: 54, yPx: 794, widthPx: 1092, heightPx: 710),
        ],
      ),
      _make(
        id: 'builtin-standard4x6-4',
        name: '4×6 Portrait 4-Pose • Classic 2×2',
        format: PrintFormat.standard4x6,
        width: 1200,
        height: 1800,
        eventId: eventId,
        slots: const [
          PhotoSlotSpec(slotIndex: 0, xPx: 54, yPx: 54, widthPx: 534, heightPx: 730),
          PhotoSlotSpec(slotIndex: 1, xPx: 612, yPx: 54, widthPx: 534, heightPx: 730),
          PhotoSlotSpec(slotIndex: 2, xPx: 54, yPx: 810, widthPx: 534, heightPx: 730),
          PhotoSlotSpec(slotIndex: 3, xPx: 612, yPx: 810, widthPx: 534, heightPx: 730),
        ],
      ),
      _make(
        id: 'p4x6-6-double-strip',
        name: '4×6 Portrait 6-Pose • Double Strip (2-up)',
        format: PrintFormat.standard4x6,
        width: 1200,
        height: 1800,
        eventId: eventId,
        slots: const [
          // Left strip
          PhotoSlotSpec(slotIndex: 0, xPx: 36, yPx: 36, widthPx: 528, heightPx: 486),
          PhotoSlotSpec(slotIndex: 1, xPx: 36, yPx: 542, widthPx: 528, heightPx: 486),
          PhotoSlotSpec(slotIndex: 2, xPx: 36, yPx: 1048, widthPx: 528, heightPx: 486),
          // Right strip
          PhotoSlotSpec(slotIndex: 3, xPx: 636, yPx: 36, widthPx: 528, heightPx: 486),
          PhotoSlotSpec(slotIndex: 4, xPx: 636, yPx: 542, widthPx: 528, heightPx: 486),
          PhotoSlotSpec(slotIndex: 5, xPx: 636, yPx: 1048, widthPx: 528, heightPx: 486),
        ],
      ),

      // ── 4×6" Landscape (1800 × 1200 px @ 300 DPI) ─────────────────────────
      _make(
        id: 'l4x6-1-footer',
        name: '4×6 Landscape 1-Pose • Full Frame',
        format: PrintFormat.standard4x6,
        width: 1800,
        height: 1200,
        eventId: eventId,
        slots: const [
          PhotoSlotSpec(slotIndex: 0, xPx: 54, yPx: 54, widthPx: 1692, heightPx: 910),
        ],
      ),
      _make(
        id: 'l4x6-2-side',
        name: '4×6 Landscape 2-Pose • Side by Side',
        format: PrintFormat.standard4x6,
        width: 1800,
        height: 1200,
        eventId: eventId,
        slots: const [
          PhotoSlotSpec(slotIndex: 0, xPx: 54, yPx: 170, widthPx: 834, heightPx: 760),
          PhotoSlotSpec(slotIndex: 1, xPx: 912, yPx: 170, widthPx: 834, heightPx: 760),
        ],
      ),
      _make(
        id: 'l4x6-2-center',
        name: '4×6 Landscape 2-Pose • Header & Footer',
        format: PrintFormat.standard4x6,
        width: 1800,
        height: 1200,
        eventId: eventId,
        slots: const [
          PhotoSlotSpec(slotIndex: 0, xPx: 54, yPx: 250, widthPx: 834, heightPx: 650),
          PhotoSlotSpec(slotIndex: 1, xPx: 912, yPx: 250, widthPx: 834, heightPx: 650),
        ],
      ),
      _make(
        id: 'l4x6-2-left-stack',
        name: '4×6 Landscape 2-Pose • Left Stack + Branding',
        format: PrintFormat.standard4x6,
        width: 1800,
        height: 1200,
        eventId: eventId,
        slots: const [
          PhotoSlotSpec(slotIndex: 0, xPx: 54, yPx: 54, widthPx: 834, heightPx: 534),
          PhotoSlotSpec(slotIndex: 1, xPx: 54, yPx: 612, widthPx: 834, heightPx: 534),
        ],
      ),
      _make(
        id: 'l4x6-3-row',
        name: '4×6 Landscape 3-Pose • Row of 3',
        format: PrintFormat.standard4x6,
        width: 1800,
        height: 1200,
        eventId: eventId,
        slots: const [
          PhotoSlotSpec(slotIndex: 0, xPx: 54, yPx: 100, widthPx: 548, heightPx: 840),
          PhotoSlotSpec(slotIndex: 1, xPx: 626, yPx: 100, widthPx: 548, heightPx: 840),
          PhotoSlotSpec(slotIndex: 2, xPx: 1198, yPx: 100, widthPx: 548, heightPx: 840),
        ],
      ),
      _make(
        id: 'l4x6-3-brand-tr',
        name: '4×6 Landscape 3-Pose • Top-Right Branding',
        format: PrintFormat.standard4x6,
        width: 1800,
        height: 1200,
        eventId: eventId,
        slots: const [
          PhotoSlotSpec(slotIndex: 0, xPx: 54, yPx: 54, widthPx: 834, heightPx: 534),
          PhotoSlotSpec(slotIndex: 1, xPx: 54, yPx: 612, widthPx: 834, heightPx: 534),
          PhotoSlotSpec(slotIndex: 2, xPx: 912, yPx: 612, widthPx: 834, heightPx: 534),
        ],
      ),
      _make(
        id: 'l4x6-3-brand-tl',
        name: '4×6 Landscape 3-Pose • Top-Left Branding',
        format: PrintFormat.standard4x6,
        width: 1800,
        height: 1200,
        eventId: eventId,
        slots: const [
          PhotoSlotSpec(slotIndex: 0, xPx: 912, yPx: 54, widthPx: 834, heightPx: 534),
          PhotoSlotSpec(slotIndex: 1, xPx: 54, yPx: 612, widthPx: 834, heightPx: 534),
          PhotoSlotSpec(slotIndex: 2, xPx: 912, yPx: 612, widthPx: 834, heightPx: 534),
        ],
      ),
      _make(
        id: 'l4x6-3-brand-br',
        name: '4×6 Landscape 3-Pose • Bottom-Right Branding',
        format: PrintFormat.standard4x6,
        width: 1800,
        height: 1200,
        eventId: eventId,
        slots: const [
          PhotoSlotSpec(slotIndex: 0, xPx: 54, yPx: 54, widthPx: 834, heightPx: 534),
          PhotoSlotSpec(slotIndex: 1, xPx: 912, yPx: 54, widthPx: 834, heightPx: 534),
          PhotoSlotSpec(slotIndex: 2, xPx: 54, yPx: 612, widthPx: 834, heightPx: 534),
        ],
      ),
      _make(
        id: 'l4x6-4-hero-tl',
        name: '4×6 Landscape 4-Pose • Hero Top-Left',
        format: PrintFormat.standard4x6,
        width: 1800,
        height: 1200,
        eventId: eventId,
        slots: const [
          PhotoSlotSpec(slotIndex: 0, xPx: 54, yPx: 54, widthPx: 1118, heightPx: 690),
          PhotoSlotSpec(slotIndex: 1, xPx: 54, yPx: 770, widthPx: 548, heightPx: 376),
          PhotoSlotSpec(slotIndex: 2, xPx: 626, yPx: 770, widthPx: 548, heightPx: 376),
          PhotoSlotSpec(slotIndex: 3, xPx: 1198, yPx: 770, widthPx: 548, heightPx: 376),
        ],
      ),
      _make(
        id: 'l4x6-4-hero-tr',
        name: '4×6 Landscape 4-Pose • Hero Top-Right',
        format: PrintFormat.standard4x6,
        width: 1800,
        height: 1200,
        eventId: eventId,
        slots: const [
          PhotoSlotSpec(slotIndex: 0, xPx: 626, yPx: 54, widthPx: 1120, heightPx: 690),
          PhotoSlotSpec(slotIndex: 1, xPx: 54, yPx: 770, widthPx: 548, heightPx: 376),
          PhotoSlotSpec(slotIndex: 2, xPx: 626, yPx: 770, widthPx: 548, heightPx: 376),
          PhotoSlotSpec(slotIndex: 3, xPx: 1198, yPx: 770, widthPx: 548, heightPx: 376),
        ],
      ),
      _make(
        id: 'l4x6-4-grid',
        name: '4×6 Landscape 4-Pose • 2×2 Grid + Footer',
        format: PrintFormat.standard4x6,
        width: 1800,
        height: 1200,
        eventId: eventId,
        slots: const [
          PhotoSlotSpec(slotIndex: 0, xPx: 54, yPx: 48, widthPx: 834, heightPx: 462),
          PhotoSlotSpec(slotIndex: 1, xPx: 912, yPx: 48, widthPx: 834, heightPx: 462),
          PhotoSlotSpec(slotIndex: 2, xPx: 54, yPx: 534, widthPx: 834, heightPx: 462),
          PhotoSlotSpec(slotIndex: 3, xPx: 912, yPx: 534, widthPx: 834, heightPx: 462),
        ],
      ),
    ];
    return presets;
  }

  static TemplateDefinition _make({
    required String id,
    required String name,
    required PrintFormat format,
    required int width,
    required int height,
    required List<PhotoSlotSpec> slots,
    String? eventId,
  }) {
    return TemplateDefinition(
      id: eventId == null ? id : eventScopedId(id, eventId),
      name: name,
      printFormat: format,
      canvasWidthPx: width,
      canvasHeightPx: height,
      photoSlots: slots,
      eventId: eventId,
      isBuiltin: true,
    );
  }

  static TemplateDefinition _strip3({
    required String id,
    required String name,
    required int topMargin,
    required int bottomMargin,
    String? eventId,
  }) {
    const width = 600;
    const height = 1800;
    const side = 36;
    const gap = 22;
    const slotW = width - side * 2;
    final slotH = (height - topMargin - bottomMargin - gap * 2) ~/ 3;
    return _make(
      id: id,
      name: name,
      format: PrintFormat.strip2x6,
      width: width,
      height: height,
      eventId: eventId,
      slots: List<PhotoSlotSpec>.generate(
        3,
        (i) => PhotoSlotSpec(
          slotIndex: i,
          xPx: side,
          yPx: topMargin + i * (slotH + gap),
          widthPx: slotW,
          heightPx: slotH,
        ),
      ),
    );
  }

  static TemplateDefinition _strip4({
    required String id,
    required String name,
    required int topMargin,
    required int bottomMargin,
    String? eventId,
  }) {
    const width = 600;
    const height = 1800;
    const side = 36;
    const gap = 18;
    const slotW = width - side * 2;
    final slotH = (height - topMargin - bottomMargin - gap * 3) ~/ 4;
    return _make(
      id: id,
      name: name,
      format: PrintFormat.strip2x6,
      width: width,
      height: height,
      eventId: eventId,
      slots: List<PhotoSlotSpec>.generate(
        4,
        (i) => PhotoSlotSpec(
          slotIndex: i,
          xPx: side,
          yPx: topMargin + i * (slotH + gap),
          widthPx: slotW,
          heightPx: slotH,
        ),
      ),
    );
  }

  /// Backward-compatible dynamic single-template builder for any format/count 1..8.
  static List<TemplateDefinition> builtIns({
    PrintFormat format = PrintFormat.standard4x6,
    int photoCount = 4,
  }) {
    if (photoCount < 1 || photoCount > 8) {
      throw ArgumentError.value(photoCount, 'photoCount', 'Must be between 1 and 8.');
    }
    final width = format.widthPx;
    final height = format.heightPx;
    final margin = format == PrintFormat.standard4x6 ? 54 : 36;
    final gap = format == PrintFormat.standard4x6 ? 24 : 20;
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

  static TemplateDefinition forEvent({
    required String eventId,
    PrintFormat format = PrintFormat.standard4x6,
    int photoCount = 4,
  }) {
    // Prefer a curated default layout when an exact preset exists.
    final matches = allPresets(eventId: eventId).where(
      (preset) =>
          preset.printFormat == format && preset.photoSlots.length == photoCount,
    );
    if (matches.isNotEmpty) {
      return matches.first;
    }
    final base = builtIns(format: format, photoCount: photoCount).single;
    return TemplateDefinition(
      id: eventScopedId(base.id, eventId),
      name: base.name,
      printFormat: base.printFormat,
      canvasWidthPx: base.canvasWidthPx,
      canvasHeightPx: base.canvasHeightPx,
      dpi: base.dpi,
      photoSlots: base.photoSlots,
      eventId: eventId,
      isBuiltin: true,
    );
  }

  static TemplateDefinition byId(String id, {int photoCount = 4}) {
    for (final preset in allPresets()) {
      if (preset.id == id) return preset;
    }
    final format = id.contains('strip2x6')
        ? PrintFormat.strip2x6
        : PrintFormat.standard4x6;
    return builtIns(format: format, photoCount: photoCount).single;
  }
}
