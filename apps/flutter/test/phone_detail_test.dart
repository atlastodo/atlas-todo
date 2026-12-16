// T-D-P-1 / T-M-2: task detail as a pull-down sheet on phones, its ⋯ actions as an action sheet.

import 'package:material_ui/material_ui.dart';
import 'package:atlas/core/zoned_time.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app.dart';

void main() {
  testWidgets(
    'T-D-1: a phone opens the detail as a sheet; ⋯ shows an action sheet; a pull down closes it',
    (tester) async {
      final store = await pumpApp(tester, size: phone);
      final t = store.today.firstWhere((t) => t.parentId == null);
      await tester.tap(find.text(t.title).first);
      await settle(tester);
      final sheet = find.byKey(const ValueKey('task-detail-sheet'));
      expect(sheet, findsOneWidget);

      await tester.tap(
        find.descendant(of: sheet, matching: find.byTooltip('More')),
      );
      await settle(tester);
      final actions = find.byKey(const ValueKey('task-action-sheet'));
      expect(actions, findsOneWidget);
      await tester.tap(
        find.descendant(of: actions, matching: find.byTooltip('Priority 1')),
      );
      await settle(tester);
      expect(actions, findsNothing);
      expect(store.task(t.id)!.priority, 1);

      await tester.flingFrom(
        tester.getTopLeft(sheet) + const Offset(200, -12),
        const Offset(0, 700),
        2500,
      );
      await settle(tester);
      expect(sheet, findsNothing);
      await tester.pump(const Duration(seconds: 15));
    },
  );

  testWidgets('T-D-5: start date with a time, All day and Clear', (
    tester,
  ) async {
    final store = await pumpApp(tester);
    final t = store.today.firstWhere((t) => t.parentId == null);
    final day = DateTime(2026, 12, 10);
    store.updateTask(
      t,
      (x) => x.startAt = DateTime(
        day.year,
        day.month,
        day.day,
        23,
        59,
      ).millisecondsSinceEpoch,
    );
    await tester.tap(find.text(t.title).first);
    await settle(tester);
    final time = find.byKey(const ValueKey('start-time'));
    await tester.ensureVisible(time);
    expect(
      find.descendant(of: time, matching: find.text('All day')),
      findsOneWidget,
    );
    await tester.tap(time);
    await settle(tester);
    await tester.tap(find.text('OK')); // 9:00
    await settle(tester);
    final at = DateTime.fromMillisecondsSinceEpoch(store.task(t.id)!.startAt!);
    expect((at.day, at.hour, at.minute), (10, 9, 0));
    await tester.tap(find.text('All day').last);
    await settle(tester);
    expect(isAllDay(store.task(t.id)!.startAt!), isTrue);
    await tester.ensureVisible(find.text('Clear start'));
    await tester.tap(find.text('Clear start'));
    await settle(tester);
    expect(store.task(t.id)!.startAt, isNull);
    await tester.pump(const Duration(seconds: 15));
  });
}
