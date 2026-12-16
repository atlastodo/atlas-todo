// The phone rules: quick add's sheet (QA-11…17), selection on touch (L-S-6, L-S-7), the row layout
// (T-R-7), search as a sheet (N-9), no keyboard hints (N-10), nothing opens twice (N-11) and
// routine members (H-16).

import 'package:atlas/ui/widgets/quick_add_field.dart';
import 'package:atlas/core/zoned_time.dart';
import 'package:atlas/ui/nav.dart';
import 'package:atlas/ui/palette.dart';
import 'package:atlas/ui/selection.dart';
import 'package:atlas/ui/widgets/task_row.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/app.dart';

void main() {
  final sheet = find.byKey(const ValueKey('compose-sheet'));
  Finder titleField() =>
      find.descendant(of: sheet, matching: find.byType(EditableText)).first;
  Nav nav(WidgetTester tester) =>
      Nav.of(tester.element(find.byType(TaskTile).first));

  testWidgets(
    'the compose sheet starts from Today and adds with the send button '
    '(QA-12, QA-16, QA-17)',
    (tester) async {
      final store = await pumpApp(tester, size: phone);
      await tester.tap(find.byKey(const ValueKey('fab-add')));
      await settle(tester);
      expect(sheet, findsOneWidget);
      // QA-16: a description field, and no Notes chip.
      expect(find.byKey(const ValueKey('compose-notes-field')), findsOneWidget);
      expect(find.byKey(const ValueKey('compose-notes')), findsNothing);
      // QA-17: Date already shows today.
      final due = tester.widget<InputChip>(
        find.byKey(const ValueKey('compose-due')),
      );
      expect(due.selected, isTrue);
      final send = find.byKey(const ValueKey('quick-add-send'));
      expect(tester.widget<IconButton>(send).onPressed, isNull);
      await tester.enterText(titleField(), 'Water the cactus');
      await tester.pump();
      await tester.tap(send);
      await settle(tester);
      expect(sheet, findsNothing);
      final t = store.liveTasks.firstWhere(
        (t) => t.title == 'Water the cactus',
      );
      expect(t.dueAt, endOfDay(store.now));
      await tester.pump(const Duration(seconds: 15));
    },
  );

  testWidgets(
    '"Add task" in a project expands quick add in place on wide screens (QA-15)',
    (tester) async {
      final store = await pumpApp(tester); // desktop and web size
      final web = store.activeProjects.firstWhere(
        (p) => p.name == 'Website relaunch',
      );
      nav(tester).go(Destination(DestKind.project, web.id));
      await settle(tester);
      final add = find.byKey(const ValueKey('inline-add')).first;
      await tester.runAsync(
        () => Scrollable.ensureVisible(tester.element(add), alignment: 0.5),
      );
      await settle(tester);
      await tester.tap(add);
      await settle(tester);
      expect(find.byType(Dialog), findsNothing);
      final field = find.ancestor(
        of: find.byKey(const ValueKey('quick-add-send')),
        matching: find.byType(QuickAddField),
      );
      expect(field, findsOneWidget);
      expect(tester.widget<QuickAddField>(field).dense, isFalse);
      final project = tester.widget<InputChip>(
        find.descendant(
          of: field,
          matching: find.byKey(const ValueKey('compose-project')),
        ),
      );
      expect(project.selected, isTrue);
      await tester.enterText(
        find.descendant(of: field, matching: find.byType(TextField)).first,
        'Pick a font',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settle(tester);
      expect(
        store.liveTasks.firstWhere((t) => t.title == 'Pick a font').projectId,
        web.id,
      );
      await tester.pump(const Duration(seconds: 15));
    },
  );

  testWidgets('a date typed in the text beats the list default (QA-17)', (
    tester,
  ) async {
    final store = await pumpApp(tester, size: phone);
    await tester.tap(find.byKey(const ValueKey('fab-add')));
    await settle(tester);
    await tester.enterText(titleField(), 'Buy tea tomorrow');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
    final t = store.liveTasks.firstWhere((t) => t.title == 'Buy tea');
    expect(t.dueAt, endOfDay(addDays(store.now, 1)));
    await tester.pump(const Duration(seconds: 15));
  });

  testWidgets(
    '"Add task" in a project opens the sheet with the project (QA-15)',
    (tester) async {
      final store = await pumpApp(tester, size: phone);
      final web = store.activeProjects.firstWhere(
        (p) => p.name == 'Website relaunch',
      );
      nav(tester).go(Destination(DestKind.project, web.id));
      await settle(tester);
      final add = find.byKey(const ValueKey('inline-add')).first;
      // Centred: at the top the page header covers it.
      await tester.runAsync(
        () => Scrollable.ensureVisible(tester.element(add), alignment: 0.5),
      );
      await settle(tester);
      await tester.tap(add);
      await settle(tester);
      expect(sheet, findsOneWidget);
      final project = tester.widget<InputChip>(
        find.byKey(const ValueKey('compose-project')),
      );
      expect(project.selected, isTrue);
      await tester.enterText(titleField(), 'Pick a font');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settle(tester);
      expect(
        store.liveTasks.firstWhere((t) => t.title == 'Pick a font').projectId,
        web.id,
      );
      await tester.pump(const Duration(seconds: 15));
    },
  );

  testWidgets(
    'selecting hides + and a long press opens the bulk sheet (L-S-6, L-S-7)',
    (tester) async {
      await pumpApp(tester, size: phone);
      expect(find.byKey(const ValueKey('fab-add')), findsOneWidget);
      SelectionScope.of(tester.element(find.byType(TaskTile).first))!.start();
      await settle(tester);
      expect(find.byKey(const ValueKey('fab-add')), findsNothing);
      await tester.longPress(find.text('Pay the electricity bill').first);
      await settle(tester);
      expect(find.byKey(const ValueKey('bulk-sheet')), findsOneWidget);
      expect(find.text('1 selected'), findsWidgets);
    },
  );

  testWidgets(
    'select mode on a phone: larger marks, and a hint until a drag on them (L-S-9)',
    (tester) async {
      final store = await pumpApp(tester, size: phone);
      final sel = SelectionScope.of(
        tester.element(find.byType(TaskTile).first),
      )!;
      sel.start();
      await settle(tester);
      final tip = find.byKey(const ValueKey('select-drag-tip'));
      expect(
        find.text('Drag along the circles to select more'),
        findsOneWidget,
      );
      expect(tester.getSize(find.byType(SelectMark).first).width, 26);

      final rows = find.byType(TaskTile);
      final from = tester.getTopLeft(rows.at(0)) + const Offset(20, 20);
      final to = tester.getTopLeft(rows.at(2)) + const Offset(20, 20);
      await tester.dragFrom(from, to - from);
      await settle(tester);
      expect(sel.count, greaterThan(1));
      expect(tip, findsNothing);
      expect(store.prefs.selectDragTipSeen, isTrue);
    },
  );

  testWidgets('a row title takes the width the meta leaves (T-R-7)', (
    tester,
  ) async {
    final store = await pumpApp(tester, size: phone);
    store.addFromQuickAdd('A plain task with no date, long enough to wrap');
    nav(tester).go(const Destination(DestKind.inbox));
    await settle(tester);
    final text = find.textContaining('A plain task');
    final row = find.ancestor(of: text, matching: find.byType(TaskTile));
    final title = find.ancestor(of: text, matching: find.byType(Column)).first;
    // Was capped at 60% (flex 3:2); now only the checkbox and paddings take room.
    expect(
      tester.getSize(title).width,
      greaterThan(tester.getSize(row).width * 0.8),
    );
  });

  testWidgets(
    'Search is one sheet, however often it is asked for (N-9, N-11)',
    (tester) async {
      await pumpApp(tester, size: phone);
      final n = nav(tester);
      n.go(const Destination(DestKind.search));
      n.go(const Destination(DestKind.search));
      await settle(tester);
      expect(find.byKey(const ValueKey('search-sheet')), findsOneWidget);
      n.go(const Destination(DestKind.search));
      await settle(tester);
      expect(find.byKey(const ValueKey('search-sheet')), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('search-field')),
        'electricity',
      );
      await settle(tester);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('search-sheet')),
          matching: find.byType(TaskTile),
        ),
        findsWidgets,
      );
    },
  );

  testWidgets('no keyboard hints in the palette on phones (N-10)', (
    tester,
  ) async {
    await pumpApp(tester, size: phone);
    showCommandPalette(tester.element(find.byType(TaskTile).first));
    await settle(tester);
    await tester.enterText(find.byType(EditableText).last, 'keyboard');
    await settle(tester);
    expect(find.text('Keyboard shortcuts'), findsNothing);
  });

  testWidgets("a routine's members wear its colour bar (H-16)", (tester) async {
    await pumpApp(tester, size: phone);
    nav(tester).go(const Destination(DestKind.habits));
    await settle(tester);
    await tester.tap(find.text('All').first);
    await settle(tester);
    expect(
      find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('routine-bar-'),
      ),
      findsWidgets,
    );
  });
}
