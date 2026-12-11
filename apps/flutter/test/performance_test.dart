// PERF-1: long lists build only the rows in view.

import 'package:atlas/data/store.dart';
import 'package:atlas/ui/nav.dart';
import 'package:atlas/ui/widgets/common.dart' show PageHeader;
import 'package:atlas/ui/widgets/task_row.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/app.dart';

void main() {
  Future<AppStore> big(WidgetTester tester) async {
    final store = await pumpApp(tester, empty: true);
    final p = store.addProject('Big');
    for (var i = 0; i < 2000; i++) {
      store.addTask(
        title: 'Task $i',
        projectId: p.id,
        dueAt: store.now,
        notify: false,
      );
    }
    store.changed();
    await settle(tester);
    return store;
  }

  int built() => find.byType(TaskTile, skipOffstage: false).evaluate().length;

  void go(WidgetTester tester, Destination d) =>
      Nav.of(tester.element(find.byType(PageHeader).first)).go(d);

  testWidgets(
    'PERF-1: Today, All tasks, a project and Search build a screenful of 2,000 tasks',
    (tester) async {
      final store = await big(tester);
      for (final d in [
        const Destination(DestKind.today),
        const Destination(DestKind.all),
        Destination(DestKind.project, store.activeProjects.single.id),
      ]) {
        go(tester, d);
        await settle(tester);
        expect(find.text('Task 0'), findsWidgets, reason: '$d');
        expect(built(), lessThan(100), reason: '$d');
      }
      go(tester, const Destination(DestKind.search));
      await settle(tester);
      await tester.enterText(find.byType(TextField).first, 'Task');
      await settle(tester);
      expect(built(), inInclusiveRange(1, 99));
      await tester.pump(const Duration(seconds: 15));
    },
  );
}
