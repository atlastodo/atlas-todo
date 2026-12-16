// N-8b, N-8c, T-M-4, L-T-1, P-4, P-H-1, H-6:
// Grouped phone action sheets (with labeled Schedule & Priority, pull-down dismissible) and
// two-stage touch hold-or-drag (opens while held; drag animation starts only on movement).

import 'package:atlas/data/models.dart';
import 'package:atlas/ui/nav.dart';
import 'package:atlas/ui/widgets/common.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app.dart';

void main() {
  testWidgets(
    'T-M-4 / N-8b: phone task action sheet labels quick dates and priorities, groups actions, and pulls down to close',
    (tester) async {
      final store = await pumpApp(tester, size: phone);
      final t = store.today.firstWhere((x) => x.parentId == null);

      // Hold without lifting — menu opens while the finger is still down (N-8c).
      final g = await tester.startGesture(
        tester.getCenter(find.text(t.title).first),
      );
      await tester.pump(const Duration(milliseconds: 520));
      await settle(tester);

      final sheet = find.byKey(const ValueKey('task-action-sheet'));
      expect(sheet, findsOneWidget);
      // Still holding finger down! Release cleanly after confirming it already opened.
      await g.up();
      await settle(tester);
      expect(sheet, findsOneWidget);

      // Visible labels for Schedule, Priority, and section groups (no unlabeled icons).
      for (final label in [
        'SCHEDULE',
        'Today',
        'Tomorrow',
        'This weekend',
        'Next week',
        'Pick a date…',
        'No date',
        'PRIORITY',
        'P1',
        'P2',
        'P3',
        'None',
        'TASK',
        'ORGANIZE',
        'EDIT',
      ]) {
        expect(
          find.descendant(of: sheet, matching: find.text(label)),
          findsAtLeastNWidgets(1),
          reason: 'Expected visible label "$label" in task action sheet',
        );
      }

      // Pulling down on the sheet's contents closes it (N-8).
      await tester.drag(
        find.descendant(of: sheet, matching: find.text('SCHEDULE')),
        const Offset(0, 260),
      );
      await settle(tester);
      expect(sheet, findsNothing);

      // Re-open and pick a labeled quick date ("Tomorrow") to verify action works.
      final g2 = await tester.startGesture(
        tester.getCenter(find.text(t.title).first),
      );
      await tester.pump(const Duration(milliseconds: 520));
      await settle(tester);
      await g2.up();
      await settle(tester);
      await tester.tap(
        find.descendant(of: sheet, matching: find.text('Tomorrow')),
      );
      await settle(tester);
      expect(sheet, findsNothing);
      expect(store.task(t.id)!.dueAt, isNotNull);
      await tester.pump(const Duration(seconds: 15));
    },
  );

  testWidgets(
    'N-8c / L-T-1: in a draggable project list, holding arms without drag animation; moving drags, staying still opens menu while held',
    (tester) async {
      final store = await pumpApp(tester, size: phone, empty: true);
      final p = store.addProject('Launch');
      final a = store.addTask(title: 'First task', projectId: p.id);
      final b = store.addTask(title: 'Second task', projectId: p.id);
      Nav.of(tester.element(find.byType(PageHeader).first))
          .go(Destination(DestKind.project, p.id));
      await settle(tester);

      // 1. Holding stationary for 280 ms arms softly: NO drag feedback card, NO menu yet.
      final centerA = tester.getCenter(find.text(a.title));
      final gHold = await tester.startGesture(centerA);
      await tester.pump(const Duration(milliseconds: 280));
      expect(find.byIcon(Icons.drag_indicator), findsNothing);
      expect(find.byKey(const ValueKey('task-action-sheet')), findsNothing);

      // 2. Continuing to hold still past 460 ms opens the task menu WHILE finger is still down.
      await tester.pump(const Duration(milliseconds: 240));
      await settle(tester);
      expect(find.byIcon(Icons.drag_indicator), findsNothing);
      expect(find.byKey(const ValueKey('task-action-sheet')), findsOneWidget);
      await gHold.up();
      await settle(tester);

      // Dismiss the menu by tapping the scrim.
      await tester.tapAt(const Offset(10, 10));
      await settle(tester);
      expect(find.byKey(const ValueKey('task-action-sheet')), findsNothing);

      // 3. Holding 260 ms then moving enters the drag animation and reorders without a menu.
      final startB = tester.getCenter(find.text(b.title));
      final topA = tester.getTopLeft(find.text(a.title));
      final gDrag = await tester.startGesture(startB);
      await tester.pump(const Duration(milliseconds: 260));
      expect(find.byIcon(Icons.drag_indicator), findsNothing);

      // Move past 10 px -> drag feedback appears!
      await gDrag.moveBy(const Offset(0, -18));
      await tester.pump(const Duration(milliseconds: 30));
      expect(find.byIcon(Icons.drag_indicator), findsOneWidget);

      // Finish dropping above First task.
      await gDrag.moveTo(Offset(startB.dx, topA.dy + 4));
      await tester.pump(const Duration(milliseconds: 30));
      await gDrag.up();
      await settle(tester);

      expect(find.byKey(const ValueKey('task-action-sheet')), findsNothing);
      expect(
        store.task(b.id)!.sortOrder,
        lessThan(store.task(a.id)!.sortOrder),
      );
      await tester.pump(const Duration(seconds: 15));
    },
  );

  testWidgets(
    'P-4 / P-H-1 / N-8b / N-8c: phone board card opens menu while held, moves on armed drag, and section ⋮ opens grouped sheet',
    (tester) async {
      final store = await pumpApp(tester, size: phone, empty: true);
      final p = store.addProject('Roadmap');
      store.updateProject(p, (x) => x.view = ProjectView.board);
      final s1 = store.addSection(p.id, 'Backlog');
      store.addSection(p.id, 'Done soon');
      final t = store.addTask(
        title: 'Ship board gestures',
        projectId: p.id,
        sectionId: s1.id,
      );
      Nav.of(tester.element(find.byType(PageHeader).first))
          .go(Destination(DestKind.project, p.id));
      await settle(tester);

      // Section ⋮ opens grouped action sheet on phones (N-8b, P-H-1).
      await tester.tap(find.byTooltip('Section actions').first);
      await settle(tester);
      expect(
        find.byKey(const ValueKey('section-action-sheet')),
        findsOneWidget,
      );
      expect(find.text('ORGANIZE'), findsOneWidget);
      await tester.tapAt(const Offset(10, 10));
      await settle(tester);

      // Holding still on a board card opens the grouped task menu while held (N-8c).
      final g = await tester.startGesture(tester.getCenter(find.text(t.title)));
      await tester.pump(const Duration(milliseconds: 520));
      await settle(tester);
      expect(find.byKey(const ValueKey('task-action-sheet')), findsOneWidget);
      expect(find.text('Move to column…'), findsOneWidget);
      await g.up();
      await settle(tester);

      // Move to column… opens as a bottom action sheet on phones too.
      await tester.tap(find.text('Move to column…'));
      await settle(tester);
      expect(find.byKey(const ValueKey('column-picker')), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('column-picker')),
          matching: find.text('Done soon'),
        ),
      );
      await settle(tester);
      expect(store.task(t.id)!.sectionId, isNot(s1.id));
      await tester.pump(const Duration(seconds: 15));
    },
  );

  testWidgets(
    'H-6 / N-8b / N-8c: on phones, holding a habit card in All opens its grouped action sheet while held',
    (tester) async {
      final store = await pumpApp(tester, size: phone, empty: true);
      store.addHabit('Drink water', '#10b981');
      Nav.of(tester.element(find.byType(PageHeader).first))
          .go(const Destination(DestKind.habits));
      await settle(tester);
      await tester.tap(find.text('All'));
      await settle(tester);

      final g = await tester.startGesture(
        tester.getCenter(find.text('Drink water')),
        kind: PointerDeviceKind.touch,
      );
      await tester.pump(const Duration(milliseconds: 520));
      await settle(tester);
      expect(find.byKey(const ValueKey('habit-action-sheet')), findsOneWidget);
      expect(find.text('Move to group'), findsOneWidget);
      await g.up();
      await settle(tester);
      await tester.pump(const Duration(seconds: 15));
    },
  );
}
