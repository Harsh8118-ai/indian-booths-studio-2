import 'dart:io';
import 'dart:isolate';

import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

import '../templates/template_geometry.dart';
import '../templates/template_models.dart';

class TemplateCompositionResult {
  const TemplateCompositionResult({
    required this.outputPath,
    required this.widthPx,
    required this.heightPx,
    required this.byteSize,
  });

  final String outputPath;
  final int widthPx;
  final int heightPx;
  final int byteSize;
}

/// Composes edited/original photo paths into a print-resolution raster.
/// Originals are read-only and are never modified by this service.
class TemplateCompositionService {
  const TemplateCompositionService();

  Future<TemplateCompositionResult> compose({
    required TemplateDefinition template,
    required List<String> photoPaths,
    required String outputPath,
    String? backgroundPath,
    String? overlayPath,
    Map<String, String> overlayAssetPaths = const {},
    int jpegQuality = 94,
  }) async {
    TemplateGeometry.validate(template);
    if (photoPaths.length != template.photoSlots.length) {
      throw ArgumentError(
        'Template expects ${template.photoSlots.length} photos; received ${photoPaths.length}.',
      );
    }
    if (jpegQuality < 1 || jpegQuality > 100) {
      throw ArgumentError.value(jpegQuality, 'jpegQuality');
    }

    final request = _ComposeRequest(
      template: template,
      photoPaths: List<String>.unmodifiable(photoPaths),
      outputPath: outputPath,
      backgroundPath: backgroundPath,
      overlayPath: overlayPath,
      overlayAssetPaths: Map<String, String>.unmodifiable(overlayAssetPaths),
      jpegQuality: jpegQuality,
    );
    return Isolate.run(() => _composeOnIsolate(request));
  }
}

class _ComposeRequest {
  const _ComposeRequest({
    required this.template,
    required this.photoPaths,
    required this.outputPath,
    this.backgroundPath,
    this.overlayPath,
    this.overlayAssetPaths = const {},
    this.jpegQuality = 94,
  });

  final TemplateDefinition template;
  final List<String> photoPaths;
  final String outputPath;
  final String? backgroundPath;
  final String? overlayPath;
  final Map<String, String> overlayAssetPaths;
  final int jpegQuality;
}

Future<TemplateCompositionResult> _composeOnIsolate(_ComposeRequest req) async {
    final template = req.template;
    final photoPaths = req.photoPaths;
    final outputPath = req.outputPath;
    final backgroundPath = req.backgroundPath;
    final overlayPath = req.overlayPath;
    final overlayAssetPaths = req.overlayAssetPaths;
    final jpegQuality = req.jpegQuality;

    final canvas = img.Image(
      width: template.canvasWidthPx,
      height: template.canvasHeightPx,
      numChannels: 4,
    );
    img.fill(canvas, color: img.ColorRgba8(255, 255, 255, 255));

    if (backgroundPath != null) {
      final background = await _decode(backgroundPath);
      final fitted = _fit(background, template.canvasWidthPx,
          template.canvasHeightPx, PhotoSlotFitMode.cover);
      img.compositeImage(canvas, fitted);
    }

    final orderedSlots = [...template.photoSlots]
      ..sort((a, b) => a.slotIndex.compareTo(b.slotIndex));
    for (var slotPosition = 0; slotPosition < orderedSlots.length; slotPosition++) {
      final slot = orderedSlots[slotPosition];
      final source = await _decode(photoPaths[slotPosition]);
      var fitted = _fit(source, slot.widthPx, slot.heightPx, slot.fitMode);
      if (slot.rotationDegrees != 0) {
        fitted = img.copyRotate(fitted, angle: slot.rotationDegrees);
        fitted = _fit(fitted, slot.widthPx, slot.heightPx, slot.fitMode);
      }
      img.compositeImage(canvas, fitted, dstX: slot.xPx, dstY: slot.yPx);
    }

    if (overlayPath != null) {
      final overlay = await _decode(overlayPath);
      final fitted = _fit(overlay, template.canvasWidthPx,
          template.canvasHeightPx, PhotoSlotFitMode.contain);
      img.compositeImage(canvas, fitted);
    }

    final orderedLayers = [...template.overlayLayers]
      ..sort((a, b) => a.zIndex.compareTo(b.zIndex));
    for (final layer in orderedLayers) {
      final assetPath = overlayAssetPaths[layer.assetId];
      if (assetPath == null || assetPath.isEmpty) {
        throw StateError('Overlay asset ${layer.assetId} was not resolved for this event.');
      }
      var asset = await _decode(assetPath);
      asset = img.copyResize(
        asset,
        width: layer.widthPx,
        height: layer.heightPx,
        interpolation: img.Interpolation.average,
      );
      if (layer.opacity < 1) {
        for (final pixel in asset) {
          pixel.a = (pixel.a * layer.opacity).round().clamp(0, 255);
        }
      }
      if (layer.rotationDegrees != 0) {
        asset = img.copyRotate(asset, angle: layer.rotationDegrees);
      }
      // PNG alpha is retained while layers are composited in ascending z-order.
      img.compositeImage(canvas, asset, dstX: layer.xPx, dstY: layer.yPx);
    }

    final output = File(outputPath);
    await output.parent.create(recursive: true);
    final bytes = img.encodeJpg(canvas, quality: jpegQuality);
    await output.writeAsBytes(bytes, flush: true);
    return TemplateCompositionResult(
      outputPath: output.path,
      widthPx: canvas.width,
      heightPx: canvas.height,
      byteSize: bytes.length,
    );
  }

Future<img.Image> _decode(String path) async {
  final file = File(path);
  if (!await file.exists()) {
    throw FileSystemException('Template composition source not found', path);
  }
  final decoded = img.decodeImage(await file.readAsBytes());
  if (decoded == null) {
    throw FormatException('Unsupported or corrupt image: ${p.basename(path)}');
  }
  return img.bakeOrientation(decoded);
}

img.Image _fit(
  img.Image source,
  int targetWidth,
  int targetHeight,
  PhotoSlotFitMode mode,
) {
  final scale = mode == PhotoSlotFitMode.cover
      ? (targetWidth / source.width > targetHeight / source.height
          ? targetWidth / source.width
          : targetHeight / source.height)
      : (targetWidth / source.width < targetHeight / source.height
          ? targetWidth / source.width
          : targetHeight / source.height);
  final resized = img.copyResize(
    source,
    width: (source.width * scale).round().clamp(1, 10000),
    height: (source.height * scale).round().clamp(1, 10000),
    interpolation: img.Interpolation.average,
  );
  if (mode == PhotoSlotFitMode.contain) {
    final result = img.Image(width: targetWidth, height: targetHeight, numChannels: 4);
    img.fill(result, color: img.ColorRgba8(0, 0, 0, 0));
    img.compositeImage(
      result,
      resized,
      dstX: (targetWidth - resized.width) ~/ 2,
      dstY: (targetHeight - resized.height) ~/ 2,
    );
    return result;
  }
  final cropX = (resized.width - targetWidth) ~/ 2;
  final cropY = (resized.height - targetHeight) ~/ 2;
  return img.copyCrop(
    resized,
    x: cropX,
    y: cropY,
    width: targetWidth,
    height: targetHeight,
  );
}
