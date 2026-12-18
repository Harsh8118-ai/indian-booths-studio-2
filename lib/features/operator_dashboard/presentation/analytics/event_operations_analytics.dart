import 'package:drift/drift.dart' show QueryRow, Variable;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/providers/studio_providers.dart';

class EventOperationsAnalytics {
  const EventOperationsAnalytics({
    required this.totalSessions,
    required this.completedSessions,
    required this.interruptedSessions,
    required this.abandonedSessions,
    required this.activeSessions,
    required this.photoCaptures,
    required this.videoCaptures,
    required this.retakes,
    required this.averageCompletedMinutes,
    required this.printCompleted,
    required this.printFailed,
    required this.printCancelled,
    required this.printPending,
    required this.printAwaitingApproval,
    required this.printNeedsVerification,
    required this.shareLinks,
    required this.shareDownloads,
    required this.integrityWarnings,
  });

  final int totalSessions;
  final int completedSessions;
  final int interruptedSessions;
  final int abandonedSessions;
  final int activeSessions;
  final int photoCaptures;
  final int videoCaptures;
  final int retakes;
  final double? averageCompletedMinutes;
  final int printCompleted;
  final int printFailed;
  final int printCancelled;
  final int printPending;
  final int printAwaitingApproval;
  final int printNeedsVerification;
  final int shareLinks;
  final int shareDownloads;
  final int integrityWarnings;

  int get printBacklog => printPending + printAwaitingApproval;
  int get operationalAlerts =>
      interruptedSessions + printFailed + printNeedsVerification + integrityWarnings;
}

final eventOperationsAnalyticsProvider =
    FutureProvider.family<EventOperationsAnalytics, String>((ref, eventId) async {
  final db = ref.watch(studioDatabaseProvider);
  final sessionRows = await db.customSelect(
    'SELECT COUNT(*) AS total, '
    "SUM(CASE WHEN state = 'completed' THEN 1 ELSE 0 END) AS completed, "
    "SUM(CASE WHEN state = 'interrupted' THEN 1 ELSE 0 END) AS interrupted, "
    "SUM(CASE WHEN state = 'abandoned' THEN 1 ELSE 0 END) AS abandoned, "
    "SUM(CASE WHEN state IN ('started','capturing','reviewing','composing') THEN 1 ELSE 0 END) AS active, "
    "AVG(CASE WHEN state = 'completed' AND completed_at IS NOT NULL "
    'AND completed_at > started_at THEN (completed_at - started_at) / 60.0 END) AS avg_minutes '
    'FROM sessions WHERE event_id = ?',
    variables: [Variable.withString(eventId)],
  ).getSingle();

  final captureRows = await db.customSelect(
    "SELECT SUM(CASE WHEN media_type = 'photo' THEN 1 ELSE 0 END) AS photos, "
    "SUM(CASE WHEN media_type = 'video' THEN 1 ELSE 0 END) AS videos, "
    'SUM(CASE WHEN is_retaken = 1 THEN 1 ELSE 0 END) AS retakes '
    'FROM captures WHERE event_id = ?',
    variables: [Variable.withString(eventId)],
  ).getSingle();

  final printRows = await db.customSelect(
    'SELECT '
    "SUM(CASE WHEN status = 'completed' THEN 1 ELSE 0 END) AS completed, "
    "SUM(CASE WHEN status = 'failed' THEN 1 ELSE 0 END) AS failed, "
    "SUM(CASE WHEN status = 'cancelled' THEN 1 ELSE 0 END) AS cancelled, "
    "SUM(CASE WHEN status IN ('pending','processing','printing') THEN 1 ELSE 0 END) AS pending, "
    "SUM(CASE WHEN status = 'awaitingApproval' THEN 1 ELSE 0 END) AS awaiting, "
    "SUM(CASE WHEN status = 'needsVerification' THEN 1 ELSE 0 END) AS verification "
    'FROM print_jobs WHERE event_id = ?',
    variables: [Variable.withString(eventId)],
  ).getSingle();

  final sharingRows = await db.customSelect(
    'SELECT COUNT(*) AS links, COALESCE(SUM(download_count), 0) AS downloads '
    'FROM sharing_records WHERE event_id = ? AND revoked = 0',
    variables: [Variable.withString(eventId)],
  ).getSingle();

  final integrityRows = await db.customSelect(
    'SELECT COUNT(*) AS warnings FROM captures c '
    'INNER JOIN sessions s ON s.id = c.session_id AND s.event_id = c.event_id '
    'WHERE c.event_id = ? AND (c.byte_size <= 0 OR c.sequence_index < 0 '
    "OR (c.is_selected = 1 AND c.media_type = 'photo' AND c.original_path = ''))",
    variables: [Variable.withString(eventId)],
  ).getSingle();

  int value(QueryRow row, String key) => row.readNullable<int>(key) ?? 0;
  final avg = sessionRows.readNullable<double>('avg_minutes');
  return EventOperationsAnalytics(
    totalSessions: value(sessionRows, 'total'),
    completedSessions: value(sessionRows, 'completed'),
    interruptedSessions: value(sessionRows, 'interrupted'),
    abandonedSessions: value(sessionRows, 'abandoned'),
    activeSessions: value(sessionRows, 'active'),
    photoCaptures: value(captureRows, 'photos'),
    videoCaptures: value(captureRows, 'videos'),
    retakes: value(captureRows, 'retakes'),
    averageCompletedMinutes: avg != null && avg.isFinite && avg > 0 ? avg : null,
    printCompleted: value(printRows, 'completed'),
    printFailed: value(printRows, 'failed'),
    printCancelled: value(printRows, 'cancelled'),
    printPending: value(printRows, 'pending'),
    printAwaitingApproval: value(printRows, 'awaiting'),
    printNeedsVerification: value(printRows, 'verification'),
    shareLinks: value(sharingRows, 'links'),
    shareDownloads: value(sharingRows, 'downloads'),
    integrityWarnings: value(integrityRows, 'warnings'),
  );
});
