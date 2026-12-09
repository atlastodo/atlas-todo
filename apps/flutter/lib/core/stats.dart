// Productivity aggregates over completed tasks, ported from packages/todo-core/src/stats.ts.
// Spec: spec/stats.md. Tests: test/stats_test.dart.
// Days are keyed by calendar date in the zone; iteration walks whole date keys (DST-safe).

import '../data/models.dart';
import 'habits.dart' show shiftDateKey, startOfWeekKey;
import 'zoned_time.dart';

const _maxBuckets = 366 * 5;

typedef DayCount = ({String date, int count});
typedef WeekCount = ({String weekStart, int count});
typedef ProjectCount = ({String? projectId, int count});

bool _doneIn(Task t, int fromMs, int toMs) =>
    t.isCompleted &&
    t.completedAt != null &&
    t.completedAt! >= fromMs &&
    t.completedAt! <= toMs;

List<DayCount> completionsByDay(
  Iterable<Task> tasks,
  int fromMs,
  int toMs, [
  TimeZoneRules? zone,
]) {
  final counts = <String, int>{};
  for (final t in tasks) {
    if (_doneIn(t, fromMs, toMs)) {
      counts.update(
        dayKey(t.completedAt!, zone),
        (n) => n + 1,
        ifAbsent: () => 1,
      );
    }
  }
  final out = <DayCount>[];
  final end = dayKey(toMs, zone);
  var key = dayKey(fromMs, zone);
  for (var i = 0; i < _maxBuckets && key.compareTo(end) <= 0; i++) {
    out.add((date: key, count: counts[key] ?? 0));
    key = shiftDateKey(key, 1);
  }
  return out;
}

List<WeekCount> completionsByWeek(
  Iterable<Task> tasks,
  int fromMs,
  int toMs, [
  int weekStartsOn = 0,
  TimeZoneRules? zone,
]) {
  final counts = <String, int>{};
  for (final t in tasks) {
    if (_doneIn(t, fromMs, toMs)) {
      counts.update(
        startOfWeekKey(dayKey(t.completedAt!, zone), weekStartsOn),
        (n) => n + 1,
        ifAbsent: () => 1,
      );
    }
  }
  final out = <WeekCount>[];
  final end = dayKey(toMs, zone);
  var key = startOfWeekKey(dayKey(fromMs, zone), weekStartsOn);
  for (var i = 0; i < _maxBuckets && key.compareTo(end) <= 0; i++) {
    out.add((weekStart: key, count: counts[key] ?? 0));
    key = shiftDateKey(key, 7);
  }
  return out;
}

List<ProjectCount> completionsByProject(
  Iterable<Task> tasks,
  int fromMs,
  int toMs,
) {
  final counts = <String?, int>{};
  for (final t in tasks) {
    if (_doneIn(t, fromMs, toMs)) {
      counts.update(t.projectId, (n) => n + 1, ifAbsent: () => 1);
    }
  }
  final out = [
    for (final e in counts.entries) (projectId: e.key, count: e.value),
  ];
  // A stable sort, like Array.prototype.sort.
  return _stableSort(out, (a, b) => b.count.compareTo(a.count));
}

int totalCompleted(Iterable<Task> tasks, int fromMs, int toMs) =>
    tasks.where((t) => _doneIn(t, fromMs, toMs)).length;

/// "Karma" streak: consecutive days ending today with a completed task. Today gets grace.
int completedStreak(Iterable<Task> tasks, int todayMs, [TimeZoneRules? zone]) {
  final days = {
    for (final t in tasks)
      if (t.isCompleted && t.completedAt != null) dayKey(t.completedAt!, zone),
  };
  final today = dayKey(todayMs, zone);
  var key = today;
  var streak = 0;
  for (var i = 0; i < _maxBuckets; i++) {
    if (days.contains(key)) {
      streak++;
    } else if (key != today) {
      break;
    }
    key = shiftDateKey(key, -1);
  }
  return streak;
}

List<Task> completedHistory(Iterable<Task> tasks, String query) {
  final q = query.trim().toLowerCase();
  final out = tasks
      .where(
        (t) =>
            t.isCompleted &&
            t.completedAt != null &&
            (q.isEmpty || t.title.toLowerCase().contains(q)),
      )
      .toList();
  return _stableSort(out, (a, b) => b.completedAt!.compareTo(a.completedAt!));
}

List<T> _stableSort<T>(List<T> list, int Function(T, T) cmp) {
  final indexed = [for (var i = 0; i < list.length; i++) (i, list[i])];
  indexed.sort((a, b) {
    final c = cmp(a.$2, b.$2);
    return c != 0 ? c : a.$1.compareTo(b.$1);
  });
  return [for (final e in indexed) e.$2];
}
