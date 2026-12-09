// CD-1: the Countdowns view.

import 'package:atlas/ui/nav.dart';
import 'package:atlas/ui/widgets/common.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app.dart';

void main() {
  testWidgets(
    'a preset turns on a live card; ✕ removes it; the feature toggle hides the view',
    (tester) async {
      final store = await pumpApp(tester);
      Nav.of(tester.element(find.byType(PageHeader).first))
          .go(const Destination(DestKind.countdowns));
      await settle(tester);
      expect(find.text('No countdowns yet'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilterChip, 'The weekend'));
      await settle(tester);
      expect(store.prefs.countdownPresets, ['weekend']);
      final card = find.byKey(const ValueKey('countdown-weekend'));
      expect(card, findsOneWidget);
      expect(
        find.descendant(
          of: card,
          matching: find.textContaining(RegExp(r'^\d+[dhms] ')),
        ),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('Remove preset'));
      await settle(tester);
      expect(store.prefs.countdownPresets, isEmpty);
      store.setPrefs((p) => p.countdownsEnabled = false);
      await settle(tester);
      expect(find.text('Countdowns'), findsNothing);
    },
  );
}
