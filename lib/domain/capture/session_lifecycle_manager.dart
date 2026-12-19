import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Variable;
import 'package:uuid/uuid.dart';

import '../../core/storage/media_storage_service.dart';
import '../../data/database/studio_database.dart';
import '../events/event_models.dart';
import '../processing/image_processor.dart';
import '../templates/template_models.dart';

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
    if (sessionType != 'video' && (template == null || template.eventId != event.id)) {
      throw StateError('A valid event-owned session template is required before capture.');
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

    await _database.transaction(() async {
      final sessionRows = await _database.customSelect(
        'SELECT state FROM sessions WHERE id = ? AND event_id = ? LIMIT 1',
        variables: [Variable.withString(sessionId), Variable.withString(eventId)],
      ).get();
      if (sessionRows.isEmpty || sessionRows.single.read<String>('state') != 'capturing') {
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
          throw StateError('The photo selected for retake is no longer available.');
        }
      } else {
        final selected = await _database.customSelect(
          'SELECT COUNT(*) AS selected_count FROM captures '
          'WHERE session_id = ? AND event_id = ? AND media_type = ? AND is_selected = 1',
          variables: [
            Variable.withString(sessionId),
            Variable.withString(eventId),
            Variable.withString('photo'),
          ],
        ).getSingle();
        if (selected.read<int>('selected_count') != sequenceIndex) {
          throw StateError('The photo sequence changed. Please retry this capture.');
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
    return (captureId: captureId, media: stored);
  }

  /// Atomically stores a recorded video file and records it in SQLite.
  Future<({String captureId, StoredMediaFile media})> recordVideoCapture({
    required String eventId,
    required String sessionId,
    required Uint8List bytes,
    String extension = 'mp4',
  }) async {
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

    await _database.transaction(() async {
      final sessionRows = await _database.customSelect(
        'SELECT state FROM sessions WHERE id = ? AND event_id = ? LIMIT 1',
        variables: [Variable.withString(sessionId), Variable.withString(eventId)],
      ).get();
      if (sessionRows.isEmpty || sessionRows.single.read<String>('state') != 'capturing') {
        throw StateError('This video session is no longer active.');
      }
      await _database.customStatement(
        'INSERT INTO captures (id, session_id, event_id, sequence_index, media_type, original_path, edited_path, edit_recipe_json, is_selected, is_retaken, width_px, height_px, byte_size, checksum_sha256, created_at, updated_at) '
        'VALUES (?, ?, ?, 0, ?, ?, NULL, NULL, 1, 0, 0, 0, ?, ?, ?, ?)',
        [
          captureId,
          sessionId,
          eventId,
          'video',
          stored.relativePath,
          stored.byteSize,
          stored.sha256Checksum,
          now,
          now,
        ],
      );
      final updated = await _database.customUpdate(
        'UPDATE sessions SET state = ?, completed_at = ?, updated_at = ? '
        'WHERE id = ? AND event_id = ? AND state = ?',
        variables: [
          Variable.withString('completed'),
          Variable.withInt(now),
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
      throw StateError('Selected photo edits are out of sync with the session.');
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
      throw StateError('Session could not be completed because its state changed.');
    }
  }

  Future<void> markInterrupted({
    required String eventId,
    required String sessionId,
  }) async {
    final now = _nowSec();
    final updated = await _database.customUpdate(
      'UPDATE sessions SET state = ?, updated_at = ? '
      'WHERE id = ? AND event_id = ? AND state IN (?, ?)',
      variables: [
        Variable.withString('interrupted'),
        Variable.withInt(now),
        Variable.withString(sessionId),
        Variable.withString(eventId),
        Variable.withString('capturing'),
        Variable.withString('reviewing'),
      ],
      updates: {_database.sessions},
    );
    if (updated != 1) {
      throw StateError('Session state changed before it could be interrupted.');
    }
  }
}
