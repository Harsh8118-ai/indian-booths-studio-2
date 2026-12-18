import 'package:flutter_test/flutter_test.dart';
import 'package:indian_booths_studio/core/security/pin_hasher.dart';

void main() {
  group('PinHasher (Argon2id)', () {
    test('validates 4 to 6 digit numeric PINs only', () {
      expect(PinHasher.isValidPinFormat('1234'), isTrue);
      expect(PinHasher.isValidPinFormat('123456'), isTrue);
      expect(PinHasher.isValidPinFormat('123'), isFalse);
      expect(PinHasher.isValidPinFormat('1234567'), isFalse);
      expect(PinHasher.isValidPinFormat('12a4'), isFalse);
    });

    test('derives salted Argon2id hash and verifies matching PIN', () async {
      final recordA = await PinHasher.hashPin(
        '2580',
        config: PinKdfConfig.fastTest,
      );
      final recordB = await PinHasher.hashPin(
        '2580',
        config: PinKdfConfig.fastTest,
      );

      // Unique random salt produces distinct encoded records for identical PINs.
      expect(recordA, isNot(equals(recordB)));
      expect(recordA.startsWith(r'v2$argon2id$'), isTrue);

      expect(
        await PinHasher.verifyPin(candidatePin: '2580', encodedRecord: recordA),
        isTrue,
      );
      expect(
        await PinHasher.verifyPin(candidatePin: '0000', encodedRecord: recordA),
        isFalse,
      );
      expect(
        await PinHasher.verifyPin(
          candidatePin: '2580',
          encodedRecord: '${recordA}tamper',
        ),
        isFalse,
      );
    });
  });
}
