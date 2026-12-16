// The Today screen's plan-my-day review, ported from packages/todo-core/src/planDay.ts.
// Spec: spec/lists.md, "Plan day". Tests: test/plan_day_test.dart.
// The only persisted outcome is due-date changes ([planDayWrites]).

import '../data/models.dart';
import 'smart_lists.dart';
import 'zoned_time.dart';

const planDayHorizonDays = 7;

enum PlanDayBucket { overdue, today, upcoming }

typedef PlanDayItem = ({Task task, PlanDayBucket bucket});

List<PlanDayItem> planDayItems(
  Iterable<Task> tasks,
  int now, [
  TimeZoneRules? zone,
]) {
  final p = partitionToday(tasks, now, zone);
  return [
    for (final t in p.overdue) (task: t, bucket: PlanDayBucket.overdue),
    for (final t in p.today) (task: t, bucket: PlanDayBucket.today),
  ];
}

List<Task> planDayUpcoming(
  Iterable<Task> tasks,
  int now, [
  TimeZoneRules? zone,
  int days = planDayHorizonDays,
]) => upcomingTasks(
  tasks,
  now,
  zone,
).where((t) => dayOffset(t.dueAt!, now, zone) <= days).toList();

typedef PlanDayOption = ({int offset, int dueAt});

/// The same instants a quick reschedule writes.
List<PlanDayOption> planDayPostponeOptions(
  int now, [
  TimeZoneRules? zone,
  int days = planDayHorizonDays,
]) => [
  for (var i = 1; i <= days; i++)
    (offset: i, dueAt: endOfDay(addDays(now, i, zone), zone)),
];

sealed class PlanDayDecision {
  const PlanDayDecision();
}

class Keep extends PlanDayDecision {
  const Keep();
}

class Postpone extends PlanDayDecision {
  const Postpone(this.dueAt);
  final int dueAt;
}

class Later extends PlanDayDecision {
  const Later();
}

typedef PlanDayWrite = ({String id, int dueAt});

/// Equal-value writes are skipped to keep undo honest.
List<PlanDayWrite> planDayWrites(
  List<PlanDayItem> items,
  Map<String, PlanDayDecision?> decisions,
  int todayEnd,
) {
  final writes = <PlanDayWrite>[];
  for (final item in items) {
    final decision = decisions[item.task.id];
    final int? to = switch (decision) {
      null || Later() => null,
      Postpone(:final dueAt) => dueAt,
      Keep() => item.bucket == PlanDayBucket.upcoming ? todayEnd : null,
    };
    if (to == null || item.task.dueAt == to) continue;
    writes.add((id: item.task.id, dueAt: to));
  }
  return writes;
}
