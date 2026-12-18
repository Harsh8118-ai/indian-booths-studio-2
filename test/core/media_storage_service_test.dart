import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:indian_booths_studio/core/storage/media_storage_service.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tempRoot;
  late MediaStorageService storage;

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('ibs_storage_test_');
    storage = MediaStorageService(rootDirectoryOverride: tempRoot.path);
  });

  tearDown(() async {
    if (await tempRoot.exists()) {
      await tempRoot.delete(recursive: true);
    }
  });

  test('creates exact structured event and session directory tree', () async {
    await storage.ensureSessionDirectories('evt_01', 'sess_01');

    final eventBase = p.join(
      tempRoot.path,
      'IndianBoothsStudio',
      'Events',
      'evt_01',
    );
    expect(await Directory(p.join(eventBase, 'Templates')).exists(), isTrue);
    expect(await Directory(p.join(eventBase, 'Exports')).exists(), isTrue);
    expect(await Directory(p.join(eventBase, 'Metadata')).exists(), isTrue);
    expect(
      await Directory(
        p.join(eventBase, 'Sessions', 'sess_01', 'Original'),
      ).exists(),
      isTrue,
    );
    expect(
      await Directory(
        p.join(eventBase, 'Sessions', 'sess_01', 'Edited'),
      ).exists(),
      isTrue,
    );
    expect(
      await Directory(
        p.join(eventBase, 'Sessions', 'sess_01', 'Final'),
      ).exists(),
      isTrue,
    );
    expect(
      await Directory(
        p.join(eventBase, 'Sessions', 'sess_01', 'Videos'),
      ).exists(),
      isTrue,
    );
  });

  test('writes atomically, verifies SHA-256 integrity, and prevents overwrite',
      () async {
    final name = storage.generateUniqueFilename(
      prefix: 'shot_1',
      extension: 'jpg',
    );
    final payload = Uint8List.fromList(<int>[10, 20, 30, 40, 50]);

    final stored = await storage.writeSessionMediaAtomically(
      eventId: 'evt_a',
      sessionId: 'sess_1',
      folder: SessionMediaFolder.original,
      fileName: name,
      bytes: payload,
    );

    expect(stored.byteSize, payload.length);
    expect(
      await storage.verifyFileIntegrity(
        eventId: 'evt_a',
        relativePath: stored.relativePath,
        expectedSha256: stored.sha256Checksum,
        expectedByteSize: stored.byteSize,
      ),
      isTrue,
    );

    // Refuses accidental overwrite of existing filename.
    await expectLater(
      () => storage.writeSessionMediaAtomically(
        eventId: 'evt_a',
        sessionId: 'sess_1',
        folder: SessionMediaFolder.original,
        fileName: name,
        bytes: payload,
      ),
      throwsA(isA<MediaStorageException>()),
    );

    // Rejects empty byte writes.
    await expectLater(
      () => storage.writeSessionMediaAtomically(
        eventId: 'evt_a',
        sessionId: 'sess_1',
        folder: SessionMediaFolder.original,
        fileName: 'empty.jpg',
        bytes: Uint8List(0),
      ),
      throwsA(isA<MediaStorageException>()),
    );
  });

  test('enforces strict event isolation and blocks traversal', () async {
    final storedA = await storage.writeSessionMediaAtomically(
      eventId: 'evt_a',
      sessionId: 'sess_1',
      folder: SessionMediaFolder.finalOutput,
      fileName: 'final_1.jpg',
      bytes: Uint8List.fromList(<int>[1, 2, 3]),
    );

    await storage.ensureEventWorkspace('evt_b');

    // Event B cannot escape its workspace to read Event A's file.
    await expectLater(
      () => storage.readScopedMediaBytes(
        eventId: 'evt_b',
        relativePath: p.join('..', 'evt_a', storedA.relativePath),
      ),
      throwsA(isA<EventIsolationException>()),
    );

    // Invalid event IDs with path separators are blocked.
    await expectLater(
      () => storage.ensureEventWorkspace('../escape'),
      throwsA(isA<EventIsolationException>()),
    );
  });

  test('calculates storage usage, deletes files, and cleans stale .tmp files',
      () async {
    final stored = await storage.writeSessionMediaAtomically(
      eventId: 'evt_calc',
      sessionId: 'sess_1',
      folder: SessionMediaFolder.edited,
      fileName: 'edited_1.jpg',
      bytes: Uint8List.fromList(List<int>.filled(256, 7)),
    );

    // Simulate an interrupted write leaving an orphaned .tmp file.
    final orphanTmp = File('${stored.absolutePath}.tmp');
    await orphanTmp.writeAsBytes(<int>[9, 9, 9]);

    final cleaned = await storage.recoverStaleTempFiles(eventId: 'evt_calc');
    expect(cleaned, 1);
    expect(await orphanTmp.exists(), isFalse);
    expect(await File(stored.absolutePath).exists(), isTrue);

    expect(await storage.calculateEventStorageBytes('evt_calc'), 256);

    final deleted = await storage.deleteMediaFile(
      eventId: 'evt_calc',
      relativePath: stored.relativePath,
    );
    expect(deleted, isTrue);
    expect(await storage.calculateEventStorageBytes('evt_calc'), 0);
  });
}
