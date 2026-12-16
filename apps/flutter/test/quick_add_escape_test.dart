// QA-19: one Esc closes quick add; with a draft it asks "Discard task?" first.

import 'package:atlas/ui/widgets/quick_add_field.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/app.dart';

void main() {
  Future<void> esc(WidgetTester tester) async {
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
  }

  Future<void> openInProject(WidgetTester tester) async {
    await openSidebar(tester, 'Website relaunch');
    await tester.tap(find.text('Add task').first);
    await settle(tester);
  }

  testWidgets(
    'Enter adds and keeps it open; an empty one closes with one Esc (QA-3, QA-19)',
    (tester) async {
      final store = await pumpApp(tester);
      await openInProject(tester);
      expect(find.byType(QuickAddField), findsOneWidget);
      await tester.enterText(
        find.byType(EditableText).first,
        'Draft the brief',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settle(tester);
      expect(store.liveTasks.any((t) => t.title == 'Draft the brief'), isTrue);
      expect(
        find.byType(QuickAddField),
        findsOneWidget,
        reason: 'open for the next',
      );
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText).first)
            .controller
            .text,
        isEmpty,
      );
      await esc(tester);
      expect(find.byType(QuickAddField), findsNothing);
      expect(find.text('Discard task?'), findsNothing);
    },
  );

  testWidgets(
    'with a draft, Esc asks first: Cancel keeps it, Discard closes it (QA-19)',
    (tester) async {
      final store = await pumpApp(tester);
      final before = store.liveTasks.length;
      await openInProject(tester);
      await tester.enterText(
        find.byType(EditableText).first,
        'Call the printer',
      );
      await settle(tester);

      await esc(tester);
      expect(find.text('Discard task?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await settle(tester);
      expect(find.text('Call the printer'), findsOneWidget);

      await tester.tap(find.text('Call the printer'));
      await esc(tester);
      await tester.tap(find.text('Discard'));
      await settle(tester);
      expect(find.byType(QuickAddField), findsNothing);
      expect(find.text('Call the printer'), findsNothing);
      expect(store.liveTasks.length, before);
    },
  );

  testWidgets('the Today field empties and lets go on Discard (QA-19)', (
    tester,
  ) async {
    await pumpApp(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyQ, character: 'q');
    await settle(tester);
    await tester.enterText(find.byType(EditableText).first, 'Water plants');
    await settle(tester);
    await esc(tester);
    await tester.tap(find.text('Discard'));
    await settle(tester);
    expect(find.text('Water plants'), findsNothing);
    expect(
      FocusManager.instance.primaryFocus?.context?.widget,
      isNot(isA<EditableText>()),
    );
  });
}
