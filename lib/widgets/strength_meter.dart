import 'package:flutter/material.dart';

import '../security/password_generator.dart';
import '../theme/app_theme.dart';

/// Four-segment strength bar with a label. Predictable passwords (common
/// words, runs, repeats) are always shown as weak.
class StrengthMeter extends StatelessWidget {
  const StrengthMeter({super.key, required this.password});
  final String password;

  @override
  Widget build(BuildContext context) {
    if (password.isEmpty) return const SizedBox(height: 22);
    final s = PasswordGenerator.strength(password);
    final color = switch (s) {
      Strength.weak => VColors.danger,
      Strength.fair => VColors.warn,
      Strength.strong => VColors.accentDeep,
      Strength.veryStrong => VColors.accent,
    };
    final filled = s.index + 1;
    return Semantics(
      label: 'Password strength: ${s.label}',
      excludeSemantics: true,
      child: Row(
        children: [
          for (var i = 0; i < 4; i++)
            Expanded(
              child: AnimatedContainer(
                duration: VMotion.fast,
                height: 4,
                margin: const EdgeInsets.only(right: 4),
                decoration: BoxDecoration(
                  color: i < filled ? color : VColors.line,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          const SizedBox(width: 6),
          SizedBox(
            width: 82,
            child: Text(
              s.label,
              key: const Key('strength-label'),
              textAlign: TextAlign.right,
              style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}
