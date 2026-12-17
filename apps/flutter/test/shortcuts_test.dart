// Keyboard shortcuts (spec/navigation.md N-4, N-5, N-5b) on the demo data's Today list.

import 'package:atlas/ui/shell.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app.dart';

void main() {
  Future<void> key(
    WidgetTester tester,
    LogicalKeyboardKey k, {
    String? character,
  }) async {
    await tester.sendKeyEvent(k, character: character);
    await settle(tester);
  }

  testWidgets(
    'j/k walk the list, x completes the cursor row and Delete deletes it',
    (tester) async {
      final store = await pumpApp(tester);
      final first = store.today.first;
      await key(tester, LogicalKeyboardKey.keyJ, character: 'j');
      await key(tester, LogicalKeyboardKey.keyJ, character: 'j');
      await key(tester, LogicalKeyboardKey.keyK, character: 'k');
      // Back on the first row.
      await key(tester, LogicalKeyboardKey.keyX, character: 'x');
      expect(store.task(first.id)!.isCompleted, isTrue);
      expect(find.text('Undo'), findsOneWidget);

      final next = store.today.first;
      await key(tester, LogicalKeyboardKey.keyJ, character: 'j');
      await key(tester, LogicalKeyboardKey.keyK, character: 'k');
      await key(tester, LogicalKeyboardKey.delete);
      expect(store.liveTasks.where((t) => t.id == next.id), isEmpty);
    },
  );

  testWidgets('o opens the cursor row, t opens the reschedule sheet', (
    tester,
  ) async {
    final store = await pumpApp(tester);
    final first = store.today.first;
    await key(tester, LogicalKeyboardKey.keyJ, character: 'j');
    await key(tester, LogicalKeyboardKey.keyT, character: 't');
    expect(find.text('Reschedule: ${first.title}'), findsOneWidget);
    await key(tester, LogicalKeyboardKey.escape);
    await key(tester, LogicalKeyboardKey.keyJ, character: 'j');
    await key(tester, LogicalKeyboardKey.keyO, character: 'o');
    expect(find.text('Subtasks'), findsOneWidget);
  });

  testWidgets(
    'Ctrl+K opens the command palette; / goes to search; ? shows the help',
    (tester) async {
      await pumpApp(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await settle(tester);
      expect(find.byType(TextField), findsWidgets);
      await key(tester, LogicalKeyboardKey.escape);
      await key(tester, LogicalKeyboardKey.slash, character: '/');
      expect(
        find.descendant(
          of: find.byType(AppShell),
          matching: find.text('Search'),
        ),
        findsWidgets,
      );
      await key(tester, LogicalKeyboardKey.escape);
    },
  );

  Future<void> chord(WidgetTester tester, LogicalKeyboardKey k) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(k);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await settle(tester);
  }

  testWidgets(
    'N-5: Backspace deletes; Ctrl+C copies, Ctrl+D duplicates, Ctrl+X cuts the cursor row',
    (tester) async {
      final store = await pumpApp(tester);
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String?;
          }
          return null;
        },
      );
      final first = store.today.first;
      await key(tester, LogicalKeyboardKey.keyJ, character: 'j');
      await chord(tester, LogicalKeyboardKey.keyC);
      expect(copied, startsWith('- ${first.title}'));

      final before = store.liveTasks.length;
      await chord(tester, LogicalKeyboardKey.keyD);
      expect(store.liveTasks.length, greaterThan(before));
      expect(
        store.liveTasks.where((t) => t.title == '${first.title} (copy)'),
        hasLength(1),
      );

      await key(tester, LogicalKeyboardKey.keyJ, character: 'j');
      final cursor = store.today.first;
      await chord(tester, LogicalKeyboardKey.keyX);
      await tester.pump();
      await settle(tester);
      expect(store.liveTasks.any((t) => t.id == cursor.id), isFalse);
      expect(copied, contains(cursor.title));

      final next = store.today.first;
      await key(tester, LogicalKeyboardKey.keyJ, character: 'j');
      await key(tester, LogicalKeyboardKey.backspace);
      expect(store.liveTasks.any((t) => t.id == next.id), isFalse);
    },
  );

  testWidgets('N-7: q focuses the inline quick add on a wide window', (
    tester,
  ) async {
    final store = await pumpApp(tester);
    await key(tester, LogicalKeyboardKey.keyQ, character: 'q');
    // No dialog: the Today list's own field has focus and takes the typing.
    expect(find.byType(Dialog), findsNothing);
    final before = store.liveTasks.length;
    await tester.enterText(find.byType(EditableText).first, 'Pay rent');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
    expect(store.liveTasks.length, before + 1);
    expect(store.liveTasks.any((t) => t.title == 'Pay rent'), isTrue);
  });

  testWidgets(
    'H-12: h opens the habits over the current screen; opening a habit closes it',
    (tester) async {
      final store = await pumpApp(tester);
      await key(tester, LogicalKeyboardKey.keyH, character: 'h');
      expect(find.byKey(const ValueKey('habits-dialog')), findsOneWidget);
      final habit = store.habits.firstWhere(
        (h) => !h.isGroup && h.archivedAt == null,
      );
      await tester.tap(find.text(habit.name).last);
      await settle(tester);
      expect(find.byKey(const ValueKey('habits-dialog')), findsNothing);
      expect(find.text(habit.name), findsWidgets); // the habit's own screen
      await tester.pump(const Duration(seconds: 15));
    },
  );

  testWidgets(
    'N-18: in a project opened from the sidebar, Ctrl+A selects all and Ctrl+C copies them',
    (tester) async {
      final store = await pumpApp(tester);
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String?;
          }
          return null;
        },
      );
      final web = store.activeProjects.firstWhere(
        (p) => p.name == 'Website relaunch',
      );
      await tester.tap(find.text('Website relaunch').first);
      await settle(tester);
      final open = store.liveTasks.where(
        (t) => t.projectId == web.id && !t.isCompleted,
      );
      // As after a page load or when the focused widget goes away: focus above the shell.
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      await chord(tester, LogicalKeyboardKey.keyA);
      expect(find.text('${open.length} selected'), findsOneWidget);
      await chord(tester, LogicalKeyboardKey.keyC);
      expect(copied, contains(open.first.title));
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );

  // N-5b: the help fits the window: on a desktop every group shows at once; in a short, narrow
  // window the groups scroll while the title and Close stay on screen.
  testWidgets('? shows the help, which fits the window and closes', (
    tester,
  ) async {
    bool onScreen(Finder f) =>
        tester.getRect(f).bottom <= tester.view.physicalSize.height &&
        tester.getRect(f).top >= 0;

    await pumpApp(tester);
    await key(tester, LogicalKeyboardKey.slash, character: '?');
    expect(find.text('Keyboard shortcuts'), findsOneWidget);
    for (final label in ['Command palette', 'Select all', 'Redo']) {
      expect(onScreen(find.text(label)), isTrue, reason: label);
    }
    await key(tester, LogicalKeyboardKey.escape);
    expect(find.text('Keyboard shortcuts'), findsNothing);

    await pumpApp(tester, size: const Size(500, 480));
    await key(tester, LogicalKeyboardKey.slash, character: '?');
    final close = find.widgetWithText(TextButton, 'Close');
    expect(onScreen(close), isTrue);
    expect(onScreen(find.text('Redo')), isFalse);
    await tester.scrollUntilVisible(
      find.text('Redo'),
      100,
      scrollable: find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(Scrollable),
      ),
    );
    expect(onScreen(find.text('Redo')), isTrue);
    expect(onScreen(find.text('Keyboard shortcuts')), isTrue);
    await tester.tap(close);
    await settle(tester);
    expect(find.text('Keyboard shortcuts'), findsNothing);
  });
}
