import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:indian_booths_studio/data/database/studio_database.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as raw_sqlite;

void main() {
  test('initializes file-backed SQLite in WAL mode with foreign keys enabled',
      () async {
    final tempDir = await Directory.systemTemp.createTemp('ibs_db_wal_');
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    final dbFile = File(p.join(tempDir.path, 'studio.sqlite'));
    final db = StudioDatabase(NativeDatabase(dbFile));

    expect(await db.currentJournalMode(), 'wal');

    final fkResult = await db.customSelect('PRAGMA foreign_keys;').getSingle();
    expect(fkResult.data.values.first, 1);

    await db.close();
  });

  test('enforces foreign key cascade and set-null relationships', () async {
    final db = StudioDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    final now = DateTime.now().toUtc();
    await db.into(db.events).insert(
          EventsCompanion.insert(
            id: 'evt_fk',
            name: 'FK Event',
            eventType: 'wedding',
            eventDate: now,
            workspaceDir: 'Events/evt_fk',
            status: 'active',
            createdAt: now,
            updatedAt: now,
          ),
        );
    await db.into(db.templates).insert(
          TemplatesCompanion.insert(
            id: 'tpl_1',
            eventId: const Value('evt_fk'),
            name: 'Classic 4x6',
            sourceType: 'builtin',
            printFormat: 'standard4x6',
            canvasWidthPx: 1200,
            canvasHeightPx: 1800,
            slotsJson: '[]',
            createdAt: now,
            updatedAt: now,
          ),
        );
    await db.into(db.sessions).insert(
          SessionsCompanion.insert(
            id: 'sess_fk',
            eventId: 'evt_fk',
            templateId: const Value('tpl_1'),
            sessionType: 'photo',
            targetShotCount: 4,
            state: 'completed',
            startedAt: now,
            updatedAt: now,
          ),
        );
    await db.into(db.captures).insert(
          CapturesCompanion.insert(
            id: 'cap_1',
            sessionId: 'sess_fk',
            eventId: 'evt_fk',
            sequenceIndex: 0,
            mediaType: 'photo',
            originalPath: 'Sessions/sess_fk/Original/shot_0.jpg',
            widthPx: 1200,
            heightPx: 1800,
            byteSize: 1024,
            createdAt: now,
            updatedAt: now,
          ),
        );

    // Deleting template sets session.templateId -> null instead of deleting session.
    await (db.delete(db.templates)..where((t) => t.id.equals('tpl_1'))).go();
    final sessionAfterTplDelete = await (db.select(db.sessions)
          ..where((s) => s.id.equals('sess_fk')))
        .getSingle();
    expect(sessionAfterTplDelete.templateId, isNull);

    // Deleting event cascades to sessions and captures.
    await (db.delete(db.events)..where((e) => e.id.equals('evt_fk'))).go();
    expect(await db.select(db.sessions).get(), isEmpty);
    expect(await db.select(db.captures).get(), isEmpty);
  });

  test('recovers interrupted sessions and in-flight print jobs safely',
      () async {
    final db = StudioDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    final now = DateTime.now().toUtc();
    await db.into(db.events).insert(
          EventsCompanion.insert(
            id: 'evt_rec',
            name: 'Recovery Event',
            eventType: 'party',
            eventDate: now,
            workspaceDir: 'Events/evt_rec',
            status: 'active',
            createdAt: now,
            updatedAt: now,
          ),
        );
    await db.into(db.sessions).insert(
          SessionsCompanion.insert(
            id: 'sess_capturing',
            eventId: 'evt_rec',
            sessionType: 'photo',
            targetShotCount: 4,
            state: 'capturing',
            startedAt: now,
            updatedAt: now,
          ),
        );
    await db.into(db.printJobs).insert(
          PrintJobsCompanion.insert(
            id: 'pj_printing',
            eventId: 'evt_rec',
            sessionId: 'sess_capturing',
            idempotencyKey: 'idem_1',
            sourceFilePath: 'Sessions/sess_capturing/Final/out.jpg',
            printFormat: 'standard4x6',
            status: 'printing',
            createdAt: now,
            updatedAt: now,
          ),
        );
    await db.into(db.printJobs).insert(
          PrintJobsCompanion.insert(
            id: 'pj_processing',
            eventId: 'evt_rec',
            sessionId: 'sess_capturing',
            idempotencyKey: 'idem_2',
            sourceFilePath: 'Sessions/sess_capturing/Final/out2.jpg',
            printFormat: 'standard4x6',
            status: 'processing',
            createdAt: now,
            updatedAt: now,
          ),
        );

    final report = await db.recoverInterruptedWork();
    expect(report.interruptedSessionIds, ['sess_capturing']);
    expect(report.verificationPrintJobIds, ['pj_printing']);
    expect(report.requeuedPrintJobIds, ['pj_processing']);

    final recoveredSession = await (db.select(db.sessions)
          ..where((s) => s.id.equals('sess_capturing')))
        .getSingle();
    expect(recoveredSession.state, 'interrupted');
    expect(recoveredSession.recoveredFromCrash, isTrue);

    final printingJob = await (db.select(db.printJobs)
          ..where((j) => j.id.equals('pj_printing')))
        .getSingle();
    expect(printingJob.status, 'needsVerification');

    final processingJob = await (db.select(db.printJobs)
          ..where((j) => j.id.equals('pj_processing')))
        .getSingle();
    expect(processingJob.status, 'pending');
  });

  test('migrates v1 SQLite database to v2 preserving existing rows', () async {
    final tempDir = await Directory.systemTemp.createTemp('ibs_db_migrate_');
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    final dbPath = p.join(tempDir.path, 'v1.sqlite');
    final raw = raw_sqlite.sqlite3.open(dbPath);
    raw.execute('''
      PRAGMA user_version = 1;
      CREATE TABLE events (
        id TEXT NOT NULL PRIMARY KEY,
        name TEXT NOT NULL,
        event_type TEXT NOT NULL,
        event_date INTEGER NOT NULL,
        workspace_dir TEXT NOT NULL UNIQUE,
        status TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      );
      CREATE TABLE event_settings (
        event_id TEXT NOT NULL PRIMARY KEY REFERENCES events(id) ON DELETE CASCADE,
        experience_mode TEXT NOT NULL,
        photos_per_session INTEGER NOT NULL DEFAULT 4,
        countdown_seconds INTEGER NOT NULL DEFAULT 3,
        inter_shot_delay_seconds INTEGER NOT NULL DEFAULT 2,
        allow_retakes INTEGER NOT NULL DEFAULT 1,
        max_retakes INTEGER NOT NULL DEFAULT 2,
        video_duration_seconds INTEGER NOT NULL DEFAULT 15,
        print_format TEXT NOT NULL DEFAULT 'standard4x6',
        default_print_copies INTEGER NOT NULL DEFAULT 1,
        print_approval_mode TEXT NOT NULL DEFAULT 'guest',
        slideshow_enabled INTEGER NOT NULL DEFAULT 1,
        slideshow_interval_seconds INTEGER NOT NULL DEFAULT 5,
        qr_sharing_enabled INTEGER NOT NULL DEFAULT 1,
        qr_expiry_minutes INTEGER NOT NULL DEFAULT 120,
        updated_at INTEGER NOT NULL
      );
      CREATE TABLE templates (
        id TEXT NOT NULL PRIMARY KEY,
        event_id TEXT NULL REFERENCES events(id) ON DELETE CASCADE,
        name TEXT NOT NULL,
        source_type TEXT NOT NULL,
        print_format TEXT NOT NULL,
        canvas_width_px INTEGER NOT NULL,
        canvas_height_px INTEGER NOT NULL,
        dpi INTEGER NOT NULL DEFAULT 300,
        slots_json TEXT NOT NULL,
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      );
      CREATE TABLE template_assets (
        id TEXT NOT NULL PRIMARY KEY,
        template_id TEXT NOT NULL REFERENCES templates(id) ON DELETE CASCADE,
        asset_role TEXT NOT NULL,
        relative_path TEXT NOT NULL,
        mime_type TEXT NOT NULL,
        width_px INTEGER NOT NULL,
        height_px INTEGER NOT NULL,
        byte_size INTEGER NOT NULL,
        checksum_sha256 TEXT NOT NULL,
        created_at INTEGER NOT NULL
      );
      CREATE TABLE sessions (
        id TEXT NOT NULL PRIMARY KEY,
        event_id TEXT NOT NULL REFERENCES events(id) ON DELETE CASCADE,
        template_id TEXT NULL REFERENCES templates(id) ON DELETE SET NULL,
        session_type TEXT NOT NULL,
        target_shot_count INTEGER NOT NULL,
        state TEXT NOT NULL,
        final_composition_path TEXT NULL,
        preview_composition_path TEXT NULL,
        approved_for_slideshow INTEGER NOT NULL DEFAULT 0,
        started_at INTEGER NOT NULL,
        completed_at INTEGER NULL,
        updated_at INTEGER NOT NULL,
        recovered_from_crash INTEGER NOT NULL DEFAULT 0
      );
      CREATE TABLE captures (
        id TEXT NOT NULL PRIMARY KEY,
        session_id TEXT NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
        event_id TEXT NOT NULL REFERENCES events(id) ON DELETE CASCADE,
        sequence_index INTEGER NOT NULL,
        media_type TEXT NOT NULL,
        original_path TEXT NOT NULL,
        edited_path TEXT NULL,
        edit_recipe_json TEXT NULL,
        is_selected INTEGER NOT NULL DEFAULT 1,
        is_retaken INTEGER NOT NULL DEFAULT 0,
        width_px INTEGER NOT NULL,
        height_px INTEGER NOT NULL,
        byte_size INTEGER NOT NULL,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      );
      CREATE TABLE printer_settings (
        id TEXT NOT NULL PRIMARY KEY,
        display_name TEXT NOT NULL,
        adapter_type TEXT NOT NULL,
        hardware_identifier TEXT NOT NULL,
        paper_size TEXT NOT NULL DEFAULT '4x6',
        cut_mode TEXT NOT NULL DEFAULT 'standard',
        color_profile TEXT NULL,
        is_default INTEGER NOT NULL DEFAULT 0,
        last_connected_at INTEGER NULL,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      );
      CREATE TABLE print_jobs (
        id TEXT NOT NULL PRIMARY KEY,
        event_id TEXT NOT NULL REFERENCES events(id) ON DELETE CASCADE,
        session_id TEXT NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
        printer_id TEXT NULL REFERENCES printer_settings(id) ON DELETE SET NULL,
        idempotency_key TEXT NOT NULL UNIQUE,
        source_file_path TEXT NOT NULL,
        print_format TEXT NOT NULL,
        copies INTEGER NOT NULL DEFAULT 1,
        status TEXT NOT NULL,
        status_detail TEXT NULL,
        retry_count INTEGER NOT NULL DEFAULT 0,
        error_message TEXT NULL,
        is_reprint INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        completed_at INTEGER NULL
      );
      CREATE TABLE sharing_records (
        id TEXT NOT NULL PRIMARY KEY,
        event_id TEXT NOT NULL REFERENCES events(id) ON DELETE CASCADE,
        session_id TEXT NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
        token TEXT NOT NULL UNIQUE,
        target_file_path TEXT NOT NULL,
        share_channel TEXT NOT NULL,
        download_count INTEGER NOT NULL DEFAULT 0,
        expires_at INTEGER NOT NULL,
        revoked INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      );
      CREATE TABLE application_settings (
        key TEXT NOT NULL PRIMARY KEY,
        value_json TEXT NOT NULL,
        updated_at INTEGER NOT NULL
      );
      INSERT INTO events VALUES ('evt_v1', 'Legacy V1 Event', 'corporate', 1766000000, 'Events/evt_v1', 'active', 1766000000, 1766000000);
      INSERT INTO sessions VALUES ('sess_v1', 'evt_v1', NULL, 'photo', 4, 'completed', NULL, NULL, 0, 1766000000, NULL, 1766000000, 0);
      INSERT INTO captures VALUES ('cap_v1', 'sess_v1', 'evt_v1', 0, 'photo', 'Sessions/sess_v1/Original/1.jpg', NULL, NULL, 1, 0, 1200, 1800, 4096, 1766000000, 1766000000);
    ''');
    raw.close();

    final upgradedDb = StudioDatabase(NativeDatabase(File(dbPath)));
    addTearDown(upgradedDb.close);

    final events = await upgradedDb.select(upgradedDb.events).get();
    expect(events.length, 1);
    expect(events.first.name, 'Legacy V1 Event');
    expect(events.first.notes, isNull);

    final captures = await upgradedDb.select(upgradedDb.captures).get();
    expect(captures.length, 1);
    expect(captures.first.checksumSha256, isNull);

    final versionRow =
        await upgradedDb.customSelect('PRAGMA user_version;').getSingle();
    expect(versionRow.data.values.first, 2);
  });
}
