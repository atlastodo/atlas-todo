// N-3b: the phone Menu sheet.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app.dart';

void main() {
  final sheet = find.byKey(const ValueKey('menu-sheet'));

  testWidgets('Menu opens a grouped sheet; a row goes there and closes it', (
    tester,
  ) async {
    await pumpApp(tester, size: phone);
    await tester.tap(find.text('Menu'));
    await settle(tester);
    expect(sheet, findsOneWidget);
    for (final h in ['SMART LISTS', 'VIEWS & TOOLS']) {
      expect(
        find.descendant(of: sheet, matching: find.textContaining(h)),
        findsWidgets,
        reason: h,
      );
    }
    final cal = find.descendant(of: sheet, matching: find.text('Calendar'));
    await tester.tap(cal);
    await settle(tester);
    expect(sheet, findsNothing);
  });

  testWidgets('a long press on a project opens its actions', (tester) async {
    final store = await pumpApp(tester, size: phone);
    final p = store.activeProjects.first;
    await tester.tap(find.text('Menu'));
    await settle(tester);
    final row = find.descendant(of: sheet, matching: find.text(p.name)).last;
    await tester.scrollUntilVisible(
      row,
      100,
      scrollable: find
          .descendant(of: sheet, matching: find.byType(Scrollable))
          .first,
    );
    await tester.longPress(row);
    await settle(tester);
    expect(find.byKey(const ValueKey('menu-item-actions')), findsOneWidget);
    final was = store.isFavoriteProject(p);
    await tester.tap(
      find.text(was ? 'Remove from favourites' : 'Add to favourites'),
    );
    await settle(tester);
    expect(store.isFavoriteProject(store.project(p.id)!), !was);
    expect(sheet, findsOneWidget); // the menu stays open
    await tester.pump(const Duration(seconds: 15));
  });
}
