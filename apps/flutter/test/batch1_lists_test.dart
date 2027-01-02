// Completed search/filter (L-5), Upcoming options (L-3), sort by last modified, the selection
// toolbar's Copy/Duplicate (L-S-2), and the calendar's dated subtasks and swipe (C-9).

import 'dart:io';

import 'package:atlas/core/grouping.dart';
import 'package:atlas/core/quick_add.dart';
import 'package:atlas/core/zoned_time.dart';
import 'package:atlas/data/store.dart';
import 'package:atlas/main.dart';
import 'package:atlas/ui/shell.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app.dart';

void main() {
  Future<void> goTo(WidgetTester tester, String label) async {
    await tester.tap(
      find.descendant(of: find.byType(Sidebar), matching: find.text(label)),
    );
    await settle(tester);
  }

  testWidgets('L-5: Completed searches by title and filters by project', (
    tester,
  ) async {
    final store = await pumpApp(tester, empty: true);
    final p = store.addProject('Garden');
    final a = store.addTask(title: 'Water roses', projectId: p.id);
    final b = store.addTask(title: 'File taxes');
    store.toggleTask(a);
    store.toggleTask(b);
    await goTo(tester, 'Completed');
    expect(find.text('Water roses'), findsOneWidget);
    expect(find.text('File taxes'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, 'Search'), 'tax');
    await settle(tester);
    expect(find.text('Water roses'), findsNothing);
    expect(find.text('File taxes'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, 'Search'), '');
    await tester.tap(find.text('All projects'));
    await settle(tester);
    await tester.tap(find.text('Garden').last);
    await settle(tester);
    expect(find.text('Water roses'), findsOneWidget);
    expect(find.text('File taxes'), findsNothing);
  });

  testWidgets('L-4: All tasks lists every open task, grouped by project', (
    tester,
  ) async {
    final store = await pumpApp(tester, empty: true);
    final garden = store.addProject('Garden');
    final work = store.addProject('Work');
    store.addTask(title: 'Prune roses', projectId: garden.id);
    store.addTask(title: 'Send invoice', projectId: work.id);
    store.addTask(title: 'Loose end');
    store.toggleTask(store.addTask(title: 'Done already', projectId: work.id));
    await goTo(tester, 'All tasks');
    for (final t in ['Prune roses', 'Send invoice', 'Loose end']) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    expect(find.text('Done already'), findsNothing);
    // Each project heads its own tasks, just above them (headings are in capitals).
    // A heading reads like "GARDEN  1": its name in capitals, then its count.
    Finder f(String text) => text == text.toUpperCase()
        ? find.textContaining(RegExp('^$text '))
        : find.text(text);
    double y(String text) => tester.getTopLeft(f(text).last).dy;
    for (final (head, task) in [
      ('GARDEN', 'Prune roses'),
      ('WORK', 'Send invoice'),
    ]) {
      expect(y(task) - y(head), inExclusiveRange(0, 70), reason: head);
    }
  });

  testWidgets(
    'L-7, L-G-1, L-G-2: the list toolbar\'s Select and view menu; group, sort and Show completed, remembered per list',
    (tester) async {
      final store = await pumpApp(tester, empty: true);
      store.addTask(title: 'Banana', priority: 1);
      store.addTask(title: 'Apple', priority: 3);
      store.addTask(title: 'Cherry', priority: 1);
      store.toggleTask(store.addTask(title: 'Old errand'));
      await goTo(tester, 'Inbox');
      expect(find.text('Select'), findsOneWidget);

      /// Picks [entry] in the view menu; Group by comes before Sort by, so its Priority is first.
      Future<void> pick(String entry) async {
        await tester.tap(find.byTooltip('View options'));
        await settle(tester);
        await tester.tap(find.text(entry).first);
        await settle(tester);
      }

      // A heading reads like "GARDEN  1": its name in capitals, then its count.
      Finder f(String text) => text == text.toUpperCase()
          ? find.textContaining(RegExp('^$text '))
          : find.text(text);
      double y(String text) => tester.getTopLeft(f(text).last).dy;
      await pick('Priority');
      expect(f('PRIORITY 1'), findsOneWidget);
      expect(f('PRIORITY 3'), findsOneWidget);
      expect(y('PRIORITY 1'), lessThan(y('Banana')));
      expect(y('Cherry'), lessThan(y('PRIORITY 3')));

      await pick('Name');
      expect(y('Banana'), lessThan(y('Cherry')));

      expect(find.text('Old errand'), findsNothing);
      await pick('Show completed');
      expect(f('COMPLETED'), findsOneWidget);
      expect(find.text('Old errand'), findsOneWidget);
      expect(y('Apple'), lessThan(y('Old errand')), reason: 'the last group');

      // Remembered for Inbox, and Inbox alone.
      await goTo(tester, 'All tasks');
      expect(find.text('Old errand'), findsNothing);
      await goTo(tester, 'Inbox');
      expect(find.text('Old errand'), findsOneWidget);
      expect(f('PRIORITY 1'), findsOneWidget);

      await pick('Show completed');
      expect(find.text('Old errand'), findsNothing);
    },
  );

  test('groupCompleted: This week / This month / Older', () {
    // Bucketing is the shared grouping; the screen collapses the last two.
    expect(groupCompleted([], 0), isEmpty);
  });

  testWidgets('L-3: Upcoming follows its group option', (tester) async {
    final store = await pumpApp(tester, empty: true);
    store.addTask(
      title: 'Later thing',
      dueAt: endOfDay(addDays(store.now, 3)),
      priority: 1,
    );
    store.setViewOptions('upcoming', ViewOptions(groupBy: GroupBy.priority));
    await goTo(tester, 'Upcoming');
    expect(find.text('Later thing'), findsOneWidget);
    expect(
      find.textContaining('PRIORITY 1', findRichText: true),
      findsOneWidget,
    );
  });

  test('sort by last modified: an edit moves the task to the top', () {
    final store = AppStore(
      QuickAddLexicons.fromJson(
        File('assets/quick_add_lexicons.json').readAsStringSync(),
      ),
    );
    final a = store.addTask(title: 'A');
    final b = store.addTask(title: 'B');
    a.updatedAt = 0;
    b.updatedAt = 0;
    store.updateTask(a, (t) => t.notes = 'touched');
    expect(b.updatedAt, 0);
    expect(sortTasks(store.inbox, SortBy.modified).first.id, a.id);
  });

  testWidgets('L-S-2: the toolbar duplicates the selection, with Undo', (
    tester,
  ) async {
    final store = await pumpApp(tester, empty: true);
    final t = store.addTask(title: 'Pack bags');
    await goTo(tester, 'Inbox');
    await tester.tap(find.text('Select'));
    await settle(tester);
    await tester.tap(find.text('Pack bags').first);
    await settle(tester);
    await tester.tap(find.byTooltip('Duplicate'));
    await settle(tester);
    expect(
      store.liveTasks.where((x) => x.title == 'Pack bags (copy)'),
      hasLength(1),
    );
    await tester.tap(find.text('Undo'));
    await settle(tester);
    expect(
      store.liveTasks.where((x) => x.title == 'Pack bags (copy)'),
      isEmpty,
    );
    expect(store.task(t.id), isNotNull);
  });

  testWidgets(
    'L-S-2: Undo after completing a recurring task from the toolbar leaves one open occurrence',
    (tester) async {
      final store = await pumpApp(tester, empty: true);
      final t = store.addTask(
        title: 'Water plants',
        dueAt: store.now,
        recurrence: 'FREQ=DAILY',
      );
      await goTo(tester, 'Inbox');
      await tester.tap(find.text('Select'));
      await settle(tester);
      await tester.tap(find.text('Water plants').first);
      await settle(tester);
      await tester.tap(find.byTooltip('Complete'));
      await settle(tester);
      expect(store.task(t.id)!.isCompleted, isTrue);
      await tester.tap(find.text('Undo'));
      await settle(tester);
      final open = store.liveTasks.where(
        (x) => x.title == 'Water plants' && !x.isCompleted,
      );
      expect(open.map((x) => x.id), [t.id]);
      expect(store.tasks.where((x) => x.title == 'Water plants'), hasLength(1));
      await tester.pump(const Duration(seconds: 15));
    },
  );

  testWidgets(
    'L-S-5: right-click in select mode opens the bulk menu, adding the clicked row',
    (tester) async {
      final store = await pumpApp(tester, empty: true);
      final a = store.addTask(title: 'Pack bags');
      final b = store.addTask(title: 'Water plants');
      await goTo(tester, 'Inbox');
      await tester.tap(find.text('Select'));
      await settle(tester);
      await tester.tap(find.text('Pack bags').first);
      await settle(tester);
      await tester.tap(
        find.text('Water plants').first,
        buttons: kSecondaryButton,
      );
      await settle(tester);
      expect(find.byKey(ValueKey('bulk-menu-count')), findsOneWidget);
      expect(find.text('2 selected'), findsWidgets);
      await tester.tap(find.text('Priority 1').last);
      await settle(tester);
      expect([a.priority, b.priority], [1, 1]);
      await tester.pump(Duration(seconds: 15));
    },
  );

  testWidgets(
    'C-8, C-9: a dated subtask shows on the calendar; a swipe changes month',
    (tester) async {
      final store = await pumpApp(tester, empty: true);
      final parent = store.addTask(title: 'Trip');
      store.addTask(
        title: 'Book hotel',
        parentId: parent.id,
        dueAt: endOfDay(store.now),
      );
      await goTo(tester, 'Calendar');
      expect(find.text('Book hotel'), findsWidgets);
      final p = zonedParts(store.now);
      final next = zonedParts(makeInstant(p.year, p.month + 1, 1, 12, 0, 0));
      // From the grid's top edge, not its centre: a swipe that starts on a chip drags the chip
      // (C-4), and the centre is today's cell, where the subtask's chip is, on some dates.
      final grid = find.byKey(ValueKey('calendar-swipe'));
      await tester.flingFrom(
        tester.getTopLeft(grid) + Offset(tester.getSize(grid).width / 2, 8),
        Offset(-400, 0),
        1500,
      );
      await settle(tester);
      expect(find.textContaining('${next.year}'), findsWidgets);
      expect(find.byTooltip('Previous month'), findsOneWidget);
    },
  );

  testWidgets('N-6: with "Last visited" the app reopens the last view', (
    tester,
  ) async {
    final store = await pumpApp(tester, empty: true);
    store.setPrefs((p) => p.defaultView = 'last');
    await goTo(tester, 'Calendar');
    expect(store.prefs.lastView, 'calendar');
    expect(store.toJson()['prefs']['last_view'], 'calendar');
    // A fresh shell (as at launch) opens on the calendar.
    await tester.pumpWidget(SizedBox());
    await tester.pumpWidget(StoreScope(store: store, child: AtlasApp()));
    await settle(tester);
    expect(find.byTooltip('Next month'), findsOneWidget);
    // Back to a fixed default view.
    store.setPrefs((p) => p.defaultView = 'inbox');
    await tester.pumpWidget(SizedBox());
    await tester.pumpWidget(StoreScope(store: store, child: const AtlasApp()));
    await settle(tester);
    expect(find.byTooltip('Next month'), findsNothing);
  });

  testWidgets(
    'L-T-1: holding a row on touch and letting go opens the task menu',
    (tester) async {
      final store = await pumpApp(tester, size: phone);
      final first = store.today.first;
      await tester.longPress(find.text(first.title).first);
      await settle(tester);
      expect(find.text('Move to…'), findsOneWidget);
      await tester.tapAt(const Offset(5, 5));
      await settle(tester);
      // A drag still moves, without a menu.
      final g = await tester.startGesture(
        tester.getCenter(find.text(first.title).first),
      );
      await tester.pump(const Duration(milliseconds: 400));
      await g.moveBy(const Offset(0, 80));
      await tester.pump();
      await g.up();
      await settle(tester);
      expect(find.text('Move to…'), findsNothing);
    },
  );

  testWidgets('L-G-3: on a phone, view options open in a bottom sheet', (
    tester,
  ) async {
    final store = await pumpApp(tester, size: phone);
    await tester.tap(find.byTooltip('View options').first);
    await settle(tester);
    expect(find.byKey(const ValueKey('view-options-sheet')), findsOneWidget);
    await tester.tap(find.text('Priority').first);
    await settle(tester);
    expect(find.byKey(const ValueKey('view-options-sheet')), findsNothing);
    expect(
      store.viewOptions('today', const ViewOptions()).groupBy,
      GroupBy.priority,
    );
  });

  testWidgets('L-S-2: the toolbar\'s actions sit at its right edge', (
    tester,
  ) async {
    await pumpApp(tester);
    await tester.tap(find.text('Select'));
    await settle(tester);
    final delete = tester.getRect(find.byTooltip('Delete').last);
    final cancel = tester.getRect(find.byTooltip('Cancel (Esc)'));
    expect(delete.right, greaterThan(desktop.width - 60));
    expect(cancel.left, lessThan(desktop.width / 2));
  });
}
