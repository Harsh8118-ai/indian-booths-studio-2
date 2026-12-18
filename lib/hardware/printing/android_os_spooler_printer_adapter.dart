import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../../domain/events/event_models.dart';
import '../../domain/printing/printer_adapter.dart';

/// Android system print dialog adapter. Completion must be verified physically.
class AndroidOsSpoolerPrinterAdapter implements PrinterAdapter {
  final StreamController<PrinterHealthSnapshot> _controller = StreamController<PrinterHealthSnapshot>.broadcast();
  PrinterHealthSnapshot _snapshot = const PrinterHealthSnapshot(status: PrinterConnectionStatus.disconnected, statusMessage: 'Android system print service is idle.');
  @override String get adapterName => 'Android System Print Service';
  @override bool get isSupportedOnCurrentBuild => !kIsWeb && Platform.isAndroid;
  @override PrinterCapabilities get capabilities => const PrinterCapabilities(supportsHardwareCompletionTelemetry: false, supportsMediaRemainingTelemetry: false, supportedFormats: <PrintFormat>[PrintFormat.standard4x6, PrintFormat.strip2x6]);
  @override PrinterHealthSnapshot get currentSnapshot => _snapshot;
  @override Stream<PrinterHealthSnapshot> get statusStream => _controller.stream;
  void _emit(PrinterConnectionStatus status, String message) { _snapshot = PrinterHealthSnapshot(status: status, statusMessage: message, printerName: adapterName); if (!_controller.isClosed) _controller.add(_snapshot); }
  @override Future<void> connect() async { if (!isSupportedOnCurrentBuild) { _emit(PrinterConnectionStatus.unconfigured, 'System printing is supported on Android only.'); throw UnsupportedError(_snapshot.statusMessage); } _emit(PrinterConnectionStatus.ready, 'Select a printer in the Android system print dialog.'); }
  @override Future<void> disconnect() async { _emit(PrinterConnectionStatus.disconnected, 'System print dialog is idle.'); }
  @override Future<PrintJobStatus> submitPrintJob(PrintJob job) async {
    if (!isSupportedOnCurrentBuild) throw UnsupportedError('Android system printing is not supported on this build.');
    final source = File(job.sourceFilePath);
    if (!await source.exists()) throw FileSystemException('Print source image does not exist', source.path);
    _emit(PrinterConnectionStatus.printing, 'Preparing print document.');
    final imageBytes = await source.readAsBytes();
    final image = pw.MemoryImage(imageBytes);
    // Preserve the actual composition orientation (e.g., 1800×1200 landscape
    // prints as 6×4", 1800×600 prints as 6×2", 600×1800 prints as 2×6").
    final imgWidth = image.width;
    final imgHeight = image.height;
    final isLandscape =
        imgWidth != null && imgHeight != null && imgWidth > imgHeight;
    final baseShort = job.format == PrintFormat.strip2x6 ? 2.0 * 72 : 4.0 * 72;
    const baseLong = 6.0 * 72;
    final width = isLandscape ? baseLong : baseShort;
    final height = isLandscape ? baseShort : baseLong;
    final document = pw.Document();
    for (var i = 0; i < job.copies; i++) { document.addPage(pw.Page(pageFormat: PdfPageFormat(width, height), margin: pw.EdgeInsets.zero, build: (_) => pw.Center(child: pw.Image(image, fit: pw.BoxFit.contain)))); }
    try {
      final submitted = await Printing.layoutPdf(name: 'Indian Booths Photo', format: PdfPageFormat(width, height), onLayout: (_) async => document.save());
      if (!submitted) { _emit(PrinterConnectionStatus.ready, 'Print dialog cancelled before submission.'); return PrintJobStatus.cancelled; }
      _emit(PrinterConnectionStatus.ready, 'Sent to Android print service. Verify the physical output; completion telemetry is unavailable.');
      return PrintJobStatus.needsVerification;
    } catch (error) { _emit(PrinterConnectionStatus.error, 'Print submission failed: $error'); rethrow; }
  }
  void dispose() { _controller.close(); }
}