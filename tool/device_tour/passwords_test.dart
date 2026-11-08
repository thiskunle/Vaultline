// Device tour of the password vault: real PIN hashing, real AES-GCM
// encryption, real secure-storage-shaped flow (in-memory store so each run
// is fresh). Adds logins through the UI, then locks and re-opens the vault
// to show the passwords decrypt again.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:vaultline/app.dart';
import 'package:vaultline/providers/vault_providers.dart';
import 'package:vaultline/security/lock_service.dart';
import 'package:vaultline/security/secure_store.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  var converted = false;

  Future<void> wait(WidgetTester tester, Duration d) async {
    final end = DateTime.now().add(d);
    while (DateTime.now().isBefore(end)) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  Future<void> shot(WidgetTester tester, String name) async {
    if (Platform.isAndroid && !converted) {
      converted = true;
      await binding.convertFlutterSurfaceToImage();
      await tester.pump();
    }
    await binding.takeScreenshot(name);
  }

  Future<void> unlock(WidgetTester tester) async {
    for (final d in '482913'.split('')) {
      await tester.tap(find.byKey(Key('key-$d')));
      await wait(tester, const Duration(milliseconds: 90));
    }
    // Unlock time varies (PIN check + vault key, then the door): wait for
    // the vault to actually open rather than a fixed delay.
    for (var i = 0; i < 150 && find.text('Authenticator').evaluate().isEmpty; i++) {
      await wait(tester, const Duration(milliseconds: 100));
    }
    await wait(tester, const Duration(milliseconds: 500));
  }

  Future<void> add(WidgetTester tester, String title, String user, {bool shotIt = false}) async {
    final first = find.byKey(const Key('add-first-password'));
    await tester.tap(first.evaluate().isNotEmpty ? first : find.byKey(const Key('add-password')));
    await wait(tester, const Duration(milliseconds: 800));
    await tester.enterText(find.byKey(const Key('pw-title')), title);
    await tester.enterText(find.byKey(const Key('pw-username')), user);
    FocusManager.instance.primaryFocus?.unfocus();
    await wait(tester, const Duration(milliseconds: 500));
    await tester.tap(find.byKey(const Key('open-generator')));
    await wait(tester, const Duration(milliseconds: 1000));
    if (shotIt) await shot(tester, '31_generator');
    await tester.tap(find.byKey(const Key('use-password')));
    await wait(tester, const Duration(milliseconds: 800));
    if (shotIt) await shot(tester, '32_editor');
    await tester.ensureVisible(find.byKey(const Key('save-password')));
    await wait(tester, const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const Key('save-password')));
    await wait(tester, const Duration(milliseconds: 1000));
  }

  testWidgets('password vault tour', (tester) async {
    final store = MemorySecureStore();
    await LockService(store: store).setPin('482913');
    Widget app() =>
        ProviderScope(overrides: [secureStoreProvider.overrideWithValue(store)], child: const VaultlineApp());
    await tester.pumpWidget(app());
    await wait(tester, const Duration(seconds: 1));
    await unlock(tester);

    await tester.tap(find.byKey(const Key('tab-passwords')));
    await wait(tester, const Duration(milliseconds: 800));
    await shot(tester, '30_passwords_empty');

    await add(tester, 'Bank of Example', 'ada@example.com', shotIt: true);
    await add(tester, 'Email', 'ada.lovelace@mail.example');
    await add(tester, 'Wi-Fi (home)', 'Lovelace-5G');
    await wait(tester, const Duration(milliseconds: 1500));
    expect(find.text('Bank of Example'), findsOneWidget);
    await shot(tester, '33_passwords_list');

    final raw = store.values['vaultline.passwords.v1']!;
    // ignore: avoid_print
    print('STORED_ENCRYPTED ${raw.contains('aes-256-gcm') && !raw.contains('Bank of Example')}');

    // Lock, then a fresh app process-equivalent: re-open with the PIN.
    await tester.tap(find.byKey(const Key('lock-button')));
    await wait(tester, const Duration(seconds: 1));
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(app());
    await wait(tester, const Duration(seconds: 1));
    await unlock(tester);
    await tester.tap(find.byKey(const Key('tab-passwords')));
    await wait(tester, const Duration(milliseconds: 800));
    expect(find.text('Wi-Fi (home)'), findsOneWidget);
    // ignore: avoid_print
    print('DECRYPTED_AFTER_RELOCK OK');
  });
}
