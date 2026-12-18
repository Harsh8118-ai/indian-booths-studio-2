import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:indian_booths_studio/core/storage/media_storage_service.dart';
import 'package:indian_booths_studio/domain/events/event_models.dart';
import 'package:indian_booths_studio/domain/templates/template_models.dart';
import 'package:indian_booths_studio/domain/templates/template_package_service.dart';

void main() {
  test('exports and imports a self-contained template package into another event', () async {
    final tempDir = await Directory.systemTemp.createTemp('ibs-pkg-test-');
    addTearDown(() => tempDir.delete(recursive: true));

    final storage = MediaStorageService(rootDirectoryOverride: tempDir.path);
    await storage.ensureEventWorkspace('event-a');
    await storage.ensureEventWorkspace('event-b');

    final bgImage = img.Image(width: 24, height: 16);
    img.fill(bgImage, color: img.ColorRgb8(245, 240, 230));
    final bgBytes = img.encodePng(bgImage);
    final bgStored = await storage.writeEventTemplateAssetAtomically(
      eventId: 'event-a',
      fileName: 'bg.png',
      bytes: bgBytes,
    );

    final overlayImage = img.Image(width: 24, height: 16, numChannels: 4);
    img.fill(overlayImage, color: img.ColorRgba8(20, 40, 60, 180));
    final overlayBytes = img.encodePng(overlayImage);
    final ovStored = await storage.writeEventTemplateAssetAtomically(
      eventId: 'event-a',
      fileName: 'frame.png',
      bytes: overlayBytes,
    );

    final source = TemplateDefinition(
      id: 'custom-1',
      name: 'Royal Landscape 4-Pose',
      printFormat: PrintFormat.standard4x6,
      canvasWidthPx: 1800,
      canvasHeightPx: 1200,
      dpi: 300,
      eventId: 'event-a',
      isBuiltin: false,
      backgroundAssetPath: bgStored.relativePath,
      photoSlots: const [
        PhotoSlotSpec(slotIndex: 0, xPx: 54, yPx: 54, widthPx: 834, heightPx: 534),
        PhotoSlotSpec(slotIndex: 1, xPx: 912, yPx: 54, widthPx: 834, heightPx: 534),
      ],
      overlayLayers: [
        TemplateOverlayLayer(
          assetId: 'ov-1',
          relativePath: ovStored.relativePath,
          role: OverlayAssetRole.frame,
          xPx: 0,
          yPx: 0,
          widthPx: 1800,
          heightPx: 1200,
          opacity: 0.9,
          zIndex: 10,
        ),
      ],
    );

    const service = TemplatePackageService();
    final json = await service.exportPackageJson(
      storage: storage,
      eventId: 'event-a',
      template: source,
    );

    final imported = await service.importPackageJson(
      storage: storage,
      eventId: 'event-b',
      jsonText: json,
    );

    expect(imported.eventId, 'event-b');
    expect(imported.isBuiltin, isFalse);
    expect(imported.id, isNot(source.id));
    expect(imported.name, 'Royal Landscape 4-Pose');
    expect(imported.canvasWidthPx, 1800);
    expect(imported.canvasHeightPx, 1200);
    expect(imported.photoSlots, hasLength(2));
    expect(imported.backgroundAssetPath, isNotNull);
    expect(imported.overlayLayers, hasLength(1));

    final importedBg = await storage.resolveScopedFile(
      eventId: 'event-b',
      relativePath: imported.backgroundAssetPath!,
    );
    expect(await importedBg.exists(), isTrue);
    expect(await importedBg.readAsBytes(), bgBytes);

    final importedOv = await storage.resolveScopedFile(
      eventId: 'event-b',
      relativePath: imported.overlayLayers.single.relativePath,
    );
    expect(await importedOv.exists(), isTrue);
    expect(await importedOv.readAsBytes(), overlayBytes);
  });
}
