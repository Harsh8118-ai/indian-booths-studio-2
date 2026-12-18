import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:indian_booths_studio/domain/events/event_models.dart';
import 'package:indian_booths_studio/domain/processing/template_composition_service.dart';
import 'package:indian_booths_studio/domain/templates/template_catalog.dart';
import 'package:indian_booths_studio/domain/templates/template_geometry.dart';
import 'package:indian_booths_studio/domain/templates/template_models.dart';

void main() {
  group('TemplateCatalog', () {
    test('creates print-resolution 4x6 layouts for four photos', () {
      final template = TemplateCatalog.builtIns().single;
      expect(template.canvasWidthPx, 1200);
      expect(template.canvasHeightPx, 1800);
      expect(template.dpi, 300);
      expect(template.photoSlots, hasLength(4));
      TemplateGeometry.validate(template);
    });

    test('creates 2x6 strip layouts with requested shot count', () {
      final template = TemplateCatalog.builtIns(
        format: PrintFormat.strip2x6,
        photoCount: 3,
      ).single;
      expect(template.canvasWidthPx, 600);
      expect(template.canvasHeightPx, 1800);
      expect(template.photoSlots, hasLength(3));
      TemplateGeometry.validate(template);
    });

    test('rejects unsupported shot counts', () {
      expect(() => TemplateCatalog.builtIns(photoCount: 0), throwsArgumentError);
      expect(() => TemplateCatalog.builtIns(photoCount: 9), throwsArgumentError);
    });

    test('all 23 default presets have valid 300 DPI geometry', () {
      final presets = TemplateCatalog.allPresets();
      expect(presets, hasLength(23));
      final ids = <String>{};
      for (final preset in presets) {
        expect(ids.add(preset.id), isTrue, reason: 'Duplicate id ${preset.id}');
        expect(preset.dpi, 300);
        expect(preset.isBuiltin, isTrue);
        TemplateGeometry.validate(preset);
      }
      expect(
        presets.where((t) => TemplateCatalog.categoryOf(t) == TemplateLayoutCategory.strip2x6),
        hasLength(7),
      );
      expect(
        presets.where((t) => TemplateCatalog.categoryOf(t) == TemplateLayoutCategory.strip6x2),
        hasLength(1),
      );
      expect(
        presets.where((t) => TemplateCatalog.categoryOf(t) == TemplateLayoutCategory.portrait4x6),
        hasLength(4),
      );
      expect(
        presets.where((t) => TemplateCatalog.categoryOf(t) == TemplateLayoutCategory.landscape4x6),
        hasLength(11),
      );
    });
  });

  group('TemplateCompositionService', () {
    test('composes source photos to exact print dimensions', () async {
      final directory = await Directory.systemTemp.createTemp('ibs-template-');
      addTearDown(() => directory.delete(recursive: true));
      final photo = img.Image(width: 400, height: 300);
      img.fill(photo, color: img.ColorRgb8(210, 80, 60));
      final sourcePath = '${directory.path}/source.png';
      await File(sourcePath).writeAsBytes(img.encodePng(photo));
      final outputPath = '${directory.path}/output.jpg';

      final result = await const TemplateCompositionService().compose(
        template: TemplateCatalog.builtIns(photoCount: 1).single,
        photoPaths: [sourcePath],
        outputPath: outputPath,
      );

      expect(await File(outputPath).exists(), isTrue);
      expect(result.widthPx, 1200);
      expect(result.heightPx, 1800);
      expect(result.byteSize, greaterThan(0));
    });

    test('composites semi-transparent overlays above photos', () async {
      final directory = await Directory.systemTemp.createTemp('ibs-overlay-');
      addTearDown(() => directory.delete(recursive: true));
      final photo = img.Image(width: 80, height: 80);
      img.fill(photo, color: img.ColorRgb8(20, 40, 220));
      final photoPath = '${directory.path}/photo.png';
      await File(photoPath).writeAsBytes(img.encodePng(photo));

      final overlay = img.Image(width: 20, height: 20, numChannels: 4);
      img.fill(overlay, color: img.ColorRgba8(240, 20, 20, 128));
      final overlayPath = '${directory.path}/overlay.png';
      await File(overlayPath).writeAsBytes(img.encodePng(overlay));

      final base = TemplateCatalog.builtIns(photoCount: 1).single;
      final template = TemplateDefinition(
        id: base.id,
        name: base.name,
        printFormat: base.printFormat,
        canvasWidthPx: base.canvasWidthPx,
        canvasHeightPx: base.canvasHeightPx,
        dpi: base.dpi,
        photoSlots: base.photoSlots,
        overlayLayers: const [
          TemplateOverlayLayer(
            assetId: 'event-logo',
            relativePath: 'Templates/Overlays/logo.png',
            role: OverlayAssetRole.logo,
            xPx: 54,
            yPx: 54,
            widthPx: 120,
            heightPx: 120,
            opacity: 1,
            zIndex: 10,
          ),
        ],
      );
      final outputPath = '${directory.path}/composed.jpg';
      await const TemplateCompositionService().compose(
        template: template,
        photoPaths: [photoPath],
        outputPath: outputPath,
        overlayAssetPaths: {'event-logo': overlayPath},
      );
      final result = img.decodeImage(await File(outputPath).readAsBytes())!;
      final pixel = result.getPixel(80, 80);
      expect(pixel.r, greaterThan(90));
      expect(pixel.b, greaterThan(70));
    });

    test('rejects overlay layers outside the print canvas', () {
      final base = TemplateCatalog.builtIns(photoCount: 1).single;
      final invalid = TemplateDefinition(
        id: base.id,
        name: base.name,
        printFormat: base.printFormat,
        canvasWidthPx: base.canvasWidthPx,
        canvasHeightPx: base.canvasHeightPx,
        dpi: base.dpi,
        photoSlots: base.photoSlots,
        overlayLayers: const [
          TemplateOverlayLayer(
            assetId: 'bad',
            relativePath: 'Templates/Overlays/bad.png',
            role: OverlayAssetRole.frame,
            xPx: 1190,
            yPx: 1790,
            widthPx: 100,
            heightPx: 100,
          ),
        ],
      );
      expect(() => TemplateGeometry.validate(invalid), throwsArgumentError);
    });

    test('rejects mismatched photo count', () async {
      final template = TemplateCatalog.builtIns(photoCount: 2).single;
      expect(
        () => const TemplateCompositionService().compose(
          template: template,
          photoPaths: const [],
          outputPath: 'unused.jpg',
        ),
        throwsArgumentError,
      );
    });
  });
}
