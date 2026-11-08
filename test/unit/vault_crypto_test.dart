import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vaultline/models/password_item.dart';
import 'package:vaultline/security/password_generator.dart';
import 'package:vaultline/security/password_repository.dart';
import 'package:vaultline/security/pin_hasher.dart';
import 'package:vaultline/security/secure_store.dart';
import 'package:vaultline/security/vault_crypto.dart';

String hex(List<int> b) => b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
List<int> unhex(String s) => [for (var i = 0; i < s.length; i += 2) int.parse(s.substring(i, i + 2), radix: 16)];

void main() {
  const fastHasher = PinHasher(iterations: 1000, inBackground: false);

  test('AES-256-GCM matches the GCM spec test case 14', () async {
    final box = await AesGcm.with256bits().encrypt(
      List.filled(16, 0),
      secretKey: SecretKeyData(List.filled(32, 0)),
      nonce: List.filled(12, 0),
    );
    expect(hex(box.cipherText), 'cea7403d4d606b6e074ec5d3baf39d18');
    expect(hex(box.mac.bytes), 'd0d1c8a799996bf0265b98b5d48ab919');
  });

  group('VaultCipher', () {
    final key = List.generate(32, (i) => i);

    test('round trip, with a fresh nonce every time', () async {
      final a = await VaultCipher.encrypt(key, utf8.encode('hello vault'));
      final b = await VaultCipher.encrypt(key, utf8.encode('hello vault'));
      expect(a, isNot(b), reason: 'same plaintext must not give the same ciphertext');
      expect(utf8.decode(await VaultCipher.decrypt(key, a)), 'hello vault');
    });

    test('wrong key and tampering are rejected', () async {
      final sealed = await VaultCipher.encrypt(key, utf8.encode('secret'));
      final otherKey = List.generate(32, (i) => 255 - i);
      expect(VaultCipher.decrypt(otherKey, sealed), throwsA(isA<VaultDecryptException>()));

      final m = jsonDecode(sealed) as Map<String, dynamic>;
      final ct = base64Decode(m['ct'] as String)..[0] ^= 1;
      m['ct'] = base64Encode(ct);
      expect(VaultCipher.decrypt(key, jsonEncode(m)), throwsA(isA<VaultDecryptException>()));
      expect(VaultCipher.decrypt(key, 'garbage'), throwsA(isA<VaultDecryptException>()));
    });
  });

  group('VaultKeyService', () {
    test('creates the key on first unlock and returns the same key after', () async {
      final store = MemorySecureStore();
      final service = VaultKeyService(store: store, hasher: fastHasher);
      final first = await service.unlockWithPin('482913');
      expect(first, hasLength(32));
      final again = await VaultKeyService(store: store, hasher: fastHasher).unlockWithPin('482913');
      expect(again, first);
    });

    test('the stored wrap never contains the key; a wrong PIN can’t unwrap it', () async {
      final store = MemorySecureStore();
      final key = await VaultKeyService(store: store, hasher: fastHasher).unlockWithPin('482913');
      final stored = store.values.values.join();
      expect(stored, isNot(contains(base64Encode(key))));
      expect(stored, isNot(contains(hex(key))));
      expect(
        VaultKeyService(store: store, hasher: fastHasher).unlockWithPin('000001'),
        throwsA(isA<VaultDecryptException>()),
      );
    });

    test('biometric copy can be set and removed', () async {
      final service = VaultKeyService(store: MemorySecureStore(), hasher: fastHasher);
      expect(await service.unlockWithBiometrics(), isNull);
      final key = await service.unlockWithPin('482913');
      await service.setBiometricCopy(key);
      expect(await service.unlockWithBiometrics(), key);
      await service.setBiometricCopy(null);
      expect(await service.unlockWithBiometrics(), isNull);
    });
  });

  group('PasswordRepository', () {
    test('items are encrypted at rest and come back intact', () async {
      final store = MemorySecureStore();
      final key = List.generate(32, (i) => i * 3 % 256);
      final repo = PasswordRepository(store);
      final item = PasswordItem(
        id: 'p1',
        title: 'Bank of Example',
        username: 'ada',
        password: 'correct horse battery staple',
        website: 'https://bank.example',
        notes: 'security question: blue',
        updatedAt: DateTime.utc(2026, 11, 8),
      );
      await repo.save(key, [item]);
      final raw = store.values.values.join();
      for (final plain in ['Bank of Example', 'correct horse', 'bank.example', 'blue']) {
        expect(raw, isNot(contains(plain)), reason: '"$plain" must not be stored in the clear');
      }
      final back = await repo.load(key);
      expect(back.single.toJson(), item.toJson());
      expect(repo.load(List.filled(32, 7)), throwsA(isA<VaultDecryptException>()));
    });
  });

  test('predictable passwords are rated weak however long they are', () {
    for (final p in [
      'password1234',
      'Password2026!',
      'qwertyuiop12',
      'aaaa9999bbbb',
      'zyxw7531',
      'Summer1234567',
      'iloveyou!!',
    ]) {
      expect(PasswordGenerator.strength(p), Strength.weak, reason: p);
    }
    expect(PasswordGenerator.isPredictable('kq7mzt2w'), isFalse);
    // A direction change starts a new run rather than resetting it.
    expect(PasswordGenerator.isPredictable('xbabcdx'), isTrue);
    expect(PasswordGenerator.isPredictable('xabcx9'), isFalse, reason: 'three in a row is allowed');
  });

  group('PasswordGenerator', () {
    test('length and character sets are respected', () {
      for (var i = 0; i < 200; i++) {
        final p = PasswordGenerator.generate(const GeneratorOptions(length: 16));
        expect(p, hasLength(16));
        expect(p, matches(RegExp('[A-Z]')));
        expect(p, matches(RegExp('[a-z]')));
        expect(p, matches(RegExp('[2-9]')));
        expect(p, matches(RegExp(r'[!@#$%^&*\-_=+?]')));
        expect(p, isNot(matches(RegExp('[0O1lI]'))), reason: 'look-alikes are excluded');
      }
    });

    test('turned-off sets never appear; length is clamped', () {
      final digitsOnly = PasswordGenerator.generate(
        const GeneratorOptions(length: 12, upper: false, lower: false, symbols: false),
      );
      expect(digitsOnly, matches(RegExp(r'^[2-9]{12}$')));
      expect(PasswordGenerator.generate(const GeneratorOptions(length: 3)), hasLength(GeneratorOptions.minLength));
      expect(PasswordGenerator.generate(const GeneratorOptions(length: 500)), hasLength(GeneratorOptions.maxLength));
      final none = PasswordGenerator.generate(
        const GeneratorOptions(upper: false, lower: false, digits: false, symbols: false),
      );
      expect(none, matches(RegExp(r'^[a-z]+$')));
    });

    test('passwords differ; strength reflects entropy', () {
      final seen = {for (var i = 0; i < 50; i++) PasswordGenerator.generate(const GeneratorOptions())};
      expect(seen, hasLength(50));
      expect(PasswordGenerator.strength('abc123'), Strength.weak);
      expect(PasswordGenerator.strength('kq7mzt2w'), Strength.fair);
      expect(PasswordGenerator.strength('Tr0ub4dor&3x'), Strength.strong);
      expect(
        PasswordGenerator.strength(PasswordGenerator.generate(const GeneratorOptions(length: 20))),
        Strength.veryStrong,
      );
      // Seeded random gives a stable result (sanity check of determinism).
      expect(
        PasswordGenerator.generate(const GeneratorOptions(), random: Random(1)),
        PasswordGenerator.generate(const GeneratorOptions(), random: Random(1)),
      );
    });
  });
}
