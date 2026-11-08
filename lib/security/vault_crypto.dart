import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import 'pin_hasher.dart';
import 'secure_store.dart';

/// Thrown when encrypted data fails authentication (wrong key or tampered).
class VaultDecryptException implements Exception {
  const VaultDecryptException();
  @override
  String toString() => 'The vault data could not be decrypted.';
}

/// AES-256-GCM helpers. Every encryption uses a fresh random 96-bit nonce;
/// the 128-bit tag makes any tampering detectable.
abstract final class VaultCipher {
  static final _aes = AesGcm.with256bits();

  static Future<String> encrypt(List<int> key, List<int> plaintext) async {
    final box = await _aes.encrypt(plaintext, secretKey: SecretKeyData(key), nonce: _aes.newNonce());
    return jsonEncode({
      'v': 1,
      'alg': 'aes-256-gcm',
      'nonce': base64Encode(box.nonce),
      'ct': base64Encode(box.cipherText),
      'mac': base64Encode(box.mac.bytes),
    });
  }

  static Future<Uint8List> decrypt(List<int> key, String sealed) async {
    try {
      final m = jsonDecode(sealed) as Map<String, dynamic>;
      if (m['v'] != 1 || m['alg'] != 'aes-256-gcm') throw const VaultDecryptException();
      final box = SecretBox(
        base64Decode(m['ct'] as String),
        nonce: base64Decode(m['nonce'] as String),
        mac: Mac(base64Decode(m['mac'] as String)),
      );
      return Uint8List.fromList(await _aes.decrypt(box, secretKey: SecretKeyData(key)));
    } on SecretBoxAuthenticationError {
      throw const VaultDecryptException();
    } on FormatException {
      throw const VaultDecryptException();
    } on TypeError {
      throw const VaultDecryptException();
    }
  }
}

/// Manages the vault key: a random 256-bit key that encrypts the password
/// vault. It is stored only wrapped (AES-256-GCM) by a key derived from the
/// PIN with PBKDF2 (separate salt from the PIN verifier). With biometric
/// unlock on, a copy is also kept in the platform keystore.
class VaultKeyService {
  VaultKeyService({required this.store, this.hasher = const PinHasher()});

  final SecureStore store;
  final PinHasher hasher;

  static const _pinWrapKey = 'vaultline.vaultkey.pin.v1';
  static const _bioCopyKey = 'vaultline.vaultkey.bio.v1';

  /// Unwraps the vault key with [pin], creating it on first use.
  Future<Uint8List> unlockWithPin(String pin) async {
    final raw = await store.read(_pinWrapKey);
    if (raw == null) {
      final key = PinHasher.randomBytes(32);
      await _wrapForPin(pin, key);
      return key;
    }
    final m = jsonDecode(raw) as Map<String, dynamic>;
    final kek = await hasher.deriveKey(pin, base64Decode(m['salt'] as String));
    return VaultCipher.decrypt(kek, m['sealed'] as String);
  }

  Future<void> _wrapForPin(String pin, Uint8List key) async {
    final salt = PinHasher.randomBytes(16);
    final kek = await hasher.deriveKey(pin, salt);
    await store.write(
      _pinWrapKey,
      jsonEncode({
        'v': 1,
        'kdf': 'pbkdf2-hmac-sha256',
        'salt': base64Encode(salt),
        'sealed': await VaultCipher.encrypt(kek, key),
      }),
    );
  }

  /// The keystore copy used for biometric unlock, if there is one.
  Future<Uint8List?> unlockWithBiometrics() async {
    final raw = await store.read(_bioCopyKey);
    return raw == null ? null : base64Decode(raw);
  }

  Future<void> setBiometricCopy(Uint8List? key) =>
      key == null ? store.delete(_bioCopyKey) : store.write(_bioCopyKey, base64Encode(key));
}
