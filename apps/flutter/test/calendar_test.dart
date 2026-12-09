// Ported from packages/todo-core/src/calendar.test.ts.

import 'package:atlas/core/calendar.dart';
import 'package:atlas/core/zoned_time.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/zones.dart';

void main() {
  int local(int y, int m0, int d, [int h = 0]) =>
      DateTime(y, m0 + 1, d, h).millisecondsSinceEpoch;
  int u(int y, int m0, int d, [int h = 0, int min = 0]) =>
      DateTime.utc(y, m0 + 1, d, h, min).millisecondsSinceEpoch;
  const utc = UtcZone();

  group('weekdayLabels', () {
    test('Sunday first for 0', () {
      expect(weekdayLabels(0).first, 'Sun');
      expect(weekdayLabels(0), hasLength(7));
    });
    test('Monday first for 1', () {
      expect(weekdayLabels(1).first, 'Mon');
      expect(weekdayLabels(1).last, 'Sun');
    });
  });

  group('monthGrid', () {
    test('covers exactly the days of the month in 7-cell rows', () {
      final weeks = monthGrid(2026, 0, 0);
      for (final w in weeks) {
        expect(w, hasLength(7));
      }
      final inMonth = weeks.expand((w) => w).where((c) => c.inMonth).toList();
      expect(inMonth, hasLength(31));
      expect(inMonth.first.day, 1);
      expect(inMonth.last.day, 31);
    });
    test('aligns the first column to the week start', () {
      expect(
        DateTime.fromMillisecondsSinceEpoch(monthGrid(2026, 6, 0)[0][0].date)
                .weekday %
            7,
        0,
      );
      expect(
        DateTime.fromMillisecondsSinceEpoch(monthGrid(2026, 6, 1)[0][0].date)
                .weekday %
            7,
        1,
      );
    });
    test('uses local start of day for each cell', () {
      final first = monthGrid(
        2026,
        6,
        0,
      ).expand((w) => w).firstWhere((c) => c.inMonth && c.day == 1);
      expect(first.date, startOfDay(local(2026, 6, 1)));
    });
  });

  test('tasksByDay buckets active tasks by due day, skipping completed and undated', () {
    final day = startOfDay(local(2026, 6, 3, 9));
    final map = tasksByDay([
      task('a', dueAt: local(2026, 6, 3, 9)),
      task('b', dueAt: local(2026, 6, 3, 20)),
      task('c', dueAt: local(2026, 6, 4, 9)),
      task('d'),
      task('e', dueAt: day, isCompleted: true),
    ]);
    expect(map[day]!.map((t) => t.id).toList()..sort(), ['a', 'b']);
    expect(map.containsKey(startOfDay(local(2026, 6, 4))), isTrue);
  });

  test(
    'weekDays returns 7 days aligned to the week start, holding the anchor',
    () {
      final anchor = local(2026, 6, 15, 12);
      final sun = weekDays(anchor, 0), mon = weekDays(anchor, 1);
      expect(sun, hasLength(7));
      expect(DateTime.fromMillisecondsSinceEpoch(sun[0].date).weekday % 7, 0);
      expect(DateTime.fromMillisecondsSinceEpoch(mon[0].date).weekday % 7, 1);
      expect(sun.any((c) => c.date == startOfDay(anchor)), isTrue);
      expect(mon.any((c) => c.date == startOfDay(anchor)), isTrue);
    },
  );

  test('isoWeek, including year boundaries', () {
    expect(isoWeek(u(2024, 0, 1), utc), 1);
    expect(isoWeek(u(2023, 0, 1), utc), 52);
    expect(isoWeek(u(2021, 0, 1), utc), 53);
    expect(isoWeek(u(2020, 11, 31), utc), 53);
    expect(isoWeek(u(2026, 6, 2), utc), 27);
  });

  group('isAllDayTask and partitionDayTasks', () {
    test('all-day is 23:59', () {
      expect(isAllDayTask(endOfDay(u(2026, 6, 3), utc), utc), isTrue);
      expect(isAllDayTask(u(2026, 6, 3, 14, 30), utc), isFalse);
    });
    test('partitions into all-day and timed', () {
      final r = partitionDayTasks([
        task('1', dueAt: endOfDay(u(2026, 6, 3), utc)),
        task('3', dueAt: u(2026, 6, 3, 14)),
        task('2', dueAt: u(2026, 6, 3, 9, 15), estimateMin: 45),
      ], utc);
      expect(r.allDay.map((t) => t.id), ['1']);
      expect(
        r.timed.map(
          (x) => [x.task.id, x.startHour, x.startMinute, x.durationMin],
        ),
        [
          ['2', 9, 15, 45],
          ['3', 14, 0, 30],
        ],
      );
    });
  });

  test(
    'a zone other than the device one',
    () => expect(zone('UTC'), isA<UtcZone>()),
  );
}
