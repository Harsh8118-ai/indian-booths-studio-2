import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:indian_booths_studio/core/storage/media_storage_service.dart';
import 'package:indian_booths_studio/data/database/studio_database.dart'
    show StudioDatabase;
import 'package:indian_booths_studio/data/events/drift_event_repository.dart';
import 'package:indian_booths_studio/domain/events/event_models.dart';
import 'package:indian_booths_studio/domain/printing/print_queue_manager.dart';
import 'package:indian_booths_studio/domain/printing/printer_adapter.dart';

class _FakePrinterAdapter implements PrinterAdapter {
  int submittedCount = 0;
  final _controller = StreamController<PrinterHealthSnapshot>.broadcast();

  @override
  String get adapterName => 'Test Adapter';

  @override
  PrinterCapabilities get capabilities => const PrinterCapabilities(
        supportsHardwareCompletionTelemetry: true,
        supportsMediaRemainingTelemetry: false,
        supportedFormats: [PrintFormat.standard4x6, PrintFormat.strip2x6],
      );

  @override
  Future<void> connect() async {}

  @override
  PrinterHealthSnapshot get currentSnapshot => const PrinterHealthSnapshot(
        status: PrinterConnectionStatus.ready,
        statusMessage: 'Ready',
      );

  @override
  Future<void> disconnect() async {}

  @override
  bool get isSupportedOnCurrentBuild => true;

  @override
  Stream<PrinterHealthSnapshot> get statusStream => _controller.stream;

  @override
  Future<PrintJobStatus> submitPrintJob(PrintJob job) async {
    submittedCount++;
    return PrintJobStatus.needsVerification;
  }

  void dispose() => _controller.close();
}

void main() {
  late Directory tempDir;
  late StudioDatabase db;
  late MediaStorageService storage;
  late _FakePrinterAdapter adapter;
  late PrintQueueManager queue;
  late String eventId;
  late String sessionId;
  late String relativePhotoPath;

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('ibs_print_queue_test_');
    db = StudioDatabase(NativeDatabase.memory());
    storage = MediaStorageService(rootDirectoryOverride: tempDir.path);
    adapter = _FakePrinterAdapter();
    queue = PrintQueueManager(database: db, storage: storage, adapter: adapter);

    final eventRepo = DriftEventRepository(database: db, storageService: storage);
    final event = await eventRepo.createEvent(
      name: 'Print Test Event',
      eventType: EventType.wedding,
      eventDate: DateTime.now(),
    );
    eventId = event.id;
    sessionId = 'session-1';
    final nowSec = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
    await db.customStatement(
      'INSERT INTO sessions (id, event_id, session_type, target_shot_count, state, approved_for_slideshow, started_at, updated_at, recovered_from_crash) '
      'VALUES (?, ?, ?, ?, ?, 0, ?, ?, 0)',
      [sessionId, eventId, 'standard', 4, 'reviewing', nowSec, nowSec],
    );
    final stored = await storage.writeSessionMediaAtomically(
      eventId: eventId,
      sessionId: sessionId,
      folder: SessionMediaFolder.finalOutput,
      fileName: 'composition.jpg',
      bytes: Uint8List.fromList([1, 2, 3, 4]),
    );
    relativePhotoPath = stored.relativePath;
  });

  tearDown(() async {
    adapter.dispose();
    await db.close();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  test('operator approval mode starts awaitingApproval; guest approval starts pending', () async {
    final operatorJob = await queue.enqueue(
      eventId: eventId,
      sessionId: sessionId,
      relativeFilePath: relativePhotoPath,
      format: PrintFormat.standard4x6,
      copies: 1,
      approvalMode: PrintApprovalMode.operator,
    );
    expect(operatorJob.status, PrintJobStatus.awaitingApproval);

    final guestJob = await queue.enqueue(
      eventId: eventId,
      sessionId: sessionId,
      relativeFilePath: relativePhotoPath,
      format: PrintFormat.standard4x6,
      copies: 2,
      approvalMode: PrintApprovalMode.guest,
    );
    expect(guestJob.status, PrintJobStatus.pending);
  });

  test('idempotent enqueue returns existing job and stores Unix-second timestamps', () async {
    final first = await queue.enqueue(
      eventId: eventId,
      sessionId: sessionId,
      relativeFilePath: relativePhotoPath,
      format: PrintFormat.standard4x6,
      copies: 1,
      approvalMode: PrintApprovalMode.guest,
    );
    final second = await queue.enqueue(
      eventId: eventId,
      sessionId: sessionId,
      relativeFilePath: relativePhotoPath,
      format: PrintFormat.standard4x6,
      copies: 1,
      approvalMode: PrintApprovalMode.guest,
    );
    expect(second.id, first.id);
    expect(first.createdAt.year, DateTime.now().toUtc().year);
  });

  test('approve and processJob submits targeted job once', () async {
    final job = await queue.enqueue(
      eventId: eventId,
      sessionId: sessionId,
      relativeFilePath: relativePhotoPath,
      format: PrintFormat.standard4x6,
      copies: 1,
      approvalMode: PrintApprovalMode.operator,
    );
    final approved = await queue.approve(job.id, eventId: eventId);
    expect(approved.status, PrintJobStatus.pending);

    final processed = await queue.processJob(job.id, eventId: eventId);
    expect(processed?.status, PrintJobStatus.needsVerification);
    expect(adapter.submittedCount, 1);

    final duplicate = await queue.processJob(job.id, eventId: eventId);
    expect(duplicate, isNull);
    expect(adapter.submittedCount, 1);
  });
}
