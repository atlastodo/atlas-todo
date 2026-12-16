// DT-5: on the web, explaining once why the app asks the browser to keep its data, and the
// Settings → Data row saying where that stands.

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/strings.dart';
import '../data/storage_persist.dart';
import '../data/store.dart';
import 'screens/account.dart' show AccountScope, showSignInAgain;
import 'theme.dart';

const _askedKey = 'atlas.storageExplained';

/// Explains and asks once, while the browser has not promised to keep the data. Nothing where
/// storage is not evicted.
Future<void> maybeExplainStorage(BuildContext context) async {
  if (!storageEvictable) return;
  final sp = await SharedPreferences.getInstance();
  if (sp.getBool(_askedKey) == true) return;
  if (await storagePersisted() != false) return;
  await sp.setBool(_askedKey, true);
  if (!context.mounted) return;
  final allow = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      key: const ValueKey('storage-explainer'),
      title: Text(tr('Keep your data on this device')),
      content: SizedBox(
        width: 400,
        child: Text(
          tr(
            'Atlas keeps your tasks in this browser so the app works offline. The browser may delete that data to free up space, and Safari deletes it after seven days without a visit, losing changes that haven’t synced yet. Allowing persistent storage asks the browser to keep it.',
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(tr('Not now')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(tr('Keep my data')),
        ),
      ],
    ),
  );
  if (allow != true || !context.mounted) return;
  if (await requestStoragePersist() || !context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(tr('The browser didn’t agree')),
      content: SizedBox(
        width: 400,
        child: Text(
          tr(
            'Your data stays, but the browser may still clear it under pressure. Chrome and Edge decide on their own from how often you use the site, so bookmarking or installing Atlas helps. Settings → Data can ask again later.',
          ),
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(ctx),
          child: Text(tr('Got it')),
        ),
      ],
    ),
  );
}

/// Settings → Data: whether the browser promised to keep the data, with Ask again while not.
class StorageRow extends StatefulWidget {
  const StorageRow({super.key, required this.build});

  /// Lays the row out as the section's other rows: label, control, description.
  final Widget Function(String label, Widget control, String description) build;

  @override
  State<StorageRow> createState() => _StorageRowState();
}

class _StorageRowState extends State<StorageRow> {
  bool? _persisted;
  bool _asking = false;

  @override
  void initState() {
    super.initState();
    storagePersisted().then((v) {
      if (mounted) setState(() => _persisted = v);
    });
  }

  Future<void> _ask() async {
    setState(() => _asking = true);
    final ok = await requestStoragePersist();
    if (mounted) {
      setState(() {
        _asking = false;
        _persisted = ok;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _persisted;
    if (p == null) return const SizedBox.shrink();
    return widget.build(
      tr('Data on this device'),
      p
          ? Icon(
              Icons.verified_user_outlined,
              color: context.c.success,
              size: 20,
            )
          : OutlinedButton(
              onPressed: _asking ? null : _ask,
              child: Text(tr('Ask again')),
            ),
      p
          ? tr(
              'Atlas keeps your data in the browser so the app works offline. The browser has promised not to delete it on its own.',
            )
          : tr(
              'Atlas keeps your data in the browser so the app works offline. The browser may delete it to free up space; Safari deletes it after seven days without a visit. Unsynced changes would be lost; visiting weekly or installing the app keeps them safe.',
            ),
    );
  }
}

/// DT-6: a save on this device failed; over the content until one succeeds.
class StorageFullBanner extends StatelessWidget {
  const StorageFullBanner({super.key});

  @override
  Widget build(BuildContext context) {
    if (!context.store.saveFailed) return const SizedBox.shrink();
    final c = context.c;
    return Container(
      key: const Key('storage-full-banner'),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.border)),
      ),
      child: Row(
        children: [
          Icon(Icons.sd_card_alert_outlined, size: 20, color: c.danger),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  tr('Changes can’t be saved on this device'),
                  style: const TextStyle(fontWeight: FontWeight.w500),
                ),
                const SizedBox(height: 2),
                Text(
                  tr(
                    'The storage for Atlas on this device is full. Changes made now are lost when the app closes, unless they sync first. Free up space, or remove large attachments.',
                  ),
                  style: TextStyle(fontSize: 13, color: c.muted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// SY-A-4b: the server ended the session; over the content until the next sign-in.
/// Just signed out while the app is open, it also opens Sign in again, once.
class SignedOutBanner extends StatelessWidget {
  const SignedOutBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final account = AccountScope.maybeOf(context);
    if (account == null || !account.signedOutByServer) {
      return const SizedBox.shrink();
    }
    if (account.offerSignIn) {
      account.offerSignIn = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) showSignInAgain(context);
      });
    }
    final c = context.c;
    return Container(
      key: const Key('signed-out-banner'),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.border)),
      ),
      child: Row(
        children: [
          Icon(Icons.cloud_off_outlined, size: 20, color: c.muted),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  tr('You were signed out'),
                  style: const TextStyle(fontWeight: FontWeight.w500),
                ),
                const SizedBox(height: 2),
                Text(
                  tr(
                    'Sign in again to keep syncing. Your changes on this device are kept.',
                  ),
                  style: TextStyle(fontSize: 13, color: c.muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          OutlinedButton(
            key: const ValueKey('signed-out-sign-in'),
            onPressed: () => showSignInAgain(context),
            child: Text(tr('Sign in')),
          ),
        ],
      ),
    );
  }
}
