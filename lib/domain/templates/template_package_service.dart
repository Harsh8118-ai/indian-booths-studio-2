import 'dart:convert';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../core/storage/media_storage_service.dart';
import '../events/event_models.dart';
import 'template_geometry.dart';
import 'template_models.dart';

/// Serializes and imports portable `.json` template packages containing print
/// format metadata, photo slots, overlay definitions, and embedded design assets.
class TemplatePackageService {
  const TemplatePackageService({this._uuid = const Uuid()});

  static const int formatVersion = 1;
  static const int maxAssetBytes = 20 * 1024 * 1024;
  static const int maxPackageBytes = 35 * 1024 * 1024;

  final Uuid _uuid;

  /// Exports a template owned by [eventId] along with its background and
  /// overlay image bytes encoded as base64 in a self-contained JSON document.
  Future<String> exportPackageJson({
    required MediaStorageService storage,
    required String eventId,
    required TemplateDefinition template,
  }) async {
    TemplateGeometry.validate(template);
    String? backgroundBase64;
    String? backgroundExt;
    final bgPath = template.backgroundAssetPath;
    if (bgPath != null && bgPath.isNotEmpty) {
      final bytes = await storage.readScopedMediaBytes(
        eventId: eventId,
        relativePath: bgPath,
      );
      backgroundBase64 = base64Encode(bytes);
      backgroundExt = _safeExtension(p.extension(bgPath));
    }

    final exportedOverlays = <Map<String, Object?>>[];
    for (final layer in template.overlayLayers) {
      final bytes = await storage.readScopedMediaBytes(
        eventId: eventId,
        relativePath: layer.relativePath,
      );
      exportedOverlays.add({
        'role': layer.role.name,
        'xPx': layer.xPx,
        'yPx': layer.yPx,
        'widthPx': layer.widthPx,
        'heightPx': layer.heightPx,
        'opacity': layer.opacity,
        'rotationDegrees': layer.rotationDegrees,
        'zIndex': layer.zIndex,
        'extension': _safeExtension(p.extension(layer.relativePath)),
        'dataBase64': base64Encode(bytes),
      });
    }

    final payload = <String, Object?>{
      'schema': 'indian_booths_template',
      'version': formatVersion,
      'name': template.name,
      'printFormat': template.printFormat.name,
      'canvasWidthPx': template.canvasWidthPx,
      'canvasHeightPx': template.canvasHeightPx,
      'dpi': template.dpi,
      'photoSlots': template.photoSlots
          .map(
            (slot) => {
              'slotIndex': slot.slotIndex,
              'xPx': slot.xPx,
              'yPx': slot.yPx,
              'widthPx': slot.widthPx,
              'heightPx': slot.heightPx,
              'rotationDegrees': slot.rotationDegrees,
              'fitMode': slot.fitMode.name,
            },
          )
          .toList(growable: false),
      if (backgroundBase64 != null) ...{
        'backgroundAssetBase64': backgroundBase64,
        'backgroundAssetExtension': backgroundExt,
      },
      'overlays': exportedOverlays,
    };

    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  /// Validates and imports a `.json` template package into [eventId]'s isolated
  /// storage workspace, returning the ready-to-save [TemplateDefinition].
  Future<TemplateDefinition> importPackageJson({
    required MediaStorageService storage,
    required String eventId,
    required String jsonText,
    String? nameOverride,
  }) async {
    if (jsonText.length > maxPackageBytes) {
      throw const FormatException('Template package exceeds maximum size (35 MB).');
    }
    final decoded = jsonDecode(jsonText);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Invalid template package JSON format.');
    }

    final rawName = (nameOverride?.trim().isNotEmpty == true)
        ? nameOverride!.trim()
        : (decoded['name'] as String?)?.trim() ?? '';
    if (rawName.isEmpty) {
      throw const FormatException('Template package is missing a valid name.');
    }

    final width = (decoded['canvasWidthPx'] as num?)?.round() ?? 0;
    final height = (decoded['canvasHeightPx'] as num?)?.round() ?? 0;
    final dpi = (decoded['dpi'] as num?)?.round() ?? 300;
    final formatName = decoded['printFormat'] as String? ?? 'standard4x6';
    final format = PrintFormat.values.firstWhere(
      (f) => f.name == formatName,
      orElse: () => _inferFormat(width, height),
    );

    final rawSlots = decoded['photoSlots'];
    if (rawSlots is! List || rawSlots.isEmpty) {
      throw const FormatException('Template package must contain at least one photo slot.');
    }
    final slots = rawSlots.asMap().entries.map((entry) {
      final map = entry.value as Map<String, dynamic>;
      return PhotoSlotSpec(
        slotIndex: (map['slotIndex'] as num?)?.round() ?? entry.key,
        xPx: (map['xPx'] as num).round(),
        yPx: (map['yPx'] as num).round(),
        widthPx: (map['widthPx'] as num).round(),
        heightPx: (map['heightPx'] as num).round(),
        rotationDegrees: (map['rotationDegrees'] as num?)?.toDouble() ?? 0,
        fitMode: PhotoSlotFitMode.values.firstWhere(
          (m) => m.name == map['fitMode'],
          orElse: () => PhotoSlotFitMode.cover,
        ),
      );
    }).toList(growable: false);

    String? backgroundRelativePath;
    final bgBase64 = decoded['backgroundAssetBase64'] as String?;
    if (bgBase64 != null && bgBase64.isNotEmpty) {
      final bgBytes = Uint8List.fromList(base64Decode(bgBase64));
      if (bgBytes.length > maxAssetBytes) {
        throw const FormatException('Background image asset exceeds 20 MB.');
      }
      final ext = _safeExtension(decoded['backgroundAssetExtension'] as String? ?? 'png');
      final stored = await storage.writeEventTemplateAssetAtomically(
        eventId: eventId,
        fileName: 'imported_bg_${_uuid.v4()}.$ext',
        bytes: bgBytes,
      );
      backgroundRelativePath = stored.relativePath;
    }

    final overlayLayers = <TemplateOverlayLayer>[];
    final rawOverlays = decoded['overlays'];
    if (rawOverlays is List) {
      for (var i = 0; i < rawOverlays.length; i++) {
        final map = rawOverlays[i] as Map<String, dynamic>;
        final data = map['dataBase64'] as String?;
        if (data == null || data.isEmpty) continue;
        final bytes = Uint8List.fromList(base64Decode(data));
        if (bytes.length > maxAssetBytes) {
          throw const FormatException('An overlay asset exceeds 20 MB.');
        }
        final ext = _safeExtension(map['extension'] as String? ?? 'png');
        final stored = await storage.writeEventTemplateAssetAtomically(
          eventId: eventId,
          fileName: 'imported_ov_${_uuid.v4()}.$ext',
          bytes: bytes,
        );
        overlayLayers.add(
          TemplateOverlayLayer(
            assetId: _uuid.v4(),
            relativePath: stored.relativePath,
            role: OverlayAssetRole.values.firstWhere(
              (r) => r.name == map['role'],
              orElse: () => OverlayAssetRole.frame,
            ),
            xPx: (map['xPx'] as num).round(),
            yPx: (map['yPx'] as num).round(),
            widthPx: (map['widthPx'] as num).round(),
            heightPx: (map['heightPx'] as num).round(),
            opacity: (map['opacity'] as num?)?.toDouble() ?? 1,
            rotationDegrees: (map['rotationDegrees'] as num?)?.toDouble() ?? 0,
            zIndex: (map['zIndex'] as num?)?.round() ?? i,
          ),
        );
      }
    }

    final template = TemplateDefinition(
      id: 'imported-${_uuid.v4()}',
      name: rawName,
      printFormat: format,
      canvasWidthPx: width,
      canvasHeightPx: height,
      dpi: dpi,
      photoSlots: slots,
      backgroundAssetPath: backgroundRelativePath,
      overlayLayers: overlayLayers,
      eventId: eventId,
      isBuiltin: false,
    );
    TemplateGeometry.validate(template);
    return template;
  }

  static PrintFormat _inferFormat(int width, int height) {
    if (width <= 0 || height <= 0) return PrintFormat.standard4x6;
    final ratio = width > height ? width / height : height / width;
    return ratio >= 2.2 ? PrintFormat.strip2x6 : PrintFormat.standard4x6;
  }

  static String _safeExtension(String raw) {
    final clean = raw.replaceAll('.', '').trim().toLowerCase();
    return const ['png', 'jpg', 'jpeg', 'webp'].contains(clean) ? clean : 'png';
  }
}
