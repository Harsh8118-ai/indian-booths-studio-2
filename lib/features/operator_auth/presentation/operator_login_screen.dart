import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/router/app_router.dart';
import '../../../core/config/app_constants.dart';
import '../../../core/design_system/app_colors.dart';
import '../../../core/design_system/app_spacing.dart';
import '../../../shared/widgets/studio_button.dart';
import '../../../shared/widgets/studio_card.dart';
import '../../../shared/widgets/studio_text_field.dart';
import '../application/operator_auth_controller.dart';

class OperatorLoginScreen extends ConsumerStatefulWidget {
  const OperatorLoginScreen({super.key});

  @override
  ConsumerState<OperatorLoginScreen> createState() =>
      _OperatorLoginScreenState();
}

class _OperatorLoginScreenState extends ConsumerState<OperatorLoginScreen> {
  final _pinController = TextEditingController();
  final _confirmPinController = TextEditingController();
  bool _obscurePin = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!ref.read(operatorAuthProvider).isInitialized) {
        ref.read(operatorAuthProvider.notifier).initialize();
      }
    });
  }

  @override
  void dispose() {
    _pinController.dispose();
    _confirmPinController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final authController = ref.read(operatorAuthProvider.notifier);
    final authState = ref.read(operatorAuthProvider);

    final bool success;
    if (!authState.isPinConfigured) {
      success = await authController.configureInitialPin(
        pin: _pinController.text.trim(),
        confirmPin: _confirmPinController.text.trim(),
      );
    } else {
      success = await authController.verifyAndUnlock(
        _pinController.text.trim(),
      );
    }

    if (success && mounted) {
      _pinController.clear();
      _confirmPinController.clear();
      context.go(AppRoutes.operatorDashboard);
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(operatorAuthProvider);
    final textTheme = Theme.of(context).textTheme;
    final isFirstSetup = !authState.isPinConfigured;

    return Scaffold(
      backgroundColor: AppColors.ivoryBackground,
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Back to Welcome',
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.go(AppRoutes.welcome),
        ),
        title: const Text('Operator Access'),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: StudioCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: AppColors.mutedOliveSoft,
                            borderRadius:
                                BorderRadius.circular(AppSpacing.radiusMd),
                          ),
                          child: const Icon(
                            Icons.lock_outline,
                            color: AppColors.mutedOliveDark,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                isFirstSetup
                                    ? 'Create Local Operator PIN'
                                    : 'Unlock Operator Mode',
                                style: textTheme.titleLarge,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                isFirstSetup
                                    ? 'Set a 4–6 digit local PIN secured with Argon2id in device keystore.'
                                    : 'Enter your local operator PIN to continue.',
                                style: textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    StudioTextField(
                      label: isFirstSetup ? 'New Operator PIN' : 'Operator PIN',
                      controller: _pinController,
                      hintText: '4 to 6 digits',
                      obscureText: _obscurePin,
                      maxLength: AppConstants.maxPinLength,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      prefixIcon: const Icon(Icons.pin_outlined),
                      suffixIcon: IconButton(
                        tooltip: _obscurePin ? 'Show PIN' : 'Hide PIN',
                        icon: Icon(
                          _obscurePin
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                        onPressed: () =>
                            setState(() => _obscurePin = !_obscurePin),
                      ),
                      onChanged: (_) =>
                          ref.read(operatorAuthProvider.notifier).clearError(),
                      onFieldSubmitted: (_) {
                        if (!isFirstSetup && !authState.isBusy) _submit();
                      },
                    ),
                    if (isFirstSetup) ...[
                      const SizedBox(height: AppSpacing.md),
                      StudioTextField(
                        label: 'Confirm Operator PIN',
                        controller: _confirmPinController,
                        hintText: 'Re-enter 4 to 6 digits',
                        obscureText: _obscurePin,
                        maxLength: AppConstants.maxPinLength,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        prefixIcon: const Icon(Icons.verified_user_outlined),
                        onChanged: (_) => ref
                            .read(operatorAuthProvider.notifier)
                            .clearError(),
                        onFieldSubmitted: (_) {
                          if (!authState.isBusy) _submit();
                        },
                      ),
                    ],
                    if (authState.errorMessage != null) ...[
                      const SizedBox(height: AppSpacing.md),
                      Container(
                        padding: const EdgeInsets.all(AppSpacing.sm),
                        decoration: BoxDecoration(
                          color: AppColors.statusErrorSoft,
                          borderRadius:
                              BorderRadius.circular(AppSpacing.radiusSm),
                        ),
                        child: Text(
                          authState.errorMessage!,
                          style: textTheme.bodyMedium?.copyWith(
                            color: AppColors.statusError,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: AppSpacing.lg),
                    StudioButton(
                      label: isFirstSetup
                          ? 'Save PIN & Open Dashboard'
                          : 'Unlock Dashboard',
                      icon: Icons.login,
                      isExpanded: true,
                      isLoading: authState.isBusy,
                      onPressed: authState.isBusy ? null : _submit,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    StudioButton(
                      label: 'Return to Guest Welcome',
                      variant: StudioButtonVariant.text,
                      isExpanded: true,
                      onPressed: () => context.go(AppRoutes.welcome),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
