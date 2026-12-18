import '../../core/storage/media_storage_service.dart';
import 'template_models.dart';

/// Resolves every template overlay through the active event's storage boundary.
Future<Map<String, String>> resolveTemplateOverlayPaths({
  required MediaStorageService storage,
  required String eventId,
  required TemplateDefinition template,
}) async {
  final resolved = <String, String>{};
  for (final layer in template.overlayLayers) {
    if (resolved.containsKey(layer.assetId)) continue;
    final file = await storage.resolveScopedFile(
      eventId: eventId,
      relativePath: layer.relativePath,
    );
    if (!await file.exists()) {
      throw MediaStorageException(
        'Overlay asset is missing for this event: ${layer.relativePath}',
      );
    }
    resolved[layer.assetId] = file.path;
  }
  return resolved;
}
