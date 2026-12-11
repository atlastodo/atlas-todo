// N-3b: the phone Menu sheet.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:atlas/ui/nav.dart';
import 'package:atlas/ui/widgets/common.dart' show PageHeader;

import 'support/app.dart';

void main() {
  final sheet = find.byKey(const ValueKey('menu-sheet'));

  testWidgets(
    'N-3: Menu lists the sidebar\'s rows in its order; a row goes there and closes it',
    (tester) async {
      await pumpApp(tester, size: const Size(400, 3000));
      await tester.tap(find.text('Menu'));
      await settle(tester);
      expect(sheet, findsOneWidget);
      const order = [
        'Search',
        'Today',
        'Upcoming',
        'Inbox',
        'All tasks',
        'Projects',
        'Calendar',
        'Filters',
        'Habits',
        'Stats',
        'Focus',
        'Countdowns',
        'Activity',
        'Completed',
        'Archive',
        'Recently deleted',
        'Settings',
      ];
      final ys = [
        for (final t in order)
          tester
              .getTopLeft(
                find.descendant(of: sheet, matching: find.text(t)).first,
              )
              .dy,
      ];
      for (var i = 1; i < ys.length; i++) {
        expect(ys[i], greaterThan(ys[i - 1]), reason: order[i]);
      }
      final cal = find.descendant(of: sheet, matching: find.text('Calendar'));
      await tester.tap(cal);
      await settle(tester);
      expect(sheet, findsNothing);
    },
  );

  testWidgets(
    'SY-U-2: Sync details\' way to an account, opened from Menu, closes both and shows Settings',
    (tester) async {
      await pumpApp(tester, size: phone);
      await tester.tap(find.text('Menu'));
      await settle(tester);
      await tester.tap(
        find.descendant(
          of: sheet,
          matching: find.byKey(const ValueKey('sync-badge')),
        ),
      );
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('sync-get-account')));
      await settle(tester);
      expect(sheet, findsNothing);
      expect(find.byKey(const ValueKey('sync-get-account')), findsNothing);
      expect(
        Nav.of(tester.element(find.byType(PageHeader).first)).current.kind,
        DestKind.settings,
      );
      await tester.pump(const Duration(seconds: 15));
    },
  );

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
