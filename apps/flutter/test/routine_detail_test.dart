// H-14: the routine detail page, after HabitGroupDetailScreen.test.tsx.

import 'package:atlas/core/habits.dart';
import 'package:atlas/data/models.dart';
import 'package:atlas/data/store.dart';
import 'package:atlas/ui/screens/habits.dart';
import 'package:atlas/ui/widgets/common.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app.dart';

void main() {
  Future<({AppStore store, String groupId, String a, String b})> setUp(
    WidgetTester tester,
  ) async {
    final store = await pumpApp(tester, empty: true);
    final g = store.addHabitGroup('Morning', '#6366f1');
    final a = store.addHabit('Stretch', '#10b981', parentId: g.id);
    final b = store.addHabit('Journal', '#f59e0b', parentId: g.id);
    openHabit(tester.element(find.byType(PageHeader).first), g);
    await settle(tester);
    return (store: store, groupId: g.id, a: a.id, b: b.id);
  }

  testWidgets('takes a habit back out of the group', (tester) async {
    final s = await setUp(tester);
    await tester.tap(find.byTooltip('Take Stretch out of the routine'));
    await settle(tester);
    expect(s.store.habits.firstWhere((h) => h.id == s.a).parentId, isNull);
    expect(find.byTooltip('Take Stretch out of the routine'), findsNothing);
  });

  testWidgets('adds a habit straight into the group', (tester) async {
    final s = await setUp(tester);
    await tester.ensureVisible(find.text('Add a habit to the routine'));
    await tester.tap(find.text('Add a habit to the routine'));
    await settle(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Hydrate');
    await tester.pump();
    await tester.tap(find.text('Add habit'));
    await settle(tester);
    expect(
      s.store.habits.firstWhere((h) => h.name == 'Hydrate').parentId,
      s.groupId,
    );
  });

  testWidgets('renames the group', (tester) async {
    final s = await setUp(tester);
    await tester.tap(find.byTooltip('Rename routine'));
    await settle(tester);
    await tester.enterText(find.byType(TextField).last, 'Mornings');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
    expect(
      s.store.habits.firstWhere((h) => h.id == s.groupId).name,
      'Mornings',
    );
  });

  testWidgets('names the day the routine broke and the habit that broke it', (
    tester,
  ) async {
    final s = await setUp(tester);
    final yesterday = shiftDateKey(s.store.todayKey, -1);
    final a = s.store.habits.firstWhere((h) => h.id == s.a),
        b = s.store.habits.firstWhere((h) => h.id == s.b);
    s.store.setCheckin(a, yesterday, CheckinState.done);
    s.store.setCheckin(b, shiftDateKey(yesterday, -1), CheckinState.done);
    s.store.setCheckin(a, shiftDateKey(yesterday, -1), CheckinState.done);
    await settle(tester);
    final line = tester
        .widget<Text>(find.byKey(const ValueKey('routine-broke')))
        .data!;
    expect(line, startsWith('Last broke on '));
    expect(line, endsWith(': Journal'));
  });
}
