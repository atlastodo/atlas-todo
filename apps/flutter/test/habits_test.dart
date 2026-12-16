// Cases from packages/todo-core/src/habits.test.ts, so the port follows the original's engine.
// Spec: spec/habits.md.

import 'package:atlas/core/habits.dart';
import 'package:atlas/core/iana_zone.dart';
import 'package:atlas/core/zoned_time.dart';
import 'package:atlas/data/models.dart';
import 'package:flutter_test/flutter_test.dart';

Habit makeHabit({
  HabitGoal goal = HabitGoal.daily,
  List<int> days = const [],
  int target = 1,
  List<HabitSchedule> history = const [],
  int? archivedAt,
  int? createdAt,
}) => Habit(
  id: 'h1',
  name: 'Meditate',
  color: '#6366f1',
  goal: goal,
  days: days,
  target: target,
  scheduleHistory: history,
  archivedAt: archivedAt,
  // 2026-07-06 is a Monday.
  createdAt: createdAt ?? DateTime(2026, 7, 6, 12).millisecondsSinceEpoch,
);

CheckinStates states(Map<String, CheckinState> m) => m;
CheckinStates done(List<String> keys) => {
  for (final k in keys) k: CheckinState.done,
};
const d = CheckinState.done, s = CheckinState.skip;

/// Noon on a local calendar date.
int at(int y, int m, int day) => DateTime(y, m, day, 12).millisecondsSinceEpoch;

HabitSchedule sch(
  String from,
  HabitGoal g, {
  List<int> days = const [],
  int target = 1,
}) => HabitSchedule(from: from, goal: g, days: days, target: target);

void main() {
  group('date keys', () {
    test('cross month, year and leap-day boundaries', () {
      expect(shiftDateKey('2028-02-28', 1), '2028-02-29');
      expect(shiftDateKey('2028-02-29', 1), '2028-03-01');
      expect(shiftDateKey('2026-12-31', 1), '2027-01-01');
      expect(shiftDateKey('2026-01-01', -1), '2025-12-31');
    });
    test('weekday of a key, Sunday = 0', () {
      expect(weekdayOfKey('2026-07-05'), 0);
      expect(weekdayOfKey('2026-07-06'), 1);
      expect(weekdayOfKey('2026-07-11'), 6);
    });
    test(
      'TZ-1: dateKeyFromMs and dateKeyToMs honour TimeZoneRules.current',
      () {
        final prev = TimeZoneRules.current;
        addTearDown(() => TimeZoneRules.current = prev);
        final utcLate = DateTime.utc(2026, 7, 6, 22, 0).millisecondsSinceEpoch;
        TimeZoneRules.current = zoneByName('Asia/Tokyo');
        expect(dateKeyFromMs(utcLate), '2026-07-07');
        expect(
          dateKeyToMs('2026-07-07'),
          makeInstant(2026, 6, 7, 12, 0, 0, zoneByName('Asia/Tokyo')),
        );
        TimeZoneRules.current = zoneByName('America/New_York');
        expect(dateKeyFromMs(utcLate), '2026-07-06');
      },
    );
  });

  group('isScheduledOn (H-E-1)', () {
    test('honours the weekday selection for a daily habit', () {
      final mwf = makeHabit(days: [1, 3, 5]);
      expect(isScheduledOn(mwf, '2026-07-06'), isTrue);
      expect(isScheduledOn(mwf, '2026-07-07'), isFalse);
      expect(isScheduledOn(mwf, '2026-07-08'), isTrue);
    });
    test(
      'treats an empty weekday selection as every day',
      () => expect(isScheduledOn(makeHabit(), '2026-07-07'), isTrue),
    );
    test('ignores the weekday selection for flexible goals', () {
      expect(
        isScheduledOn(
          makeHabit(goal: HabitGoal.weekly, target: 3, days: [1, 3, 5]),
          '2026-07-07',
        ),
        isTrue,
      );
    });
  });

  group('periodsBetween (H-E-1, H-E-2)', () {
    test('a daily habit gets one period per day, off-days holding nothing', () {
      final p = periodsBetween(
        makeHabit(days: [1, 3, 5]),
        '2026-07-06',
        '2026-07-08',
      );
      expect(p, hasLength(3));
      expect(
        p[0],
        const HabitPeriod(
          from: '2026-07-06',
          to: '2026-07-06',
          scheduled: ['2026-07-06'],
          goal: 1,
        ),
      );
      expect(p[1].scheduled, isEmpty);
      expect(p[2].scheduled, ['2026-07-08']);
    });
    test('weekly periods align to the week start', () {
      final weekly = makeHabit(goal: HabitGoal.weekly, target: 3);
      final sun = periodsBetween(weekly, '2026-07-08', '2026-07-08', 0);
      expect([sun.single.from, sun.single.to], ['2026-07-05', '2026-07-11']);
      final mon = periodsBetween(weekly, '2026-07-08', '2026-07-08', 1);
      expect([mon.single.from, mon.single.to], ['2026-07-06', '2026-07-12']);
      expect(mon.single.scheduled, hasLength(7));
    });
    test('covers the whole span', () {
      expect(
        periodsBetween(
          makeHabit(goal: HabitGoal.weekly, target: 3),
          '2026-07-06',
          '2026-07-15',
          1,
        ).map((p) => p.from),
        ['2026-07-06', '2026-07-13'],
      );
    });
    test('interval habits tile N-day blocks from creation', () {
      final p = periodsBetween(
        makeHabit(goal: HabitGoal.interval, target: 3),
        '2026-07-06',
        '2026-07-12',
      );
      expect(p.map((x) => [x.from, x.to]), [
        ['2026-07-06', '2026-07-08'],
        ['2026-07-09', '2026-07-11'],
        ['2026-07-12', '2026-07-14'],
      ]);
    });
    test('interval blocks tile backwards off the same anchor', () {
      expect(
        periodsBetween(
          makeHabit(goal: HabitGoal.interval, target: 3),
          '2026-07-01',
          '2026-07-03',
        ).last.to,
        '2026-07-05',
      );
    });
  });

  group('schedule history (H-E-4)', () {
    final created = DateTime(2026, 6, 1, 12).millisecondsSinceEpoch;
    Habit adapalene(bool history) => makeHabit(
      createdAt: created,
      days: [1, 3, 4, 6],
      history: history
          ? [
              sch('2026-06-01', HabitGoal.daily, days: [1, 4]),
              sch('2026-06-29', HabitGoal.daily, days: [1, 3, 4, 6]),
            ]
          : const [],
    );
    final kept = done([
      '2026-06-01',
      '2026-06-04',
      '2026-06-08',
      '2026-06-11',
      '2026-06-15',
      '2026-06-18',
      '2026-06-22',
      '2026-06-25',
      '2026-06-29',
      '2026-07-01',
      '2026-07-02',
    ]);

    test(
      'keeps the streak alive when the schedule tightens',
      () => expect(currentStreak(adapalene(true), kept, at(2026, 7, 2)), 11),
    );
    test(
      'without the history the same days read as a collapsed streak',
      () => expect(currentStreak(adapalene(false), kept, at(2026, 7, 2)), 3),
    );
    test('judges a past day by the schedule in force then', () {
      expect(isScheduledOn(adapalene(true), '2026-06-24'), isFalse);
      expect(isScheduledOn(adapalene(true), '2026-07-01'), isTrue);
    });
    test(
      'a never-changed habit reads like one whose only version is its own',
      () {
        final never = makeHabit(createdAt: created, days: [1, 4]);
        final seeded = makeHabit(
          createdAt: created,
          days: [1, 4],
          history: [
            sch('2026-06-01', HabitGoal.daily, days: [1, 4]),
          ],
        );
        expect(
          periodsBetween(never, '2026-06-01', '2026-07-02'),
          periodsBetween(seeded, '2026-06-01', '2026-07-02'),
        );
        expect(currentStreak(never, kept, at(2026, 7, 2)), 10);
      },
    );
    test(
      'a backfill before the first version is judged by the oldest schedule',
      () {
        expect(isScheduledOn(adapalene(true), '2026-05-20'), isFalse);
        expect(isScheduledOn(adapalene(true), '2026-05-21'), isTrue);
      },
    );
    test('a weekly target change applies from the following week', () {
      final h = makeHabit(
        goal: HabitGoal.weekly,
        target: 5,
        history: [
          sch('2026-07-06', HabitGoal.weekly, target: 3),
          sch('2026-07-08', HabitGoal.weekly, target: 5),
        ],
      );
      expect(
        periodsBetween(
          h,
          '2026-07-06',
          '2026-07-15',
          1,
        ).map((p) => [p.from, p.goal]),
        [
          ['2026-07-06', 3],
          ['2026-07-13', 5],
        ],
      );
    });
    test('a period cut short by a change is excluded, not failed', () {
      final h = makeHabit(
        history: [
          sch('2026-07-06', HabitGoal.weekly, target: 3),
          sch('2026-07-08', HabitGoal.daily),
        ],
      );
      final p = periodsBetween(h, '2026-07-06', '2026-07-09', 1);
      expect([p[0].from, p[0].to, p[0].goal], ['2026-07-06', '2026-07-07', 0]);
      final st = done(['2026-07-06', '2026-07-08', '2026-07-09']);
      expect(evaluatePeriods(st, p, '2026-07-09')[0].target, 0);
      expect(currentStreak(h, st, at(2026, 7, 9), 1), 2);
    });
    test('interval blocks re-anchor at the change date', () {
      final h = makeHabit(
        goal: HabitGoal.interval,
        target: 2,
        history: [
          sch('2026-07-06', HabitGoal.interval, target: 3),
          sch('2026-07-10', HabitGoal.interval, target: 2),
        ],
      );
      expect(
        periodsBetween(
          h,
          '2026-07-06',
          '2026-07-13',
        ).map((p) => [p.from, p.to, p.goal]),
        [
          ['2026-07-06', '2026-07-08', 1],
          ['2026-07-09', '2026-07-09', 0],
          ['2026-07-10', '2026-07-11', 1],
          ['2026-07-12', '2026-07-13', 1],
        ],
      );
    });
  });

  group('appendScheduleChange', () {
    final now = at(2026, 7, 10);
    test('seeds the existing schedule before the first change', () {
      final h = appendScheduleChange(
        makeHabit(days: [1]),
        days: [1, 3],
        nowMs: now,
      )!;
      expect(h, [
        sch('2026-07-06', HabitGoal.daily, days: [1]),
        sch('2026-07-10', HabitGoal.daily, days: [1, 3]),
      ]);
    });
    test('replaces the same day\'s entry', () {
      final h = makeHabit(
        days: [1, 3],
        history: [
          sch('2026-07-06', HabitGoal.daily, days: [1]),
          sch('2026-07-10', HabitGoal.daily, days: [1, 3]),
        ],
      );
      expect(
        appendScheduleChange(h, days: [1, 3, 5], nowMs: now)!.last,
        sch('2026-07-10', HabitGoal.daily, days: [1, 3, 5]),
      );
    });
    test(
      'records nothing when no schedule field changes',
      () => expect(
        appendScheduleChange(
          makeHabit(days: [1]),
          days: [1],
          nowMs: now,
        ),
        isNull,
      ),
    );
    test('collapses a change undone on the same day', () {
      final h = makeHabit(
        goal: HabitGoal.weekly,
        target: 3,
        history: [
          sch('2026-07-06', HabitGoal.daily),
          sch('2026-07-10', HabitGoal.weekly, target: 3),
        ],
      );
      expect(
        appendScheduleChange(h, goal: HabitGoal.daily, target: 1, nowMs: now),
        [sch('2026-07-06', HabitGoal.daily)],
      );
    });
  });

  group('the skip rule (H-E-2)', () {
    List<PeriodResult> evaluate(
      Habit h,
      CheckinStates st,
      String from,
      String to,
      String today,
    ) => evaluatePeriods(st, periodsBetween(h, from, to, 1), today);
    test('a daily period whose only day was skipped is excluded', () {
      final r = evaluate(
        makeHabit(),
        {'2026-07-07': s},
        '2026-07-07',
        '2026-07-07',
        '2026-07-09',
      ).single;
      expect([r.skipped, r.target, r.met], [1, 0, false]);
    });
    test('a weekly target drops by the skipped days', () {
      final r = evaluate(
        makeHabit(goal: HabitGoal.weekly, target: 3),
        {
          '2026-07-06': s,
          '2026-07-07': s,
          '2026-07-08': s,
          '2026-07-09': s,
          '2026-07-10': s,
          '2026-07-11': d,
          '2026-07-12': d,
        },
        '2026-07-06',
        '2026-07-12',
        '2026-07-20',
      ).single;
      expect([r.target, r.done, r.met], [2, 2, true]);
    });
    test('a week with every day skipped is excluded', () {
      final st = {for (var i = 0; i < 7; i++) shiftDateKey('2026-07-06', i): s};
      expect(
        evaluate(
          makeHabit(goal: HabitGoal.weekly, target: 3),
          st,
          '2026-07-06',
          '2026-07-12',
          '2026-07-20',
        ).single.target,
        0,
      );
    });
    test('a skip never counts as a completion', () {
      final r = evaluate(
        makeHabit(goal: HabitGoal.weekly, target: 2),
        {'2026-07-06': d, '2026-07-07': s},
        '2026-07-06',
        '2026-07-12',
        '2026-07-20',
      ).single;
      expect([r.done, r.target, r.met], [1, 2, false]);
    });
  });

  group('currentStreak (H-E-3)', () {
    test(
      'daily: counts consecutive days',
      () => expect(
        currentStreak(
          makeHabit(),
          done(['2026-07-06', '2026-07-07', '2026-07-08']),
          at(2026, 7, 8),
        ),
        3,
      ),
    );
    test(
      'daily: breaks on a missed day',
      () => expect(
        currentStreak(
          makeHabit(),
          done(['2026-07-06', '2026-07-08']),
          at(2026, 7, 8),
        ),
        1,
      ),
    );
    test(
      'daily: today has grace',
      () => expect(
        currentStreak(
          makeHabit(),
          done(['2026-07-06', '2026-07-07']),
          at(2026, 7, 8),
        ),
        2,
      ),
    );
    test(
      'daily: off-days neither count nor break',
      () => expect(
        currentStreak(
          makeHabit(days: [1, 3, 5]),
          done(['2026-07-06', '2026-07-08', '2026-07-10']),
          at(2026, 7, 10),
        ),
        3,
      ),
    );
    test(
      'daily: a missed scheduled day breaks',
      () => expect(
        currentStreak(
          makeHabit(days: [1, 3, 5]),
          done(['2026-07-06', '2026-07-10']),
          at(2026, 7, 10),
        ),
        1,
      ),
    );
    test(
      'daily: bridges a skipped day',
      () => expect(
        currentStreak(makeHabit(), {
          '2026-07-06': d,
          '2026-07-07': s,
          '2026-07-08': d,
        }, at(2026, 7, 8)),
        2,
      ),
    );

    final weekly = makeHabit(goal: HabitGoal.weekly, target: 3);
    test('weekly: counts satisfied weeks', () {
      expect(
        currentStreak(
          weekly,
          done([
            '2026-06-22',
            '2026-06-24',
            '2026-06-26',
            '2026-06-29',
            '2026-07-01',
            '2026-07-03',
            '2026-07-06',
            '2026-07-07',
            '2026-07-08',
          ]),
          at(2026, 7, 8),
          1,
        ),
        3,
      );
    });
    test('weekly: a short in-progress week does not break', () {
      expect(
        currentStreak(
          weekly,
          done([
            '2026-06-22',
            '2026-06-24',
            '2026-06-26',
            '2026-06-29',
            '2026-07-01',
            '2026-07-03',
            '2026-07-06',
            '2026-07-07',
          ]),
          at(2026, 7, 8),
          1,
        ),
        2,
      );
    });
    test('weekly: a finished short week breaks', () {
      expect(
        currentStreak(
          weekly,
          done([
            '2026-06-22',
            '2026-06-24',
            '2026-06-26',
            '2026-06-29',
            '2026-07-01',
            '2026-07-06',
            '2026-07-07',
            '2026-07-08',
          ]),
          at(2026, 7, 8),
          1,
        ),
        1,
      );
    });
    test('weekly: follows the week start', () {
      final st = done(['2026-07-05', '2026-07-06', '2026-07-07']);
      expect(currentStreak(weekly, st, at(2026, 7, 7), 0), 1);
      expect(currentStreak(weekly, st, at(2026, 7, 7), 1), 0);
    });

    final every3 = makeHabit(goal: HabitGoal.interval, target: 3);
    test(
      'interval: counts satisfied blocks',
      () => expect(
        currentStreak(
          every3,
          done(['2026-07-06', '2026-07-10', '2026-07-13']),
          at(2026, 7, 13),
        ),
        3,
      ),
    );
    test(
      'interval: an empty block breaks',
      () => expect(
        currentStreak(
          every3,
          done(['2026-07-06', '2026-07-13']),
          at(2026, 7, 13),
        ),
        1,
      ),
    );
    test(
      'interval: an open block does not break',
      () => expect(
        currentStreak(
          every3,
          done(['2026-07-06', '2026-07-10']),
          at(2026, 7, 12),
        ),
        2,
      ),
    );
  });

  group('isActiveToday', () {
    final wed = at(2026, 7, 8);
    test(
      'wants a check-in on a scheduled day',
      () => expect(isActiveToday(makeHabit(), {}, wed), isTrue),
    );
    test('drops off on an unscheduled weekday', () {
      expect(isActiveToday(makeHabit(days: [1, 4]), {}, wed), isFalse);
      expect(
        isActiveToday(makeHabit(days: [1, 4]), {}, at(2026, 7, 9)),
        isTrue,
      );
    });
    test(
      'stays once done today',
      () =>
          expect(isActiveToday(makeHabit(), done(['2026-07-08']), wed), isTrue),
    );
    test(
      'stays once skipped today',
      () => expect(isActiveToday(makeHabit(), {'2026-07-08': s}, wed), isTrue),
    );
    test('a weekly goal asks until its week is met', () {
      final w = makeHabit(goal: HabitGoal.weekly, target: 3);
      expect(isActiveToday(w, done(['2026-07-06']), wed, 1), isTrue);
      expect(
        isActiveToday(
          w,
          done(['2026-07-06', '2026-07-07', '2026-07-09']),
          wed,
          1,
        ),
        isFalse,
      );
    });
    test('an interval habit stops once its block is met', () {
      final i = makeHabit(goal: HabitGoal.interval, target: 3);
      expect(isActiveToday(i, {}, wed), isTrue);
      expect(isActiveToday(i, done(['2026-07-06']), wed), isFalse);
    });
    test(
      'never an archived habit',
      () => expect(isActiveToday(makeHabit(archivedAt: 1), {}, wed), isFalse),
    );
  });

  group('bestStreak and completionRate', () {
    test('best is the longest run ever', () {
      final st = done([
        '2026-07-06',
        '2026-07-07',
        '2026-07-08',
        '2026-07-09',
        '2026-07-11',
        '2026-07-12',
      ]);
      expect(bestStreak(makeHabit(), st, at(2026, 7, 12)), 4);
      expect(currentStreak(makeHabit(), st, at(2026, 7, 12)), 2);
    });
    test('rate counts satisfied periods', () {
      final r = completionRate(
        makeHabit(days: [1, 3, 5]),
        done(['2026-07-06', '2026-07-08', '2026-07-13', '2026-07-17']),
        at(2026, 7, 6),
        at(2026, 7, 17),
        1,
      );
      expect([r.periods, r.met], [6, 4]);
      expect(r.rate, closeTo(4 / 6, 1e-5));
    });
    test('rate is 0 with nothing scheduled', () {
      final r = completionRate(
        makeHabit(days: [0]),
        {},
        at(2026, 7, 6),
        at(2026, 7, 8),
        1,
      );
      expect([r.periods, r.met, r.rate], [0, 0, 0]);
    });
    test('skipped periods are excluded from the rate', () {
      final r = completionRate(
        makeHabit(),
        {'2026-07-06': d, '2026-07-07': s, '2026-07-08': d},
        at(2026, 7, 6),
        at(2026, 7, 8),
        1,
      );
      expect([r.periods, r.met, r.rate], [2, 2, 1]);
    });
    test('an unfinished period is not held against you', () {
      final r = completionRate(
        makeHabit(goal: HabitGoal.weekly, target: 3),
        done(['2026-06-29', '2026-07-01', '2026-07-03', '2026-07-06']),
        at(2026, 6, 29),
        at(2026, 7, 8),
        1,
      );
      expect([r.periods, r.met, r.rate], [1, 1, 1]);
    });
  });

  group('strength (H-E-5)', () {
    test('rises with check-ins and never resets on a miss', () {
      final h = makeHabit(createdAt: at(2026, 6, 1));
      final keys = [for (var i = 0; i < 20; i++) shiftDateKey('2026-06-01', i)];
      final full = currentStrength(h, done(keys), at(2026, 6, 20));
      final missed = currentStrength(
        h,
        done(keys)..remove('2026-06-19'),
        at(2026, 6, 20),
      );
      expect(full, greaterThan(0.5));
      expect(missed, lessThan(full));
      expect(missed, greaterThan(0.4));
    });
  });
}
