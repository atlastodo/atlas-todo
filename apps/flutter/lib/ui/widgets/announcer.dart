// N-27: what changes without the user's hand on it is spoken by a screen reader: a toast (TO-1),
// the sync state going wrong or back to normal (SY-U-1), and a focus phase running out (FO-4).

import 'package:material_ui/material_ui.dart';

import '../../core/pomodoro.dart';
import '../../core/strings.dart';
import '../../data/store.dart';
import '../../sync/account_controller.dart';
import '../screens/account.dart';
import 'common.dart';
import 'sync_badge.dart';

/// The sync states that need the user's attention.
const _trouble = {
  SyncStatus.offline,
  SyncStatus.unreachable,
  SyncStatus.slow,
  SyncStatus.updateRequired,
  SyncStatus.error,
};

/// N-27: announces the sync state's changes into and out of trouble, and the focus phases'
/// ends, for the app below it.
class Announcer extends StatefulWidget {
  const Announcer({super.key, required this.child});
  final Widget child;
  @override
  State<Announcer> createState() => _AnnouncerState();
}

class _AnnouncerState extends State<Announcer> {
  AccountController? _account;
  AppStore? _store;
  SyncStatus? _status;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final account = AccountScope.maybeOf(context);
    if (account != _account) {
      _account?.removeListener(_onAccount);
      _account = account?..addListener(_onAccount);
      _status = account?.syncStatus;
    }
    final store = context.store;
    if (store != _store) {
      if (_store?.focus.phaseEnded == _onPhaseEnd) {
        _store!.focus.phaseEnded = null;
      }
      _store = store..focus.phaseEnded = _onPhaseEnd;
    }
  }

  void _onAccount() {
    final now = _account?.syncStatus;
    final was = _status;
    _status = now;
    if (now == null || now == was || !mounted) return;
    // Trouble is said when it starts or changes; the way back once, as "Synced". Syncing… and
    // the routine Synced after each round are not.
    if (_trouble.contains(now) ||
        (now == SyncStatus.synced && _trouble.contains(was))) {
      announce(context, syncStatusWord(now));
    }
  }

  void _onPhaseEnd(Phase next) {
    if (!mounted) return;
    announce(
      context,
      next == Phase.work ? tr('Time to focus') : tr('Time for a break'),
    );
  }

  @override
  void dispose() {
    _account?.removeListener(_onAccount);
    if (_store?.focus.phaseEnded == _onPhaseEnd) {
      _store!.focus.phaseEnded = null;
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
