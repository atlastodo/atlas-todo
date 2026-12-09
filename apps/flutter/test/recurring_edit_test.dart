// RE-1: "Just this task" or "This and future tasks" (ported from taskOps.test.ts updateRecurringTask).

import 'dart:io';

import 'package:atlas/core/quick_add.dart';
import 'package:atlas/core/zoned_time.dart';
import 'package:atlas/data/store.dart';
import 'package:atlas/ui/nav.dart';
import 'package:atlas/ui/widgets/common.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app.dart';

const day = 86400000;

AppStore newStore() => AppStore(
  QuickAddLexicons.fromJson(
    File('assets/quick_add_lexicons.json').readAsStringSync(),
  ),
);
int at(String iso) => DateTime.parse('${iso}T00:00:00Z').millisecondsSinceEpoch;

void main() {
  setUp(() => TimeZoneRules.current = const UtcZone());
  tearDown(() => TimeZoneRules.current = const LocalZone());

  test('all occurrences edits in place', () {
    final s = newStore();
    final t = s.addTask(
      title: 'Weekly team sync',
      dueAt: 100000,
      recurrence: 'FREQ=WEEKLY',
      priority: 2,
    );
    s.editRecurring(t, (x) {
      x.title = 'Weekly sprint sync';
      x.priority = 1;
    }, thisOnly: false);
    expect(s.tasks, hasLength(1));
    expect(
      [t.title, t.priority, t.recurrence],
      ['Weekly sprint sync', 1, 'FREQ=WEEKLY'],
    );
  });

  test('this occurrence detaches a one-off and spawns the series from the next occurrence', () {
    final s = newStore();
    final anchor = DateTime.parse('2026-05-10T10:00:00Z')
        .millisecondsSinceEpoch;
    final t = s.addTask(
      title: 'Clean kitchen',
      dueAt: anchor,
      recurrence: 'FREQ=WEEKLY',
      priority: 3,
    );
    s.editRecurring(t, (x) {
      x.title = 'Clean kitchen deeply';
      x.dueAt = anchor + day;
      x.priority = 1;
    }, thisOnly: true);
    expect(s.tasks, hasLength(2));
    expect(
      [t.title, t.dueAt, t.priority, t.recurrence],
      ['Clean kitchen deeply', anchor + day, 1, null],
    );
    final next = s.tasks.firstWhere((x) => x.id != t.id);
    expect(
      [next.title, next.priority, next.recurrence, next.dueAt],
      ['Clean kitchen', 3, 'FREQ=WEEKLY', anchor + 7 * day],
    );
  });

  test('a rule change is a series edit even for this occurrence: no fork', () {
    final s = newStore();
    final t = s.addTask(
      title: 'Water plants',
      dueAt: 5000,
      recurrence: 'FREQ=DAILY;INTERVAL=3',
    );
    s.editRecurring(
      t,
      (x) => x.recurrence = 'FREQ=DAILY;INTERVAL=3;MODE=COMPLETION',
      thisOnly: true,
    );
    expect(s.tasks, hasLength(1));
    expect(t.recurrence, 'FREQ=DAILY;INTERVAL=3;MODE=COMPLETION');
    s.editRecurring(t, (x) => x.recurrence = null, thisOnly: true);
    expect(s.tasks, hasLength(1));
    expect(t.recurrence, isNull);
  });

  test('a series due-date move re-anchors the month day', () {
    final s = newStore();
    final t = s.addTask(
      title: 'rent',
      dueAt: at('2023-01-31'),
      recurrence: 'FREQ=MONTHLY',
    );
    s.editRecurring(t, (x) => x.dueAt = at('2023-01-15'), thisOnly: false);
    expect(t.recurrence, 'FREQ=MONTHLY;BYMONTHDAY=15');
  });

  test('detaching one occurrence leaves the series on its day', () {
    final s = newStore();
    final t = s.addTask(title: 'rent', dueAt: at('2023-01-31'));
    t.recurrence = 'FREQ=MONTHLY';
    s.editRecurring(t, (x) => x.dueAt = at('2023-01-20'), thisOnly: true);
    final series = s.tasks.firstWhere((x) => x.id != t.id);
    expect(
      DateTime.fromMillisecondsSinceEpoch(
        series.dueAt!,
        isUtc: true,
      ).toIso8601String().substring(0, 10),
      '2023-02-28',
    );
    expect(series.recurrence, 'FREQ=MONTHLY;BYMONTHDAY=31');
  });

  testWidgets('the detail asks, and Just this task forks', (tester) async {
    final store = await pumpApp(tester, empty: true);
    final t = store.addTask(
      title: 'Standup',
      dueAt: store.now + day,
      recurrence: 'FREQ=DAILY',
      priority: 4,
    );
    Nav.of(tester.element(find.byType(PageHeader).first)).openTask(t);
    await settle(tester);
    await tester.ensureVisible(find.text('P1').last);
    await tester.tap(find.text('P1').last);
    await settle(tester);
    expect(find.byKey(const ValueKey('recurring-edit')), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await settle(tester);
    expect(t.priority, 4);
    await tester.ensureVisible(find.text('P1').last);
    await tester.tap(find.text('P1').last);
    await settle(tester);
    await tester.tap(find.text('Just this task'));
    await settle(tester);
    expect(t.priority, 1);
    expect(t.recurrence, isNull);
    expect(store.tasks.where((x) => x.title == 'Standup'), hasLength(2));
    await tester.pump(const Duration(seconds: 15));
  });
}
