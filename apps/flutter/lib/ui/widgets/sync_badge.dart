// SY-U-1…7: the sync badge in the sidebar's footer (and the phone Menu sheet), and the Sync details
// it opens. After the original's SyncStatusBadge and SyncDetails.

import 'package:atlas_client/api.dart' show NetworkError;
import 'package:atlas_client/engine.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/strings.dart';
import '../../sync/account_controller.dart';
import '../nav.dart';
import '../screens/account.dart';
import '../theme.dart';
import 'common.dart';
import 'sheet.dart';

/// SY-U-1: the badge's one word for [s].
String syncStatusWord(SyncStatus s) => switch (s) {
  SyncStatus.local => tr('Local'),
  SyncStatus.syncing => tr('Syncing…'),
  SyncStatus.offline => tr('Offline'),
  SyncStatus.unreachable => tr('Unreachable'),
  SyncStatus.slow => tr('Slow'),
  SyncStatus.updateRequired => tr('Update needed'),
  SyncStatus.error => tr('Sync error'),
  SyncStatus.synced => tr('Synced'),
};

/// What the badge shows: a colour (null: the spinning icon) and one word.
(Color?, String) _state(BuildContext context, AccountController? account) {
  final c = context.c;
  const amber = Color(0xFFF59E0B);
  final s = account?.syncStatus ?? SyncStatus.local;
  final color = switch (s) {
    SyncStatus.local => c.faint,
    SyncStatus.syncing => null,
    SyncStatus.offline || SyncStatus.unreachable => c.danger,
    SyncStatus.updateRequired => c.danger,
    SyncStatus.slow || SyncStatus.error => amber,
    SyncStatus.synced => c.success,
  };
  return (color, syncStatusWord(s));
}

Widget _mark(Color? color) => color == null
    ? const SizedBox(
        width: 10,
        height: 10,
        child: CircularProgressIndicator(strokeWidth: 1.6),
      )
    : Dot(color, size: 8);

/// SY-U-1: a dot and one word (the dot alone when [collapsed]); a tap opens [showSyncDetails].
class SyncBadge extends StatelessWidget {
  const SyncBadge({super.key, this.collapsed = false});
  final bool collapsed;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final account = AccountScope.maybeOf(context);
    final (color, word) = _state(context, account);
    final pending = account?.signedIn == true
        ? account!.engine?.pending ?? 0
        : 0;
    return Tooltip(
      message: tr('Sync details'),
      // HV-3: it lights up like the sidebar's rows, so it reads as something to click.
      child: Hover(
        cursor: SystemMouseCursors.click,
        builder: (_, h) => GestureDetector(
          key: const ValueKey('sync-badge'),
          behavior: HitTestBehavior.opaque,
          onTap: () => showSyncDetails(context),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            decoration: BoxDecoration(
              color: h ? c.hover : c.hover.withValues(alpha: 0),
              borderRadius: BorderRadius.circular(8),
            ),
            // HV-3: the highlight hugs the dot and the word, evenly; shifted so the dot sits
            // under the menu's icons (their centre is 12 + 21 / 2 px in).
            margin: EdgeInsets.only(left: collapsed ? 0 : 7.5),
            padding: EdgeInsets.symmetric(
              horizontal: collapsed ? 0 : 10,
              vertical: 7,
            ),
            child: Row(
              mainAxisSize: collapsed ? MainAxisSize.max : MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(
                  width: collapsed ? 21 : 10,
                  child: Center(child: _mark(color)),
                ),
                if (!collapsed) ...[
                  // The word lines up with the menu's labels (14 px after a 21 px icon slot).
                  const SizedBox(width: 19.5),
                  Text(word, style: TextStyle(color: c.muted, fontSize: 12)),
                  if (pending > 0) ...[
                    const SizedBox(width: 6),
                    Container(
                      key: const ValueKey('sync-pending'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: c.selected,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '$pending',
                        style: TextStyle(color: c.muted, fontSize: 11),
                      ),
                    ),
                  ],
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// SY-U-2: the status, account, server, last sync, waiting changes and last error, with Sync now;
/// without an account, what that means and the way to one. A dialog, a sheet on phones.
Future<void> showSyncDetails(BuildContext context) {
  final nav = Nav.of(context);
  // AccountScope sits above the app's navigator, so the dialog or sheet sees the account too.
  Widget body(BuildContext ctx) => _SyncDetails(
    // SY-U-2: closes this and whatever it was opened over (the phone's Menu), so Settings shows.
    goSettings: () {
      Navigator.of(ctx).popUntil((r) => r is! PopupRoute);
      nav.go(const Destination(DestKind.settings));
    },
  );
  return openOnce(
    context,
    'sync-details',
    () => isPhone(context)
        ? showSheet<void>(
            context: context,
            isScrollControlled: true,
            builder: (ctx) => SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                child: body(ctx),
              ),
            ),
          )
        : showDialog<void>(
            context: context,
            builder: (ctx) => Dialog(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: body(ctx),
                ),
              ),
            ),
          ),
  );
}

class _SyncDetails extends StatelessWidget {
  const _SyncDetails({required this.goSettings});
  final VoidCallback goSettings;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final account = AccountScope.maybeOf(context);
    final signedIn = account?.signedIn == true;
    final engine = signedIn ? account!.engine : null;
    final (color, word) = _state(context, account);

    Widget row(String label, String value, {Key? key}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(label, style: TextStyle(color: c.muted, fontSize: 13)),
          ),
          Expanded(
            child: Text(key: key, value, style: const TextStyle(fontSize: 13)),
          ),
        ],
      ),
    );

    // Notices (SY-U-3…6) can make it taller than the screen: it scrolls.
    return SingleChildScrollView(
      child: _column(context, account, engine, signedIn, color, word, row),
    );
  }

  Widget _column(
    BuildContext context,
    AccountController? account,
    SyncEngine? engine,
    bool signedIn,
    Color? color,
    String word,
    Widget Function(String label, String value, {Key? key}) row,
  ) {
    final c = context.c;
    return Column(
      key: const ValueKey('sync-details'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          tr('Sync details'),
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            _mark(color),
            const SizedBox(width: 8),
            Text(word, style: const TextStyle(fontWeight: FontWeight.w500)),
          ],
        ),
        const SizedBox(height: 8),
        if (!signedIn) ...[
          Text(
            tr(
              'Your data is saved on this device only. An account syncs it, end-to-end encrypted, across your devices.',
            ),
            style: TextStyle(color: c.muted, fontSize: 13),
          ),
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(
              key: const ValueKey('sync-get-account'),
              onPressed: goSettings,
              child: Text(tr('Sign in or create an account')),
            ),
          ),
        ] else ...[
          row(tr('Account'), account!.session?.email ?? ''),
          row(tr('Server'), account.server),
          row(
            tr('Last synced'),
            engine?.lastSynced == null
                ? tr('Never')
                : formatAgo(engine!.lastSynced!),
          ),
          row(
            tr('Waiting'),
            '${engine?.pending ?? 0}',
            key: const ValueKey('sync-waiting'),
          ),
          if (account.syncStatus == SyncStatus.unreachable)
            _Notice(
              tr(
                'The app can’t reach the server. Check your connection or the server address; it will keep retrying automatically.',
              ),
            )
          // SY-U-1b: it stays through a check, as the badge's word does.
          else if (engine?.lastError != null &&
              account.syncStatus != SyncStatus.syncing)
            row(tr('Last error'), describeAccountError(engine!.lastError!)),
          if (engine != null) ..._extras(context, account, engine),
          const SizedBox(height: 16),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 8,
            children: [
              TextButton(
                onPressed: goSettings,
                child: Text(tr('Account settings')),
              ),
              _ResyncButton(account),
              FilledButton.icon(
                key: const ValueKey('sync-now'),
                onPressed: account.syncStatus == SyncStatus.syncing
                    ? null
                    : account.syncNow,
                icon: const Icon(Icons.sync, size: 18),
                label: Text(tr('Sync now')),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// A short note in the details, in the muted colour, or the danger colour when [warn].
class _Notice extends StatelessWidget {
  const _Notice(this.text, {this.title, this.warn = false, this.trailing});
  final String text;
  final String? title;
  final bool warn;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        border: Border.all(
          color: warn ? c.danger.withValues(alpha: 0.4) : c.border,
        ),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Text(
                      title!,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: warn ? c.danger : null,
                      ),
                    ),
                  ),
                Text(text, style: TextStyle(color: c.muted, fontSize: 12.5)),
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// SY-U-3…6: the clock, rejected changes, projects without a key, and changes dropped for
/// projects left.
List<Widget> _extras(
  BuildContext context,
  AccountController account,
  SyncEngine engine,
) {
  final c = context.c;
  final skew = engine.clockSkewMs;
  final rejected = engine.state.rejected;
  final keyless = account.keylessProjects();
  final left = engine.state.leftDiscarded;
  Widget dismiss(String label, VoidCallback onTap, {Key? key}) => IconBtn(
    key: key,
    icon: Icons.close,
    size: 16,
    tooltip: label,
    onTap: onTap,
  );
  return [
    if (skew != null && skew.abs() >= 60000)
      _Notice(
        tr(
          'Changes made here wait to sync until the real time catches up. Set the clock to update automatically to fix this.',
        ),
        title: skew > 0
            ? tr('This device’s clock is {{minutes}} min fast', {
                'minutes': '${(skew.abs() / 60000).round()}',
              })
            : tr('This device’s clock is {{minutes}} min slow', {
                'minutes': '${(skew.abs() / 60000).round()}',
              }),
        warn: true,
      ),
    if (rejected.isNotEmpty) ...[
      Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Row(
          children: [
            Expanded(
              child: Text(
                key: const ValueKey('sync-rejected'),
                trn(
                  '{{count}} rejected change',
                  '{{count}} rejected changes',
                  rejected.length,
                ),
                style: TextStyle(color: c.danger, fontWeight: FontWeight.w500),
              ),
            ),
            TextButton(
              onPressed: () => engine.dismissRejected(),
              child: Text(tr('Clear all')),
            ),
          ],
        ),
      ),
      for (final r in rejected)
        _Notice(
          r.status == 413
              ? tr(
                  'Too large to sync: the server accepts less in one request. The change was undone on this device.',
                )
              : '${r.message} · ${formatAgo(DateTime.fromMillisecondsSinceEpoch(r.atMs))}',
          title: _rejectedTitle(account, r),
          warn: true,
          trailing: dismiss(
            tr('Remove this rejected change from the list'),
            () => engine.dismissRejected(r.opId),
          ),
        ),
    ],
    if (left > 0)
      _Notice(
        tr(
          'You’re no longer a member of those projects, so the server can’t take them.',
        ),
        title: trn(
          '{{count}} queued change to a project you left was discarded',
          '{{count}} queued changes to projects you left were discarded',
          left,
        ),
        trailing: dismiss(tr('Dismiss'), engine.dismissLeftDiscarded),
      ),
    if (keyless.isNotEmpty) ...[
      Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Text(
          tr('Projects without a key'),
          style: const TextStyle(fontWeight: FontWeight.w500),
        ),
      ),
      Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Text(
          tr(
            'Their owner has not sent this device the project’s key, so your changes to them are held back and their names can’t be shown. Only the owner can send the key; leaving a project discards your held-back changes to it.',
          ),
          style: TextStyle(color: c.muted, fontSize: 12.5),
        ),
      ),
      for (final (id, name) in keyless)
        _KeylessRow(
          account,
          id,
          name ??
              tr('Project {{id}}…', {
                'id': id.substring(0, id.length.clamp(0, 8)),
              }),
        ),
    ],
  ];
}

/// SY-U-4: what a rejected change was: the item's kind and, when it still exists, its title.
String _rejectedTitle(AccountController account, RejectedChange r) {
  final store = account.store;
  final kind = switch (r.kind) {
    'task' => tr('Task'),
    'project' => tr('Project'),
    'section' => tr('Section'),
    'label' => tr('Label'),
    'filter' || 'saved_filter' => tr('Filter'),
    'habit' => tr('Habit'),
    'habit_checkin' => tr('Habit check-in'),
    'comment' => tr('Comment'),
    'reminder' => tr('Reminder'),
    'attachment' => tr('Attachment'),
    'activity' => tr('Activity'),
    'focus_session' => tr('Focus session'),
    'preference' => tr('Settings'),
    final k => k,
  };
  final title = switch (r.kind) {
    'task' => store.task(r.entityId)?.title,
    'project' =>
      store.projects.where((p) => p.id == r.entityId).firstOrNull?.name,
    _ => null,
  };
  return title == null || title.isEmpty ? kind : '$kind · $title';
}

class _KeylessRow extends StatelessWidget {
  const _KeylessRow(this.account, this.id, this.name);
  final AccountController account;
  final String id;
  final String name;

  Future<void> _leave(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Leave this project?')),
        content: SizedBox(
          width: 400,
          child: Text(
            tr(
              'You will no longer be a member of {{name}}. Your changes to it that are waiting for its key are discarded. This can’t be undone.',
              {'name': name},
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr('Cancel')),
          ),
          FilledButton(
            key: const ValueKey('keyless-leave-go'),
            style: FilledButton.styleFrom(backgroundColor: ctx.c.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('Leave')),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await account.leaveKeylessProject(id);
      messenger?.showSnackBar(
        SnackBar(content: Text(tr('You left {{name}}.', {'name': name}))),
      );
    } catch (e) {
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            tr('Couldn’t leave {{name}}: {{message}}', {
              'name': name,
              'message': describeAccountError(e),
            }),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 4),
    child: Row(
      children: [
        Expanded(child: Text(name, style: const TextStyle(fontSize: 13))),
        TextButton(
          key: ValueKey('keyless-leave-$id'),
          onPressed: () => _leave(context),
          child: Text(tr('Leave')),
        ),
      ],
    ),
  );
}

/// SY-U-7: Resync, confirmed, then what came of it.
class _ResyncButton extends StatefulWidget {
  const _ResyncButton(this.account);
  final AccountController account;

  @override
  State<_ResyncButton> createState() => _ResyncButtonState();
}

class _ResyncButtonState extends State<_ResyncButton> {
  bool _busy = false;

  Future<void> _run() async {
    final a = widget.account;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Resync this device?')),
        content: SizedBox(
          width: 400,
          child: Text(
            tr(
              'This replaces this device’s copy of your data with a fresh one from the server. Changes that have not synced yet are kept and sent first. Use it when this device shows something your other devices don’t. With a lot of data it can take a while.',
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr('Cancel')),
          ),
          FilledButton(
            key: const ValueKey('resync-go'),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('Resync')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    String done;
    switch (a.syncStatus) {
      case SyncStatus.offline:
        done = tr(
          'You’re offline. Resync needs the server, so try again once you’re connected.',
        );
      case SyncStatus.unreachable:
        done = tr(
          'The server can’t be reached right now. Resync needs it, so try again once sync works.',
        );
      default:
        setState(() => _busy = true);
        try {
          await a.resync();
          done = tr(
            'Resync complete. This device now has a fresh copy from the server.',
          );
        } on NetworkError {
          done = tr(
            'The server can’t be reached right now. Resync needs it, so try again once sync works.',
          );
        } catch (e) {
          done = tr('Resync failed: {{message}}', {
            'message': describeAccountError(e),
          });
        }
        if (mounted) setState(() => _busy = false);
    }
    messenger?.showSnackBar(SnackBar(content: Text(done)));
  }

  @override
  Widget build(BuildContext context) => TextButton(
    key: const ValueKey('sync-resync'),
    onPressed: _busy || widget.account.engine?.phase == SyncPhase.syncing
        ? null
        : _run,
    child: Text(_busy ? tr('Resyncing…') : tr('Resync')),
  );
}
