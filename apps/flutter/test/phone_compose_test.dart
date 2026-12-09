// QA-7: the phone compose sheet closes after adding and asks before discarding a draft.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app.dart';

void main() {
  final field = find.byKey(const ValueKey('compose-sheet'));

  Future<void> open(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('fab-add')));
    await settle(tester);
    expect(field, findsOneWidget);
  }

  testWidgets('adding a task closes the sheet', (tester) async {
    final store = await pumpApp(tester, size: phone);
    await open(tester);
    await tester.enterText(
      find.descendant(of: field, matching: find.byType(EditableText)).first,
      'Buy milk',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
    expect(field, findsNothing);
    expect(store.liveTasks.any((t) => t.title == 'Buy milk'), isTrue);
    await tester.pump(const Duration(seconds: 15));
  });

  testWidgets(
    'tapping away from a draft asks "Discard task?"; an empty sheet just closes',
    (tester) async {
      await pumpApp(tester, size: phone);
      await open(tester);
      await tester.enterText(
        find.descendant(of: field, matching: find.byType(EditableText)).first,
        'Half a thought',
      );
      await tester.pump();
      await tester.tapAt(const Offset(200, 40)); // the backdrop
      await settle(tester);
      expect(find.text('Discard task?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await settle(tester);
      expect(field, findsOneWidget);

      await tester.tapAt(const Offset(200, 40));
      await settle(tester);
      await tester.tap(find.text('Discard'));
      await settle(tester);
      expect(field, findsNothing);

      await open(tester);
      await tester.tapAt(const Offset(200, 40));
      await settle(tester);
      expect(find.text('Discard task?'), findsNothing);
      expect(field, findsNothing);
    },
  );

  testWidgets('pulling the sheet down with a draft asks too', (tester) async {
    await pumpApp(tester, size: phone);
    await open(tester);
    await tester.enterText(
      find.descendant(of: field, matching: find.byType(EditableText)).first,
      'Draft',
    );
    await tester.pump();
    final top = tester.getTopLeft(find.byType(BottomSheet));
    await tester.flingFrom(
      top + const Offset(200, 12),
      const Offset(0, 500),
      2500,
    );
    await settle(tester);
    expect(
      field,
      findsOneWidget,
      reason: 'the sheet must not close on its own',
    );
    expect(find.text('Discard task?'), findsOneWidget);
  });
}
