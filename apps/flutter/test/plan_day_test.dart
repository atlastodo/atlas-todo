// Ported from packages/todo-core/src/planDay.test.ts.

import 'package:atlas/core/plan_day.dart';
import 'package:atlas/core/zoned_time.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/zones.dart';

void main() {
  final now = DateTime(2026, 7, 2, 12).millisecondsSinceEpoch; // a Thursday
  int day(int y, int m0, int d, [int h = 9]) =>
      DateTime(y, m0 + 1, d, h).millisecondsSinceEpoch;

  group('planDayItems', () {
    test('overdue first, then today\'s, in list order', () {
      final tasks = [
        task('today1', dueAt: day(2026, 6, 2, 20)),
        task('overdue1', dueAt: day(2026, 6, 1)),
        task('today2', dueAt: day(2026, 6, 2, 14)),
        task('overdue2', dueAt: day(2026, 5, 20)),
      ];
      expect(planDayItems(tasks, now).map((i) => i.task.id), [
        'overdue1',
        'overdue2',
        'today1',
        'today2',
      ]);
      expect(planDayItems(tasks, now).map((i) => i.bucket), [
        PlanDayBucket.overdue,
        PlanDayBucket.overdue,
        PlanDayBucket.today,
        PlanDayBucket.today,
      ]);
    });
    test('leaves out completed, future and undated', () {
      expect(
        planDayItems([
          task('done', dueAt: day(2026, 6, 1), isCompleted: true),
          task('future', dueAt: day(2026, 6, 5)),
          task('nodue'),
        ], now),
        isEmpty,
      );
    });
  });

  group('planDayUpcoming', () {
    test('the next 7 days, excluding today and beyond, ascending', () {
      final tasks = [
        task('beyond', dueAt: day(2026, 6, 10)),
        task('seventh', dueAt: day(2026, 6, 9, 8)),
        task('tomorrow', dueAt: day(2026, 6, 3)),
        task('today', dueAt: day(2026, 6, 2, 20)),
        task('overdue', dueAt: day(2026, 6, 1)),
        task('done', dueAt: day(2026, 6, 3), isCompleted: true),
      ];
      expect(planDayUpcoming(tasks, now).map((t) => t.id), [
        'tomorrow',
        'seventh',
      ]);
    });
    test('follows the zone deciding a task\'s day', () {
      final n = DateTime.utc(2026, 7, 15, 12).millisecondsSinceEpoch;
      final t = task(
        'edge',
        dueAt: DateTime.utc(2026, 7, 16, 2).millisecondsSinceEpoch,
      );
      expect(planDayUpcoming([t], n, const UtcZone()).map((x) => x.id), [
        'edge',
      ]);
      expect(planDayUpcoming([t], n, zone('America/New_York')), isEmpty);
    });
  });

  test('postpone options: one per day, tomorrow first, at 23:59', () {
    final o = planDayPostponeOptions(now);
    expect(o, hasLength(planDayHorizonDays));
    expect(o[0], (offset: 1, dueAt: endOfDay(day(2026, 6, 3))));
    expect(o[6], (offset: 7, dueAt: endOfDay(day(2026, 6, 9))));
    for (final x in o) {
      expect(endOfDay(x.dueAt), x.dueAt);
    }
  });

  group('planDayWrites', () {
    final overdue = task('overdue', dueAt: day(2026, 6, 1));
    final today = task('today', dueAt: day(2026, 6, 2, 20));
    final brought = task('brought', dueAt: day(2026, 7, 3));
    final items = <PlanDayItem>[
      (task: overdue, bucket: PlanDayBucket.overdue),
      (task: today, bucket: PlanDayBucket.today),
      (task: brought, bucket: PlanDayBucket.upcoming),
    ];
    final todayEnd = endOfDay(day(2026, 6, 2));

    test('a postpone writes its chosen day', () {
      final tomorrow = endOfDay(day(2026, 6, 3));
      expect(planDayWrites(items, {'overdue': Postpone(tomorrow)}, todayEnd), [
        (id: 'overdue', dueAt: tomorrow),
      ]);
    });
    test('keeping an upcoming task moves it to today; keeping a listed one does not', () {
      expect(
        planDayWrites(items, {
          'brought': const Keep(),
          'today': const Keep(),
        }, todayEnd),
        [(id: 'brought', dueAt: todayEnd)],
      );
    });
    test('nothing for later or undecided', () {
      expect(
        planDayWrites(items, {
          'overdue': const Later(),
          'today': null,
          'brought': const Later(),
        }, todayEnd),
        isEmpty,
      );
    });
    test('skips a write that would not change the date', () {
      final moved = task('moved', dueAt: todayEnd);
      expect(
        planDayWrites(
          [(task: moved, bucket: PlanDayBucket.upcoming)],
          {'moved': const Keep()},
          todayEnd,
        ),
        isEmpty,
      );
    });
  });
}
