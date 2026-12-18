import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers/studio_providers.dart';
import '../../../core/security/pin_hasher.dart';

class OperatorAuthState {
  const OperatorAuthState({
    required this.isInitialized,
    required this.isPinConfigured,
    required this.isAuthenticated,
    this.isBusy = false,
    this.failedAttempts = 0,
    this.lockedUntilUtc,
    this.errorMessage,
  });

  final bool isInitialized;
  final bool isPinConfigured;
  final bool isAuthenticated;
  final bool isBusy;
  final int failedAttempts;
  final DateTime? lockedUntilUtc;
  final String? errorMessage;

  bool get isLockedOut =>
      lockedUntilUtc != null && DateTime.now().toUtc().isBefore(lockedUntilUtc!);

  OperatorAuthState copyWith({
    bool? isInitialized,
    bool? isPinConfigured,
    bool? isAuthenticated,
    bool? isBusy,
    int? failedAttempts,
    DateTime? lockedUntilUtc,
    bool clearLockout = false,
    String? errorMessage,
    bool clearError = false,
  }) {
    return OperatorAuthState(
      isInitialized: isInitialized ?? this.isInitialized,
      isPinConfigured: isPinConfigured ?? this.isPinConfigured,
      isAuthenticated: isAuthenticated ?? this.isAuthenticated,
      isBusy: isBusy ?? this.isBusy,
      failedAttempts: failedAttempts ?? this.failedAttempts,
      lockedUntilUtc:
          clearLockout ? null : (lockedUntilUtc ?? this.lockedUntilUtc),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

class OperatorAuthController extends Notifier<OperatorAuthState> {
  static const int maxFailedAttempts = 5;
  static const Duration lockoutDuration = Duration(seconds: 30);

  @override
  OperatorAuthState build() {
    return const OperatorAuthState(
      isInitialized: false,
      isPinConfigured: false,
      isAuthenticated: false,
    );
  }

  /// Checks secure credential storage at startup without unlocking operator mode.
  Future<void> initialize() async {
    try {
      final store = ref.read(secureCredentialStoreProvider);
      final existingHash = await store.readEncodedPinHash();
      final persistedAttempts = await store.readFailedPinAttempts();
      final persistedLockout = await store.readPinLockoutUntilUtc();
      final lockoutIsActive = persistedLockout != null &&
          DateTime.now().toUtc().isBefore(persistedLockout);
      if (persistedLockout != null && !lockoutIsActive) {
        await store.clearPinFailureState();
      }
      state = state.copyWith(
        isInitialized: true,
        isPinConfigured: existingHash != null && existingHash.isNotEmpty,
        failedAttempts: lockoutIsActive ? 0 : persistedAttempts,
        lockedUntilUtc: lockoutIsActive ? persistedLockout : null,
        clearLockout: !lockoutIsActive,
        clearError: true,
      );
    } catch (error, stackTrace) {
      ref.read(studioLoggerProvider).error(
            'OperatorAuth',
            'Failed to read secure credential store.',
            error: error,
            stackTrace: stackTrace,
          );
      state = state.copyWith(
        isInitialized: true,
        isPinConfigured: false,
        errorMessage: 'Unable to access secure credential store.',
      );
    }
  }

  /// Configures the initial local operator PIN using Argon2id and persists
  /// only the salted KDF output in platform secure storage.
  Future<bool> configureInitialPin({
    required String pin,
    required String confirmPin,
  }) async {
    final logger = ref.read(studioLoggerProvider);
    if (!PinHasher.isValidPinFormat(pin)) {
      state = state.copyWith(
        errorMessage: 'PIN must be 4 to 6 numeric digits.',
      );
      return false;
    }
    if (pin != confirmPin) {
      state = state.copyWith(
        errorMessage: 'PIN entries do not match.',
      );
      return false;
    }

    state = state.copyWith(isBusy: true, clearError: true);
    try {
      final config = ref.read(pinKdfConfigProvider);
      final encodedHash = await PinHasher.hashPin(pin, config: config);
      final store = ref.read(secureCredentialStoreProvider);
      await store.writeEncodedPinHash(encodedHash);
      await store.clearPinFailureState();

      state = const OperatorAuthState(
        isInitialized: true,
        isPinConfigured: true,
        isAuthenticated: true,
      );
      logger.info(
        'OperatorAuth',
        'Configured Argon2id operator PIN in secure credential store.',
      );
      return true;
    } catch (error, stackTrace) {
      logger.error(
        'OperatorAuth',
        'Failed to store operator PIN.',
        error: error,
        stackTrace: stackTrace,
      );
      state = state.copyWith(
        isBusy: false,
        errorMessage: 'Could not save PIN securely.',
      );
      return false;
    }
  }

  /// Verifies an existing local operator PIN against the stored Argon2id hash.
  Future<bool> verifyAndUnlock(String candidatePin) async {
    final logger = ref.read(studioLoggerProvider);

    if (state.isLockedOut) {
      final remaining =
          state.lockedUntilUtc!.difference(DateTime.now().toUtc()).inSeconds + 1;
      state = state.copyWith(
        errorMessage:
            'Too many incorrect attempts. Try again in ${remaining}s.',
      );
      return false;
    }

    state = state.copyWith(isBusy: true, clearError: true);
    try {
      final encodedHash =
          await ref.read(secureCredentialStoreProvider).readEncodedPinHash();
      if (encodedHash == null || encodedHash.isEmpty) {
        state = state.copyWith(
          isBusy: false,
          isPinConfigured: false,
          errorMessage: 'No operator PIN configured yet.',
        );
        return false;
      }

      final ok = await PinHasher.verifyPin(
        candidatePin: candidatePin,
        encodedRecord: encodedHash,
      );

      if (!ok) {
        final nextAttempts = state.failedAttempts + 1;
        final shouldLock = nextAttempts >= maxFailedAttempts;
        final lockedUntil = shouldLock
            ? DateTime.now().toUtc().add(lockoutDuration)
            : null;
        logger.warning(
          'OperatorAuth',
          'Failed operator PIN attempt ($nextAttempts/$maxFailedAttempts).',
        );
        await ref.read(secureCredentialStoreProvider).writePinFailureState(
              failedAttempts: shouldLock ? 0 : nextAttempts,
              lockedUntilUtc: lockedUntil,
            );
        state = state.copyWith(
          isBusy: false,
          isAuthenticated: false,
          failedAttempts: shouldLock ? 0 : nextAttempts,
          lockedUntilUtc: lockedUntil,
          errorMessage: shouldLock
              ? 'Too many incorrect attempts. Locked for ${lockoutDuration.inSeconds} seconds.'
              : 'Incorrect PIN. Please try again.',
        );
        return false;
      }

      await ref.read(secureCredentialStoreProvider).clearPinFailureState();
      logger.info('OperatorAuth', 'Operator mode unlocked.');
      state = state.copyWith(
        isBusy: false,
        isInitialized: true,
        isPinConfigured: true,
        isAuthenticated: true,
        failedAttempts: 0,
        clearLockout: true,
        clearError: true,
      );
      return true;
    } catch (error, stackTrace) {
      logger.error(
        'OperatorAuth',
        'Error verifying operator PIN.',
        error: error,
        stackTrace: stackTrace,
      );
      state = state.copyWith(
        isBusy: false,
        errorMessage: 'PIN verification failed due to storage error.',
      );
      return false;
    }
  }

  /// Updates an existing operator PIN once current PIN is verified.
  Future<bool> changePin({
    required String currentPin,
    required String newPin,
    required String confirmNewPin,
  }) async {
    final logger = ref.read(studioLoggerProvider);
    if (!PinHasher.isValidPinFormat(newPin)) {
      state = state.copyWith(
        errorMessage: 'New PIN must be 4 to 6 numeric digits.',
      );
      return false;
    }
    if (newPin != confirmNewPin) {
      state = state.copyWith(errorMessage: 'New PIN entries do not match.');
      return false;
    }

    state = state.copyWith(isBusy: true, clearError: true);
    try {
      final store = ref.read(secureCredentialStoreProvider);
      final encodedHash = await store.readEncodedPinHash();
      if (encodedHash != null && encodedHash.isNotEmpty) {
        final currentValid = await PinHasher.verifyPin(
          candidatePin: currentPin,
          encodedRecord: encodedHash,
        );
        if (!currentValid) {
          state = state.copyWith(
            isBusy: false,
            errorMessage: 'Current PIN is incorrect.',
          );
          return false;
        }
      }

      final config = ref.read(pinKdfConfigProvider);
      final newEncoded = await PinHasher.hashPin(newPin, config: config);
      await store.writeEncodedPinHash(newEncoded);
      await store.clearPinFailureState();

      state = state.copyWith(
        isBusy: false,
        isPinConfigured: true,
        clearError: true,
      );
      logger.info('OperatorAuth', 'Operator PIN rotated cleanly.');
      return true;
    } catch (error, stackTrace) {
      logger.error(
        'OperatorAuth',
        'Failed to rotate operator PIN.',
        error: error,
        stackTrace: stackTrace,
      );
      state = state.copyWith(
        isBusy: false,
        errorMessage: 'Could not update operator PIN.',
      );
      return false;
    }
  }

  void lockOperatorMode() {
    ref.read(studioLoggerProvider).info('OperatorAuth', 'Operator mode locked.');
    state = state.copyWith(isAuthenticated: false, clearError: true);
  }

  void clearError() {
    if (state.errorMessage != null) {
      state = state.copyWith(clearError: true);
    }
  }
}

final operatorAuthProvider =
    NotifierProvider<OperatorAuthController, OperatorAuthState>(
  OperatorAuthController.new,
);
