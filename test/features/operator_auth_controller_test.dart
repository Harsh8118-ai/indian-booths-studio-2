import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:indian_booths_studio/app/providers/studio_providers.dart';
import 'package:indian_booths_studio/core/security/pin_hasher.dart';
import 'package:indian_booths_studio/core/security/secure_credential_store.dart';
import 'package:indian_booths_studio/features/operator_auth/application/operator_auth_controller.dart';

void main() {
  group('OperatorAuthController (Argon2id + SecureCredentialStore)', () {
    test('configures PIN, persists across restart, locks, changes, and enforces lockout',
        () async {
      final sharedStore = InMemoryCredentialStore();

      final container1 = ProviderContainer(
        overrides: [
          secureCredentialStoreProvider.overrideWithValue(sharedStore),
          pinKdfConfigProvider.overrideWithValue(PinKdfConfig.fastTest),
        ],
      );
      final auth1 = container1.read(operatorAuthProvider.notifier);
      await auth1.initialize();
      expect(container1.read(operatorAuthProvider).isPinConfigured, isFalse);

      expect(
        await auth1.configureInitialPin(pin: '12', confirmPin: '12'),
        isFalse,
      );
      expect(
        await auth1.configureInitialPin(pin: '4589', confirmPin: '4588'),
        isFalse,
      );
      expect(
        await auth1.configureInitialPin(pin: '4589', confirmPin: '4589'),
        isTrue,
      );

      // Plaintext PIN is never written to secure storage.
      final stored = await sharedStore.readEncodedPinHash();
      expect(stored, isNotNull);
      expect(stored!.contains('4589'), isFalse);
      container1.dispose();

      // Simulate fresh app restart using same SecureCredentialStore.
      final container2 = ProviderContainer(
        overrides: [
          secureCredentialStoreProvider.overrideWithValue(sharedStore),
          pinKdfConfigProvider.overrideWithValue(PinKdfConfig.fastTest),
        ],
      );
      addTearDown(container2.dispose);
      final auth2 = container2.read(operatorAuthProvider.notifier);
      await auth2.initialize();

      expect(container2.read(operatorAuthProvider).isPinConfigured, isTrue);
      expect(container2.read(operatorAuthProvider).isAuthenticated, isFalse);

      // Incorrect PIN attempts trigger temporary lockout after 5 tries.
      for (var i = 0; i < 5; i++) {
        expect(await auth2.verifyAndUnlock('0000'), isFalse);
      }
      expect(container2.read(operatorAuthProvider).isLockedOut, isTrue);
      expect(await auth2.verifyAndUnlock('4589'), isFalse);

      // A fresh application container must not bypass a persisted lockout.
      final container3 = ProviderContainer(
        overrides: [
          secureCredentialStoreProvider.overrideWithValue(sharedStore),
          pinKdfConfigProvider.overrideWithValue(PinKdfConfig.fastTest),
        ],
      );
      addTearDown(container3.dispose);
      final auth3 = container3.read(operatorAuthProvider.notifier);
      await auth3.initialize();
      expect(container3.read(operatorAuthProvider).isLockedOut, isTrue);
      expect(await auth3.verifyAndUnlock('4589'), isFalse);

      // Simulate the lockout expiring without waiting for the full duration.
      await sharedStore.writePinFailureState(
        failedAttempts: 0,
        lockedUntilUtc: DateTime.now().toUtc().subtract(
          const Duration(seconds: 1),
        ),
      );
      final container4 = ProviderContainer(
        overrides: [
          secureCredentialStoreProvider.overrideWithValue(sharedStore),
          pinKdfConfigProvider.overrideWithValue(PinKdfConfig.fastTest),
        ],
      );
      addTearDown(container4.dispose);
      final auth4 = container4.read(operatorAuthProvider.notifier);
      await auth4.initialize();
      expect(container4.read(operatorAuthProvider).isLockedOut, isFalse);
      expect(await auth4.verifyAndUnlock('4589'), isTrue);

      expect(
        await auth4.changePin(
          currentPin: '9999',
          newPin: '7788',
          confirmNewPin: '7788',
        ),
        isFalse,
      );
      expect(
        await auth4.changePin(
          currentPin: '4589',
          newPin: '7788',
          confirmNewPin: '7788',
        ),
        isTrue,
      );

      auth4.lockOperatorMode();
      expect(await auth4.verifyAndUnlock('4589'), isFalse);
      expect(await auth4.verifyAndUnlock('7788'), isTrue);
    });
  });
}
