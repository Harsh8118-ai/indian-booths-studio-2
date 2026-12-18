import 'package:drift/drift.dart';

import '../../core/logging/studio_logger.dart';
import 'tables.dart';

part 'studio_database.g.dart';

class CrashRecoveryReport {
  const CrashRecoveryReport({
    this.interruptedSessionIds = const <String>[],
    this.verificationPrintJobIds = const <String>[],
    this.requeuedPrintJobIds = const <String>[],
  });

  final List<String> interruptedSessionIds;
  final List<String> verificationPrintJobIds;
  final List<String> requeuedPrintJobIds;

  bool get hasRecoveredItems =>
      interruptedSessionIds.isNotEmpty ||
      verificationPrintJobIds.isNotEmpty ||
      requeuedPrintJobIds.isNotEmpty;
}

@DriftDatabase(
  tables: [
    Events,
    EventSettingsTable,
    Templates,
    TemplateAssets,
    Sessions,
    Captures,
    PrinterSettingsTable,
    PrintJobs,
    SharingRecords,
    ApplicationSettingsTable,
  ],
)
class StudioDatabase extends _$StudioDatabase {
  StudioDatabase(super.e, {StudioLogger? logger})
      : _logger = logger ?? StudioLogger();

  final StudioLogger _logger;

  /// Schema v1 introduced the 10 core tables; v2 added `events.notes` and
  /// `captures.checksum_sha256` with explicit non-destructive ALTER migrations.
  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();
          _logger.info(
            'Database',
            'Created SQLite schema v$schemaVersion cleanly.',
          );
        },
        onUpgrade: (m, from, to) async {
          _logger.info(
            'Database',
            'Upgrading SQLite schema from v$from to v$to.',
          );
          if (from < 2) {
            await m.addColumn(events, events.notes);
            await m.addColumn(captures, captures.checksumSha256);
          }
        },
        beforeOpen: (details) async {
          await customStatement('PRAGMA foreign_keys = ON;');
          await customStatement('PRAGMA busy_timeout = 5000;');
          try {
            await customStatement('PRAGMA journal_mode = WAL;');
          } catch (error) {
            _logger.warning(
              'Database',
              'WAL mode unavailable on current SQLite executor; continuing with default journal.',
              error,
            );
          }
        },
      );

  /// Queries the active SQLite journal mode (e.g., `wal` on disk, `memory` in RAM).
  Future<String> currentJournalMode() async {
    final row = await customSelect('PRAGMA journal_mode;').getSingle();
    return row.data.values.first.toString().toLowerCase();
  }

  /// Reconciles non-terminal sessions and in-flight print jobs after a crash
  /// or unexpected restart without triggering duplicate prints.
  Future<CrashRecoveryReport> recoverInterruptedWork() async {
    return transaction(() async {
      final now = DateTime.now().toUtc();

      const nonTerminalSessionStates = <String>[
        'started',
        'capturing',
        'reviewing',
        'composing',
      ];
      final interruptedSessions = await (select(sessions)
            ..where((s) => s.state.isIn(nonTerminalSessionStates)))
          .get();

      final interruptedIds = <String>[];
      if (interruptedSessions.isNotEmpty) {
        for (final session in interruptedSessions) {
          interruptedIds.add(session.id);
        }
        await (update(sessions)
              ..where((s) => s.id.isIn(interruptedIds)))
            .write(
          SessionsCompanion(
            state: const Value('interrupted'),
            recoveredFromCrash: const Value(true),
            updatedAt: Value(now),
          ),
        );
      }

      final printingJobs = await (select(printJobs)
            ..where((p) => p.status.equals('printing')))
          .get();
      final verificationIds = printingJobs.map((j) => j.id).toList();
      if (verificationIds.isNotEmpty) {
        await (update(printJobs)..where((p) => p.id.isIn(verificationIds)))
            .write(
          PrintJobsCompanion(
            status: const Value('needsVerification'),
            statusDetail: const Value(
              'App restarted while job was printing; verify physical output before reprinting.',
            ),
            updatedAt: Value(now),
          ),
        );
      }

      final processingJobs = await (select(printJobs)
            ..where((p) => p.status.equals('processing')))
          .get();
      final requeuedIds = processingJobs.map((j) => j.id).toList();
      if (requeuedIds.isNotEmpty) {
        await (update(printJobs)..where((p) => p.id.isIn(requeuedIds))).write(
          PrintJobsCompanion(
            status: const Value('pending'),
            statusDetail: const Value(
              'Recovered from interrupted processing state.',
            ),
            updatedAt: Value(now),
          ),
        );
      }

      final report = CrashRecoveryReport(
        interruptedSessionIds: interruptedIds,
        verificationPrintJobIds: verificationIds,
        requeuedPrintJobIds: requeuedIds,
      );

      if (report.hasRecoveredItems) {
        _logger.warning(
          'Recovery',
          'Recovered ${interruptedIds.length} sessions, '
              '${verificationIds.length} printing jobs flagged for verification, '
              '${requeuedIds.length} processing jobs requeued.',
        );
      }
      return report;
    });
  }
}
