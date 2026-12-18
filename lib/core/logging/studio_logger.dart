import 'dart:collection';
import 'dart:developer' as developer;

enum LogLevel { debug, info, warning, error, hardware }

class StudioLogEntry {
  const StudioLogEntry({
    required this.timestamp,
    required this.level,
    required this.module,
    required this.message,
    this.error,
  });

  final DateTime timestamp;
  final LogLevel level;
  final String module;
  final String message;
  final Object? error;
}

/// Structured in-memory + developer log sink.
///
/// Never silently discards errors; keeps a bounded ring buffer for Operator
/// diagnostics until persistent rotating file logs are wired in Phase 1A.
class StudioLogger {
  StudioLogger({this.maxEntries = 300});

  final int maxEntries;
  final ListQueue<StudioLogEntry> _entries = ListQueue<StudioLogEntry>();

  List<StudioLogEntry> get entries => List.unmodifiable(_entries);

  void info(String module, String message) =>
      _record(LogLevel.info, module, message);

  void warning(String module, String message, [Object? error]) =>
      _record(LogLevel.warning, module, message, error: error);

  void error(
    String module,
    String message, {
    Object? error,
    StackTrace? stackTrace,
  }) =>
      _record(
        LogLevel.error,
        module,
        message,
        error: error,
        stackTrace: stackTrace,
      );

  void hardware(String module, String message, [Object? error]) =>
      _record(LogLevel.hardware, module, message, error: error);

  void _record(
    LogLevel level,
    String module,
    String message, {
    Object? error,
    StackTrace? stackTrace,
  }) {
    final entry = StudioLogEntry(
      timestamp: DateTime.now().toUtc(),
      level: level,
      module: module,
      message: message,
      error: error,
    );
    if (_entries.length >= maxEntries) {
      _entries.removeFirst();
    }
    _entries.addLast(entry);

    developer.log(
      '[${level.name.toUpperCase()}][$module] $message',
      name: 'IndianBoothsStudio',
      error: error,
      stackTrace: stackTrace,
    );
  }
}
