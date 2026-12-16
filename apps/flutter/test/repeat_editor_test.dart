// RP-1: the structured repeat editor in the task detail.

import 'package:atlas/ui/nav.dart';
import 'package:atlas/ui/widgets/common.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app.dart';

void main() {
  testWidgets(
    'interval stepper, weekday toggles and after-completion build the rule',
    (tester) async {
      final store = await pumpApp(tester, empty: true);
      final t = store.addTask(title: 'Gym');
      Nav.of(tester.element(find.byType(PageHeader).first)).openTask(t);
      await settle(tester);
      final props = find
          .ancestor(of: find.text('P1').last, matching: find.byType(Scrollable))
          .first;
      Future<void> tap(Finder f) async {
        if (f.evaluate().isEmpty) {
          await tester.scrollUntilVisible(f, 150, scrollable: props);
        }
        await Scrollable.ensureVisible(tester.element(f), alignment: 0.5);
        await tester.pump();
        await tester.tap(f);
        await settle(tester);
      }

      await tap(find.text('Weekly'));
      expect(t.recurrence, startsWith('FREQ=WEEKLY'));
      await tap(find.byKey(const ValueKey('interval-plus')));
      expect(t.recurrence, contains('INTERVAL=2'));
      expect(find.text('weeks'), findsOneWidget);
      await tap(find.byKey(const ValueKey('day-0')));
      await tap(find.byKey(const ValueKey('day-3')));
      expect(t.recurrence, contains('BYDAY=MO,TH'));
      expect(find.byKey(const ValueKey('rule-summary')), findsOneWidget);
      await tap(find.byKey(const ValueKey('day-0')));
      expect(t.recurrence, contains('BYDAY=TH'));
      await tap(find.byKey(const ValueKey('interval-minus')));
      expect(t.recurrence, isNot(contains('INTERVAL')));
      await tester.pump(const Duration(seconds: 15));
    },
  );
}
