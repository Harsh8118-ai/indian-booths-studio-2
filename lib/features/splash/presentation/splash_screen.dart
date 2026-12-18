import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/providers/studio_providers.dart';
import '../../../app/router/app_router.dart';
import '../../../core/config/app_constants.dart';
import '../../../core/design_system/app_colors.dart';
import '../../../core/design_system/app_spacing.dart';
import '../../events/application/event_controller.dart';
import '../../operator_auth/application/operator_auth_controller.dart';
import '../../settings/application/settings_controller.dart';

/// Injectable splash duration so tests can override with Duration.zero.
final splashMinDurationProvider = Provider<Duration>((ref) {
  return const Duration(milliseconds: 500);
});

class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen> {
  String _statusMessage = 'Initializing local database & workspace...';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _initializeAndProceed();
    });
  }

  Future<void> _initializeAndProceed() async {
    final logger = ref.read(studioLoggerProvider);
    final minDelay = ref.read(splashMinDurationProvider);
    final Future<void> delayFuture = minDelay > Duration.zero
        ? Future<void>.delayed(minDelay)
        : Future<void>.value();

    try {
      logger.info('Startup', 'Initializing ${AppConstants.appName}...');

      final db = ref.read(studioDatabaseProvider);
      final recoveryReport = await db.recoverInterruptedWork();
      if (recoveryReport.hasRecoveredItems) {
        logger.warning(
          'Startup',
          'Recovered interrupted sessions/jobs safely on launch.',
        );
      }

      if (mounted) {
        setState(() => _statusMessage = 'Verifying local media workspaces...');
      }
      await ref.read(mediaStorageServiceProvider).recoverStaleTempFiles();
      await ref.read(eventRepositoryProvider).recoverPendingEventDeletions();

      if (mounted) {
        setState(() => _statusMessage = 'Loading settings, credentials & events...');
      }
      await ref.read(operatorAuthProvider.notifier).initialize();
      await ref.read(settingsControllerProvider.future);
      await ref.read(eventControllerProvider.notifier).refresh();

      final cameraStatus = ref.read(cameraDriverProvider).currentSnapshot;
      final printerStatus = ref.read(printerAdapterProvider).currentSnapshot;
      logger.hardware('Startup', 'Camera: ${cameraStatus.statusMessage}');
      logger.hardware('Startup', 'Printer: ${printerStatus.statusMessage}');

      await delayFuture;
      if (!mounted) return;
      context.go(AppRoutes.welcome);
    } catch (error, stackTrace) {
      logger.error(
        'Startup',
        'Initialization encountered an error.',
        error: error,
        stackTrace: stackTrace,
      );
      await delayFuture;
      if (!mounted) return;
      context.go(AppRoutes.welcome);
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      backgroundColor: AppColors.ivoryBackground,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 72,
                    height: 72,
                    decoration: BoxDecoration(
                      color: AppColors.mutedOliveSoft,
                      borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
                      border: Border.all(color: AppColors.hairlineBorder),
                    ),
                    child: const Icon(
                      Icons.camera_outlined,
                      size: 34,
                      color: AppColors.mutedOliveDark,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Text(
                    AppConstants.appName.toUpperCase(),
                    textAlign: TextAlign.center,
                    style: textTheme.headlineSmall?.copyWith(
                      letterSpacing: 1.6,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'Commercial Offline Photo Booth Platform',
                    textAlign: TextAlign.center,
                    style: textTheme.bodyMedium,
                  ),
                  const SizedBox(height: AppSpacing.xl),
                  const SizedBox(
                    width: 28,
                    height: 28,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.4,
                      color: AppColors.mutedOlive,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    _statusMessage,
                    textAlign: TextAlign.center,
                    style: textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
