// SY-U-1…2: the sync badge in the sidebar's footer (and the phone Menu sheet), and the Sync details
// it opens. After the original's SyncStatusBadge and SyncDetails.

import 'package:atlas_client/engine.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/strings.dart';
import '../../sync/account_controller.dart';
import '../nav.dart';
import '../screens/account.dart';
import '../theme.dart';
import 'common.dart';
import 'sheet.dart';

/// What the badge shows: a colour (null: the spinning icon) and one word.
(Color?, String) _state(BuildContext context, AccountController? account) {
  final c = context.c;
  final engine = account?.signedIn == true ? account!.engine : null;
  return switch (engine?.phase) {
    null => (c.faint, tr('Local')),
    SyncPhase.syncing => (null, tr('Syncing…')),
    SyncPhase.offline => (c.danger, tr('Offline')),
    SyncPhase.error => (const Color(0xFFF59E0B), tr('Sync error')), // amber
    SyncPhase.idle => (c.success, tr('Synced')),
  };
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
    goSettings: () {
      Navigator.of(ctx).pop();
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
          if (engine?.lastError != null &&
              engine!.phase != SyncPhase.idle &&
              engine.phase != SyncPhase.syncing)
            row(tr('Last error'), describeAccountError(engine.lastError!)),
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
              FilledButton.icon(
                key: const ValueKey('sync-now'),
                onPressed: engine?.phase == SyncPhase.syncing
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
