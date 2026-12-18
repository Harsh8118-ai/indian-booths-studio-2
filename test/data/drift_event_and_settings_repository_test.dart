import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:indian_booths_studio/core/storage/media_storage_service.dart';
import 'package:indian_booths_studio/data/database/studio_database.dart';
import 'package:indian_booths_studio/data/events/drift_event_repository.dart';
import 'package:indian_booths_studio/data/settings/drift_settings_repository.dart';
import 'package:indian_booths_studio/domain/events/event_models.dart';
import 'package:indian_booths_studio/domain/settings/app_settings.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('ibs_repo_persist_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('events and settings survive simulated application restart', () async {
    final dbFile = File(p.join(tempDir.path, 'studio.sqlite'));
    final storage = MediaStorageService(rootDirectoryOverride: tempDir.path);

    // First application lifecycle
    final db1 = StudioDatabase(NativeDatabase(dbFile));
    final eventRepo1 = DriftEventRepository(database: db1, storageService: storage);
    final settingsRepo1 = DriftSettingsRepository(database: db1);

    final created = await eventRepo1.createEvent(
      name: 'Jaipur Royal Gala',
      eventType: EventType.wedding,
      eventDate: DateTime.utc(2026, 12, 24),
      settings: const EventSettings(
        experienceMode: ExperienceMode.strip,
        photosPerSession: 3,
        printFormat: PrintFormat.strip2x6,
        printApprovalMode: PrintApprovalMode.operator,
      ),
    );
    await settingsRepo1.saveSettings(
      const AppSettings(
        boothName: 'Jaipur Luxury Rig 02',
        defaultPrintFormat: PrintFormat.strip2x6,
        guestRetakeAllowed: false,
      ),
    );
    await db1.close();

    // Second application lifecycle (restart)
    final db2 = StudioDatabase(NativeDatabase(dbFile));
    final eventRepo2 = DriftEventRepository(database: db2, storageService: storage);
    final settingsRepo2 = DriftSettingsRepository(database: db2);

    final loadedEvents = await eventRepo2.listEvents();
    expect(loadedEvents.length, 1);
    expect(loadedEvents.first.name, 'Jaipur Royal Gala');

    final activeEvent = await eventRepo2.getActiveEvent();
    expect(activeEvent?.id, created.id);
    expect(activeEvent?.settings.printFormat, PrintFormat.strip2x6);

    final loadedEventSettings = await eventRepo2.getEventSettings(created.id);
    expect(loadedEventSettings?.photosPerSession, 3);
    expect(loadedEventSettings?.printApprovalMode, PrintApprovalMode.operator);

    final loadedAppSettings = await settingsRepo2.loadSettings();
    expect(loadedAppSettings.boothName, 'Jaipur Luxury Rig 02');
    expect(loadedAppSettings.defaultPrintFormat, PrintFormat.strip2x6);
    expect(loadedAppSettings.guestRetakeAllowed, isFalse);

    await db2.close();
  });

  test('supports update, switch, archive, and delete with workspace cleanup',
      () async {
    final db = StudioDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final storage = MediaStorageService(rootDirectoryOverride: tempDir.path);
    final repo = DriftEventRepository(database: db, storageService: storage);

    final e1 = await repo.createEvent(
      name: 'Event Alpha',
      eventType: EventType.corporate,
      eventDate: DateTime.utc(2026, 12, 20),
    );
    final e2 = await repo.createEvent(
      name: 'Event Beta',
      eventType: EventType.party,
      eventDate: DateTime.utc(2026, 12, 21),
    );

    expect((await repo.getActiveEvent())?.id, e2.id);
    await repo.setActiveEvent(e1.id);
    expect((await repo.getActiveEvent())?.id, e1.id);

    await repo.updateEvent(e1.copyWith(name: 'Event Alpha Updated'));
    expect((await repo.getEventById(e1.id))?.name, 'Event Alpha Updated');

    await repo.archiveEvent(e1.id);
    expect(await repo.getActiveEvent(), isNull);
    expect((await repo.getEventById(e1.id))?.status, EventStatus.archived);

    final e1DirPath = await storage.resolveEventWorkspacePath(e1.id);
    expect(await Directory(e1DirPath).exists(), isTrue);

    await repo.deleteEvent(e1.id);
    expect(await repo.getEventById(e1.id), isNull);
    expect(await Directory(e1DirPath).exists(), isFalse);
  });

  test('recovers an event deletion interrupted after its deleting marker', () async {
    final db = StudioDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final storage = MediaStorageService(rootDirectoryOverride: tempDir.path);
    final repo = DriftEventRepository(database: db, storageService: storage);

    final event = await repo.createEvent(
      name: 'Interrupted Deletion',
      eventType: EventType.corporate,
      eventDate: DateTime.utc(2026, 12, 22),
    );
    final workspacePath = await storage.resolveEventWorkspacePath(event.id);
    expect(await Directory(workspacePath).exists(), isTrue);

    // Simulate process termination after the durable deletion marker is saved.
    await (db.update(db.events)..where((row) => row.id.equals(event.id))).write(
      const EventsCompanion(status: Value('deleting')),
    );

    await repo.recoverPendingEventDeletions();

    expect(await repo.getEventById(event.id), isNull);
    expect(await Directory(workspacePath).exists(), isFalse);
  });

  test('rejects blank event names and missing event operations', () async {
    final db = StudioDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final storage = MediaStorageService(rootDirectoryOverride: tempDir.path);
    final repo = DriftEventRepository(database: db, storageService: storage);

    await expectLater(
      () => repo.createEvent(
        name: '   ',
        eventType: EventType.custom,
        eventDate: DateTime.utc(2026, 12, 20),
      ),
      throwsArgumentError,
    );

    await expectLater(
      () => repo.setActiveEvent('missing_id'),
      throwsStateError,
    );

    await expectLater(
      () => repo.deleteEvent('missing_id'),
      throwsStateError,
    );
  });
}
