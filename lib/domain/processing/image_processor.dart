import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Reproducible edit settings. Original captures are never overwritten.
class EditRecipe {
  const EditRecipe({
    this.brightness = 0,
    this.contrast = 1,
    this.saturation = 1,
    this.warmth = 0,
    this.skinSmoothing = 0,
    this.filterId = 'none',
    this.rotationDegrees = 0,
    this.mirrorHorizontal = false,
  });

  final double brightness;
  final double contrast;
  final double saturation;
  final double warmth;
  /// V1 subtle global softening; face-aware skin segmentation is future work.
  final double skinSmoothing;
  /// none, vivid, warm, cool, mono, sepia
  final String filterId;
  final int rotationDegrees;
  final bool mirrorHorizontal;

  Map<String, Object> toJson() => {
    'brightness': brightness,
    'contrast': contrast,
    'saturation': saturation,
    'warmth': warmth,
    'skinSmoothing': skinSmoothing,
    'filterId': filterId,
    'rotationDegrees': rotationDegrees,
    'mirrorHorizontal': mirrorHorizontal,
  };
}

abstract interface class ImageProcessor {
  Future<String> applyRecipe({
    required String originalFilePath,
    required String outputFilePath,
    required EditRecipe recipe,
  });
}

/// Future AI transformation contract (explicitly disabled in Version 1).
abstract interface class AiTransformProvider {
  bool get isAvailable;
  Future<String> transform({
    required String sourceFilePath,
    required String themeId,
    required String outputFilePath,
  });
}

class RasterImageProcessor implements ImageProcessor {
  const RasterImageProcessor();

  @override
  Future<String> applyRecipe({
    required String originalFilePath,
    required String outputFilePath,
    required EditRecipe recipe,
  }) async {
    final source = File(originalFilePath);
    if (!await source.exists()) {
      throw FileSystemException('Original image not found', originalFilePath);
    }
    final bytes = await source.readAsBytes();
    final outputBytes = await Isolate.run(
      () => _processImage(_ImageTask(bytes, recipe)),
    );
    final output = File(outputFilePath);
    await output.parent.create(recursive: true);
    await output.writeAsBytes(outputBytes, flush: true);
    return output.path;
  }
}

class _ImageTask {
  const _ImageTask(this.bytes, this.recipe);
  final Uint8List bytes;
  final EditRecipe recipe;
}

List<int> _processImage(_ImageTask task) {
  final decoded = img.decodeImage(task.bytes);
  if (decoded == null) throw const FormatException('Unsupported or corrupt image.');
  var image = img.bakeOrientation(decoded);
  final recipe = task.recipe;

  image = img.adjustColor(
    image,
    brightness: recipe.brightness.clamp(-1.0, 1.0),
    contrast: recipe.contrast.clamp(0.1, 3.0),
    saturation: recipe.saturation.clamp(0.0, 3.0),
  );

  switch (recipe.filterId) {
    case 'vivid':
      image = img.adjustColor(image, saturation: 1.25, contrast: 1.08);
    case 'warm':
      image = img.adjustColor(image, saturation: 1.08, brightness: 0.025);
    case 'cool':
      image = img.adjustColor(image, saturation: 1.05, brightness: -0.01);
    case 'mono':
      image = img.grayscale(image);
    case 'sepia':
      image = img.sepia(image);
    case 'none':
      break;
    default:
      throw ArgumentError.value(recipe.filterId, 'filterId', 'Unknown filter preset');
  }

  final warmth = recipe.warmth.clamp(-1.0, 1.0);
  if (warmth != 0) {
    final amount = (warmth * 24).round();
    for (final pixel in image) {
      pixel
        ..r = (pixel.r + amount).clamp(0, 255)
        ..b = (pixel.b - amount).clamp(0, 255);
    }
  }

  final smoothing = recipe.skinSmoothing.clamp(0.0, 1.0);
  if (smoothing > 0.01) {
    final softened = img.gaussianBlur(
      image,
      radius: (smoothing * 2).round().clamp(1, 2),
    );
    final blend = smoothing * 0.22;
    for (var y = 0; y < image.height; y++) {
      for (var x = 0; x < image.width; x++) {
        final originalPixel = image.getPixel(x, y);
        final softenedPixel = softened.getPixel(x, y);
        image.setPixelRgba(
          x,
          y,
          (originalPixel.r + (softenedPixel.r - originalPixel.r) * blend).round(),
          (originalPixel.g + (softenedPixel.g - originalPixel.g) * blend).round(),
          (originalPixel.b + (softenedPixel.b - originalPixel.b) * blend).round(),
          originalPixel.a,
        );
      }
    }
  }

  final rotation = ((recipe.rotationDegrees % 360) + 360) % 360;
  if (rotation != 0) image = img.copyRotate(image, angle: rotation);
  if (recipe.mirrorHorizontal) image = img.flipHorizontal(image);
  return img.encodeJpg(image, quality: 94);
}
