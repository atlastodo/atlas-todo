// F-7: a filter's query is edited on its page and saves itself.

import 'package:atlas/ui/nav.dart';
import 'package:atlas/ui/widgets/common.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app.dart';

void main() {
  testWidgets(
    'a valid query saves after a pause; an invalid one shows its error and is not saved',
    (tester) async {
      final store = await pumpApp(tester);
      final f = store.addFilter('Mine', 'today', '#6366f1');
      Nav.of(tester.element(find.byType(PageHeader).first))
          .go(Destination(DestKind.filter, f.id));
      await settle(tester);
      final field = find.byKey(const ValueKey('filter-query'));
      await tester.enterText(field, 'today & (');
      await tester.pump(const Duration(seconds: 1));
      expect(f.query, 'today');
      expect(
        find.descendant(of: field, matching: find.byType(Text)),
        findsWidgets,
      );
      await tester.enterText(field, 'p1');
      await tester.pump(const Duration(seconds: 1));
      expect(store.filters.firstWhere((x) => x.id == f.id).query, 'p1');
    },
  );
}
