import 'dart:io';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../../domain/storage/storage_engine.dart';
import '../logging/studio_logger.dart';

enum SessionMediaFolder {
  original('Original'),
  edited('Edited'),
  finalOutput('Final'),
  videos('Videos');

  const SessionMediaFolder(this.dirName);
  final String dirName;
}

class StoredMediaFile {
  const StoredMediaFile({
    required this.relativePath,
    required this.absolutePath,
    required this.byteSize,
    required this.sha256Checksum,
  });

  final String relativePath;
  final String absolutePath;
  final int byteSize;
  final String sha256Checksum;
}

/// Thrown when an operation attempts to access or modify files outside an
/// event's isolated directory boundary.
class EventIsolationException implements Exception {
  const EventIsolationException(this.message);
  final String message;

  @override
  String toString() => 'EventIsolationException: $message';
}

/// Thrown when writing or verifying local media fails integrity checks.
class MediaStorageException implements Exception {
  const MediaStorageException(this.message);
  final String message;

  @override
  String toString() => 'MediaStorageException: $message';
}

/// Production-oriented local media storage service enforcing per-event
/// workspace isolation, atomic writes, SHA-256 verification, and crash cleanup.
///
/// Directory layout:
/// ```text
/// IndianBoothsStudio/
///   Events/
///     <Event_ID>/
///       Sessions/
///         <Session_ID>/
///           Original/
///           Edited/
///           Final/
///           Videos/
///       Templates/
///       Exports/
///       Metadata/
/// ```
class MediaStorageService implements StorageEngine {
  MediaStorageService({
    this.rootDirectoryOverride,
    this.lowStorageWarningMb = 2048,
    this.criticalStorageBlockMb = 512,
    Uuid? uuid,
    StudioLogger? logger,
  })  : _uuid = uuid ?? const Uuid(),
        _logger = logger ?? StudioLogger();

  static const String rootFolderName = 'IndianBoothsStudio';
  static const String eventsFolderName = 'Events';
  static final RegExp _safeSegmentPattern = RegExp(r'^[a-zA-Z0-9_-]+$');

  final String? rootDirectoryOverride;
  final int lowStorageWarningMb;
  final int criticalStorageBlockMb;
  final Uuid _uuid;
  final StudioLogger _logger;

  Future<Directory> resolveStudioRoot() async {
    final String base;
    if (rootDirectoryOverride != null) {
      base = rootDirectoryOverride!;
    } else {
      final support = await getApplicationSupportDirectory();
      base = support.path;
    }
    final root = Directory(p.join(base, rootFolderName));
    if (!await root.exists()) {
      await root.create(recursive: true);
    }
    return root;
  }

  void _validateIdentifier(String id, String fieldName) {
    if (id.isEmpty || !_safeSegmentPattern.hasMatch(id)) {
      throw EventIsolationException(
        'Invalid $fieldName "$id": only alphanumeric, "-", and "_" characters are permitted.',
      );
    }
  }

  Future<Directory> _eventDirectory(String eventId) async {
    _validateIdentifier(eventId, 'eventId');
    final root = await resolveStudioRoot();
    final eventDir = Directory(p.join(root.path, eventsFolderName, eventId));
    final canonicalEvents = p.canonicalize(p.join(root.path, eventsFolderName));
    final canonicalEvent = p.canonicalize(eventDir.path);
    if (!p.isWithin(canonicalEvents, canonicalEvent)) {
      throw EventIsolationException(
        'Resolved event path escaped Events root for "$eventId".',
      );
    }
    return eventDir;
  }

  @override
  Future<String> resolveEventWorkspacePath(String eventId) async {
    final dir = await _eventDirectory(eventId);
    return dir.path;
  }

  /// Creates the full isolated directory tree for an event workspace.
  Future<Directory> ensureEventWorkspace(String eventId) async {
    final eventDir = await _eventDirectory(eventId);
    final subDirs = <String>[
      'Sessions',
      'Templates',
      'Exports',
      'Metadata',
    ];
    for (final sub in subDirs) {
      final target = Directory(p.join(eventDir.path, sub));
      if (!await target.exists()) {
        await target.create(recursive: true);
      }
    }
    return eventDir;
  }

  /// Creates the isolated session media folders inside an event workspace.
  Future<Directory> ensureSessionDirectories(
    String eventId,
    String sessionId,
  ) async {
    _validateIdentifier(sessionId, 'sessionId');
    final eventDir = await ensureEventWorkspace(eventId);
    final sessionDir = Directory(p.join(eventDir.path, 'Sessions', sessionId));
    for (final folder in SessionMediaFolder.values) {
      final dir = Directory(p.join(sessionDir.path, folder.dirName));
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
    }
    return sessionDir;
  }

  /// Generates a collision-free unique filename.
  String generateUniqueFilename({
    required String prefix,
    required String extension,
  }) {
    final safePrefix = prefix.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final cleanExt = extension.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '').toLowerCase();
    if (cleanExt.isEmpty) {
      throw ArgumentError.value(extension, 'extension', 'Invalid file extension.');
    }
    final ts = DateTime.now().toUtc().millisecondsSinceEpoch;
    final token = _uuid.v4().substring(0, 8);
    return '${safePrefix}_${ts}_$token.$cleanExt';
  }

  /// Resolves a relative path inside [eventId] and rejects any traversal or
  /// cross-event access attempt.
  Future<File> resolveScopedFile({
    required String eventId,
    required String relativePath,
  }) async {
    if (relativePath.isEmpty ||
        p.isAbsolute(relativePath) ||
        relativePath.contains('\x00')) {
      throw EventIsolationException(
        'Rejected invalid relative path "$relativePath".',
      );
    }
    final eventDir = await _eventDirectory(eventId);
    final candidate = File(p.normalize(p.join(eventDir.path, relativePath)));
    final canonicalEvent = p.canonicalize(eventDir.path);
    final canonicalCandidate = p.canonicalize(candidate.path);

    if (!p.isWithin(canonicalEvent, canonicalCandidate)) {
      throw EventIsolationException(
        'Access denied: "$relativePath" is outside event "$eventId" workspace.',
      );
    }
    return candidate;
  }

  /// Atomically writes media bytes using a `.tmp` staging file, verifies non-zero
  /// size and SHA-256 digest, and refuses accidental overwrites.
  Future<StoredMediaFile> writeSessionMediaAtomically({
    required String eventId,
    required String sessionId,
    required SessionMediaFolder folder,
    required String fileName,
    required Uint8List bytes,
  }) async {
    if (bytes.isEmpty) {
      throw const MediaStorageException('Cannot write empty media payload.');
    }
    if (fileName.contains('/') ||
        fileName.contains(r'\') ||
        fileName.contains('..') ||
        fileName.trim().isEmpty) {
      throw EventIsolationException('Unsafe media filename "$fileName".');
    }

    await ensureSessionDirectories(eventId, sessionId);
    final relativePath = p.join('Sessions', sessionId, folder.dirName, fileName);
    final targetFile = await resolveScopedFile(
      eventId: eventId,
      relativePath: relativePath,
    );

    if (await targetFile.exists()) {
      throw MediaStorageException(
        'Refusing to overwrite existing media file: $relativePath',
      );
    }

    final tempFile = File('${targetFile.path}.tmp');
    try {
      await tempFile.writeAsBytes(bytes, flush: true);
      final writtenLength = await tempFile.length();
      if (writtenLength != bytes.length) {
        throw MediaStorageException(
          'Incomplete write for $relativePath ($writtenLength != ${bytes.length}).',
        );
      }
      await tempFile.rename(targetFile.path);
      final digest = sha256.convert(bytes).toString();
      return StoredMediaFile(
        relativePath: relativePath,
        absolutePath: targetFile.path,
        byteSize: bytes.length,
        sha256Checksum: digest,
      );
    } catch (error) {
      if (await tempFile.exists()) {
        await tempFile.delete();
      }
      rethrow;
    }
  }

  /// Atomically stores an event-owned template/overlay asset. The returned
  /// path is relative to the event workspace and never shared across events.
  Future<StoredMediaFile> writeEventTemplateAssetAtomically({
    required String eventId,
    required String fileName,
    required Uint8List bytes,
  }) async {
    if (bytes.isEmpty) {
      throw const MediaStorageException('Cannot write an empty template asset.');
    }
    if (fileName.contains('/') || fileName.contains(r'\\') ||
        fileName.contains('..') || fileName.trim().isEmpty) {
      throw EventIsolationException('Unsafe template asset filename "$fileName".');
    }
    final eventDir = await ensureEventWorkspace(eventId);
    final directory = Directory(p.join(eventDir.path, 'Templates', 'Overlays'));
    await directory.create(recursive: true);
    final relativePath = p.join('Templates', 'Overlays', fileName);
    final target = await resolveScopedFile(eventId: eventId, relativePath: relativePath);
    if (await target.exists()) {
      throw MediaStorageException('Refusing to overwrite template asset: $relativePath');
    }
    final staging = File('${target.path}.tmp');
    try {
      await staging.writeAsBytes(bytes, flush: true);
      if (await staging.length() != bytes.length) {
        throw const MediaStorageException('Incomplete template asset write.');
      }
      await staging.rename(target.path);
      return StoredMediaFile(
        relativePath: relativePath,
        absolutePath: target.path,
        byteSize: bytes.length,
        sha256Checksum: sha256.convert(bytes).toString(),
      );
    } catch (_) {
      if (await staging.exists()) await staging.delete();
      rethrow;
    }
  }


  /// Persists event-specific guest kiosk branding in the owning event workspace.
  Future<void> saveGuestBranding({
    required String eventId,
    required Map<String, String> branding,
  }) async {
    final eventDir = await ensureEventWorkspace(eventId);
    final metadata = Directory(p.join(eventDir.path, 'Metadata'));
    await metadata.create(recursive: true);
    final target = File(p.join(metadata.path, 'guest_branding.json'));
    final staging = File('${target.path}.tmp');
    await staging.writeAsString(jsonEncode(branding), flush: true);
    if (await target.exists()) await target.delete();
    await staging.rename(target.path);
  }

  Future<Map<String, String>> readGuestBranding(String eventId) async {
    final file = await resolveScopedFile(
      eventId: eventId,
      relativePath: p.join('Metadata', 'guest_branding.json'),
    );
    if (!await file.exists()) return const {};
    final decoded = jsonDecode(await file.readAsString());
    if (decoded is! Map) return const {};
    return decoded.map((key, value) => MapEntry(key.toString(), value.toString()));
  }

  /// Reads bytes only if the target resolves strictly inside [eventId].
  Future<Uint8List> readScopedMediaBytes({
    required String eventId,
    required String relativePath,
  }) async {
    final file = await resolveScopedFile(
      eventId: eventId,
      relativePath: relativePath,
    );
    if (!await file.exists()) {
      throw MediaStorageException('Media file not found: $relativePath');
    }
    return file.readAsBytes();
  }

  /// Verifies byte length and SHA-256 checksum of a persisted file.
  Future<bool> verifyFileIntegrity({
    required String eventId,
    required String relativePath,
    required String expectedSha256,
    required int expectedByteSize,
  }) async {
    final file = await resolveScopedFile(
      eventId: eventId,
      relativePath: relativePath,
    );
    if (!await file.exists()) return false;
    final length = await file.length();
    if (length != expectedByteSize) return false;
    final bytes = await file.readAsBytes();
    final actualSha256 = sha256.convert(bytes).toString();
    return actualSha256 == expectedSha256;
  }

  /// Deletes a single file inside [eventId] safely.
  Future<bool> deleteMediaFile({
    required String eventId,
    required String relativePath,
  }) async {
    final file = await resolveScopedFile(
      eventId: eventId,
      relativePath: relativePath,
    );
    if (!await file.exists()) return false;
    await file.delete();
    return true;
  }

  /// Deletes an entire isolated event workspace directory.
  Future<void> deleteEventWorkspace(String eventId) async {
    final eventDir = await _eventDirectory(eventId);
    if (await eventDir.exists()) {
      await eventDir.delete(recursive: true);
      _logger.info('Storage', 'Deleted isolated workspace for event $eventId.');
    }
  }

  /// Removes orphaned `.tmp` staging files left behind by interrupted writes
  /// while leaving all committed media untouched.
  Future<int> recoverStaleTempFiles({String? eventId}) async {
    final Directory scopeDir = eventId != null
        ? await _eventDirectory(eventId)
        : await resolveStudioRoot();

    if (!await scopeDir.exists()) return 0;

    var removed = 0;
    await for (final entity in scopeDir.list(recursive: true, followLinks: false)) {
      if (entity is File && entity.path.endsWith('.tmp')) {
        await entity.delete();
        removed++;
      }
    }
    if (removed > 0) {
      _logger.warning(
        'Storage',
        'Cleaned up $removed orphaned temporary media file(s).',
      );
    }
    return removed;
  }

  Future<int> calculateEventStorageBytes(String eventId) async {
    final dir = await _eventDirectory(eventId);
    return _directoryByteSize(dir);
  }

  Future<int> calculateTotalStudioBytes() async {
    final root = await resolveStudioRoot();
    return _directoryByteSize(root);
  }

  Future<int> _directoryByteSize(Directory dir) async {
    if (!await dir.exists()) return 0;
    var total = 0;
    await for (final entity in dir.list(recursive: true, followLinks: false)) {
      if (entity is File) {
        total += await entity.length();
      }
    }
    return total;
  }

  static const MethodChannel _storageChannel =
      MethodChannel('com.indianbooths.studio/storage');

  @override
  Future<StorageHealthReport> checkStorageHealth() async {
    final root = await resolveStudioRoot();
    final usedBytes = await _directoryByteSize(root);
    int? availableBytes;
    if (Platform.isAndroid && rootDirectoryOverride == null) {
      try {
        final result = await _storageChannel.invokeMethod<int>(
          'getAvailableBytes',
          <String, Object>{'path': root.path},
        );
        if (result != null && result >= 0) {
          availableBytes = result;
        }
      } catch (error) {
        _logger.warning(
          'Storage',
          'Could not query Android StatFs available bytes; reporting capacity as unverified.',
          error,
        );
      }
    }
    final lowThresholdBytes = lowStorageWarningMb * 1024 * 1024;
    final criticalThresholdBytes = criticalStorageBlockMb * 1024 * 1024;
    final verified = availableBytes != null;

    return StorageHealthReport(
      availableBytes: availableBytes,
      usedByStudioBytes: usedBytes,
      isLowStorageWarning: verified && availableBytes < lowThresholdBytes,
      isCriticalBlock: verified && availableBytes < criticalThresholdBytes,
      isCapacityVerified: verified,
    );
  }
}
