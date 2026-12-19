import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/drift.dart' show QueryRow, Variable;
import 'package:uuid/uuid.dart';

import '../../core/storage/media_storage_service.dart';
import '../../data/database/studio_database.dart';
import '../events/event_models.dart';
import '../processing/image_processor.dart';
import '../templates/template_models.dart';
import 'capture_models.dart';

/// Application service owning persistent session lifecycle transitions,
/// event-scoped photo/video capture recording, atomic retake replacement,
/// edit-recipe persistence, and safe interruption/completion.
///
/// Decouples SQLite & file storage orchestration from UI widgets.
class SessionLifecycleManager {
  SessionLifecycleManager({
    required this._database,
    required this._storage,
    Uuid? uuid,
  }) : _uuid = uuid ?? const Uuid();

  final StudioDatabase _database;
  final MediaStorageService _storage;
  final Uuid _uuid;

  int _nowSec() => DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;

  /// Creates a new event-scoped session row in the `capturing` state.
  Future<String> createSession({
    required StudioEvent event,
    required TemplateDefinition? template,
    String sessionType = 'photo',
    String? sessionIdOverride,
  }) async {
    if (sessionType != 'video' &&
        (template == null || template.eventId != event.id)) {
      throw StateError(
        'A valid event-owned session template is required before capture.',
      );
    }
    final sessionId = sessionIdOverride ?? _uuid.v4();
    final now = _nowSec();
    await _database.customStatement(
      'INSERT INTO sessions (id, event_id, template_id, session_type, target_shot_count, state, final_composition_path, preview_composition_path, approved_for_slideshow, started_at, completed_at, updated_at, recovered_from_crash) '
      'VALUES (?, ?, ?, ?, ?, ?, NULL, NULL, 0, ?, NULL, ?, 0)',
      [
        sessionId,
        event.id,
        template?.id,
        sessionType,
        sessionType == 'video' ? 1 : event.settings.photosPerSession,
        'capturing',
        now,
        now,
      ],
    );
    return sessionId;
  }

  /// Atomically stores a captured photo file and inserts its SQLite record.
  /// When [replacingCaptureId] is set, marks the prior capture unselected in
  /// the same transaction so sequence integrity is always preserved.
  Future<({String captureId, StoredMediaFile media})> recordPhotoCapture({
    required String eventId,
    required String sessionId,
    required int sequenceIndex,
    required Uint8List bytes,
    required int widthPx,
    required int heightPx,
    String? replacingCaptureId,
  }) async {
    final isRetake = replacingCaptureId != null;
    final fileName = _storage.generateUniqueFilename(
      prefix: 'photo_${sequenceIndex + 1}',
      extension: 'jpg',
    );
    final stored = await _storage.writeSessionMediaAtomically(
      eventId: eventId,
      sessionId: sessionId,
      folder: SessionMediaFolder.original,
      fileName: fileName,
      bytes: bytes,
    );
    final captureId = _uuid.v4();
    final now = _nowSec();

    try {
      await _database.transaction(() async {
        final sessionRows = await _database
            .customSelect(
              'SELECT state, session_type FROM sessions WHERE id = ? AND event_id = ? LIMIT 1',
              variables: [
                Variable.withString(sessionId),
                Variable.withString(eventId),
              ],
            )
            .get();
        if (sessionRows.isEmpty ||
            sessionRows.single.read<String>('state') != 'capturing') {
          throw StateError('This capture session is no longer active.');
        }
        if (isRetake) {
          final replaced = await _database.customUpdate(
            'UPDATE captures SET is_selected = 0, updated_at = ? '
            'WHERE id = ? AND session_id = ? AND event_id = ? AND media_type = ? AND is_selected = 1',
            variables: [
              Variable.withInt(now),
              Variable.withString(replacingCaptureId),
              Variable.withString(sessionId),
              Variable.withString(eventId),
              Variable.withString('photo'),
            ],
            updates: {_database.captures},
          );
          if (replaced != 1) {
            throw StateError(
              'The photo selected for retake is no longer available.',
            );
          }
        } else {
          final selected = await _database
              .customSelect(
                'SELECT COUNT(*) AS selected_count FROM captures '
                'WHERE session_id = ? AND event_id = ? AND media_type = ? AND is_selected = 1',
                variables: [
                  Variable.withString(sessionId),
                  Variable.withString(eventId),
                  Variable.withString('photo'),
                ],
              )
              .getSingle();
          if (selected.read<int>('selected_count') != sequenceIndex) {
            throw StateError(
              'The photo sequence changed. Please retry this capture.',
            );
          }
        }
        await _database.customStatement(
          'INSERT INTO captures (id, session_id, event_id, sequence_index, media_type, original_path, edited_path, edit_recipe_json, is_selected, is_retaken, width_px, height_px, byte_size, checksum_sha256, created_at, updated_at) '
          'VALUES (?, ?, ?, ?, ?, ?, NULL, NULL, 1, ?, ?, ?, ?, ?, ?, ?)',
          [
            captureId,
            sessionId,
            eventId,
            sequenceIndex,
            'photo',
            stored.relativePath,
            isRetake ? 1 : 0,
            widthPx,
            heightPx,
            stored.byteSize,
            stored.sha256Checksum,
            now,
            now,
          ],
        );
      });
    } catch (_) {
      try {
        await _storage.deleteMediaFile(
          eventId: eventId,
          relativePath: stored.relativePath,
        );
      } catch (_) {}
      rethrow;
    }
    return (captureId: captureId, media: stored);
  }

  /// Atomically stores a recorded video file and records it in SQLite.
  ///
  /// When [finalSessionState] is `'interrupted'`, the recorded clip is still
  /// preserved in SQLite and on disk so operators can review or recover it
  /// rather than silently losing guest footage. On DB failure, the newly
  /// written video file is deleted to avoid orphaned media.
  Future<({String captureId, StoredMediaFile media})> recordVideoCapture({
    required String eventId,
    required String sessionId,
    required Uint8List bytes,
    String extension = 'mp4',
    String finalSessionState = 'completed',
    int widthPx = 0,
    int heightPx = 0,
  }) async {
    if (finalSessionState != 'completed' &&
        finalSessionState != 'interrupted' &&
        finalSessionState != 'reviewing') {
      throw ArgumentError.value(
        finalSessionState,
        'finalSessionState',
        'Must be completed, reviewing, or interrupted.',
      );
    }
    final fileName = _storage.generateUniqueFilename(
      prefix: 'video_clip',
      extension: extension,
    );
    final stored = await _storage.writeSessionMediaAtomically(
      eventId: eventId,
      sessionId: sessionId,
      folder: SessionMediaFolder.videos,
      fileName: fileName,
      bytes: bytes,
    );
    final captureId = _uuid.v4();
    final now = _nowSec();

    try {
      await _database.transaction(() async {
        final sessionRows = await _database
            .customSelect(
              'SELECT state, session_type FROM sessions WHERE id = ? AND event_id = ? LIMIT 1',
              variables: [
                Variable.withString(sessionId),
                Variable.withString(eventId),
              ],
            )
            .get();
        if (sessionRows.isEmpty ||
            sessionRows.single.read<String>('state') != 'capturing') {
          throw StateError('This video session is no longer active.');
        }
        if (sessionRows.single.read<String>('session_type') != 'video') {
          throw StateError(
            'Cannot attach a video clip to a non-video session.',
          );
        }
        await _database.customStatement(
          'INSERT INTO captures (id, session_id, event_id, sequence_index, media_type, original_path, edited_path, edit_recipe_json, is_selected, is_retaken, width_px, height_px, byte_size, checksum_sha256, created_at, updated_at) '
          'VALUES (?, ?, ?, 0, ?, ?, NULL, NULL, 1, 0, ?, ?, ?, ?, ?, ?)',
          [
            captureId,
            sessionId,
            eventId,
            'video',
            stored.relativePath,
            widthPx,
            heightPx,
            stored.byteSize,
            stored.sha256Checksum,
            now,
            now,
          ],
        );
        final completedAt = finalSessionState == 'completed' ? now : null;
        final updated = await _database.customUpdate(
          'UPDATE sessions SET state = ?, completed_at = ?, updated_at = ? '
          'WHERE id = ? AND event_id = ? AND state = ?',
          variables: [
            Variable.withString(finalSessionState),
            completedAt == null
                ? const Variable<int>(null)
                : Variable.withInt(completedAt),
            Variable.withInt(now),
            Variable.withString(sessionId),
            Variable.withString(eventId),
            Variable.withString('capturing'),
          ],
          updates: {_database.sessions},
        );
        if (updated != 1) {
          throw StateError('Could not finalize video session state.');
        }
      });
    } catch (_) {
      try {
        await _storage.deleteMediaFile(
          eventId: eventId,
          relativePath: stored.relativePath,
        );
      } catch (_) {}
      rethrow;
    }
    return (captureId: captureId, media: stored);
  }

  /// Persists per-photo edit recipes atomically in a single transaction.
  Future<void> persistRecipes({
    required String eventId,
    required String sessionId,
    required List<String> captureIds,
    required List<EditRecipe> recipes,
  }) async {
    if (captureIds.length != recipes.length) {
      throw StateError(
        'Selected photo edits are out of sync with the session.',
      );
    }
    final now = _nowSec();
    await _database.transaction(() async {
      for (var i = 0; i < captureIds.length; i++) {
        final updated = await _database.customUpdate(
          'UPDATE captures SET edit_recipe_json = ?, updated_at = ? '
          'WHERE id = ? AND session_id = ? AND event_id = ? AND is_selected = 1',
          variables: [
            Variable.withString(jsonEncode(recipes[i].toJson())),
            Variable.withInt(now),
            Variable.withString(captureIds[i]),
            Variable.withString(sessionId),
            Variable.withString(eventId),
          ],
          updates: {_database.captures},
        );
        if (updated != 1) {
          throw StateError('A selected photo changed while saving its edit.');
        }
      }
    });
  }

  Future<void> markCompleted({
    required String eventId,
    required String sessionId,
  }) async {
    final now = _nowSec();
    final updated = await _database.customUpdate(
      'UPDATE sessions SET state = ?, completed_at = ?, updated_at = ? '
      'WHERE id = ? AND event_id = ? AND state IN (?, ?)',
      variables: [
        Variable.withString('completed'),
        Variable.withInt(now),
        Variable.withInt(now),
        Variable.withString(sessionId),
        Variable.withString(eventId),
        Variable.withString('reviewing'),
        Variable.withString('completed'),
      ],
      updates: {_database.sessions},
    );
    if (updated != 1) {
      throw StateError(
        'Session could not be completed because its state changed.',
      );
    }
  }

  Future<void> markInterrupted({
    required String eventId,
    required String sessionId,
  }) async {
    final now = _nowSec();
    final updated = await _database.customUpdate(
      'UPDATE sessions SET state = ?, updated_at = ? '
      'WHERE id = ? AND event_id = ? AND state IN (?, ?, ?)',
      variables: [
        Variable.withString('interrupted'),
        Variable.withInt(now),
        Variable.withString(sessionId),
        Variable.withString(eventId),
        Variable.withString('capturing'),
        Variable.withString('reviewing'),
        Variable.withString('interrupted'),
      ],
      updates: {_database.sessions},
    );
    if (updated != 1) {
      throw StateError('Session state changed before it could be interrupted.');
    }
  }

  /// Loads a single interrupted video session owned by [eventId], checking clip
  /// existence and SHA-256 integrity without touching photo-template logic.
  Future<VideoRecoveryRecord> getInterruptedVideoSession({
    required String eventId,
    required String sessionId,
  }) async {
    final sessionRows = await _database
        .customSelect(
          'SELECT id, event_id, session_type, state, started_at '
          'FROM sessions WHERE id = ? AND event_id = ? AND state = ? LIMIT 1',
          variables: [
            Variable.withString(sessionId),
            Variable.withString(eventId),
            Variable.withString('interrupted'),
          ],
        )
        .get();
    if (sessionRows.isEmpty) {
      throw StateError(
        'This interrupted video session is no longer available in the active event.',
      );
    }
    final row = sessionRows.single;
    if (row.read<String>('session_type') != 'video') {
      throw StateError('The selected session is not a video session.');
    }
    return _buildVideoRecoveryRecord(eventId: eventId, sessionRow: row);
  }

  /// Lists all interrupted video sessions belonging to [eventId].
  Future<List<VideoRecoveryRecord>> listInterruptedVideoSessions(
    String eventId,
  ) async {
    final rows = await _database
        .customSelect(
          'SELECT id, event_id, session_type, state, started_at '
          'FROM sessions WHERE event_id = ? AND session_type = ? AND state = ? '
          'ORDER BY started_at DESC',
          variables: [
            Variable.withString(eventId),
            Variable.withString('video'),
            Variable.withString('interrupted'),
          ],
        )
        .get();
    final records = <VideoRecoveryRecord>[];
    for (final row in rows) {
      records.add(
        await _buildVideoRecoveryRecord(eventId: eventId, sessionRow: row),
      );
    }
    return records;
  }

  Future<VideoRecoveryRecord> _buildVideoRecoveryRecord({
    required String eventId,
    required QueryRow sessionRow,
  }) async {
    final sessionId = sessionRow.read<String>('id');
    final startedAtEpoch = sessionRow.read<int>('started_at');
    final startedAt = DateTime.fromMillisecondsSinceEpoch(
      startedAtEpoch > 1000000000000 ? startedAtEpoch : startedAtEpoch * 1000,
      isUtc: true,
    ).toLocal();
    final captureRows = await _database
        .customSelect(
          'SELECT original_path, byte_size, checksum_sha256, width_px, height_px '
          'FROM captures WHERE session_id = ? AND event_id = ? '
          'AND media_type = ? AND is_selected = 1 ORDER BY created_at DESC LIMIT 1',
          variables: [
            Variable.withString(sessionId),
            Variable.withString(eventId),
            Variable.withString('video'),
          ],
        )
        .get();
    if (captureRows.isEmpty) {
      return VideoRecoveryRecord(
        sessionId: sessionId,
        eventId: eventId,
        state: sessionRow.read<String>('state'),
        startedAt: startedAt,
        hasSavedClip: false,
        integrityValid: false,
        mediaIssue: 'No video clip was persisted before recording stopped.',
      );
    }
    final capture = captureRows.single;
    final relativePath = capture.read<String>('original_path');
    final byteSize = capture.read<int>('byte_size');
    final checksum = capture.readNullable<String>('checksum_sha256');
    final widthPx = capture.read<int>('width_px');
    final heightPx = capture.read<int>('height_px');
    try {
      final file = await _storage.resolveScopedFile(
        eventId: eventId,
        relativePath: relativePath,
      );
      if (!await file.exists()) {
        return VideoRecoveryRecord(
          sessionId: sessionId,
          eventId: eventId,
          state: sessionRow.read<String>('state'),
          startedAt: startedAt,
          hasSavedClip: false,
          integrityValid: false,
          clipRelativePath: relativePath,
          byteSize: byteSize,
          sha256Checksum: checksum,
          widthPx: widthPx,
          heightPx: heightPx,
          mediaIssue: 'Saved video file is missing from this event workspace.',
        );
      }
      final bool valid;
      if (checksum != null && checksum.isNotEmpty) {
        valid = await _storage.verifyFileIntegrity(
          eventId: eventId,
          relativePath: relativePath,
          expectedSha256: checksum,
          expectedByteSize: byteSize,
        );
      } else {
        valid = await file.length() == byteSize && byteSize > 0;
      }
      return VideoRecoveryRecord(
        sessionId: sessionId,
        eventId: eventId,
        state: sessionRow.read<String>('state'),
        startedAt: startedAt,
        hasSavedClip: true,
        integrityValid: valid,
        clipRelativePath: relativePath,
        clipAbsolutePath: file.path,
        byteSize: byteSize,
        sha256Checksum: checksum,
        widthPx: widthPx,
        heightPx: heightPx,
        mediaIssue: valid ? null : 'Saved video file failed byte-size or SHA-256 integrity verification.',
      );
    } catch (error) {
      return VideoRecoveryRecord(
        sessionId: sessionId,
        eventId: eventId,
        state: sessionRow.read<String>('state'),
        startedAt: startedAt,
        hasSavedClip: false,
        integrityValid: false,
        clipRelativePath: relativePath,
        byteSize: byteSize,
        sha256Checksum: checksum,
        widthPx: widthPx,
        heightPx: heightPx,
        mediaIssue: 'Could not verify saved video file: $error',
      );
    }
  }

  /// Approves a verified interrupted video session as `completed`. Refuses if
  /// the clip is missing, corrupt, or owned by another event.
  Future<void> markVideoSessionReviewed({
    required String eventId,
    required String sessionId,
  }) async {
    final record = await getInterruptedVideoSession(
      eventId: eventId,
      sessionId: sessionId,
    );
    if (!record.canApprove) {
      throw StateError(
        record.mediaIssue ?? 'Cannot mark this interrupted video session complete without a verified clip.',
      );
    }
    final now = _nowSec();
    final updated = await _database.customUpdate(
      'UPDATE sessions SET state = ?, completed_at = ?, updated_at = ? '
      'WHERE id = ? AND event_id = ? AND session_type = ? AND state = ?',
      variables: [
        Variable.withString('completed'),
        Variable.withInt(now),
        Variable.withInt(now),
        Variable.withString(sessionId),
        Variable.withString(eventId),
        Variable.withString('video'),
        Variable.withString('interrupted'),
      ],
      updates: {_database.sessions},
    );
    if (updated != 1) {
      throw StateError(
        'Video session state changed before it could be approved.',
      );
    }
  }

  /// Archives an interrupted session record as `abandoned` while keeping any
  /// saved media untouched inside the event workspace.
  Future<void> archiveInterruptedSession({
    required String eventId,
    required String sessionId,
  }) async {
    final now = _nowSec();
    final updated = await _database.customUpdate(
      'UPDATE sessions SET state = ?, approved_for_slideshow = 0, updated_at = ? '
      'WHERE id = ? AND event_id = ? AND state = ?',
      variables: [
        Variable.withString('abandoned'),
        Variable.withInt(now),
        Variable.withString(sessionId),
        Variable.withString(eventId),
        Variable.withString('interrupted'),
      ],
      updates: {_database.sessions},
    );
    if (updated != 1) {
      throw StateError('Interrupted session could not be archived.');
    }
  }
}
