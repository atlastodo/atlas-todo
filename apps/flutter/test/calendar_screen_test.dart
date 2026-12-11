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
