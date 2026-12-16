// SH: the share dialog, the notifications (invites) screen and the "Assigned to me" view, after
// atlas-todo's ShareDialog.tsx, NotificationsScreen and the assigned smart view.

import '../widgets/sheet.dart' show openOnce;

import 'package:material_ui/material_ui.dart';

import '../../core/grouping.dart';
import '../../core/strings.dart';
import '../../data/models.dart';
import '../../data/store.dart';

import 'package:atlas_client/api.dart' show ApiError, NetworkError;
import 'package:atlas_client/sharing.dart';

import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/task_row.dart';
import 'account.dart' show AccountScope, formatAgo;
import 'lists.dart';

String roleLabel(String role) => switch (role) {
  'owner' => tr('Owner'),
  'commenter' => tr('Commenter'),
  _ => tr('Editor'),
};

String describeShareError(Object e) => switch (e) {
  ShareError() => e.message,
  ApiError(code: 'already_member') => tr(
    'Already a member — change their role in the list below.',
  ),
  ApiError(status: 403) => tr('Only the project’s owner can do that.'),
  NetworkError() => tr('Can’t reach the server.'),
  _ => tr('Failed to invite'),
};

/// SH-8: open tasks assigned to this account, across shared projects.
class AssignedScreen extends StatelessWidget {
  const AssignedScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final tasks = store.assignedToMe;
    final groups = groupTasks(tasks, GroupBy.project, SortBy.due, store);
    return ListPage(
      title: tr('Assigned to me'),
      selectable: tasks,
      body: groups.isEmpty
          ? EmptyState(
              icon: Icons.person_outline,
              title: tr('Nothing assigned to you'),
              message: tr(
                'Tasks assigned to you in shared projects show up here.',
              ),
            )
          : GroupedTaskList(groups: groups, showProject: false),
    );
  }
}

/// SH-6: invitations to shared projects, to accept or decline.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});
  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  Future<List<Invite>>? _invites;
  final _busy = <String>{};

  SharingService? get _sharing => AccountScope.maybeOf(context)?.sharing;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _invites ??= _load();
  }

  Future<List<Invite>> _load() async => await _sharing?.invites() ?? const [];

  Future<void> _act(Invite i, bool accept) async {
    final s = _sharing;
    if (s == null) return;
    setState(() => _busy.add(i.projectId));
    try {
      if (accept) {
        await s.accept(i.projectId);
        if (mounted) {
          toast(
            context,
            i.name != null
                ? tr('Joined {{project}}', {'project': i.name!})
                : tr('Joined the shared project'),
          );
        }
      } else {
        await s.decline(i.projectId);
      }
    } on Object {
      if (mounted) {
        toast(
          context,
          accept
              ? tr('Couldn\'t accept the invitation')
              : tr('Couldn\'t decline the invitation'),
        );
      }
    }
    if (!mounted) return;
    setState(() {
      _busy.remove(i.projectId);
      _invites = _load();
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return ListPage(
      title: tr('Notifications'),
      body: _sharing == null
          ? EmptyState(
              icon: Icons.notifications_none,
              title: tr('No notifications'),
              message: tr(
                'Sign in to sync to receive invitations to shared projects.',
              ),
            )
          : FutureBuilder<List<Invite>>(
              future: _invites,
              builder: (context, snap) {
                if (snap.hasError) {
                  return EmptyState(
                    icon: Icons.cloud_off,
                    title: tr('Couldn\'t load notifications.'),
                  );
                }
                if (!snap.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final list = snap.data!;
                if (list.isEmpty) {
                  return EmptyState(
                    icon: Icons.notifications_none,
                    title: tr('No notifications'),
                    message: tr(
                      'Invitations to shared projects show up here, ready to accept or decline.',
                    ),
                  );
                }
                return ListView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  children: [
                    for (final i in list)
                      Container(
                        key: Key('invite-${i.projectId}'),
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: c.surface,
                          border: Border.all(color: c.border),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  i.name == null
                                      ? Icons.lock_outline
                                      : Icons.group_outlined,
                                  size: 18,
                                  color: c.muted,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    i.name ?? tr('A shared project'),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 15,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${tr('From {{inviter}}', {'inviter': i.inviter.isEmpty ? tr('Someone') : i.inviter})} · ${roleLabel(i.role)}'
                              '${i.invitedAt > 0 ? ' · ${formatAgo(DateTime.fromMillisecondsSinceEpoch(i.invitedAt))}' : ''}',
                              style: TextStyle(color: c.muted, fontSize: 13),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                TextButton(
                                  key: Key('decline-${i.projectId}'),
                                  onPressed: _busy.contains(i.projectId)
                                      ? null
                                      : () => _act(i, false),
                                  child: Text(tr('Decline')),
                                ),
                                const SizedBox(width: 8),
                                FilledButton(
                                  key: Key('accept-${i.projectId}'),
                                  onPressed: _busy.contains(i.projectId)
                                      ? null
                                      : () => _act(i, true),
                                  child: Text(tr('Accept')),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                  ],
                );
              },
            ),
    );
  }
}

/// SH-4: shares [p]: invite by email with a role, the members with their roles, key state and
/// safety numbers; owners change roles and remove members, others can leave.
Future<void> showShareDialog(BuildContext context, Project p) =>
    openOnce(context, 'share', () {
      final account = AccountScope.maybeOf(context);
      if (account?.sharing == null) {
        toast(context, tr('Sign in to sync to share projects.'));
        return Future.value();
      }
      return showDialog<void>(
        context: context,
        builder: (_) => AccountScope(
          account: account!,
          child: _ShareDialog(project: p),
        ),
      );
    });

class _ShareDialog extends StatefulWidget {
  const _ShareDialog({required this.project});
  final Project project;
  @override
  State<_ShareDialog> createState() => _ShareDialogState();
}

class _ShareDialogState extends State<_ShareDialog> {
  final _email = TextEditingController();
  String _role = 'editor';
  bool _busy = false;
  String? _error;
  List<Member>? _members;
  final _numbers = <String, String?>{};
  String? _showing;

  SharingService? get _s => AccountScope.maybeOf(context)?.sharing;
  String get _pid => widget.project.id;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _reload());
  }

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    if (!mounted) return;
    final s = _s;
    if (s == null) return;
    try {
      final m = await s.members(_pid);
      if (mounted) setState(() => _members = m);
    } on ApiError catch (e) {
      // Not shared yet: nobody but this account.
      if (mounted) {
        setState(
          () => _members = e.status == 404 || e.status == 403
              ? const []
              : _members ?? const [],
        );
      }
    } on Object {
      if (mounted) setState(() => _members ??= const []);
    }
  }

  Future<bool> _run(Future<void> Function() f) async {
    if (!mounted) return false;
    setState(() {
      _busy = true;
      _error = null;
    });
    var ok = false;
    try {
      await f();
      ok = true;
      if (mounted) await _reload();
    } on Object catch (e) {
      if (mounted) setState(() => _error = describeShareError(e));
    }
    if (mounted) setState(() => _busy = false);
    return ok;
  }

  /// SH-10: takes over the project, confirmed.
  Future<void> _claim() async {
    final ok = await confirm(
      context,
      title: tr('Become owner'),
      message: tr(
        'Are you sure you want to take over ownership of this project?',
      ),
      action: tr('Become owner'),
    );
    if (!ok || !mounted) return;
    final s = _s;
    if (s == null) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (await _run(() => s.claimOwnership(_pid))) {
      messenger?.showSnackBar(
        SnackBar(content: Text(tr('You are now the owner of this project'))),
      );
    }
  }

  Future<void> _invite() async {
    final email = _email.text.trim();
    if (!email.contains('@')) return;
    final s = _s;
    if (s == null) return;
    final p = widget.project;
    await _run(() async {
      await s.invite(
        _pid,
        email,
        _role,
        preview: {
          'name': p.name,
          'icon': p.icon,
          'color': p.color,
          'kind': p.kind,
        },
      );
      _email.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final s = _s;
    if (s == null) return const SizedBox.shrink();
    final me = s.userId;
    final members = _members;
    final myRole =
        members?.where((m) => m.userId == me).firstOrNull?.role ?? 'owner';
    final owner = myRole == 'owner';
    // SH-10: every active owner's account is scheduled for deletion.
    final owners = (members ?? const <Member>[]).where(
      (m) => m.role == 'owner' && m.state == 'active',
    );
    final orphaned =
        owners.isNotEmpty && owners.every((m) => m.deletionScheduled);
    final canClaim =
        orphaned &&
        !owner &&
        members!.any((m) => m.userId == me && m.state == 'active');
    return AlertDialog(
      title: Text(tr('Share “{{name}}”', {'name': widget.project.name})),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (owner) ...[
                Text(
                  tr('Invite by email'),
                  style: TextStyle(color: c.muted, fontSize: 13),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const Key('share-email'),
                        controller: _email,
                        keyboardType: TextInputType.emailAddress,
                        decoration: const InputDecoration(
                          hintText: 'teammate@example.com',
                        ),
                        onSubmitted: (_) => _invite(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    DropdownButton<String>(
                      key: const Key('share-role'),
                      value: _role,
                      items: [
                        for (final r in ['editor', 'commenter'])
                          DropdownMenuItem(value: r, child: Text(roleLabel(r))),
                      ],
                      onChanged: (v) => setState(() => _role = v ?? 'editor'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton(
                    key: const Key('share-invite'),
                    onPressed: _busy ? null : _invite,
                    child: Text(tr('Send invite')),
                  ),
                ),
              ],
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    _error!,
                    key: const Key('share-error'),
                    style: TextStyle(color: c.danger),
                  ),
                ),
              if (orphaned)
                Container(
                  key: const Key('share-owner-deletion'),
                  margin: const EdgeInsets.only(top: 8),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    border: Border.all(color: c.border),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.error_outline, size: 18, color: c.danger),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          tr(
                            'The project owner’s account is scheduled for deletion.',
                          ),
                          style: const TextStyle(fontSize: 13),
                        ),
                      ),
                      if (canClaim)
                        TextButton(
                          key: const Key('share-claim'),
                          onPressed: _busy ? null : _claim,
                          child: Text(tr('Become owner')),
                        ),
                    ],
                  ),
                ),
              const SizedBox(height: 14),
              if (members == null)
                const Center(child: CircularProgressIndicator())
              else
                for (final m in members.where((m) => m.state != 'removed'))
                  _memberRow(s, m, me, owner),
            ],
          ),
        ),
      ),
      actions: [
        if (!owner && members != null && members.isNotEmpty)
          TextButton(
            key: const Key('share-leave'),
            onPressed: _busy
                ? null
                : () async {
                    final ok = await confirm(
                      context,
                      title: tr('Leave this project?'),
                      message: tr('You lose access until invited again.'),
                    );
                    if (!ok || !mounted) return;
                    final cur = _s;
                    if (cur == null) return;
                    final left = await _run(() => cur.remove(_pid, me));
                    if (left && context.mounted) Navigator.pop(context);
                  },
            child: Text(tr('Leave project'), style: TextStyle(color: c.danger)),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('Done')),
        ),
      ],
    );
  }

  Widget _memberRow(SharingService s, Member m, String me, bool owner) {
    final c = context.c;
    final self = m.userId == me;
    final verified = s.trust.verified(m.userId);
    return Container(
      key: Key('member-${m.userId}'),
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 14,
                child: Text(
                  m.name.isEmpty ? '?' : m.name[0].toUpperCase(),
                  style: const TextStyle(fontSize: 13),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${m.name}${self ? ' (${tr('You')})' : ''}${m.state == 'pending' ? ' ${tr('(pending)')}' : ''}',
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (!self && !m.hasKey && m.role != 'owner')
                      Text(
                        tr('Key pending'),
                        style: TextStyle(color: c.muted, fontSize: 12),
                      ),
                    if (verified != null)
                      Text(
                        tr('Verified'),
                        style: TextStyle(color: c.muted, fontSize: 12),
                      ),
                  ],
                ),
              ),
              if (owner && !self && m.role != 'owner')
                DropdownButton<String>(
                  key: Key('role-${m.userId}'),
                  value: m.role,
                  items: [
                    for (final r in ['editor', 'commenter'])
                      DropdownMenuItem(value: r, child: Text(roleLabel(r))),
                  ],
                  onChanged: _busy
                      ? null
                      : (v) => v == null || v == m.role
                            ? null
                            : _run(() => s.setRole(_pid, m.userId, v)),
                )
              else
                Text(roleLabel(m.role), style: TextStyle(color: c.muted)),
              if (!self)
                IconButton(
                  key: Key('safety-${m.userId}'),
                  tooltip: tr('Safety number'),
                  icon: const Icon(Icons.verified_user_outlined, size: 18),
                  onPressed: () async {
                    if (_showing == m.userId) {
                      return setState(() => _showing = null);
                    }
                    final n = await s.safetyNumberWith(m.raw);
                    if (mounted) {
                      setState(() {
                        _numbers[m.userId] = n;
                        _showing = m.userId;
                      });
                    }
                  },
                ),
              if (owner && !self && !m.hasKey && m.role != 'owner')
                IconButton(
                  key: Key('retry-${m.userId}'),
                  tooltip: tr('Retry sending the key'),
                  icon: const Icon(Icons.key_outlined, size: 18),
                  onPressed: _busy
                      ? null
                      : () => _run(() => s.redeliver(_pid, m)),
                ),
              if (owner && !self && m.role != 'owner')
                IconButton(
                  key: Key('remove-${m.userId}'),
                  tooltip: tr('Remove'),
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: _busy
                      ? null
                      : () => _run(() => s.remove(_pid, m.userId)),
                ),
            ],
          ),
          if (_showing == m.userId) _safety(s, m),
        ],
      ),
    );
  }

  Widget _safety(SharingService s, Member m) {
    final c = context.c;
    final n = _numbers[m.userId];
    if (n == null) {
      return Padding(
        padding: const EdgeInsets.only(left: 38, top: 4),
        child: Text(
          tr(
            'No safety number yet: it appears once you and {{name}} have both opened an up-to-date version of the app.',
            {'name': m.name},
          ),
          style: TextStyle(color: c.muted, fontSize: 12.5),
        ),
      );
    }
    final groups = [
      for (var i = 0; i < n.length; i += 5)
        n.substring(i, (i + 5).clamp(0, n.length)),
    ];
    final verified = s.trust.verified(m.userId) == n;
    return Padding(
      padding: const EdgeInsets.only(left: 38, top: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SelectableText(
            groups.join(' '),
            key: Key('safety-number-${m.userId}'),
            style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
          ),
          const SizedBox(height: 4),
          Text(
            tr(
              'Compare these numbers with {{name}} in person or on a call. If they match on both screens, nobody has swapped your encryption keys.',
              {'name': m.name},
            ),
            style: TextStyle(color: c.muted, fontSize: 12.5),
          ),
          TextButton(
            onPressed: () =>
                setState(() => s.markVerified(m.userId, verified ? null : n)),
            child: Text(
              verified ? tr('Remove verification') : tr('Mark as verified'),
            ),
          ),
        ],
      ),
    );
  }
}
