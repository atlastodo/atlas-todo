// PA-*: the command palette's fuzzy ranking and its habit targets.

import 'package:atlas/ui/palette.dart';
import 'package:atlas/ui/widgets/common.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app.dart';

void main() {
  Future<void> open(WidgetTester tester, String query) async {
    showCommandPalette(tester.element(find.byType(PageHeader).first));
    await settle(tester);
    await tester.enterText(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(TextField),
      ),
      query,
    );
    await tester.pump();
  }

  testWidgets('a scattered query finds a view, best first; keywords count', (
    tester,
  ) async {
    await pumpApp(tester);
    await open(tester, 'cldr');
    final rows = find.descendant(
      of: find.byType(Dialog),
      matching: find.text('Calendar'),
    );
    expect(rows, findsOneWidget);
    Navigator.of(tester.element(rows)).pop();
    await settle(tester);
    await open(tester, 'preferences');
    expect(
      find.descendant(of: find.byType(Dialog), matching: find.text('Settings')),
      findsOneWidget,
    );
  });

  testWidgets('a habit is a target and opens its page', (tester) async {
    final store = await pumpApp(tester);
    final h = store.activeHabits.firstWhere((h) => !h.isGroup);
    await open(tester, h.name);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
    expect(find.byType(Dialog), findsNothing);
    expect(find.text(h.name), findsWidgets);
    expect(find.text('Current streak'), findsWidgets);
  });
}
