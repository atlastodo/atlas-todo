// H-15: in "All", dragging a habit across a routine's edge moves it in or out.

import 'package:atlas/ui/widgets/common.dart';
import 'package:atlas/ui/nav.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app.dart';

void main() {
  testWidgets('drag a habit into a routine and back out', (tester) async {
    final store = await pumpApp(tester, empty: true);
    final top = store.addHabit('Top habit', '#10b981');
    final g = store.addHabitGroup('Morning', '#6366f1');
    final member = store.addHabit('Member', '#f59e0b', parentId: g.id);
    store.reorderHabits([top, g]);
    Nav.of(tester.element(find.byType(PageHeader).first))
        .go(const Destination(DestKind.habits));
    await settle(tester);
    await tester.tap(find.text('All'));
    await settle(tester);

    Future<void> drag(String from, String onto) async {
      final start = tester.getCenter(find.text(from));
      final end = tester.getCenter(find.text(onto));
      final gesture = await tester.startGesture(start);
      await tester.pump(const Duration(milliseconds: 700));
      for (var i = 1; i <= 10; i++) {
        await gesture.moveTo(
          Offset.lerp(start, end + const Offset(0, 8), i / 10)!,
        );
        await tester.pump(const Duration(milliseconds: 30));
      }
      await gesture.up();
      await settle(tester);
    }

    await drag('Top habit', 'Member');
    expect(store.habits.firstWhere((h) => h.id == top.id).parentId, g.id);

    await drag('Member', 'Morning');
    expect(store.habits.firstWhere((h) => h.id == member.id).parentId, isNull);
    await tester.pump(const Duration(seconds: 15));
  });
}
