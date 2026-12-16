// AD-1…4: the instance's admin tools (after the original's admin panel), straight on the server's
// `/admin/*` routes: error reports, users, and the instance's signups, invites, activity limit and
// audit log.

import 'dart:async';
import 'dart:convert';

import 'package:atlas_client/api.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/activity.dart' show activityRetentionChoices;
import '../../core/format.dart';
import '../../core/strings.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// A call to the server as the signed-in admin: method, path (with its query) and a JSON body.
typedef AdminRequest = Future<Object?> Function(
  String method,
  String path, [
  Object? body,
]);

enum _Tab { reports, users, instance }

class AdminPanel extends StatefulWidget {
  const AdminPanel({super.key, required this.request, required this.server});
  final AdminRequest request;

  /// The server's address, which invite links point at (SY-A-1b).
  final String server;

  @override
  State<AdminPanel> createState() => _AdminPanelState();
}

class _AdminPanelState extends State<AdminPanel> {
  _Tab _tab = _Tab.reports;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Align(
        alignment: Alignment.centerLeft,
        child: Segmented<_Tab>(
          value: _tab,
          options: [
            (_Tab.reports, tr('Error reports')),
            (_Tab.users, tr('Users')),
            (_Tab.instance, tr('Instance')),
          ],
          onChanged: (t) => setState(() => _tab = t),
        ),
      ),
      const SizedBox(height: 12),
      switch (_tab) {
        _Tab.reports => _Reports(widget.request),
        _Tab.users => _Users(widget.request),
        _Tab.instance => _Instance(widget.request, widget.server),
      },
    ],
  );
}

String _when(Object? ms) =>
    ms is num ? formatDue(ms.toInt(), withTime: true) : tr('Never');

List<Map> _rows(Object? v) => v is List ? v.whereType<Map>().toList() : [];

/// A bordered card of rows, as Settings draws them.
class _Card extends StatelessWidget {
  const _Card(this.children, {this.title, this.trailing});
  final String? title;
  final Widget? trailing;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        border: Border.all(color: c.border),
        borderRadius: BorderRadius.circular(14),
      ),
      // HV-1: a row's hover keeps to the card's rounded corners.
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(13),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 10, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        title!,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    ?trailing,
                  ],
                ),
              ),
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) Divider(height: 1, color: c.divider),
              children[i],
            ],
          ],
        ),
      ),
    );
  }
}

/// A row: a title, lines under it, and a control at the right edge.
class _Line extends StatelessWidget {
  const _Line(this.title, {this.lines = const [], this.trailing, this.onTap});
  final Widget title;
  final List<String> lines;
  final Widget? trailing;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DefaultTextStyle.merge(
                    style: const TextStyle(fontSize: 15),
                    child: title,
                  ),
                  for (final l in lines)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        l,
                        style: TextStyle(color: c.faint, fontSize: 12.5),
                      ),
                    ),
                ],
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 12), trailing!],
          ],
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(16),
    child: Text(text, style: TextStyle(color: context.c.faint)),
  );
}

// ─── Error reports (AD-2) ──────────────────────────────────────────────────

class _Reports extends StatefulWidget {
  const _Reports(this.request);
  final AdminRequest request;
  @override
  State<_Reports> createState() => _ReportsState();
}

class _ReportsState extends State<_Reports> {
  /// false: unresolved; true: resolved; null: all.
  bool? _resolved = false;
  List<Map>? _list;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  String get _filter => _resolved == null ? '' : '?resolved=$_resolved';

  Future<void> _load() async {
    if (!mounted) return;
    setState(() => _failed = false);
    try {
      final r = _rows(
        await widget.request(
          'GET',
          '/admin/reports$_filter${_resolved == null ? '?' : '&'}limit=100',
        ),
      );
      if (mounted) setState(() => _list = r);
    } on Object {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _clear() async {
    final n = _list?.length ?? 0;
    if (!await confirm(
      context,
      title: tr('Clear all incidents?'),
      message: _resolved == false
          ? trn(
              'Permanently delete {{count}} unresolved incident report? Resolved reports are kept. This cannot be undone.',
              'Permanently delete all {{count}} unresolved incident reports? Resolved reports are kept. This cannot be undone.',
              n,
            )
          : trn(
              'Are you sure you want to permanently delete {{count}} incident report? This action cannot be undone.',
              'Are you sure you want to permanently delete all {{count}} incident reports? This action cannot be undone.',
              n,
            ),
      action: tr('Clear all'),
    )) {
      return;
    }
    if (!mounted) return;
    try {
      final r = await widget.request('DELETE', '/admin/reports$_filter');
      final deleted = r is Map ? (r['deleted'] as num?)?.toInt() ?? n : n;
      if (mounted) {
        toast(
          context,
          trn(
            '{{count}} incident report deleted',
            '{{count}} incident reports deleted',
            deleted,
          ),
        );
      }
    } on Object {
      if (mounted) toast(context, tr('The change was refused'));
    }
    if (!mounted) return;
    await _load();
  }

  Future<void> _open(Map summary) async {
    final changed = await showDialog<bool>(
      context: context,
      builder: (_) => _ReportDialog(widget.request, '${summary['id']}'),
    );
    if (changed == true && mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final list = _list;
    return _Card(
      title: tr('Error reports'),
      trailing: list != null && list.isNotEmpty
          ? TextButton(
              style: TextButton.styleFrom(foregroundColor: context.c.danger),
              onPressed: _clear,
              child: Text(tr('Clear all')),
            )
          : null,
      [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Segmented<int>(
              value: switch (_resolved) {
                false => 0,
                true => 1,
                null => 2,
              },
              options: [
                (0, tr('Unresolved')),
                (1, tr('Resolved')),
                (2, tr('All')),
              ],
              onChanged: (v) {
                setState(() {
                  _resolved = switch (v) {
                    0 => false,
                    1 => true,
                    _ => null,
                  };
                  _list = null;
                });
                _load();
              },
            ),
          ),
        ),
        if (_failed)
          _Message(tr('Could not load reports'))
        else if (list == null)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (list.isEmpty)
          _Message(tr('No reports'))
        else
          for (final r in list)
            _Line(
              Text(
                '${r['message']}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              lines: [
                [
                  '${r['kind']}',
                  '${r['platform']} ${r['app_version']}',
                  (r['user_email'] as String?) ?? tr('Not signed in'),
                  _when(r['occurred_at_ms']),
                  if (r['resolved_at_ms'] != null) tr('Resolved'),
                ].join(' · '),
              ],
              onTap: () => _open(r),
            ),
      ],
    );
  }
}

class _ReportDialog extends StatefulWidget {
  const _ReportDialog(this.request, this.id);
  final AdminRequest request;
  final String id;
  @override
  State<_ReportDialog> createState() => _ReportDialogState();
}

class _ReportDialogState extends State<_ReportDialog> {
  Map? _r;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    widget
        .request('GET', '/admin/reports/${widget.id}')
        .then(
          (r) {
            if (mounted) setState(() => _r = r is Map ? r : null);
          },
          onError: (_) {
            if (mounted) setState(() => _failed = true);
          },
        );
  }

  Future<bool> _act(Future<Object?> Function() call) async {
    try {
      await call();
      if (mounted) Navigator.pop(context, true);
      return true;
    } on Object {
      if (mounted) toast(context, tr('The change was refused'));
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = _r;
    final c = context.c;
    const mono = TextStyle(fontFamily: 'monospace', fontSize: 12);
    Widget label(String s) => Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 4),
      child: Text(
        s,
        style: TextStyle(fontWeight: FontWeight.w600, color: c.muted),
      ),
    );
    const pretty = JsonEncoder.withIndent('  ');
    final resolved = r?['resolved_at_ms'] != null;
    return AlertDialog(
      title: Text(tr('Report')),
      content: SizedBox(
        width: 560,
        child: _failed
            ? Text(tr('Could not load reports'))
            : r == null
            ? const Center(child: CircularProgressIndicator())
            : SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SelectableText('${r['message']}'),
                    label(tr('Reported by')),
                    Text((r['user_email'] as String?) ?? tr('Not signed in')),
                    label(tr('Happened')),
                    Text(
                      '${_when(r['occurred_at_ms'])} · ${r['platform']} '
                      '${r['os_version'] ?? ''} · ${r['app_version']}'
                      '${r['route'] == null ? '' : ' · ${r['route']}'}',
                    ),
                    if ('${r['description'] ?? ''}'.isNotEmpty) ...[
                      label(tr('Description')),
                      SelectableText('${r['description']}'),
                    ],
                    if ('${r['stack'] ?? ''}'.isNotEmpty) ...[
                      label(tr('Stack')),
                      SelectableText('${r['stack']}', style: mono),
                    ],
                    if (_rows(r['breadcrumbs']).isNotEmpty) ...[
                      label(tr('Recent actions')),
                      for (final b in _rows(r['breadcrumbs']))
                        SelectableText(jsonEncode(b), style: mono),
                    ],
                    if (r['diagnostics'] is Map &&
                        (r['diagnostics'] as Map).isNotEmpty) ...[
                      label(tr('Details')),
                      SelectableText(
                        pretty.convert(r['diagnostics']),
                        style: mono,
                      ),
                    ],
                  ],
                ),
              ),
      ),
      actions: r == null
          ? [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(tr('Close')),
              ),
            ]
          : [
              TextButton(
                style: TextButton.styleFrom(foregroundColor: c.danger),
                onPressed: () async {
                  final messenger = ScaffoldMessenger.maybeOf(context);
                  if (await confirm(
                    context,
                    title: tr('Delete incident report?'),
                    message: tr(
                      'Are you sure you want to permanently delete this incident report?',
                    ),
                    action: tr('Delete incident'),
                  )) {
                    final ok = await _act(
                      () => widget.request(
                        'DELETE',
                        '/admin/reports/${widget.id}',
                      ),
                    );
                    if (ok) {
                      messenger?.showSnackBar(
                        SnackBar(content: Text(tr('Incident report deleted'))),
                      );
                    }
                  }
                },
                child: Text(tr('Delete incident')),
              ),
              TextButton(
                onPressed: () async {
                  await Clipboard.setData(
                    ClipboardData(text: pretty.convert(r)),
                  );
                  if (context.mounted) toast(context, tr('Copied'));
                },
                child: Text(tr('Copy report')),
              ),
              FilledButton(
                onPressed: () => _act(
                  () => widget.request('PATCH', '/admin/reports/${widget.id}', {
                    'resolved': !resolved,
                  }),
                ),
                child: Text(resolved ? tr('Reopen') : tr('Mark resolved')),
              ),
            ],
    );
  }
}

// ─── Users (AD-3) ──────────────────────────────────────────────────────────

class _Users extends StatefulWidget {
  const _Users(this.request);
  final AdminRequest request;
  @override
  State<_Users> createState() => _UsersState();
}

class _UsersState extends State<_Users> {
  final _search = TextEditingController();
  Timer? _debounce;
  List<Map>? _list;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    final q = _search.text.trim();
    setState(() => _failed = false);
    try {
      final r = _rows(
        await widget.request(
          'GET',
          '/admin/users?limit=100${q.isEmpty ? '' : '&search=${Uri.encodeQueryComponent(q)}'}',
        ),
      );
      if (mounted && q == _search.text.trim()) setState(() => _list = r);
    } on Object {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _do(
    Map u,
    String title,
    String message,
    String action,
    Future<Object?> Function() call,
    String done,
  ) async {
    if (!await confirm(
      context,
      title: title,
      message: message,
      action: action,
    )) {
      return;
    }
    if (!mounted) return;
    try {
      await call();
      if (mounted) toast(context, done);
    } on ApiError {
      if (mounted) toast(context, tr('The change was refused'));
    } on Object {
      if (mounted) toast(context, tr('The change was refused'));
    }
    if (!mounted) return;
    await _load();
  }

  void _menu(Map u, String choice) {
    final id = '${u['id']}';
    final email = {'email': '${u['email']}'};
    Future<Object?> patch(Map body) =>
        widget.request('PATCH', '/admin/users/$id', body);
    switch (choice) {
      case 'promote':
        _do(
          u,
          tr('Make this account an admin?'),
          tr(
            '{{email}} will be able to manage every account, invite and report on this instance.',
            email,
          ),
          tr('Make admin'),
          () => patch({'is_admin': true}),
          tr('The account is now an admin'),
        );
      case 'demote':
        _do(
          u,
          tr('Remove admin rights?'),
          tr('{{email}} will lose access to the admin panel.', email),
          tr('Remove admin'),
          () => patch({'is_admin': false}),
          tr('Admin rights removed'),
        );
      case 'disable':
        _do(
          u,
          tr('Disable this account?'),
          tr(
            '{{email}} will not be able to sign in or sync until the account is enabled again.',
            email,
          ),
          tr('Disable account'),
          () => patch({'disabled': true}),
          tr('The account is disabled'),
        );
      case 'enable':
        _do(
          u,
          tr('Enable account'),
          '${u['email']}',
          tr('Enable account'),
          () => patch({'disabled': false}),
          tr('The account is enabled again'),
        );
      case 'logout':
        _do(
          u,
          tr('Sign out every device?'),
          tr(
            '{{email}} will be signed out on all devices and has to sign in again.',
            email,
          ),
          tr('Sign out devices'),
          () => widget.request('POST', '/admin/users/$id/logout'),
          tr('All devices signed out'),
        );
      case 'delete':
        _do(
          u,
          tr('Delete this account?'),
          tr(
            '{{email}} will be scheduled for deletion in 30 days and signed out everywhere. They can still restore it themselves during that window. Schedule it?',
            email,
          ),
          tr('Delete account'),
          () => widget.request('DELETE', '/admin/users/$id'),
          tr('Deletion scheduled in 30 days'),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final list = _list;
    return _Card(title: tr('Users'), [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
        child: TextField(
          controller: _search,
          decoration: InputDecoration(
            hintText: tr('Search users'),
            prefixIcon: const Icon(Icons.search, size: 20),
            isDense: true,
          ),
          onChanged: (_) {
            _debounce?.cancel();
            _debounce = Timer(const Duration(milliseconds: 300), _load);
          },
        ),
      ),
      if (_failed)
        _Message(tr('Could not load the accounts'))
      else if (list == null)
        const Padding(
          padding: EdgeInsets.all(16),
          child: Center(child: CircularProgressIndicator()),
        )
      else if (list.isEmpty)
        _Message(
          _search.text.trim().isEmpty
              ? tr('No users yet')
              : tr('No users match'),
        )
      else
        for (final u in list)
          _Line(
            Wrap(
              spacing: 6,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('${u['email']}'),
                if (u['is_admin'] == true) Pill(child: Text(tr('Admin'))),
                if (u['disabled'] == true)
                  Pill(
                    color: c.danger.withValues(alpha: 0.15),
                    child: Text(tr('Disabled')),
                  ),
                if (u['deletion_scheduled'] == true)
                  Pill(
                    color: c.danger.withValues(alpha: 0.15),
                    child: Text(
                      u['deletion_days_remaining'] is num
                          ? trn(
                              'Deletes in {{count}} day',
                              'Deletes in {{count}} days',
                              (u['deletion_days_remaining'] as num).toInt(),
                            )
                          : tr('Pending deletion'),
                    ),
                  ),
              ],
            ),
            lines: [
              if ('${u['display_name'] ?? ''}'.isNotEmpty)
                '${u['display_name']}',
              '${tr('Joined')} ${_when(u['created_at_ms'])} · '
                  '${tr('Last sign-in')} ${_when(u['last_login_at_ms'])}',
              if (u['managed_by_env'] == true)
                tr(
                  'Admin rights for this account are set in the server configuration, so they cannot be changed here.',
                ),
            ],
            trailing: MenuBtn<String>(
              key: ValueKey('admin-user-${u['id']}'),
              tooltip: tr('More'),
              icon: Icons.more_horiz,
              onSelected: (v) => _menu(u, v),
              itemBuilder: (_) => [
                if (u['managed_by_env'] != true)
                  u['is_admin'] == true
                      ? PopupMenuItem(
                          value: 'demote',
                          child: Text(tr('Remove admin')),
                        )
                      : PopupMenuItem(
                          value: 'promote',
                          child: Text(tr('Make admin')),
                        ),
                u['disabled'] == true
                    ? PopupMenuItem(
                        value: 'enable',
                        child: Text(tr('Enable account')),
                      )
                    : PopupMenuItem(
                        value: 'disable',
                        child: Text(tr('Disable account')),
                      ),
                PopupMenuItem(
                  value: 'logout',
                  child: Text(tr('Sign out devices')),
                ),
                if (u['deletion_scheduled'] != true)
                  PopupMenuItem(
                    value: 'delete',
                    child: Text(
                      tr('Delete account'),
                      style: TextStyle(color: c.danger),
                    ),
                  ),
              ],
            ),
          ),
    ]);
  }
}

// ─── Instance (AD-4) ───────────────────────────────────────────────────────

class _Instance extends StatefulWidget {
  const _Instance(this.request, this.server);
  final AdminRequest request;
  final String server;
  @override
  State<_Instance> createState() => _InstanceState();
}

class _InstanceState extends State<_Instance> {
  Map? _settings;
  List<Map>? _invites;
  List<Map>? _audit;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() => _failed = false);
    try {
      final s = await widget.request('GET', '/admin/settings');
      final i = _rows(await widget.request('GET', '/admin/invites?limit=100'));
      final a = _rows(await widget.request('GET', '/admin/audit?limit=50'));
      if (mounted) {
        setState(() {
          _settings = s is Map ? s : const {};
          _invites = i;
          _audit = a;
        });
      }
    } on Object {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _patch(Map<String, Object?> body) async {
    try {
      final s = await widget.request('PATCH', '/admin/settings', body);
      if (mounted && s is Map) setState(() => _settings = s);
      final a = _rows(await widget.request('GET', '/admin/audit?limit=50'));
      if (mounted) setState(() => _audit = a);
    } on Object {
      if (mounted) toast(context, tr('The change was refused'));
    }
  }

  String get _base => widget.server
      .replaceAll(RegExp(r'/+$'), '')
      .replaceAll(RegExp(r'/api$'), '');

  Future<void> _newInvite() async {
    final Map invite;
    try {
      final r = await widget.request('POST', '/admin/invites', {
        'days_valid': 7,
      });
      if (r is! Map) throw StateError('no invite');
      invite = r;
    } on Object {
      if (mounted) toast(context, tr('The change was refused'));
      return;
    }
    if (!mounted) return;
    await _load();
    if (!mounted) return;
    final link = '$_base/signup?invite=${invite['code']}';
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        key: const ValueKey('admin-invite-created'),
        title: Text(tr('Invite created')),
        content: SizedBox(
          width: 460,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                tr(
                  'One person can now sign up with this link, even while signup is closed. It works once and expires {{expires}}.',
                  {'expires': _when(invite['expires_at_ms'])},
                ),
              ),
              const SizedBox(height: 12),
              SelectableText(
                link,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
              ),
              const SizedBox(height: 8),
              Text(
                tr('The link is shown only now. Copy it before closing this.'),
                style: TextStyle(color: ctx.c.faint, fontSize: 12.5),
              ),
            ],
          ),
        ),
        actions: [
          TextButton.icon(
            icon: const Icon(Icons.copy, size: 16),
            label: Text(tr('Copy link')),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: link));
              if (ctx.mounted) toast(ctx, tr('Invite link copied'));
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

  Future<void> _revoke(Map i) async {
    try {
      await widget.request('DELETE', '/admin/invites/${i['id']}');
      if (mounted) toast(context, tr('Invite revoked'));
    } on Object {
      if (mounted) toast(context, tr('The change was refused'));
    }
    if (!mounted) return;
    await _load();
  }

  static String _action(String a) => switch (a) {
    'report.resolve' => tr('Resolved a report'),
    'report.reopen' => tr('Reopened a report'),
    'report.delete' => tr('Deleted a report'),
    'report.delete_all' => tr('Cleared reports'),
    'user.purge' => tr('Purged account'),
    'user.promote' => tr('Made admin'),
    'user.demote' => tr('Removed admin'),
    'user.disable' => tr('Disabled account'),
    'user.enable' => tr('Enabled account'),
    'user.force_logout' => tr('Signed out devices'),
    'user.delete' => tr('Scheduled account deletion'),
    'invite.create' => tr('Created signup invite'),
    'invite.revoke' => tr('Revoked signup invite'),
    'settings.update' => tr('Changed instance settings'),
    _ => a,
  };

  @override
  Widget build(BuildContext context) {
    if (_failed) return _Message(tr('Could not load the instance settings'));
    final s = _settings;
    if (s == null) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final pending = [
      for (final i in _invites ?? const <Map>[])
        if (i['used_at_ms'] == null &&
            i['revoked_at_ms'] == null &&
            ((i['expires_at_ms'] as num?) ?? 0) > now)
          i,
    ];
    final keep = (s['activity_retention_days'] as num?)?.toInt() ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Card(title: tr('Signups'), [
          _Line(
            Text(tr('Allow new signups')),
            lines: [
              tr(
                'When off, only someone with a signup invite can create an account.',
              ),
            ],
            trailing: Semantics(
              label: tr('Allow new signups'),
              child: Switch(
                value: s['signup_enabled'] == true,
                onChanged: (v) => _patch({'signup_enabled': v}),
              ),
            ),
          ),
          _Line(
            Text(tr('Delete activity after')),
            lines: [
              tr(
                'Applies to every account: the apps delete their user\'s activity entries older than this. Activity is end-to-end encrypted, so the server cannot delete it itself.',
              ),
            ],
            trailing: DropdownButton<int>(
              key: const ValueKey('admin-retention'),
              value: keep,
              underline: const SizedBox(),
              borderRadius: BorderRadius.circular(10),
              items: [
                for (final d in {...activityRetentionChoices, keep})
                  DropdownMenuItem(
                    value: d,
                    child: Text(
                      d == 0 ? tr('Never') : tr('{{days}} days', {'days': d}),
                    ),
                  ),
              ],
              onChanged: (v) =>
                  v == null ? null : _patch({'activity_retention_days': v}),
            ),
          ),
        ]),
        _Card(
          title: tr('Signup invites'),
          trailing: TextButton.icon(
            icon: const Icon(Icons.add, size: 18),
            label: Text(tr('New invite')),
            onPressed: _newInvite,
          ),
          [
            if (pending.isEmpty)
              _Message(tr('No pending invites'))
            else
              for (final i in pending)
                _Line(
                  Text(
                    tr('Created {{created}} · expires {{expires}}', {
                      'created': _when(i['created_at_ms']),
                      'expires': _when(i['expires_at_ms']),
                    }),
                  ),
                  trailing: TextButton(
                    onPressed: () => _revoke(i),
                    child: Text(tr('Revoke')),
                  ),
                ),
          ],
        ),
        _Card(title: tr('Admin activity'), [
          if ((_audit ?? const []).isEmpty)
            _Message(tr('No admin activity yet'))
          else
            for (final a in _audit!)
              _Line(
                Text(_action('${a['action']}')),
                lines: [
                  [
                    (a['actor_email'] as String?) ?? tr('System'),
                    if (a['target_email'] != null) '→ ${a['target_email']}',
                    _when(a['created_at_ms']),
                  ].join(' '),
                ],
              ),
        ]),
      ],
    );
  }
}
