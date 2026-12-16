// Ported from packages/todo-core/src/stats.test.ts.

import 'package:atlas/core/stats.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/zones.dart';

void main() {
  // 2026-07-06 is a Monday.
  int at(int day, [int hour = 12]) =>
      DateTime(2026, 7, day, hour).millisecondsSinceEpoch;
  done(String id, int day, [String? project]) =>
      task(id, isCompleted: true, completedAt: at(day), projectId: project);

  group('stats aggregates', () {
    final tasks = [
      done('a', 6, 'p1'),
      done('b', 6, 'p1'),
      done('c', 7, 'p2'),
      done('d', 10),
      task('open'),
    ];

    test('by day, zero-filling the range', () {
      expect(completionsByDay(tasks, at(6, 0), at(8, 23)), [
        (date: '2026-07-06', count: 2),
        (date: '2026-07-07', count: 1),
        (date: '2026-07-08', count: 0),
      ]);
    });
    test('by week (Monday start)', () {
      expect(
        completionsByWeek([...tasks, done('e', 13)], at(6, 0), at(13, 23), 1),
        [
          (weekStart: '2026-07-06', count: 4),
          (weekStart: '2026-07-13', count: 1),
        ],
      );
    });
    test('by project, most first', () {
      expect(completionsByProject(tasks, at(6, 0), at(10, 23)), [
        (projectId: 'p1', count: 2),
        (projectId: 'p2', count: 1),
        (projectId: null, count: 1),
      ]);
    });
    test('total in range, ignoring open tasks', () {
      expect(totalCompleted(tasks, at(6, 0), at(10, 23)), 4);
      expect(totalCompleted(tasks, at(6, 0), at(6, 23)), 2);
    });
    test('karma streak with today grace', () {
      expect(completedStreak(tasks, at(8, 9)), 2);
      expect(completedStreak(tasks, at(7, 9)), 2);
      expect(completedStreak(tasks, at(10, 9)), 1);
    });
    test('completed history newest first', () {
      expect(completedHistory(tasks, '').map((t) => t.id), [
        'd',
        'c',
        'a',
        'b',
      ]);
      expect(completedHistory(tasks, 'C').map((t) => t.id), ['c']);
    });
  });

  group('in the preferred time zone', () {
    final kiri = zone('Pacific/Kiritimati');
    int u(int d, int h, [int m = 0]) =>
        DateTime.utc(2026, 7, d, h, m).millisecondsSinceEpoch;
    test('buckets by the zone\'s calendar day', () {
      final tasks = [task('a', isCompleted: true, completedAt: u(6, 11))];
      expect(completionsByDay(tasks, u(6, 10), u(7, 9, 59), kiri), [
        (date: '2026-07-07', count: 1),
      ]);
      expect(completionsByWeek(tasks, u(6, 10), u(7, 9, 59), 1, kiri), [
        (weekStart: '2026-07-06', count: 1),
      ]);
    });
    test('counts the streak in the zone\'s days', () {
      final tasks = [
        task('a', isCompleted: true, completedAt: u(6, 9)),
        task('b', isCompleted: true, completedAt: u(6, 11)),
      ];
      expect(completedStreak(tasks, u(7, 9), kiri), 2);
    });
  });
}
