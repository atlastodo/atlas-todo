// Ported from packages/todo-core/src/habitGroups.test.ts. The original's hiddenHabitIds also hides
// trashed groups; habits here have no trash, so those cases use archiving.

import 'package:atlas/core/habit_groups.dart';
import 'package:atlas/core/habits.dart';
import 'package:atlas/data/models.dart';
import 'package:flutter_test/flutter_test.dart';

/// 2026-07-06 is a Monday.
final created = DateTime(2026, 7, 6, 12).millisecondsSinceEpoch;
int at(int y, int m, int d) => DateTime(y, m, d, 12).millisecondsSinceEpoch;

Habit makeHabit({
  String id = 'h1',
  HabitKind kind = HabitKind.habit,
  String? parentId,
  HabitGoal goal = HabitGoal.daily,
  List<int> days = const [],
  int target = 1,
  int? archivedAt,
  int? createdAt,
  double sortOrder = 0,
}) => Habit(
  id: id,
  name: kind == HabitKind.group ? 'Skincare' : 'Meditate',
  color: '#6366f1',
  kind: kind,
  parentId: parentId,
  goal: goal,
  days: days,
  target: target,
  archivedAt: archivedAt,
  createdAt: createdAt ?? created,
  sortOrder: sortOrder,
);

Habit groupHabit({
  String id = 'g',
  String? parentId,
  double sortOrder = 0,
  int? archivedAt,
}) => makeHabit(
  id: id,
  kind: HabitKind.group,
  parentId: parentId,
  sortOrder: sortOrder,
  archivedAt: archivedAt,
);
CheckinStates done(List<String> keys) => {
  for (final k in keys) k: CheckinState.done,
};
HabitGroupMember member(Habit habit, [CheckinStates? states]) =>
    (habit: habit, states: states ?? {});

void main() {
  group('flattenHabitGroups', () {
    test('emits each group followed by its members, standalone habits keeping their place', () {
      final rows = flattenHabitGroups([
        makeHabit(id: 'solo', sortOrder: 1),
        groupHabit(id: 'g', sortOrder: 2),
        makeHabit(id: 'm2', parentId: 'g', sortOrder: 4),
        makeHabit(id: 'm1', parentId: 'g', sortOrder: 3),
      ]);
      expect(rows.map((r) => r.key), ['solo', 'g', 'm1', 'm2']);
      final g = rows[1] as GroupRow;
      expect((g.memberCount, g.expanded), (2, true));
      expect((rows[2] as HabitRow).depth, 1);
      expect((rows[0] as HabitRow).depth, 0);
    });

    test('renders a member whose group is gone at the top level rather than losing it', () {
      final rows = flattenHabitGroups([
        makeHabit(id: 'm', parentId: 'missing'),
      ]);
      expect(
        rows.single,
        isA<HabitRow>()
            .having((r) => r.depth, 'depth', 0)
            .having((r) => r.key, 'key', 'm'),
      );
    });

    test(
      'refuses to nest: a group named as a parent that is not one is ignored',
      () {
        final rows = flattenHabitGroups([
          makeHabit(id: 'a', sortOrder: 1),
          makeHabit(id: 'b', parentId: 'a', sortOrder: 2),
        ]);
        expect(
          [for (final r in rows) (r.key, (r as HabitRow).depth)],
          [('a', 0), ('b', 0)],
        );
      },
    );

    test(
      'keeps a group at the top level even if it somehow carries a parent',
      () {
        final rows = flattenHabitGroups([
          groupHabit(id: 'outer', sortOrder: 1),
          groupHabit(id: 'inner', parentId: 'outer', sortOrder: 2),
        ]);
        expect(rows.map((r) => r.key), ['outer', 'inner']);
      },
    );

    test("hides a collapsed group's members but keeps its count", () {
      final rows = flattenHabitGroups([
        groupHabit(id: 'g'),
        makeHabit(id: 'm', parentId: 'g', sortOrder: 1),
      ], (_) => false);
      expect(rows.map((r) => r.key), ['g']);
      expect(
        (
          (rows.single as GroupRow).memberCount,
          (rows.single as GroupRow).expanded,
        ),
        (1, false),
      );
    });
  });

  group('hiddenHabitIds', () {
    List<Habit> rows({int? g, int? m}) => [
      groupHabit(id: 'g', archivedAt: g),
      makeHabit(id: 'm', parentId: 'g', archivedAt: m),
      makeHabit(id: 'solo'),
    ];

    test('hides a member of an archived group', () {
      expect(hiddenHabitIds(rows(g: 1)).toList()..sort(), ['g', 'm']);
    });

    test('brings the members back when the group is restored', () {
      expect(hiddenHabitIds(rows()), isEmpty);
    });

    test('hides a habit archived in its own right, and nothing else', () {
      expect(hiddenHabitIds(rows(m: 1)), {'m'});
    });
  });

  group('moveHabitTarget', () {
    final habits = [
      groupHabit(id: 'g', sortOrder: 1),
      makeHabit(id: 'm', parentId: 'g', sortOrder: 2),
      makeHabit(id: 'solo', sortOrder: 3),
    ];

    test('puts a standalone habit at the end of a group', () {
      final r = moveHabitTarget(habits, 'solo', 'g')!;
      expect((r.id, r.parentId), ('solo', 'g'));
      expect(r.sortOrder, greaterThan(2));
    });

    test('takes a member back out', () {
      final r = moveHabitTarget(habits, 'm', null)!;
      expect((r.id, r.parentId), ('m', null));
    });

    test('refuses to put a group inside a group', () {
      expect(
        moveHabitTarget(
          [...habits, groupHabit(id: 'g2', sortOrder: 4)],
          'g2',
          'g',
        ),
        isNull,
      );
    });

    test('refuses a habit that is not a group as a destination', () {
      expect(moveHabitTarget(habits, 'm', 'solo'), isNull);
      expect(moveHabitTarget(habits, 'solo', 'nope'), isNull);
    });

    test('is a no-op when the habit is already there', () {
      expect(moveHabitTarget(habits, 'm', 'g'), isNull);
      expect(moveHabitTarget(habits, 'solo', null), isNull);
    });
  });

  group('the combined streak', () {
    final morning = makeHabit(id: 'morning', createdAt: at(2026, 7, 1));
    final evening = makeHabit(
      id: 'evening',
      days: [1, 4],
      createdAt: at(2026, 7, 1),
    );

    test('counts a day only when every member that owed one got one', () {
      final day = habitGroupDays(
        [
          member(morning, done(['2026-07-06'])),
          member(evening, done(['2026-07-06'])),
        ],
        '2026-07-06',
        '2026-07-06',
        '2026-07-06',
      )[0];
      expect((day.due, day.done, day.met, day.excluded), (2, 2, true, false));
    });

    test('misses the day when one member is still unrecorded', () {
      final day = habitGroupDays(
        [
          member(morning, done(['2026-07-06'])),
          member(evening),
        ],
        '2026-07-06',
        '2026-07-06',
        '2026-07-06',
      )[0];
      expect((day.due, day.done, day.met), (2, 1, false));
    });

    test('excludes a day nobody was scheduled on, and bridges the streak across it', () {
      // Only the Mon/Thu habit, so Tuesday belongs to nobody.
      final m = member(evening, done(['2026-07-06', '2026-07-09']));
      expect(
        habitGroupDays(
          [m],
          '2026-07-06',
          '2026-07-09',
          '2026-07-09',
        ).map((d) => d.excluded),
        [false, true, true, false],
      );
      expect(habitGroupStreak([m], at(2026, 7, 9)), 2);
    });

    test('excludes a day every scheduled member skipped', () {
      final day = habitGroupDays(
        [
          member(morning, {'2026-07-06': CheckinState.skip}),
        ],
        '2026-07-06',
        '2026-07-06',
        '2026-07-06',
      )[0];
      expect((day.due, day.excluded), (0, true));
    });

    test('counts a day where one member skipped and the other did it', () {
      final day = habitGroupDays(
        [
          member(morning, {'2026-07-06': CheckinState.skip}),
          member(evening, done(['2026-07-06'])),
        ],
        '2026-07-06',
        '2026-07-06',
        '2026-07-06',
      )[0];
      expect((day.due, day.done, day.met), (1, 1, true));
    });

    test("gives today the same grace a habit's own current period gets", () {
      expect(
        habitGroupStreak([
          member(morning, done(['2026-07-06'])),
        ], at(2026, 7, 7)),
        1,
      );
      expect(
        habitGroupStreak([
          member(morning, done(['2026-07-06', '2026-07-07'])),
        ], at(2026, 7, 7)),
        2,
      );
    });

    test('ignores an archived member entirely', () {
      final gone = makeHabit(
        id: 'gone',
        archivedAt: 1,
        createdAt: at(2026, 7, 1),
      );
      final day = habitGroupDays(
        [
          member(morning, done(['2026-07-06'])),
          member(gone),
        ],
        '2026-07-06',
        '2026-07-06',
        '2026-07-06',
      )[0];
      expect((day.due, day.met), (1, true));
    });

    test('has no streak and nothing due when the group is empty', () {
      expect(habitGroupStreak([], at(2026, 7, 6)), 0);
      final today = habitGroupToday([], at(2026, 7, 6))!;
      expect((today.due, today.excluded), (0, true));
    });

    group('with a flexible member', () {
      final weekly = makeHabit(
        id: 'gym',
        goal: HabitGoal.weekly,
        target: 3,
        createdAt: at(2026, 7, 1),
      );

      test("does not fail the routine's Tuesday for a week that is merely still short", () {
        final tuesday = habitGroupDays(
          [
            member(weekly, done(['2026-07-06'])),
          ],
          '2026-07-07',
          '2026-07-07',
          '2026-07-07',
          1,
        )[0];
        expect((tuesday.due, tuesday.excluded), (0, true));
      });

      test('credits the day a flexible member actually acted', () {
        final monday = habitGroupDays(
          [
            member(weekly, done(['2026-07-06'])),
          ],
          '2026-07-06',
          '2026-07-06',
          '2026-07-07',
          1,
        )[0];
        expect((monday.due, monday.done, monday.met), (1, 1, true));
      });

      test(
        'does not leak an earlier check-in into a later single-day window',
        () {
          final friday = habitGroupDays(
            [
              member(weekly, done(['2026-07-06'])),
            ],
            '2026-07-10',
            '2026-07-10',
            '2026-07-10',
            1,
          )[0];
          expect((friday.due, friday.excluded), (0, true));
        },
      );

      test('misses on the day a short week runs out', () {
        final m = member(weekly, done(['2026-07-06', '2026-07-07']));
        final sunday = habitGroupDays(
          [m],
          '2026-07-06',
          '2026-07-13',
          '2026-07-13',
          1,
        ).firstWhere((d) => d.date == '2026-07-12');
        expect((sunday.due, sunday.done, sunday.met), (1, 0, false));
        expect(habitGroupStreak([m], at(2026, 7, 13), 1), 0);
      });
    });

    group('the skincare routine', () {
      // Morning every day, plus exactly one evening habit per night: two members due daily.
      final evenings = [
        makeHabit(id: 'adapalene', days: [1, 4], createdAt: at(2026, 7, 1)),
        makeHabit(id: 'salicylic', days: [2, 6], createdAt: at(2026, 7, 1)),
        makeHabit(id: 'recovery', days: [0, 3, 5], createdAt: at(2026, 7, 1)),
      ];
      const week = [
        '2026-07-06',
        '2026-07-07',
        '2026-07-08',
        '2026-07-09',
        '2026-07-10',
      ];
      List<HabitGroupMember> routine(List<String> kept) => [
        member(morning, done(kept)),
        for (final h in evenings) member(h, done(kept)),
      ];

      test('owes exactly two members every day', () {
        expect(
          habitGroupDays(
            routine(week),
            '2026-07-06',
            '2026-07-10',
            '2026-07-10',
          ).map((d) => d.due),
          [2, 2, 2, 2, 2],
        );
      });

      test('gives one streak for the whole routine', () {
        expect(habitGroupStreak(routine(week), at(2026, 7, 10)), 5);
      });

      test(
        'breaks on the night that was missed, and starts again after it',
        () {
          final kept = week.where((d) => d != '2026-07-08').toList();
          final members = [
            member(morning, done(week)),
            member(evenings[0], done(week)),
            member(evenings[1], done(week)),
            member(evenings[2], done(kept)),
          ];
          expect(
            habitGroupDays(
              members,
              '2026-07-06',
              '2026-07-10',
              '2026-07-10',
            ).map((d) => d.met),
            [true, true, false, true, true],
          );
          expect(habitGroupStreak(members, at(2026, 7, 10)), 2);
          expect(habitGroupBestStreak(members, at(2026, 7, 10)), 2);
          final rate = habitGroupRate(members, at(2026, 7, 6), at(2026, 7, 10));
          expect((rate.periods, rate.met), (5, 4));
        },
      );
    });
  });

  group("a member's own history floor", () {
    const week = [
      '2026-07-06',
      '2026-07-07',
      '2026-07-08',
      '2026-07-09',
      '2026-07-10',
    ];
    final veteran = makeHabit(id: 'veteran', createdAt: at(2026, 7, 1));

    test("does not rewrite the routine's past when a habit is added today", () {
      final members = [
        member(veteran, done(week)),
        member(makeHabit(id: 'fresh', createdAt: at(2026, 7, 10))),
      ];
      final days = habitGroupDays(
        members,
        '2026-07-06',
        '2026-07-10',
        '2026-07-10',
      );
      expect(days.map((d) => d.due), [1, 1, 1, 1, 2]);
      expect(days.map((d) => d.met), [true, true, true, true, false]);
      expect(habitGroupStreak(members, at(2026, 7, 10)), 4);
      expect(habitGroupBreak(members, at(2026, 7, 10)), isNull);
    });

    test('owes nothing before the day the member was created', () {
      final members = [
        member(veteran, done(week)),
        member(
          makeHabit(id: 'joined', createdAt: at(2026, 7, 9)),
          done(['2026-07-09', '2026-07-10']),
        ),
      ];
      expect(
        habitGroupDays(
          members,
          '2026-07-06',
          '2026-07-10',
          '2026-07-10',
        ).map((d) => d.due),
        [1, 1, 1, 2, 2],
      );
      expect(habitGroupStreak(members, at(2026, 7, 10)), 5);
    });

    test('still counts a check-in backfilled before the habit was created', () {
      final days = habitGroupDays(
        [
          member(
            makeHabit(id: 'backfilled', createdAt: at(2026, 7, 9)),
            done(['2026-07-06']),
          ),
        ],
        '2026-07-06',
        '2026-07-07',
        '2026-07-10',
      );
      expect(days.map((d) => d.due), [1, 1]);
      expect(days.map((d) => d.met), [true, false]);
    });

    test('treats a habit stamped into the future by a skewed clock as created today', () {
      final d = habitGroupDays(
        [member(makeHabit(id: 'skewed', createdAt: at(2026, 9, 1)))],
        '2026-07-10',
        '2026-07-10',
        '2026-07-10',
      )[0];
      expect((d.due, d.done, d.met, d.inProgress), (1, 0, false, true));
    });

    test('skips a member created after the window it is asked about', () {
      final days = habitGroupDays(
        [member(makeHabit(id: 'later', createdAt: at(2026, 7, 20)))],
        '2026-07-06',
        '2026-07-08',
        '2026-07-20',
      );
      expect(days.map((d) => d.due), [0, 0, 0]);
      expect(days.every((d) => d.excluded), isTrue);
    });
  });

  group('a long window', () {
    test("keeps a member's most recent days when its history outruns the scan bound", () {
      const today = '2033-07-06';
      final keys = [
        for (var i = 0; i <= daysBetweenKeys('2026-07-06', '2033-07-04'); i++)
          shiftDateKey('2026-07-06', i),
      ];
      final days = habitGroupDays(
        [member(makeHabit(), done(keys))],
        '2026-07-06',
        today,
        today,
      );
      final d = days.firstWhere((d) => d.date == '2033-07-05');
      expect((d.due, d.done), (1, 0));
      expect(days.last.date, today);
    });
  });

  group('habitGroupBreak', () {
    final morning = makeHabit(id: 'morning', createdAt: at(2026, 7, 1));
    final evenings = [
      makeHabit(id: 'adapalene', days: [1, 4], createdAt: at(2026, 7, 1)),
      makeHabit(id: 'salicylic', days: [2, 6], createdAt: at(2026, 7, 1)),
      makeHabit(id: 'recovery', days: [0, 3, 5], createdAt: at(2026, 7, 1)),
    ];
    const week = [
      '2026-07-06',
      '2026-07-07',
      '2026-07-08',
      '2026-07-09',
      '2026-07-10',
    ];
    List<HabitGroupMember> kept([String? skip]) {
      final days = skip == null ? week : week.where((d) => d != skip).toList();
      return [
        member(morning, done(week)),
        for (final h in evenings) member(h, done(days)),
      ];
    }

    test('names the day the routine broke and who was not done', () {
      final b = habitGroupBreak(kept('2026-07-08'), at(2026, 7, 10))!;
      expect(b.date, '2026-07-08');
      expect(b.missing, ['recovery']);
    });

    test('looks past the days that were kept since', () {
      expect(
        habitGroupDays(
          kept('2026-07-08'),
          '2026-07-06',
          '2026-07-10',
          '2026-07-10',
        ).map((d) => d.met),
        [true, true, false, true, true],
      );
      expect(habitGroupStreak(kept('2026-07-08'), at(2026, 7, 10)), 2);
    });

    test('is null for a routine that has never been broken', () {
      expect(habitGroupBreak(kept(), at(2026, 7, 10)), isNull);
    });

    test('does not count today, which is still in progress', () {
      final through = week.sublist(0, 4);
      final members = [
        member(morning, done(through)),
        for (final h in evenings) member(h, done(through)),
      ];
      expect(habitGroupBreak(members, at(2026, 7, 10)), isNull);
      expect(habitGroupStreak(members, at(2026, 7, 10)), 4);
    });

    test('reports every member that owed the day', () {
      final rest = week.where((d) => d != '2026-07-08').toList();
      final members = [
        member(morning, done(rest)),
        for (final h in evenings) member(h, done(rest)),
      ];
      final b = habitGroupBreak(members, at(2026, 7, 10))!;
      expect(b.date, '2026-07-08');
      expect(b.missing, ['morning', 'recovery']);
    });
  });

  group('habitSiblings', () {
    // solo(1) / group g(2) / member m1(3) / member m2(4) / solo2(5)
    final habits = [
      makeHabit(id: 'solo', sortOrder: 1),
      groupHabit(id: 'g', sortOrder: 2),
      makeHabit(id: 'm1', parentId: 'g', sortOrder: 3),
      makeHabit(id: 'm2', parentId: 'g', sortOrder: 4),
      makeHabit(id: 'solo2', sortOrder: 5),
    ];
    List<String> idsFor(String id) => habitSiblings(
      habits,
      habits.firstWhere((h) => h.id == id),
    ).map((h) => h.id).toList();

    test(
      "ranks a member against its routine's other habits",
      () => expect(idsFor('m1'), ['m1', 'm2']),
    );
    test(
      'ranks a group at the top level, where it takes one place',
      () => expect(idsFor('g'), ['solo', 'g', 'solo2']),
    );
    test(
      'ranks a standalone habit at the top level too',
      () => expect(idsFor('solo2'), ['solo', 'g', 'solo2']),
    );

    test('ranks an orphan at the top level, which is where it renders', () {
      final orphaned = [
        ...habits,
        makeHabit(id: 'lost', parentId: 'gone', sortOrder: 6),
      ];
      expect(habitSiblings(orphaned, orphaned.last).map((h) => h.id), [
        'solo',
        'g',
        'solo2',
        'lost',
      ]);
    });

    test('agrees with what the list draws at the top level', () {
      final top = flattenHabitGroups(habits)
          .where((r) => r is GroupRow || (r as HabitRow).depth == 0)
          .map((r) => r.key);
      expect(idsFor('solo'), top);
    });
  });
}
