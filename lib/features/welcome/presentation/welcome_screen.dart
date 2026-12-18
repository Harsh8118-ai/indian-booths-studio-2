import 'dart:async';
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../app/router/app_router.dart';
import '../../../app/providers/studio_providers.dart';
import '../../../core/config/app_constants.dart';
import '../../../core/design_system/app_spacing.dart';
import '../../../shared/widgets/studio_button.dart';
import '../../../shared/widgets/studio_card.dart';
import '../../../shared/widgets/studio_status_badge.dart';
import '../../events/application/event_controller.dart';
import '../../operator_auth/application/operator_auth_controller.dart';
import 'guest_kiosk_theme.dart';

class WelcomeScreen extends ConsumerStatefulWidget {
  const WelcomeScreen({super.key});
  @override
  ConsumerState<WelcomeScreen> createState() => _WelcomeScreenState();
}
class _WelcomeScreenState extends ConsumerState<WelcomeScreen> {
  Timer? _attractTimer;
  int _attractIndex = 0;
  static const _attractLines = ['Step in. Strike a pose. Make a memory.', 'Your moment deserves the spotlight.', 'A little moment. A lifetime of memories.'];
  @override
  void initState() {
    super.initState();
    _attractTimer = Timer.periodic(const Duration(seconds: 6), (_) {
      if (mounted) setState(() => _attractIndex = (_attractIndex + 1) % _attractLines.length);
    });
  }
  @override
  void dispose() { _attractTimer?.cancel(); super.dispose(); }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final event = ref.watch(eventControllerProvider).activeEvent;
    final auth = ref.watch(operatorAuthProvider);
    final settings = event?.settings;
    final brandingFuture = event == null ? null : ref.read(mediaStorageServiceProvider).readGuestBranding(event.id);
    final theme = Theme.of(context);
    return FutureBuilder<Map<String, String>>(
      future: brandingFuture,
      builder: (context, snapshot) {
        final branding = snapshot.data ?? const <String, String>{};
        final palette = GuestKioskPalette.fromName(branding['theme']);
        final logoPath = branding['logoPath'];
        return Scaffold(
          backgroundColor: palette.background,
          body: SafeArea(child: LayoutBuilder(builder: (context, constraints) {
            final compact = constraints.maxWidth < 600;
            return Stack(children: [
              Positioned(top: -100, right: -100, child: Container(width: 330, height: 330, decoration: BoxDecoration(shape: BoxShape.circle, color: palette.accentSoft.withValues(alpha: .75)))),
              Column(children: [
                Padding(padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.md), child: Row(children: [
                  Container(width: 44, height: 44, decoration: BoxDecoration(color: palette.accent, borderRadius: BorderRadius.circular(13)), child: const Icon(Icons.camera_alt_outlined, color: Colors.white)),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('INDIAN BOOTHS', style: theme.textTheme.labelLarge?.copyWith(letterSpacing: 1.8, fontWeight: FontWeight.w700, color: palette.foreground)),
                    Text('STUDIO EXPERIENCE', style: theme.textTheme.labelSmall?.copyWith(letterSpacing: 1.4, color: palette.muted)),
                  ])),
                  IconButton(tooltip: auth.isAuthenticated ? 'Operator dashboard' : 'Operator access', onPressed: () => context.go(auth.isAuthenticated ? AppRoutes.operatorDashboard : AppRoutes.operatorLogin), icon: Icon(Icons.admin_panel_settings_outlined, color: palette.foreground)),
                ])),
                Expanded(child: Center(child: SingleChildScrollView(padding: const EdgeInsets.all(AppSpacing.lg), child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 760), child: Column(mainAxisSize: MainAxisSize.min, children: [
                  if (event != null && logoPath != null && logoPath.isNotEmpty)
                    FutureBuilder<File>(future: ref.read(mediaStorageServiceProvider).resolveScopedFile(eventId: event.id, relativePath: logoPath), builder: (context, fileSnapshot) => fileSnapshot.hasData && fileSnapshot.data!.existsSync() ? Padding(padding: const EdgeInsets.only(bottom: AppSpacing.lg), child: Image.file(fileSnapshot.data!, height: 88, fit: BoxFit.contain)) : const SizedBox.shrink()),
                  StudioStatusBadge(label: event == null ? 'BOOTH IS GETTING READY' : 'YOU ARE AT A LIVE EVENT', tone: event == null ? StudioBadgeTone.warning : StudioBadgeTone.success, icon: event == null ? Icons.event_busy_outlined : Icons.auto_awesome_outlined),
                  const SizedBox(height: AppSpacing.lg),
                  Text(event?.name ?? AppConstants.appName, textAlign: TextAlign.center, style: theme.textTheme.displaySmall?.copyWith(fontWeight: FontWeight.w700, height: 1.08, color: palette.foreground)),
                  const SizedBox(height: AppSpacing.md),
                  AnimatedSwitcher(duration: const Duration(milliseconds: 450), child: Text(event != null ? (branding['welcomeSubtitle']?.trim().isNotEmpty == true ? branding['welcomeSubtitle']! : _attractLines[_attractIndex]) : 'A photo experience made for the moments worth remembering.', key: ValueKey(event != null && branding['welcomeSubtitle']?.trim().isNotEmpty == true ? branding['welcomeSubtitle'] : _attractIndex), textAlign: TextAlign.center, style: theme.textTheme.titleMedium?.copyWith(color: palette.muted))),
                  const SizedBox(height: AppSpacing.xl),
                  if (event != null)
                    StudioCard(backgroundColor: palette.surface, padding: const EdgeInsets.all(AppSpacing.lg), child: Wrap(alignment: WrapAlignment.spaceEvenly, runSpacing: AppSpacing.md, children: [
                      _ExperienceDetail(icon: Icons.camera_alt_outlined, label: 'EXPERIENCE', value: settings!.experienceMode.label, palette: palette),
                      _ExperienceDetail(icon: Icons.photo_library_outlined, label: 'YOUR PHOTOS', value: '${settings.photosPerSession} shots', palette: palette),
                      _ExperienceDetail(icon: Icons.timer_outlined, label: 'COUNTDOWN', value: '${settings.countdownSeconds} seconds', palette: palette),
                      _ExperienceDetail(icon: Icons.print_outlined, label: 'PRINT', value: settings.printFormat.label, palette: palette),
                    ]))
                  else
                    StudioCard(child: const Padding(padding: EdgeInsets.all(AppSpacing.md), child: Text('The booth is not configured yet. Please ask the event host to prepare the experience.', textAlign: TextAlign.center))),
                  const SizedBox(height: AppSpacing.xl),
                  SizedBox(width: compact ? double.infinity : 440, child: StudioButton(label: event == null ? 'Experience Coming Soon' : 'Start Your Photo Experience', icon: Icons.arrow_forward_rounded, largeKiosk: true, isExpanded: true, onPressed: event == null ? null : () => context.push(AppRoutes.guestReady))),
                  const SizedBox(height: AppSpacing.md),
                  Text('A LITTLE MOMENT. A LIFETIME OF MEMORIES.', textAlign: TextAlign.center, style: theme.textTheme.labelSmall?.copyWith(letterSpacing: 1.6, color: palette.muted)),
                ])))),
                Padding(padding: const EdgeInsets.all(AppSpacing.md), child: Text('Please ask the booth attendant if you need assistance.', style: theme.textTheme.bodySmall?.copyWith(color: palette.muted))),
              ]),
            ]);
          })),
        );
      },
    );
  }
}
class _ExperienceDetail extends StatelessWidget {
  const _ExperienceDetail({required this.icon, required this.label, required this.value, required this.palette});
  final IconData icon; final String label; final String value; final GuestKioskPalette palette;
  @override
  Widget build(BuildContext context) => SizedBox(width: 145, child: Column(children: [
    Icon(icon, size: 23, color: palette.accent), const SizedBox(height: AppSpacing.xs),
    Text(label, style: Theme.of(context).textTheme.labelSmall?.copyWith(letterSpacing: 1, color: palette.muted)),
    const SizedBox(height: 3), Text(value, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleSmall?.copyWith(color: palette.foreground)),
  ]));
}