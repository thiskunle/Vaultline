import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../models/password_item.dart';
import '../security/breach_checker.dart';
import '../providers/vault_providers.dart';
import '../theme/app_theme.dart';
import '../widgets/strength_meter.dart';
import 'password_generator_sheet.dart';

/// Create or edit a saved login. [id] null means new.
class PasswordEditorScreen extends ConsumerStatefulWidget {
  const PasswordEditorScreen({super.key, this.id});
  final String? id;

  @override
  ConsumerState<PasswordEditorScreen> createState() => _PasswordEditorScreenState();
}

class _PasswordEditorScreenState extends ConsumerState<PasswordEditorScreen> {
  final _title = TextEditingController();
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _website = TextEditingController();
  final _notes = TextEditingController();
  bool _reveal = false;

  /// Breach check: null = not checked, -1 = checking, otherwise the count.
  int? _breachCount;
  String? _breachError;
  String _checkedPassword = '';
  bool _submitted = false;
  bool _loaded = false;
  PasswordItem? _existing;

  @override
  void initState() {
    super.initState();
    // Fill before listening, so setting the text doesn't trigger setState.
    final items = ref.read(passwordsProvider).value;
    if (items != null) _fill(items);
    _password.addListener(() {
      // A different password needs a new check.
      if (_password.text != _checkedPassword) {
        _breachCount = null;
        _breachError = null;
      }
      setState(() {});
    });
    _title.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    for (final c in [_title, _username, _password, _website, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  void _fill(List<PasswordItem> items) {
    if (_loaded) return;
    _loaded = true;
    _existing = items.where((i) => i.id == widget.id).firstOrNull;
    final e = _existing;
    if (e == null) return;
    _title.text = e.title;
    _username.text = e.username;
    _password.text = e.password;
    _website.text = e.website;
    _notes.text = e.notes;
  }

  void _copy(String label, String value) {
    if (value.isEmpty) return;
    Clipboard.setData(ClipboardData(text: value));
    HapticFeedback.lightImpact();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('$label copied')));
  }

  Future<void> _generate() async {
    final generated = await showPasswordGenerator(context);
    if (generated != null) {
      _password.text = generated;
      setState(() => _reveal = true);
    }
  }

  Future<void> _checkBreaches() async {
    final pw = _password.text;
    if (pw.isEmpty) return;
    setState(() {
      _checkedPassword = pw;
      _breachCount = -1;
      _breachError = null;
    });
    try {
      final count = await ref.read(breachCheckerProvider).timesSeen(pw);
      if (mounted && _password.text == pw) setState(() => _breachCount = count);
    } on BreachCheckException catch (e) {
      if (mounted) {
        setState(() {
          _breachCount = null;
          _breachError = e.message;
        });
      }
    }
  }

  Widget _breachResult(TextTheme t) {
    final count = _breachCount;
    final (icon, color, text) = switch ((count, _breachError)) {
      (_, final String error) => (Icons.wifi_off_rounded, VColors.warn, error),
      (-1, _) => (Icons.hourglass_top_rounded, VColors.muted, 'Checking…'),
      (0, _) => (Icons.verified_user_rounded, VColors.accent, 'Not found in known data breaches.'),
      (final int n, _) => (
        Icons.gpp_bad_rounded,
        VColors.danger,
        'Found in $n known data breach${n == 1 ? '' : 'es'}. Use a different password.',
      ),
      _ => (null, VColors.muted, ''),
    };
    if (icon == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              key: const Key('breach-result'),
              style: t.bodySmall?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _save() async {
    setState(() => _submitted = true);
    if (_title.text.trim().isEmpty || _password.text.isEmpty) return;
    final item = PasswordItem(
      id: _existing?.id ?? AccountsController.newId(),
      title: _title.text.trim(),
      username: _username.text.trim(),
      password: _password.text,
      website: _website.text.trim(),
      notes: _notes.text,
      updatedAt: ref.read(clockProvider)(),
    );
    await ref.read(passwordsProvider.notifier).upsert(item);
    if (!mounted) return;
    HapticFeedback.mediumImpact();
    final messenger = ScaffoldMessenger.of(context);
    context.pop();
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('${item.title} saved')));
  }

  Future<void> _delete() async {
    final e = _existing!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: VColors.surface,
        title: Text('Delete ${e.title}?'),
        content: const Text('This login will be removed from your vault.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(
            key: const Key('confirm-delete-password'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete', style: TextStyle(color: VColors.danger)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(passwordsProvider.notifier).remove(e.id);
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    context.pop();
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('${e.title} deleted')));
  }

  InputDecoration _field(String label, {String? hint, String? error, Widget? suffix}) => InputDecoration(
    labelText: label,
    hintText: hint,
    errorText: error,
    suffixIcon: suffix,
    filled: true,
    fillColor: VColors.surface,
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: const BorderSide(color: VColors.line),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: const BorderSide(color: VColors.accent, width: 1.4),
    ),
  );

  @override
  Widget build(BuildContext context) {
    ref.watch(passwordsProvider);
    final isNew = widget.id == null;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: VColors.night,
        title: Text(isNew ? 'New password' : 'Edit password'),
        leading: IconButton(tooltip: 'Close', icon: const Icon(Icons.close_rounded), onPressed: () => context.pop()),
        actions: [
          if (_existing != null)
            IconButton(
              key: const Key('delete-password'),
              tooltip: 'Delete',
              onPressed: _delete,
              icon: const Icon(Icons.delete_outline_rounded, color: VColors.danger),
            ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(VSpace.page, VSpace.sm, VSpace.page, VSpace.xl),
          children: [
            TextField(
              key: const Key('pw-title'),
              controller: _title,
              textCapitalization: TextCapitalization.words,
              decoration: _field(
                'Title',
                hint: 'e.g. Bank',
                error: _submitted && _title.text.trim().isEmpty ? 'Give this login a name' : null,
              ),
            ),
            const SizedBox(height: VSpace.md),
            TextField(
              key: const Key('pw-username'),
              controller: _username,
              autocorrect: false,
              keyboardType: TextInputType.emailAddress,
              decoration: _field(
                'Username or email',
                suffix: IconButton(
                  tooltip: 'Copy username',
                  icon: const Icon(Icons.copy_rounded, size: 20),
                  onPressed: () => _copy('Username', _username.text),
                ),
              ),
            ),
            const SizedBox(height: VSpace.md),
            TextField(
              key: const Key('pw-password'),
              controller: _password,
              obscureText: !_reveal,
              autocorrect: false,
              enableSuggestions: false,
              style: const TextStyle(fontFamily: 'monospace', letterSpacing: 0.8),
              decoration: _field(
                'Password',
                error: _submitted && _password.text.isEmpty ? 'Enter or generate a password' : null,
                suffix: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: _reveal ? 'Hide password' : 'Show password',
                      icon: Icon(_reveal ? Icons.visibility_off_rounded : Icons.visibility_rounded, size: 20),
                      onPressed: () => setState(() => _reveal = !_reveal),
                    ),
                    IconButton(
                      tooltip: 'Copy password',
                      icon: const Icon(Icons.copy_rounded, size: 20),
                      onPressed: () => _copy('Password', _password.text),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: VSpace.sm),
            StrengthMeter(password: _password.text),
            _breachResult(Theme.of(context).textTheme),
            Wrap(
              children: [
                TextButton.icon(
                  key: const Key('check-breaches'),
                  style: TextButton.styleFrom(foregroundColor: VColors.muted),
                  onPressed: _password.text.isEmpty || _breachCount == -1 ? null : _checkBreaches,
                  icon: const Icon(Icons.travel_explore_rounded, size: 18),
                  label: const Text('Check for breaches'),
                ),
                TextButton.icon(
                  key: const Key('open-generator'),
                  style: TextButton.styleFrom(foregroundColor: VColors.accent),
                  onPressed: _generate,
                  icon: const Icon(Icons.auto_awesome_rounded, size: 18),
                  label: const Text('Generate a strong password'),
                ),
              ],
            ),
            const SizedBox(height: VSpace.sm),
            TextField(
              key: const Key('pw-website'),
              controller: _website,
              autocorrect: false,
              keyboardType: TextInputType.url,
              decoration: _field('Website (optional)', hint: 'e.g. bank.example'),
            ),
            const SizedBox(height: VSpace.md),
            TextField(
              key: const Key('pw-notes'),
              controller: _notes,
              minLines: 2,
              maxLines: 5,
              decoration: _field('Notes (optional)'),
            ),
            const SizedBox(height: VSpace.lg),
            FilledButton(key: const Key('save-password'), onPressed: _save, child: const Text('Save to vault')),
          ],
        ),
      ),
    );
  }
}
