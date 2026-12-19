import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:indian_booths_studio/core/storage/media_storage_service.dart';
import 'package:indian_booths_studio/data/database/studio_database.dart'
    show StudioDatabase;
import 'package:indian_booths_studio/data/events/drift_event_repository.dart';
import 'package:indian_booths_studio/data/templates/drift_template_repository.dart';
import 'package:indian_booths_studio/domain/capture/capture_models.dart';
import 'package:indian_booths_studio/domain/capture/session_lifecycle_manager.dart';
import 'package:indian_booths_studio/domain/events/event_models.dart';
import 'package:indian_booths_studio/domain/templates/template_catalog.dart';

void main() {
  late Directory tempDir;
  late StudioDatabase db;
  late MediaStorageService storage;
  late DriftEventRepository events;
  late DriftTemplateRepository templates;
  late SessionLifecycleManager sessions;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('ibs_video_lifecycle_test_');
    db = StudioDatabase(NativeDatabase.memory());
    storage = MediaStorageService(rootDirectoryOverride: tempDir.path);
    events = DriftEventRepository(database: db, storageService: storage);
    templates = DriftTemplateRepository(db);
    sessions = SessionLifecycleManager(database: db, storage: storage);
  });

  tearDown(() async {
    await db.close();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  test('persists video capture inside owning event workspace and blocks cross-event writes', () async {
    final eventA = await events.createEvent(
      name: 'Reception Video A',
      eventType: EventType.wedding,
      eventDate: DateTime.now(),
    );
    final eventB = await events.createEvent(
      name: 'Gala Video B',
      eventType: EventType.corporate,
      eventDate: DateTime.now(),
    );

    final sessionA = await sessions.createSession(
      event: eventA,
      template: null,
      sessionType: 'video',
    );

    final clipBytes = Uint8List.fromList([0, 0, 0, 24, 0x66, 0x74, 0x79, 0x70]);

    // Event B must not write a video into Event A's session, AND no orphan file may remain.
    await expectLater(
      sessions.recordVideoCapture(
        eventId: eventB.id,
        sessionId: sessionA,
        bytes: clipBytes,
      ),
      throwsA(isA<StateError>()),
    );
    final eventBDir = Directory(
      await storage.resolveEventWorkspacePath(eventB.id),
    );
    final orphanFiles = eventBDir.existsSync()
        ? eventBDir.listSync(recursive: true).whereType<File>().toList()
        : <File>[];
    expect(orphanFiles, isEmpty);

    // Valid Event A video persists and marks the session completed.
    final saved = await sessions.recordVideoCapture(
      eventId: eventA.id,
      sessionId: sessionA,
      bytes: clipBytes,
      widthPx: 1920,
      heightPx: 1080,
    );
    expect(File(saved.media.absolutePath).existsSync(), isTrue);
    final row = await db
        .customSelect(
          "SELECT state, completed_at FROM sessions WHERE id = '$sessionA'",
        )
        .getSingle();
    expect(row.read<String>('state'), 'completed');
    expect(row.readNullable<int>('completed_at'), isNotNull);
  });

  test('preserves partial video clip while marking session interrupted on lifecycle pause', () async {
    final event = await events.createEvent(
      name: 'Interrupted Video Event',
      eventType: EventType.party,
      eventDate: DateTime.now(),
    );
    final sessionId = await sessions.createSession(
      event: event,
      template: null,
      sessionType: 'video',
    );
    final saved = await sessions.recordVideoCapture(
      eventId: event.id,
      sessionId: sessionId,
      bytes: Uint8List.fromList([1, 2, 3, 4, 5]),
      finalSessionState: 'interrupted',
    );

    expect(File(saved.media.absolutePath).existsSync(), isTrue);
    final row = await db
        .customSelect(
          "SELECT state, completed_at FROM sessions WHERE id = '$sessionId'",
        )
        .getSingle();
    expect(row.read<String>('state'), 'interrupted');
    expect(row.readNullable<int>('completed_at'), isNull);

    // Calling markInterrupted again is safely idempotent.
    await sessions.markInterrupted(eventId: event.id, sessionId: sessionId);
  });

  test('rejects attaching video to photo session and deletes orphaned photo/video files on DB failure', () async {
    final event = await events.createEvent(
      name: 'Mixed Isolation Event',
      eventType: EventType.wedding,
      eventDate: DateTime.now(),
    );
    final tpl = TemplateCatalog.forEvent(eventId: event.id);
    await templates.saveForEvent(event.id, tpl);
    final photoSession = await sessions.createSession(
      event: event,
      template: tpl,
      sessionType: 'photo',
    );

    await expectLater(
      sessions.recordVideoCapture(
        eventId: event.id,
        sessionId: photoSession,
        bytes: Uint8List.fromList([9, 8, 7]),
      ),
      throwsA(isA<StateError>()),
    );

    // Wrong sequenceIndex triggers DB transaction failure -> photo file must be cleaned up.
    await expectLater(
      sessions.recordPhotoCapture(
        eventId: event.id,
        sessionId: photoSession,
        sequenceIndex: 2,
        bytes: Uint8List.fromList([1, 2, 3, 4]),
        widthPx: 1200,
        heightPx: 1800,
      ),
      throwsA(isA<StateError>()),
    );

    final sessionDir = Directory(
      '${await storage.resolveEventWorkspacePath(event.id)}/Sessions/$photoSession',
    );
    final remainingMedia = sessionDir.existsSync()
        ? sessionDir.listSync(recursive: true).whereType<File>().toList()
        : <File>[];
    expect(remainingMedia, isEmpty);
  });

  test('supports isolated interrupted video recovery, integrity checks, approval, and archiving', () async {
    final eventA = await events.createEvent(
      name: 'Video Recovery Event A',
      eventType: EventType.wedding,
      eventDate: DateTime.now(),
    );
    final eventB = await events.createEvent(
      name: 'Video Recovery Event B',
      eventType: EventType.corporate,
      eventDate: DateTime.now(),
    );

    // 1. Interrupted video session with intact clip.
    final savedSessionId = await sessions.createSession(
      event: eventA,
      template: null,
      sessionType: 'video',
    );
    final saved = await sessions.recordVideoCapture(
      eventId: eventA.id,
      sessionId: savedSessionId,
      bytes: Uint8List.fromList([0, 0, 0, 24, 0x66, 0x74, 0x79, 0x70]),
      finalSessionState: 'interrupted',
      widthPx: 1920,
      heightPx: 1080,
    );

    // 2. Interrupted video session with NO saved clip (failed before persistence).
    final emptySessionId = await sessions.createSession(
      event: eventA,
      template: null,
      sessionType: 'video',
    );
    await sessions.markInterrupted(
      eventId: eventA.id,
      sessionId: emptySessionId,
    );

    // 3. Interrupted photo session must be rejected by video recovery API.
    final tpl = TemplateCatalog.forEvent(eventId: eventA.id);
    await templates.saveForEvent(eventA.id, tpl);
    final photoSessionId = await sessions.createSession(
      event: eventA,
      template: tpl,
      sessionType: 'photo',
    );
    await sessions.markInterrupted(
      eventId: eventA.id,
      sessionId: photoSessionId,
    );

    await expectLater(
      sessions.getInterruptedVideoSession(
        eventId: eventA.id,
        sessionId: photoSessionId,
      ),
      throwsA(isA<StateError>()),
    );

    // Cross-event isolation: Event B cannot view, approve, or archive Event A's session.
    await expectLater(
      sessions.getInterruptedVideoSession(
        eventId: eventB.id,
        sessionId: savedSessionId,
      ),
      throwsA(isA<StateError>()),
    );
    await expectLater(
      sessions.markVideoSessionReviewed(
        eventId: eventB.id,
        sessionId: savedSessionId,
      ),
      throwsA(isA<StateError>()),
    );
    await expectLater(
      sessions.archiveInterruptedSession(
        eventId: eventB.id,
        sessionId: savedSessionId,
      ),
      throwsA(isA<StateError>()),
    );

    final list = await sessions.listInterruptedVideoSessions(eventA.id);
    expect(list.map((r) => r.sessionId).toSet(), {
      savedSessionId,
      emptySessionId,
    });

    final validRecord = await sessions.getInterruptedVideoSession(
      eventId: eventA.id,
      sessionId: savedSessionId,
    );
    expect(validRecord.canApprove, isTrue);
    expect(validRecord.outcome, VideoRecordingOutcome.interruptedSaved);

    final emptyRecord = await sessions.getInterruptedVideoSession(
      eventId: eventA.id,
      sessionId: emptySessionId,
    );
    expect(emptyRecord.canApprove, isFalse);
    expect(emptyRecord.hasSavedClip, isFalse);
    expect(emptyRecord.outcome, VideoRecordingOutcome.unrecoverableFailed);

    // Cannot approve an unrecoverable/clip-less video session.
    await expectLater(
      sessions.markVideoSessionReviewed(
        eventId: eventA.id,
        sessionId: emptySessionId,
      ),
      throwsA(isA<StateError>()),
    );

    // Can approve the verified interrupted video clip -> completed.
    await sessions.markVideoSessionReviewed(
      eventId: eventA.id,
      sessionId: savedSessionId,
    );
    final completedRow = await db
        .customSelect("SELECT state FROM sessions WHERE id = '$savedSessionId'")
        .getSingle();
    expect(completedRow.read<String>('state'), 'completed');

    // Archiving marks abandoned while preserving files on disk.
    await sessions.archiveInterruptedSession(
      eventId: eventA.id,
      sessionId: emptySessionId,
    );
    final archivedRow = await db
        .customSelect("SELECT state FROM sessions WHERE id = '$emptySessionId'")
        .getSingle();
    expect(archivedRow.read<String>('state'), 'abandoned');
    expect(File(saved.media.absolutePath).existsSync(), isTrue);
  });
}
