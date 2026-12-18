import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../core/storage/media_storage_service.dart';
import '../../data/database/studio_database.dart';

class LocalShareServer {
  LocalShareServer({
    required this._database,
    required this._storage,
    Uuid? uuid,
  }) : _uuid = uuid ?? const Uuid();

  final StudioDatabase _database;
  final MediaStorageService _storage;
  final Uuid _uuid;
  HttpServer? _server;
  String? _hostAddress;

  Future<void> _ensureStarted() async {
    if (_server != null) return;
    final server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
    _server = server;
    _hostAddress = await _findLanAddress();
    unawaited(server.forEach(_handleRequest));
  }

  Future<String> _findLanAddress() async {
    final interfaces = await NetworkInterface.list(
      includeLoopback: false,
      type: InternetAddressType.IPv4,
    );
    for (final interface in interfaces) {
      for (final address in interface.addresses) {
        if (!address.isLoopback && !address.isLinkLocal) return address.address;
      }
    }
    throw const SocketException('No local network IPv4 address is available.');
  }

  Future<String> createShare({
    required String eventId,
    required String sessionId,
    required String relativeFilePath,
    required Duration lifetime,
  }) async {
    await _storage.resolveScopedFile(
      eventId: eventId,
      relativePath: relativeFilePath,
    );
    await _ensureStarted();
    final token = _uuid.v4().replaceAll('-', '');
    final now = DateTime.now().toUtc();
    final expiresAt = now.add(lifetime);
    await _database.customStatement(
      'INSERT INTO sharing_records '
      '(id, event_id, session_id, token, target_file_path, share_channel, '
      'download_count, expires_at, revoked, created_at, updated_at) '
      'VALUES (?, ?, ?, ?, ?, ?, 0, ?, 0, ?, ?)',
      [
        _uuid.v4(),
        eventId,
        sessionId,
        token,
        relativeFilePath,
        'qr',
        expiresAt.millisecondsSinceEpoch ~/ 1000,
        now.millisecondsSinceEpoch ~/ 1000,
        now.millisecondsSinceEpoch ~/ 1000,
      ],
    );
    return 'http://$_hostAddress:${_server!.port}/share/$token';
  }

  Future<void> _handleRequest(HttpRequest request) async {
    if (request.method != 'GET') {
      request.response
        ..statusCode = HttpStatus.methodNotAllowed
        ..write('Method not allowed');
      await request.response.close();
      return;
    }
    final segments = request.uri.pathSegments;
    if (segments.length != 2 || segments.first != 'share') {
      request.response
        ..statusCode = HttpStatus.notFound
        ..write('Not found');
      await request.response.close();
      return;
    }
    final token = segments[1];
    var responseStarted = false;
    try {
      final rows = await _database.customSelect(
        'SELECT id, event_id, target_file_path, expires_at, revoked '
        'FROM sharing_records WHERE token = ? LIMIT 1',
        variables: [Variable.withString(token)],
      ).get();
      if (rows.isEmpty) {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
        return;
      }
      final row = rows.first;
      final expiresAt = row.read<int>('expires_at');
      final revoked = row.read<bool>('revoked');
      final now = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
      if (revoked || expiresAt <= now) {
        request.response
          ..statusCode = HttpStatus.gone
          ..write('This photo link has expired.');
        await request.response.close();
        return;
      }
      final eventId = row.read<String>('event_id');
      final relativePath = row.read<String>('target_file_path');
      final file = await _storage.resolveScopedFile(
        eventId: eventId,
        relativePath: relativePath,
      );
      if (!await file.exists()) {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
        return;
      }
      final extension = file.path.toLowerCase();
      request.response.headers
        ..contentType = ContentType(
          'image',
          extension.endsWith('.png') ? 'png' : 'jpeg',
        )
        ..set(HttpHeaders.cacheControlHeader, 'no-store')
        ..set('X-Content-Type-Options', 'nosniff')
        ..set('Content-Disposition', 'inline');
      responseStarted = true;
      await file.openRead().pipe(request.response);
      await _database.customStatement(
        'UPDATE sharing_records SET download_count = download_count + 1, updated_at = ? WHERE id = ?',
        [now, row.read<String>('id')],
      );
    } catch (error, stack) {
      debugPrint('Local share request failed: $error\n$stack');
      if (!responseStarted) {
        request.response
          ..statusCode = HttpStatus.internalServerError
          ..write('Unable to deliver this photo.');
        await request.response.close();
      } else {
        final socket = await request.response.detachSocket();
        socket.destroy();
      }
    }
  }

  Future<void> revoke(String token) async {
    await _database.customStatement(
      'UPDATE sharing_records SET revoked = 1, updated_at = ? WHERE token = ?',
      [DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000, token],
    );
  }

  Future<void> dispose() async {
    await _server?.close(force: true);
    _server = null;
    _hostAddress = null;
  }
}
