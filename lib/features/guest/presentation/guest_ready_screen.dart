import 'dart:async';
import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import '../../../app/router/app_router.dart';
import '../../../core/design_system/app_spacing.dart';
import '../../../app/providers/studio_providers.dart';
import '../../../shared/widgets/studio_button.dart';
import '../../../shared/widgets/studio_card.dart';
import '../../events/application/event_controller.dart';
import '../../welcome/presentation/guest_kiosk_theme.dart';

class GuestReadyScreen extends ConsumerStatefulWidget {
  const GuestReadyScreen({super.key});
  @override
  ConsumerState<GuestReadyScreen> createState() => _GuestReadyScreenState();
}
class _GuestReadyScreenState extends ConsumerState<GuestReadyScreen> {
  Timer? _idleTimer;
  int _remaining = 90;
  Timer? _countdownTimer;
  void _resetIdle() {
    _idleTimer?.cancel(); _countdownTimer?.cancel();
    _remaining = 90;
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) { timer.cancel(); return; }
      setState(() => _remaining--);
      if (_remaining <= 0) { timer.cancel(); context.go(AppRoutes.welcome); }
    });
  }
  @override
  void initState() { super.initState(); _resetIdle(); }
  @override
  void dispose() { _idleTimer?.cancel(); _countdownTimer?.cancel(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final event = ref.watch(eventControllerProvider).activeEvent;
    final theme = Theme.of(context);
    if (event == null) {
      return Scaffold(body: Center(child: StudioCard(child: Column(mainAxisSize: MainAxisSize.min, children: [
      const Icon(Icons.event_busy_outlined, size: 42), const SizedBox(height: AppSpacing.md),
      const Text('This experience is not available right now.'),
      const SizedBox(height: AppSpacing.md), StudioButton(label: 'Back to Welcome', onPressed: () => context.go(AppRoutes.welcome)),
    ]))));
    }
    final brandingFuture = ref.read(mediaStorageServiceProvider).readGuestBranding(event.id);
    final settings = event.settings;
    final steps = <(IconData, String, String)>[
      (Icons.face_retouching_natural_outlined, 'Get into position', 'Stand comfortably in front of the camera and look towards the lens.'),
      (Icons.timer_outlined, 'Follow the countdown', 'The booth will count down before each photo. Get your pose ready.'),
      (Icons.auto_awesome_outlined, 'Have fun with every shot', 'You will take ${settings.photosPerSession} photos in this session.'),
      (Icons.check_circle_outline, 'Review your result', 'Your finished photo layout will be prepared when all shots are captured.'),
    ];
    return Listener(onPointerDown: (_) => _resetIdle(), onPointerMove: (_) => _resetIdle(), child: FutureBuilder<Map<String, String>>(future: brandingFuture, builder: (context, snapshot) {
      final branding = snapshot.data ?? const <String, String>{};
      final palette = GuestKioskPalette.fromName(branding['theme']);
      final logoPath = branding['logoPath'];
      return Scaffold(backgroundColor: palette.background, appBar: AppBar(backgroundColor: palette.background, foregroundColor: palette.foreground, title: Text(event.name), leading: IconButton(tooltip: 'Back', onPressed: () => context.go(AppRoutes.welcome), icon: const Icon(Icons.arrow_back))),
        body: SafeArea(child: Center(child: SingleChildScrollView(padding: const EdgeInsets.all(AppSpacing.lg), child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 680), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (logoPath != null && logoPath.isNotEmpty) FutureBuilder<File>(future: ref.read(mediaStorageServiceProvider).resolveScopedFile(eventId: event.id, relativePath: logoPath), builder: (context, fileSnapshot) => fileSnapshot.hasData && fileSnapshot.data!.existsSync() ? Padding(padding: const EdgeInsets.only(bottom: AppSpacing.md), child: Image.file(fileSnapshot.data!, height: 84, fit: BoxFit.contain)) : const SizedBox.shrink()),
          Text(branding['readyTitle']?.trim().isNotEmpty == true ? branding['readyTitle']! : 'Ready for your close-up?', style: theme.textTheme.displaySmall?.copyWith(color: palette.foreground), textAlign: TextAlign.center),
          if (branding['readySubtitle']?.trim().isNotEmpty == true) Padding(padding: const EdgeInsets.only(top: AppSpacing.sm), child: Text(branding['readySubtitle']!, style: theme.textTheme.titleMedium?.copyWith(color: palette.muted), textAlign: TextAlign.center)),
          const SizedBox(height: AppSpacing.sm),
          Text(branding['instructionIntro']?.trim().isNotEmpty == true ? branding['instructionIntro']! : 'Here is how your photo experience will work.', style: theme.textTheme.titleMedium?.copyWith(color: palette.muted), textAlign: TextAlign.center),
          const SizedBox(height: AppSpacing.xl),
          for (var i = 0; i < steps.length; i++) ...[
            StudioCard(backgroundColor: palette.surface, child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(width: 48, height: 48, decoration: BoxDecoration(color: palette.accentSoft, borderRadius: BorderRadius.circular(14)), child: Icon(steps[i].$1, color: palette.accent)),
              const SizedBox(width: AppSpacing.md), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${i + 1}. ${steps[i].$2}', style: theme.textTheme.titleMedium?.copyWith(color: palette.foreground)),
                const SizedBox(height: AppSpacing.xxs), Text(steps[i].$3, style: theme.textTheme.bodyMedium?.copyWith(color: palette.muted)),
              ])),
            ])), const SizedBox(height: AppSpacing.sm),
          ],
          const SizedBox(height: AppSpacing.md),
          StudioCard(backgroundColor: palette.accentSoft, child: Row(children: [
            Icon(Icons.photo_camera_outlined, size: 28, color: palette.accent), const SizedBox(width: AppSpacing.md),
            Expanded(child: Text('${settings.photosPerSession} photos • ${settings.countdownSeconds}-second countdown • ${settings.experienceMode.label}', style: theme.textTheme.titleSmall?.copyWith(color: palette.foreground))),
          ])),
          const SizedBox(height: AppSpacing.md),
          Text('Returning to welcome in $_remaining seconds if there is no activity.', textAlign: TextAlign.center, style: theme.textTheme.bodySmall?.copyWith(color: palette.muted)),
          const SizedBox(height: AppSpacing.md),
          StudioButton(label: 'I’m Ready — Start Camera', icon: Icons.camera_alt_outlined, largeKiosk: true, isExpanded: true, onPressed: () { _idleTimer?.cancel(); _countdownTimer?.cancel(); context.push(AppRoutes.guestCapture); }),
          const SizedBox(height: AppSpacing.sm),
          TextButton(onPressed: () => context.go(AppRoutes.welcome), child: const Text('Back to welcome screen')),
        ]))))));
    }));
  }
}