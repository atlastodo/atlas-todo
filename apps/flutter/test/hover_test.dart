// HV-1: what a hover or press lights up is the thing itself; menus open from it.

import 'package:flutter_test/flutter_test.dart';

import 'support/app.dart';

void main() {
  testWidgets(
    'HV-1: Postpone opens its days from the chip, with no tooltip repeating it',
    (tester) async {
      await pumpApp(tester);
      await tester.tap(find.text('Plan day'));
      await settle(tester);
      expect(find.byTooltip('Postpone'), findsNothing);
      await tester.tap(find.text('Postpone').first);
      await settle(tester);
      expect(find.text('Tomorrow'), findsWidgets);
      await tester.tap(find.text('Tomorrow').last);
      await settle(tester);
      expect(find.text('Moves to Tomorrow'), findsOneWidget);
    },
  );

  testWidgets(
    'HV-1: a menu icon opens against itself; disabled, it does nothing',
    (tester) async {
      final store = await pumpApp(tester, empty: true);
      store.addTask(title: 'Pack bags');
      await openSidebar(tester, 'Inbox');
      await tester.tap(find.text('Select'));
      await settle(tester);
      // Nothing selected: Priority is off.
      await tester.tap(find.byTooltip('Priority'), warnIfMissed: false);
      await settle(tester);
      expect(find.text('Priority 1'), findsNothing);

      await tester.tap(find.text('Pack bags').first);
      await settle(tester);
      final icon = tester.getRect(find.byTooltip('Priority'));
      await tester.tap(find.byTooltip('Priority'));
      await settle(tester);
      final item = find.text('Priority 1');
      expect(item, findsOneWidget);
      // Against the icon: under it, or above it when there is no room below (a bottom toolbar).
      final at = tester.getRect(item);
      expect(at.top >= icon.bottom - 1 || at.bottom <= icon.top + 1, isTrue);
      await tester.tap(item);
      await settle(tester);
      expect(store.tasks.single.priority, 1);
      await tester.pump(const Duration(seconds: 15));
    },
  );
}
