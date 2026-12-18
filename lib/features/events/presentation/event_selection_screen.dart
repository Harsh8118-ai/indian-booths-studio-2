import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/router/app_router.dart';
import '../../../app/providers/studio_providers.dart';
import '../../../core/design_system/app_colors.dart';
import '../../../core/design_system/app_spacing.dart';
import '../../../domain/events/event_models.dart';
import '../../../shared/widgets/section_header.dart';
import '../../../shared/widgets/studio_button.dart';
import '../../../shared/widgets/studio_card.dart';
import '../../../shared/widgets/studio_status_badge.dart';
import '../../../shared/widgets/studio_text_field.dart';
import '../application/event_controller.dart';

class EventSelectionScreen extends ConsumerStatefulWidget {
  const EventSelectionScreen({super.key});

  @override
  ConsumerState<EventSelectionScreen> createState() =>
      _EventSelectionScreenState();
}

class _EventSelectionScreenState extends ConsumerState<EventSelectionScreen> {
  Future<void> _showCreateEventDialog() async {
    await showDialog<void>(
      context: context,
      builder: (_) => const _CreateEventDialog(),
    );
  }

  Future<void> _showBrandingDialog(StudioEvent event) async {
    await showDialog<void>(context: context, builder: (_) => _GuestBrandingDialog(event: event));
  }

  Future<void> _showEditEventDialog(StudioEvent event) async {
    await showDialog<void>(context: context, builder: (_) => _EditEventDialog(event: event));
  }

  Future<void> _confirmDeleteEvent(StudioEvent event) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete Event Workspace?'),
        content: Text(
          'This permanently deletes "${event.name}", its sessions, print records, '
          'and isolated local media directory (${event.workspaceRelativePath}). '
          'This action cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.statusError,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete Permanently'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await ref.read(eventControllerProvider.notifier).deleteEvent(event.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(eventControllerProvider);
    final activeId = state.activeEvent?.id;

    return Scaffold(
      backgroundColor: AppColors.ivoryBackground,
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Back to Dashboard',
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.go(AppRoutes.operatorDashboard),
        ),
        title: const Text('Event Selection'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: AppSpacing.md),
            child: StudioButton(
              label: 'New Event',
              icon: Icons.add,
              onPressed: _showCreateEventDialog,
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 880),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SectionHeader(
                    title: 'Isolated Event Workspaces',
                    subtitle:
                        'Switch between events without sharing media, templates, or print queues.',
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  if (state.events.isEmpty)
                    StudioCard(
                      padding: const EdgeInsets.all(AppSpacing.xl),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'No Events Created Yet',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          Text(
                            'Create your first event workspace to configure booth '
                            'experience settings, print formats, and guest welcome branding.',
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                          const SizedBox(height: AppSpacing.lg),
                          StudioButton(
                            label: 'Create First Event',
                            icon: Icons.add_circle_outline,
                            onPressed: _showCreateEventDialog,
                          ),
                        ],
                      ),
                    )
                  else
                    Column(
                      children: [
                        for (final event in state.events) ...[
                          _EventTile(
                            event: event,
                            isActive: event.id == activeId,
                            onActivate: () => ref
                                .read(eventControllerProvider.notifier)
                                .selectActiveEvent(event.id),
                            onArchive: () => ref
                                .read(eventControllerProvider.notifier)
                                .archiveEvent(event.id),
                            onDelete: () => _confirmDeleteEvent(event),
                            onBranding: () => _showBrandingDialog(event),
                            onEdit: () => _showEditEventDialog(event),
                          ),
                          const SizedBox(height: AppSpacing.md),
                        ],
                      ],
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

class _CreateEventDialog extends ConsumerStatefulWidget {
  const _CreateEventDialog();

  @override
  ConsumerState<_CreateEventDialog> createState() => _CreateEventDialogState();
}

class _CreateEventDialogState extends ConsumerState<_CreateEventDialog> {
  final _nameController = TextEditingController();
  EventType _selectedType = EventType.wedding;
  ExperienceMode _selectedExperience = ExperienceMode.standard;
  PrintFormat _selectedFormat = PrintFormat.standard4x6;
  PrintApprovalMode _selectedApproval = PrintApprovalMode.guest;
  int _photosPerSession = 4;
  String? _validationError;
  bool _isSubmitting = false;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _validationError = 'Please enter an event name.');
      return;
    }

    setState(() {
      _validationError = null;
      _isSubmitting = true;
    });

    await ref.read(eventControllerProvider.notifier).createEvent(
          name: name,
          eventType: _selectedType,
          eventDate: DateTime.now(),
          settings: EventSettings(
            experienceMode: _selectedExperience,
            photosPerSession: _photosPerSession,
            printFormat: _selectedFormat,
            printApprovalMode: _selectedApproval,
          ),
        );

    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Create Event Workspace'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              StudioTextField(
                label: 'Event Name',
                controller: _nameController,
                hintText: 'e.g. Kapoor Wedding Reception',
                errorText: _validationError,
              ),
              const SizedBox(height: AppSpacing.md),
              DropdownButtonFormField<EventType>(
                initialValue: _selectedType,
                decoration: const InputDecoration(labelText: 'Event Type'),
                items: [
                  for (final type in EventType.values)
                    DropdownMenuItem(value: type, child: Text(type.label)),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _selectedType = value);
                },
              ),
              const SizedBox(height: AppSpacing.md),
              DropdownButtonFormField<ExperienceMode>(
                initialValue: _selectedExperience,
                decoration:
                    const InputDecoration(labelText: 'Booth Experience'),
                items: [
                  for (final mode in ExperienceMode.values)
                    DropdownMenuItem(value: mode, child: Text(mode.label)),
                ],
                onChanged: (value) {
                  if (value != null) {
                    setState(() => _selectedExperience = value);
                  }
                },
              ),
              const SizedBox(height: AppSpacing.md),
              DropdownButtonFormField<PrintFormat>(
                initialValue: _selectedFormat,
                decoration: const InputDecoration(labelText: 'Print Format'),
                items: [
                  for (final format in PrintFormat.values)
                    DropdownMenuItem(value: format, child: Text(format.label)),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _selectedFormat = value);
                },
              ),
              const SizedBox(height: AppSpacing.md),
              DropdownButtonFormField<int>(
                initialValue: _photosPerSession,
                decoration:
                    const InputDecoration(labelText: 'Photos Per Sequence'),
                items: const [
                  DropdownMenuItem(value: 1, child: Text('1 Photo')),
                  DropdownMenuItem(value: 3, child: Text('3 Photos')),
                  DropdownMenuItem(value: 4, child: Text('4 Photos')),
                  DropdownMenuItem(value: 6, child: Text('6 Photos')),
                ],
                onChanged: (value) {
                  if (value != null) {
                    setState(() => _photosPerSession = value);
                  }
                },
              ),
              const SizedBox(height: AppSpacing.md),
              DropdownButtonFormField<PrintApprovalMode>(
                initialValue: _selectedApproval,
                decoration:
                    const InputDecoration(labelText: 'Print Approval Mode'),
                items: [
                  for (final mode in PrintApprovalMode.values)
                    DropdownMenuItem(value: mode, child: Text(mode.label)),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _selectedApproval = value);
                },
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSubmitting ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _isSubmitting ? null : _submit,
          child: const Text('Create & Activate'),
        ),
      ],
    );
  }
}

class _EventTile extends StatelessWidget {
  const _EventTile({
    required this.event,
    required this.isActive,
    required this.onActivate,
    required this.onArchive,
    required this.onDelete,
    required this.onBranding,
    required this.onEdit,
  });

  final StudioEvent event;
  final bool isActive;
  final VoidCallback onActivate;
  final VoidCallback onArchive;
  final VoidCallback onDelete;
  final VoidCallback onBranding;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final isArchived = event.status == EventStatus.archived;
    final dateText = DateFormat.yMMMd().format(event.eventDate.toLocal());

    return StudioCard(
      borderColor: isActive ? AppColors.mutedOlive : AppColors.hairlineBorder,
      backgroundColor:
          isActive ? AppColors.mutedOliveSoft : AppColors.ivoryElevated,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  event.name,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              StudioStatusBadge(
                label: isActive ? 'Active Workspace' : event.status.label,
                tone: isActive
                    ? StudioBadgeTone.success
                    : isArchived
                        ? StudioBadgeTone.neutral
                        : StudioBadgeTone.accent,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            '${event.eventType.label} • $dateText • '
            '${event.settings.experienceMode.label} • '
            '${event.settings.photosPerSession} shots • '
            '${event.settings.printFormat.label}',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            'Workspace Path: ${event.workspaceRelativePath}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              StudioButton(label: 'Edit Settings', icon: Icons.tune, variant: StudioButtonVariant.secondary, onPressed: onEdit),
              StudioButton(label: 'Guest Branding', icon: Icons.branding_watermark_outlined, variant: StudioButtonVariant.secondary, onPressed: onBranding),
              if (!isActive && !isArchived)
                StudioButton(
                  label: 'Activate Event',
                  icon: Icons.check_circle_outline,
                  onPressed: onActivate,
                ),
              if (!isArchived)
                StudioButton(
                  label: 'Archive',
                  icon: Icons.archive_outlined,
                  variant: StudioButtonVariant.secondary,
                  onPressed: onArchive,
                ),
              StudioButton(
                label: 'Delete',
                icon: Icons.delete_outline,
                variant: StudioButtonVariant.destructive,
                onPressed: onDelete,
              ),
            ],
          ),
        ],
      ),
    );
  }
}


class _ThemePreview extends StatelessWidget {
  const _ThemePreview({required this.theme});
  final String theme;
  @override
  Widget build(BuildContext context) {
    final colors = switch (theme) {
      'midnight' => (const Color(0xFF182332), const Color(0xFF9CB7D8)),
      'blush' => (const Color(0xFFFFF3F2), const Color(0xFFB96F7D)),
      'emerald' => (const Color(0xFFF0F5F0), const Color(0xFF4D806B)),
      'champagne' => (const Color(0xFFFAF5EB), const Color(0xFFB18A50)),
      _ => (const Color(0xFFF7F5EF), const Color(0xFF78835B)),
    };
    return Container(height: 54, decoration: BoxDecoration(color: colors.$1, borderRadius: BorderRadius.circular(12), border: Border.all(color: colors.$2)), child: Row(children: [const SizedBox(width: 14), Container(width: 26, height: 26, decoration: BoxDecoration(color: colors.$2, shape: BoxShape.circle)), const SizedBox(width: 12), Text('Guest kiosk preview', style: TextStyle(color: theme == 'midnight' ? Colors.white : const Color(0xFF292929), fontWeight: FontWeight.w600))]));
  }
}

class _GuestBrandingDialog extends ConsumerStatefulWidget {
  const _GuestBrandingDialog({required this.event});
  final StudioEvent event;
  @override
  ConsumerState<_GuestBrandingDialog> createState() => _GuestBrandingDialogState();
}

class _GuestBrandingDialogState extends ConsumerState<_GuestBrandingDialog> {
  final _welcomeSubtitle = TextEditingController();
  final _readyTitle = TextEditingController();
  final _readySubtitle = TextEditingController();
  final _instructionIntro = TextEditingController();
  final _logoPath = TextEditingController();
  String _theme = 'ivory';
  bool _saving = false;
  bool _loading = true;

  @override
  void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    final data = await ref.read(mediaStorageServiceProvider).readGuestBranding(widget.event.id);
    if (!mounted) return;
    _welcomeSubtitle.text = data['welcomeSubtitle'] ?? '';
    _readyTitle.text = data['readyTitle'] ?? '';
    _readySubtitle.text = data['readySubtitle'] ?? '';
    _instructionIntro.text = data['instructionIntro'] ?? '';
    _logoPath.text = data['logoPath'] ?? '';
    _theme = data['theme'] ?? 'ivory';
    setState(() => _loading = false);
  }
  Future<void> _pickLogo() async {
    final result = await FilePicker.platform.pickFiles(type: FileType.image, allowMultiple: false, withData: true);
    if (result == null || result.files.isEmpty) return;
    final picked = result.files.single;
    final bytes = picked.bytes;
    if (bytes == null || bytes.isEmpty || bytes.length > 20 * 1024 * 1024) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Choose a readable image smaller than 20 MB.')));
      return;
    }
    final ext = (picked.extension ?? 'png').toLowerCase();
    final safeExt = ['png', 'jpg', 'jpeg', 'webp'].contains(ext) ? ext : 'png';
    setState(() => _saving = true);
    try {
      final stored = await ref.read(mediaStorageServiceProvider).writeEventTemplateAssetAtomically(
        eventId: widget.event.id, fileName: 'guest_brand_${DateTime.now().microsecondsSinceEpoch}.$safeExt',
        bytes: Uint8List.fromList(bytes),
      );
      if (mounted) { _logoPath.text = stored.relativePath; setState(() => _saving = false); }
    } catch (error) {
      if (mounted) { setState(() => _saving = false); ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Logo import failed: $error'))); }
    }
  }
  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await ref.read(mediaStorageServiceProvider).saveGuestBranding(eventId: widget.event.id, branding: {
        'welcomeSubtitle': _welcomeSubtitle.text.trim(),
        'readyTitle': _readyTitle.text.trim(),
        'readySubtitle': _readySubtitle.text.trim(),
        'instructionIntro': _instructionIntro.text.trim(),
        'logoPath': _logoPath.text.trim(),
        'theme': _theme,
      });
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) { setState(() => _saving = false); ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not save guest branding: $error'))); }
    }
  }
  @override
  void dispose() {
    _welcomeSubtitle.dispose(); _readyTitle.dispose(); _readySubtitle.dispose(); _instructionIntro.dispose(); _logoPath.dispose(); super.dispose();
  }
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Guest Branding • ${widget.event.name}'),
    content: SizedBox(width: 440, child: _loading ? const Center(child: CircularProgressIndicator()) : SingleChildScrollView(child: Column(
      mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: _welcomeSubtitle, decoration: const InputDecoration(labelText: 'Welcome screen subtitle')),
        TextField(controller: _readyTitle, decoration: const InputDecoration(labelText: 'Ready screen heading')),
        TextField(controller: _readySubtitle, decoration: const InputDecoration(labelText: 'Ready screen subtitle')),
        TextField(controller: _instructionIntro, decoration: const InputDecoration(labelText: 'Instruction introduction')),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: _theme,
          decoration: const InputDecoration(labelText: 'Kiosk colour theme'),
          items: const [
            DropdownMenuItem(value: 'ivory', child: Text('Ivory & Olive — Classic')),
            DropdownMenuItem(value: 'midnight', child: Text('Midnight — Modern')),
            DropdownMenuItem(value: 'blush', child: Text('Blush — Romantic')),
            DropdownMenuItem(value: 'emerald', child: Text('Emerald — Botanical')),
            DropdownMenuItem(value: 'champagne', child: Text('Champagne — Luxury')),
          ],
          onChanged: _saving ? null : (value) { if (value != null) setState(() => _theme = value); },
        ),
        const SizedBox(height: 8),
        _ThemePreview(theme: _theme),
        const SizedBox(height: 8),
        Row(children: [Expanded(child: Text(_logoPath.text.isEmpty ? 'No event logo selected' : _logoPath.text.split('/').last, overflow: TextOverflow.ellipsis)), TextButton.icon(onPressed: _saving ? null : _pickLogo, icon: const Icon(Icons.upload_file), label: const Text('Upload logo'))]),
        const Text('Leave text fields blank to use the default kiosk copy.', style: TextStyle(fontSize: 12)),
      ],
    ))),
    actions: [
      TextButton(onPressed: _saving ? null : () => Navigator.of(context).pop(), child: const Text('Cancel')),
      FilledButton(onPressed: _saving || _loading ? null : _save, child: Text(_saving ? 'Saving…' : 'Save branding')),
    ],
  );
}

class _EditEventDialog extends ConsumerStatefulWidget {
  const _EditEventDialog({required this.event});
  final StudioEvent event;
  @override
  ConsumerState<_EditEventDialog> createState() => _EditEventDialogState();
}

class _EditEventDialogState extends ConsumerState<_EditEventDialog> {
  late final TextEditingController _nameController;
  late EventType _type;
  late ExperienceMode _experience;
  late PrintFormat _format;
  late PrintApprovalMode _approval;
  late int _photosPerSession;
  late int _countdownSeconds;
  late int _interShotDelaySeconds;
  late bool _allowRetakes;
  late int _maxRetakes;
  late int _defaultPrintCopies;
  late bool _slideshowEnabled;
  late int _slideshowIntervalSeconds;
  late bool _qrSharingEnabled;
  late int _qrExpiryMinutes;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.event;
    final s = e.settings;
    _nameController = TextEditingController(text: e.name);
    _type = e.eventType;
    _experience = s.experienceMode;
    _format = s.printFormat;
    _approval = s.printApprovalMode;
    _photosPerSession = s.photosPerSession;
    _countdownSeconds = s.countdownSeconds;
    _interShotDelaySeconds = s.interShotDelaySeconds;
    _allowRetakes = s.allowRetakes;
    _maxRetakes = s.maxRetakes;
    _defaultPrintCopies = s.defaultPrintCopies;
    _slideshowEnabled = s.slideshowEnabled;
    _slideshowIntervalSeconds = s.slideshowIntervalSeconds;
    _qrSharingEnabled = s.qrSharingEnabled;
    _qrExpiryMinutes = s.qrExpiryMinutes;
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Event name cannot be empty.');
      return;
    }
    setState(() { _saving = true; _error = null; });
    final updated = widget.event.copyWith(
      name: name,
      eventType: _type,
      settings: widget.event.settings.copyWith(
        experienceMode: _experience,
        printFormat: _format,
        printApprovalMode: _approval,
        photosPerSession: _photosPerSession,
        countdownSeconds: _countdownSeconds,
        interShotDelaySeconds: _interShotDelaySeconds,
        allowRetakes: _allowRetakes,
        maxRetakes: _maxRetakes,
        defaultPrintCopies: _defaultPrintCopies,
        slideshowEnabled: _slideshowEnabled,
        slideshowIntervalSeconds: _slideshowIntervalSeconds,
        qrSharingEnabled: _qrSharingEnabled,
        qrExpiryMinutes: _qrExpiryMinutes,
      ),
    );
    await ref.read(eventControllerProvider.notifier).updateEvent(updated);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Edit Event • ${widget.event.name}'),
      content: SizedBox(
        width: 480,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 620),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                StudioTextField(
                  label: 'Event Name',
                  controller: _nameController,
                  errorText: _error,
                ),
                const SizedBox(height: AppSpacing.sm),
                DropdownButtonFormField<EventType>(
                  initialValue: _type,
                  decoration: const InputDecoration(labelText: 'Event Type'),
                  items: [for (final t in EventType.values) DropdownMenuItem(value: t, child: Text(t.label))],
                  onChanged: _saving ? null : (v) { if (v != null) setState(() => _type = v); },
                ),
                const SizedBox(height: AppSpacing.sm),
                DropdownButtonFormField<ExperienceMode>(
                  initialValue: _experience,
                  decoration: const InputDecoration(labelText: 'Booth Experience'),
                  items: [for (final m in ExperienceMode.values) DropdownMenuItem(value: m, child: Text(m.label))],
                  onChanged: _saving ? null : (v) { if (v != null) setState(() => _experience = v); },
                ),
                const SizedBox(height: AppSpacing.sm),
                DropdownButtonFormField<PrintFormat>(
                  initialValue: _format,
                  decoration: const InputDecoration(labelText: 'Print Format'),
                  items: [for (final f in PrintFormat.values) DropdownMenuItem(value: f, child: Text(f.label))],
                  onChanged: _saving ? null : (v) { if (v != null) setState(() => _format = v); },
                ),
                const SizedBox(height: AppSpacing.sm),
                DropdownButtonFormField<int>(
                  initialValue: _photosPerSession,
                  decoration: const InputDecoration(labelText: 'Photos Per Sequence'),
                  items: const [
                    DropdownMenuItem(value: 1, child: Text('1 Photo')),
                    DropdownMenuItem(value: 2, child: Text('2 Photos')),
                    DropdownMenuItem(value: 3, child: Text('3 Photos')),
                    DropdownMenuItem(value: 4, child: Text('4 Photos')),
                    DropdownMenuItem(value: 6, child: Text('6 Photos')),
                    DropdownMenuItem(value: 8, child: Text('8 Photos')),
                  ],
                  onChanged: _saving ? null : (v) { if (v != null) setState(() => _photosPerSession = v); },
                ),
                const SizedBox(height: AppSpacing.sm),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        initialValue: _countdownSeconds.clamp(1, 10),
                        decoration: const InputDecoration(labelText: 'Countdown (s)'),
                        items: [for (final s in [1, 2, 3, 4, 5, 8, 10]) DropdownMenuItem(value: s, child: Text('${s}s'))],
                        onChanged: _saving ? null : (v) { if (v != null) setState(() => _countdownSeconds = v); },
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        initialValue: _interShotDelaySeconds.clamp(1, 10),
                        decoration: const InputDecoration(labelText: 'Between Shots (s)'),
                        items: [for (final s in [1, 2, 3, 4, 5, 8, 10]) DropdownMenuItem(value: s, child: Text('${s}s'))],
                        onChanged: _saving ? null : (v) { if (v != null) setState(() => _interShotDelaySeconds = v); },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Allow Retakes'),
                  value: _allowRetakes,
                  onChanged: _saving ? null : (v) => setState(() => _allowRetakes = v),
                ),
                if (_allowRetakes)
                  DropdownButtonFormField<int>(
                    initialValue: _maxRetakes.clamp(1, 5),
                    decoration: const InputDecoration(labelText: 'Max Retakes Per Session'),
                    items: [for (final n in [1, 2, 3, 4, 5]) DropdownMenuItem(value: n, child: Text('$n retake${n == 1 ? '' : 's'}'))],
                    onChanged: _saving ? null : (v) { if (v != null) setState(() => _maxRetakes = v); },
                  ),
                const SizedBox(height: AppSpacing.sm),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        initialValue: _defaultPrintCopies.clamp(1, 10),
                        decoration: const InputDecoration(labelText: 'Default Copies'),
                        items: [for (var n = 1; n <= 10; n++) DropdownMenuItem(value: n, child: Text('$n'))],
                        onChanged: _saving ? null : (v) { if (v != null) setState(() => _defaultPrintCopies = v); },
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: DropdownButtonFormField<PrintApprovalMode>(
                        initialValue: _approval,
                        decoration: const InputDecoration(labelText: 'Print Approval'),
                        items: [for (final a in PrintApprovalMode.values) DropdownMenuItem(value: a, child: Text(a.label))],
                        onChanged: _saving ? null : (v) { if (v != null) setState(() => _approval = v); },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Enable Live Slideshow'),
                  value: _slideshowEnabled,
                  onChanged: _saving ? null : (v) => setState(() => _slideshowEnabled = v),
                ),
                if (_slideshowEnabled)
                  DropdownButtonFormField<int>(
                    initialValue: _slideshowIntervalSeconds.clamp(2, 60),
                    decoration: const InputDecoration(labelText: 'Slide Interval (s)'),
                    items: [for (final s in [2, 3, 4, 5, 8, 10, 15, 20, 30, 60]) DropdownMenuItem(value: s, child: Text('${s}s'))],
                    onChanged: _saving ? null : (v) { if (v != null) setState(() => _slideshowIntervalSeconds = v); },
                  ),
                const SizedBox(height: AppSpacing.sm),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Enable Local QR Sharing'),
                  value: _qrSharingEnabled,
                  onChanged: _saving ? null : (v) => setState(() => _qrSharingEnabled = v),
                ),
                if (_qrSharingEnabled)
                  DropdownButtonFormField<int>(
                    initialValue: [15, 30, 60, 120, 240, 480, 1440].contains(_qrExpiryMinutes) ? _qrExpiryMinutes : 120,
                    decoration: const InputDecoration(labelText: 'QR Link Expiry'),
                    items: const [
                      DropdownMenuItem(value: 15, child: Text('15 minutes')),
                      DropdownMenuItem(value: 30, child: Text('30 minutes')),
                      DropdownMenuItem(value: 60, child: Text('1 hour')),
                      DropdownMenuItem(value: 120, child: Text('2 hours')),
                      DropdownMenuItem(value: 240, child: Text('4 hours')),
                      DropdownMenuItem(value: 480, child: Text('8 hours')),
                      DropdownMenuItem(value: 1440, child: Text('24 hours')),
                    ],
                    onChanged: _saving ? null : (v) { if (v != null) setState(() => _qrExpiryMinutes = v); },
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _saving ? null : () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(onPressed: _saving ? null : _save, child: Text(_saving ? 'Saving…' : 'Save Settings')),
      ],
    );
  }
}
