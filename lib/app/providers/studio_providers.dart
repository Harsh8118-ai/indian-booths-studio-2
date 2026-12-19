import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/logging/studio_logger.dart';
import '../../core/security/pin_hasher.dart';
import '../../core/security/secure_credential_store.dart';
import '../../core/storage/media_storage_service.dart';
import '../../data/database/database_connection.dart';
import '../../data/database/studio_database.dart';
import '../../data/events/drift_event_repository.dart';
import '../../data/settings/drift_settings_repository.dart';
import '../../data/printing/printer_profile_repository.dart';
import '../../data/templates/drift_template_repository.dart';
import '../../domain/camera/camera_driver.dart';
import '../../domain/capture/session_lifecycle_manager.dart';
import '../../domain/events/event_repository.dart';
import '../../domain/printing/printer_adapter.dart';
import '../../domain/printing/print_queue_manager.dart';
import '../../domain/processing/template_composition_service.dart';
import '../../domain/processing/image_processor.dart';
import '../../domain/settings/app_settings.dart';
import '../../domain/templates/template_repository.dart';
import '../../hardware/camera/mobile_camera_driver.dart';
import '../../hardware/printing/android_os_spooler_printer_adapter.dart';
import '../../hardware/sharing/local_share_server.dart';

final studioLoggerProvider = Provider<StudioLogger>((ref) {
  return StudioLogger();
});

final studioDatabaseProvider = Provider<StudioDatabase>((ref) {
  final logger = ref.watch(studioLoggerProvider);
  final db = StudioDatabase(openStudioDatabaseExecutor(), logger: logger);
  ref.onDispose(() {
    db.close();
  });
  return db;
});

final mediaStorageServiceProvider = Provider<MediaStorageService>((ref) {
  final logger = ref.watch(studioLoggerProvider);
  return MediaStorageService(logger: logger);
});

final secureCredentialStoreProvider = Provider<SecureCredentialStore>((ref) {
  return FlutterSecureCredentialStore();
});

final pinKdfConfigProvider = Provider<PinKdfConfig>((ref) {
  return PinKdfConfig.production;
});

final eventRepositoryProvider = Provider<EventRepository>((ref) {
  final db = ref.watch(studioDatabaseProvider);
  final storage = ref.watch(mediaStorageServiceProvider);
  final logger = ref.watch(studioLoggerProvider);
  return DriftEventRepository(
    database: db,
    storageService: storage,
    logger: logger,
  );
});

final settingsRepositoryProvider = Provider<SettingsRepository>((ref) {
  final db = ref.watch(studioDatabaseProvider);
  return DriftSettingsRepository(database: db);
});

final mobileCameraDriverProvider = Provider<MobileCameraDriver>((ref) {
  final storage = ref.watch(mediaStorageServiceProvider);
  final driver = MobileCameraDriver(storageEngine: storage);
  ref.onDispose(driver.dispose);
  return driver;
});

final cameraDriverProvider = Provider<CameraDriver>((ref) {
  return ref.watch(mobileCameraDriverProvider);
});

final printerAdapterProvider = Provider<PrinterAdapter>((ref) {
  final adapter = AndroidOsSpoolerPrinterAdapter();
  ref.onDispose(adapter.dispose);
  return adapter;
});

final templateRepositoryProvider = Provider<TemplateRepository>((ref) {
  return DriftTemplateRepository(ref.watch(studioDatabaseProvider));
});

final templateCompositionServiceProvider = Provider<TemplateCompositionService>(
  (ref) => const TemplateCompositionService(),
);

final imageProcessorProvider = Provider<ImageProcessor>(
  (ref) => const RasterImageProcessor(),
);

final localShareServerProvider = Provider<LocalShareServer>((ref) {
  final server = LocalShareServer(
    database: ref.watch(studioDatabaseProvider),
    storage: ref.watch(mediaStorageServiceProvider),
  );
  ref.onDispose(server.dispose);
  return server;
});

final printQueueManagerProvider = Provider<PrintQueueManager>((ref) {
  return PrintQueueManager(
    database: ref.watch(studioDatabaseProvider),
    storage: ref.watch(mediaStorageServiceProvider),
    adapter: ref.watch(printerAdapterProvider),
  );
});

final printerProfileRepositoryProvider = Provider<PrinterProfileRepository>(
  (ref) => PrinterProfileRepository(ref.watch(studioDatabaseProvider)),
);
final printerProfilesProvider = FutureProvider<List<PrinterProfile>>(
  (ref) => ref.watch(printerProfileRepositoryProvider).list(),
);

final sessionLifecycleManagerProvider = Provider<SessionLifecycleManager>((
  ref,
) {
  return SessionLifecycleManager(
    database: ref.watch(studioDatabaseProvider),
    storage: ref.watch(mediaStorageServiceProvider),
  );
});
