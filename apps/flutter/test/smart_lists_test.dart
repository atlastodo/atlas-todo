// The smart-list rules (packages/todo-core/src/smartLists.ts and smartLists.test.ts).

import 'package:atlas/core/smart_lists.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/zones.dart';

void main() {
  final now = DateTime(2026, 7, 2, 12).millisecondsSinceEpoch;
  int day(int d, [int h = 9]) => DateTime(2026, 7, d, h).millisecondsSinceEpoch;

  test('overdue is strictly before now, open only', () {
    expect(isOverdue(task('a', dueAt: now - 1), now), isTrue);
    expect(isOverdue(task('a', dueAt: now), now), isFalse);
    expect(
      isOverdue(task('a', dueAt: now - 1, isCompleted: true), now),
      isFalse,
    );
    expect(isOverdue(task('a'), now), isFalse);
  });

  test('inbox holds open top-level tasks without a project', () {
    final tasks = [
      task('in'),
      task('sub', parentId: 'in'),
      task('proj', projectId: 'p'),
      task('done', isCompleted: true),
    ];
    expect(inboxTasks(tasks).map((t) => t.id), ['in']);
  });

  test('L-2: today covers overdue and due today, partitioned', () {
    final tasks = [
      task('late', dueAt: day(1)),
      task('now', dueAt: day(2, 20)),
      task('later', dueAt: day(3)),
      task('undated'),
    ];
    expect(todayTasks(tasks, now).map((t) => t.id), ['late', 'now']);
    final p = partitionToday(tasks, now);
    expect(p.overdue.map((t) => t.id), ['late']);
    expect(p.today.map((t) => t.id), ['now']);
  });

  test('a task earlier today is overdue but still in Today', () {
    final p = partitionToday([task('morning', dueAt: day(2, 8))], now);
    expect(p.overdue.map((t) => t.id), ['morning']);
  });

  test('upcoming is from tomorrow, by due date', () {
    final tasks = [
      task('far', dueAt: day(9)),
      task('today', dueAt: day(2, 20)),
      task('next', dueAt: day(3)),
    ];
    expect(upcomingTasks(tasks, now).map((t) => t.id), ['next', 'far']);
  });
}
