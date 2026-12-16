import 'package:material_ui/material_ui.dart';

import '../../core/strings.dart';
import '../page_reload.dart';
import '../screens/account.dart';
import '../theme.dart';

/// SY-U-8: while the server refuses this app's sync protocol, a banner over the content says so,
/// with Reload on the web and Try again elsewhere.
class UpdateBanner extends StatelessWidget {
  const UpdateBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final account = AccountScope.maybeOf(context);
    if (account == null || !account.updateRequired) {
      return const SizedBox.shrink();
    }
    final c = context.c;
    return Container(
      key: const Key('update-banner'),
      padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.border)),
      ),
      child: Row(
        children: [
          Icon(Icons.system_update_outlined, size: 20, color: c.danger),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  tr('Atlas Todo needs an update to keep syncing'),
                  style: const TextStyle(fontWeight: FontWeight.w500),
                ),
                const SizedBox(height: 2),
                Text(
                  canReloadPage
                      ? tr(
                          'This server now needs a newer version of the app. Reload the page to get it.',
                        )
                      : tr(
                          'This server now needs a newer version of the app. Your changes stay on this device until you update.',
                        ),
                  style: TextStyle(fontSize: 13, color: c.muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          if (canReloadPage)
            FilledButton(onPressed: reloadPage, child: Text(tr('Reload')))
          else
            OutlinedButton(
              onPressed: account.syncNow,
              child: Text(tr('Try again')),
            ),
        ],
      ),
    );
  }
}
