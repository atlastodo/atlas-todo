// L-R-1: inline rename in lists.

import 'package:atlas/ui/widgets/task_row.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app.dart';

void main() {
  testWidgets(
    'Rename edits the title in place; Enter saves and opens a new task below; Enter again adds it',
    (tester) async {
      final store = await pumpApp(tester);
      final t = store.inbox.firstWhere((t) => t.parentId == null);
      await openSidebar(tester, 'Inbox');
      await tester.tap(find.text(t.title).first, buttons: kSecondaryButton);
      await settle(tester);
      await tester.tap(find.text('Rename'));
      await settle(tester);
      final field = find.byKey(const ValueKey('rename-field'));
      expect(field, findsOneWidget);
      await tester.enterText(field, 'Renamed task');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settle(tester);
      expect(store.task(t.id)!.title, 'Renamed task');
      final below = find.byKey(const ValueKey('new-task-below'));
      expect(below, findsOneWidget);
      await tester.enterText(below, 'Right after');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settle(tester);
      final added = store.liveTasks.firstWhere((x) => x.title == 'Right after');
      expect(added.projectId, t.projectId);
      final siblings = store.inbox.where((x) => x.parentId == null).toList()
        ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
      expect(siblings.indexOf(added), siblings.indexOf(store.task(t.id)!) + 1);
      // Another field waits under the new one; Esc closes it without adding.
      expect(below, findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      expect(below, findsNothing);
      await tester.pump(const Duration(seconds: 15));
    },
  );

  testWidgets('Esc cancels a rename', (tester) async {
    final store = await pumpApp(tester);
    final t = store.inbox.firstWhere((t) => t.parentId == null);
    final before = t.title;
    await openSidebar(tester, 'Inbox');
    startRename(t);
    await settle(tester);
    await tester.enterText(find.byKey(const ValueKey('rename-field')), 'Nope');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    expect(find.byKey(const ValueKey('rename-field')), findsNothing);
    expect(store.task(t.id)!.title, before);
  });
}
