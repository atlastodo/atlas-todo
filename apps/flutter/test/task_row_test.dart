// T-R-1…5, T-ST-5, T-M-1, T-M-3: what a task row shows and what its taps and menu do.

import 'package:atlas/ui/theme.dart';
import 'package:atlas/ui/widgets/task_row.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/app.dart';

/// [days] from today, all day (23:59 local).
int _day(int days) {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day + days, 23, 59).millisecondsSinceEpoch;
}

/// The row that holds [title].
Finder _row(String title) =>
    find.ancestor(of: find.text(title), matching: find.byType(TaskTile)).first;

Finder _inRow(String title, Finder f) =>
    find.descendant(of: _row(title), matching: f);

Future<void> _openMenu(WidgetTester tester, String title) async {
  await tester.tap(find.text(title).first, buttons: kSecondaryButton);
  await settle(tester);
}

/// The texts of the open menu's entries, top to bottom.
List<String> _menuEntries(WidgetTester tester) {
  final items = find.byWidgetPredicate((w) => w is PopupMenuItem && w.enabled);
  return [
    for (final e in items.evaluate())
      (find
                  .descendant(
                    of: find.byWidget(e.widget),
                    matching: find.byType(Text),
                  )
                  .evaluate()
                  .first
                  .widget
              as Text)
          .data!,
  ];
}

void main() {
  testWidgets(
    'T-R-1, T-R-2: checkbox tint, breadcrumb, labels, subtask count, repeat, flag and due date',
    (tester) async {
      final store = await pumpApp(tester, empty: true);
      final work = store.addProject('Work');
      final desk = store.addSection(work.id, 'Desk');
      final urgent = store.addLabel('urgent');
      final report = store.addTask(
        title: 'Write report',
        projectId: work.id,
        sectionId: desk.id,
        priority: 1,
        dueAt: _day(0),
        recurrence: 'FREQ=DAILY',
        labelIds: [urgent.id],
      );
      store.addTask(title: 'Outline', parentId: report.id, projectId: work.id);
      final done = store.addTask(
        title: 'Sources',
        parentId: report.id,
        projectId: work.id,
      );
      store.toggleTask(done);
      store.addTask(title: 'Old chore', dueAt: _day(-1));
      await settle(tester);

      // Today spans projects, so the row says where the task lives.
      expect(_inRow('Write report', find.text('Work › Desk')), findsOneWidget);
      expect(_inRow('Write report', find.text('urgent')), findsOneWidget);
      expect(_inRow('Write report', find.text('1/2')), findsOneWidget);
      expect(_inRow('Write report', find.byIcon(Icons.repeat)), findsOneWidget);
      final flag = tester.widget<Icon>(
        _inRow('Write report', find.byIcon(Icons.outlined_flag)),
      );
      expect(flag.color, const Color(0xFFEF4444));
      final box = tester.widget<AnimatedContainer>(
        find
            .descendant(
              of: _inRow('Write report', find.byType(TaskCheckbox)).first,
              matching: find.byType(AnimatedContainer),
            )
            .first,
      );
      expect(
        ((box.decoration as BoxDecoration).border as Border).top.color,
        const Color(0xFFEF4444),
      );
      final c = tester.element(_row('Write report')).c;
      expect(
        tester
            .widget<Text>(_inRow('Write report', find.text('Today')))
            .style
            ?.color,
        c.success,
      );
      expect(
        tester
            .widget<Text>(_inRow('Old chore', find.text('Yesterday')))
            .style
            ?.color,
        c.danger,
      );
      // No priority: no flag.
      expect(
        _inRow('Old chore', find.byIcon(Icons.outlined_flag)),
        findsNothing,
      );
    },
  );

  testWidgets(
    'T-R-3, T-R-4: tapping the row opens it; the checkbox completes it, with Undo',
    (tester) async {
      final store = await pumpApp(tester, empty: true);
      store.addTask(title: 'Call the bank', dueAt: _day(0));
      await settle(tester);

      await tester.tap(find.text('Call the bank'));
      await settle(tester);
      expect(find.byType(Dialog), findsOneWidget);
      Navigator.of(tester.element(find.byType(Dialog))).pop();
      await settle(tester);

      final cb = find.byType(TaskCheckbox).first;
      // T-R-3: 22 px circle without extra hit padding on desktop/web.
      expect(tester.getSize(cb), const Size(22, 22));
      await tester.tap(cb);
      await settle(tester);
      expect(find.text('Completed “Call the bank”'), findsOneWidget);
      expect(store.liveTasks.single.isCompleted, isTrue);
      await tester.tap(find.text('Undo'));
      await settle(tester);
      expect(store.liveTasks.single.isCompleted, isFalse);
      await tester.pump(const Duration(seconds: 15));
    },
  );

  testWidgets(
    'T-R-3: on phones the checkbox has a generous tap target so taps near the circle complete it',
    (tester) async {
      final store = await pumpApp(tester, size: phone, empty: true);
      store.addTask(title: 'Call the bank', dueAt: _day(0));
      await settle(tester);

      final cb = find.byType(TaskCheckbox).first;
      final size = tester.getSize(cb);
      expect(size.width, greaterThanOrEqualTo(46));
      expect(size.height, greaterThanOrEqualTo(46));

      // Tap outside the 22 px circle itself (16 px off-center, still inside the tap target).
      await tester.tapAt(tester.getCenter(cb) + const Offset(16, 0));
      await settle(tester);
      expect(store.liveTasks.single.isCompleted, isTrue);
      expect(find.byKey(const ValueKey('task-detail-sheet')), findsNothing);

      // Reopen via Undo, then tapping the title opens task details.
      await tester.tap(find.text('Undo'));
      await settle(tester);
      expect(store.liveTasks.single.isCompleted, isFalse);
      await tester.tap(find.text('Call the bank'));
      await settle(tester);
      expect(find.byKey(const ValueKey('task-detail-sheet')), findsOneWidget);
      await tester.pump(const Duration(seconds: 15));
    },
  );

  testWidgets(
    'T-R-4: completing a recurring task spawns the next and says when it is due',
    (tester) async {
      final store = await pumpApp(tester, empty: true);
      store.addTask(
        title: 'Water the plants',
        dueAt: _day(0),
        recurrence: 'FREQ=DAILY',
      );
      await settle(tester);
      await tester.tap(find.byType(TaskCheckbox).first);
      await settle(tester);
      expect(find.text('Completed · next Tomorrow'), findsOneWidget);
      final open = store.liveTasks.where((t) => !t.isCompleted).toList();
      expect(open, hasLength(1));
      expect(open.single.dueAt, _day(1));
      await tester.pump(const Duration(seconds: 15));
    },
  );

  testWidgets(
    'T-R-5: subtasks sit indented under their parent; the caret hides and shows them',
    (tester) async {
      final store = await pumpApp(tester, empty: true);
      final p = store.addTask(title: 'Plan trip', dueAt: _day(0));
      store.addTask(title: 'Book flights', parentId: p.id);
      await settle(tester);
      expect(
        tester.getTopLeft(find.text('Book flights')).dx,
        greaterThan(tester.getTopLeft(find.text('Plan trip')).dx),
      );
      expect(
        tester.getTopLeft(find.text('Book flights')).dy,
        greaterThan(tester.getTopLeft(find.text('Plan trip')).dy),
      );
      await tester.tap(find.byTooltip('Hide subtasks'));
      await settle(tester);
      expect(find.text('Book flights'), findsNothing);
      await tester.tap(find.byTooltip('Show subtasks'));
      await settle(tester);
      expect(find.text('Book flights'), findsOneWidget);
    },
  );

  testWidgets(
    'T-ST-5: completing a parent leaves its subtasks open; deleting it deletes them',
    (tester) async {
      final store = await pumpApp(tester, empty: true);
      final p = store.addTask(title: 'Move house', dueAt: _day(0));
      final a = store.addTask(title: 'Pack books', parentId: p.id);
      final b = store.addTask(title: 'Label boxes', parentId: a.id);
      await settle(tester);

      store.toggleTask(store.task(p.id)!);
      expect(store.task(a.id)!.isCompleted, isFalse);
      expect(store.task(b.id)!.isCompleted, isFalse);

      store.toggleTask(store.task(p.id)!); // reopened
      await settle(tester);
      await _openMenu(tester, 'Move house');
      await tester.tap(find.text('Delete').last);
      await settle(tester);
      expect(store.liveTasks, isEmpty);
      await tester.pump(const Duration(seconds: 15));
    },
  );

  testWidgets('T-M-1: the row menu lists its entries in order', (tester) async {
    final store = await pumpApp(tester, empty: true);
    store.addTask(title: 'Above', dueAt: _day(0));
    store.addTask(title: 'Repeats', dueAt: _day(0), recurrence: 'FREQ=WEEKLY');
    await settle(tester);
    await _openMenu(tester, 'Repeats');
    expect(_menuEntries(tester), [
      'Select',
      'Complete',
      'Skip occurrence',
      'Indent',
      'Move to…',
      'Labels…',
      'Start focus',
      'Open',
      'Rename',
      'Copy',
      'Duplicate',
      'Archive',
      'Delete',
    ]);
    // The priority and schedule rows sit between Labels… and Open.
    for (final tip in [
      'Priority 1',
      'No priority',
      'Today',
      'Tomorrow',
      'This weekend',
      'Next week',
      'Pick a date…',
      'No date',
    ]) {
      expect(find.byTooltip(tip), findsWidgets, reason: tip);
    }
  });

  testWidgets(
    'T-M-3: Skip occurrence moves a recurring task on without completing it',
    (tester) async {
      final store = await pumpApp(tester, empty: true);
      final t = store.addTask(
        title: 'Weekly review',
        dueAt: _day(0),
        recurrence: 'FREQ=WEEKLY',
      );
      await settle(tester);
      await _openMenu(tester, 'Weekly review');
      await tester.tap(find.text('Skip occurrence'));
      await settle(tester);
      final now = store.task(t.id)!;
      expect(now.isCompleted, isFalse);
      expect(now.dueAt, _day(7));
      expect(store.liveTasks, hasLength(1));
      expect(store.completed, isEmpty);
      await tester.pump(const Duration(seconds: 15));
    },
  );
}
