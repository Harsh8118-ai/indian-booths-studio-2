import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:indian_booths_studio/core/storage/media_storage_service.dart';
import 'package:indian_booths_studio/data/database/studio_database.dart';
import 'package:indian_booths_studio/data/events/drift_event_repository.dart';
import 'package:indian_booths_studio/data/templates/drift_template_repository.dart';
import 'package:indian_booths_studio/domain/events/event_models.dart';
import 'package:indian_booths_studio/domain/templates/template_catalog.dart';

void main() {
  test('event-scoped built-in templates stay isolated across multiple events', () async {
    final tempDir = Directory.systemTemp.createTempSync('ibs_template_repo_test_');
    final db = StudioDatabase(NativeDatabase.memory());
    final storage = MediaStorageService(rootDirectoryOverride: tempDir.path);
    final events = DriftEventRepository(database: db, storageService: storage);
    final templates = DriftTemplateRepository(db);

    addTearDown(() async {
      await db.close();
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    final eventA = await events.createEvent(
      name: 'Event A',
      eventType: EventType.wedding,
      eventDate: DateTime.now(),
    );
    final eventB = await events.createEvent(
      name: 'Event B',
      eventType: EventType.corporate,
      eventDate: DateTime.now(),
    );

    final tplA = TemplateCatalog.forEvent(
      eventId: eventA.id,
      format: PrintFormat.standard4x6,
      photoCount: 4,
    );
    final tplB = TemplateCatalog.forEvent(
      eventId: eventB.id,
      format: PrintFormat.standard4x6,
      photoCount: 4,
    );

    expect(tplA.eventId, eventA.id);
    expect(tplB.eventId, eventB.id);
    expect(tplA.id, isNot(tplB.id));

    await templates.saveForEvent(eventA.id, tplA);
    await templates.setActive(eventA.id, tplA.id);

    await templates.saveForEvent(eventB.id, tplB);
    await templates.setActive(eventB.id, tplB.id);

    expect(await templates.activeTemplateId(eventA.id), tplA.id);
    expect(await templates.activeTemplateId(eventB.id), tplB.id);

    expect(
      () => templates.saveForEvent(eventB.id, tplA),
      throwsA(isA<StateError>()),
    );
  });
}
