import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../models/password_item.dart';
import '../providers/vault_providers.dart';
import '../routing/app_router.dart';
import '../theme/app_theme.dart';
import '../widgets/account_card.dart' show issuerColor;

/// Searchable list of saved logins. Tap to open; the key icon copies the
/// password straight away.
class PasswordsTab extends ConsumerStatefulWidget {
  const PasswordsTab({super.key});

  @override
  ConsumerState<PasswordsTab> createState() => _PasswordsTabState();
}

class _PasswordsTabState extends ConsumerState<PasswordsTab> {
  String _query = '';

  void _copyPassword(PasswordItem item) {
    Clipboard.setData(ClipboardData(text: item.password));
    HapticFeedback.lightImpact();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('${item.title} password copied')));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final items = ref.watch(passwordsProvider);

    return items.when(
      loading: () => const Center(child: CircularProgressIndicator.adaptive()),
      error: (_, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(VSpace.page),
          child: Text(
            'Couldn’t decrypt your passwords. Nothing has been deleted. Lock and unlock with your PIN to try again.',
            style: t.bodyMedium,
            textAlign: TextAlign.center,
          ),
        ),
      ),
      data: (list) {
        if (list.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(VSpace.page),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 96,
                    height: 96,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: VColors.raised,
                      border: Border.all(color: VColors.line),
                      boxShadow: [BoxShadow(color: VColors.accent.withValues(alpha: 0.18), blurRadius: 40)],
                    ),
                    child: const Icon(Icons.key_rounded, size: 42, color: VColors.accent),
                  ),
                  const SizedBox(height: VSpace.lg),
                  Text('No passwords yet', style: t.titleMedium),
                  const SizedBox(height: VSpace.sm),
                  Text(
                    'Logins you save are encrypted with AES-256\nand only readable while your vault is open.',
                    style: t.bodyMedium,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: VSpace.lg),
                  FilledButton.icon(
                    key: const Key('add-first-password'),
                    onPressed: () => context.push(Routes.newPassword),
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Add password'),
                  ),
                ],
              ),
            ),
          );
        }
        final shown = list.where((i) => i.matches(_query)).toList();
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(VSpace.md, 0, VSpace.md, VSpace.md),
              child: TextField(
                key: const Key('password-search'),
                onChanged: (v) => setState(() => _query = v),
                decoration: InputDecoration(
                  hintText: 'Search ${list.length} ${list.length == 1 ? 'login' : 'logins'}',
                  prefixIcon: const Icon(Icons.search_rounded),
                  filled: true,
                  fillColor: VColors.surface,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
                ),
              ),
            ),
            Expanded(
              child: shown.isEmpty
                  ? Center(child: Text('No logins match “$_query”.', style: t.bodyMedium))
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(VSpace.md, 0, VSpace.md, 110),
                      itemCount: shown.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, i) {
                        final item = shown[i];
                        final color = issuerColor(item.title);
                        return Material(
                          color: VColors.surface,
                          borderRadius: BorderRadius.circular(18),
                          child: InkWell(
                            key: Key('password-${item.id}'),
                            borderRadius: BorderRadius.circular(18),
                            onTap: () => context.push(Routes.password(item.id)),
                            child: Container(
                              padding: const EdgeInsets.fromLTRB(16, 12, 6, 12),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(color: VColors.line),
                              ),
                              child: Row(
                                children: [
                                  CircleAvatar(
                                    radius: 20,
                                    backgroundColor: color.withValues(alpha: 0.14),
                                    child: Text(
                                      item.title.characters.first.toUpperCase(),
                                      style: TextStyle(color: color, fontWeight: FontWeight.w700),
                                    ),
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(item.title, style: t.titleMedium),
                                        if (item.username.isNotEmpty)
                                          Text(item.username, style: t.bodySmall?.copyWith(color: VColors.muted)),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Copy ${item.title} password',
                                    onPressed: () => _copyPassword(item),
                                    icon: const Icon(Icons.key_rounded, color: VColors.accent),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }
}
