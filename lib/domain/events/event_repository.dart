import 'event_models.dart';

/// Contract for isolated persistent event workspace storage.
abstract interface class EventRepository {
  Future<List<StudioEvent>> listEvents();
  Future<StudioEvent?> getEventById(String eventId);
  Future<EventSettings?> getEventSettings(String eventId);
  Future<StudioEvent?> getActiveEvent();
  Future<StudioEvent> createEvent({
    required String name,
    required EventType eventType,
    required DateTime eventDate,
    EventSettings? settings,
  });
  Future<void> setActiveEvent(String eventId);
  Future<void> updateEvent(StudioEvent event);
  Future<void> archiveEvent(String eventId);
  Future<void> deleteEvent(String eventId);

  /// Finishes event deletions interrupted by an application/process crash.
  Future<void> recoverPendingEventDeletions();
}
