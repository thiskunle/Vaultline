import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:vaultline/providers/vault_providers.dart';
import 'package:vaultline/security/biometrics.dart';
import 'package:vaultline/security/breach_checker.dart';
import 'package:vaultline/security/password_generator.dart';
import 'package:vaultline/security/secure_store.dart';

import '../helpers.dart';

void main() {
  late List<String> clipboard;

  setUp(() => clipboard = []);

  Future<MemorySecureStore> openVault(
    WidgetTester tester, {
    MemorySecureStore? store,
    Biometrics? bio,
    List<Override> overrides = const [],
  }) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') clipboard.add((call.arguments as Map)['text'] as String);
        return null;
      },
    );
    final s = store ?? await storeWithPin('482913');
    await launch(tester, s, biometrics: bio, overrides: overrides);
    await settle(tester);
    if (find.text('Enter your PIN').evaluate().isNotEmpty && find.text('Authenticator').evaluate().isEmpty) {
      await typePin(tester, '482913');
      await settle(tester, steps: 30);
    }
    await tester.tap(find.byKey(const Key('tab-passwords')));
    await settle(tester);
    return s;
  }

  Future<void> addPassword(WidgetTester tester, {required String title, String user = 'ada', String? password}) async {
    final first = find.byKey(const Key('add-first-password'));
    await tester.tap(first.evaluate().isNotEmpty ? first : find.byKey(const Key('add-password')));
    await settle(tester);
    await tester.enterText(find.byKey(const Key('pw-title')), title);
    await tester.enterText(find.byKey(const Key('pw-username')), user);
    if (password != null) {
      await tester.enterText(find.byKey(const Key('pw-password')), password);
    } else {
      await tester.tap(find.byKey(const Key('open-generator')));
      await settle(tester);
      await tester.tap(find.byKey(const Key('use-password')));
      await settle(tester);
    }
    await tester.ensureVisible(find.byKey(const Key('save-password')));
    await settle(tester, steps: 3);
    await tester.tap(find.byKey(const Key('save-password')));
    await settle(tester);
  }

  testWidgets('add with the generator; nothing readable is stored', (tester) async {
    final store = await openVault(tester);
    expect(find.text('No passwords yet'), findsOneWidget);

    await addPassword(tester, title: 'Bank of Example', user: 'ada@example.com');
    expect(find.text('Bank of Example saved'), findsOneWidget);
    expect(find.text('Bank of Example'), findsOneWidget);
    expect(find.text('ada@example.com'), findsOneWidget);

    final raw = store.values['vaultline.passwords.v1']!;
    expect(raw, contains('aes-256-gcm'));
    expect(raw, isNot(contains('Bank of Example')));
    expect(raw, isNot(contains('ada@example.com')));
  });

  testWidgets('strength meter flags predictable passwords; validation', (tester) async {
    await openVault(tester);
    await tester.tap(find.byKey(const Key('add-first-password')));
    await settle(tester);
    await tester.enterText(find.byKey(const Key('pw-password')), 'password1234');
    await settle(tester, steps: 3);
    expect(find.text('Weak'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('pw-password')), PasswordGenerator.generate(const GeneratorOptions()));
    await settle(tester, steps: 3);
    expect(find.text('Very strong'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('pw-password')), '');
    await tester.ensureVisible(find.byKey(const Key('save-password')));
    await tester.tap(find.byKey(const Key('save-password')));
    await settle(tester, steps: 3);
    expect(find.text('Give this login a name'), findsOneWidget);
    expect(find.text('Enter or generate a password'), findsOneWidget);
  });

  testWidgets('search, copy, edit and delete', (tester) async {
    await openVault(tester);
    await addPassword(tester, title: 'Bank', password: 'kq7mzt2w-Bank!');
    await addPassword(tester, title: 'Email', user: 'ada@mail.example', password: 'Zx8!pp-mail-77');

    await tester.enterText(find.byKey(const Key('password-search')), 'mail');
    await settle(tester, steps: 3);
    expect(find.text('Email'), findsOneWidget);
    expect(find.text('Bank'), findsNothing);
    await tester.enterText(find.byKey(const Key('password-search')), '');
    await settle(tester, steps: 3);

    await tester.tap(find.byTooltip('Copy Bank password'));
    await settle(tester, steps: 3);
    expect(clipboard.last, 'kq7mzt2w-Bank!');

    // Edit: rename Bank.
    await tester.tap(find.text('Bank'));
    await settle(tester);
    expect(find.text('Edit password'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('pw-title')), 'Bank (joint)');
    await tester.ensureVisible(find.byKey(const Key('save-password')));
    await tester.tap(find.byKey(const Key('save-password')));
    await settle(tester);
    expect(find.text('Bank (joint)'), findsOneWidget);

    // Delete it, confirming.
    await tester.tap(find.text('Bank (joint)'));
    await settle(tester);
    await tester.tap(find.byKey(const Key('delete-password')));
    await settle(tester, steps: 5);
    await tester.tap(find.byKey(const Key('confirm-delete-password')));
    await settle(tester);
    expect(find.text('Bank (joint)'), findsNothing);
    expect(find.text('Email'), findsOneWidget);
  });

  testWidgets('lock forgets the key; unlocking with the PIN decrypts again', (tester) async {
    final store = await openVault(tester);
    await addPassword(tester, title: 'Bank', password: 'kq7mzt2w-Bank!');
    await tester.tap(find.byKey(const Key('lock-button')));
    await settle(tester);
    expect(find.text('Bank'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await openVault(tester, store: store);
    expect(find.text('Bank'), findsOneWidget);
  });

  testWidgets('biometric unlock uses the keystore copy; without one it asks for the PIN once', (tester) async {
    // Vault from before the password vault: biometrics on, no key copy yet.
    final store = await storeWithPin('482913');
    await store.write('vaultline.biometric.v1', 'on');
    final bio = FakeBiometrics(kind: BiometricKind.face);
    await launch(tester, store, biometrics: bio);
    await settle(tester, steps: 10);
    expect(find.text('Enter your PIN once to finish setting up biometric unlock.'), findsOneWidget);
    expect(find.text('Authenticator'), findsNothing);

    await typePin(tester, '482913');
    await settle(tester, steps: 30);
    expect(store.values['vaultline.vaultkey.bio.v1'], isNotNull, reason: 'copy created after PIN unlock');

    // Next time, Face ID alone opens the vault and the passwords.
    await tester.tap(find.byKey(const Key('tab-passwords')));
    await settle(tester);
    await addPassword(tester, title: 'Bank', password: 'kq7mzt2w-Bank!');
    await tester.tap(find.byKey(const Key('lock-button')));
    await settle(tester, steps: 30);
    expect(find.text('Authenticator'), findsOneWidget, reason: 'unlocked by Face ID alone');
    expect(bio.prompts, 2);
    await tester.tap(find.byKey(const Key('tab-passwords')));
    await settle(tester);
    expect(find.text('Bank'), findsOneWidget, reason: 'decrypted with the keystore copy');
  });

  testWidgets('breach check: found, not found, offline; editing clears the result', (tester) async {
    final checker = FakeBreachChecker({'password1234': 2512})..offlineFor.add('offline-test-pw');
    await openVault(tester, overrides: [breachCheckerProvider.overrideWithValue(checker)]);
    await tester.tap(find.byKey(const Key('add-first-password')));
    await settle(tester);

    Future<String> check(String pw) async {
      await tester.enterText(find.byKey(const Key('pw-password')), pw);
      await settle(tester, steps: 2);
      await tester.tap(find.byKey(const Key('check-breaches')));
      await settle(tester, steps: 3);
      return tester.widget<Text>(find.byKey(const Key('breach-result'))).data!;
    }

    expect(await check('password1234'), 'Found in 2512 known data breaches. Use a different password.');
    expect(await check('kq7mzt2w-unique!'), 'Not found in known data breaches.');
    expect(await check('offline-test-pw'), contains('Couldn’t reach the breach service'));
    expect(checker.checked, ['password1234', 'kq7mzt2w-unique!', 'offline-test-pw']);

    // Typing a new password clears the old result.
    await tester.enterText(find.byKey(const Key('pw-password')), 'something-else');
    await settle(tester, steps: 2);
    expect(find.byKey(const Key('breach-result')), findsNothing);
  });
}

class FakeBreachChecker implements BreachChecker {
  FakeBreachChecker(this.counts);
  final Map<String, int> counts;
  final offlineFor = <String>{};
  final checked = <String>[];

  @override
  Future<int> timesSeen(String password) async {
    checked.add(password);
    if (offlineFor.contains(password)) {
      throw const BreachCheckException('Couldn’t reach the breach service. Check your connection and try again.');
    }
    return counts[password] ?? 0;
  }
}
