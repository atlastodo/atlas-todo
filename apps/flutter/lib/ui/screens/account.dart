// Settings → Account (spec/sync.md SY-A-*): sign up or in to an Atlas server, the sync status,
// signing out; the recovery phrase shown once after signing up.

import '../secret_clipboard.dart';

import 'dart:async';

import '../widgets/sheet.dart' show isPhone, openOnce, showSheet;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'package:atlas_client/account.dart';

import '../../sync/account_controller.dart';

import 'package:atlas_client/crypto/password.dart' show UnsupportedKdf;
import 'package:atlas_client/passkeys.dart';
import 'package:atlas_client/api.dart';
import 'package:atlas_client/engine.dart';

import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/web_login.dart';
import '../../core/strings.dart';

class AccountScope extends InheritedNotifier<AccountController> {
  const AccountScope({
    super.key,
    required AccountController account,
    required super.child,
  }) : super(notifier: account);

  static AccountController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AccountScope>()?.notifier;

  static AccountController? read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AccountScope>()?.notifier;
}

/// Bumped when the signed-in account removes its password so [AccountSection] hides Change password.
final passwordStateVersion = ValueNotifier<int>(0);

/// What went wrong, in words for the user.
String describeAccountError(Object e) => switch (e) {
  WrongPassword() => tr('Wrong email or password.'),
  PasskeyCancelled() => tr('The passkey prompt was dismissed.'),
  PasskeyPrfUnsupported() => tr(
    'This passkey cannot unlock your data: it does not support the PRF extension. Try another password manager, a security key or a newer browser.',
  ),
  NoPasskey() => tr('No passkey for this site was found on this device.'),
  PasskeyUnavailable() => tr(
    'This device cannot use passkeys here. Use the web app in a browser or the Android app.',
  ),
  RecoveryPhraseMismatch() => tr(
    'That recovery phrase doesn’t match this account.',
  ),
  LegacyAccount() => tr('This account predates encryption and cannot sign in.'),
  // SY-E-4: PBKDF2, or no KDF named, is never answered.
  UnsupportedKdf() => tr(
    'This account uses an older password scheme. Sign in once with Atlas Todo 0.1 to update it, then try again.',
  ),
  AccountScheduledForDeletion(:final daysRemaining) => trn(
    'This account is scheduled to be permanently deleted in {{count}} day.',
    'This account is scheduled to be permanently deleted in {{count}} days.',
    daysRemaining,
  ),
  ServerIncompatible(why: ServerIncompatibility.tooOld) => tr(
    'This server runs an older Atlas than this app needs. Ask its operator to update it.',
  ),
  ServerIncompatible(why: ServerIncompatibility.appMissing) => tr(
    'This server does not offer Atlas Todo. Ask its operator to enable it.',
  ),
  UpgradeRequired() => tr('This server needs a newer version of the app.'),
  InsecureServer() => tr(
    'This server address uses http://, so your sign-in and keys would cross the network unencrypted. Use its https:// address.',
  ),
  ApiError(message: 'signup_disabled') => tr(
    'This server does not allow new sign-ups.',
  ),
  ApiError(message: 'invite_invalid') => tr('That invite is no longer valid.'),
  ApiError(message: 'account_disabled') => tr(
    'This account has been disabled.',
  ),
  ApiError(message: 'account_deleted') => tr('This account has been deleted.'),
  ApiError(status: 401 || 403) => tr('Wrong email or password.'),
  ApiError(status: 409) => tr('An account with this email already exists.'),
  ApiError(status: 429) => tr('Too many attempts. Try again in a minute.'),
  // N-24: anything else is never shown raw (a server code, an exception's text).
  ApiError() => _unexpected(e),
  NetworkError() => tr(
    'Can’t reach the server. Check the address and your connection.',
  ),
  FormatException() => tr('That server address doesn’t look right.'),
  _ => _unexpected(e),
};

String _unexpected(Object e) {
  debugPrint('account error: $e');
  return tr('Something went wrong. Please try again.');
}

class AccountSection extends StatelessWidget {
  const AccountSection({super.key, this.initialCreate = false});
  final bool initialCreate;

  @override
  Widget build(BuildContext context) {
    final account = AccountScope.maybeOf(context);
    if (account == null) return const SizedBox();
    return account.signedIn
        ? _SignedIn(account)
        : _SignInForm(account, initialCreate: initialCreate);
  }
}

enum _Mode { signIn, create, recover }

class _SignInForm extends StatefulWidget {
  const _SignInForm(
    this.account, {
    this.initialCreate = false,
    this.embedded = false,
  });
  final AccountController account;
  final bool initialCreate;
  final bool embedded;
  @override
  State<_SignInForm> createState() => _SignInFormState();
}

class _SignInFormState extends State<_SignInForm> {
  // SY-A-1b: an invite link opens straight into sign-up with its code.
  late final _invite = TextEditingController(text: inviteFromLink());
  late _Mode _mode = (_invite.text.isNotEmpty || widget.initialCreate)
      ? _Mode.create
      : _Mode.signIn;
  bool get _creating => _mode == _Mode.create;
  bool _busy = false;
  String? _error;

  /// SY-A-12b: the account signed in to is scheduled for deletion (its days left).
  int? _scheduled;

  /// SY-A-16: the last attempt was refused for a plain http address, and how to retry it.
  Future<void> Function()? _insecureRetry;

  /// SY-A-14: whether the server offers passkeys; null while unknown (the buttons show).
  bool? _passkeysOffered;
  Timer? _probe;
  late final _server = TextEditingController(text: widget.account.server);

  @override
  void initState() {
    super.initState();
    _probeServer();
  }

  /// SY-A-14: asks the typed server what it offers, a moment after typing stops.
  void _probeServer() {
    _probe?.cancel();
    _probe = Timer(const Duration(milliseconds: 500), () async {
      final url = _server.text;
      final d = await widget.account.discover(url);
      if (!mounted || _server.text != url) return;
      setState(() => _passkeysOffered = d?.offers('passkeys'));
    });
  }

  bool get _showPasskeys =>
      widget.account.passkeys != null && _passkeysOffered != false;
  // SY-A-4b: after the server ended the session, its email.
  late final _email = TextEditingController(
    text: widget.account.signedOutEmail,
  );
  final _password = TextEditingController();
  final _name = TextEditingController();
  final _phrase = TextEditingController();

  @override
  void dispose() {
    _probe?.cancel();
    for (final c in [_server, _email, _password, _name, _phrase, _invite]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit({bool restore = false}) async {
    if (_busy) return;
    final a = widget.account;
    final email = _email.text.trim(), password = _password.text;
    if (_server.text.trim().isEmpty) {
      return setState(() => _error = tr('Enter your server’s address.'));
    }
    if (!email.contains('@')) {
      return setState(() => _error = tr('Enter your email address.'));
    }
    final newPassword = _mode != _Mode.signIn;
    if (_mode == _Mode.recover &&
        _phrase.text.trim().split(RegExp(r'\s+')).length < 12) {
      return setState(() => _error = tr('Enter your recovery phrase.'));
    }
    if (password.length < (newPassword ? 8 : 1)) {
      return setState(
        () => _error = newPassword
            ? tr('Use at least 8 characters.')
            : tr('Enter your password.'),
      );
    }
    setState(() {
      _busy = true;
      _error = null;
      _scheduled = null;
      _insecureRetry = null;
    });
    try {
      await a.setServer(_server.text);
      if (_mode == _Mode.recover) {
        await a.recover(
          email: email,
          phrase: _phrase.text,
          newPassword: password,
          askMerge: (n) => askMergeLocal(context, n, email),
        );
      } else if (_creating) {
        await a.signUp(
          email: email,
          password: password,
          displayName: _name.text.trim(),
          invite: _invite.text,
        );
      } else {
        await a.signIn(
          email: email,
          password: password,
          askMerge: (n) => askMergeLocal(context, n, email),
          restore: restore,
        );
      }
      // SY-A-13: signed in; the browser or the autofill service may offer to save the login.
      TextInput.finishAutofillContext();
      if (mounted && a.recoveryPhrase != null) {
        await showRecoveryPhrase(context, a);
      }
    } on AccountScheduledForDeletion catch (e) {
      if (mounted) {
        setState(() {
          _scheduled = e.daysRemaining;
          _error = describeAccountError(e);
        });
      }
    } on InsecureServer catch (e) {
      if (mounted) {
        setState(() {
          _error = describeAccountError(e);
          _insecureRetry = () => _submit(restore: restore);
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = describeAccountError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// SY-PK-4: a new account with a passkey and no password; the recovery phrase is shown next.
  Future<void> _passkeySignUp() async {
    if (_busy) return;
    final a = widget.account;
    final email = _email.text.trim();
    if (_server.text.trim().isEmpty) {
      return setState(() => _error = tr('Enter your server’s address.'));
    }
    if (!email.contains('@')) {
      return setState(() => _error = tr('Enter your email address.'));
    }
    setState(() {
      _busy = true;
      _error = null;
      _insecureRetry = null;
    });
    try {
      await a.setServer(_server.text);
      await a.signUpWithPasskey(
        email: email,
        displayName: _name.text.trim(),
        invite: _invite.text,
      );
      if (mounted && a.recoveryPhrase != null) {
        await showRecoveryPhrase(context, a);
      }
    } on InsecureServer catch (e) {
      if (mounted) {
        setState(() {
          _error = describeAccountError(e);
          _insecureRetry = _passkeySignUp;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = describeAccountError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// SY-PK-2: a passkey of this device, or (with an email typed) one of that account's.
  Future<void> _passkey() async {
    if (_busy) return;
    final a = widget.account;
    final email = _email.text.trim();
    if (_server.text.trim().isEmpty) {
      return setState(() => _error = tr('Enter your server’s address.'));
    }
    if (email.isNotEmpty && !email.contains('@')) {
      return setState(() => _error = tr('Enter your email address.'));
    }
    setState(() {
      _busy = true;
      _error = null;
      _insecureRetry = null;
    });
    try {
      await a.setServer(_server.text);
      await a.signInWithPasskey(
        email: email.isEmpty ? null : email,
        askMerge: (n) => askMergeLocal(
          context,
          n,
          email.isEmpty ? tr('your account') : email,
        ),
      );
    } on InsecureServer catch (e) {
      if (mounted) {
        setState(() {
          _error = describeAccountError(e);
          _insecureRetry = _passkey;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = describeAccountError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final phone = isPhone(context);
    final showHeader = !widget.embedded || _mode != _Mode.signIn;
    InputDecoration deco(String label, {String? hint}) => InputDecoration(
      labelText: label,
      hintText: hint,
      border: const OutlineInputBorder(),
      isDense: !phone,
    );
    final primaryBtn = FilledButton(
      onPressed: _busy ? null : _submit,
      child: _busy
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Text(switch (_mode) {
              _Mode.create => tr('Create account'),
              _Mode.signIn => tr('Sign in'),
              _Mode.recover => tr('Recover'),
            }),
    );
    final passkeyBtn = _mode == _Mode.create && _showPasskeys
        ? OutlinedButton.icon(
            key: const ValueKey('passkey-sign-up'),
            onPressed: _busy ? null : _passkeySignUp,
            icon: const Icon(Icons.fingerprint, size: 18),
            label: Text(tr('Create account with a passkey')),
          )
        : _mode == _Mode.signIn && _showPasskeys
        ? OutlinedButton.icon(
            key: const ValueKey('passkey-sign-in'),
            onPressed: _busy ? null : _passkey,
            icon: const Icon(Icons.fingerprint, size: 18),
            label: Text(tr('Sign in with a passkey')),
          )
        : null;
    final modeButtons = [
      for (final (mode, label) in [
        (_Mode.signIn, tr('I have an account')),
        (_Mode.create, tr('Create an account')),
        (_Mode.recover, tr('Forgot password?')),
      ])
        if (mode != _mode)
          TextButton(
            onPressed: _busy
                ? null
                : () => setState(() {
                    _mode = mode;
                    _error = null;
                    _scheduled = null;
                  }),
            child: Text(label),
          ),
    ];
    final body = AutofillGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showHeader) ...[
            Text(
              switch (_mode) {
                _Mode.create => tr('Create an account'),
                _Mode.signIn => tr('Sign in'),
                _Mode.recover => tr('Recover your account'),
              },
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            Text(switch (_mode) {
              _Mode.create => tr(
                'Your tasks sync end-to-end encrypted: the server stores only what it can’t read. What is on this device becomes the new account’s.',
              ),
              _Mode.signIn => tr(
                'Sync with your Atlas account. The account’s data replaces what is on this device.',
              ),
              _Mode.recover => tr(
                'Your recovery phrase opens your encrypted data again; choose a new password for it.',
              ),
            }, style: TextStyle(color: c.muted, fontSize: 13)),
            const SizedBox(height: 16),
          ],
          TextField(
            controller: _server,
            decoration: deco(tr('Server'), hint: 'https://atlas.example.com'),
            keyboardType: TextInputType.url,
            // SY-A-13: not part of the login a password manager saves.
            autofillHints: null,
            enabled: !_busy,
            onChanged: (_) => _probeServer(),
          ),
          const SizedBox(height: 12),
          if (_creating) ...[
            TextField(
              controller: _name,
              decoration: deco(tr('Name (optional)')),
              autofillHints: const [AutofillHints.name],
              readOnly: _busy,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _invite,
              decoration: deco(
                tr('Invite code'),
                hint: tr('Only needed when signup is closed'),
              ),
              autofillHints: null,
              autocorrect: false,
              readOnly: _busy,
            ),
            const SizedBox(height: 12),
          ],
          if (webLoginForm && _mode != _Mode.recover)
            webLoginFields(
              email: _email,
              password: _password,
              newPassword: _creating,
              busy: _busy,
              onSubmit: _submit,
              emailLabel: tr('Email'),
              passwordLabel: tr('Password'),
            )
          else ...[
            TextField(
              controller: _email,
              decoration: deco(tr('Email')),
              keyboardType: TextInputType.emailAddress,
              // SY-A-13: the account name a password manager files the login under.
              autofillHints: const [
                AutofillHints.username,
                AutofillHints.email,
              ],
              readOnly: _busy,
            ),
            const SizedBox(height: 12),
            if (_mode == _Mode.recover) ...[
              TextField(
                controller: _phrase,
                decoration: deco(tr('Recovery phrase'), hint: tr('24 words')),
                autofillHints: null,
                minLines: 2,
                maxLines: 3,
                readOnly: _busy,
                autocorrect: false,
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: _password,
              decoration: deco(
                _mode == _Mode.recover ? tr('New password') : tr('Password'),
              ),
              obscureText: true,
              autofillHints: [
                _mode == _Mode.signIn
                    ? AutofillHints.password
                    : AutofillHints.newPassword,
              ],
              // Read-only, not disabled, while signing in: a disabled field drops the browser's form
              // before it can offer to save the login (SY-A-13).
              readOnly: _busy,
              onSubmitted: (_) => _submit(),
            ),
          ],
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                _error!,
                key: const ValueKey('account-error'),
                style: TextStyle(color: c.danger, fontSize: 13),
              ),
            ),
          if (_insecureRetry case final retry?)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton(
                  key: const ValueKey('allow-insecure'),
                  onPressed: _busy
                      ? null
                      : () async {
                          await widget.account.allowInsecureServer();
                          await retry();
                        },
                  child: Text(tr('Connect over http anyway')),
                ),
              ),
            ),
          if (_scheduled != null && _mode == _Mode.signIn)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton(
                  key: const ValueKey('restore-account'),
                  onPressed: _busy ? null : () => _submit(restore: true),
                  child: Text(tr('Cancel deletion and restore account')),
                ),
              ),
            ),
          const SizedBox(height: 16),
          if (phone) ...[
            primaryBtn,
            if (passkeyBtn != null) ...[const SizedBox(height: 8), passkeyBtn],
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              alignment: WrapAlignment.center,
              children: modeButtons,
            ),
          ] else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [primaryBtn, ?passkeyBtn, ...modeButtons],
            ),
        ],
      ),
    );
    if (widget.embedded) return body;
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        border: Border.all(color: c.border),
        borderRadius: BorderRadius.circular(14),
      ),
      child: body,
    );
  }
}

class _SignedIn extends StatefulWidget {
  const _SignedIn(this.account);
  final AccountController account;

  @override
  State<_SignedIn> createState() => _SignedInState();
}

class _SignedInState extends State<_SignedIn> {
  bool _hasPassword = true;
  AccountSession? _session;

  @override
  void initState() {
    super.initState();
    passwordStateVersion.addListener(_checkPassword);
    _session = widget.account.session;
    _checkPassword();
  }

  @override
  void didUpdateWidget(_SignedIn old) {
    super.didUpdateWidget(old);
    if (widget.account != old.account || widget.account.session != _session) {
      _session = widget.account.session;
      _hasPassword = true;
      _checkPassword();
    }
  }

  @override
  void dispose() {
    passwordStateVersion.removeListener(_checkPassword);
    super.dispose();
  }

  Future<void> _checkPassword() async {
    final s = _session;
    if (s == null) return;
    try {
      final has = await widget.account.hasPassword();
      if (mounted && _session == s && has != _hasPassword) {
        setState(() => _hasPassword = has);
      }
    } on Object {
      // Offline or unreachable: keep current state.
    }
  }

  @override
  Widget build(BuildContext context) {
    final account = widget.account;
    final c = context.c;
    final s = account.session!;
    final e = account.engine;
    final status = switch (e?.phase) {
      SyncPhase.syncing => tr('Syncing…'),
      SyncPhase.offline => tr('Offline — changes will sync when you’re back'),
      SyncPhase.error => tr('Sync failed: {{reason}}', {
        'reason': e?.lastError == null
            ? ''
            : describeAccountError(e!.lastError!),
      }),
      _ =>
        e?.lastSynced == null
            ? tr('Not synced yet')
            : tr('Synced {{when}}', {'when': formatAgo(e!.lastSynced!)}),
    };
    Widget row(String label, Widget control, {String? description}) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: const TextStyle(fontSize: 15)),
                if (description != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      description,
                      style: TextStyle(color: c.faint, fontSize: 12.5),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          control,
        ],
      ),
    );
    return Container(
      margin: const EdgeInsets.only(top: 12),
      decoration: BoxDecoration(
        border: Border.all(color: c.border),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          row(
            s.displayName.isEmpty ? s.email : s.displayName,
            const Icon(Icons.lock_outline, size: 18),
            description:
                '${s.displayName.isEmpty ? '' : '${s.email} · '}${s.server}',
          ),
          Divider(color: c.divider, height: 1),
          row(
            tr('Sync'),
            OutlinedButton(
              onPressed: account.syncStatus == SyncStatus.syncing
                  ? null
                  : account.syncNow,
              child: Text(tr('Sync now')),
            ),
            description: [
              status,
              if ((e?.pending ?? 0) > 0)
                trn(
                  '{{count}} change waiting',
                  '{{count}} changes waiting',
                  e!.pending,
                ),
              if ((e?.locked ?? 0) > 0)
                trn(
                  '{{count}} value locked',
                  '{{count}} values locked',
                  e!.locked,
                ),
            ].join(' · '),
          ),
          if (_hasPassword) ...[
            Divider(color: c.divider, height: 1),
            row(
              tr('Password'),
              OutlinedButton(
                onPressed: () => _changePassword(context, account),
                child: Text(tr('Change')),
              ),
              description: tr(
                'Your keys stay the same; other devices sign in with the new one.',
              ),
            ),
          ],
          Divider(color: c.divider, height: 1),
          row(
            tr('Sign out'),
            OutlinedButton(
              style: OutlinedButton.styleFrom(foregroundColor: c.danger),
              onPressed: () async {
                final unsynced = account.unsyncedChanges();
                final remove = await showDialog<bool>(
                  context: context,
                  builder: (_) => _SignOutDialog(unsynced),
                );
                if (remove == null) return;
                // SY-A-4: syncing stops first, so clearing deletes nothing elsewhere.
                await account.signOut(keepState: !remove);
                if (remove) await account.store.forgetAccountData();
              },
              child: Text(tr('Sign out')),
            ),
            description: tr('Stops syncing on this device.'),
          ),
        ],
      ),
    );
  }
}

/// "just now", "5 min ago", "at 14:05".
String formatAgo(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inSeconds < 60) return tr('just now');
  if (d.inMinutes < 60) {
    return tr('{{count}} min ago', {'count': d.inMinutes});
  }
  return tr('at {{time}}', {
    'time':
        '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}',
  });
}

/// SY-S-9: after signing in on a device that holds data: merge it into the account, or discard it
/// (confirmed). True merges.
Future<bool> askMergeLocal(
  BuildContext context,
  int count,
  String account,
) async {
  while (true) {
    if (!context.mounted) return true;
    final merge = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        key: const ValueKey('merge-local'),
        title: Text(tr('Bring your local data?')),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                count == 1
                    ? tr(
                        'This device has {{count}} item (tasks, projects, habits and the like) from before you signed in. Merge it into {{account}}?',
                        {'count': count, 'account': account},
                      )
                    : tr(
                        'This device has {{count}} items (tasks, projects, habits and the like) from before you signed in. Merge them into {{account}}?',
                        {'count': count, 'account': account},
                      ),
              ),
              const SizedBox(height: 10),
              Text(
                tr(
                  'Your account keeps its own settings; the ones chosen on this device are not carried over.',
                ),
                style: TextStyle(color: ctx.c.muted, fontSize: 13),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            key: const ValueKey('merge-discard'),
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('Discard local data')),
          ),
          FilledButton(
            key: const ValueKey('merge-confirm'),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('Merge into my account')),
          ),
        ],
      ),
    );
    if (merge == true || !context.mounted) return true;
    final sure = await confirm(
      context,
      title: tr('Discard local data?'),
      message: count == 1
          ? tr(
              '{{count}} item on this device will be deleted for good. Your account is not affected.',
              {'count': count},
            )
          : tr(
              '{{count}} items on this device will be deleted for good. Your account is not affected.',
              {'count': count},
            ),
      action: tr('Discard local data'),
    );
    if (sure) return false;
  }
}

/// SY-A-1: the recovery phrase, once, until the user says it is written down.
Future<void> showRecoveryPhrase(
  BuildContext context,
  AccountController account,
) => openOnce(context, 'recovery-phrase', () async {
  final phrase = account.recoveryPhrase;
  if (phrase == null) return;
  final words = phrase.split(' ');
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) {
      final c = ctx.c;
      return AlertDialog(
        title: Text(tr('Your recovery phrase')),
        content: SizedBox(
          width: 460,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr(
                  'If you forget your password, these 24 words are the only way back into your encrypted data. Write them down and keep them somewhere safe. They won’t be shown again.',
                ),
                style: TextStyle(color: c.muted, fontSize: 13),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var i = 0; i < words.length; i++)
                    Container(
                      width: 136,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: c.surface,
                        border: Border.all(color: c.border),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: '${i + 1}. ',
                              style: TextStyle(color: c.faint, fontSize: 12),
                            ),
                            TextSpan(
                              text: words[i],
                              style: const TextStyle(
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton.icon(
            icon: const Icon(Icons.copy, size: 16),
            label: Text(tr('Copy')),
            onPressed: () => copySecret(phrase),
          ),
          FilledButton(
            onPressed: () {
              account.confirmRecoveryPhrase();
              Navigator.pop(ctx);
            },
            child: Text(tr('I’ve written it down')),
          ),
        ],
      );
    },
  );
});

Future<void> _changePassword(
  BuildContext context,
  AccountController account,
) async {
  final current = TextEditingController(), next = TextEditingController();
  String? error;
  var busy = false;
  try {
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) {
          Future<void> submit() async {
            if (busy) return;
            if (next.text.length < 8) {
              return setState(() => error = tr('Use at least 8 characters.'));
            }
            setState(() => (busy, error) = (true, null));
            try {
              await account.changePassword(
                current: current.text,
                next: next.text,
              );
              if (ctx.mounted) Navigator.pop(ctx);
              if (context.mounted) toast(context, tr('Password changed'));
            } catch (e) {
              if (ctx.mounted) {
                setState(
                  () => (busy, error) = (false, describeAccountError(e)),
                );
              }
            }
          }

          return AlertDialog(
            title: Text(tr('Change password')),
            content: SizedBox(
              width: 380,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: current,
                    obscureText: true,
                    decoration: InputDecoration(
                      labelText: tr('Current password'),
                    ),
                    enabled: !busy,
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: next,
                    obscureText: true,
                    decoration: InputDecoration(labelText: tr('New password')),
                    enabled: !busy,
                    onSubmitted: (_) => submit(),
                  ),
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(
                        error!,
                        style: TextStyle(color: ctx.c.danger, fontSize: 13),
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: busy ? null : () => Navigator.pop(ctx),
                child: Text(tr('Cancel')),
              ),
              FilledButton(
                onPressed: busy ? null : submit,
                child: Text(tr('Change')),
              ),
            ],
          );
        },
      ),
    );
  } finally {
    current.dispose();
    next.dispose();
  }
}

/// SY-A-4: sign out, removing this account's data from the device unless unticked. Pops whether
/// to remove it, or null when cancelled.
class _SignOutDialog extends StatefulWidget {
  const _SignOutDialog(this.unsynced);

  /// SY-A-4: changes the server does not have yet.
  final int unsynced;

  @override
  State<_SignOutDialog> createState() => _SignOutDialogState();
}

class _SignOutDialogState extends State<_SignOutDialog> {
  var _remove = true;

  @override
  Widget build(BuildContext context) => AlertDialog(
    key: const ValueKey('sign-out-dialog'),
    title: Text(tr('Sign out?')),
    content: SizedBox(
      width: 400,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.unsynced > 0) ...[
            Text(
              key: const ValueKey('sign-out-unsynced'),
              trn(
                '{{count}} change on this device has not reached the server yet.',
                '{{count}} changes on this device have not reached the server yet.',
                widget.unsynced,
              ),
              style: TextStyle(
                color: context.c.danger,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 6),
          ],
          Text(switch ((_remove, widget.unsynced > 0)) {
            (true, false) => tr(
              'Syncing stops and your tasks are removed from this device. They stay in your account and on your other devices.',
            ),
            (true, true) => tr(
              'Syncing stops and this device’s copy of your data is deleted, with those changes: they are lost. The rest stays in your account and on your other devices.',
            ),
            (false, false) => tr(
              'Syncing stops; your tasks stay on this device.',
            ),
            (false, true) => tr(
              'Syncing stops; your tasks stay on this device, and those changes on this device only.',
            ),
          }),
          const SizedBox(height: 8),
          CheckboxListTile(
            key: const ValueKey('sign-out-remove'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _remove,
            onChanged: (v) => setState(() => _remove = v ?? true),
            title: Text(tr("Remove this account's data from this device")),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tr('Cancel')),
      ),
      FilledButton(
        key: const ValueKey('sign-out-go'),
        style: FilledButton.styleFrom(backgroundColor: context.c.danger),
        onPressed: () => Navigator.pop(context, _remove),
        child: Text(
          _remove && widget.unsynced > 0
              ? tr('Sign out anyway')
              : tr('Sign out'),
        ),
      ),
    ],
  );
}

/// SY-A-4b: **Sign in again**, after the server ended the session: the sign-in form with the
/// account's email and server filled in. A bottom sheet on phones, a dialog on wider screens;
/// closes once signed in.
Future<void> showSignInAgain(BuildContext context) => openOnce(
  context,
  'sign-in-again',
  () => isPhone(context)
      ? showSheet<void>(
          context: context,
          isScrollControlled: true,
          showDragHandle: true,
          useSafeArea: true,
          backgroundColor: context.c.surface,
          builder: (ctx) => Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(ctx).bottom,
            ),
            child: const SafeArea(top: false, child: _SignInAgain(sheet: true)),
          ),
        )
      : showDialog<void>(
          context: context,
          builder: (ctx) => const _SignInAgain(),
        ),
);

class _SignInAgain extends StatefulWidget {
  const _SignInAgain({this.sheet = false});
  final bool sheet;
  @override
  State<_SignInAgain> createState() => _SignInAgainState();
}

class _SignInAgainState extends State<_SignInAgain> {
  AccountController? _account;
  bool _closed = false;

  void _changed() {
    if (_closed || _account?.signedIn != true || !mounted) return;
    // Once: the account changes again while this closes, and another pop would take the app's own
    // page away and leave the screen black.
    _closed = true;
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive) return;
    final nav = Navigator.of(context);
    route.isCurrent ? nav.pop() : nav.removeRoute(route);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final a = AccountScope.maybeOf(context);
    if (!identical(a, _account)) {
      _account?.removeListener(_changed);
      _account = a?..addListener(_changed);
    }
  }

  @override
  void dispose() {
    _account?.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final a = _account;
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                tr('Sign in again'),
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            IconBtn(
              icon: Icons.close,
              tooltip: tr('Close'),
              onTap: () => Navigator.of(context).pop(),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          tr(
            'You were signed out. Sign in again to keep syncing. Your changes on this device are kept.',
          ),
          style: TextStyle(color: context.c.muted, fontSize: 13.5),
        ),
        const SizedBox(height: 20),
        if (a != null && !a.signedIn) _SignInForm(a, embedded: true),
      ],
    );
    if (widget.sheet) {
      return ConstrainedBox(
        key: const ValueKey('sign-in-again'),
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: content,
        ),
      );
    }
    return Dialog(
      key: const ValueKey('sign-in-again'),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: content,
        ),
      ),
    );
  }
}
