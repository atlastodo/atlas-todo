// Ported from apps/mobile/src/screens/HabitsScreen.test.tsx and HabitDetailScreen.test.tsx
// (spec/habits.md H-1…H-9). Groups and steps are not in this port.

import 'package:atlas/core/habits.dart';
import 'package:atlas/data/models.dart';
import 'package:atlas/data/store.dart';
import 'package:atlas/ui/widgets/common.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app.dart';

const _weekdays = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];

void main() {
  late AppStore store;
  String today() => store.todayKey;
  String yesterday() => shiftDateKey(store.todayKey, -1);

  Future<void> openHabits(WidgetTester tester) async {
    store = await pumpApp(tester, empty: true);
    await openSidebar(tester, 'Habits');
  }

  Future<void> addHabit(
    WidgetTester tester,
    String name, [
    Future<void> Function()? configure,
  ]) async {
    await tester.tap(find.text('Add habit').first);
    await settle(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Name'), name);
    await settle(tester);
    await configure?.call();
    await tester.tap(find.widgetWithText(FilledButton, 'Add habit'));
    await settle(tester);
  }

  /// Makes the only habit [days] old, like the original's seeded habits, so the past is "lived".
  Future<void> backdate(WidgetTester tester, [int days = 10]) async {
    final j = store.habits.single.toJson()
      ..['created_at'] = store.habits.single.createdAt - days * 86400000;
    store.habits[0] = Habit.fromJson(j);
    store.changed();
    await settle(tester);
  }

  Future<void> tapLabel(WidgetTester tester, Pattern label) async {
    await tester.tap(find.bySemanticsLabel(label).first);
    await settle(tester);
  }

  testWidgets('moves the streak when you check in today', (tester) async {
    await openHabits(tester);
    await addHabit(tester, 'Meditate');
    expect(find.text('0 days'), findsOneWidget);
    await tapLabel(tester, 'Mark Meditate done today');
    expect(find.text('1 day'), findsOneWidget);
    expect(find.text('0 days'), findsNothing);
  });

  testWidgets("records a past day from the strip -- 'I did that yesterday'", (
    tester,
  ) async {
    await openHabits(tester);
    await addHabit(tester, 'Meditate');
    await tapLabel(tester, '${yesterday()}: not recorded');
    expect(find.bySemanticsLabel('${yesterday()}: done'), findsOneWidget);
    expect(find.text('1 day'), findsOneWidget);
  });

  testWidgets(
    'filters by what was due yesterday, which is the part the strip cannot tell you',
    (tester) async {
      await openHabits(tester);
      final yDay = _weekdays[weekdayOfKey(yesterday())];
      await addHabit(tester, 'Only yesterday', () async {
        await tester.tap(find.bySemanticsLabel('Toggle $yDay'));
        await settle(tester);
      });
      expect(find.text('Only yesterday'), findsNothing);
      await tester.tap(find.text('Yesterday'));
      await settle(tester);
      expect(find.text('Only yesterday'), findsOneWidget);
    },
  );

  testWidgets("comes back to today, with yesterday's backfill kept", (
    tester,
  ) async {
    await openHabits(tester);
    await addHabit(tester, 'Meditate');
    await backdate(tester); // a habit made today was not due yesterday
    await tester.tap(find.text('Yesterday'));
    await settle(tester);
    await tapLabel(tester, 'Mark Meditate done yesterday');
    await tester.tap(
      find.descendant(
        of: find.byType(Segmented<bool>),
        matching: find.text('Today'),
      ),
    );
    await settle(tester);
    await tapLabel(tester, 'Mark Meditate done today');
    expect(find.bySemanticsLabel('${today()}: done'), findsOneWidget);
    expect(find.bySemanticsLabel('${yesterday()}: done'), findsOneWidget);
    expect(find.text('2 days'), findsOneWidget);
  });

  testWidgets(
    'cycles a day done -> skipped -> clear, so a mis-tap is always correctable',
    (tester) async {
      await openHabits(tester);
      await addHabit(tester, 'Meditate');
      final cell = RegExp('^${yesterday()}: ');
      await tapLabel(tester, cell);
      expect(find.bySemanticsLabel('${yesterday()}: done'), findsOneWidget);
      await tapLabel(tester, cell);
      expect(find.bySemanticsLabel('${yesterday()}: skipped'), findsOneWidget);
      await tapLabel(tester, cell);
      expect(
        find.bySemanticsLabel('${yesterday()}: not recorded'),
        findsOneWidget,
      );
    },
  );

  testWidgets('offers an undo for a check-in, and the undo puts it back', (
    tester,
  ) async {
    await openHabits(tester);
    await addHabit(tester, 'Meditate');
    await tapLabel(tester, 'Mark Meditate done today');
    expect(find.bySemanticsLabel('${today()}: done'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await settle(tester);
    expect(find.bySemanticsLabel('${today()}: not recorded'), findsOneWidget);
    expect(find.text('0 days'), findsOneWidget);
  });

  testWidgets('adds a weekly habit whose progress counts toward its target', (
    tester,
  ) async {
    await openHabits(tester);
    await addHabit(tester, 'Exercise', () async {
      await tester.tap(find.text('Weekly'));
      await settle(tester);
      // Defaults to 3 a week; one press of Increase makes it 4.
      await tester.tap(find.byTooltip('Increase'));
      await settle(tester);
    });
    expect(find.text('Exercise'), findsOneWidget);
    expect(find.text('0 of 4'), findsOneWidget);
    await tapLabel(tester, 'Mark Exercise done today');
    expect(find.text('1 of 4'), findsOneWidget);
    // An unfinished week neither counts nor breaks the streak.
    expect(find.text('0 periods'), findsOneWidget);
  });

  group('detail', () {
    Future<void> openDetail(WidgetTester tester) async {
      await openHabits(tester);
      await addHabit(tester, 'Meditate');
      await tester.tap(find.text('Meditate'));
      await settle(tester);
    }

    testWidgets('renames the habit from the edit sheet', (tester) async {
      await openDetail(tester);
      await tester.tap(find.byTooltip('Edit'));
      await settle(tester);
      await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Sit');
      await settle(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await settle(tester);
      expect(store.habits.single.name, 'Sit');
    });

    testWidgets('refuses to save an empty name', (tester) async {
      await openDetail(tester);
      await tester.tap(find.byTooltip('Edit'));
      await settle(tester);
      await tester.enterText(find.widgetWithText(TextField, 'Name'), '  ');
      await settle(tester);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Save'))
            .onPressed,
        isNull,
      );
    });

    testWidgets('records a past day from the month calendar', (tester) async {
      await openDetail(tester);
      // Today is in this month's grid, so its circle is always there.
      await tester.tap(find.bySemanticsLabel('${today()}: not recorded').last);
      await settle(tester);
      expect(store.checkinOn(store.habits.single, today()), CheckinState.done);
    });

    testWidgets('archives the habit and leaves the screen', (tester) async {
      await openDetail(tester);
      await tester.tap(find.byTooltip('Archive'));
      await tester.pumpAndSettle();
      expect(store.habits.single.archivedAt, isNotNull);
      expect(find.text('Current streak'), findsNothing);
    });

    testWidgets('records the outgoing schedule when the goal changes', (
      tester,
    ) async {
      // So the days already lived under the old goal keep being judged by it.
      await openDetail(tester);
      await backdate(tester);
      await tester.tap(find.byTooltip('Edit'));
      await settle(tester);
      await tester.tap(find.text('Weekly'));
      await settle(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await settle(tester);
      final h = store.habits.single;
      expect(h.goal, HabitGoal.weekly);
      expect(h.target, 3);
      expect(h.scheduleHistory, hasLength(2));
      expect(h.scheduleHistory.first.goal, HabitGoal.daily);
      expect(h.scheduleHistory.last.goal, HabitGoal.weekly);
    });

    testWidgets('records no schedule change when only the notes move', (
      tester,
    ) async {
      await openDetail(tester);
      await tester.tap(find.byTooltip('Edit'));
      await settle(tester);
      await tester.enterText(
        find.widgetWithText(TextField, 'Notes'),
        'After coffee',
      );
      await settle(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await settle(tester);
      final h = store.habits.single;
      expect(h.notes, 'After coffee');
      expect(h.scheduleHistory, isEmpty);
      expect(find.text('After coffee'), findsOneWidget);
    });
  });

  testWidgets('the demo habits render on a phone without overflow', (
    tester,
  ) async {
    await pumpApp(tester, size: phone);
    await tester.tap(find.text('Menu'));
    await settle(tester);
    final item = find.descendant(
      of: find.byKey(const ValueKey('menu-sheet')),
      matching: find.text('Habits'),
    );
    await tester.scrollUntilVisible(
      item,
      100,
      scrollable: find.descendant(
        of: find.byKey(const ValueKey('menu-sheet')),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.tap(item);
    await settle(tester);
    await tester.tap(find.text('All'));
    await settle(tester);
    expect(find.text('Done'), findsOneWidget); // legend
  });

  group('groups and steps (H-10)', () {
    Future<void> addGroup(WidgetTester tester, String name) async {
      await tester.tap(find.text('New group'));
      await settle(tester);
      await tester.enterText(find.byType(TextField).last, name);
      await settle(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await settle(tester);
    }

    Future<void> groupMenu(
      WidgetTester tester,
      String name,
      String item,
    ) async {
      await tester.tap(find.byTooltip('Actions for $name'));
      await settle(tester);
      await tester.tap(find.text(item));
      await settle(tester);
    }

    Future<void> addToGroup(
      WidgetTester tester,
      String group,
      String name,
    ) async {
      await groupMenu(tester, group, 'Add habit to group');
      await tester.enterText(find.widgetWithText(TextField, 'Name'), name);
      await settle(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Add habit'));
      await settle(tester);
    }

    testWidgets("reveals a habit's steps from the card, and hides them again", (
      tester,
    ) async {
      await openHabits(tester);
      await addHabit(tester, 'Meditate', () async {
        await tester.enterText(
          find.widgetWithText(TextField, 'Steps'),
          'cleanse\nmoisturize',
        );
        await settle(tester);
      });
      expect(find.text('1. cleanse'), findsNothing);
      await tester.tap(find.byTooltip('Show steps for Meditate'));
      await settle(tester);
      expect(find.text('1. cleanse'), findsOneWidget);
      expect(find.text('2. moisturize'), findsOneWidget);
      await tester.tap(find.byTooltip('Hide steps for Meditate'));
      await settle(tester);
      expect(find.text('1. cleanse'), findsNothing);
    });

    testWidgets('creates a group and puts a habit in it', (tester) async {
      await openHabits(tester);
      await addGroup(tester, 'Skincare');
      expect(find.text('Skincare'), findsOneWidget);
      await addToGroup(tester, 'Skincare', 'Morning');
      expect(find.text('Morning'), findsOneWidget);
      // It is a member, so collapsing the group takes it away.
      await tester.tap(find.byTooltip('Collapse Skincare'));
      await settle(tester);
      expect(find.text('Morning'), findsNothing);
      await tester.tap(find.byTooltip('Expand Skincare'));
      await settle(tester);
      expect(find.text('Morning'), findsOneWidget);
    });

    testWidgets(
      "reads the routine's progress across its members, and gives it one streak",
      (tester) async {
        await openHabits(tester);
        await addGroup(tester, 'Skincare');
        await addToGroup(tester, 'Skincare', 'Morning');
        await addToGroup(tester, 'Skincare', 'Evening');
        expect(find.text('0 of 2 today'), findsOneWidget);
        await tapLabel(tester, 'Mark Morning done today');
        expect(find.text('1 of 2 today'), findsOneWidget);
        await tapLabel(tester, 'Mark Evening done today');
        expect(find.text('2 of 2 today'), findsOneWidget);
        // The group's own streak, alongside each member's.
        expect(find.text('1 day'), findsNWidgets(3));
      },
    );

    testWidgets('moves a standalone habit into a group from its menu', (
      tester,
    ) async {
      await openHabits(tester);
      await addGroup(tester, 'Skincare');
      await addHabit(tester, 'Morning');
      await tester.tap(find.byTooltip('Actions for Morning'));
      await settle(tester);
      await tester.tap(find.text('Move to group'));
      await settle(tester);
      await tester.tap(
        find.descendant(
          of: find.byType(SimpleDialog),
          matching: find.text('Skincare'),
        ),
      );
      await settle(tester);
      // Proved by collapsing the group: only a member goes away.
      await tester.tap(find.byTooltip('Collapse Skincare'));
      await settle(tester);
      expect(find.text('Morning'), findsNothing);
    });

    testWidgets('offers an undo when a group is deleted', (tester) async {
      await openHabits(tester);
      await addGroup(tester, 'Skincare');
      await groupMenu(tester, 'Skincare', 'Delete');
      expect(find.text('Skincare'), findsNothing);
      await tester.tap(find.text('Undo'));
      await settle(tester);
      expect(find.text('Skincare'), findsOneWidget);
    });
  });

  testWidgets('opens on Today, listing only what is in play', (tester) async {
    await openHabits(tester);
    await addHabit(tester, 'Every day');
    final yDay = _weekdays[weekdayOfKey(yesterday())];
    await addHabit(tester, 'Only yesterday', () async {
      await tester.tap(find.bySemanticsLabel('Toggle $yDay'));
      await settle(tester);
    });
    expect(find.text('Every day'), findsOneWidget);
    expect(find.text('Only yesterday'), findsNothing);
    // And says where it went, so a short list never reads as lost data.
    expect(find.text("1 habit isn't scheduled today."), findsOneWidget);
  });

  testWidgets(
    'keeps a habit on screen after you tick it, rather than making it vanish',
    (tester) async {
      await openHabits(tester);
      await addHabit(tester, 'Meditate');
      await tapLabel(tester, 'Mark Meditate done today');
      expect(find.text('Meditate'), findsOneWidget);
      expect(find.text('1 day'), findsOneWidget);
    },
  );

  testWidgets('offers a way back to All when nothing at all is due today', (
    tester,
  ) async {
    await openHabits(tester);
    final yDay = _weekdays[weekdayOfKey(yesterday())];
    await addHabit(tester, 'Only yesterday', () async {
      await tester.tap(find.bySemanticsLabel('Toggle $yDay'));
      await settle(tester);
    });
    expect(find.text('No habits due today'), findsOneWidget);
    // Creating stays reachable.
    expect(find.text('Add habit'), findsOneWidget);
    expect(find.text('New group'), findsOneWidget);
    await tester.tap(find.text('Show all habits'));
    await settle(tester);
    expect(find.text('Only yesterday'), findsOneWidget);
  });
}
