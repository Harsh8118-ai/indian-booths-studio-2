class StorageHealthReport {
  const StorageHealthReport({
    required this.availableBytes,
    required this.usedByStudioBytes,
    required this.isLowStorageWarning,
    required this.isCriticalBlock,
    this.isCapacityVerified = true,
  });

  /// Free bytes on the workspace partition, or `null` if the current platform
  /// cannot verify device capacity (never substituted with a fake fallback).
  final int? availableBytes;
  final int usedByStudioBytes;
  final bool isLowStorageWarning;
  final bool isCriticalBlock;
  final bool isCapacityVerified;
}

abstract interface class StorageEngine {
  Future<StorageHealthReport> checkStorageHealth();
  Future<String> resolveEventWorkspacePath(String eventId);
}
