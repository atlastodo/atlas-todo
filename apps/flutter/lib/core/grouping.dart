// Grouping and sorting for task-list views, after packages/todo-core/src/grouping.ts
// (Atlas Todo, AGPL-3.0-only). The engine returns stable keys; the view maps a key to a title.

import '../data/models.dart';
import '../data/store.dart';
import 'zoned_time.dart';

class TaskGroup {
  TaskGroup(
    this.key,
    this.title,
    this.tasks, {
    this.danger = false,
    this.color,
  });
  final String key;
  final String title;
  final List<Task> tasks;
  final bool danger;
  final String? color;
}

int _byManual(Task a, Task b) {
  final c = a.sortOrder.compareTo(b.sortOrder);
  return c != 0 ? c : a.createdAt.compareTo(b.createdAt);
}

int Function(Task, Task) taskComparator(SortBy sortBy) => switch (sortBy) {
  SortBy.due => (a, b) {
    if (a.dueAt == null && b.dueAt == null) return _byManual(a, b);
    if (a.dueAt == null) return 1;
    if (b.dueAt == null) return -1;
    final c = a.dueAt!.compareTo(b.dueAt!);
    return c != 0 ? c : _byManual(a, b);
  },
  SortBy.priority => (a, b) {
    final c = a.priority.compareTo(b.priority);
    return c != 0 ? c : _byManual(a, b);
  },
  SortBy.alpha => (a, b) {
    final c = a.title.toLowerCase().compareTo(b.title.toLowerCase());
    return c != 0 ? c : _byManual(a, b);
  },
  SortBy.created => (a, b) {
    final c = b.createdAt.compareTo(a.createdAt);
    return c != 0 ? c : _byManual(a, b);
  },
  SortBy.modified => (a, b) {
    final c = b.updatedAt.compareTo(a.updatedAt);
    return c != 0 ? c : _byManual(a, b);
  },
  SortBy.manual => _byManual,
};

List<Task> sortTasks(Iterable<Task> tasks, SortBy sortBy) =>
    tasks.toList()..sort(taskComparator(sortBy));

String completedBucket(int completedAt, int now) {
  final daysAgo = -dayOffset(completedAt, now);
  if (daysAgo <= 0) return 'today';
  if (daysAgo < 7) return 'thisWeek';
  if (daysAgo < 30) return 'thisMonth';
  return 'older';
}

String _dateBucket(Task t, int now) {
  if (t.dueAt == null) return 'none';
  if (!t.isCompleted && t.dueAt! < now) return 'overdue';
  final off = dayOffset(t.dueAt!, now);
  if (off <= 0) return 'today';
  if (off == 1) return 'tomorrow';
  if (off <= 7) return 'week';
  return 'later';
}

const _dateTitles = {
  'overdue': 'Overdue',
  'today': 'Today',
  'tomorrow': 'Tomorrow',
  'week': 'This week',
  'later': 'Later',
  'none': 'No date',
};

/// Empty groups are omitted. Only label grouping lists a task more than once.
List<TaskGroup> groupTasks(
  List<Task> tasks,
  GroupBy groupBy,
  SortBy sortBy,
  AppStore store,
) {
  final now = store.now;
  if (groupBy == GroupBy.none) {
    return tasks.isEmpty
        ? []
        : [TaskGroup('all', '', sortTasks(tasks, sortBy))];
  }
  final buckets = <String, List<Task>>{};
  void push(String k, Task t) => (buckets[k] ??= []).add(t);
  late List<(String, String, String?)> order; // key, title, color

  switch (groupBy) {
    case GroupBy.date:
      for (final t in tasks) {
        push(_dateBucket(t, now), t);
      }
      order = [for (final e in _dateTitles.entries) (e.key, e.value, null)];
    case GroupBy.priority:
      for (final t in tasks) {
        push(t.priority == 4 ? 'none' : 'p${t.priority}', t);
      }
      order = [
        ('p1', 'Priority 1', '#ef4444'),
        ('p2', 'Priority 2', '#f97316'),
        ('p3', 'Priority 3', '#3b82f6'),
        ('none', 'No priority', null),
      ];
    case GroupBy.project:
      for (final t in tasks) {
        push(t.projectId ?? 'inbox', t);
      }
      order = [
        for (final p in store.activeProjects) (p.id, p.name, p.color),
        ('inbox', 'Inbox', null),
      ];
    case GroupBy.label:
      for (final t in tasks) {
        if (t.labelIds.isEmpty) {
          push('none', t);
        } else {
          for (final id in t.labelIds) {
            push(id, t);
          }
        }
      }
      order = [
        for (final l in store.labels) (l.id, l.name, l.color),
        ('none', 'No label', null),
      ];
    case GroupBy.none:
      order = [];
  }

  return [
    for (final (key, title, color) in order)
      if (buckets[key]?.isNotEmpty ?? false)
        TaskGroup(
          key,
          title,
          sortTasks(buckets[key]!, sortBy),
          danger: key == 'overdue',
          color: color,
        ),
  ];
}

/// Completed view: by completion recency, newest first.
List<TaskGroup> groupCompleted(List<Task> tasks, int now) {
  const titles = {
    'today': 'Today',
    'thisWeek': 'This week',
    'thisMonth': 'This month',
    'older': 'Older',
  };
  final buckets = <String, List<Task>>{};
  for (final t in tasks) {
    (buckets[t.completedAt != null
                ? completedBucket(t.completedAt!, now)
                : 'older'] ??=
            [])
        .add(t);
  }
  return [
    for (final e in titles.entries)
      if (buckets[e.key]?.isNotEmpty ?? false)
        TaskGroup(
          e.key,
          e.value,
          buckets[e.key]!..sort(
            (a, b) => (b.completedAt ?? 0).compareTo(a.completedAt ?? 0),
          ),
        ),
  ];
}
