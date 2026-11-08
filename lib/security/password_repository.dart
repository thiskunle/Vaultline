import 'dart:convert';

import '../models/password_item.dart';
import 'secure_store.dart';
import 'vault_crypto.dart';

/// The password vault: one AES-256-GCM sealed JSON list under the vault key.
/// Nothing about the items (not even titles) is stored in the clear.
class PasswordRepository {
  PasswordRepository(this.store);

  final SecureStore store;
  static const _key = 'vaultline.passwords.v1';

  Future<List<PasswordItem>> load(List<int> vaultKey) async {
    final sealed = await store.read(_key);
    if (sealed == null) return [];
    final plain = await VaultCipher.decrypt(vaultKey, sealed);
    final list = jsonDecode(utf8.decode(plain)) as List;
    return [for (final m in list) PasswordItem.fromJson(Map<String, dynamic>.from(m as Map))];
  }

  Future<void> save(List<int> vaultKey, List<PasswordItem> items) async {
    final plain = utf8.encode(jsonEncode([for (final i in items) i.toJson()]));
    await store.write(_key, await VaultCipher.encrypt(vaultKey, plain));
  }
}
