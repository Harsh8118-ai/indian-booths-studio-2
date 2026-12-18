import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/providers/studio_providers.dart';
import '../../../app/router/app_router.dart';
import '../../../core/config/app_constants.dart';
import '../../../core/config/feature_flags.dart';
import '../../../core/design_system/app_colors.dart';
import '../../../core/design_system/app_spacing.dart';
import '../../../domain/events/event_models.dart';
import '../../../domain/settings/app_settings.dart';
import '../../../shared/widgets/section_header.dart';
import '../../../shared/widgets/studio_button.dart';
import '../../../shared/widgets/studio_card.dart';
import '../../../shared/widgets/studio_status_badge.dart';
import '../../../shared/widgets/studio_text_field.dart';
import '../../operator_auth/application/operator_auth_controller.dart';
import '../application/settings_controller.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final _boothNameController = TextEditingController();
  bool _initializedField = false;

  @override
  void dispose() {
    _boothNameController.dispose();
    super.dispose();
  }

  Future<void> _saveSettings(AppSettings updated) async {
    await ref.read(settingsControllerProvider.notifier).updateSettings(updated);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Settings persisted to local database.')),
    );
  }

  Future<void> _showChangePinDialog() async {
    await showDialog<void>(
      context: context,
      builder: (_) => const _ChangePinDialog(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settingsAsync = ref.watch(settingsControllerProvider);
    final loggerEntries = ref.watch(studioLoggerProvider).entries;

    return Scaffold(
      backgroundColor: AppColors.ivoryBackground,
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Back to Dashboard',
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.go(AppRoutes.operatorDashboard),
        ),
        title: const Text('Application Settings'),
      ),
      body: SafeArea(
        child: settingsAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => Center(
            child: Text('Failed to load settings: $error'),
          ),
          data: (settings) {
            if (!_initializedField) {
              _boothNameController.text = settings.boothName;
              _initializedField = true;
            }

            return SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 880),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SectionHeader(
                        title: 'Booth & System Configuration',
                        subtitle:
                            'Configure application defaults, guest controls, print rules, security, storage limits, and slideshow.',
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      StudioCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Application & Security Configuration',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: AppSpacing.md),
                            StudioTextField(
                              label: 'Booth Station Name',
                              controller: _boothNameController,
                              hintText: 'Booth Station 01',
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: const Text(
                                'Auto-recover interrupted capture sessions',
                              ),
                              subtitle: const Text(
                                'Flag incomplete sessions on startup for safe operator review.',
                              ),
                              value: settings.autoRecoverInterruptedSessions,
                              onChanged: (value) => _saveSettings(
                                settings.copyWith(
                                  autoRecoverInterruptedSessions: value,
                                ),
                              ),
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            Wrap(
                              spacing: AppSpacing.sm,
                              runSpacing: AppSpacing.sm,
                              children: [
                                StudioButton(
                                  label: 'Save Booth Name',
                                  icon: Icons.save_outlined,
                                  onPressed: () => _saveSettings(
                                    settings.copyWith(
                                      boothName: _boothNameController.text.trim(),
                                    ),
                                  ),
                                ),
                                StudioButton(
                                  label: 'Change Operator PIN',
                                  icon: Icons.password_outlined,
                                  variant: StudioButtonVariant.secondary,
                                  onPressed: _showChangePinDialog,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      StudioCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Guest Experience & Print Defaults',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: const Text('Allow guest retakes'),
                              value: settings.guestRetakeAllowed,
                              onChanged: (value) => _saveSettings(
                                settings.copyWith(guestRetakeAllowed: value),
                              ),
                            ),
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: const Text(
                                'Show local QR download screen after capture',
                              ),
                              value: settings.guestShowQrScreen,
                              onChanged: (value) => _saveSettings(
                                settings.copyWith(guestShowQrScreen: value),
                              ),
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            DropdownButtonFormField<PrintFormat>(
                              initialValue: settings.defaultPrintFormat,
                              decoration: const InputDecoration(
                                labelText: 'Default Print Format',
                              ),
                              items: [
                                for (final format in PrintFormat.values)
                                  DropdownMenuItem(
                                    value: format,
                                    child: Text(format.label),
                                  ),
                              ],
                              onChanged: (value) {
                                if (value != null) {
                                  _saveSettings(
                                    settings.copyWith(defaultPrintFormat: value),
                                  );
                                }
                              },
                            ),
                            const SizedBox(height: AppSpacing.md),
                            DropdownButtonFormField<PrintApprovalMode>(
                              initialValue: settings.defaultApprovalMode,
                              decoration: const InputDecoration(
                                labelText: 'Default Print Approval Mode',
                              ),
                              items: [
                                for (final mode in PrintApprovalMode.values)
                                  DropdownMenuItem(
                                    value: mode,
                                    child: Text(mode.label),
                                  ),
                              ],
                              onChanged: (value) {
                                if (value != null) {
                                  _saveSettings(
                                    settings.copyWith(
                                      defaultApprovalMode: value,
                                    ),
                                  );
                                }
                              },
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      StudioCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Storage & Slideshow Configuration',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            Text(
                              'Low Storage Warning Threshold: '
                              '${settings.lowStorageWarningMb} MB • '
                              'Session Block Threshold: ${settings.criticalStorageBlockMb} MB',
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: const Text(
                                'Show event branding on live slideshow',
                              ),
                              subtitle: Text(
                                'Slide transition interval: ${settings.slideshowIntervalSeconds}s',
                              ),
                              value: settings.slideshowShowEventBranding,
                              onChanged: (value) => _saveSettings(
                                settings.copyWith(
                                  slideshowShowEventBranding: value,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      StudioCard(
                        backgroundColor: AppColors.warmGreySurface,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'V1 Feature Gates & Diagnostics',
                                    style:
                                        Theme.of(context).textTheme.titleMedium,
                                  ),
                                ),
                                const SizedBox(width: AppSpacing.xs),
                                const StudioStatusBadge(
                                  label: AppConstants.appVersion,
                                  tone: StudioBadgeTone.neutral,
                                ),
                              ],
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            Text(
                              'AI Photo Booth: ${FeatureFlags.aiPhotoBoothEnabled ? "Enabled" : "Disabled (V1 Policy)"} • '
                              'Direct DSLR USB: ${FeatureFlags.dslrDirectUsbEnabled ? "Enabled" : "Disabled (Phase 3)"}',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            const SizedBox(height: AppSpacing.md),
                            Text(
                              'Recent Structured Logs (${loggerEntries.length})',
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                            const SizedBox(height: AppSpacing.xs),
                            for (final entry in loggerEntries.reversed.take(5))
                              Padding(
                                padding: const EdgeInsets.only(bottom: 4),
                                child: Text(
                                  '[${entry.level.name.toUpperCase()}][${entry.module}] ${entry.message}',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _ChangePinDialog extends ConsumerStatefulWidget {
  const _ChangePinDialog();

  @override
  ConsumerState<_ChangePinDialog> createState() => _ChangePinDialogState();
}

class _ChangePinDialogState extends ConsumerState<_ChangePinDialog> {
  final _currentController = TextEditingController();
  final _newController = TextEditingController();
  final _confirmController = TextEditingController();
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _currentController.dispose();
    _newController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final ok = await ref.read(operatorAuthProvider.notifier).changePin(
          currentPin: _currentController.text.trim(),
          newPin: _newController.text.trim(),
          confirmNewPin: _confirmController.text.trim(),
        );
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Operator PIN updated securely.')),
      );
    } else {
      setState(() {
        _saving = false;
        _error = ref.read(operatorAuthProvider).errorMessage;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Change Operator PIN'),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            StudioTextField(
              label: 'Current PIN',
              controller: _currentController,
              obscureText: true,
              maxLength: AppConstants.maxPinLength,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            ),
            const SizedBox(height: AppSpacing.md),
            StudioTextField(
              label: 'New PIN',
              controller: _newController,
              obscureText: true,
              maxLength: AppConstants.maxPinLength,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            ),
            const SizedBox(height: AppSpacing.md),
            StudioTextField(
              label: 'Confirm New PIN',
              controller: _confirmController,
              obscureText: true,
              maxLength: AppConstants.maxPinLength,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              errorText: _error,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _submit,
          child: const Text('Update PIN'),
        ),
      ],
    );
  }
}
