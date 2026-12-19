import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:indian_booths_studio/core/storage/media_storage_service.dart';
import 'package:indian_booths_studio/data/database/studio_database.dart'
    show StudioDatabase;
import 'package:indian_booths_studio/data/events/drift_event_repository.dart';
import 'package:indian_booths_studio/data/templates/drift_template_repository.dart';
import 'package:indian_booths_studio/domain/capture/session_lifecycle_manager.dart';
import 'package:indian_booths_studio/domain/events/event_models.dart';
import 'package:indian_booths_studio/domain/printing/print_queue_manager.dart';
import 'package:indian_booths_studio/domain/printing/printer_adapter.dart';
import 'package:indian_booths_studio/domain/templates/template_catalog.dart';

class _NoOpPrinterAdapter implements PrinterAdapter {
  final _controller = StreamController<PrinterHealthSnapshot>.broadcast();
  @override
  String get adapterName => 'Test Printer';
  @override
  bool get isSupportedOnCurrentBuild => true;
  @override
  PrinterCapabilities get capabilities => const PrinterCapabilities(
        supportsHardwareCompletionTelemetry: false,
        supportsMediaRemainingTelemetry: false,
        supportedFormats: [PrintFormat.standard4x6],
      );
  @override
  PrinterHealthSnapshot get currentSnapshot => const PrinterHealthSnapshot(
        status: PrinterConnectionStatus.ready,
        statusMessage: 'Ready',
      );
  @override
  Stream<PrinterHealthSnapshot> get statusStream => _controller.stream;
  @override
  Future<void> connect() async {}
  @override
  Future<void> disconnect() async {}
  @override
  Future<PrintJobStatus> submitPrintJob(PrintJob job) async =>
      PrintJobStatus.needsVerification;
  void dispose() => _controller.close();
}

void main() {
  late Directory tempDir;
  late StudioDatabase db;
  late MediaStorageService storage;
  late DriftEventRepository events;
  late DriftTemplateRepository templates;
  late SessionLifecycleManager sessions;
  late _NoOpPrinterAdapter adapter;
  late PrintQueueManager printQueue;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('ibs_isolation_test_');
    db = StudioDatabase(NativeDatabase.memory());
    storage = MediaStorageService(rootDirectoryOverride: tempDir.path);
    events = DriftEventRepository(database: db, storageService: storage);
    templates = DriftTemplateRepository(db);
    sessions = SessionLifecycleManager(database: db, storage: storage);
    adapter = _NoOpPrinterAdapter();
    printQueue = PrintQueueManager(database: db, storage: storage, adapter: adapter);
  });

  tearDown(() async {
    adapter.dispose();
    await db.close();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  test('SessionLifecycleManager enforces cross-event isolation and atomic retakes', () async {
    final eventA = await events.createEvent(
      name: 'Wedding A',
      eventType: EventType.wedding,
      eventDate: DateTime.now(),
    );
    final eventB = await events.createEvent(
      name: 'Corporate B',
      eventType: EventType.corporate,
      eventDate: DateTime.now(),
    );
    final tplA = TemplateCatalog.forEvent(eventId: eventA.id);
    await templates.saveForEvent(eventA.id, tplA);
    await templates.setActive(eventA.id, tplA.id);

    // Event B must NOT be allowed to create a session using Event A's template.
    await expectLater(
      sessions.createSession(event: eventB, template: tplA),
      throwsA(isA<StateError>()),
    );

    final sessionA = await sessions.createSession(event: eventA, template: tplA);
    final first = await sessions.recordPhotoCapture(
      eventId: eventA.id,
      sessionId: sessionA,
      sequenceIndex: 0,
      bytes: Uint8List.fromList([1, 2, 3, 4]),
      widthPx: 1200,
      heightPx: 1800,
    );

    // Event B must NOT be allowed to record or retake inside Event A's session.
    await expectLater(
      sessions.recordPhotoCapture(
        eventId: eventB.id,
        sessionId: sessionA,
        sequenceIndex: 0,
        bytes: Uint8List.fromList([9, 9, 9]),
        widthPx: 1200,
        heightPx: 1800,
        replacingCaptureId: first.captureId,
      ),
      throwsA(isA<StateError>()),
    );

    // Valid retake replaces capture atomically within Event A.
    final retake = await sessions.recordPhotoCapture(
      eventId: eventA.id,
      sessionId: sessionA,
      sequenceIndex: 0,
      bytes: Uint8List.fromList([5, 6, 7, 8]),
      widthPx: 1200,
      heightPx: 1800,
      replacingCaptureId: first.captureId,
    );
    expect(retake.captureId, isNot(first.captureId));

    // Print queue must reject Event B referencing Event A's session/file.
    await expectLater(
      printQueue.enqueue(
        eventId: eventB.id,
        sessionId: sessionA,
        relativeFilePath: first.media.relativePath,
        format: PrintFormat.standard4x6,
        copies: 1,
        approvalMode: PrintApprovalMode.guest,
      ),
      throwsA(isA<StateError>()),
    );
  });

  test('storage health reports unverified capacity instead of fake 10 GB fallback', () async {
    final report = await storage.checkStorageHealth();
    expect(report.isCapacityVerified, isFalse);
    expect(report.availableBytes, isNull);
    expect(report.isLowStorageWarning, isFalse);
    expect(report.isCriticalBlock, isFalse);
  });
}
