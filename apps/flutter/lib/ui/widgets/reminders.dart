// RM-1: a task's reminder in its detail (after ReminderSection.tsx); RM-5: the permissions sheet
// (after PermissionsSheetHost), listing what this device still has to allow for reminders to
// arrive on time.

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/format.dart';
import '../../core/reminders.dart';
import '../../core/zoned_time.dart';
import '../../data/models.dart';
import '../../data/notifications.dart';
import '../../data/store.dart';
import '../theme.dart';
import 'common.dart';
import '../../core/strings.dart';
import 'sheet.dart';

List<(int, String)> get _offsets => [
  (7 * 24 * 60, tr('1 week before')),
  (24 * 60, tr('1 day before')),
  (10, tr('{{count}} min before', {'count': 10})),
];

/// The instant the reminder picker starts on: the reminder's own if ahead, else 09:00 on an
/// all-day due day or a timed future due, else the next 09:00.
DateTime initialReminderTime(Reminder? r, Task t, int now) {
  if (r?.at != null && r!.at! > now) {
    return DateTime.fromMillisecondsSinceEpoch(r.at!);
  }
  if (t.dueAt != null) {
    final d = DateTime.fromMillisecondsSinceEpoch(t.dueAt!);
    if (isAllDay(t.dueAt!)) return DateTime(d.year, d.month, d.day, 9);
    if (t.dueAt! > now) return d;
  }
  final n = DateTime.fromMillisecondsSinceEpoch(now);
  return n.hour < 9
      ? DateTime(n.year, n.month, n.day, 9)
      : DateTime(n.year, n.month, n.day + 1, 9);
}

class TaskReminderBox extends StatelessWidget {
  const TaskReminderBox({super.key, required this.task});
  final Task task;

  Future<void> _pick(BuildContext context, Reminder? r) async {
    final store = context.readStore;
    final start = initialReminderTime(r, task, store.now);
    final day = await showDatePicker(
      context: context,
      initialDate: start,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      helpText: tr('Remind me on'),
    );
    if (day == null || !context.mounted) return;
    final tm = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(start),
      helpText: tr('Remind me at'),
    );
    if (tm == null) return;
    store.setReminder(
      task,
      at: DateTime(
        day.year,
        day.month,
        day.day,
        tm.hour,
        tm.minute,
      ).millisecondsSinceEpoch,
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final c = context.c;
    final r = store.reminderOf(task.id);
    final at = r == null
        ? null
        : reminderFireAt(r, task, TimeZoneRules.current);
    return Column(
      key: const ValueKey('reminder-box'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: InkWell(
                key: const ValueKey('reminder-time'),
                borderRadius: BorderRadius.circular(10),
                onTap: () => _pick(context, r),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    border: Border.all(color: c.border),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        r == null
                            ? Icons.add_alert_outlined
                            : Icons.notifications_active_outlined,
                        size: 17,
                        color: c.muted,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          r == null
                              ? tr('Add reminder')
                              : at == null
                              ? tr('When a due date is set')
                              : '${formatDateLong(at)}, ${formatTime(at)}',
                          style: TextStyle(color: r == null ? c.faint : null),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (r != null)
              IconBtn(
                icon: Icons.close,
                size: 18,
                tooltip: tr('Remove reminder'),
                onTap: () {
                  store.removeReminder(r);
                  toast(
                    context,
                    tr('Reminder removed'),
                    action: tr('Undo'),
                    onAction: () => store.removeReminder(r, removed: false),
                  );
                },
              ),
          ],
        ),
        if (task.dueAt != null) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final (min, label) in _offsets)
                ChoiceChip(
                  key: ValueKey('reminder-offset-$min'),
                  label: Text(label),
                  selected: r?.offsetMinBeforeDue == min,
                  onSelected: (_) => store.setReminder(task, offsetMin: min),
                ),
            ],
          ),
        ],
        if (r != null && !store.prefs.remindersEnabled)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              tr('Reminders are off in Settings → Notifications.'),
              style: TextStyle(color: c.faint, fontSize: 12),
            ),
          ),
      ],
    );
  }
}

// ─── Permissions (RM-5) ──────────────────────────────────────────────────────

const permissionsSheetSeenKey = 'atlas.permissionsSheet.seen';

/// Opens the sheet by itself once per device, after the first reminder is added, when something
/// is still missing.
Future<void> maybeShowPermissionsSheet(
  BuildContext context,
  Notifier notifier,
) async {
  final prefs = await SharedPreferences.getInstance();
  if (prefs.getBool(permissionsSheetSeenKey) ?? false) return;
  final perm = await notifier.permission();
  final exact = await notifier.exactAlarms();
  if ((perm == NotifyPermission.granted ||
          perm == NotifyPermission.unsupported) &&
      exact != false) {
    return;
  }
  if (!context.mounted) return;
  await showPermissionsSheet(context, notifier);
}

Future<void> showPermissionsSheet(BuildContext context, Notifier notifier) =>
    openOnce(context, 'permissions', () async {
      await showSheet<void>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (_) => _PermissionsSheet(notifier),
      );
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(permissionsSheetSeenKey, true);
    });

class _PermissionsSheet extends StatefulWidget {
  const _PermissionsSheet(this.notifier);
  final Notifier notifier;
  @override
  State<_PermissionsSheet> createState() => _PermissionsSheetState();
}

class _PermissionsSheetState extends State<_PermissionsSheet>
    with WidgetsBindingObserver {
  NotifyPermission? _perm;
  bool? _exact;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _read();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Live status: re-read when coming back from the system settings.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _read();
  }

  Future<void> _read() async {
    final p = await widget.notifier.permission();
    final e = await widget.notifier.exactAlarms();
    if (mounted) {
      setState(() {
        _perm = p;
        _exact = e;
      });
    }
  }

  Widget _row(
    String key,
    IconData icon,
    String title,
    String body,
    bool? ok,
    VoidCallback? fix,
  ) {
    final c = context.c;
    return ListTile(
      key: ValueKey(key),
      leading: Icon(icon, color: ok == true ? c.success : c.muted),
      title: Text(title),
      subtitle: Text(body),
      trailing: ok == true
          ? Icon(Icons.check_circle, color: c.success)
          : fix == null
          ? null
          : FilledButton(onPressed: fix, child: Text(tr('Allow'))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final perm = _perm;
    return SafeArea(
      child: Column(
        key: const ValueKey('permissions-sheet'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 4),
            child: Text(
              tr('Let reminders reach you'),
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(
              tr(
                'Reminders arrive as notifications, also when Atlas is closed.',
              ),
              style: TextStyle(color: context.c.muted),
            ),
          ),
          if (perm == NotifyPermission.unsupported)
            _row(
              'perm-notify',
              Icons.notifications_off_outlined,
              tr('Notifications'),
              tr('Not available here: reminders show while Atlas is open.'),
              null,
              null,
            )
          else
            _row(
              'perm-notify',
              Icons.notifications_outlined,
              tr('Notifications'),
              perm == NotifyPermission.granted
                  ? tr('Allowed.')
                  : tr('Needed to show reminders.'),
              perm == null ? null : perm == NotifyPermission.granted,
              () async {
                await widget.notifier.requestPermission();
                await _read();
              },
            ),
          if (_exact != null)
            _row(
              'perm-exact',
              Icons.alarm,
              tr('Alarms & reminders'),
              _exact!
                  ? tr('Allowed: reminders arrive on the minute.')
                  : tr(
                      'Without it, Android may deliver reminders minutes late.',
                    ),
              _exact,
              () async {
                await widget.notifier.requestExactAlarms();
                await _read();
              },
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            child: Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(tr('Done')),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
