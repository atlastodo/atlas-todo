// Ported from apps/mobile/src/screens/CalendarScreen.test.tsx (spec/calendar.md C-1…C-7). The
// original's "preferred time zone" case is covered by calendar_test.dart's zone vectors instead:
// this port has no time-zone preference.

import 'package:atlas/core/zoned_time.dart';
import 'package:atlas/data/models.dart';
import 'package:atlas/data/store.dart';
import 'package:atlas/ui/widgets/common.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app.dart';

void main() {
  late AppStore store;
  late Task dentist;

  /// One task, due now, so it lands in the month the screen opens on.
  Future<void> openCalendar(
    WidgetTester tester, {
    Size size = desktop,
    void Function(AppStore)? prefs,
  }) async {
    store = await pumpApp(tester, size: size, empty: true);
    dentist = store.addTask(title: 'Dentist', dueAt: store.now);
    prefs?.call(store);
    store.changed();
    if (size == desktop) {
      await openSidebar(tester, 'Calendar');
    } else {
      await tester.tap(find.text('Menu'));
      await settle(tester);
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('menu-sheet')),
          matching: find.text('Calendar'),
        ),
      );
      await settle(tester);
    }
  }

  Future<void> week(WidgetTester tester) async {
    await tester.tap(
      find.descendant(
        of: find.byType(Segmented<bool>),
        matching: find.text('Week'),
      ),
    );
    await settle(tester);
  }

  testWidgets('C-10: with nothing dated the calendar says what shows there', (
    tester,
  ) async {
    store = await pumpApp(tester, empty: true);
    await openSidebar(tester, 'Calendar');
    expect(find.text('Tasks with a due date show up here.'), findsOneWidget);
    store.addTask(title: 'Dentist', dueAt: store.now);
    await settle(tester);
    expect(find.text('Tasks with a due date show up here.'), findsNothing);
    await tester.pump(const Duration(seconds: 15));
  });

  testWidgets('reschedules the picked task onto the tapped day', (
    tester,
  ) async {
    await openCalendar(tester);
    final before = dentist.dueAt;
    await tester.longPress(find.bySemanticsLabel('Dentist').first);
    await settle(tester);
    expect(find.textContaining('Moving'), findsOneWidget);
    // The 15th is only ever an in-month cell, so its label is unique; pick another day if today is the 15th.
    final target = zonedParts(store.now).day == 15 ? '16' : '15';
    await tester.tap(find.bySemanticsLabel(target));
    await settle(tester);
    expect(find.textContaining('Moving'), findsNothing);
    expect(dentist.dueAt, isNot(before));
    expect(zonedParts(dentist.dueAt!).day, int.parse(target));
    // C-4: the time of day is kept.
    expect(zonedParts(dentist.dueAt!).hour, zonedParts(before!).hour);
  });

  testWidgets(
    'shows dots instead of titled chips on a phone, leaving the titles to the agenda',
    (tester) async {
      await openCalendar(tester, size: phone);
      // Only the agenda row names the task; the day cell counts it instead.
      expect(find.text('Dentist'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp(r'^\d+, 1 task$')), findsOneWidget);
    },
  );

  testWidgets('hides week numbers when show_week_numbers is false', (
    tester,
  ) async {
    await openCalendar(tester, prefs: (s) => s.prefs.showWeekNumbers = false);
    await week(tester);
    expect(find.textContaining(RegExp(r'· Week \d+')), findsNothing);
  });

  testWidgets('shows week numbers when the setting is on (C-2)', (
    tester,
  ) async {
    await openCalendar(tester, prefs: (s) => s.prefs.showWeekNumbers = true);
    expect(find.text('Wk'), findsOneWidget);
    await week(tester);
    expect(find.textContaining(RegExp(r'· Week \d+')), findsOneWidget);
  });

  testWidgets('reschedules a task to a specific time slot in week view', (
    tester,
  ) async {
    await openCalendar(tester);
    await week(tester);
    await tester.ensureVisible(find.bySemanticsLabel('Dentist').first);
    await settle(tester);
    await tester.longPress(find.bySemanticsLabel('Dentist').first);
    await settle(tester);
    expect(find.textContaining('Moving'), findsOneWidget);
    final now = zonedParts(store.now);
    // A slot far from the task's own block, which sits at the current hour and covers the next.
    final target = now.hour < 12 ? 18 : 6;
    final slot = '${now.day} ${target.toString().padLeft(2, '0')}:00';
    await tester.ensureVisible(find.bySemanticsLabel(slot));
    await tester.tap(find.bySemanticsLabel(slot));
    await settle(tester);
    expect(find.textContaining('Moving'), findsNothing);
    expect(zonedParts(dentist.dueAt!).hour, target);
    expect(zonedParts(dentist.dueAt!).minute, 0);
  });

  testWidgets('C-3: a day shows three chips, then +N', (tester) async {
    await openCalendar(tester);
    for (final n in [2, 3, 4, 5]) {
      store.addTask(title: 'Errand $n', dueAt: store.now);
    }
    await settle(tester);
    expect(find.text('+2'), findsOneWidget);
    // Each title is in the agenda once; three of the five are on the grid as well.
    var shown = 0;
    for (final t in [
      'Dentist',
      'Errand 2',
      'Errand 3',
      'Errand 4',
      'Errand 5',
    ]) {
      shown += find.text(t).evaluate().length;
    }
    expect(shown, 5 + 3);
  });

  testWidgets(
    'C-5: the agenda lists the open tasks from today on, in date order, with their time',
    (tester) async {
      await openCalendar(tester);
      final n = DateTime.now();
      int at(int days, int hour) =>
          DateTime(n.year, n.month, n.day + days, hour).millisecondsSinceEpoch;
      store.addTask(title: 'Gone by', dueAt: at(-1, 10));
      store.addTask(title: 'Later on', dueAt: at(2, 9));
      store.toggleTask(store.addTask(title: 'Done today', dueAt: at(0, 23)));
      await settle(tester);
      final agendaTop = tester.getTopLeft(find.text('Agenda')).dy;
      Finder inAgenda(String title) =>
          find
              .byWidgetPredicate((w) => w is Text && w.data == title)
              .hitTestable()
              .evaluate()
              .where((e) {
                final box = e.renderObject! as RenderBox;
                return box.localToGlobal(Offset.zero).dy > agendaTop;
              })
              .isEmpty
          ? find.byKey(const ValueKey('none'))
          : find.text(title).last;
      await tester.ensureVisible(find.text('Agenda'));
      await settle(tester);
      expect(inAgenda('Dentist'), findsOneWidget);
      expect(inAgenda('Later on'), findsOneWidget);
      expect(inAgenda('Gone by'), findsNothing, reason: 'before today');
      expect(inAgenda('Done today'), findsNothing, reason: 'completed');
      expect(
        tester.getTopLeft(find.text('Dentist').last).dy,
        lessThan(tester.getTopLeft(find.text('Later on').last).dy),
      );
      // The time beside a timed task.
      final row = find
          .ancestor(
            of: find.text('Later on').last,
            matching: find.byType(Container),
          )
          .first;
      expect(
        find.descendant(
          of: row,
          matching: find.textContaining(RegExp(r'\b0?9[:.]00')),
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'C-6: the week puts all-day tasks on top and timed ones by start time, as tall as their estimate',
    (tester) async {
      await openCalendar(tester);
      store.deleteTask(dentist);
      final n = DateTime.now();
      int at(int hour) =>
          DateTime(n.year, n.month, n.day, hour).millisecondsSinceEpoch;
      store.addTask(
        title: 'Whole day',
        dueAt: DateTime(n.year, n.month, n.day, 23, 59).millisecondsSinceEpoch,
      );
      store.addTask(title: 'Standup', dueAt: at(9));
      final long = store.addTask(title: 'Workshop', dueAt: at(14));
      store.updateTask(long, (t) => t.estimateMin = 90);
      await settle(tester);
      await week(tester);
      final allDay = tester.getTopLeft(
        find.bySemanticsLabel('Whole day').first,
      );
      await tester.ensureVisible(find.bySemanticsLabel('Standup').first);
      await settle(tester);
      final standup = tester.getRect(find.bySemanticsLabel('Standup').first);
      final workshop = tester.getRect(find.bySemanticsLabel('Workshop').first);
      expect(allDay.dy, lessThan(standup.top), reason: 'all-day on top');
      // An hour is 48 px: 9:00 and 14:00 are five hours apart.
      expect(workshop.top - standup.top, closeTo(5 * 48, 2));
      // 30 minutes without an estimate, 90 with one.
      expect(workshop.height / standup.height, closeTo(3, 0.25));
    },
  );

  testWidgets('steps one month at a time', (tester) async {
    await openCalendar(tester);
    const months = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    final p = zonedParts(store.now);
    String label(int offset) =>
        '${months[(p.month + offset) % 12]} ${p.year + (p.month + offset) ~/ 12}';
    expect(find.text(label(0)), findsOneWidget);
    await tester.tap(find.byTooltip('Next month'));
    await settle(tester);
    expect(find.text(label(1)), findsOneWidget);
    await tester.tap(find.byTooltip('Next month'));
    await settle(tester);
    expect(find.text(label(2)), findsOneWidget);
    await tester.tap(find.byTooltip('Previous month'));
    await tester.tap(find.byTooltip('Previous month'));
    await settle(tester);
    expect(find.text(label(0)), findsOneWidget);
  });

  testWidgets(
    'enters move mode on long-press, showing the move banner, and Cancel leaves it',
    (tester) async {
      await openCalendar(tester);
      await tester.longPress(find.bySemanticsLabel('Dentist').first);
      await settle(tester);
      expect(find.textContaining('Moving'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await settle(tester);
      expect(find.textContaining('Moving'), findsNothing);
    },
  );

  testWidgets('drags a chip onto another day with a mouse (C-4)', (
    tester,
  ) async {
    await openCalendar(tester);
    final target = zonedParts(store.now).day == 15 ? '16' : '15';
    final from = tester.getCenter(find.bySemanticsLabel('Dentist').first);
    final to = tester.getCenter(find.bySemanticsLabel(target));
    final g = await tester.startGesture(from, kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 50));
    await g.moveTo(Offset.lerp(from, to, 0.5)!);
    await tester.pump();
    await g.moveTo(to);
    await tester.pump();
    await g.up();
    await settle(tester);
    expect(zonedParts(dentist.dueAt!).day, int.parse(target));
  });
}
