class SlideshowConfig {
  const SlideshowConfig({
    this.intervalSeconds = 5,
    this.showEventBranding = true,
    this.useExternalDisplay = false,
  });

  final int intervalSeconds;
  final bool showEventBranding;
  final bool useExternalDisplay;
}

abstract interface class SlideshowController {
  bool get isActive;
  Future<void> start({required String eventId, required SlideshowConfig config});
  Future<void> stop();
}
