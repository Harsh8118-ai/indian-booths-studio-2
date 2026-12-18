import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/events/presentation/event_selection_screen.dart';
import '../../features/capture/presentation/capture_screen.dart';
import '../../features/guest/presentation/guest_ready_screen.dart';
import '../../features/operator_auth/application/operator_auth_controller.dart';
import '../../features/operator_auth/presentation/operator_login_screen.dart';
import '../../features/operator_dashboard/presentation/operator_dashboard_screen.dart';
import '../../features/settings/presentation/settings_screen.dart';
import '../../features/slideshow/presentation/slideshow_screen.dart';
import '../../features/splash/presentation/splash_screen.dart';
import '../../features/welcome/presentation/welcome_screen.dart';

abstract final class AppRoutes {
  static const String splash = '/splash';
  static const String welcome = '/welcome';
  static const String operatorLogin = '/operator/login';
  static const String operatorDashboard = '/operator/dashboard';
  static const String operatorEvents = '/operator/events';
  static const String operatorSettings = '/operator/settings';
  static const String guestReady = '/guest/ready';
  static const String guestCapture = '/guest/capture';
  static const String operatorCapture = '/operator/capture';
  static const String operatorSlideshow = '/operator/slideshow';
}

/// Bridges Riverpod auth state to GoRouter's refreshListenable without
/// rebuilding the entire GoRouter instance on every auth toggle.
class _RouterAuthNotifier extends ChangeNotifier {
  _RouterAuthNotifier(this.ref) {
    ref.listen<OperatorAuthState>(operatorAuthProvider, (_, _) {
      notifyListeners();
    });
  }

  final Ref ref;

  bool get isAuthenticated => ref.read(operatorAuthProvider).isAuthenticated;
}

final appRouterProvider = Provider<GoRouter>((ref) {
  final authNotifier = _RouterAuthNotifier(ref);
  ref.onDispose(authNotifier.dispose);

  return GoRouter(
    initialLocation: AppRoutes.splash,
    refreshListenable: authNotifier,
    redirect: (context, state) {
      final path = state.matchedLocation;
      final isProtectedOperatorRoute = path == AppRoutes.operatorDashboard ||
          path == AppRoutes.operatorEvents ||
          path == AppRoutes.operatorSettings ||
          path == AppRoutes.operatorCapture ||
          path == AppRoutes.operatorSlideshow;

      if (isProtectedOperatorRoute && !authNotifier.isAuthenticated) {
        return AppRoutes.operatorLogin;
      }

      if (path == AppRoutes.operatorLogin && authNotifier.isAuthenticated) {
        return AppRoutes.operatorDashboard;
      }

      return null;
    },
    routes: [
      GoRoute(
        path: AppRoutes.splash,
        builder: (context, state) => const SplashScreen(),
      ),
      GoRoute(
        path: AppRoutes.welcome,
        builder: (context, state) => const WelcomeScreen(),
      ),
      GoRoute(
        path: AppRoutes.operatorLogin,
        builder: (context, state) => const OperatorLoginScreen(),
      ),
      GoRoute(
        path: AppRoutes.operatorDashboard,
        builder: (context, state) => const OperatorDashboardScreen(),
      ),
      GoRoute(
        path: AppRoutes.operatorEvents,
        builder: (context, state) => const EventSelectionScreen(),
      ),
      GoRoute(
        path: AppRoutes.guestReady,
        builder: (context, state) => const GuestReadyScreen(),
      ),
      GoRoute(
        path: AppRoutes.guestCapture,
        builder: (context, state) => const CaptureScreen(isGuestMode: true),
      ),
      GoRoute(
        path: AppRoutes.operatorCapture,
        builder: (context, state) => const CaptureScreen(isGuestMode: false),
      ),
      GoRoute(
        path: AppRoutes.operatorSlideshow,
        builder: (context, state) => const SlideshowScreen(),
      ),
      GoRoute(
        path: AppRoutes.operatorSettings,
        builder: (context, state) => const SettingsScreen(),
      ),
    ],
  );
});
