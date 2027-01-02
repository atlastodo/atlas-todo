// N-16: Esc closes one layer at a time, the topmost first.

import 'package:atlas/ui/nav.dart';
import 'package:atlas/ui/shell.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/app.dart';

void main() {
  Future<void> esc(WidgetTester tester) async {
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
  }

  testWidgets('the task detail closes before select mode ends (N-16)', (
    tester,
  ) async {
    final store = await pumpApp(tester);
    await tester.tap(find.text('Select'));
    await settle(tester);
    final first = store.today.first;
    await tester.tap(find.text(first.title).first);
    await settle(tester);
    expect(find.text('1 selected'), findsOneWidget);

    Nav.of(tester.element(find.byType(Sidebar))).openTask(first);
    await settle(tester);
    expect(find.byType(Dialog), findsOneWidget);

    await esc(tester);
    expect(find.byType(Dialog), findsNothing);
    expect(find.text('1 selected'), findsOneWidget);

    await esc(tester);
    expect(find.text('1 selected'), findsNothing);
  });

  testWidgets(
    'Esc in the detail saves the title or notes and leaves the field; the next closes it (T-D-2b)',
    (tester) async {
      final store = await pumpApp(tester);
      final t = store.today.first;
      final dialog = find.byType(Dialog);
      Future<void> edit(int field, String text) async {
        await tester.enterText(
          find
              .descendant(of: dialog, matching: find.byType(TextField))
              .at(field),
          text,
        );
        await esc(tester);
        expect(dialog, findsOneWidget);
      }

      Nav.of(tester.element(find.byType(Sidebar))).openTask(t);
      await settle(tester);
      await edit(0, 'A new title');
      expect(store.task(t.id)!.title, 'A new title');
      await edit(1, 'New notes');
      expect(store.task(t.id)!.notes, 'New notes');

      await esc(tester);
      expect(dialog, findsNothing);
      await tester.pump(const Duration(seconds: 1));
    },
  );

  testWidgets('then the sidebar opened over a narrow window (N-16)', (
    tester,
  ) async {
    await pumpApp(tester, size: const Size(1000, 900));
    expect(find.byType(Sidebar), findsNothing);
    await tester.tap(find.byTooltip('Expand sidebar'));
    await settle(tester);
    expect(tester.getSize(find.byType(Sidebar)).width, greaterThan(200));
    await esc(tester);
    expect(find.byType(Sidebar), findsNothing);
  });
}
