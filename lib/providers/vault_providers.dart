import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/otp_account.dart';
import '../models/password_item.dart';
import '../security/accounts_repository.dart';
import '../security/biometrics.dart';
import '../security/breach_checker.dart';
import '../security/lock_service.dart';
import '../security/password_repository.dart';
import '../security/pin_hasher.dart';
import '../security/qr_sources.dart';
import '../security/secure_store.dart';
import '../security/vault_crypto.dart';

final secureStoreProvider = Provider<SecureStore>((ref) => const PlatformSecureStore());
final biometricsProvider = Provider<Biometrics>((ref) => PlatformBiometrics());
final pinHasherProvider = Provider<PinHasher>((ref) => const PinHasher());

final lockServiceProvider = Provider<LockService>(
  (ref) => LockService(store: ref.watch(secureStoreProvider), hasher: ref.watch(pinHasherProvider)),
);

/// What biometric the device offers right now (none if not enrolled).
final biometricKindProvider = FutureProvider<BiometricKind>((ref) => ref.watch(biometricsProvider).available());

enum VaultStatus { needsSetup, locked, unlocked }

/// Single source of truth for whether the vault is open. Navigation follows
/// it, so there is no route into the vault that skips the lock.
class VaultController extends AsyncNotifier<VaultStatus> {
  @override
  Future<VaultStatus> build() async =>
      await ref.read(lockServiceProvider).hasPin() ? VaultStatus.locked : VaultStatus.needsSetup;

  /// Called by the lock/setup screens once the door has finished opening.
  void markUnlocked() => state = const AsyncData(VaultStatus.unlocked);

  /// Locks the vault and forgets the vault key.
  void lock() {
    ref.read(sessionKeyProvider.notifier).clear();
    state = const AsyncData(VaultStatus.locked);
  }
}

final vaultControllerProvider = AsyncNotifierProvider<VaultController, VaultStatus>(VaultController.new);

/// Whether the user turned on biometric unlock.
class BiometricEnabled extends AsyncNotifier<bool> {
  @override
  Future<bool> build() => ref.read(lockServiceProvider).biometricEnabled();

  Future<void> set(bool on) async {
    await ref.read(lockServiceProvider).setBiometricEnabled(on);
    state = AsyncData(on);
  }
}

final biometricEnabledProvider = AsyncNotifierProvider<BiometricEnabled, bool>(BiometricEnabled.new);

/// Current time; overridden in tests to make codes deterministic.
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

final accountsRepositoryProvider = Provider((ref) => AccountsRepository(ref.watch(secureStoreProvider)));

/// The authenticator accounts, oldest first.
class AccountsController extends AsyncNotifier<List<OtpAccount>> {
  @override
  Future<List<OtpAccount>> build() => ref.read(accountsRepositoryProvider).load();

  /// Adds an account. Returns false if the same secret is already saved.
  Future<bool> add(OtpAccount account) async {
    final current = await future;
    if (current.any((a) => a.secret == account.secret)) return false;
    final updated = [...current, account];
    await ref.read(accountsRepositoryProvider).save(updated);
    state = AsyncData(updated);
    return true;
  }

  Future<void> remove(String id) async {
    final updated = [...await future]..removeWhere((a) => a.id == id);
    await ref.read(accountsRepositoryProvider).save(updated);
    state = AsyncData(updated);
  }

  static String newId() {
    final r = Random.secure();
    return List.generate(12, (_) => r.nextInt(16).toRadixString(16)).join();
  }
}

/// No automatic retry: unreadable account data won't fix itself, and the UI
/// must show the error (without touching the data) rather than spin.
final accountsProvider = AsyncNotifierProvider<AccountsController, List<OtpAccount>>(
  AccountsController.new,
  retry: (_, _) => null,
);

/// Photo-library picker and on-device QR reader (overridden in tests).
final imagePickerProvider = Provider<ImageSourcePicker>((ref) => PlatformImagePicker());
final qrImageReaderProvider = Provider<QrImageReader>((ref) => PlatformQrImageReader());

/// Live camera view for scanning (overridden in tests, where there is no
/// camera).
final qrCameraProvider = Provider<QrCameraBuilder>((ref) => platformQrCamera);

final vaultKeyServiceProvider = Provider<VaultKeyService>(
  (ref) => VaultKeyService(store: ref.watch(secureStoreProvider), hasher: ref.watch(pinHasherProvider)),
);

/// The vault key while the vault is open; null when locked. Held in memory
/// only.
class SessionKey extends Notifier<Uint8List?> {
  @override
  Uint8List? build() => null;

  void set(Uint8List key) => state = key;
  void clear() => state = null;
}

final sessionKeyProvider = NotifierProvider<SessionKey, Uint8List?>(SessionKey.new);

final passwordRepositoryProvider = Provider((ref) => PasswordRepository(ref.watch(secureStoreProvider)));

/// Decrypted passwords, sorted by title. Empty while locked.
class PasswordsController extends AsyncNotifier<List<PasswordItem>> {
  @override
  Future<List<PasswordItem>> build() async {
    final key = ref.watch(sessionKeyProvider);
    if (key == null) return const [];
    return _sorted(await ref.read(passwordRepositoryProvider).load(key));
  }

  Future<void> upsert(PasswordItem item) async {
    final key = ref.read(sessionKeyProvider);
    if (key == null) throw StateError('Vault is locked');
    final updated = _sorted([...(await future).where((i) => i.id != item.id), item]);
    await ref.read(passwordRepositoryProvider).save(key, updated);
    state = AsyncData(updated);
  }

  Future<void> remove(String id) async {
    final key = ref.read(sessionKeyProvider);
    if (key == null) throw StateError('Vault is locked');
    final updated = [...await future]..removeWhere((i) => i.id == id);
    await ref.read(passwordRepositoryProvider).save(key, updated);
    state = AsyncData(updated);
  }

  static List<PasswordItem> _sorted(List<PasswordItem> items) =>
      [...items]..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
}

/// No automatic retry: data that won't decrypt must be reported, not looped.
final passwordsProvider = AsyncNotifierProvider<PasswordsController, List<PasswordItem>>(
  PasswordsController.new,
  retry: (_, _) => null,
);

/// Have I Been Pwned range-API checker (overridden in tests).
final breachCheckerProvider = Provider<BreachChecker>((ref) => BreachChecker());
