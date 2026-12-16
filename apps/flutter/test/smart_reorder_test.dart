// L-D-1: drag to reorder in a smart list under manual sort.

import 'package:atlas/data/models.dart';
import 'package:atlas/core/grouping.dart';
import 'package:atlas/data/store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app.dart';
import 'sync_engine_test.dart' show emptyStore;

void main() {
  testWidgets(
    'in Inbox (manual), dragging the last row above the first reorders it and keeps its project',
    (tester) async {
      final store = await pumpApp(tester, empty: true);
      final a = store.addTask(title: 'Alpha');
      final b = store.addTask(title: 'Bravo');
      final c = store.addTask(title: 'Charlie');
      store.setViewOptions('inbox', const ViewOptions(sortBy: SortBy.manual));
      await openSidebar(tester, 'Inbox');

      final start = tester.getCenter(find.text('Charlie'));
      final top = tester.getTopLeft(find.text('Alpha'));
      final g = await tester.startGesture(start);
      await tester.pump(const Duration(milliseconds: 400));
      for (var i = 1; i <= 10; i++) {
        await g.moveTo(
          Offset.lerp(start, Offset(start.dx, top.dy - 6), i / 10)!,
        );
        await tester.pump(const Duration(milliseconds: 30));
      }
      await g.up();
      await settle(tester);

      final order = sortTasks(
        store.inbox.where((t) => t.parentId == null),
        SortBy.manual,
      ).map((t) => t.title).toList();
      expect(order, ['Charlie', 'Alpha', 'Bravo']);
      expect(store.task(c.id)!.projectId, isNull);
      expect([a, b].every((t) => store.task(t.id)!.parentId == null), isTrue);
      await tester.pump(const Duration(seconds: 15));
    },
  );

  test('L-D-1: between two tasks of the same rank, the dragged one still lands there', () {
    final s = emptyStore();
    // First in their projects: all ranked alike.
    final tied = [
      for (final (i, name) in ['a', 'b', 'c', 'd'].indexed)
        Task(
          id: name,
          title: name,
          projectId: s.addProject('P$name').id,
          sortOrder: 1,
          createdAt: i,
          updatedAt: i,
        ),
    ];
    s.tasks.addAll(tied);
    s.tasks.add(
      Task(id: 'e', title: 'e', sortOrder: 2, createdAt: 9, updatedAt: 9),
    );
    s.changed();
    String order() =>
        sortTasks(s.liveTasks, SortBy.manual).map((t) => t.title).join();
    s.reorderNextTo(s.task('d')!, s.task('b')!);
    expect(order(), 'adbce');
    s.reorderNextTo(s.task('a')!, s.task('c')!, after: true);
    expect(order(), 'dbcae');
    s.reorderNextTo(s.task('e')!, s.task('d')!);
    expect(order(), 'edbca');
  });
}
