import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../security/password_generator.dart';
import '../theme/app_theme.dart';
import '../widgets/strength_meter.dart';

/// Bottom sheet that generates a password; returns it if the person taps
/// "Use password".
Future<String?> showPasswordGenerator(BuildContext context) => showModalBottomSheet<String>(
  context: context,
  isScrollControlled: true,
  backgroundColor: VColors.surface,
  showDragHandle: true,
  builder: (_) => const _GeneratorSheet(),
);

class _GeneratorSheet extends StatefulWidget {
  const _GeneratorSheet();

  @override
  State<_GeneratorSheet> createState() => _GeneratorSheetState();
}

class _GeneratorSheetState extends State<_GeneratorSheet> {
  var _options = const GeneratorOptions();
  late String _password = PasswordGenerator.generate(_options);

  void _update(GeneratorOptions o) => setState(() {
    _options = o;
    _password = PasswordGenerator.generate(o);
  });

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    Widget toggle(String label, bool value, GeneratorOptions Function(bool) apply) => SwitchListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      title: Text(label),
      value: value,
      onChanged: (v) => _update(apply(v)),
    );

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(VSpace.page, 0, VSpace.page, VSpace.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Generate password', style: t.headlineSmall),
            const SizedBox(height: VSpace.md),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(VSpace.md),
              decoration: BoxDecoration(
                color: VColors.raised,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: VColors.line),
              ),
              child: SelectableText(
                _password,
                key: const Key('generated-password'),
                style: const TextStyle(fontFamily: 'monospace', fontSize: 18, letterSpacing: 1, color: VColors.text),
              ),
            ),
            const SizedBox(height: VSpace.sm),
            StrengthMeter(password: _password),
            const SizedBox(height: VSpace.md),
            Row(
              children: [
                Text('Length', style: t.bodyMedium),
                Expanded(
                  child: Slider(
                    min: GeneratorOptions.minLength.toDouble(),
                    max: GeneratorOptions.maxLength.toDouble(),
                    divisions: GeneratorOptions.maxLength - GeneratorOptions.minLength,
                    value: _options.length.toDouble(),
                    label: '${_options.length}',
                    onChanged: (v) => _update(_options.copyWith(length: v.round())),
                  ),
                ),
                SizedBox(width: 28, child: Text('${_options.length}', textAlign: TextAlign.right)),
              ],
            ),
            toggle('Uppercase (A–Z)', _options.upper, (v) => _options.copyWith(upper: v)),
            toggle('Lowercase (a–z)', _options.lower, (v) => _options.copyWith(lower: v)),
            toggle('Numbers (2–9)', _options.digits, (v) => _options.copyWith(digits: v)),
            toggle('Symbols (!@#…)', _options.symbols, (v) => _options.copyWith(symbols: v)),
            const SizedBox(height: VSpace.md),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    key: const Key('regenerate'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(56),
                      foregroundColor: VColors.text,
                      side: const BorderSide(color: VColors.line),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                    ),
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      _update(_options);
                    },
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('New'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: FilledButton(
                    key: const Key('use-password'),
                    onPressed: () => Navigator.pop(context, _password),
                    child: const Text('Use password'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
