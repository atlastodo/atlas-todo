// SY-T-1: API tokens for tools such as n8n and the atlas command-line tool (after the mobile
// app's ApiTokensSection.tsx). A token is made on a device holding the unlocked keys: it carries a
// secret the server never sees, under which this device wraps a copy of the account's keys. It is
// shown once. Revoking it ends its sessions and drops the wrapped keys.

import '../secret_clipboard.dart';

import 'package:material_ui/material_ui.dart';

import '../../core/strings.dart';
import '../../sync/account_controller.dart';

import 'package:atlas_client/account.dart' show AccountSession;
import 'package:atlas_client/api.dart';

import '../theme.dart';
import '../widgets/common.dart';
import 'account.dart' show AccountScope, formatAgo;

class ApiTokensSection extends StatefulWidget {
  const ApiTokensSection({super.key});
  @override
  State<ApiTokensSection> createState() => _ApiTokensSectionState();
}

class _ApiTokensSectionState extends State<ApiTokensSection> {
  List<Map>? _tokens;
  bool _failed = false;
  AccountController? _account;
  AccountSession? _session;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final a = AccountScope.maybeOf(context);
    final session = a?.session;
    if (a != _account || session != _session) {
      _account = a;
      _session = session;
      _tokens = null;
      _failed = false;
      if (session != null) _load();
    }
  }

  Future<void> _load() async {
    if (!mounted) return;
    final a = _account;
    final session = _session;
    if (a == null || session == null) return;
    if (_failed) setState(() => _failed = false);
    try {
      final list = await a.listApiTokens();
      if (mounted && _session == session) setState(() => _tokens = list);
    } on Object {
      if (mounted && _session == session) setState(() => _failed = true);
    }
  }

  Future<void> _create() async {
    final a = _account!;
    final name = await promptText(
      context,
      title: tr('Create token'),
      message: tr(
        'Name it after where you will use it, so you know which one to revoke later.',
      ),
      hint: tr('e.g. n8n at home'),
      action: tr('Create'),
      fieldKey: const ValueKey('api-token-name'),
    );
    if (name == null || name.trim().isEmpty || !mounted) return;
    final String token;
    try {
      token = await a.createApiToken(name);
    } on ApiError catch (e) {
      if (mounted) {
        toast(
          context,
          e.status == 400 &&
                  RegExp(
                    'recovery phrase',
                    caseSensitive: false,
                  ).hasMatch(e.message)
              ? tr(
                  'Set up your recovery phrase first: a token carries a key that could otherwise be used to recover your account.',
                )
              : tr('Could not create the token.'),
        );
      }
      return;
    } on Object {
      if (mounted) toast(context, tr('Could not create the token.'));
      return;
    }
    if (!mounted) return;
    await _load();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        key: const ValueKey('api-token-created'),
        title: Text(tr('Your new token')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              tr(
                'Copy it now: it is shown only once. Anyone with this token can read and change all your tasks, so keep it as safe as your password.',
              ),
            ),
            const SizedBox(height: 12),
            // SY-A-15: copied only through Copy, which marks it sensitive and clears it.
            Text(
              token,
              key: const ValueKey('api-token-value'),
              style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
            ),
          ],
        ),
        actions: [
          TextButton.icon(
            icon: const Icon(Icons.copy, size: 16),
            label: Text(tr('Copy token')),
            onPressed: () async {
              await copySecret(token);
              if (ctx.mounted) toast(ctx, tr('Token copied'));
            },
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr('Done')),
          ),
        ],
      ),
    );
  }

  Future<void> _revoke(Map t) async {
    final name = '${t['name']}';
    if (!await confirm(
      context,
      title: tr('Revoke this token?'),
      message: tr('Anything using "{{name}}" stops working right away.', {
        'name': name,
      }),
      action: tr('Revoke'),
    )) {
      return;
    }
    if (!mounted) return;
    try {
      await _account!.revokeApiToken('${t['id']}');
      if (!mounted) return;
      toast(context, tr('Token revoked'));
      await _load();
    } on Object {
      if (mounted) toast(context, tr('Could not revoke the token.'));
    }
  }

  String _describe(Map t) {
    String when(num ms) =>
        formatAgo(DateTime.fromMillisecondsSinceEpoch(ms.toInt()));
    final made = tr('Created {{when}}', {
      'when': when(t['created_at'] as num? ?? 0),
    });
    final used = t['last_used_at'] is num
        ? tr('last used {{when}}', {'when': when(t['last_used_at'] as num)})
        : tr('never used');
    return '$made · $used';
  }

  @override
  Widget build(BuildContext context) {
    final a = _account;
    if (a == null || !a.signedIn) return const SizedBox.shrink();
    final c = context.c;
    Widget row(String label, Widget control, {String? description, Key? key}) =>
        Padding(
          key: key,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: const TextStyle(fontSize: 15)),
                    if (description != null)
                      Text(
                        description,
                        style: TextStyle(color: c.faint, fontSize: 12.5),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              control,
            ],
          ),
        );
    final tokens = _tokens;
    return Container(
      key: const ValueKey('api-tokens'),
      margin: const EdgeInsets.only(top: 12),
      decoration: BoxDecoration(
        border: Border.all(color: c.border),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
            child: Text(
              tr('API tokens'),
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
            child: Text(
              tr(
                'Tokens let tools such as n8n or the atlas command-line tool read and change your tasks. Your data stays end-to-end encrypted: the token carries the key, and only whoever holds it can decrypt.',
              ),
              style: TextStyle(color: c.muted, fontSize: 13),
            ),
          ),
          if (tokens == null && _failed)
            row(
              tr('Could not load your API tokens.'),
              OutlinedButton(onPressed: _load, child: Text(tr('Retry'))),
            )
          else if (tokens == null)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
            )
          else
            for (final t in tokens)
              row(
                '${t['name']}',
                OutlinedButton(
                  onPressed: () => _revoke(t),
                  child: Text(tr('Revoke')),
                ),
                description: _describe(t),
                key: ValueKey('api-token-${t['id']}'),
              ),
          Divider(color: c.divider, height: 1),
          row(
            tr('Create token'),
            OutlinedButton.icon(
              key: const ValueKey('api-token-create'),
              icon: const Icon(Icons.add, size: 16),
              label: Text(tr('Create token')),
              onPressed: _create,
            ),
          ),
        ],
      ),
    );
  }
}
