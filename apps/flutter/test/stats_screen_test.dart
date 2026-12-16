// Ported from apps/mobile/src/screens/StatsScreen.test.tsx (spec/stats.md S-1…S-5). The original's
// "preferred time zone" case is not ported: this port has no time-zone preference, so days are the
// device's (the zone maths itself is covered in stats_test.dart).

import 'package:atlas/core/format.dart';
import 'package:atlas/core/habits.dart';
import 'package:atlas/core/zoned_time.dart';
import 'package:atlas/data/models.dart';
import 'package:atlas/data/store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app.dart';
import 'support/zones.dart' show task;

void main() {
  late AppStore store;

  Future<void> openStats(
    WidgetTester tester,
    void Function(AppStore s) seed,
  ) async {
    store = await pumpApp(tester, empty: true);
    seed(store);
    store.changed();
    await openSidebar(tester, 'Stats');
  }

  void completed(AppStore s, String title, int at) => s.tasks.add(
    task(title, title: title, isCompleted: true, completedAt: at),
  );

  testWidgets('S-6: before the first completed task a hint says so', (
    tester,
  ) async {
    await openStats(tester, (s) => s.addTask(title: 'Open'));
    expect(find.text('No completed tasks yet.'), findsOneWidget);
    store.toggleTask(store.tasks.single);
    await settle(tester);
    expect(find.text('No completed tasks yet.'), findsNothing);
    await tester.pump(const Duration(seconds: 15));
  });

  testWidgets('counts completions in the selected range', (tester) async {
    await openStats(tester, (s) {
      completed(s, 'Ship the release', s.now);
      completed(s, 'Write the changelog', s.now);
      completed(s, 'Long ago', s.now - 60 * 86400000);
    });
    expect(find.bySemanticsLabel('2 Completed in 30 days'), findsOneWidget);
    await tester.tap(find.text('90 days'));
    await settle(tester);
    expect(find.bySemanticsLabel('3 Completed in 90 days'), findsOneWidget);
    expect(find.text('COMPLETED PER WEEK'), findsOneWidget);
  });

  testWidgets("labels the chart's range and the peak its bars are scaled to", (
    tester,
  ) async {
    late int now;
    await openStats(tester, (s) {
      now = s.now;
      completed(s, 'Ship the release', now);
      completed(s, 'Write the changelog', now);
    });
    expect(find.text('Peak 2'), findsOneWidget);
    // The 30-day range runs from 29 days back to today.
    expect(
      find.text(formatDayHeadingShort(startOfDay(now - 29 * 86400000))),
      findsOneWidget,
    );
    expect(find.text('Today'), findsWidgets);
  });

  testWidgets('counts the completion streak in days', (tester) async {
    await openStats(tester, (s) {
      completed(s, 'Today', s.now);
      completed(s, 'Yesterday', s.now - 86400000);
    });
    expect(find.bySemanticsLabel('2 days Current streak'), findsOneWidget);
  });

  testWidgets('breaks completions down by project, with Inbox for none', (
    tester,
  ) async {
    await openStats(tester, (s) {
      final p = s.addProject('Garden');
      s.tasks.add(
        task(
          'a',
          title: 'Weed',
          projectId: p.id,
          isCompleted: true,
          completedAt: s.now,
        ),
      );
      completed(s, 'Loose end', s.now);
    });
    expect(find.text('Garden'), findsWidgets);
    expect(find.text('Inbox'), findsWidgets);
  });

  testWidgets('lists check-ins per habit in the range', (tester) async {
    await openStats(tester, (s) {
      final h = s.addHabit('Meditate', '#6366f1');
      s.setCheckin(h, s.todayKey, CheckinState.done);
      s.setCheckin(h, shiftDateKey(s.todayKey, -1), CheckinState.done);
      s.setCheckin(h, shiftDateKey(s.todayKey, -2), CheckinState.skip);
    });
    expect(find.text('Meditate'), findsWidgets);
    expect(find.text('2 of 30'), findsOneWidget);
  });
}
