// Port of todo-core's reminders.ts and reminderSchedule.ts, habitSchedule.ts's habit nudges and
// the mobile app's reminderActions.ts (Atlas Todo, AGPL-3.0-only). Pure planning: when a reminder
// fires, which notifications to book, and the diff against what is booked.

import '../data/models.dart';
import 'calendar.dart' show isAllDayTask;
import 'habits.dart';
import 'zoned_time.dart';

/// A task's reminder: at an instant, or some minutes before its due date. `fired_at` covers the
/// instant it went out for, so moving that instant makes it fire again.
class Reminder {
  Reminder({
    required this.id,
    required this.taskId,
    this.at,
    this.offsetMinBeforeDue,
    this.firedAt,
    required this.createdAt,
    this.deletedAt,
  });
  final String id, taskId;
  int? at, offsetMinBeforeDue, firedAt;
  final int createdAt;
  int? deletedAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    'task_id': taskId,
    'at': at,
    'offset_min_before_due': offsetMinBeforeDue,
    'fired_at': firedAt,
    'created_at': createdAt,
    'deleted_at': ?deletedAt,
  };
  factory Reminder.fromJson(Map<String, dynamic> j) {
    int? n(Object? v) => v is num ? v.toInt() : null;
    return Reminder(
      id: j['id'] as String,
      taskId: j['task_id'] is String ? j['task_id'] as String : '',
      at: n(j['at']),
      offsetMinBeforeDue: n(j['offset_min_before_due']),
      firedAt: n(j['fired_at']),
      createdAt: n(j['created_at']) ?? 0,
      deletedAt: n(j['deleted_at']),
    );
  }
}

int _morningOf(int ms, int days, TimeZoneRules? zone) {
  final p = zonedParts(ms, zone);
  return makeInstant(p.year, p.month, p.day - days, 9, 0, 0, zone);
}

/// When [r] fires; null when it is relative and [task] has no due date. Day-based offsets on an
/// all-day task fire at 09:00, that many days before the due day.
int? reminderFireAt(Reminder r, Task? task, [TimeZoneRules? zone]) {
  if (r.at != null) return r.at;
  final offset = r.offsetMinBeforeDue;
  if (offset != null && task?.dueAt != null) {
    if (offset % 1440 == 0 && isAllDayTask(task!.dueAt!, zone)) {
      return _morningOf(task.dueAt!, offset ~/ 1440, zone);
    }
    return task!.dueAt! - offset * 60000;
  }
  return null;
}

/// Quick add's implicit morning-of reminder (09:00 on the due day), as a day-based offset; null for
/// no due date, a timed one, or a morning already past.
int? morningReminderOffset(int? dueAt, int now, [TimeZoneRules? zone]) {
  if (dueAt == null || !isAllDayTask(dueAt, zone)) return null;
  if (_morningOf(dueAt, 0, zone) <= now) return null;
  return 0;
}

bool isReminderFired(Reminder r, int fireAt) =>
    r.firedAt != null && r.firedAt! >= fireAt;

/// Past this a reminder is old news: it is stamped fired, not announced.
const reminderStaleAfterMs = 15 * 60000;

/// The reminders due by [now] that have not gone out: [fire] to announce, [stale] only to stamp.
({List<Reminder> fire, List<Reminder> stale}) splitDueReminders(
  Iterable<Reminder> reminders,
  Map<String, Task> tasks,
  int now, [
  TimeZoneRules? zone,
]) {
  final fire = <Reminder>[], stale = <Reminder>[];
  for (final r in reminders) {
    if (r.deletedAt != null) continue;
    final task = tasks[r.taskId];
    if (task == null || task.isCompleted) continue;
    final at = reminderFireAt(r, task, zone);
    if (at == null || at > now || isReminderFired(r, at)) continue;
    (now - at > reminderStaleAfterMs ? stale : fire).add(r);
  }
  return (fire: fire, stale: stale);
}

class ScheduledReminder {
  const ScheduledReminder(
    this.reminderId,
    this.fireAt,
    this.title, [
    this.body = '',
  ]);
  final String reminderId;
  final int fireAt;
  final String title, body;
}

String reminderBody(Task? task) {
  if (task == null || task.notes.isEmpty) return '';
  for (final line in task.notes.split(RegExp(r'\r?\n'))) {
    if (line.trim().isNotEmpty) return line.trim();
  }
  return '';
}

/// Strictly future fire instants only: the in-app check handles what is already due.
List<ScheduledReminder> futureReminders(
  Iterable<Reminder> reminders,
  Map<String, Task> tasks,
  int now, [
  TimeZoneRules? zone,
]) => [
  for (final r in reminders)
    if (r.deletedAt == null)
      if (tasks[r.taskId] case final task? when !task.isCompleted)
        if (reminderFireAt(r, task, zone) case final at?
            when at > now && !isReminderFired(r, at))
          ScheduledReminder(r.id, at, task.title, reminderBody(task)),
];

/// What to book and cancel to get from [scheduled] (id → fire instant) to [desired]. [rebook]
/// books everything again (the text may have changed).
({List<ScheduledReminder> toSchedule, List<String> toCancel}) diffSchedule(
  List<ScheduledReminder> desired,
  Map<String, int?> scheduled, {
  bool rebook = false,
}) {
  final byId = {for (final d in desired) d.reminderId: d};
  if (rebook) {
    return (
      toSchedule: desired,
      toCancel: [
        for (final id in scheduled.keys)
          if (!byId.containsKey(id)) id,
      ],
    );
  }
  return (
    toSchedule: [
      for (final d in desired)
        if (scheduled[d.reminderId] != d.fireAt) d,
    ],
    toCancel: [
      for (final id in scheduled.keys)
        if (byId[id]?.fireAt != scheduled[id] || scheduled[id] == null) id,
    ],
  );
}

/// The day key's wall time [time] ('HH:MM') as an instant in [zone] (the app's zone by default).
int? _fireInstant(String day, String time, [TimeZoneRules? zone]) {
  if (time.length < 5 || time[2] != ':') return null;
  final h = int.tryParse(time.substring(0, 2)),
      m = int.tryParse(time.substring(3, 5));
  if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) return null;
  final y = int.tryParse(day.substring(0, 4)),
      mo = int.tryParse(day.substring(5, 7)),
      d = int.tryParse(day.substring(8, 10));
  if (y == null || mo == null || d == null) return null;
  return makeInstant(y, mo - 1, d, h, m, 0, zone ?? TimeZoneRules.current);
}

String habitReminderId(String habitId, String date) => 'habit:$habitId:$date';

/// HR-1: a week of daily nudges per habit with a reminder time: scheduled days only, none for a
/// day already recorded (even skipped) or in a period whose goal is met.
List<ScheduledReminder> habitReminders(
  Iterable<Habit> habits,
  CheckinStates Function(String habitId) statesOf,
  int now, {
  int weekStartsOn = 0,
  int horizonDays = 7,
  TimeZoneRules? zone,
}) {
  final today = dateKeyFromMs(now, zone);
  final out = <ScheduledReminder>[];
  for (final h in habits) {
    final time = h.reminderTime;
    if (h.archivedAt != null || h.isGroup || time == null || time.isEmpty) {
      continue;
    }
    final states = statesOf(h.id);
    final horizon = shiftDateKey(today, horizonDays);
    final metDays = <String>{
      for (final r in evaluatePeriods(
        states,
        periodsBetween(h, today, horizon, weekStartsOn),
        today,
      ))
        if (r.met || r.target == 0) ...r.period.scheduled,
    };
    for (var i = 0; i <= horizonDays; i++) {
      final day = shiftDateKey(today, i);
      if (!isScheduledOn(h, day, weekStartsOn) ||
          states[day] != null ||
          metDays.contains(day)) {
        continue;
      }
      final at = _fireInstant(day, time, zone);
      if (at == null || at <= now) continue;
      out.add(ScheduledReminder(habitReminderId(h.id, day), at, h.name));
    }
  }
  return out;
}

/// HR-1: habit nudges due now (within [reminderStaleAfterMs]) on scheduled days not yet recorded
/// or met — for platforms without OS scheduling (Linux, web).
List<ScheduledReminder> dueHabitReminders(
  Iterable<Habit> habits,
  CheckinStates Function(String habitId) statesOf,
  int now, {
  int weekStartsOn = 0,
  TimeZoneRules? zone,
}) {
  final today = dateKeyFromMs(now, zone);
  final yesterday = shiftDateKey(today, -1);
  final out = <ScheduledReminder>[];
  for (final h in habits) {
    final time = h.reminderTime;
    if (h.archivedAt != null || h.isGroup || time == null || time.isEmpty) {
      continue;
    }
    final states = statesOf(h.id);
    final metDays = <String>{
      for (final r in evaluatePeriods(
        states,
        periodsBetween(h, yesterday, today, weekStartsOn),
        today,
      ))
        if (r.met || r.target == 0) ...r.period.scheduled,
    };
    for (final day in [yesterday, today]) {
      if (!isScheduledOn(h, day, weekStartsOn) ||
          states[day] != null ||
          metDays.contains(day)) {
        continue;
      }
      final at = _fireInstant(day, time, zone);
      if (at == null || at > now || now - at > reminderStaleAfterMs) continue;
      out.add(ScheduledReminder(habitReminderId(h.id, day), at, h.name));
    }
  }
  return out;
}

// ─── Notification actions ────────────────────────────────────────────────────

const reminderCompleteAction = 'atlas.reminder.complete';
const reminderSnoozeAction = 'atlas.reminder.snooze';
const snoozeIntervalMs = 60 * 60 * 1000;

sealed class PlannedReminderAction {}

class CompleteTask extends PlannedReminderAction {
  CompleteTask(this.task);
  final Task task;
}

class SnoozeReminder extends PlannedReminderAction {
  SnoozeReminder(this.reminderId, this.at);
  final String reminderId;
  final int at;
}

class IgnoreAction extends PlannedReminderAction {}

/// What a pressed Complete / Snooze button asks for; a gone reminder or a finished task is ignored.
PlannedReminderAction planReminderResponse(
  String reminderId,
  String actionId, {
  required Iterable<Reminder> reminders,
  required Map<String, Task> tasks,
  required int now,
  int snoozeMs = snoozeIntervalMs,
}) {
  if (actionId != reminderCompleteAction && actionId != reminderSnoozeAction) {
    return IgnoreAction();
  }
  final r = reminders
      .where((x) => x.id == reminderId && x.deletedAt == null)
      .firstOrNull;
  if (r == null) return IgnoreAction();
  final task = tasks[r.taskId];
  if (task == null || task.isCompleted || task.deletedAt != null) {
    return IgnoreAction();
  }
  return actionId == reminderCompleteAction
      ? CompleteTask(task)
      : SnoozeReminder(r.id, now + snoozeMs);
}
