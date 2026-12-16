// Habits and streaks, ported from packages/todo-core/src/habits.ts (Atlas Todo, AGPL-3.0-only).
// Spec: spec/habits.md. Checked by test/habits_test.dart (cases taken from habits.test.ts).
//
// Check-ins are keyed by local calendar date. Every goal kind reduces to periods wanting `target`
// check-ins: `daily` (one per day, `days` picks weekdays), `weekly` (aligned to the week start),
// `interval` (`target`-day blocks tiled from creation). A short in-progress period neither counts
// nor breaks a streak. Skipped days shrink the target; a period whose target falls to 0 is dropped
// and bridged.

import 'dart:math' as math;

import '../data/models.dart';
import 'zoned_time.dart';

/// Scan bound (~5 years) so malformed input cannot loop forever.
const maxScanDays = 366 * 5;
const maxScheduleHistory = 200;

typedef CheckinStates = Map<String, CheckinState>;

// ─── Date keys ──────────────────────────────────────────────────────────────

String _pad(int n) => n.toString().padLeft(2, '0');

String dateKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${_pad(d.month)}-${_pad(d.day)}';

/// The calendar date of an instant in [zone] (the app's zone by default).
String dateKeyFromMs(int ms, [TimeZoneRules? zone]) =>
    dayKey(ms, zone ?? TimeZoneRules.current);

DateTime _keyToUtc(String key) => DateTime.utc(
  int.parse(key.substring(0, 4)),
  int.parse(key.substring(5, 7)),
  int.parse(key.substring(8, 10)),
);

String shiftDateKey(String key, int days) {
  final d = _keyToUtc(key);
  return dateKey(DateTime.utc(d.year, d.month, d.day + days));
}

int daysBetweenKeys(String a, String b) =>
    (_keyToUtc(b).difference(_keyToUtc(a)).inHours / 24).round();

/// Noon on the key's date in [zone] (the app's zone by default), which survives DST shifts.
int dateKeyToMs(String key, [TimeZoneRules? zone]) {
  final d = _keyToUtc(key);
  return makeInstant(
    d.year,
    d.month - 1,
    d.day,
    12,
    0,
    0,
    zone ?? TimeZoneRules.current,
  );
}

/// Sunday = 0.
int weekdayOfKey(String key) => _keyToUtc(key).weekday % 7;

String startOfWeekKey(String key, int weekStartsOn) =>
    shiftDateKey(key, -((weekdayOfKey(key) - weekStartsOn) % 7));

bool isBackfilled(HabitCheckin c) =>
    c.createdAt > 0 && dateKeyFromMs(c.createdAt) != c.date;

// ─── Schedules ──────────────────────────────────────────────────────────────

bool _scheduledUnder(HabitGoal goal, List<int> days, String key) {
  if (goal != HabitGoal.daily) return true;
  return days.isEmpty || days.contains(weekdayOfKey(key));
}

bool isScheduledOn(Habit habit, String key, [int weekStartsOn = 0]) {
  final s = effectiveSchedule(habit, key, weekStartsOn);
  return _scheduledUnder(s.goal, s.days, key);
}

int _periodLengthDays(HabitGoal goal, int target) => switch (goal) {
  HabitGoal.weekly => 7,
  HabitGoal.interval => math.max(1, target),
  HabitGoal.daily => 1,
};

int _goalTarget(HabitGoal goal, int target) =>
    goal == HabitGoal.weekly ? math.max(1, target) : 1;

/// Required check-ins per day: the frequency the strength curve is tuned against.
double goalFrequency(HabitSchedule s) => switch (s.goal) {
  HabitGoal.weekly => _goalTarget(s.goal, s.target) / 7,
  HabitGoal.interval => 1 / _periodLengthDays(s.goal, s.target),
  HabitGoal.daily => (s.days.isEmpty ? 7 : s.days.length) / 7,
};

class ScheduleSegment {
  ScheduleSegment(this.schedule, this.from, this.until);
  final HabitSchedule schedule;

  /// `""` for the oldest segment, so it extends backwards and backfills are judged by plausible rules.
  final String from;
  String? until;
}

HabitSchedule _currentSchedule(Habit h) => HabitSchedule(
  from: dateKeyFromMs(h.createdAt),
  goal: h.goal,
  days: h.days,
  target: h.target,
);

// A version takes effect at the first period start on its grid; weekly waits for the next week start.
String _alignForward(String key, HabitSchedule s, int weekStartsOn) {
  if (s.goal != HabitGoal.weekly) return key;
  final start = startOfWeekKey(key, weekStartsOn);
  return start == key ? key : shiftDateKey(start, 7);
}

List<ScheduleSegment> scheduleSegments(Habit habit, [int weekStartsOn = 0]) {
  final current = _currentSchedule(habit);
  final history = habit.scheduleHistory;
  if (history.isEmpty) return [ScheduleSegment(current, '', null)];

  final segments = <ScheduleSegment>[];
  for (var i = 0; i < history.length; i++) {
    final entry = history[i];
    // The habit's own fields are the newest version.
    final schedule = i == history.length - 1
        ? current.withFrom(entry.from)
        : entry;
    final from = i == 0
        ? ''
        : _alignForward(entry.from, schedule, weekStartsOn);
    // A version aligning no later than its predecessor replaces it.
    while (segments.isNotEmpty && from.compareTo(segments.last.from) <= 0) {
      segments.removeLast();
    }
    segments.add(ScheduleSegment(schedule, from, null));
  }
  for (var i = 0; i < segments.length - 1; i++) {
    segments[i].until = segments[i + 1].from;
  }
  return segments;
}

ScheduleSegment _segmentAt(List<ScheduleSegment> segments, String key) {
  for (var i = segments.length - 1; i >= 0; i--) {
    if (segments[i].from.compareTo(key) <= 0) return segments[i];
  }
  return segments.first;
}

/// The one resolver, so the calendar never shades a day differently from how the engine counts it.
HabitSchedule effectiveSchedule(
  Habit habit,
  String key, [
  int weekStartsOn = 0,
]) => _segmentAt(scheduleSegments(habit, weekStartsOn), key).schedule;

bool _sameSchedule(HabitSchedule a, HabitSchedule b) {
  if (a.goal != b.goal) return false;
  if (_goalTarget(a.goal, a.target) != _goalTarget(b.goal, b.target) ||
      _periodLengthDays(a.goal, a.target) !=
          _periodLengthDays(b.goal, b.target)) {
    return false;
  }
  final x = [...a.days]..sort();
  final y = [...b.days]..sort();
  return x.join(',') == y.join(',');
}

/// The schedule history an edit should write, or null when no schedule field changes. A second
/// change on the same day replaces that day's entry.
List<HabitSchedule>? appendScheduleChange(
  Habit habit, {
  HabitGoal? goal,
  List<int>? days,
  int? target,
  required int nowMs,
}) {
  final current = _currentSchedule(habit);
  final proposed = HabitSchedule(
    from: dateKeyFromMs(nowMs),
    goal: goal ?? current.goal,
    days: days ?? current.days,
    target: target ?? current.target,
  );
  if (_sameSchedule(proposed, current)) return null;
  final history = habit.scheduleHistory.isNotEmpty
      ? [...habit.scheduleHistory]
      : [current];
  if (history.last.from == proposed.from) {
    history[history.length - 1] = proposed;
  } else {
    history.add(proposed);
  }
  final n = history.length;
  if (n > 1 && _sameSchedule(history[n - 1], history[n - 2])) {
    history.removeLast();
  }
  return history.length > maxScheduleHistory
      ? history.sublist(history.length - maxScheduleHistory)
      : history;
}

// ─── Periods ────────────────────────────────────────────────────────────────

class HabitPeriod {
  const HabitPeriod({
    required this.from,
    required this.to,
    required this.scheduled,
    required this.goal,
  });
  final String from;
  final String to;
  final List<String> scheduled;

  /// Check-ins wanted before the skip adjustment; 0 means excluded (cut short by a schedule change).
  final int goal;

  @override
  bool operator ==(Object other) =>
      other is HabitPeriod &&
      other.from == from &&
      other.to == to &&
      other.goal == goal &&
      other.scheduled.join() == scheduled.join();
  @override
  int get hashCode => Object.hash(from, to, goal);
  @override
  String toString() => 'HabitPeriod($from..$to, goal $goal, $scheduled)';
}

class PeriodResult {
  const PeriodResult({
    required this.period,
    required this.done,
    required this.skipped,
    required this.target,
    required this.met,
    required this.inProgress,
  });
  final HabitPeriod period;
  final int done;
  final int skipped;
  final int target;
  final bool met;
  final bool inProgress;
}

String _periodStartFor(
  Habit habit,
  ScheduleSegment segment,
  String key,
  int weekStartsOn,
) {
  final s = segment.schedule;
  if (s.goal == HabitGoal.weekly) return startOfWeekKey(key, weekStartsOn);
  if (s.goal == HabitGoal.interval) {
    // A later segment re-anchors at its own start.
    final anchor = segment.from == ''
        ? dateKeyFromMs(habit.createdAt)
        : segment.from;
    final length = _periodLengthDays(s.goal, s.target);
    return shiftDateKey(
      anchor,
      (daysBetweenKeys(anchor, key) / length).floor() * length,
    );
  }
  return key;
}

/// Periods covering `[fromKey, toKey]`, oldest first; the first may start before `fromKey` and the
/// last end after `toKey`.
List<HabitPeriod> periodsBetween(
  Habit habit,
  String fromKey,
  String toKey, [
  int weekStartsOn = 0,
]) {
  if (toKey.compareTo(fromKey) < 0) return [];
  final floor = shiftDateKey(toKey, -maxScanDays);
  if (fromKey.compareTo(floor) < 0) fromKey = floor;
  final segments = scheduleSegments(habit, weekStartsOn);
  final periods = <HabitPeriod>[];
  var start = _periodStartFor(
    habit,
    _segmentAt(segments, fromKey),
    fromKey,
    weekStartsOn,
  );

  for (
    var guard = 0;
    guard <= maxScanDays && start.compareTo(toKey) <= 0;
    guard++
  ) {
    final segment = _segmentAt(segments, start);
    final s = segment.schedule;
    final gridEnd = shiftDateKey(
      start,
      _periodLengthDays(s.goal, s.target) - 1,
    );
    final cut = segment.until != null && gridEnd.compareTo(segment.until!) >= 0;
    final end = cut ? shiftDateKey(segment.until!, -1) : gridEnd;
    final scheduled = <String>[];
    for (var day = start; day.compareTo(end) <= 0; day = shiftDateKey(day, 1)) {
      if (_scheduledUnder(s.goal, s.days, day)) scheduled.add(day);
    }
    periods.add(
      HabitPeriod(
        from: start,
        to: end,
        scheduled: scheduled,
        goal: cut ? 0 : _goalTarget(s.goal, s.target),
      ),
    );
    start = shiftDateKey(end, 1);
  }
  return periods;
}

List<PeriodResult> evaluatePeriods(
  CheckinStates states,
  List<HabitPeriod> periods,
  String todayKey,
) => [
  for (final period in periods)
    () {
      var done = 0, skipped = 0;
      for (final day in period.scheduled) {
        final st = states[day];
        if (st == CheckinState.done) done++;
        if (st == CheckinState.skip) skipped++;
      }
      final target = math.max(
        0,
        math.min(period.goal, period.scheduled.length - skipped),
      );
      return PeriodResult(
        period: period,
        done: done,
        skipped: skipped,
        target: target,
        met: target > 0 && done >= target,
        inProgress:
            todayKey.compareTo(period.from) >= 0 &&
            todayKey.compareTo(period.to) <= 0,
      );
    }(),
];

String _historyStart(CheckinStates states, String anchorKey) {
  var earliest = anchorKey;
  for (final k in states.keys) {
    if (k.compareTo(earliest) < 0) earliest = k;
  }
  final floor = shiftDateKey(anchorKey, -maxScanDays);
  return earliest.compareTo(floor) < 0 ? floor : earliest;
}

List<PeriodResult> _evaluateHistory(
  Habit habit,
  CheckinStates states,
  String todayKey,
  int weekStartsOn,
) => evaluatePeriods(
  states,
  periodsBetween(
    habit,
    _historyStart(states, todayKey),
    todayKey,
    weekStartsOn,
  ),
  todayKey,
);

// ─── Streaks and rates ──────────────────────────────────────────────────────

/// Excluded periods bridge rather than break, and a short in-progress period is passed over.
int currentStreak(
  Habit habit,
  CheckinStates states,
  int todayMs, [
  int weekStartsOn = 0,
]) {
  final results = _evaluateHistory(
    habit,
    states,
    dateKeyFromMs(todayMs),
    weekStartsOn,
  );
  var streak = 0;
  for (final r in results.reversed) {
    if (r.target == 0) continue;
    if (r.met) {
      streak++;
    } else if (!r.inProgress) {
      break;
    }
  }
  return streak;
}

PeriodResult? currentPeriod(
  Habit habit,
  CheckinStates states,
  int todayMs, [
  int weekStartsOn = 0,
]) {
  final key = dateKeyFromMs(todayMs);
  return evaluatePeriods(
    states,
    periodsBetween(habit, key, key, weekStartsOn),
    key,
  ).firstOrNull;
}

/// Also true once recorded today, otherwise ticking a habit would make it vanish along with its undo.
bool isActiveToday(
  Habit habit,
  CheckinStates states,
  int todayMs, [
  int weekStartsOn = 0,
]) {
  if (habit.archivedAt != null) return false;
  if (states[dateKeyFromMs(todayMs)] != null) return true;
  final p = currentPeriod(habit, states, todayMs, weekStartsOn);
  return p != null && p.target > 0 && !p.met;
}

int bestStreak(
  Habit habit,
  CheckinStates states,
  int todayMs, [
  int weekStartsOn = 0,
]) {
  var best = 0, run = 0;
  for (final r in _evaluateHistory(
    habit,
    states,
    dateKeyFromMs(todayMs),
    weekStartsOn,
  )) {
    if (r.target == 0) continue;
    if (r.met) {
      run++;
      best = math.max(best, run);
    } else if (!r.inProgress) {
      run = 0;
    }
  }
  return best;
}

typedef CompletionRate = ({int periods, int met, double rate});

/// Excluded periods and an unfinished final one are left out, not counted as failures.
CompletionRate completionRate(
  Habit habit,
  CheckinStates states,
  int fromMs,
  int toMs, [
  int weekStartsOn = 0,
]) {
  final todayKey = dateKeyFromMs(toMs);
  var counted = 0, met = 0;
  for (final r in evaluatePeriods(
    states,
    periodsBetween(habit, dateKeyFromMs(fromMs), todayKey, weekStartsOn),
    todayKey,
  )) {
    if (r.target == 0) continue;
    if (r.inProgress && !r.met) continue;
    counted++;
    if (r.met) met++;
  }
  return (periods: counted, met: met, rate: counted == 0 ? 0.0 : met / counted);
}

int totalCheckins(CheckinStates states) =>
    states.values.where((s) => s == CheckinState.done).length;

String? nextDue(
  Habit habit,
  CheckinStates states,
  int todayMs, [
  int weekStartsOn = 0,
]) {
  final todayKey = dateKeyFromMs(todayMs);
  for (final r in evaluatePeriods(
    states,
    periodsBetween(habit, todayKey, shiftDateKey(todayKey, 366), weekStartsOn),
    todayKey,
  )) {
    if (r.target == 0 || r.met) continue;
    for (final day in r.period.scheduled) {
      if (day.compareTo(todayKey) >= 0 && states[day] == null) return day;
    }
  }
  return null;
}

/// Loop Habit Tracker's strength curve: an exponential moving average that dips on a miss but never
/// resets. Skipped, off-schedule and short in-progress periods carry the score forward.
List<({String date, double score})> strengthSeries(
  Habit habit,
  CheckinStates states,
  int fromMs,
  int toMs, [
  int weekStartsOn = 0,
]) {
  final fromKey = dateKeyFromMs(fromMs);
  final toKey = dateKeyFromMs(toMs);
  final periods = periodsBetween(
    habit,
    _historyStart(states, fromKey),
    toKey,
    weekStartsOn,
  );
  final segments = scheduleSegments(habit, weekStartsOn);
  final points = <({String date, double score})>[];
  var score = 0.0;
  for (final r in evaluatePeriods(states, periods, toKey)) {
    final settled = r.target > 0 && !(r.inProgress && !r.met);
    if (settled) {
      final s = _segmentAt(segments, r.period.from).schedule;
      final span = daysBetweenKeys(r.period.from, r.period.to) + 1;
      final decay = math
          .pow(math.pow(0.5, math.sqrt(goalFrequency(s)) / 13), span)
          .toDouble();
      score = score * decay + (r.met ? 1 - decay : 0);
    }
    if (r.period.to.compareTo(fromKey) >= 0) {
      points.add((date: r.period.to, score: score));
    }
  }
  return points;
}

double currentStrength(
  Habit habit,
  CheckinStates states,
  int todayMs, [
  int weekStartsOn = 0,
]) {
  final s = strengthSeries(habit, states, todayMs, todayMs, weekStartsOn);
  return s.isEmpty ? 0 : s.last.score;
}

// ─── The week strip ─────────────────────────────────────────────────────────

/// How a strip circle is drawn (spec/habits.md, "Week strip").
enum DayState { done, skipped, missed, open, off }

/// Every day before the shown one is settled: due and not recorded means missed. The shown day is
/// still open; so are days before the habit existed, which nobody could have missed.
DayState dayStateOn(
  Habit habit,
  CheckinStates states,
  String day,
  String shownDay, [
  int weekStartsOn = 0,
]) {
  final st = states[day];
  if (st == CheckinState.done) return DayState.done;
  if (st == CheckinState.skip) return DayState.skipped;
  if (!isScheduledOn(habit, day, weekStartsOn)) return DayState.off;
  final createdKey = habit.createdAt > 0 ? dateKeyFromMs(habit.createdAt) : '';
  if (day != shownDay &&
      day.compareTo(shownDay) < 0 &&
      day.compareTo(createdKey) >= 0) {
    return DayState.missed;
  }
  return DayState.open;
}
