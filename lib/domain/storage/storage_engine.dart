class StorageHealthReport {
  const StorageHealthReport({
    required this.availableBytes,
    required this.usedByStudioBytes,
    required this.isLowStorageWarning,
    required this.isCriticalBlock,
  });

  final int availableBytes;
  final int usedByStudioBytes;
  final bool isLowStorageWarning;
  final bool isCriticalBlock;
}

abstract interface class StorageEngine {
  Future<StorageHealthReport> checkStorageHealth();
  Future<String> resolveEventWorkspacePath(String eventId);
}
