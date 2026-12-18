import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers/studio_providers.dart';
import '../../../domain/events/event_models.dart';

class EventsState {
  const EventsState({
    this.events = const <StudioEvent>[],
    this.activeEvent,
    this.isLoading = false,
    this.errorMessage,
  });

  final List<StudioEvent> events;
  final StudioEvent? activeEvent;
  final bool isLoading;
  final String? errorMessage;

  EventsState copyWith({
    List<StudioEvent>? events,
    StudioEvent? activeEvent,
    bool clearActiveEvent = false,
    bool? isLoading,
    String? errorMessage,
    bool clearError = false,
  }) {
    return EventsState(
      events: events ?? this.events,
      activeEvent: clearActiveEvent ? null : (activeEvent ?? this.activeEvent),
      isLoading: isLoading ?? this.isLoading,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

class EventController extends Notifier<EventsState> {
  @override
  EventsState build() {
    return const EventsState();
  }

  Future<void> refresh() async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final repo = ref.read(eventRepositoryProvider);
      final events = await repo.listEvents();
      final active = await repo.getActiveEvent();
      state = EventsState(
        events: events,
        activeEvent: active,
        isLoading: false,
      );
    } catch (error, stackTrace) {
      ref.read(studioLoggerProvider).error(
            'Events',
            'Failed to load events.',
            error: error,
            stackTrace: stackTrace,
          );
      state = state.copyWith(
        isLoading: false,
        errorMessage: 'Unable to load events: $error',
      );
    }
  }

  Future<StudioEvent?> createEvent({
    required String name,
    required EventType eventType,
    required DateTime eventDate,
    EventSettings? settings,
  }) async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final repo = ref.read(eventRepositoryProvider);
      final created = await repo.createEvent(
        name: name,
        eventType: eventType,
        eventDate: eventDate,
        settings: settings,
      );
      await refresh();
      return created;
    } catch (error, stackTrace) {
      ref.read(studioLoggerProvider).error(
            'Events',
            'Failed to create event.',
            error: error,
            stackTrace: stackTrace,
          );
      state = state.copyWith(
        isLoading: false,
        errorMessage: error.toString(),
      );
      return null;
    }
  }

  Future<void> selectActiveEvent(String eventId) async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final repo = ref.read(eventRepositoryProvider);
      await repo.setActiveEvent(eventId);
      ref
          .read(studioLoggerProvider)
          .info('Events', 'Switched active event to $eventId.');
      await refresh();
    } catch (error, stackTrace) {
      ref.read(studioLoggerProvider).error(
            'Events',
            'Failed to switch event.',
            error: error,
            stackTrace: stackTrace,
          );
      state = state.copyWith(
        isLoading: false,
        errorMessage: error.toString(),
      );
    }
  }

  Future<void> updateEvent(StudioEvent event) async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final repo = ref.read(eventRepositoryProvider);
      await repo.updateEvent(event);
      ref
          .read(studioLoggerProvider)
          .info('Events', 'Updated event "${event.name}" (${event.id}).');
      await refresh();
    } catch (error, stackTrace) {
      ref.read(studioLoggerProvider).error(
            'Events',
            'Failed to update event.',
            error: error,
            stackTrace: stackTrace,
          );
      state = state.copyWith(
        isLoading: false,
        errorMessage: error.toString(),
      );
    }
  }

  Future<void> archiveEvent(String eventId) async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final repo = ref.read(eventRepositoryProvider);
      await repo.archiveEvent(eventId);
      ref.read(studioLoggerProvider).info('Events', 'Archived event $eventId.');
      await refresh();
    } catch (error, stackTrace) {
      ref.read(studioLoggerProvider).error(
            'Events',
            'Failed to archive event.',
            error: error,
            stackTrace: stackTrace,
          );
      state = state.copyWith(
        isLoading: false,
        errorMessage: error.toString(),
      );
    }
  }

  Future<void> deleteEvent(String eventId) async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final repo = ref.read(eventRepositoryProvider);
      await repo.deleteEvent(eventId);
      await refresh();
    } catch (error, stackTrace) {
      ref.read(studioLoggerProvider).error(
            'Events',
            'Failed to delete event.',
            error: error,
            stackTrace: stackTrace,
          );
      state = state.copyWith(
        isLoading: false,
        errorMessage: error.toString(),
      );
    }
  }
}

final eventControllerProvider =
    NotifierProvider<EventController, EventsState>(EventController.new);
