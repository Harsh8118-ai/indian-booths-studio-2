import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:drift/drift.dart' show Variable;
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../app/providers/studio_providers.dart';
import '../../../app/router/app_router.dart';
import '../../../core/design_system/app_colors.dart';
import '../../../core/design_system/app_spacing.dart';
import '../../../data/printing/printer_profile_repository.dart';
import '../../../domain/camera/camera_driver.dart';
import '../../../domain/events/event_models.dart';
import '../../../domain/printing/printer_adapter.dart';
import '../../../domain/storage/storage_engine.dart';
import '../../../shared/widgets/section_header.dart';
import '../../../shared/widgets/studio_button.dart';
import '../../../shared/widgets/studio_card.dart';
import '../../../shared/widgets/studio_nav_rail.dart';
import '../../../shared/widgets/studio_status_badge.dart';
import '../../../shared/widgets/template_layout_thumbnail.dart';
import '../../../domain/templates/template_package_service.dart';
import '../../events/application/event_controller.dart';
import 'analytics/event_operations_analytics.dart';
import 'import_template_dialog.dart';
import 'photo_editor_dialog.dart';
import 'custom_template_dialog.dart';
import 'overlay_manager_dialog.dart';
import '../../operator_auth/application/operator_auth_controller.dart';
import '../../../domain/templates/template_catalog.dart';
import '../../../domain/templates/template_models.dart';

class OperatorDashboardScreen extends ConsumerStatefulWidget {
  const OperatorDashboardScreen({super.key});

  @override
  ConsumerState<OperatorDashboardScreen> createState() =>
      _OperatorDashboardScreenState();
}

class _OperatorDashboardScreenState
    extends ConsumerState<OperatorDashboardScreen> {
  int _selectedSection = 0;

  static const _navItems = <StudioNavItem>[
    StudioNavItem(
      label: 'Overview',
      icon: Icons.dashboard_outlined,
      selectedIcon: Icons.dashboard,
    ),
    StudioNavItem(
      label: 'Camera',
      icon: Icons.camera_alt_outlined,
      selectedIcon: Icons.camera_alt,
    ),
    StudioNavItem(
      label: 'Printer',
      icon: Icons.print_outlined,
      selectedIcon: Icons.print,
    ),
    StudioNavItem(
      label: 'Templates',
      icon: Icons.view_quilt_outlined,
      selectedIcon: Icons.view_quilt,
    ),
    StudioNavItem(
      label: 'Gallery',
      icon: Icons.photo_library_outlined,
      selectedIcon: Icons.photo_library,
    ),
  ];

  void _lockAndReturnToGuest() {
    ref.read(operatorAuthProvider.notifier).lockOperatorMode();
    context.go(AppRoutes.welcome);
  }

  @override
  Widget build(BuildContext context) {
    final eventsState = ref.watch(eventControllerProvider);
    final activeEvent = eventsState.activeEvent;
    final cameraSnapshot = ref.watch(cameraDriverProvider).currentSnapshot;
    final printerSnapshot = ref.watch(printerAdapterProvider).currentSnapshot;

    return StudioAdaptiveShell(
      items: _navItems,
      selectedIndex: _selectedSection,
      onSelected: (index) => setState(() => _selectedSection = index),
      appBar: AppBar(
        title: Text(_navItems[_selectedSection].label),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: AppSpacing.xs),
            child: StudioButton(
              label: 'Events',
              icon: Icons.event_note_outlined,
              variant: StudioButtonVariant.secondary,
              onPressed: () => context.go(AppRoutes.operatorEvents),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: AppSpacing.xs),
            child: IconButton(
              tooltip: 'Settings',
              icon: const Icon(Icons.settings_outlined),
              onPressed: () => context.go(AppRoutes.operatorSettings),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: AppSpacing.md),
            child: IconButton(
              tooltip: 'Lock & Guest Welcome',
              icon: const Icon(Icons.lock_outline),
              onPressed: _lockAndReturnToGuest,
            ),
          ),
        ],
      ),
      railHeader: Column(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: AppColors.mutedOliveSoft,
              borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
            ),
            child: const Icon(
              Icons.camera_outlined,
              color: AppColors.mutedOliveDark,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'STUDIO',
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(letterSpacing: 1.4, color: AppColors.charcoalInk),
          ),
        ],
      ),
      railFooter: IconButton(
        tooltip: 'Settings',
        icon: const Icon(Icons.settings_outlined),
        onPressed: () => context.go(AppRoutes.operatorSettings),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: switch (_selectedSection) {
          0 => _OverviewTab(
            activeEvent: activeEvent,
            cameraSnapshot: cameraSnapshot,
            printerSnapshot: printerSnapshot,
            onManageEvents: () => context.go(AppRoutes.operatorEvents),
            onOpenSettings: () => context.go(AppRoutes.operatorSettings),
            onOpenGuestWelcome: _lockAndReturnToGuest,
          ),
          1 => _CameraTab(
            activeEvent: activeEvent,
            cameraSnapshot: cameraSnapshot,
            onStartCapture: () => context.push(AppRoutes.operatorCapture),
          ),
          2 => _PrinterTab(
            activeEvent: activeEvent,
            printerSnapshot: printerSnapshot,
          ),
          3 => _TemplatesTab(activeEvent: activeEvent),
          _ => _GalleryTab(activeEvent: activeEvent),
        },
      ),
    );
  }
}

class _OverviewTab extends ConsumerWidget {
  const _OverviewTab({
    required this.activeEvent,
    required this.cameraSnapshot,
    required this.printerSnapshot,
    required this.onManageEvents,
    required this.onOpenSettings,
    required this.onOpenGuestWelcome,
  });

  final StudioEvent? activeEvent;
  final CameraHealthSnapshot cameraSnapshot;
  final PrinterHealthSnapshot printerSnapshot;
  final VoidCallback onManageEvents;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenGuestWelcome;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stats = activeEvent?.statistics ?? const EventStatistics();
    final analytics = activeEvent == null
        ? null
        : ref.watch(eventOperationsAnalyticsProvider(activeEvent!.id));
    final storageHealth = ref.watch(_storageHealthProvider);
    final dateText = activeEvent != null
        ? DateFormat.yMMMd().format(activeEvent!.eventDate.toLocal())
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          title: 'Operator Overview',
          subtitle:
              'Live booth workspace, hardware readiness, and quick actions.',
          trailing: StudioButton(
            label: 'Manage Events',
            icon: Icons.swap_horiz,
            onPressed: onManageEvents,
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        StudioCard(
          backgroundColor: AppColors.warmGreySurface,
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    StudioStatusBadge(
                      label: activeEvent != null
                          ? 'Active Event Workspace'
                          : 'No Event Selected',
                      tone: activeEvent != null
                          ? StudioBadgeTone.success
                          : StudioBadgeTone.warning,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      activeEvent?.name ??
                          'Create or activate an event to begin',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      activeEvent != null
                          ? '${activeEvent!.eventType.label} • $dateText • '
                                '${activeEvent!.settings.experienceMode.label}'
                          : 'Each event maintains isolated media, sessions, templates, and statistics.',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              StudioButton(
                label: activeEvent != null ? 'Switch Event' : 'Create Event',
                variant: StudioButtonVariant.secondary,
                onPressed: onManageEvents,
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        Wrap(
          spacing: AppSpacing.md,
          runSpacing: AppSpacing.md,
          children: [
            _MetricCard(
              label: 'Total Sessions',
              value: '${stats.totalSessions}',
              icon: Icons.people_outline,
            ),
            _MetricCard(
              label: 'Captured Photos',
              value: '${stats.totalPhotos}',
              icon: Icons.photo_outlined,
            ),
            _MetricCard(
              label: 'Captured Videos',
              value: '${stats.totalVideos}',
              icon: Icons.videocam_outlined,
            ),
            _MetricCard(
              label: 'Completed Prints',
              value: '${stats.completedPrintJobs}',
              icon: Icons.print_outlined,
            ),
          ],
        ),
        if (activeEvent != null) ...[
          const SizedBox(height: AppSpacing.md),
          analytics!.when(
            loading: () => const StudioCard(child: LinearProgressIndicator()),
            error: (error, stack) => StudioCard(
              child: Text('Event operations analytics unavailable: $error'),
            ),
            data: (data) => _EventOperationsPanel(data: data),
          ),
        ],
        const SizedBox(height: AppSpacing.lg),
        LayoutBuilder(
          builder: (context, constraints) {
            final useColumns = constraints.maxWidth >= 740;
            final cameraCard = _HardwareSummaryCard(
              title: 'Camera Hardware',
              statusLabel: cameraSnapshot.status.name.toUpperCase(),
              message: cameraSnapshot.statusMessage,
              icon: Icons.camera_alt_outlined,
            );
            final printerCard = _HardwareSummaryCard(
              title: 'Printer Hardware',
              statusLabel: printerSnapshot.status.name.toUpperCase(),
              message: printerSnapshot.statusMessage,
              icon: Icons.print_outlined,
            );
            if (!useColumns) {
              return Column(
                children: [
                  cameraCard,
                  const SizedBox(height: AppSpacing.md),
                  printerCard,
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: cameraCard),
                const SizedBox(width: AppSpacing.md),
                Expanded(child: printerCard),
              ],
            );
          },
        ),
        const SizedBox(height: AppSpacing.lg),
        storageHealth.when(
          loading: () => const StudioCard(child: LinearProgressIndicator()),
          error: (error, _) =>
              StudioCard(child: Text('Storage monitor unavailable: $error')),
          data: (report) {
            final freeText =
                report.isCapacityVerified && report.availableBytes != null
                ? '${(report.availableBytes! / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB free'
                : 'Free space unavailable (unverified on this platform)';
            final usedMb = (report.usedByStudioBytes / (1024 * 1024))
                .toStringAsFixed(1);
            final tone = !report.isCapacityVerified
                ? StudioBadgeTone.neutral
                : report.isCriticalBlock
                ? StudioBadgeTone.error
                : report.isLowStorageWarning
                ? StudioBadgeTone.warning
                : StudioBadgeTone.success;
            final label = !report.isCapacityVerified
                ? 'UNVERIFIED'
                : report.isCriticalBlock
                ? 'CRITICAL SPACE'
                : report.isLowStorageWarning
                ? 'LOW STORAGE'
                : 'HEALTHY';
            return StudioCard(
              child: Row(
                children: [
                  const Icon(
                    Icons.storage_outlined,
                    color: AppColors.charcoalInk,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Device Storage Monitor',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        Text(
                          'Studio media used: $usedMb MB • $freeText',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  StudioStatusBadge(label: label, tone: tone),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: AppSpacing.lg),
        StudioCard(
          child: Wrap(
            spacing: AppSpacing.md,
            runSpacing: AppSpacing.sm,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Operator Shortcuts',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Storage monitor, PIN lock, and kiosk transition controls.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  StudioButton(
                    label: 'Application Settings',
                    icon: Icons.tune,
                    variant: StudioButtonVariant.secondary,
                    onPressed: onOpenSettings,
                  ),
                  StudioButton(
                    label: 'Lock & Launch Welcome',
                    icon: Icons.lock_outline,
                    variant: StudioButtonVariant.tonal,
                    onPressed: onOpenGuestWelcome,
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _EventOperationsPanel extends StatelessWidget {
  const _EventOperationsPanel({required this.data});
  final EventOperationsAnalytics data;

  @override
  Widget build(BuildContext context) {
    final average = data.averageCompletedMinutes == null
        ? '—'
        : '${data.averageCompletedMinutes!.toStringAsFixed(1)} min';
    final hasAlerts = data.operationalAlerts > 0 || data.printBacklog > 0;
    return StudioCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Event Operations',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              StudioStatusBadge(
                label: hasAlerts ? 'ATTENTION REQUIRED' : 'OPERATIONAL',
                tone: hasAlerts
                    ? StudioBadgeTone.warning
                    : StudioBadgeTone.success,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.lg,
            runSpacing: AppSpacing.md,
            children: [
              _OperationsValue(
                label: 'Finished sessions',
                value: '${data.completedSessions}',
              ),
              _OperationsValue(
                label: 'Interrupted',
                value: '${data.interruptedSessions}',
              ),
              _OperationsValue(
                label: 'Abandoned',
                value: '${data.abandonedSessions}',
              ),
              _OperationsValue(
                label: 'In progress',
                value: '${data.activeSessions}',
              ),
              _OperationsValue(label: 'Retakes', value: '${data.retakes}'),
              _OperationsValue(label: 'Avg. completed session', value: average),
            ],
          ),
          const Divider(height: AppSpacing.xl),
          Text('Print outcomes', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Completed ${data.printCompleted}  •  Failed ${data.printFailed}  •  Cancelled ${data.printCancelled}',
          ),
          Text(
            'Queue ${data.printPending}  •  Awaiting approval ${data.printAwaitingApproval}  •  Verify physical output ${data.printNeedsVerification}',
          ),
          const SizedBox(height: AppSpacing.md),
          Text('Guest sharing', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: AppSpacing.xs),
          Text(
            '${data.shareLinks} active share links  •  ${data.shareDownloads} recorded downloads',
          ),
          if (hasAlerts) ...[
            const SizedBox(height: AppSpacing.md),
            Text(
              'Operational attention',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              [
                if (data.interruptedSessions > 0)
                  '${data.interruptedSessions} interrupted session(s)',
                if (data.printFailed > 0)
                  '${data.printFailed} failed print job(s)',
                if (data.printNeedsVerification > 0)
                  '${data.printNeedsVerification} print job(s) need physical verification',
                if (data.printBacklog > 0)
                  '${data.printBacklog} print job(s) awaiting action',
                if (data.integrityWarnings > 0)
                  '${data.integrityWarnings} capture metadata integrity warning(s)',
              ].join(' • '),
              style: const TextStyle(color: Colors.deepOrange),
            ),
          ],
          const SizedBox(height: AppSpacing.xs),
          Text(
            '${data.photoCaptures} photo captures • ${data.videoCaptures} video captures • ${data.totalSessions} total sessions',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _OperationsValue extends StatelessWidget {
  const _OperationsValue({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 145,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(value, style: Theme.of(context).textTheme.titleLarge),
        Text(label, style: Theme.of(context).textTheme.bodySmall),
      ],
    ),
  );
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 210,
      child: StudioCard(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: AppColors.warmGreySurface,
                borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
              ),
              child: Icon(icon, size: 20, color: AppColors.charcoalInk),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(value, style: Theme.of(context).textTheme.headlineSmall),
                  Text(label, style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HardwareSummaryCard extends StatelessWidget {
  const _HardwareSummaryCard({
    required this.title,
    required this.statusLabel,
    required this.message,
    required this.icon,
  });

  final String title;
  final String statusLabel;
  final String message;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return StudioCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 20, color: AppColors.charcoalInk),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              StudioStatusBadge(
                label: statusLabel,
                tone: StudioBadgeTone.warning,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(message, style: Theme.of(context).textTheme.bodyMedium),
        ],
      ),
    );
  }
}

class _CameraTab extends StatelessWidget {
  const _CameraTab({
    required this.activeEvent,
    required this.cameraSnapshot,
    required this.onStartCapture,
  });

  final StudioEvent? activeEvent;
  final CameraHealthSnapshot cameraSnapshot;
  final VoidCallback onStartCapture;

  @override
  Widget build(BuildContext context) {
    final settings = activeEvent?.settings;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader(
          title: 'Camera Engine',
          subtitle: 'Hardware-agnostic camera abstraction (Built-in mobile & external DSLR bridge).',
        ),
        const SizedBox(height: AppSpacing.lg),
        StudioCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Active Camera Adapter',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  StudioStatusBadge(
                    label: cameraSnapshot.status.name.toUpperCase(),
                    tone: StudioBadgeTone.warning,
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                cameraSnapshot.statusMessage,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: AppSpacing.md),
              if (settings != null)
                Text(
                  'Configured Capture Profile: ${settings.photosPerSession} shots • '
                  '${settings.countdownSeconds}s countdown • '
                  'Retakes ${settings.allowRetakes ? "Enabled (max ${settings.maxRetakes})" : "Disabled"}',
                  style: Theme.of(context).textTheme.bodySmall,
                )
              else
                Text(
                  'Select an active event to view capture profile settings.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              const SizedBox(height: AppSpacing.lg),
              StudioButton(
                label: 'Open Capture Studio',
                icon: Icons.camera_alt,
                onPressed: activeEvent == null ? null : onStartCapture,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PrinterTab extends ConsumerWidget {
  const _PrinterTab({required this.activeEvent, required this.printerSnapshot});

  final StudioEvent? activeEvent;
  final PrinterHealthSnapshot printerSnapshot;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = activeEvent?.settings;
    final event = activeEvent;
    final jobs = event == null ? null : ref.watch(_printJobsProvider(event.id));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader(
          title: 'Printing Engine & Queue',
          subtitle: 'Idempotent print job queue with honest hardware completion reporting.',
        ),
        const SizedBox(height: AppSpacing.lg),
        StudioCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Printer Status',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  StudioStatusBadge(
                    label: printerSnapshot.status.name.toUpperCase(),
                    tone: StudioBadgeTone.warning,
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                printerSnapshot.statusMessage,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                settings != null
                    ? 'Format: ${settings.printFormat.label} • '
                          'Default Copies: ${settings.defaultPrintCopies} • '
                          'Mode: ${settings.printApprovalMode.label}'
                    : 'No active event selected. Queue is empty (0 pending jobs).',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        _PrinterProfilesPanel(printerSnapshot: printerSnapshot),
        const SizedBox(height: AppSpacing.lg),
        if (event == null)
          const StudioCard(
            child: Text('Select an event to view its print queue.'),
          )
        else
          jobs!.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (error, stack) =>
                StudioCard(child: Text('Could not load print jobs: $error')),
            data: (items) => items.isEmpty
                ? const StudioCard(
                    child: Text(
                      'No print jobs yet. Completed guest sessions can be queued from Gallery.',
                    ),
                  )
                : Column(
                    children: items
                        .map(
                          (job) => Padding(
                            padding: const EdgeInsets.only(
                              bottom: AppSpacing.sm,
                            ),
                            child: StudioCard(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          'Session ${job.sessionId.substring(0, job.sessionId.length > 8 ? 8 : job.sessionId.length)} • ${job.copies} copy/copies',
                                          style: Theme.of(context)
                                              .textTheme
                                              .titleSmall,
                                        ),
                                      ),
                                      StudioStatusBadge(
                                        label: job.status.label.toUpperCase(),
                                        tone:
                                            job.status == PrintJobStatus.failed
                                            ? StudioBadgeTone.warning
                                            : StudioBadgeTone.accent,
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: AppSpacing.xs),
                                  Text(
                                    '${job.format.label} • ${job.isReprint ? 'Reprint' : 'Original'} • ${DateFormat.yMMMd().add_jm().format(job.createdAt.toLocal())}',
                                  ),
                                  if (job.errorMessage != null)
                                    Text(
                                      job.errorMessage!,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall,
                                    ),
                                  if (job.statusDetail != null)
                                    Text(
                                      job.statusDetail!,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall,
                                    ),
                                  const SizedBox(height: AppSpacing.sm),
                                  Wrap(
                                    spacing: AppSpacing.xs,
                                    children: [
                                      if (job.status ==
                                          PrintJobStatus.awaitingApproval)
                                        TextButton.icon(
                                          onPressed: () async {
                                            await ref
                                                .read(printQueueManagerProvider)
                                                .approve(
                                                  job.id,
                                                  eventId: event.id,
                                                );
                                            await ref
                                                .read(printQueueManagerProvider)
                                                .processJob(
                                                  job.id,
                                                  eventId: event.id,
                                                );
                                            ref.invalidate(
                                              _printJobsProvider(event.id),
                                            );
                                          },
                                          icon: const Icon(
                                            Icons.verified_outlined,
                                          ),
                                          label: const Text('Approve & Print'),
                                        ),
                                      if (job.status == PrintJobStatus.pending)
                                        TextButton.icon(
                                          onPressed: () async {
                                            await ref
                                                .read(printQueueManagerProvider)
                                                .processJob(
                                                  job.id,
                                                  eventId: event.id,
                                                );
                                            ref.invalidate(
                                              _printJobsProvider(event.id),
                                            );
                                          },
                                          icon: const Icon(
                                            Icons.print_outlined,
                                          ),
                                          label: const Text('Process'),
                                        ),
                                      if (job.status == PrintJobStatus.failed)
                                        TextButton.icon(
                                          onPressed: () async {
                                            await ref
                                                .read(printQueueManagerProvider)
                                                .retry(
                                                  job.id,
                                                  eventId: event.id,
                                                );
                                            ref.invalidate(
                                              _printJobsProvider(event.id),
                                            );
                                          },
                                          icon: const Icon(Icons.refresh),
                                          label: const Text('Retry'),
                                        ),
                                      if ([
                                        PrintJobStatus.completed,
                                        PrintJobStatus.failed,
                                        PrintJobStatus.needsVerification,
                                      ].contains(job.status))
                                        TextButton.icon(
                                          onPressed: () async {
                                            await ref
                                                .read(printQueueManagerProvider)
                                                .createReprint(job.id);
                                            ref.invalidate(
                                              _printJobsProvider(event.id),
                                            );
                                          },
                                          icon: const Icon(Icons.copy),
                                          label: const Text('Create Reprint'),
                                        ),
                                      if ([
                                        PrintJobStatus.awaitingApproval,
                                        PrintJobStatus.pending,
                                        PrintJobStatus.failed,
                                      ].contains(job.status))
                                        TextButton.icon(
                                          onPressed: () async {
                                            await ref
                                                .read(printQueueManagerProvider)
                                                .cancel(
                                                  job.id,
                                                  eventId: event.id,
                                                );
                                            ref.invalidate(
                                              _printJobsProvider(event.id),
                                            );
                                          },
                                          icon: const Icon(
                                            Icons.cancel_outlined,
                                          ),
                                          label: const Text('Cancel'),
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        )
                        .toList(),
                  ),
          ),
      ],
    );
  }
}

class _PrinterProfilesPanel extends ConsumerWidget {
  const _PrinterProfilesPanel({required this.printerSnapshot});
  final PrinterHealthSnapshot printerSnapshot;

  Future<void> _editProfile(
    BuildContext context,
    WidgetRef ref, {
    PrinterProfile? profile,
  }) async {
    final name = TextEditingController(text: profile?.displayName ?? '');
    final identifier = TextEditingController(
      text: profile?.hardwareIdentifier ?? '',
    );
    var paper = profile?.paperSize ?? '4x6';
    var cut = profile?.cutMode ?? 'standard';
    var makeDefault = profile?.isDefault ?? true;
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: Text(
            profile == null ? 'Add Printer Profile' : 'Edit Printer Profile',
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: name,
                  decoration: const InputDecoration(
                    labelText: 'Display name',
                    hintText: 'e.g. DNP Event Printer',
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                TextField(
                  controller: identifier,
                  decoration: const InputDecoration(
                    labelText: 'Printer identifier / model',
                    hintText: 'e.g. Android system printer name',
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                DropdownButtonFormField<String>(
                  initialValue: paper,
                  decoration: const InputDecoration(labelText: 'Paper format'),
                  items: const [
                    DropdownMenuItem(value: '4x6', child: Text('4×6 inch')),
                    DropdownMenuItem(
                      value: '2x6',
                      child: Text('2×6 inch strip'),
                    ),
                  ],
                  onChanged: (value) {
                    if (value != null) setLocal(() => paper = value);
                  },
                ),
                const SizedBox(height: AppSpacing.sm),
                DropdownButtonFormField<String>(
                  initialValue: cut,
                  decoration: const InputDecoration(
                    labelText: 'Cut mode (profile metadata)',
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: 'standard',
                      child: Text('Standard'),
                    ),
                    DropdownMenuItem(value: 'auto', child: Text('Automatic')),
                    DropdownMenuItem(value: 'manual', child: Text('Manual')),
                  ],
                  onChanged: (value) {
                    if (value != null) setLocal(() => cut = value);
                  },
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: makeDefault,
                  title: const Text('Use as default printer profile'),
                  onChanged: (value) =>
                      setLocal(() => makeDefault = value ?? false),
                ),
                const Text(
                  'The Android system print dialog still selects the actual printer for each print. Profile settings are saved locally and do not pair hardware.',
                  style: TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Save Profile'),
            ),
          ],
        ),
      ),
    );
    if (saved == true) {
      try {
        await ref
            .read(printerProfileRepositoryProvider)
            .save(
              id: profile?.id ?? const Uuid().v4(),
              displayName: name.text,
              adapterType: 'android_os_spooler',
              hardwareIdentifier: identifier.text,
              paperSize: paper,
              cutMode: cut,
              makeDefault: makeDefault,
            );
        ref.invalidate(printerProfilesProvider);
        if (context.mounted)
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Printer profile saved.')),
          );
      } catch (error) {
        if (context.mounted)
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Could not save printer profile: $error')),
          );
      }
    }
    name.dispose();
    identifier.dispose();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profiles = ref.watch(printerProfilesProvider);
    final adapter = ref.read(printerAdapterProvider);
    return StudioCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Printer Profiles & Setup',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              TextButton.icon(
                onPressed: () => _editProfile(context, ref),
                icon: const Icon(Icons.add),
                label: const Text('Add'),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            adapter.adapterName +
                (adapter.isSupportedOnCurrentBuild
                    ? ' • Supported on this device'
                    : ' • Unsupported on this build'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Expanded(
                child: Text(
                  printerSnapshot.statusMessage,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              OutlinedButton.icon(
                onPressed:
                    !adapter.isSupportedOnCurrentBuild ||
                        printerSnapshot.status ==
                            PrinterConnectionStatus.connecting
                    ? null
                    : () async {
                        try {
                          await adapter.connect();
                          final current = await ref
                              .read(printerProfileRepositoryProvider)
                              .list();
                          final selected = current
                              .where((p) => p.isDefault)
                              .firstOrNull;
                          if (selected != null)
                            await ref
                                .read(printerProfileRepositoryProvider)
                                .recordConnected(selected.id);
                          ref.invalidate(printerProfilesProvider);
                        } catch (error) {
                          if (context.mounted)
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  'Printer setup unavailable: $error',
                                ),
                              ),
                            );
                        }
                      },
                icon: const Icon(Icons.link),
                label: const Text('Check Service'),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          profiles.when(
            loading: () => const LinearProgressIndicator(),
            error: (error, stack) => Text('Could not load profiles: $error'),
            data: (items) => items.isEmpty
                ? const Text(
                    'No saved printer profiles. Add one to record printer name, paper and cut preferences.',
                  )
                : Column(
                    children: items
                        .map(
                          (profile) => ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(
                              profile.isDefault
                                  ? Icons.check_circle
                                  : Icons.print_outlined,
                            ),
                            title: Text(profile.displayName),
                            subtitle: Text(
                              '${profile.hardwareIdentifier} • ${profile.paperSize} • ${profile.cutMode} cut${profile.lastConnectedAt == null ? '' : ' • Checked ${DateFormat.yMMMd().add_jm().format(profile.lastConnectedAt!.toLocal())}'}',
                            ),
                            trailing: PopupMenuButton<String>(
                              onSelected: (action) async {
                                final messenger = ScaffoldMessenger.maybeOf(
                                  context,
                                );
                                try {
                                  final repository = ref.read(
                                    printerProfileRepositoryProvider,
                                  );
                                  if (action == 'default')
                                    await repository.setDefault(profile.id);
                                  if (action == 'edit') {
                                    if (!context.mounted) return;
                                    await _editProfile(
                                      context,
                                      ref,
                                      profile: profile,
                                    );
                                    return;
                                  }
                                  if (action == 'delete')
                                    await repository.delete(profile.id);
                                  ref.invalidate(printerProfilesProvider);
                                } catch (error) {
                                  messenger?.showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        'Printer profile action failed: $error',
                                      ),
                                    ),
                                  );
                                }
                              },
                              itemBuilder: (_) => [
                                if (!profile.isDefault)
                                  const PopupMenuItem(
                                    value: 'default',
                                    child: Text('Set as default'),
                                  ),
                                const PopupMenuItem(
                                  value: 'edit',
                                  child: Text('Edit'),
                                ),
                                const PopupMenuItem(
                                  value: 'delete',
                                  child: Text('Delete'),
                                ),
                              ],
                            ),
                          ),
                        )
                        .toList(),
                  ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Capabilities: ${adapter.capabilities.supportedFormats.map((format) => format.label).join(' • ')} • Hardware completion telemetry: ${adapter.capabilities.supportsHardwareCompletionTelemetry ? 'Available' : 'Unavailable'}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

final _printJobsProvider = FutureProvider.family<List<PrintJob>, String>((
  ref,
  eventId,
) {
  return ref.watch(printQueueManagerProvider).jobsForEvent(eventId);
});

final _storageHealthProvider = FutureProvider<StorageHealthReport>((ref) {
  return ref.watch(mediaStorageServiceProvider).checkStorageHealth();
});

class _TemplatesTab extends ConsumerStatefulWidget {
  const _TemplatesTab({required this.activeEvent});

  final StudioEvent? activeEvent;

  @override
  ConsumerState<_TemplatesTab> createState() => _TemplatesTabState();
}

class _TemplatesTabState extends ConsumerState<_TemplatesTab> {
  TemplateLayoutCategory _category = TemplateLayoutCategory.all;

  StudioEvent? get activeEvent => widget.activeEvent;

  Future<void> _refresh(WidgetRef ref, String eventId) async {
    ref.invalidate(_eventTemplatesProvider(eventId));
    ref.invalidate(_activeTemplateIdProvider(eventId));
  }

  Future<void> _syncEventProfileIfNeeded(
    StudioEvent event,
    TemplateDefinition template,
  ) async {
    if (event.settings.printFormat == template.printFormat &&
        event.settings.photosPerSession == template.photoSlots.length) {
      return;
    }
    final updated = event.copyWith(
      settings: event.settings.copyWith(
        printFormat: template.printFormat,
        photosPerSession: template.photoSlots.length,
      ),
    );
    await ref.read(eventControllerProvider.notifier).updateEvent(updated);
  }

  Future<void> _exportTemplate(
    BuildContext context,
    StudioEvent event,
    TemplateDefinition template,
  ) async {
    try {
      final storage = ref.read(mediaStorageServiceProvider);
      final jsonText = await const TemplatePackageService().exportPackageJson(
        storage: storage,
        eventId: event.id,
        template: template,
      );
      final safeName = template.name
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
          .replaceAll(RegExp(r'^_+|_+$'), '');
      final bytes = Uint8List.fromList(utf8.encode(jsonText));
      final savedPath = await FilePicker.platform.saveFile(
        dialogTitle: 'Export Template Package',
        fileName: '${safeName.isEmpty ? 'template' : safeName}.json',
        type: FileType.custom,
        allowedExtensions: const ['json'],
        bytes: bytes,
      );
      if (savedPath != null && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Exported "${template.name}" package.')),
        );
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not export template: $error')),
        );
      }
    }
  }

  Future<void> _duplicate(
    BuildContext context,
    WidgetRef ref,
    StudioEvent event,
    TemplateDefinition source,
    List<TemplateDefinition> existing,
  ) async {
    final baseName = '${source.name} Copy';
    var name = baseName;
    var suffix = 2;
    final names = existing.map((item) => item.name.toLowerCase()).toSet();
    while (names.contains(name.toLowerCase())) {
      name = '$baseName $suffix';
      suffix++;
    }
    try {
      final copy = TemplateDefinition(
        id: const Uuid().v4(),
        name: name,
        printFormat: source.printFormat,
        canvasWidthPx: source.canvasWidthPx,
        canvasHeightPx: source.canvasHeightPx,
        dpi: source.dpi,
        photoSlots: source.photoSlots
            .map(
              (slot) => PhotoSlotSpec(
                slotIndex: slot.slotIndex,
                xPx: slot.xPx,
                yPx: slot.yPx,
                widthPx: slot.widthPx,
                heightPx: slot.heightPx,
                rotationDegrees: slot.rotationDegrees,
                fitMode: slot.fitMode,
              ),
            )
            .toList(growable: false),
        overlayLayers: source.overlayLayers
            .map(
              (layer) => TemplateOverlayLayer(
                assetId: layer.assetId,
                relativePath: layer.relativePath,
                role: layer.role,
                xPx: layer.xPx,
                yPx: layer.yPx,
                widthPx: layer.widthPx,
                heightPx: layer.heightPx,
                opacity: layer.opacity,
                rotationDegrees: layer.rotationDegrees,
                zIndex: layer.zIndex,
              ),
            )
            .toList(growable: false),
        eventId: event.id,
        backgroundAssetPath: source.backgroundAssetPath,
        overlayAssetPath: source.overlayAssetPath,
        isBuiltin: false,
      );
      final repository = ref.read(templateRepositoryProvider);
      await repository.saveForEvent(event.id, copy);
      await _refresh(ref, event.id);
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Created "$name".')));
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not duplicate template: $error')),
        );
      }
    }
  }

  Future<void> _rename(
    BuildContext context,
    WidgetRef ref,
    StudioEvent event,
    TemplateDefinition template,
  ) async {
    final controller = TextEditingController(text: template.name);
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Rename Template'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 60,
          decoration: const InputDecoration(labelText: 'Template name'),
          onSubmitted: (value) => Navigator.of(dialogContext).pop(value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null ||
        name.isEmpty ||
        name == template.name ||
        !context.mounted)
      return;
    try {
      await ref
          .read(templateRepositoryProvider)
          .renameForEvent(event.id, template.id, name);
      await _refresh(ref, event.id);
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Template renamed to "$name".')));
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not rename template: $error')),
        );
      }
    }
  }

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    StudioEvent event,
    TemplateDefinition template,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete Template?'),
        content: Text(
          'Delete "${template.name}" from this event? Imported overlay files will be kept so other templates can continue using shared assets.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    try {
      await ref
          .read(templateRepositoryProvider)
          .deleteForEvent(event.id, template.id);
      await _refresh(ref, event.id);
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Deleted "${template.name}".')));
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not delete template: $error')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final event = activeEvent;
    if (event == null) {
      return const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(
            title: 'Template Library',
            subtitle: 'Select an active event to manage its print layout.',
          ),
          SizedBox(height: AppSpacing.lg),
          StudioCard(child: Text('No active event selected.')),
        ],
      );
    }
    final templates = ref.watch(_eventTemplatesProvider(event.id));
    final activeId = ref.watch(_activeTemplateIdProvider(event.id));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          title: 'Template Library',
          subtitle: '23 default 2×6, 6×2 & 4×6 layouts plus custom design and package import.',
          trailing: StudioStatusBadge(
            label:
                '${event.settings.printFormat.label} • ${event.settings.photosPerSession} shots',
            tone: StudioBadgeTone.accent,
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            StudioButton(
              label: 'Import Design / Package',
              icon: Icons.upload_file_outlined,
              onPressed: () async {
                final imported = await showDialog<TemplateDefinition>(
                  context: context,
                  builder: (_) => ImportTemplateDialog(event: event),
                );
                if (imported != null) {
                  await _syncEventProfileIfNeeded(event, imported);
                  await _refresh(ref, event.id);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          'Imported and activated "${imported.name}".',
                        ),
                      ),
                    );
                  }
                }
              },
            ),
            StudioButton(
              label: 'Create Custom Layout',
              icon: Icons.add_box_outlined,
              variant: StudioButtonVariant.secondary,
              onPressed: () async {
                final created = await showDialog<bool>(
                  context: context,
                  builder: (_) => CustomTemplateDialog(event: event),
                );
                if (created == true) await _refresh(ref, event.id);
              },
            ),
            FutureBuilder<TemplateDefinition?>(
              future: _resolveActiveTemplate(ref, event),
              builder: (context, snapshot) => StudioButton(
                label: 'Manage Overlays',
                icon: Icons.layers_outlined,
                variant: StudioButtonVariant.secondary,
                onPressed: snapshot.data == null
                    ? null
                    : () async {
                        final saved = await showDialog<bool>(
                          context: context,
                          builder: (_) => OverlayManagerDialog(
                            event: event,
                            template: snapshot.data!,
                          ),
                        );
                        if (saved == true) await _refresh(ref, event.id);
                      },
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final category in TemplateLayoutCategory.values)
                Padding(
                  padding: const EdgeInsets.only(right: AppSpacing.xs),
                  child: ChoiceChip(
                    label: Text(category.label),
                    selected: _category == category,
                    onSelected: (_) => setState(() => _category = category),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        templates.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, stack) =>
              StudioCard(child: Text('Could not load templates: $error')),
          data: (items) {
            final eventOwned = items
                .where((item) => item.eventId == event.id)
                .toList();
            final available = <TemplateDefinition>[...eventOwned];
            final existingIds = available.map((t) => t.id).toSet();
            for (final preset in TemplateCatalog.allPresets(
              eventId: event.id,
            )) {
              if (!existingIds.contains(preset.id)) {
                available.add(preset);
                existingIds.add(preset.id);
              }
            }
            final filtered = _category == TemplateLayoutCategory.all
                ? available
                : available
                      .where((t) => TemplateCatalog.categoryOf(t) == _category)
                      .toList();
            if (filtered.isEmpty) {
              return StudioCard(
                child: Text(
                  _category == TemplateLayoutCategory.custom
                      ? 'No custom or imported templates yet. Use "Import Design / Package" or "Create Custom Layout" above.'
                      : 'No templates in this category.',
                ),
              );
            }
            return Wrap(
              spacing: AppSpacing.md,
              runSpacing: AppSpacing.md,
              children: filtered.map((template) {
                final selected = activeId.value == template.id;
                final manageable =
                    !template.isBuiltin && template.eventId == event.id;
                return SizedBox(
                  width: 310,
                  child: StudioCard(
                    borderColor: selected
                        ? AppColors.mutedOlive
                        : AppColors.hairlineBorder,
                    backgroundColor: selected
                        ? AppColors.mutedOliveSoft
                        : AppColors.ivoryElevated,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: double.infinity,
                          height: 152,
                          padding: const EdgeInsets.all(AppSpacing.sm),
                          decoration: BoxDecoration(
                            color: AppColors.warmGreySurface,
                            borderRadius: BorderRadius.circular(
                              AppSpacing.radiusSm,
                            ),
                          ),
                          child: _TemplatePreviewLoader(
                            eventId: event.id,
                            template: template,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Wrap(
                          spacing: AppSpacing.xs,
                          runSpacing: AppSpacing.xs,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (selected)
                              const StudioStatusBadge(
                                label: 'ACTIVE',
                                tone: StudioBadgeTone.success,
                              ),
                            StudioStatusBadge(
                              label: template.isBuiltin ? 'DEFAULT' : 'CUSTOM',
                              tone: template.isBuiltin
                                  ? StudioBadgeTone.neutral
                                  : StudioBadgeTone.accent,
                            ),
                            StudioStatusBadge(
                              label: template.formatCategoryLabel,
                              tone: StudioBadgeTone.neutral,
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          template.name,
                          style: Theme.of(context).textTheme.titleMedium,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${template.photoSlots.length} pose${template.photoSlots.length == 1 ? '' : 's'} • '
                          '${template.canvasWidthPx}×${template.canvasHeightPx} px • ${template.dpi} DPI',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        if (template.backgroundAssetPath != null ||
                            template.overlayLayers.isNotEmpty)
                          Text(
                            [
                              if (template.backgroundAssetPath != null)
                                'Custom background',
                              if (template.overlayLayers.isNotEmpty)
                                '${template.overlayLayers.length} overlay(s)',
                            ].join(' • '),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        const SizedBox(height: AppSpacing.md),
                        StudioButton(
                          label: selected
                              ? 'Active Layout'
                              : 'Use This Template',
                          icon: selected ? Icons.check_circle : Icons.check,
                          variant: selected
                              ? StudioButtonVariant.tonal
                              : StudioButtonVariant.primary,
                          isExpanded: true,
                          onPressed: selected
                              ? null
                              : () async {
                                  try {
                                    final repository = ref.read(
                                      templateRepositoryProvider,
                                    );
                                    if (!template.isBuiltin &&
                                        template.eventId == event.id) {
                                      await repository.setActive(
                                        event.id,
                                        template.id,
                                      );
                                    } else {
                                      final targetId = template.isBuiltin
                                          ? (template.eventId == event.id
                                                ? template.id
                                                : TemplateCatalog.eventScopedId(
                                                    template.id,
                                                    event.id,
                                                  ))
                                          : template.id;
                                      final eventCopy = TemplateDefinition(
                                        id: targetId,
                                        name: template.name,
                                        printFormat: template.printFormat,
                                        canvasWidthPx: template.canvasWidthPx,
                                        canvasHeightPx: template.canvasHeightPx,
                                        dpi: template.dpi,
                                        photoSlots: template.photoSlots,
                                        backgroundAssetPath:
                                            template.backgroundAssetPath,
                                        overlayLayers: template.overlayLayers,
                                        eventId: event.id,
                                        isBuiltin: true,
                                      );
                                      await repository.saveForEvent(
                                        event.id,
                                        eventCopy,
                                      );
                                      await repository.setActive(
                                        event.id,
                                        targetId,
                                      );
                                    }
                                    await _syncEventProfileIfNeeded(
                                      event,
                                      template,
                                    );
                                    await _refresh(ref, event.id);
                                    if (context.mounted) {
                                      ScaffoldMessenger.of(
                                        context,
                                      ).showSnackBar(
                                        SnackBar(
                                          content: Text(
                                            '${template.name} is now active (${template.photoSlots.length} photos).',
                                          ),
                                        ),
                                      );
                                    }
                                  } catch (error) {
                                    if (context.mounted) {
                                      ScaffoldMessenger.of(
                                        context,
                                      ).showSnackBar(
                                        SnackBar(
                                          content: Text(
                                            'Could not activate template: $error',
                                          ),
                                        ),
                                      );
                                    }
                                  }
                                },
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Wrap(
                          spacing: AppSpacing.xs,
                          runSpacing: AppSpacing.xs,
                          children: [
                            OutlinedButton.icon(
                              onPressed: () => _duplicate(
                                context,
                                ref,
                                event,
                                template,
                                available,
                              ),
                              icon: const Icon(Icons.copy_outlined, size: 16),
                              label: Text(
                                manageable ? 'Duplicate' : 'Customize',
                              ),
                            ),
                            if (manageable ||
                                template.overlayLayers.isNotEmpty ||
                                template.backgroundAssetPath != null)
                              OutlinedButton.icon(
                                onPressed: () =>
                                    _exportTemplate(context, event, template),
                                icon: const Icon(
                                  Icons.file_download_outlined,
                                  size: 16,
                                ),
                                label: const Text('Export'),
                              ),
                            if (manageable) ...[
                              OutlinedButton.icon(
                                onPressed: () =>
                                    _rename(context, ref, event, template),
                                icon: const Icon(Icons.edit_outlined, size: 16),
                                label: const Text('Rename'),
                              ),
                              OutlinedButton.icon(
                                onPressed: selected
                                    ? null
                                    : () => _delete(
                                        context,
                                        ref,
                                        event,
                                        template,
                                      ),
                                icon: const Icon(
                                  Icons.delete_outline,
                                  size: 16,
                                ),
                                label: const Text('Delete'),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            );
          },
        ),
      ],
    );
  }
}

class _TemplatePreviewLoader extends ConsumerWidget {
  const _TemplatePreviewLoader({required this.eventId, required this.template});

  final String eventId;
  final TemplateDefinition template;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasAssets =
        (template.backgroundAssetPath?.isNotEmpty ?? false) ||
        template.overlayLayers.isNotEmpty;
    if (!hasAssets) {
      return TemplateLayoutThumbnail(
        template: template,
        maxWidth: 250,
        maxHeight: 132,
      );
    }
    return FutureBuilder<(File?, Map<String, File>)>(
      future: _loadAssets(ref),
      builder: (context, snapshot) {
        final pair = snapshot.data;
        return TemplateLayoutThumbnail(
          template: template,
          maxWidth: 250,
          maxHeight: 132,
          backgroundFile: pair?.$1,
          overlayFiles: pair?.$2 ?? const <String, File>{},
        );
      },
    );
  }

  Future<(File?, Map<String, File>)> _loadAssets(WidgetRef ref) async {
    final storage = ref.read(mediaStorageServiceProvider);
    File? bgFile;
    if (template.backgroundAssetPath != null &&
        template.backgroundAssetPath!.isNotEmpty) {
      try {
        final resolved = await storage.resolveScopedFile(
          eventId: eventId,
          relativePath: template.backgroundAssetPath!,
        );
        if (await resolved.exists()) bgFile = resolved;
      } catch (_) {}
    }
    final overlays = <String, File>{};
    for (final layer in template.overlayLayers) {
      try {
        final resolved = await storage.resolveScopedFile(
          eventId: eventId,
          relativePath: layer.relativePath,
        );
        if (await resolved.exists()) overlays[layer.assetId] = resolved;
      } catch (_) {}
    }
    return (bgFile, overlays);
  }
}

Future<TemplateDefinition?> _resolveActiveTemplate(
  WidgetRef ref,
  StudioEvent event,
) async {
  final repository = ref.read(templateRepositoryProvider);
  final items = await repository.listForEvent(event.id);
  final activeId = await repository.activeTemplateId(event.id);
  for (final item in items) {
    if (item.id == activeId &&
        item.printFormat == event.settings.printFormat &&
        item.photoSlots.length == event.settings.photosPerSession) {
      return item;
    }
  }
  return null;
}

final _eventTemplatesProvider = FutureProvider.family(
  (ref, String eventId) =>
      ref.watch(templateRepositoryProvider).listForEvent(eventId),
);
final _activeTemplateIdProvider = FutureProvider.family(
  (ref, String eventId) =>
      ref.watch(templateRepositoryProvider).activeTemplateId(eventId),
);

class _GalleryTab extends ConsumerWidget {
  const _GalleryTab({required this.activeEvent});

  final StudioEvent? activeEvent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final event = activeEvent;
    if (event == null) {
      return const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(
            title: 'Event Gallery & Sessions',
            subtitle: 'Review captured sessions within the active event.',
          ),
          SizedBox(height: AppSpacing.lg),
          StudioCard(child: Text('Select an event to view its gallery.')),
        ],
      );
    }

    final sessions = ref.watch(_gallerySessionsProvider(event.id));
    final recoverySessions =
        sessions.value?.where((item) => item.state == 'interrupted').toList() ??
        const <_GallerySession>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          title: 'Event Gallery & Sessions',
          subtitle: 'Review compositions, inspect captured frames, and approve sessions for the live slideshow.',
          trailing: Wrap(
            spacing: AppSpacing.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              StudioStatusBadge(
                label: event.name,
                tone: StudioBadgeTone.accent,
              ),
              StudioButton(
                label: 'Launch Slideshow',
                icon: Icons.slideshow,
                variant: StudioButtonVariant.secondary,
                onPressed: event.settings.slideshowEnabled
                    ? () => context.push(AppRoutes.operatorSlideshow)
                    : null,
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        if (recoverySessions.isNotEmpty) ...[
          StudioCard(
            backgroundColor: AppColors.warmGreySurface,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.restore, color: AppColors.mutedOliveDark),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        'Session Recovery • ${recoverySessions.length}',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    const StudioStatusBadge(
                      label: 'ACTION REQUIRED',
                      tone: StudioBadgeTone.warning,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                const Text(
                  'These sessions were interrupted before completion. Saved photo originals and video clips remain stored in this event workspace. Review each record before restoring or archiving it.',
                ),
                const SizedBox(height: AppSpacing.md),
                for (final item in recoverySessions)
                  _RecoverySessionTile(
                    session: item,
                    onRestore: item.canResume
                        ? () {
                            context.go(
                              '${AppRoutes.operatorCapture}?resumeSession=${Uri.encodeComponent(item.id)}',
                            );
                          }
                        : null,
                    onArchive: () async {
                      final confirm = await showDialog<bool>(
                        context: context,
                        builder: (dialogContext) => AlertDialog(
                          title: const Text('Archive interrupted session?'),
                          content: const Text(
                            'The session record will be marked archived. Any saved photos or video clips will remain in the event workspace.',
                          ),
                          actions: [
                            TextButton(
                              onPressed: () =>
                                  Navigator.of(dialogContext).pop(false),
                              child: const Text('Cancel'),
                            ),
                            FilledButton(
                              onPressed: () =>
                                  Navigator.of(dialogContext).pop(true),
                              child: const Text('Archive Record'),
                            ),
                          ],
                        ),
                      );
                      if (confirm != true) return;
                      await ref
                          .read(sessionLifecycleManagerProvider)
                          .archiveInterruptedSession(
                            eventId: event.id,
                            sessionId: item.id,
                          );
                      ref.invalidate(_gallerySessionsProvider(event.id));
                    },
                  ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
        ],
        sessions.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, stack) => StudioCard(
            child: Text('Could not load this event gallery: $error'),
          ),
          data: (items) {
            if (items.isEmpty) {
              return const StudioCard(
                child: Padding(
                  padding: EdgeInsets.all(AppSpacing.lg),
                  child: Center(
                    child: Text(
                      'No sessions yet. Captured sessions will appear here automatically.',
                    ),
                  ),
                ),
              );
            }
            return Column(
              children: items
                  .map(
                    (session) => Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.md),
                      child: _GallerySessionCard(
                        eventId: event.id,
                        expiryMinutes: event.settings.qrExpiryMinutes,
                        printFormat: event.settings.printFormat,
                        printCopies: event.settings.defaultPrintCopies,
                        printApprovalMode: event.settings.printApprovalMode,
                        session: session,
                        onChanged: () =>
                            ref.invalidate(_gallerySessionsProvider(event.id)),
                      ),
                    ),
                  )
                  .toList(),
            );
          },
        ),
      ],
    );
  }
}

class _GallerySession {
  const _GallerySession({
    required this.id,
    required this.sessionType,
    required this.state,
    required this.startedAt,
    required this.targetShotCount,
    required this.approved,
    required this.compositionPath,
    required this.sharePath,
    required this.photos,
    required this.selectedPhotoCount,
    required this.mediaIssues,
    this.hasSavedVideoClip = false,
    this.videoIntegrityValid = false,
    this.videoByteSize = 0,
    this.videoMediaIssue,
  });

  final String id;
  final String sessionType;
  final String state;
  final DateTime startedAt;
  final int targetShotCount;
  final bool approved;
  final String? compositionPath;
  final String? sharePath;
  final List<String> photos;
  final int selectedPhotoCount;
  final int mediaIssues;
  final bool hasSavedVideoClip;
  final bool videoIntegrityValid;
  final int videoByteSize;
  final String? videoMediaIssue;

  bool get isVideo => sessionType == 'video';
  bool get canResume => isVideo
      ? true
      : (mediaIssues == 0 && selectedPhotoCount < targetShotCount);
}

final _gallerySessionsProvider =
    FutureProvider.family<List<_GallerySession>, String>((ref, eventId) async {
      final db = ref.watch(studioDatabaseProvider);
      final storage = ref.watch(mediaStorageServiceProvider);
      final rows = await db
          .customSelect(
            'SELECT s.id, s.session_type, s.state, s.started_at, s.target_shot_count, '
            's.approved_for_slideshow, s.final_composition_path '
            'FROM sessions s WHERE s.event_id = ? ORDER BY s.started_at DESC',
            variables: [Variable.withString(eventId)],
          )
          .get();
      final result = <_GallerySession>[];
      for (final row in rows) {
        final sessionId = row.read<String>('id');
        final sessionType = row.read<String>('session_type');
        if (sessionType == 'video') {
          final captureRows = await db
              .customSelect(
                'SELECT original_path, byte_size, checksum_sha256 '
                'FROM captures WHERE session_id = ? AND event_id = ? '
                'AND media_type = ? AND is_selected = 1 ORDER BY created_at DESC LIMIT 1',
                variables: [
                  Variable.withString(sessionId),
                  Variable.withString(eventId),
                  Variable.withString('video'),
                ],
              )
              .get();
          var hasClip = false;
          var validClip = false;
          var byteSize = 0;
          String? videoIssue;
          if (captureRows.isEmpty) {
            videoIssue = 'No video clip was saved before recording stopped.';
          } else {
            final capture = captureRows.single;
            final relativePath = capture.read<String>('original_path');
            byteSize = capture.read<int>('byte_size');
            final checksum = capture.readNullable<String>('checksum_sha256');
            try {
              final file = await storage.resolveScopedFile(
                eventId: eventId,
                relativePath: relativePath,
              );
              if (!await file.exists()) {
                videoIssue =
                    'Saved video file is missing from this event workspace.';
              } else {
                hasClip = true;
                if (checksum != null && checksum.isNotEmpty) {
                  validClip = await storage.verifyFileIntegrity(
                    eventId: eventId,
                    relativePath: relativePath,
                    expectedSha256: checksum,
                    expectedByteSize: byteSize,
                  );
                } else {
                  validClip = await file.length() == byteSize && byteSize > 0;
                }
                if (!validClip)
                  videoIssue =
                      'Saved video file failed integrity verification.';
              }
            } catch (error) {
              videoIssue = 'Could not verify saved video file: $error';
            }
          }
          result.add(
            _GallerySession(
              id: sessionId,
              sessionType: sessionType,
              state: row.read<String>('state'),
              startedAt: DateTime.fromMillisecondsSinceEpoch(
                row.read<int>('started_at') * 1000,
                isUtc: true,
              ).toLocal(),
              targetShotCount: row.read<int>('target_shot_count'),
              approved: row.read<bool>('approved_for_slideshow'),
              compositionPath: null,
              sharePath: null,
              photos: const [],
              selectedPhotoCount: 0,
              mediaIssues: videoIssue == null ? 0 : 1,
              hasSavedVideoClip: hasClip,
              videoIntegrityValid: validClip,
              videoByteSize: byteSize,
              videoMediaIssue: videoIssue,
            ),
          );
          continue;
        }
        final captureRows = await db
            .customSelect(
              'SELECT id, sequence_index, original_path, byte_size, checksum_sha256 '
              'FROM captures WHERE session_id = ? AND event_id = ? '
              'AND media_type = ? AND is_selected = 1 ORDER BY sequence_index ASC',
              variables: [
                Variable.withString(sessionId),
                Variable.withString(eventId),
                Variable.withString('photo'),
              ],
            )
            .get();
        final photos = <String>[];
        var mediaIssues = 0;
        final seenSequences = <int>{};
        for (var index = 0; index < captureRows.length; index++) {
          final capture = captureRows[index];
          final sequence = capture.read<int>('sequence_index');
          final relativePath = capture.read<String>('original_path');
          if (sequence != index || !seenSequences.add(sequence)) mediaIssues++;
          try {
            final file = await storage.resolveScopedFile(
              eventId: eventId,
              relativePath: relativePath,
            );
            if (!await file.exists()) {
              mediaIssues++;
              continue;
            }
            final checksum = capture.readNullable<String>('checksum_sha256');
            final byteSize = capture.read<int>('byte_size');
            if (checksum != null && checksum.isNotEmpty) {
              final valid = await storage.verifyFileIntegrity(
                eventId: eventId,
                relativePath: relativePath,
                expectedSha256: checksum,
                expectedByteSize: byteSize,
              );
              if (!valid) {
                mediaIssues++;
                continue;
              }
            } else if (await file.length() != byteSize) {
              mediaIssues++;
              continue;
            }
            photos.add(file.path);
          } catch (_) {
            mediaIssues++;
          }
        }
        final composition = row.readNullable<String>('final_composition_path');
        String? compositionFile;
        if (composition != null && composition.isNotEmpty) {
          try {
            final file = await storage.resolveScopedFile(
              eventId: eventId,
              relativePath: composition,
            );
            if (await file.exists()) {
              compositionFile = file.path;
            } else {
              mediaIssues++;
            }
          } catch (_) {
            mediaIssues++;
          }
        }
        result.add(
          _GallerySession(
            id: sessionId,
            sessionType: sessionType,
            state: row.read<String>('state'),
            startedAt: DateTime.fromMillisecondsSinceEpoch(
              row.read<int>('started_at') * 1000,
              isUtc: true,
            ).toLocal(),
            targetShotCount: row.read<int>('target_shot_count'),
            approved: row.read<bool>('approved_for_slideshow'),
            compositionPath: compositionFile,
            sharePath: compositionFile == null ? null : composition,
            photos: photos,
            selectedPhotoCount: captureRows.length,
            mediaIssues: mediaIssues,
          ),
        );
      }
      return result;
    });

class _RecoverySessionTile extends StatelessWidget {
  const _RecoverySessionTile({
    required this.session,
    required this.onRestore,
    required this.onArchive,
  });
  final _GallerySession session;
  final VoidCallback? onRestore;
  final VoidCallback onArchive;

  @override
  Widget build(BuildContext context) {
    final date = DateFormat.yMMMd().add_jm().format(session.startedAt);
    final shortId = session.id.substring(
      0,
      session.id.length > 8 ? 8 : session.id.length,
    );
    if (session.isVideo) {
      final clipSummary =
          session.hasSavedVideoClip && session.videoIntegrityValid
          ? 'Clip preserved (${(session.videoByteSize / (1024 * 1024)).toStringAsFixed(2)} MB)'
          : (session.videoMediaIssue ?? 'No recoverable clip saved');
      return Container(
        margin: const EdgeInsets.only(top: AppSpacing.sm),
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: .72),
          borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
          border: Border.all(color: AppColors.hairlineBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Video Session $shortId',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: AppSpacing.xxs),
            Text('$date • $clipSummary'),
            const SizedBox(height: AppSpacing.sm),
            Text(
              session.hasSavedVideoClip && session.videoIntegrityValid
                  ? 'Interrupted clip verified in this event workspace. Review before marking complete or archiving.'
                  : 'Recording did not produce a verified clip. Review diagnostics or archive the record.',
              style: const TextStyle(fontSize: 12),
            ),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.sm,
              children: [
                if (onRestore != null)
                  FilledButton.tonalIcon(
                    onPressed: onRestore,
                    icon: const Icon(Icons.video_file_outlined),
                    label: const Text('Review Video'),
                  ),
                OutlinedButton.icon(
                  onPressed: onArchive,
                  icon: const Icon(Icons.archive_outlined),
                  label: const Text('Archive Record'),
                ),
              ],
            ),
          ],
        ),
      );
    }
    return Container(
      margin: const EdgeInsets.only(top: AppSpacing.sm),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: .72),
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        border: Border.all(color: AppColors.hairlineBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Session $shortId',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            '$date • ${session.photos.length}/${session.targetShotCount} original photos',
          ),
          if (session.photos.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            SizedBox(
              height: 64,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: session.photos.length,
                separatorBuilder: (_, _) =>
                    const SizedBox(width: AppSpacing.xs),
                itemBuilder: (context, index) => ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: Image.file(
                    File(session.photos[index]),
                    width: 64,
                    height: 64,
                    fit: BoxFit.cover,
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          if (session.compositionPath == null)
            const Text(
              'No final composition exists. Resume will continue from the next missing photo; saved originals are retained.',
              style: TextStyle(fontSize: 12),
            ),
          Wrap(
            spacing: AppSpacing.sm,
            children: [
              if (onRestore != null)
                FilledButton.tonalIcon(
                  onPressed: onRestore,
                  icon: const Icon(Icons.play_arrow),
                  label: const Text('Resume Session'),
                ),
              OutlinedButton.icon(
                onPressed: onArchive,
                icon: const Icon(Icons.archive_outlined),
                label: const Text('Archive Record'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _GallerySessionCard extends ConsumerWidget {
  const _GallerySessionCard({
    required this.eventId,
    required this.expiryMinutes,
    required this.printFormat,
    required this.printCopies,
    required this.printApprovalMode,
    required this.session,
    required this.onChanged,
  });

  final String eventId;
  final int expiryMinutes;
  final PrintFormat printFormat;
  final int printCopies;
  final PrintApprovalMode printApprovalMode;
  final _GallerySession session;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final date = DateFormat.yMMMd().add_jm().format(session.startedAt);
    return StudioCard(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Session ${session.id.substring(0, session.id.length > 8 ? 8 : session.id.length)}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                StudioStatusBadge(
                  label: session.state.toUpperCase(),
                  tone:
                      session.state == 'reviewing' ||
                          session.state == 'completed'
                      ? StudioBadgeTone.success
                      : StudioBadgeTone.warning,
                ),
                if (session.approved)
                  const StudioStatusBadge(
                    label: 'SLIDESHOW APPROVED',
                    tone: StudioBadgeTone.accent,
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              '$date • ${session.selectedPhotoCount}/${session.targetShotCount} selected photos',
            ),
            if (session.mediaIssues > 0) ...[
              const SizedBox(height: AppSpacing.xs),
              Row(
                children: [
                  const Icon(
                    Icons.warning_amber_rounded,
                    color: Colors.deepOrange,
                    size: 18,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(
                      '${session.mediaIssues} media or sequence integrity issue(s). Affected files are excluded from delivery and recovery.',
                      style: const TextStyle(color: Colors.deepOrange),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            if (session.compositionPath != null)
              ClipRRect(
                borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                child: Image.file(
                  File(session.compositionPath!),
                  height: 220,
                  width: double.infinity,
                  fit: BoxFit.contain,
                ),
              )
            else
              const Text(
                'Print composition is not available for this session.',
              ),
            if (session.photos.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.md),
              SizedBox(
                height: 76,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: session.photos.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(width: AppSpacing.xs),
                  itemBuilder: (context, index) => SizedBox(
                    width: 104,
                    child: Column(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.file(
                            File(session.photos[index]),
                            width: 76,
                            height: 54,
                            fit: BoxFit.cover,
                          ),
                        ),
                        TextButton(
                          onPressed: () async {
                            final saved = await showDialog<bool>(
                              context: context,
                              builder: (_) => PhotoEditorDialog(
                                eventId: eventId,
                                sessionId: session.id,
                                originalPath: session.photos[index],
                              ),
                            );
                            if (saved == true) {
                              onChanged();
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Edited copy saved. Original capture preserved.',
                                    ),
                                  ),
                                );
                              }
                            }
                          },
                          style: TextButton.styleFrom(
                            padding: EdgeInsets.zero,
                            minimumSize: const Size(76, 22),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          child: const Text(
                            'Edit',
                            style: TextStyle(fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            Wrap(
              spacing: AppSpacing.sm,
              children: [
                OutlinedButton.icon(
                  onPressed:
                      session.compositionPath == null || session.mediaIssues > 0
                      ? null
                      : () async {
                          final db = ref.read(studioDatabaseProvider);
                          final now =
                              DateTime.now().toUtc().millisecondsSinceEpoch ~/
                              1000;
                          final changed = await db.customUpdate(
                            'UPDATE sessions SET state = ?, completed_at = ?, updated_at = ? WHERE id = ? AND event_id = ? AND state IN (?, ?, ?)',
                            variables: [
                              Variable.withString('completed'),
                              Variable.withInt(now),
                              Variable.withInt(now),
                              Variable.withString(session.id),
                              Variable.withString(eventId),
                              Variable.withString('reviewing'),
                              Variable.withString('completed'),
                              Variable.withString('interrupted'),
                            ],
                            updates: {db.sessions},
                          );
                          if (changed == 1) onChanged();
                        },
                  icon: const Icon(Icons.check_circle_outline),
                  label: const Text('Mark Reviewed'),
                ),
                FilledButton.tonalIcon(
                  onPressed:
                      session.compositionPath == null ||
                          session.mediaIssues > 0 ||
                          session.state == 'interrupted' ||
                          session.state == 'abandoned'
                      ? null
                      : () async {
                          final db = ref.read(studioDatabaseProvider);
                          final changed = await db.customUpdate(
                            'UPDATE sessions SET approved_for_slideshow = ?, updated_at = ? WHERE id = ? AND event_id = ? AND state IN (?, ?)',
                            variables: [
                              Variable.withBool(!session.approved),
                              Variable.withInt(
                                DateTime.now().toUtc().millisecondsSinceEpoch ~/
                                    1000,
                              ),
                              Variable.withString(session.id),
                              Variable.withString(eventId),
                              Variable.withString('reviewing'),
                              Variable.withString('completed'),
                            ],
                            updates: {db.sessions},
                          );
                          if (changed == 1) onChanged();
                        },
                  icon: Icon(
                    session.approved ? Icons.visibility_off : Icons.slideshow,
                  ),
                  label: Text(
                    session.approved
                        ? 'Remove from Slideshow'
                        : 'Approve for Slideshow',
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: session.sharePath == null
                      ? null
                      : () async {
                          try {
                            final queue = ref.read(printQueueManagerProvider);
                            final job = await queue.enqueue(
                              eventId: eventId,
                              sessionId: session.id,
                              relativeFilePath: session.sharePath!,
                              format: printFormat,
                              copies: printCopies,
                              approvalMode: printApprovalMode,
                            );
                            if (job.status == PrintJobStatus.pending) {
                              await queue.processJob(job.id, eventId: eventId);
                            }
                            onChanged();
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    job.status ==
                                            PrintJobStatus.awaitingApproval
                                        ? 'Print job queued and waiting for operator approval.'
                                        : 'Print job submitted. Verify the physical output in the printer queue.',
                                  ),
                                ),
                              );
                            }
                          } catch (error) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'Could not queue print: $error',
                                  ),
                                ),
                              );
                            }
                          }
                        },
                  icon: const Icon(Icons.print_outlined),
                  label: const Text('Queue Print'),
                ),
                OutlinedButton.icon(
                  onPressed: session.sharePath == null
                      ? null
                      : () async {
                          try {
                            final queue = ref.read(printQueueManagerProvider);
                            final jobs = await queue.jobsForEvent(eventId);
                            final waiting = jobs
                                .where(
                                  (job) =>
                                      job.sessionId == session.id &&
                                      job.status ==
                                          PrintJobStatus.awaitingApproval,
                                )
                                .toList();
                            if (waiting.isEmpty)
                              throw StateError(
                                'No print job is waiting for approval.',
                              );
                            await queue.approve(
                              waiting.first.id,
                              eventId: eventId,
                            );
                            final processedJob = await queue.processJob(
                              waiting.first.id,
                              eventId: eventId,
                            );
                            onChanged();
                            final statusMessage = processedJob == null
                                ? 'No pending print job was processed.'
                                : processedJob.status ==
                                      PrintJobStatus.needsVerification
                                ? 'Print submitted. Verify the physical output.'
                                : 'Print queue updated: ${processedJob.status.label}';
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(statusMessage)),
                              );
                            }
                          } catch (error) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text('Approval failed: $error'),
                                ),
                              );
                            }
                          }
                        },
                  icon: const Icon(Icons.verified_outlined),
                  label: const Text('Approve & Print'),
                ),
                OutlinedButton.icon(
                  onPressed: session.compositionPath == null
                      ? null
                      : () async {
                          try {
                            final url = await ref
                                .read(localShareServerProvider)
                                .createShare(
                                  eventId: eventId,
                                  sessionId: session.id,
                                  relativeFilePath: session.sharePath!,
                                  lifetime: Duration(
                                    minutes: expiryMinutes
                                        .clamp(1, 1440)
                                        .toInt(),
                                  ),
                                );
                            if (!context.mounted) return;
                            await showDialog<void>(
                              context: context,
                              builder: (dialogContext) => AlertDialog(
                                title: const Text('Guest Photo QR'),
                                content: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    QrImageView(data: url, size: 220),
                                    const SizedBox(height: AppSpacing.sm),
                                    const Text(
                                      'Guests must be connected to the same Wi-Fi network as the booth.',
                                    ),
                                    const SizedBox(height: AppSpacing.xs),
                                    SelectableText(
                                      url,
                                      textAlign: TextAlign.center,
                                    ),
                                    const SizedBox(height: AppSpacing.xs),
                                    Text(
                                      'Link expires in ${expiryMinutes.clamp(1, 1440)} minutes.',
                                    ),
                                  ],
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () =>
                                        Navigator.of(dialogContext).pop(),
                                    child: const Text('Close'),
                                  ),
                                ],
                              ),
                            );
                          } catch (error) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'Could not create guest QR: $error',
                                  ),
                                ),
                              );
                            }
                          }
                        },
                  icon: const Icon(Icons.qr_code_2),
                  label: const Text('Create Guest QR'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
