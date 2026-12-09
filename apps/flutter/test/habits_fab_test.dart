// H-13: the phone add button's press-and-hold Habits shortcut, after FloatingAddButton.test.tsx.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app.dart';

void main() {
  final add = find.byKey(const ValueKey('fab-add'));
  final dialog = find.byKey(const ValueKey('habits-dialog'));

  testWidgets('a tap adds a task; the tip shows until the hold is used', (
    tester,
  ) async {
    final store = await pumpApp(tester, size: phone);
    expect(find.byKey(const ValueKey('fab-tip')), findsOneWidget);
    await tester.tap(add);
    await settle(tester);
    final compose = find.text('e.g. Call the dentist tomorrow 9am p2 #Home');
    expect(compose, findsOneWidget); // the compose sheet
    expect(dialog, findsNothing);
    Navigator.of(tester.element(compose)).pop();
    await settle(tester);

    // Hold and slide up onto Habits: the habits open.
    final g = await tester.startGesture(tester.getCenter(add));
    await tester.pump(const Duration(milliseconds: 400));
    await g.moveBy(const Offset(0, -70));
    await tester.pump();
    await g.up();
    await settle(tester);
    expect(dialog, findsOneWidget);
    expect(store.prefs.habitsHoldTipSeen, isTrue);
    expect(find.byKey(const ValueKey('fab-tip')), findsNothing);
  });

  testWidgets(
    'a hold let go in place leaves Habits out; + puts it away without adding',
    (tester) async {
      final store = await pumpApp(tester, size: phone);
      final before = store.liveTasks.length;
      await tester.longPress(add);
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('fab-habits')));
      await settle(tester);
      expect(dialog, findsOneWidget);
      Navigator.of(tester.element(dialog)).pop();
      await settle(tester);

      await tester.longPress(add);
      await settle(tester);
      await tester.tap(add); // puts it away
      await settle(tester);
      expect(dialog, findsNothing);
      expect(
        find.text('e.g. Call the dentist tomorrow 9am p2 #Home'),
        findsNothing,
      );
      expect(store.liveTasks.length, before);
    },
  );

  testWidgets('with habits off it is a plain add button', (tester) async {
    final store = await pumpApp(tester, size: phone);
    store.setPrefs((p) => p.habitsEnabled = false);
    await settle(tester);
    expect(find.byKey(const ValueKey('fab-tip')), findsNothing);
    await tester.longPress(add);
    await settle(tester);
    expect(dialog, findsNothing);
    await tester.pump(const Duration(seconds: 15));
  });
}
