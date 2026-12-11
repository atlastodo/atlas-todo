// N-8: a sheet follows a pull-down from anywhere on it once its content is scrolled to the top.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app.dart';

void main() {
  final sheet = find.byKey(const ValueKey('menu-sheet'));
  Finder list() =>
      find.descendant(of: sheet, matching: find.byType(Scrollable)).first;
  Finder row(String text) =>
      find.descendant(of: sheet, matching: find.text(text)).first;

  Future<void> openMenu(WidgetTester tester) async {
    await pumpApp(tester, size: phone);
    await tester.tap(find.text('Menu'));
    await settle(tester);
    expect(sheet, findsOneWidget);
  }

  /// A pull of [dy] that starts on [at], in small moves as a finger makes them, then lifts.
  Future<void> pull(
    WidgetTester tester,
    Finder at,
    double dy, {
    int steps = 12,
  }) async {
    final g = await tester.startGesture(tester.getCenter(at));
    for (var i = 0; i < steps; i++) {
      await g.moveBy(Offset(0, dy / steps));
      await tester.pump(const Duration(milliseconds: 40));
    }
    await g.up();
    await settle(tester);
  }

  testWidgets('a pull on the list at its top closes the sheet', (tester) async {
    await openMenu(tester);
    await pull(tester, row('Upcoming'), 300);
    expect(sheet, findsNothing);
  });

  testWidgets('a short slow pull lets the sheet spring back', (tester) async {
    await openMenu(tester);
    final top = tester.getTopLeft(sheet).dy;
    await pull(tester, row('Upcoming'), 50, steps: 25);
    expect(sheet, findsOneWidget);
    expect(tester.getTopLeft(sheet).dy, moreOrLessEquals(top, epsilon: 0.5));
  });

  testWidgets(
    'a pull on a scrolled list scrolls it back first and leaves the sheet open',
    (tester) async {
      await openMenu(tester);
      await tester.drag(list(), const Offset(0, -400));
      await settle(tester);
      final scrolled = tester.state<ScrollableState>(list()).position.pixels;
      expect(scrolled, greaterThan(100));
      await pull(tester, list(), scrolled / 2, steps: 20);
      expect(sheet, findsOneWidget);
      expect(
        tester.state<ScrollableState>(list()).position.pixels,
        lessThan(scrolled),
      );
    },
  );

  testWidgets(
    'pulling the sheet down then back up raises it without scrolling the list',
    (tester) async {
      await openMenu(tester);
      final top = tester.getTopLeft(sheet).dy;
      final g = await tester.startGesture(tester.getCenter(row('Upcoming')));
      for (var i = 0; i < 10; i++) {
        await g.moveBy(const Offset(0, 15));
        await tester.pump(const Duration(milliseconds: 40));
      }
      expect(tester.getTopLeft(sheet).dy, greaterThan(top + 50));
      for (var i = 0; i < 20; i++) {
        await g.moveBy(const Offset(0, -15));
        await tester.pump(const Duration(milliseconds: 40));
      }
      expect(tester.state<ScrollableState>(list()).position.pixels, 0);
      await g.up();
      await settle(tester);
      expect(sheet, findsOneWidget);
      expect(tester.getTopLeft(sheet).dy, moreOrLessEquals(top, epsilon: 0.5));
    },
  );

  testWidgets(
    'once it moves, the sheet follows the finger one to one, as the handle drags it',
    (tester) async {
      await openMenu(tester);
      final top = tester.getTopLeft(sheet).dy;
      final g = await tester.startGesture(tester.getCenter(row('Upcoming')));
      // Past the touch slop, so the pull has taken over the sheet.
      for (var i = 0; i < 4; i++) {
        await g.moveBy(const Offset(0, 10));
        await tester.pump(const Duration(milliseconds: 16));
      }
      final taken = tester.getTopLeft(sheet).dy;
      expect(taken, greaterThan(top));
      for (var i = 0; i < 10; i++) {
        await g.moveBy(const Offset(0, 20));
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(
        tester.getTopLeft(sheet).dy - taken,
        moreOrLessEquals(200, epsilon: 0.5),
      );
      for (var i = 0; i < 5; i++) {
        await g.moveBy(const Offset(0, -20));
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(
        tester.getTopLeft(sheet).dy - taken,
        moreOrLessEquals(100, epsilon: 0.5),
      );
      await g.up();
      await settle(tester);
    },
  );

  testWidgets(
    'a pull on the handle moves and closes the sheet by the same rule',
    (tester) async {
      await openMenu(tester);
      final top = tester.getTopLeft(sheet).dy;
      final g = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('sheet-drag-handle'))),
      );
      for (var i = 0; i < 12; i++) {
        await g.moveBy(const Offset(0, 20));
        await tester.pump(const Duration(milliseconds: 16));
      }
      // Past the touch slop, one to one.
      expect(tester.getTopLeft(sheet).dy - top, greaterThan(200));
      await g.up();
      await settle(tester);
      expect(sheet, findsNothing);
    },
  );
}
