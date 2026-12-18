import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';
import '../../core/storage/media_storage_service.dart';
import '../../data/database/studio_database.dart' show StudioDatabase;
import '../events/event_models.dart';
import 'printer_adapter.dart';

class PrintQueueManager {
  PrintQueueManager({required this._database, required this._storage, required this._adapter, Uuid? uuid}) : _uuid = uuid ?? const Uuid();
  static const int maxManualRetries = 3;
  final StudioDatabase _database;
  final MediaStorageService _storage;
  final PrinterAdapter _adapter;
  final Uuid _uuid;

  Future<List<PrintJob>> jobsForEvent(String eventId) async {
    final rows = await _database.customSelect('SELECT * FROM print_jobs WHERE event_id = ? ORDER BY created_at DESC', variables: [Variable.withString(eventId)]).get();
    return rows.map(_fromRow).toList(growable: false);
  }

  Future<PrintJob> enqueue({required String eventId, required String sessionId, required String relativeFilePath, required PrintFormat format, required int copies, required PrintApprovalMode approvalMode}) async {
    _validateCopies(copies);
    await _validateSource(eventId, sessionId, relativeFilePath);
    final digest = sha256.convert(utf8.encode('$relativeFilePath|${format.name}|$copies')).toString();
    final key = '$eventId:$sessionId:$digest';
    final existing = await _findByKey(key);
    if (existing != null) return existing;
    final now = DateTime.now().toUtc();
    final job = PrintJob(id: _uuid.v4(), eventId: eventId, sessionId: sessionId, idempotencyKey: key, sourceFilePath: relativeFilePath, format: format, copies: copies, status: approvalMode == PrintApprovalMode.operator ? PrintJobStatus.awaitingApproval : PrintJobStatus.pending, createdAt: now, updatedAt: now);
    try { await _insert(job); return job; } on Exception { final raced = await _findByKey(key); if (raced != null) return raced; rethrow; }
  }

  Future<PrintJob> createReprint(String originalJobId, {int? copies}) async {
    final original = await _getJob(originalJobId);
    if (![PrintJobStatus.completed, PrintJobStatus.needsVerification, PrintJobStatus.failed].contains(original.status)) throw StateError('Only completed, failed, or verification-required jobs can be reprinted.');
    final count = copies ?? original.copies; _validateCopies(count);
    await _validateSource(original.eventId, original.sessionId, original.sourceFilePath);
    final now = DateTime.now().toUtc();
    final job = PrintJob(id: _uuid.v4(), eventId: original.eventId, sessionId: original.sessionId, idempotencyKey: 'reprint:${_uuid.v4()}', sourceFilePath: original.sourceFilePath, format: original.format, copies: count, status: PrintJobStatus.pending, createdAt: now, updatedAt: now, isReprint: true);
    await _insert(job); return job;
  }

  Future<PrintJob> approve(String id, {required String eventId}) async { await _transition(id, eventId: eventId, from: [PrintJobStatus.awaitingApproval], to: PrintJobStatus.pending, detail: 'Approved by operator.'); return _getJob(id, eventId: eventId); }
  Future<PrintJob> cancel(String id, {required String eventId}) async { await _transition(id, eventId: eventId, from: [PrintJobStatus.awaitingApproval, PrintJobStatus.pending, PrintJobStatus.failed], to: PrintJobStatus.cancelled, detail: 'Cancelled by operator.'); return _getJob(id, eventId: eventId); }
  Future<PrintJob> retry(String id, {required String eventId}) async {
    final job = await _getJob(id, eventId: eventId);
    if (job.status != PrintJobStatus.failed) throw StateError('Only failed jobs can be retried.');
    if (job.retryCount >= maxManualRetries) throw StateError('Retry limit reached. Create a reprint after checking the printer.');
    await _transition(id, eventId: eventId, from: [PrintJobStatus.failed], to: PrintJobStatus.pending, detail: 'Manually queued for retry (${job.retryCount + 1}/$maxManualRetries).', incrementRetry: true, clearError: true);
    return _getJob(id, eventId: eventId);
  }

  Future<PrintJob?> processNext({String? eventId}) async {
    final job = await _claimNext(eventId: eventId);
    if (job == null) return null;
    return _submitClaimed(job);
  }
  Future<PrintJob?> processJob(String id, {required String eventId}) async {
    final job = await _database.transaction<PrintJob?>(() async {
      final changed = await _database.customUpdate('UPDATE print_jobs SET status = ?, status_detail = ?, updated_at = ? WHERE id = ? AND event_id = ? AND status = ?', variables: [Variable.withString(PrintJobStatus.processing.name), Variable.withString('Claimed by print worker.'), Variable.withInt(_now()), Variable.withString(id), Variable.withString(eventId), Variable.withString(PrintJobStatus.pending.name)], updates: {_database.printJobs});
      if (changed != 1) return null;
      return _getJob(id, eventId: eventId);
    });
    if (job == null) return null;
    return _submitClaimed(job);
  }
  Future<PrintJob?> _claimNext({String? eventId}) => _database.transaction<PrintJob?>(() async {
    final whereEvent = eventId == null ? '' : ' AND event_id = ?';
    final vars = <Variable>[Variable.withString(PrintJobStatus.pending.name), if (eventId != null) Variable.withString(eventId)];
    final rows = await _database.customSelect('SELECT id, event_id FROM print_jobs WHERE status = ?$whereEvent ORDER BY created_at ASC LIMIT 1', variables: vars).get();
    if (rows.isEmpty) return null;
    final id = rows.first.read<String>('id'); final owner = rows.first.read<String>('event_id');
    final changed = await _database.customUpdate('UPDATE print_jobs SET status = ?, status_detail = ?, updated_at = ? WHERE id = ? AND event_id = ? AND status = ?', variables: [Variable.withString(PrintJobStatus.processing.name), Variable.withString('Claimed by print worker.'), Variable.withInt(_now()), Variable.withString(id), Variable.withString(owner), Variable.withString(PrintJobStatus.pending.name)], updates: {_database.printJobs});
    if (changed != 1) return null;
    return _getJob(id, eventId: owner);
  });

  Future<PrintJob> _submitClaimed(PrintJob job) async {
    File file;
    try { file = await _validateSource(job.eventId, job.sessionId, job.sourceFilePath); } catch (error) {
      await _finish(job, PrintJobStatus.failed, detail: 'Source validation failed before printer submission.', error: error.toString(), incrementRetry: true);
      return _getJob(job.id, eventId: job.eventId);
    }
    try {
      final result = await _adapter.submitPrintJob(PrintJob(id: job.id, eventId: job.eventId, sessionId: job.sessionId, idempotencyKey: job.idempotencyKey, sourceFilePath: file.path, format: job.format, copies: job.copies, status: PrintJobStatus.printing, createdAt: job.createdAt, updatedAt: DateTime.now().toUtc(), retryCount: job.retryCount, isReprint: job.isReprint));
      await _finish(job, result, detail: result == PrintJobStatus.needsVerification ? 'Submitted to print service. Verify physical output before reprinting.' : result == PrintJobStatus.cancelled ? 'Print dialog cancelled before submission.' : 'Printer adapter reported completion.');
    } catch (error) {
      await _finish(job, PrintJobStatus.needsVerification, detail: 'Submission outcome is uncertain. Verify physical output before any reprint.', error: error.toString());
    }
    return _getJob(job.id, eventId: job.eventId);
  }

  Future<File> _validateSource(String eventId, String sessionId, String path) async {
    final rows = await _database.customSelect('SELECT id FROM sessions WHERE id = ? AND event_id = ? LIMIT 1', variables: [Variable.withString(sessionId), Variable.withString(eventId)]).get();
    if (rows.isEmpty) throw StateError('Print session does not belong to the selected event.');
    if (path.trim().isEmpty || File(path).isAbsolute) throw ArgumentError('Print source must be an event-scoped relative path.');
    final file = await _storage.resolveScopedFile(eventId: eventId, relativePath: path);
    if (!await file.exists()) throw FileSystemException('Print source image does not exist', file.path);
    return file;
  }

  Future<void> _transition(String id, {required String eventId, required List<PrintJobStatus> from, required PrintJobStatus to, required String detail, bool incrementRetry = false, bool clearError = false}) async {
    final placeholders = List.filled(from.length, '?').join(', ');
    final changed = await _database.customUpdate('UPDATE print_jobs SET status = ?, status_detail = ?, updated_at = ?, retry_count = retry_count + ?, error_message = CASE WHEN ? = 1 THEN NULL ELSE error_message END, completed_at = CASE WHEN ? IN (?, ?) THEN ? ELSE completed_at END WHERE id = ? AND event_id = ? AND status IN ($placeholders)', variables: [Variable.withString(to.name), Variable.withString(detail), Variable.withInt(_now()), Variable.withInt(incrementRetry ? 1 : 0), Variable.withInt(clearError ? 1 : 0), Variable.withString(to.name), Variable.withString(PrintJobStatus.completed.name), Variable.withString(PrintJobStatus.cancelled.name), Variable.withInt(_now()), Variable.withString(id), Variable.withString(eventId), ...from.map((s) => Variable.withString(s.name))], updates: {_database.printJobs});
    if (changed != 1) throw StateError('Print job changed or no longer permits this action. Refresh the queue.');
  }
  Future<void> _finish(PrintJob job, PrintJobStatus status, {required String detail, String? error, bool incrementRetry = false}) async {
    final changed = await _database.customUpdate('UPDATE print_jobs SET status = ?, status_detail = ?, error_message = ?, retry_count = retry_count + ?, updated_at = ?, completed_at = CASE WHEN ? IN (?, ?) THEN ? ELSE completed_at END WHERE id = ? AND event_id = ? AND session_id = ? AND status = ?', variables: [Variable.withString(status.name), Variable.withString(detail), error == null ? const Variable<String>(null) : Variable.withString(error), Variable.withInt(incrementRetry ? 1 : 0), Variable.withInt(_now()), Variable.withString(status.name), Variable.withString(PrintJobStatus.completed.name), Variable.withString(PrintJobStatus.cancelled.name), Variable.withInt(_now()), Variable.withString(job.id), Variable.withString(job.eventId), Variable.withString(job.sessionId), Variable.withString(PrintJobStatus.processing.name)], updates: {_database.printJobs});
    if (changed != 1) throw StateError('Print job no longer belongs to this processing claim.');
  }
  Future<PrintJob?> _findByKey(String key) async { final rows = await _database.customSelect('SELECT * FROM print_jobs WHERE idempotency_key = ? LIMIT 1', variables: [Variable.withString(key)]).get(); return rows.isEmpty ? null : _fromRow(rows.first); }
  Future<PrintJob> _getJob(String id, {String? eventId}) async { final rows = await _database.customSelect(eventId == null ? 'SELECT * FROM print_jobs WHERE id = ? LIMIT 1' : 'SELECT * FROM print_jobs WHERE id = ? AND event_id = ? LIMIT 1', variables: [Variable.withString(id), if (eventId != null) Variable.withString(eventId)]).get(); if (rows.isEmpty) throw StateError('Print job not found in the selected event.'); return _fromRow(rows.first); }
  Future<void> _insert(PrintJob job) async { await _database.customStatement('INSERT INTO print_jobs (id, event_id, session_id, idempotency_key, source_file_path, print_format, copies, status, status_detail, retry_count, error_message, is_reprint, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)', [job.id, job.eventId, job.sessionId, job.idempotencyKey, job.sourceFilePath, job.format.name, job.copies, job.status.name, job.statusDetail, job.retryCount, job.errorMessage, job.isReprint ? 1 : 0, job.createdAt.millisecondsSinceEpoch ~/ 1000, job.updatedAt.millisecondsSinceEpoch ~/ 1000]); }
  int _now() => DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
  DateTime _fromDbEpoch(int raw) => DateTime.fromMillisecondsSinceEpoch(raw > 1000000000000 ? raw : raw * 1000, isUtc: true);
  void _validateCopies(int copies) { if (copies < 1 || copies > 10) throw ArgumentError.value(copies, 'copies', 'Must be between 1 and 10.'); }
  PrintJob _fromRow(QueryRow row) {
    final format = PrintFormat.values.firstWhere((v) => v.name == row.read<String>('print_format'), orElse: () => PrintFormat.standard4x6);
    final status = PrintJobStatus.values.firstWhere((v) => v.name == row.read<String>('status'), orElse: () => PrintJobStatus.failed);
    return PrintJob(id: row.read<String>('id'), eventId: row.read<String>('event_id'), sessionId: row.read<String>('session_id'), idempotencyKey: row.read<String>('idempotency_key'), sourceFilePath: row.read<String>('source_file_path'), format: format, copies: row.read<int>('copies'), status: status, createdAt: _fromDbEpoch(row.read<int>('created_at')), updatedAt: _fromDbEpoch(row.read<int>('updated_at')), retryCount: row.read<int>('retry_count'), statusDetail: row.readNullable<String>('status_detail'), errorMessage: row.readNullable<String>('error_message'), isReprint: row.read<bool>('is_reprint'));
  }
}