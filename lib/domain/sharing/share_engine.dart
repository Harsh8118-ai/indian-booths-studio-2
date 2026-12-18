class ShareToken {
  const ShareToken({
    required this.id,
    required this.eventId,
    required this.sessionId,
    required this.token,
    required this.targetRelativePath,
    required this.expiresAt,
  });

  final String id;
  final String eventId;
  final String sessionId;
  final String token;
  final String targetRelativePath;
  final DateTime expiresAt;
}

abstract interface class LocalShareServer {
  bool get isRunning;
  Future<void> start({required int port});
  Future<void> stop();
  Future<ShareToken> createDownloadToken({
    required String eventId,
    required String sessionId,
    required String targetRelativePath,
    required Duration ttl,
  });
}
