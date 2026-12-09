// Undo and redo (spec/history.md HI-1…8).

import 'package:atlas/data/store.dart';
import 'package:atlas/ui/shell.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app.dart';

Future<AppStore> pumpHistory(WidgetTester tester, {Size size = desktop}) async {
  final store = await pumpApp(tester, size: size);
  store.historyCoalesce =
      Duration.zero; // every change its own step, unless a test says otherwise
  return store;
}

void main() {
  testWidgets(
    'undo puts a change back, redo re-applies it, a new change drops redo (HI-1, HI-3)',
    (tester) async {
      final store = await pumpHistory(tester);
      final t = store.liveTasks.firstWhere(
        (t) => !t.isCompleted && t.parentId == null,
      );
      final title = t.title;
      expect(store.canUndo, isFalse);

      store.updateTask(t, (x) => x.title = 'Renamed');
      expect(store.canUndo, isTrue);
      expect(store.undo(), isTrue);
      expect(store.task(t.id)!.title, title);
      expect(store.canRedo, isTrue);

      expect(store.redo(), isTrue);
      expect(store.task(t.id)!.title, 'Renamed');

      store.undo();
      store.updateTask(store.task(t.id)!, (x) => x.priority = 1);
      expect(store.canRedo, isFalse);
      expect(store.redo(), isFalse);
      await tester.pump(const Duration(seconds: 1));
    },
  );

  testWidgets('undo walks back several steps, including a delete (HI-3)', (
    tester,
  ) async {
    final store = await pumpHistory(tester);
    final count = store.liveTasks.length;
    final a = store.addTask(title: 'First');
    store.addTask(title: 'Second');
    store.deleteTask(store.task(a.id)!);
    expect(store.liveTasks.length, count + 1);

    store.undo(); // the delete
    expect(store.liveTasks.length, count + 2);
    store.undo(); // Second
    store.undo(); // First
    expect(store.liveTasks.length, count);
    expect(store.canUndo, isFalse);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('preferences are not part of the history (HI-1)', (tester) async {
    final store = await pumpHistory(tester);
    store.setPrefs((p) => p.use24h = !p.use24h);
    expect(store.canUndo, isFalse);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('changes close together join one step (HI-2)', (tester) async {
    final store = await pumpHistory(tester);
    store.historyCoalesce = const Duration(hours: 1);
    final t = store.liveTasks.firstWhere((t) => !t.isCompleted);
    final title = t.title;
    store.updateTask(t, (x) => x.title = 'One');
    store.updateTask(t, (x) => x.title = 'Two');
    store.updateTask(t, (x) => x.priority = 2);
    store.undo();
    expect(store.task(t.id)!.title, title);
    expect(store.canUndo, isFalse);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('the history keeps the newest 100 steps (HI-4)', (tester) async {
    final store = await pumpHistory(tester);
    for (var i = 0; i < AppStore.historyDepth + 20; i++) {
      store.addTask(title: 'Task $i');
    }
    var n = 0;
    while (store.undo()) {
      n++;
    }
    expect(n, AppStore.historyDepth);
    expect(store.liveTasks.where((t) => t.title == 'Task 19'), hasLength(1));
    expect(store.liveTasks.where((t) => t.title == 'Task 20'), isEmpty);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets(
    'Ctrl+Z undoes with a toast whose action redoes; Ctrl+Shift+Z and Ctrl+Y redo (HI-5, HI-6)',
    (tester) async {
      final store = await pumpHistory(tester);
      final t = store.liveTasks.firstWhere(
        (t) => !t.isCompleted && t.parentId == null,
      );
      store.toggleTask(t);
      await tester.pump();

      Future<void> chord(List<LogicalKeyboardKey> keys) async {
        for (final k in keys) {
          await tester.sendKeyDownEvent(k);
        }
        for (final k in keys.reversed) {
          await tester.sendKeyUpEvent(k);
        }
        await settle(
          tester,
        ); // the previous toast slides out before the next one shows
      }

      await chord([LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.keyZ]);
      expect(store.task(t.id)!.isCompleted, isFalse);
      expect(find.text('Undone'), findsOneWidget);

      await settle(tester); // let the toast slide in
      await tester.tap(find.text('Redo'));
      await tester.pump();
      expect(store.task(t.id)!.isCompleted, isTrue);

      await chord([LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.keyZ]);
      await chord([
        LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.shiftLeft,
        LogicalKeyboardKey.keyZ,
      ]);
      expect(store.task(t.id)!.isCompleted, isTrue);
      expect(find.text('Redone'), findsOneWidget);

      await chord([LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.keyZ]);
      await chord([LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.keyY]);
      expect(store.task(t.id)!.isCompleted, isTrue);

      while (store.undo()) {}
      await chord([LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.keyZ]);
      expect(find.text('Nothing to undo'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    },
  );

  testWidgets('the sidebar has Undo and Redo buttons (HI-7)', (tester) async {
    final store = await pumpHistory(tester);
    final undo = find.descendant(
      of: find.byType(Sidebar),
      matching: find.byTooltip('Undo'),
    );
    expect(undo, findsOneWidget);
    final t = store.liveTasks.firstWhere(
      (t) => !t.isCompleted && t.parentId == null && t.priority != 1,
    );
    final before = t.priority;
    store.updateTask(t, (x) => x.priority = 1);
    await tester.pump();
    await tester.tap(undo);
    await tester.pump();
    expect(store.task(t.id)!.priority, before);
    expect(store.canRedo, isTrue);
    await tester.tap(
      find.descendant(
        of: find.byType(Sidebar),
        matching: find.byTooltip('Redo'),
      ),
    );
    await tester.pump();
    expect(store.task(t.id)!.priority, 1);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('the phone menu has Undo and Redo too (HI-7)', (tester) async {
    final store = await pumpHistory(tester, size: phone);
    store.addTask(title: 'Phone task');
    await tester.pump();
    await tester.tap(find.text('Menu'));
    await settle(tester);
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('menu-sheet')),
        matching: find.byTooltip('Undo'),
      ),
    );
    await tester.pump();
    expect(store.liveTasks.where((t) => t.title == 'Phone task'), isEmpty);
    await tester.pump(const Duration(seconds: 5));
  });
}
