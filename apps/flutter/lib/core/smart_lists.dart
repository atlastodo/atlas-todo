// The Inbox / Today / Upcoming smart lists, ported from packages/todo-core/src/smartLists.ts.
// Spec: spec/lists.md. Tests: test/smart_lists_test.dart.

import '../data/models.dart';
import 'zoned_time.dart';

bool isOverdue(Task t, int now) =>
    !t.isCompleted && t.dueAt != null && t.dueAt! < now;

/// Subtasks are excluded as rows; the list pulls them back in under their root.
List<Task> inboxTasks(Iterable<Task> tasks) => tasks
    .where((t) => !t.isCompleted && t.projectId == null && t.parentId == null)
    .toList();

List<Task> todayTasks(Iterable<Task> tasks, int now, [TimeZoneRules? zone]) =>
    tasks
        .where(
          (t) =>
              !t.isCompleted &&
              t.dueAt != null &&
              dayOffset(t.dueAt!, now, zone) <= 0,
        )
        .toList();

({List<Task> overdue, List<Task> today}) partitionToday(
  Iterable<Task> tasks,
  int now, [
  TimeZoneRules? zone,
]) {
  final inScope = todayTasks(tasks, now, zone);
  return (
    overdue: inScope.where((t) => isOverdue(t, now)).toList(),
    today: inScope.where((t) => !isOverdue(t, now)).toList(),
  );
}

List<Task> openTasks(Iterable<Task> tasks) =>
    tasks.where((t) => !t.isCompleted).toList();

List<Task> upcomingTasks(
  Iterable<Task> tasks,
  int now, [
  TimeZoneRules? zone,
]) =>
    tasks
        .where(
          (t) =>
              !t.isCompleted &&
              t.dueAt != null &&
              dayOffset(t.dueAt!, now, zone) > 0,
        )
        .toList()
      ..sort((a, b) => a.dueAt!.compareTo(b.dueAt!));
