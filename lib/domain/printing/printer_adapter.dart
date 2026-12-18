import '../events/event_models.dart';

enum PrinterConnectionStatus {
  unconfigured,
  disconnected,
  connecting,
  ready,
  printing,
  error,
}

enum PrintJobStatus {
  awaitingApproval('Awaiting Approval'),
  pending('Pending'),
  processing('Processing'),
  printing('Printing'),
  needsVerification('Needs Verification'),
  completed('Completed'),
  failed('Failed'),
  cancelled('Cancelled');

  const PrintJobStatus(this.label);
  final String label;
}

class PrinterCapabilities {
  const PrinterCapabilities({
    required this.supportsHardwareCompletionTelemetry,
    required this.supportsMediaRemainingTelemetry,
    required this.supportedFormats,
  });

  final bool supportsHardwareCompletionTelemetry;
  final bool supportsMediaRemainingTelemetry;
  final List<PrintFormat> supportedFormats;
}

class PrinterHealthSnapshot {
  const PrinterHealthSnapshot({
    required this.status,
    required this.statusMessage,
    this.printerName,
  });

  final PrinterConnectionStatus status;
  final String statusMessage;
  final String? printerName;
}

class PrintJob {
  const PrintJob({
    required this.id,
    required this.eventId,
    required this.sessionId,
    required this.idempotencyKey,
    required this.sourceFilePath,
    required this.format,
    required this.copies,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    this.retryCount = 0,
    this.statusDetail,
    this.errorMessage,
    this.isReprint = false,
  });

  final String id;
  final String eventId;
  final String sessionId;
  final String idempotencyKey;
  final String sourceFilePath;
  final PrintFormat format;
  final int copies;
  final PrintJobStatus status;
  final DateTime createdAt;
  final DateTime updatedAt;
  final int retryCount;
  final String? statusDetail;
  final String? errorMessage;
  final bool isReprint;
}

/// Hardware-agnostic printing adapter.
abstract interface class PrinterAdapter {
  String get adapterName;
  bool get isSupportedOnCurrentBuild;
  PrinterCapabilities get capabilities;
  PrinterHealthSnapshot get currentSnapshot;
  Stream<PrinterHealthSnapshot> get statusStream;

  Future<void> connect();
  Future<void> disconnect();
  Future<PrintJobStatus> submitPrintJob(PrintJob job);
}
