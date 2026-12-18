import 'dart:convert';

import 'package:drift/drift.dart';

import '../../data/database/studio_database.dart';
import '../../domain/events/event_models.dart';
import '../../domain/templates/template_models.dart';
import '../../domain/templates/template_repository.dart';

class DriftTemplateRepository implements TemplateRepository {
  const DriftTemplateRepository(this._database);

  final StudioDatabase _database;

  @override
  Future<List<TemplateDefinition>> listForEvent(String eventId) async {
    final rows = await (_database.select(_database.templates)
          ..where((row) => row.eventId.equals(eventId) | row.eventId.isNull())
          ..orderBy([(row) => OrderingTerm.asc(row.name)]))
        .get();
    return rows.map(_fromRow).toList(growable: false);
  }

  @override
  Future<void> saveForEvent(String eventId, TemplateDefinition template) async {
    final existing = await (_database.select(_database.templates)
          ..where((row) => row.id.equals(template.id)))
        .getSingleOrNull();
    if (existing != null && existing.eventId != null && existing.eventId != eventId) {
      throw StateError(
        'Template "${template.id}" already belongs to a different event.',
      );
    }
    final now = DateTime.now().toUtc();
    final templateJson = jsonEncode({
      if (template.backgroundAssetPath != null)
        'backgroundAssetPath': template.backgroundAssetPath,
      'slots': template.photoSlots.map((slot) => {
        'slotIndex': slot.slotIndex,
        'xPx': slot.xPx,
        'yPx': slot.yPx,
        'widthPx': slot.widthPx,
        'heightPx': slot.heightPx,
        'rotationDegrees': slot.rotationDegrees,
        'fitMode': slot.fitMode.name,
      }).toList(),
      'overlays': template.overlayLayers.map((layer) => {
        'assetId': layer.assetId,
        'relativePath': layer.relativePath,
        'role': layer.role.name,
        'xPx': layer.xPx,
        'yPx': layer.yPx,
        'widthPx': layer.widthPx,
        'heightPx': layer.heightPx,
        'opacity': layer.opacity,
        'rotationDegrees': layer.rotationDegrees,
        'zIndex': layer.zIndex,
      }).toList(),
    });
    await _database.into(_database.templates).insertOnConflictUpdate(
      TemplatesCompanion.insert(
        id: template.id,
        eventId: Value(eventId),
        name: template.name,
        sourceType: template.isBuiltin ? 'builtin' : 'custom',
        printFormat: template.printFormat.name,
        canvasWidthPx: template.canvasWidthPx,
        canvasHeightPx: template.canvasHeightPx,
        dpi: Value(template.dpi),
        slotsJson: templateJson,
        isActive: const Value(false),
        createdAt: now,
        updatedAt: now,
      ),
    );
  }


  @override
  Future<void> renameForEvent(String eventId, String templateId, String name) async {
    final normalized = name.trim();
    if (normalized.isEmpty) throw ArgumentError('Template name cannot be empty.');
    final updated = await (_database.update(_database.templates)
          ..where((row) =>
              row.id.equals(templateId) &
              row.eventId.equals(eventId) &
              row.sourceType.equals('custom')))
        .write(TemplatesCompanion(
          name: Value(normalized),
          updatedAt: Value(DateTime.now().toUtc()),
        ));
    if (updated != 1) {
      throw StateError('Only custom templates owned by this event can be renamed.');
    }
  }

  @override
  Future<void> deleteForEvent(String eventId, String templateId) async {
    final row = await (_database.select(_database.templates)
          ..where((item) =>
              item.id.equals(templateId) & item.eventId.equals(eventId)))
        .getSingleOrNull();
    if (row == null) throw StateError('Template does not belong to this event.');
    if (row.sourceType != 'custom') {
      throw StateError('Built-in templates cannot be deleted.');
    }
    if (row.isActive) {
      throw StateError('Select another template before deleting the active template.');
    }
    await (_database.delete(_database.templates)
          ..where((item) =>
              item.id.equals(templateId) & item.eventId.equals(eventId)))
        .go();
  }

  @override
  Future<void> setActive(String eventId, String templateId) async {
    await _database.transaction(() async {
      final matches = await (_database.select(_database.templates)
            ..where((row) => row.id.equals(templateId) & row.eventId.equals(eventId)))
          .getSingleOrNull();
      if (matches == null) {
        throw StateError('Template does not belong to the selected event.');
      }
      await (_database.update(_database.templates)
            ..where((row) => row.eventId.equals(eventId)))
          .write(const TemplatesCompanion(isActive: Value(false)));
      await (_database.update(_database.templates)
            ..where((row) => row.id.equals(templateId) & row.eventId.equals(eventId)))
          .write(TemplatesCompanion(isActive: const Value(true), updatedAt: Value(DateTime.now().toUtc())));
    });
  }

  @override
  Future<String?> activeTemplateId(String eventId) async {
    final row = await (_database.select(_database.templates)
          ..where((template) => template.eventId.equals(eventId) & template.isActive.equals(true))
          ..limit(1))
        .getSingleOrNull();
    return row?.id;
  }

  TemplateDefinition _fromRow(Template row) {
    final decoded = jsonDecode(row.slotsJson);
    // Older database records stored the photo-slot array directly.
    final Map<String, dynamic> document = decoded is List
        ? {'slots': decoded, 'overlays': const <dynamic>[]}
        : decoded as Map<String, dynamic>;
    final rawSlots = document['slots'] as List<dynamic>;
    final slots = rawSlots.map((raw) {
      final map = raw as Map<String, dynamic>;
      return PhotoSlotSpec(
        slotIndex: map['slotIndex'] as int,
        xPx: map['xPx'] as int,
        yPx: map['yPx'] as int,
        widthPx: map['widthPx'] as int,
        heightPx: map['heightPx'] as int,
        rotationDegrees: (map['rotationDegrees'] as num).toDouble(),
        fitMode: PhotoSlotFitMode.values.firstWhere(
          (mode) => mode.name == map['fitMode'],
          orElse: () => PhotoSlotFitMode.cover,
        ),
      );
    }).toList(growable: false);
    final rawOverlays = document['overlays'] as List<dynamic>? ?? const <dynamic>[];
    final overlays = rawOverlays.map((raw) {
      final map = raw as Map<String, dynamic>;
      return TemplateOverlayLayer(
        assetId: map['assetId'] as String,
        relativePath: map['relativePath'] as String,
        role: OverlayAssetRole.values.firstWhere(
          (role) => role.name == map['role'],
          orElse: () => OverlayAssetRole.decorative,
        ),
        xPx: map['xPx'] as int,
        yPx: map['yPx'] as int,
        widthPx: map['widthPx'] as int,
        heightPx: map['heightPx'] as int,
        opacity: (map['opacity'] as num?)?.toDouble() ?? 1,
        rotationDegrees: (map['rotationDegrees'] as num?)?.toDouble() ?? 0,
        zIndex: map['zIndex'] as int? ?? 0,
      );
    }).toList(growable: false);
    final format = PrintFormat.values.firstWhere(
      (value) => value.name == row.printFormat,
      orElse: () => PrintFormat.standard4x6,
    );
    return TemplateDefinition(
      id: row.id,
      name: row.name,
      printFormat: format,
      canvasWidthPx: row.canvasWidthPx,
      canvasHeightPx: row.canvasHeightPx,
      dpi: row.dpi,
      photoSlots: slots,
      overlayLayers: overlays,
      backgroundAssetPath: document['backgroundAssetPath'] as String?,
      eventId: row.eventId,
      isBuiltin: row.sourceType == 'builtin',
    );
  }
}
