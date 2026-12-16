// B-4…B-7: the board's Done column, column reordering, multi-select and Move to column.

import 'package:atlas/data/models.dart';
import 'package:atlas/ui/nav.dart';
import 'package:atlas/ui/widgets/common.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app.dart';

void main() {
  Future<(dynamic, Project, Section, Section)> board(
    WidgetTester tester,
  ) async {
    final store = await pumpApp(tester, empty: true);
    final p = store.addProject('Launch');
    store.updateProject(p, (x) => x.view = ProjectView.board);
    final todo = store.addSection(p.id, 'To do');
    final doing = store.addSection(p.id, 'Doing');
    store.addTask(title: 'Write copy', projectId: p.id, sectionId: todo.id);
    store.addTask(title: 'Design logo', projectId: p.id, sectionId: todo.id);
    final shipped = store.addTask(
      title: 'Pick name',
      projectId: p.id,
      sectionId: doing.id,
    );
    store.toggleTask(shipped);
    Nav.of(tester.element(find.byType(PageHeader).first))
        .go(Destination(DestKind.project, p.id));
    await settle(tester);
    return (store as dynamic, p, todo, doing);
  }

  testWidgets(
    'P-4: a column per section (and No section once used), each ending in Add task, then Add section; cards drag between columns',
    (tester) async {
      final (store, p, _, doing) = await board(tester);
      expect(find.text('TO DO (2)'), findsOneWidget);
      expect(find.text('DOING (0)'), findsOneWidget);
      expect(find.textContaining('NO SECTION'), findsNothing);
      expect(find.text('Add task'), findsNWidgets(2));
      expect(find.text('Add section'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Add section')).dx,
        greaterThan(tester.getTopLeft(find.text('DOING (0)')).dx),
      );

      // A card dragged onto another column moves into its section.
      final from = tester.getCenter(find.text('Write copy'));
      final to = tester.getCenter(find.text('DOING (0)')) + const Offset(0, 60);
      final g = await tester.startGesture(from);
      await tester.pump(const Duration(milliseconds: 50));
      await g.moveTo(from + const Offset(20, 0));
      await tester.pump();
      await g.moveTo(to);
      await tester.pump();
      await g.up();
      await settle(tester);
      final moved = (store.liveTasks as Iterable<Task>).singleWhere(
        (t) => t.title == 'Write copy',
      );
      expect(moved.sectionId, doing.id);
      expect(find.text('DOING (1)'), findsOneWidget);

      store.addTask(title: 'Loose idea', projectId: p.id);
      await settle(tester);
      expect(find.text('NO SECTION (1)'), findsOneWidget);
      expect(find.text('Add task'), findsNWidgets(3));
      await tester.pump(const Duration(seconds: 15));
    },
  );

  testWidgets('Show completed adds a Done column, remembered per project', (
    tester,
  ) async {
    final (store, p, _, _) = await board(tester);
    expect(find.text('Pick name'), findsNothing);
    await tester.tap(find.byTooltip('Project actions'));
    await settle(tester);
    await tester.tap(find.text('Show completed'));
    await settle(tester);
    expect(find.text('DONE (1)'), findsOneWidget);
    expect(find.text('Pick name'), findsOneWidget);
    expect(store.prefs.projectShowDone[p.id], isTrue);
    await tester.pump(const Duration(seconds: 15));
  });

  testWidgets('dragging a column title moves the section', (tester) async {
    final (store, p, todo, doing) = await board(tester);
    final from = tester.getCenter(find.text('DOING (0)'));
    final to = tester.getCenter(find.text('TO DO (2)'));
    final g = await tester.startGesture(from);
    await tester.pump(const Duration(milliseconds: 50));
    await g.moveTo(from + const Offset(-20, 0));
    await tester.pump();
    await g.moveTo(to);
    await tester.pump();
    await g.up();
    await settle(tester);
    expect(store.sectionsOf(p.id).map((s) => s.name).toList(), [
      'Doing',
      'To do',
    ]);
    await tester.pump(const Duration(seconds: 15));
  });

  testWidgets('Move to column… from the card menu, with Undo', (tester) async {
    final (store, _, todo, doing) = await board(tester);
    final t = store.tasks.firstWhere((x) => x.title == 'Write copy');
    await tester.tap(find.text('Write copy'), buttons: kSecondaryButton);
    await settle(tester);
    await tester.tap(find.text('Move to column…'));
    await settle(tester);
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('column-picker')),
        matching: find.text('Doing'),
      ),
    );
    await settle(tester);
    expect(t.sectionId, doing.id);
    await tester.tap(find.text('Undo'));
    await settle(tester);
    expect(store.task(t.id)!.sectionId, todo.id);
    await tester.pump(const Duration(seconds: 15));
  });

  testWidgets(
    'in select mode cards select and right-click opens the bulk menu',
    (tester) async {
      final (store, _, _, _) = await board(tester);
      await tester.tap(find.text('Select'));
      await settle(tester);
      await tester.tap(find.text('Write copy'));
      await settle(tester);
      await tester.tap(find.text('Design logo'), buttons: kSecondaryButton);
      await settle(tester);
      expect(find.text('2 selected'), findsWidgets);
      await tester.tap(find.text('Complete').last);
      await settle(tester);
      expect(
        store.tasks.where(
          (x) =>
              (x.title == 'Write copy' || x.title == 'Design logo') &&
              x.isCompleted,
        ),
        hasLength(2),
      );
      await tester.pump(const Duration(seconds: 15));
    },
  );
}
