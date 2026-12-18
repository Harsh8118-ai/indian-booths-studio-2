import 'package:drift/drift.dart';

/// Isolated event workspaces.
@TableIndex(name: 'idx_events_status_date', columns: {#status, #eventDate})
class Events extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get eventType => text()();
  DateTimeColumn get eventDate => dateTime()();
  TextColumn get workspaceDir => text().unique()();
  TextColumn get status => text()();
  TextColumn get notes => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// 1-to-1 configuration scoped strictly to an event.
class EventSettingsTable extends Table {
  @override
  String get tableName => 'event_settings';

  TextColumn get eventId =>
      text().references(Events, #id, onDelete: KeyAction.cascade)();
  TextColumn get experienceMode => text()();
  IntColumn get photosPerSession => integer().withDefault(const Constant(4))();
  IntColumn get countdownSeconds => integer().withDefault(const Constant(3))();
  IntColumn get interShotDelaySeconds =>
      integer().withDefault(const Constant(2))();
  BoolColumn get allowRetakes => boolean().withDefault(const Constant(true))();
  IntColumn get maxRetakes => integer().withDefault(const Constant(2))();
  IntColumn get videoDurationSeconds =>
      integer().withDefault(const Constant(15))();
  TextColumn get printFormat =>
      text().withDefault(const Constant('standard4x6'))();
  IntColumn get defaultPrintCopies =>
      integer().withDefault(const Constant(1))();
  TextColumn get printApprovalMode =>
      text().withDefault(const Constant('guest'))();
  BoolColumn get slideshowEnabled =>
      boolean().withDefault(const Constant(true))();
  IntColumn get slideshowIntervalSeconds =>
      integer().withDefault(const Constant(5))();
  BoolColumn get qrSharingEnabled =>
      boolean().withDefault(const Constant(true))();
  IntColumn get qrExpiryMinutes =>
      integer().withDefault(const Constant(120))();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {eventId};
}

/// Reusable template definitions (global built-in or event-scoped).
class Templates extends Table {
  TextColumn get id => text()();
  TextColumn get eventId =>
      text().nullable().references(Events, #id, onDelete: KeyAction.cascade)();
  TextColumn get name => text()();
  TextColumn get sourceType => text()();
  TextColumn get printFormat => text()();
  IntColumn get canvasWidthPx => integer()();
  IntColumn get canvasHeightPx => integer()();
  IntColumn get dpi => integer().withDefault(const Constant(300))();
  TextColumn get slotsJson => text()();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Physical asset metadata for templates (files live on disk, never in SQLite).
class TemplateAssets extends Table {
  TextColumn get id => text()();
  TextColumn get templateId =>
      text().references(Templates, #id, onDelete: KeyAction.cascade)();
  TextColumn get assetRole => text()();
  TextColumn get relativePath => text()();
  TextColumn get mimeType => text()();
  IntColumn get widthPx => integer()();
  IntColumn get heightPx => integer()();
  IntColumn get byteSize => integer()();
  TextColumn get checksumSha256 => text()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Guest capture session records supporting startup crash recovery.
@TableIndex(
  name: 'idx_sessions_event_state',
  columns: {#eventId, #state, #startedAt},
)
class Sessions extends Table {
  TextColumn get id => text()();
  TextColumn get eventId =>
      text().references(Events, #id, onDelete: KeyAction.cascade)();
  TextColumn get templateId => text()
      .nullable()
      .references(Templates, #id, onDelete: KeyAction.setNull)();
  TextColumn get sessionType => text()();
  IntColumn get targetShotCount => integer()();
  TextColumn get state => text()();
  TextColumn get finalCompositionPath => text().nullable()();
  TextColumn get previewCompositionPath => text().nullable()();
  BoolColumn get approvedForSlideshow =>
      boolean().withDefault(const Constant(false))();
  DateTimeColumn get startedAt => dateTime()();
  DateTimeColumn get completedAt => dateTime().nullable()();
  DateTimeColumn get updatedAt => dateTime()();
  BoolColumn get recoveredFromCrash =>
      boolean().withDefault(const Constant(false))();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Individual captured photo or video metadata within a session.
@TableIndex(
  name: 'idx_captures_session_seq',
  columns: {#sessionId, #sequenceIndex},
)
class Captures extends Table {
  TextColumn get id => text()();
  TextColumn get sessionId =>
      text().references(Sessions, #id, onDelete: KeyAction.cascade)();
  TextColumn get eventId =>
      text().references(Events, #id, onDelete: KeyAction.cascade)();
  IntColumn get sequenceIndex => integer()();
  TextColumn get mediaType => text()();
  TextColumn get originalPath => text()();
  TextColumn get editedPath => text().nullable()();
  TextColumn get editRecipeJson => text().nullable()();
  BoolColumn get isSelected => boolean().withDefault(const Constant(true))();
  BoolColumn get isRetaken => boolean().withDefault(const Constant(false))();
  IntColumn get widthPx => integer()();
  IntColumn get heightPx => integer()();
  IntColumn get byteSize => integer()();
  TextColumn get checksumSha256 => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Persisted printer adapter configurations.
class PrinterSettingsTable extends Table {
  @override
  String get tableName => 'printer_settings';

  TextColumn get id => text()();
  TextColumn get displayName => text()();
  TextColumn get adapterType => text()();
  TextColumn get hardwareIdentifier => text()();
  TextColumn get paperSize => text().withDefault(const Constant('4x6'))();
  TextColumn get cutMode => text().withDefault(const Constant('standard'))();
  TextColumn get colorProfile => text().nullable()();
  BoolColumn get isDefault => boolean().withDefault(const Constant(false))();
  DateTimeColumn get lastConnectedAt => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Durable, idempotent print job queue.
@TableIndex(
  name: 'idx_print_jobs_status',
  columns: {#eventId, #status, #createdAt},
)
class PrintJobs extends Table {
  TextColumn get id => text()();
  TextColumn get eventId =>
      text().references(Events, #id, onDelete: KeyAction.cascade)();
  TextColumn get sessionId =>
      text().references(Sessions, #id, onDelete: KeyAction.cascade)();
  TextColumn get printerId => text()
      .nullable()
      .references(PrinterSettingsTable, #id, onDelete: KeyAction.setNull)();
  TextColumn get idempotencyKey => text().unique()();
  TextColumn get sourceFilePath => text()();
  TextColumn get printFormat => text()();
  IntColumn get copies => integer().withDefault(const Constant(1))();
  TextColumn get status => text()();
  TextColumn get statusDetail => text().nullable()();
  IntColumn get retryCount => integer().withDefault(const Constant(0))();
  TextColumn get errorMessage => text().nullable()();
  BoolColumn get isReprint => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get completedAt => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Local QR download tokens and sharing audit records.
@TableIndex(name: 'idx_sharing_token', columns: {#token})
class SharingRecords extends Table {
  TextColumn get id => text()();
  TextColumn get eventId =>
      text().references(Events, #id, onDelete: KeyAction.cascade)();
  TextColumn get sessionId =>
      text().references(Sessions, #id, onDelete: KeyAction.cascade)();
  TextColumn get token => text().unique()();
  TextColumn get targetFilePath => text()();
  TextColumn get shareChannel => text()();
  IntColumn get downloadCount => integer().withDefault(const Constant(0))();
  DateTimeColumn get expiresAt => dateTime()();
  BoolColumn get revoked => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Global typed application configuration key-value store.
class ApplicationSettingsTable extends Table {
  @override
  String get tableName => 'application_settings';

  TextColumn get key => text()();
  TextColumn get valueJson => text()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {key};
}
