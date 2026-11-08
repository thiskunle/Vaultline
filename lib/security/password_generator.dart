import 'dart:math';

/// Options for generated passwords.
class GeneratorOptions {
  const GeneratorOptions({
    this.length = 20,
    this.upper = true,
    this.lower = true,
    this.digits = true,
    this.symbols = true,
  });

  final int length;
  final bool upper;
  final bool lower;
  final bool digits;
  final bool symbols;

  static const minLength = 8;
  static const maxLength = 64;

  GeneratorOptions copyWith({int? length, bool? upper, bool? lower, bool? digits, bool? symbols}) => GeneratorOptions(
    length: length ?? this.length,
    upper: upper ?? this.upper,
    lower: lower ?? this.lower,
    digits: digits ?? this.digits,
    symbols: symbols ?? this.symbols,
  );
}

enum Strength {
  weak('Weak'),
  fair('Fair'),
  strong('Strong'),
  veryStrong('Very strong');

  const Strength(this.label);
  final String label;
}

/// Random passwords from the platform's secure random source.
abstract final class PasswordGenerator {
  // Look-alikes (0/O, 1/l/I) are left out so passwords are easy to read.
  static const upperSet = 'ABCDEFGHJKLMNPQRSTUVWXYZ';
  static const lowerSet = 'abcdefghijkmnopqrstuvwxyz';
  static const digitSet = '23456789';
  static const symbolSet = r'!@#$%^&*-_=+?';

  static List<String> _sets(GeneratorOptions o) => [
    if (o.upper) upperSet,
    if (o.lower) lowerSet,
    if (o.digits) digitSet,
    if (o.symbols) symbolSet,
  ];

  /// Guarantees at least one character from every chosen set. Falls back to
  /// lowercase if every set is turned off.
  static String generate(GeneratorOptions o, {Random? random}) {
    final r = random ?? Random.secure();
    final sets = _sets(o).isEmpty ? [lowerSet] : _sets(o);
    final length = o.length.clamp(GeneratorOptions.minLength, GeneratorOptions.maxLength);
    final pool = sets.join();
    final chars = [
      for (final s in sets) s[r.nextInt(s.length)],
      for (var i = sets.length; i < length; i++) pool[r.nextInt(pool.length)],
    ]..shuffle(r);
    return chars.join();
  }

  /// Entropy estimate in bits, from the character classes actually used.
  static double entropyBits(String password) {
    if (password.isEmpty) return 0;
    var pool = 0;
    if (password.contains(RegExp('[A-Z]'))) pool += 26;
    if (password.contains(RegExp('[a-z]'))) pool += 26;
    if (password.contains(RegExp('[0-9]'))) pool += 10;
    if (password.contains(RegExp(r'[^A-Za-z0-9]'))) pool += 33;
    return password.length * log(pool) / ln2;
  }

  // Fragments that make a password easy to guess, whatever its length.
  static const _common = [
    'password',
    'passw0rd',
    'qwerty',
    'asdf',
    'zxcv',
    'letmein',
    'welcome',
    'admin',
    'login',
    'iloveyou',
    'monkey',
    'dragon',
    'football',
    'baseball',
    'master',
    'shadow',
    'sunshine',
    'princess',
    '123456',
    '654321',
    '111111',
    '000000',
    'abc123',
    'abcdef',
  ];

  /// True for passwords built on common words, keyboard runs, sequences
  /// (abcd, 1234) or repeats (aaaa) — raw entropy badly overrates these.
  static bool isPredictable(String password) {
    final p = password.toLowerCase();
    if (_common.any(p.contains)) return true;
    if (RegExp(r'(.)\1{3,}').hasMatch(p)) return true;
    var run = 1;
    for (var i = 1; i < p.length; i++) {
      final step = p.codeUnitAt(i) - p.codeUnitAt(i - 1);
      if (step != 1 && step != -1) {
        run = 1;
      } else {
        // Continue a run going the same way, or start a new pair.
        run = i >= 2 && p.codeUnitAt(i - 1) - p.codeUnitAt(i - 2) == step ? run + 1 : 2;
      }
      if (run >= 4) return true;
    }
    return false;
  }

  static Strength strength(String password) {
    if (isPredictable(password)) return Strength.weak;
    final bits = entropyBits(password);
    if (bits < 40) return Strength.weak;
    if (bits < 60) return Strength.fair;
    if (bits < 90) return Strength.strong;
    return Strength.veryStrong;
  }
}
