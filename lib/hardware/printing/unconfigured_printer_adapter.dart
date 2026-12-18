import 'dart:async';

import '../../domain/events/event_models.dart';
import '../../domain/printing/printer_adapter.dart';

/// Honest placeholder printer adapter for Assignment 1 architecture shell.
///
/// Never simulates successful printing; explicitly surfaces pending Phase 1B
/// printer integration status.
class UnconfiguredPrinterAdapter implements PrinterAdapter {
  final StreamController<PrinterHealthSnapshot> _controller =
      StreamController<PrinterHealthSnapshot>.broadcast();

  PrinterHealthSnapshot _snapshot = const PrinterHealthSnapshot(
    status: PrinterConnectionStatus.unconfigured,
    statusMessage:
        'No printer adapter configured (Phase 1B printing integration pending).',
  );

  @override
  String get adapterName => 'Unconfigured Printer Adapter';

  @override
  bool get isSupportedOnCurrentBuild => false;

  @override
  PrinterCapabilities get capabilities => const PrinterCapabilities(
        supportsHardwareCompletionTelemetry: false,
        supportsMediaRemainingTelemetry: false,
        supportedFormats: <PrintFormat>[
          PrintFormat.standard4x6,
          PrintFormat.strip2x6,
        ],
      );

  @override
  PrinterHealthSnapshot get currentSnapshot => _snapshot;

  @override
  Stream<PrinterHealthSnapshot> get statusStream => _controller.stream;

  @override
  Future<void> connect() async {
    _snapshot = const PrinterHealthSnapshot(
      status: PrinterConnectionStatus.error,
      statusMessage: 'Printer integration is pending Phase 1B.',
    );
    _controller.add(_snapshot);
    throw UnsupportedError(
      'Printer connection is disabled until Phase 1B Printing Engine integration.',
    );
  }

  @override
  Future<void> disconnect() async {}

  @override
  Future<PrintJobStatus> submitPrintJob(PrintJob job) async {
    throw UnsupportedError(
      'Print job submission is disabled until Phase 1B Printing Engine integration.',
    );
  }

  void dispose() {
    _controller.close();
  }
}
