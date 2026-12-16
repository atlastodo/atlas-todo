// ST-3: subtasks of subtasks, in lists and in the detail.

import 'package:atlas/ui/nav.dart';
import 'package:atlas/ui/widgets/common.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app.dart';

void main() {
  testWidgets(
    'a grandchild shows in the list, and a subtask can take its own subtasks',
    (tester) async {
      final store = await pumpApp(tester, empty: true);
      final a = store.addTask(title: 'Trip');
      final b = store.addTask(title: 'Book travel', parentId: a.id);
      store.addTask(title: 'Compare flights', parentId: b.id);
      Nav.of(tester.element(find.byType(PageHeader).first))
          .go(const Destination(DestKind.inbox));
      await settle(tester);
      expect(find.text('Compare flights'), findsOneWidget);

      // Hover the second-level row: it offers Add subtask too.
      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(
        location: tester.getCenter(find.text('Book travel')),
      );
      await tester.pump();
      await tester.tap(find.byTooltip('Add subtask'));
      await settle(tester);
      await tester.enterText(find.byType(TextField).last, 'Pick seats');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settle(tester);
      final seats = store.tasks.firstWhere((t) => t.title == 'Pick seats');
      expect(seats.parentId, b.id);
      await gesture.removePointer();

      // The detail of the middle task lists its own subtasks, with a nested count on the top one.
      Nav.of(tester.element(find.byType(PageHeader).first)).openTask(a);
      await settle(tester);
      expect(find.byKey(ValueKey('nested-count-${b.id}')), findsOneWidget);
      expect(find.text('0/2'), findsWidgets);
      await tester.pump(const Duration(seconds: 15));
    },
  );
}
