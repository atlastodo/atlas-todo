// SY-A-10…12: Settings → Account, signed in: Devices & sessions (after the mobile app's
// DevicesSection.tsx), a new recovery phrase (RecoveryPhraseSection.tsx) and Delete account
// (AccountSection.tsx's danger zone).

import 'package:material_ui/material_ui.dart';

import '../../core/strings.dart';

import 'package:atlas_client/account.dart' show AccountSession, WrongPassword;

import '../../sync/account_controller.dart';

import 'package:atlas_client/api.dart';
import 'package:atlas_client/passkeys.dart';

import '../theme.dart';
import '../widgets/common.dart';
import 'account.dart'
    show
        AccountScope,
        describeAccountError,
        formatAgo,
        passwordStateVersion,
        showRecoveryPhrase;

class _Card extends StatelessWidget {
  const _Card({required this.title, required this.children, super.key});
  final String title;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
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
              title,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
          ),
          ...children,
        ],
      ),
    );
  }
}

Widget _row(
  BuildContext context,
  String label,
  Widget control, {
  String? description,
  Key? key,
  Color? color,
}) {
  final c = context.c;
  return Padding(
    key: key,
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: TextStyle(fontSize: 15, color: color)),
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
}

/// SY-PK-5: asks the account holder to confirm: their password, or on a passkey-only account a
/// passkey. Null when they cancel; empty for the passkey.
Future<String?> askOwnerProof(
  BuildContext context,
  AccountController account, {
  required String title,
  String? message,
  String? hint,
  String? action,
  Key? fieldKey,
}) async {
  bool withPassword;
  try {
    withPassword = await account.hasPassword();
  } on Object {
    withPassword = true;
  }
  if (!context.mounted) return null;
  if (!withPassword) {
    final ok = await confirm(
      context,
      title: title,
      message: message ?? '',
      action: tr('Confirm with a passkey'),
    );
    return ok ? '' : null;
  }
  final pw = await promptText(
    context,
    title: title,
    message: message,
    hint: hint ?? tr('Your password'),
    obscure: true,
    action: action,
    fieldKey: fieldKey,
  );
  return pw == null || pw.isEmpty ? null : pw;
}

bool _wrongPassword(Object e) =>
    e is WrongPassword ||
    (e is ApiError && (e.status == 401 || e.code == 'invalid_credentials'));

/// SY-A-10: every device signed in to the account. This device has no sign-out here (the account's
/// Sign out is the way); others sign out one by one, or all at once after a confirmation.
class DevicesSection extends StatefulWidget {
  const DevicesSection({super.key});
  @override
  State<DevicesSection> createState() => _DevicesSectionState();
}

class _DevicesSectionState extends State<DevicesSection> {
  List<Map>? _sessions;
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
      _sessions = null;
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
      final list = await a.listSessions();
      if (mounted && _session == session) setState(() => _sessions = list);
    } on Object {
      if (mounted && _session == session) setState(() => _failed = true);
    }
  }

  String _name(Map s) {
    final n = s['device_name'];
    if (n is String && n.isNotEmpty) return n;
    final id = '${s['device_id'] ?? ''}';
    return tr('Device {{id}}', {'id': id.substring(0, id.length.clamp(0, 8))});
  }

  String _when(Map s) {
    String ago(Object? ms) => formatAgo(
      DateTime.fromMillisecondsSinceEpoch((ms as num? ?? 0).toInt()),
    );
    return [
      tr('Signed in {{when}}', {'when': ago(s['created_at'])}),
      tr('Last used {{when}}', {'when': ago(s['last_used_at'])}),
    ].join(' · ');
  }

  Future<void> _rename(Map s) async {
    final name = await promptText(
      context,
      title: tr('Rename device'),
      initial: '${s['device_name'] ?? ''}',
      hint: tr('Device name'),
    );
    if (name == null || name.isEmpty || !mounted) return;
    try {
      await _account!.renameSession('${s['device_id']}', name);
      if (!mounted) return;
      toast(context, tr('Device renamed'));
      await _load();
    } on Object {
      if (mounted) toast(context, tr('Could not rename device.'));
    }
  }

  Future<void> _revoke(Map s) async {
    try {
      await _account!.revokeSession('${s['device_id']}');
      if (!mounted) return;
      toast(context, tr('Device signed out'));
      await _load();
    } on Object {
      if (mounted) toast(context, tr('Could not sign that device out.'));
    }
  }

  Future<void> _revokeOthers() async {
    if (!await confirm(
      context,
      title: tr('Sign out other devices?'),
      message: tr(
        'Every other device signed in to your account will be signed out. This device stays signed in.',
      ),
      action: tr('Sign out other devices'),
    )) {
      return;
    }
    if (!mounted) return;
    try {
      await _account!.revokeOtherSessions();
      if (!mounted) return;
      toast(context, tr('Other devices signed out'));
      await _load();
    } on Object {
      if (mounted) toast(context, tr('Could not sign the other devices out.'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = _account;
    if (a == null || !a.signedIn) return const SizedBox.shrink();
    final c = context.c;
    final list = _sessions;
    return _Card(
      key: const ValueKey('devices'),
      title: tr('Devices & sessions'),
      children: [
        if (list == null && _failed)
          _row(
            context,
            tr('Could not load your devices.'),
            OutlinedButton(onPressed: _load, child: Text(tr('Try again'))),
          )
        else if (list == null)
          const Padding(
            padding: EdgeInsets.all(12),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          )
        else
          for (final s in list)
            _row(
              context,
              s['current'] == true
                  ? '${_name(s)} · ${tr('This device')}'
                  : _name(s),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconBtn(
                    icon: Icons.edit_outlined,
                    size: 17,
                    tooltip: tr('Rename'),
                    onTap: () => _rename(s),
                  ),
                  if (s['current'] != true)
                    TextButton(
                      onPressed: () => _revoke(s),
                      child: Text(tr('Sign out')),
                    ),
                ],
              ),
              description: _when(s),
              key: ValueKey('device-${s['device_id']}'),
            ),
        if ((list ?? const []).any((s) => s['current'] != true)) ...[
          Divider(color: c.divider, height: 1),
          _row(
            context,
            tr('Sign out other devices'),
            OutlinedButton(
              key: const ValueKey('revoke-others'),
              onPressed: _revokeOthers,
              child: Text(tr('Sign out others')),
            ),
            description: tr(
              'Sign every other phone, browser and computer out of your account.',
            ),
          ),
        ],
      ],
    );
  }
}

/// SY-PK-3: the account's passkeys: add one on this device (the password proves it is the owner and
/// opens the root key its slot wraps), rename, remove.
class PasskeysSection extends StatefulWidget {
  const PasskeysSection({super.key});
  @override
  State<PasskeysSection> createState() => _PasskeysSectionState();
}

class _PasskeysSectionState extends State<PasskeysSection> {
  List<Map>? _list;
  String? _problem;
  AccountController? _account;
  AccountSession? _session;
  bool _hasPassword = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final a = AccountScope.maybeOf(context);
    final session = a?.session;
    if (a != _account || session != _session) {
      _account = a;
      _session = session;
      _list = null;
      _problem = null;
      _hasPassword = true;
      if (session != null) _load();
    }
  }

  Future<void> _load() async {
    if (!mounted) return;
    final a = _account;
    final session = _session;
    if (a == null || session == null) return;
    if (_problem != null) setState(() => _problem = null);
    try {
      final list = await a.listPasskeys();
      final hasPassword = await a.hasPassword();
      if (!mounted || _session != session) return;
      setState(() {
        _list = list;
        _hasPassword = hasPassword;
        _problem = null;
      });
    } on ApiError catch (e) {
      if (mounted && _session == session) {
        setState(
          () => _problem = e.code == 'passkeys_disabled'
              ? tr('This server does not offer passkeys.')
              : tr('Could not load your passkeys.'),
        );
      }
    } on Object {
      if (mounted && _session == session) {
        setState(() => _problem = tr('Could not load your passkeys.'));
      }
    }
  }

  Future<void> _add() async {
    final a = _account!;
    final name = await promptText(
      context,
      title: tr('Add a passkey'),
      message: tr(
        'Name it after the device or password manager that keeps it.',
      ),
      hint: tr('e.g. Phone'),
      action: tr('Continue'),
      fieldKey: const ValueKey('passkey-name'),
    );
    if (name == null || !mounted) return;
    final pw = await askOwnerProof(
      context,
      a,
      title: tr('Add a passkey'),
      hint: tr('Your password'),
      action: tr('Add a passkey'),
      fieldKey: const ValueKey('passkey-password'),
    );
    if (pw == null || !mounted) return;
    try {
      await a.addPasskey(password: pw.isEmpty ? null : pw, name: name);
      if (!mounted) return;
      toast(context, tr('Passkey added'));
      await _load();
    } on Object catch (e) {
      if (!mounted) return;
      toast(
        context,
        _wrongPassword(e)
            ? tr('Password is incorrect')
            : e is PasskeyCancelled ||
                  e is PasskeyPrfUnsupported ||
                  e is PasskeyUnavailable
            ? describeAccountError(e)
            : tr('Could not add the passkey.'),
      );
    }
  }

  Future<void> _rename(Map p) async {
    final name = await promptText(
      context,
      title: tr('Rename passkey'),
      initial: '${p['name'] ?? ''}',
      hint: tr('e.g. Phone'),
    );
    if (name == null || name.trim().isEmpty || !mounted) return;
    try {
      await _account!.renamePasskey('${p['id']}', name);
      if (!mounted) return;
      await _load();
    } on Object {
      if (mounted) toast(context, tr('Could not rename the passkey.'));
    }
  }

  Future<void> _remove(Map p) async {
    final pw = await askOwnerProof(
      context,
      _account!,
      title: tr('Remove this passkey?'),
      message: tr(
        '"{{name}}" will no longer sign in or unlock your account. Delete it from your password manager too.',
        {'name': p['name']},
      ),
      hint: tr('Your password'),
      action: tr('Remove'),
      fieldKey: const ValueKey('passkey-remove-password'),
    );
    if (pw == null || !mounted) return;
    try {
      await _account!.removePasskey(
        '${p['id']}',
        password: pw.isEmpty ? null : pw,
      );
      if (!mounted) return;
      toast(context, tr('Passkey removed'));
      await _load();
    } on Object catch (e) {
      if (!mounted) return;
      toast(
        context,
        _wrongPassword(e)
            ? tr('Password is incorrect')
            : e is ApiError && e.code == 'last_unlock_method'
            ? tr(
                'This is your last way to sign in. Add another passkey or a password first.',
              )
            : tr('Could not remove the passkey.'),
      );
    }
  }

  Future<void> _removePassword() async {
    final pw = await askOwnerProof(
      context,
      _account!,
      title: tr('Remove your password?'),
      message: tr(
        'You will sign in with your passkeys only. Where passkeys do not work (iOS, the desktop app) you can no longer sign in.',
      ),
      action: tr('Remove password'),
      fieldKey: const ValueKey('remove-password-password'),
    );
    if (pw == null || !mounted) return;
    try {
      await _account!.removePassword(password: pw.isEmpty ? null : pw);
      passwordStateVersion.value++;
      if (!mounted) return;
      toast(context, tr('Password removed'));
      await _load();
    } on Object catch (e) {
      if (mounted) {
        toast(
          context,
          _wrongPassword(e)
              ? tr('Password is incorrect')
              : tr('Something went wrong. Please try again.'),
        );
      }
    }
  }

  String _when(Map p) {
    String ago(Object? ms) => formatAgo(
      DateTime.fromMillisecondsSinceEpoch((ms as num? ?? 0).toInt()),
    );
    return [
      tr('Added {{when}}', {'when': ago(p['created_at'])}),
      p['last_used_at'] == null
          ? tr('never used')
          : tr('last used {{when}}', {'when': ago(p['last_used_at'])}),
      if (p['backed_up'] == true) tr('synced'),
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final a = _account;
    if (a == null || !a.signedIn) return const SizedBox.shrink();
    final c = context.c;
    final list = _list;
    final canAdd = a.passkeys != null && _problem == null;
    return _Card(
      key: const ValueKey('passkeys'),
      title: tr('Passkeys'),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
          child: Text(
            tr(
              'A passkey signs you in and unlocks your encrypted data with your fingerprint, face or device PIN. Only passkeys that support the PRF extension can unlock.',
            ),
            style: TextStyle(color: c.faint, fontSize: 12.5),
          ),
        ),
        if (_problem != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: Text(_problem!, style: TextStyle(color: c.muted)),
          )
        else if (list == null)
          const Padding(
            padding: EdgeInsets.all(12),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          )
        else
          for (final p in list)
            _row(
              context,
              '${p['name'] ?? ''}',
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconBtn(
                    icon: Icons.edit_outlined,
                    size: 17,
                    tooltip: tr('Rename'),
                    onTap: () => _rename(p),
                  ),
                  TextButton(
                    onPressed: () => _remove(p),
                    child: Text(tr('Remove')),
                  ),
                ],
              ),
              description: _when(p),
              key: ValueKey('passkey-${p['id']}'),
            ),
        if (a.passkeys == null && _problem == null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: Text(
              tr(
                'This device cannot use passkeys here. Use the web app in a browser or the Android app.',
              ),
              style: TextStyle(color: c.faint, fontSize: 12.5),
            ),
          ),
        if (_hasPassword && (list?.isNotEmpty ?? false))
          _row(
            context,
            tr('Remove password'),
            TextButton(
              key: const ValueKey('remove-password'),
              onPressed: _removePassword,
              child: Text(tr('Remove')),
            ),
            description: tr('Sign in with your passkeys only.'),
          ),
        if (!_hasPassword && (list?.length ?? 0) == 1)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
            child: Text(
              tr(
                'Your account has one passkey and no password. Add a second passkey or a password, so that losing this device does not leave only your recovery phrase.',
              ),
              style: TextStyle(color: c.danger, fontSize: 12.5),
            ),
          ),
        if (canAdd)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                key: const ValueKey('passkey-add'),
                onPressed: _add,
                icon: const Icon(Icons.fingerprint, size: 18),
                label: Text(tr('Add a passkey')),
              ),
            ),
          ),
      ],
    );
  }
}

/// SY-A-11 and SY-A-12: a new recovery phrase, and deleting the account.
class AccountSecuritySection extends StatelessWidget {
  const AccountSecuritySection({super.key});

  @override
  Widget build(BuildContext context) {
    final a = AccountScope.maybeOf(context);
    if (a == null || !a.signedIn) return const SizedBox.shrink();
    final c = context.c;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Card(
          title: tr('Recovery phrase'),
          children: [
            _row(
              context,
              tr('Create new recovery phrase'),
              OutlinedButton(
                key: const ValueKey('new-recovery-phrase'),
                onPressed: () => _newPhrase(context, a),
                child: Text(tr('Create')),
              ),
              description: tr(
                'Lost your recovery phrase, or think someone else has seen it? Create a new one. Your current phrase stops working as soon as the new one is created.',
              ),
            ),
          ],
        ),
        _Card(
          title: tr('Delete account'),
          children: [
            _row(
              context,
              tr('Delete account'),
              OutlinedButton(
                key: const ValueKey('delete-account'),
                style: OutlinedButton.styleFrom(foregroundColor: c.danger),
                onPressed: () => _delete(context, a),
                child: Text(tr('Delete account')),
              ),
              description: tr(
                'Schedules your account and all its data for deletion. Sign back in within 30 days to cancel.',
              ),
              color: c.danger,
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _newPhrase(BuildContext context, AccountController a) async {
    final pw = await askOwnerProof(
      context,
      a,
      title: tr('Create new recovery phrase'),
      hint: tr('Your password'),
      action: tr('Create'),
      fieldKey: const ValueKey('recovery-password'),
    );
    if (pw == null || !context.mounted) return;
    try {
      await a.replaceRecoveryPhrase(password: pw.isEmpty ? null : pw);
    } on Object catch (e) {
      if (context.mounted) {
        toast(
          context,
          _wrongPassword(e)
              ? tr('Password is incorrect')
              : tr('Could not create a new recovery phrase. Please try again.'),
        );
      }
      return;
    }
    if (context.mounted) await showRecoveryPhrase(context, a);
  }

  Future<void> _delete(BuildContext context, AccountController a) async {
    final pw = await askOwnerProof(
      context,
      a,
      title: tr('Delete account?'),
      message: tr(
        'Your account and all associated data will be scheduled for deletion. You can cancel this within 30 days by signing back in. After 30 days, your account will be permanently deleted.',
      ),
      hint: tr('Enter your password to confirm'),
      action: tr('Delete account'),
      fieldKey: const ValueKey('delete-password'),
    );
    if (pw == null || !context.mounted) return;
    try {
      await a.deleteAccount(password: pw.isEmpty ? null : pw);
    } on Object catch (e) {
      if (context.mounted) {
        toast(
          context,
          _wrongPassword(e)
              ? tr('Password is incorrect')
              : tr('Something went wrong. Please try again.'),
        );
      }
    }
  }
}
