import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../core/logging/studio_logger.dart';
import '../../core/storage/media_storage_service.dart';
import '../../domain/events/event_models.dart';
import '../../domain/events/event_repository.dart';
import '../database/studio_database.dart';

/// SQLite-backed persistent event repository using Drift transactions and
/// isolated file-system workspaces via [MediaStorageService].
class DriftEventRepository implements EventRepository {
  DriftEventRepository({
    required StudioDatabase database,
    required MediaStorageService storageService,
    Uuid? uuid,
    StudioLogger? logger,
  })  : _db = database,
        _storage = storageService,
        _uuid = uuid ?? const Uuid(),
        _logger = logger ?? StudioLogger();

  static const String _activeEventKey = 'active_event_id';

  final StudioDatabase _db;
  final MediaStorageService _storage;
  final Uuid _uuid;
  final StudioLogger _logger;

  @override
  Future<List<StudioEvent>> listEvents() async {
    final rows = await (_db.select(_db.events)
          ..orderBy([
            (e) => OrderingTerm(expression: e.updatedAt, mode: OrderingMode.desc),
          ]))
        .get();

    final results = <StudioEvent>[];
    for (final row in rows.where((row) => row.status != 'deleting')) {
      final hydrated = await _hydrateEvent(row);
      results.add(hydrated);
    }
    return List.unmodifiable(results);
  }

  @override
  Future<StudioEvent?> getEventById(String eventId) async {
    final row = await (_db.select(_db.events)
          ..where((e) => e.id.equals(eventId)))
        .getSingleOrNull();
    if (row == null || row.status == 'deleting') return null;
    return _hydrateEvent(row);
  }

  @override
  Future<EventSettings?> getEventSettings(String eventId) async {
    final row = await (_db.select(_db.eventSettingsTable)
          ..where((s) => s.eventId.equals(eventId)))
        .getSingleOrNull();
    if (row == null) return null;
    return _mapSettings(row);
  }

  @override
  Future<StudioEvent?> getActiveEvent() async {
    final setting = await (_db.select(_db.applicationSettingsTable)
          ..where((k) => k.key.equals(_activeEventKey)))
        .getSingleOrNull();
    if (setting == null || setting.valueJson.isEmpty) return null;

    final activeId = setting.valueJson;
    final event = await getEventById(activeId);
    if (event == null || event.status == EventStatus.archived) {
      return null;
    }
    return event;
  }

  @override
  Future<StudioEvent> createEvent({
    required String name,
    required EventType eventType,
    required DateTime eventDate,
    EventSettings? settings,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(name, 'name', 'Event name cannot be empty.');
    }

    final now = DateTime.now().toUtc();
    final id = _uuid.v4();
    final effectiveSettings = settings ?? const EventSettings();
    final workspaceRel = 'Events/$id';

    await _storage.ensureEventWorkspace(id);

    try {
      await _db.transaction(() async {
        await _db.into(_db.events).insert(
              EventsCompanion.insert(
                id: id,
                name: trimmed,
                eventType: eventType.name,
                eventDate: eventDate.toUtc(),
                workspaceDir: workspaceRel,
                status: EventStatus.active.name,
                createdAt: now,
                updatedAt: now,
              ),
            );

        await _db.into(_db.eventSettingsTable).insert(
              _settingsCompanion(id, effectiveSettings, now),
            );

        await _writeActiveEventKey(id, now);
      });
    } catch (error) {
      await _storage.deleteEventWorkspace(id);
      rethrow;
    }

    _logger.info(
      'Events',
      'Persisted event "$trimmed" ($id) with isolated workspace.',
    );
    return (await getEventById(id))!;
  }

  @override
  Future<void> setActiveEvent(String eventId) async {
    final row = await (_db.select(_db.events)
          ..where((e) => e.id.equals(eventId)))
        .getSingleOrNull();
    if (row == null) {
      throw StateError('Event $eventId does not exist.');
    }
    if (row.status == EventStatus.archived.name || row.status == 'deleting') {
      throw StateError('Cannot activate archived or deleting event $eventId.');
    }

    final now = DateTime.now().toUtc();
    await _storage.ensureEventWorkspace(eventId);
    await _db.transaction(() async {
      await _writeActiveEventKey(eventId, now);
    });
  }

  @override
  Future<void> updateEvent(StudioEvent event) async {
    final existing = await (_db.select(_db.events)
          ..where((e) => e.id.equals(event.id)))
        .getSingleOrNull();
    if (existing == null) {
      throw StateError('Event ${event.id} does not exist.');
    }

    final trimmed = event.name.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(event.name, 'name', 'Event name cannot be empty.');
    }

    final now = DateTime.now().toUtc();
    await _db.transaction(() async {
      await (_db.update(_db.events)..where((e) => e.id.equals(event.id))).write(
        EventsCompanion(
          name: Value(trimmed),
          eventType: Value(event.eventType.name),
          eventDate: Value(event.eventDate.toUtc()),
          status: Value(event.status.name),
          updatedAt: Value(now),
        ),
      );

      await _db.into(_db.eventSettingsTable).insertOnConflictUpdate(
            _settingsCompanion(event.id, event.settings, now),
          );
    });
  }

  @override
  Future<void> archiveEvent(String eventId) async {
    final existing = await (_db.select(_db.events)
          ..where((e) => e.id.equals(eventId)))
        .getSingleOrNull();
    if (existing == null) {
      throw StateError('Event $eventId does not exist.');
    }

    final now = DateTime.now().toUtc();
    await _db.transaction(() async {
      await (_db.update(_db.events)..where((e) => e.id.equals(eventId))).write(
        EventsCompanion(
          status: Value(EventStatus.archived.name),
          updatedAt: Value(now),
        ),
      );

      final active = await (_db.select(_db.applicationSettingsTable)
            ..where((k) => k.key.equals(_activeEventKey)))
          .getSingleOrNull();
      if (active != null && active.valueJson == eventId) {
        await _writeActiveEventKey('', now);
      }
    });
  }

  @override
  Future<void> deleteEvent(String eventId) async {
    final existing = await (_db.select(_db.events)
          ..where((e) => e.id.equals(eventId)))
        .getSingleOrNull();
    if (existing == null) {
      throw StateError('Event $eventId does not exist.');
    }

    final now = DateTime.now().toUtc();
    // Persist deletion intent before filesystem cleanup. If the process exits
    // during cleanup, startup recovery can safely complete the operation.
    await _db.transaction(() async {
      final active = await (_db.select(_db.applicationSettingsTable)
            ..where((k) => k.key.equals(_activeEventKey)))
          .getSingleOrNull();
      if (active != null && active.valueJson == eventId) {
        await _writeActiveEventKey('', now);
      }
      await (_db.update(_db.events)..where((e) => e.id.equals(eventId))).write(
        EventsCompanion(
          status: const Value('deleting'),
          updatedAt: Value(now),
        ),
      );
    });

    await _finishEventDeletion(eventId);
    _logger.info('Events', 'Deleted event $eventId and isolated media workspace.');
  }

  @override
  Future<void> recoverPendingEventDeletions() async {
    final pending = await (_db.select(_db.events)
          ..where((e) => e.status.equals('deleting')))
        .get();
    for (final event in pending) {
      try {
        await _finishEventDeletion(event.id);
        _logger.info('Events', 'Recovered interrupted deletion for event ${event.id}.');
      } catch (error, stackTrace) {
        _logger.error(
          'Events',
          'Could not finish deletion for event ${event.id}; it will retry on next startup.',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
  }

  Future<void> _finishEventDeletion(String eventId) async {
    // Retain the DB marker until media cleanup succeeds to avoid orphaned files.
    await _storage.deleteEventWorkspace(eventId);
    await _db.transaction(() async {
      await (_db.delete(_db.events)..where((e) => e.id.equals(eventId))).go();
    });
  }

  Future<void> _writeActiveEventKey(String eventId, DateTime now) {
    return _db.into(_db.applicationSettingsTable).insertOnConflictUpdate(
          ApplicationSettingsTableCompanion.insert(
            key: _activeEventKey,
            valueJson: eventId,
            updatedAt: now,
          ),
        );
  }

  Future<StudioEvent> _hydrateEvent(Event row) async {
    final settingsRow = await (_db.select(_db.eventSettingsTable)
          ..where((s) => s.eventId.equals(row.id)))
        .getSingleOrNull();

    final sessionCountExp = _db.sessions.id.count();
    final sessionQuery = _db.selectOnly(_db.sessions)
      ..addColumns([sessionCountExp])
      ..where(_db.sessions.eventId.equals(row.id));
    final sessionCount =
        (await sessionQuery.getSingle()).read(sessionCountExp) ?? 0;

    final photoCountExp = _db.captures.id.count();
    final photoQuery = _db.selectOnly(_db.captures)
      ..addColumns([photoCountExp])
      ..where(
        _db.captures.eventId.equals(row.id) &
            _db.captures.mediaType.equals('photo'),
      );
    final photoCount = (await photoQuery.getSingle()).read(photoCountExp) ?? 0;

    final videoQuery = _db.selectOnly(_db.captures)
      ..addColumns([photoCountExp])
      ..where(
        _db.captures.eventId.equals(row.id) &
            _db.captures.mediaType.equals('video'),
      );
    final videoCount = (await videoQuery.getSingle()).read(photoCountExp) ?? 0;

    final printCountExp = _db.printJobs.id.count();
    final completedPrintQuery = _db.selectOnly(_db.printJobs)
      ..addColumns([printCountExp])
      ..where(
        _db.printJobs.eventId.equals(row.id) &
            _db.printJobs.status.equals('completed'),
      );
    final completedPrints =
        (await completedPrintQuery.getSingle()).read(printCountExp) ?? 0;

    final failedPrintQuery = _db.selectOnly(_db.printJobs)
      ..addColumns([printCountExp])
      ..where(
        _db.printJobs.eventId.equals(row.id) &
            _db.printJobs.status.equals('failed'),
      );
    final failedPrints =
        (await failedPrintQuery.getSingle()).read(printCountExp) ?? 0;

    return StudioEvent(
      id: row.id,
      name: row.name,
      eventType: _parseEnum(EventType.values, row.eventType, EventType.custom),
      eventDate: row.eventDate.toUtc(),
      workspaceRelativePath: row.workspaceDir,
      status: _parseEnum(EventStatus.values, row.status, EventStatus.draft),
      settings: settingsRow != null
          ? _mapSettings(settingsRow)
          : const EventSettings(),
      createdAt: row.createdAt.toUtc(),
      updatedAt: row.updatedAt.toUtc(),
      statistics: EventStatistics(
        totalSessions: sessionCount,
        totalPhotos: photoCount,
        totalVideos: videoCount,
        completedPrintJobs: completedPrints,
        failedPrintJobs: failedPrints,
      ),
    );
  }

  EventSettingsTableCompanion _settingsCompanion(
    String eventId,
    EventSettings s,
    DateTime now,
  ) {
    return EventSettingsTableCompanion.insert(
      eventId: eventId,
      experienceMode: s.experienceMode.name,
      photosPerSession: Value(s.photosPerSession),
      countdownSeconds: Value(s.countdownSeconds),
      interShotDelaySeconds: Value(s.interShotDelaySeconds),
      allowRetakes: Value(s.allowRetakes),
      maxRetakes: Value(s.maxRetakes),
      videoDurationSeconds: Value(s.videoDurationSeconds),
      printFormat: Value(s.printFormat.name),
      defaultPrintCopies: Value(s.defaultPrintCopies),
      printApprovalMode: Value(s.printApprovalMode.name),
      slideshowEnabled: Value(s.slideshowEnabled),
      slideshowIntervalSeconds: Value(s.slideshowIntervalSeconds),
      qrSharingEnabled: Value(s.qrSharingEnabled),
      qrExpiryMinutes: Value(s.qrExpiryMinutes),
      updatedAt: now,
    );
  }

  EventSettings _mapSettings(EventSettingsTableData row) {
    return EventSettings(
      experienceMode: _parseEnum(
        ExperienceMode.values,
        row.experienceMode,
        ExperienceMode.standard,
      ),
      photosPerSession: row.photosPerSession,
      countdownSeconds: row.countdownSeconds,
      interShotDelaySeconds: row.interShotDelaySeconds,
      allowRetakes: row.allowRetakes,
      maxRetakes: row.maxRetakes,
      videoDurationSeconds: row.videoDurationSeconds,
      printFormat: _parseEnum(
        PrintFormat.values,
        row.printFormat,
        PrintFormat.standard4x6,
      ),
      defaultPrintCopies: row.defaultPrintCopies,
      printApprovalMode: _parseEnum(
        PrintApprovalMode.values,
        row.printApprovalMode,
        PrintApprovalMode.guest,
      ),
      slideshowEnabled: row.slideshowEnabled,
      slideshowIntervalSeconds: row.slideshowIntervalSeconds,
      qrSharingEnabled: row.qrSharingEnabled,
      qrExpiryMinutes: row.qrExpiryMinutes,
    );
  }

  T _parseEnum<T extends Enum>(List<T> values, String name, T fallback) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return fallback;
  }
}
