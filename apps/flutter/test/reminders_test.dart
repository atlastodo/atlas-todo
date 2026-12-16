// RM-*, HR-1: reminders (partly ported from reminders.test.ts and reminderSchedule.test.ts).

import 'dart:io';

import 'package:atlas/core/quick_add.dart';
import 'package:atlas/core/reminders.dart';
import 'package:atlas/core/zoned_time.dart';
import 'package:atlas/data/models.dart';
import 'package:atlas/data/notifications.dart';
import 'package:atlas/data/store.dart';
import 'package:atlas/ui/nav.dart';
import 'package:atlas/ui/widgets/common.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/app.dart';
import 'support/zones.dart';

const now = 1700000000000;
Reminder rem({
  String id = 'r1',
  String taskId = 't1',
  int? at,
  int? offset,
  int? fired,
}) => Reminder(
  id: id,
  taskId: taskId,
  at: at,
  offsetMinBeforeDue: offset,
  firedAt: fired,
  createdAt: 0,
);
int utc(int y, int m, int d, int h, int mi) =>
    DateTime.utc(y, m, d, h, mi).millisecondsSinceEpoch;

AppStore emptyStoreForReminders() => AppStore(
  QuickAddLexicons.fromJson(
    File('assets/quick_add_lexicons.json').readAsStringSync(),
  ),
);

void main() {
  final u = zone('UTC'),
      ny = zone('America/New_York'),
      tokyo = zone('Asia/Tokyo');

  group('reminderFireAt', () {
    test('absolute, offset, and no due date', () {
      expect(reminderFireAt(rem(at: now), task('t1')), now);
      expect(
        reminderFireAt(rem(offset: 30), task('t1', dueAt: now)),
        now - 30 * 60000,
      );
      expect(reminderFireAt(rem(offset: 30), task('t1')), isNull);
    });
    test('day-based offsets on an all-day task fire at 09:00 that many days before', () {
      final friday = utc(2026, 9, 11, 23, 59);
      final t = task('t1', dueAt: friday);
      expect(reminderFireAt(rem(offset: 1440), t, u), utc(2026, 9, 10, 9, 0));
      expect(
        reminderFireAt(rem(offset: 7 * 1440), t, u),
        utc(2026, 9, 4, 9, 0),
      );
      expect(reminderFireAt(rem(offset: 10), t, u), friday - 10 * 60000);
    });
    test('the 09:00 anchor resolves in the given zone, across DST too', () {
      final due = makeInstant(2026, 6, 15, 23, 59, 0, ny);
      expect(
        reminderFireAt(rem(offset: 1440), task('t1', dueAt: due), ny),
        utc(2026, 7, 14, 13, 0),
      );
      expect(
        reminderFireAt(rem(offset: 1440), task('t1', dueAt: due), tokyo),
        due - 1440 * 60000,
      );
      final march = makeInstant(2026, 2, 15, 23, 59, 0, ny);
      expect(
        reminderFireAt(rem(offset: 1440), task('t1', dueAt: march), ny),
        utc(2026, 3, 14, 13, 0),
      );
    });
  });

  group('morningReminderOffset', () {
    final friday = utc(2026, 9, 11, 23, 59),
        thursdayNoon = utc(2026, 9, 10, 12, 0);
    test('attaches to an all-day due, firing 09:00 that day', () {
      expect(morningReminderOffset(friday, thursdayNoon, u), 0);
      expect(
        reminderFireAt(rem(offset: 0), task('t1', dueAt: friday), u),
        utc(2026, 9, 11, 9, 0),
      );
    });
    test('skips a timed due, no due, or a morning already past', () {
      expect(
        morningReminderOffset(utc(2026, 9, 11, 14, 0), thursdayNoon, u),
        isNull,
      );
      expect(morningReminderOffset(null, thursdayNoon, u), isNull);
      expect(morningReminderOffset(friday, utc(2026, 9, 11, 10, 0), u), isNull);
      expect(morningReminderOffset(friday, utc(2026, 9, 11, 8, 0), u), 0);
    });
  });

  group('due reminders', () {
    test(
      'due once passed, not again once fired, again once its instant moves',
      () {
        final t = {'t1': task('t1')};
        expect(
          splitDueReminders([rem(at: now - 1000)], t, now).fire,
          hasLength(1),
        );
        expect(
          splitDueReminders(
            [rem(at: now - 1000, fired: now - 500)],
            t,
            now,
          ).fire,
          isEmpty,
        );
        expect(
          splitDueReminders(
            [rem(at: now - 1000, fired: now - 5000)],
            t,
            now,
          ).fire,
          hasLength(1),
        );
        expect(splitDueReminders([rem(at: now + 1000)], t, now).fire, isEmpty);
      },
    );
    test('more than 15 minutes late is only stamped; completed or missing tasks are left out', () {
      final late = splitDueReminders(
        [rem(at: now - reminderStaleAfterMs - 1)],
        {'t1': task('t1')},
        now,
      );
      expect([late.fire.length, late.stale.length], [0, 1]);
      expect(
        splitDueReminders(
          [rem(at: now - 1)],
          {'t1': task('t1', isCompleted: true)},
          now,
        ).fire,
        isEmpty,
      );
      expect(splitDueReminders([rem(at: now - 1)], {}, now).fire, isEmpty);
    });
  });

  group('schedule', () {
    test('futureReminders: future, unfired, open; with the first note line as body', () {
      final t = task('t1', dueAt: now + 3600000)
        ..notes = '\n  Bring the forms \nand pens';
      final out = futureReminders(
        [
          rem(at: now + 1000),
          rem(id: 'r2', at: now - 1),
          rem(id: 'r3', offset: 30),
        ],
        {'t1': t},
        now,
      );
      expect(out.map((s) => s.reminderId), ['r1', 'r3']);
      expect(out.first.body, 'Bring the forms');
      expect(out.last.fireAt, now + 3600000 - 30 * 60000);
    });
    test('diffSchedule: idempotent, cancels the unwanted, moves the moved, cancels adopted ids', () {
      final a = ScheduledReminder('a', 10, 'A'),
          b = ScheduledReminder('b', 20, 'B');
      var d = diffSchedule([a, b], {});
      expect(d.toSchedule.map((s) => s.reminderId), ['a', 'b']);
      d = diffSchedule([a, b], {'a': 10, 'b': 20});
      expect([d.toSchedule, d.toCancel], [isEmpty, isEmpty]);
      d = diffSchedule([ScheduledReminder('a', 11, 'A')], {'a': 10, 'b': 20});
      expect(
        [d.toSchedule.map((s) => s.reminderId).toList(), d.toCancel],
        [
          ['a'],
          ['a', 'b'],
        ],
      );
      d = diffSchedule([a], {'a': 10, 'old': null});
      expect(d.toCancel, ['old']);
      d = diffSchedule([a, b], {'a': 10, 'b': 20}, reworded: {'a'});
      expect(
        [d.toSchedule, d.toCancel],
        [
          [a],
          isEmpty,
        ],
      );
    });
  });

  test('habit nudges: scheduled days ahead, none once recorded or the period is met', () {
    final start = DateTime(
      2026,
      3,
      2,
      8,
    ).millisecondsSinceEpoch; // a Monday, 08:00 local
    final h = Habit(
      id: 'h',
      name: 'Read',
      color: '#000',
      createdAt: start - 30 * 86400000,
    )..reminderTime = '07:30';
    var out = habitReminders([h], (_) => {}, start);
    expect(
      out.first.reminderId,
      habitReminderId('h', '2026-03-03'),
      reason: 'today 07:30 is past',
    );
    expect(out, hasLength(7));
    out = habitReminders([h], (_) => {'2026-03-03': CheckinState.done}, start);
    expect(
      out.map((s) => s.reminderId),
      isNot(contains(habitReminderId('h', '2026-03-03'))),
    );
    final weekly = Habit(
      id: 'w',
      name: 'Run',
      color: '#000',
      goal: HabitGoal.weekly,
      target: 1,
      createdAt: start - 30 * 86400000,
    )..reminderTime = '18:00';
    out = habitReminders(
      [weekly],
      (_) => {'2026-03-02': CheckinState.done},
      start,
      weekStartsOn: 1,
    );
    // The week (Mon 2 – Sun 8 March) is met: the first nudge is next Monday's.
    expect(out.first.reminderId, habitReminderId('w', '2026-03-09'));
    expect(habitReminders([h..reminderTime = null], (_) => {}, start), isEmpty);
    expect(
      habitReminders([h..reminderTime = '25:99'], (_) => {}, start),
      isEmpty,
      reason: 'invalid HH:MM is rejected',
    );
  });

  test('HR-1: habit reminders respect TimeZoneRules.current and fire in check() on non-scheduling platforms', () async {
    final prev = TimeZoneRules.current;
    addTearDown(() => TimeZoneRules.current = prev);
    TimeZoneRules.current = tokyo;

    SharedPreferences.setMockInitialValues({});
    final store = emptyStoreForReminders();
    final t0 = makeInstant(2026, 3, 2, 9, 5, 0, tokyo); // 09:05 Tokyo
    final h = Habit(
      id: 'h-tz',
      name: 'Stretch',
      color: '#000',
      createdAt: t0 - 86400000,
      reminderTime: '09:00',
    );
    store.habits.add(h);

    final io = RecordingNotifier(schedules: false);
    final service = ReminderService(store, io)..clock = () => t0;
    await service.start();
    expect(io.shown, ['Stretch']);
    // Second check does not double-fire.
    service.check();
    expect(io.shown, ['Stretch']);
    service.dispose();

    // Future schedule also uses TimeZoneRules.current (Tokyo), not OS local.
    final before = makeInstant(2026, 3, 2, 8, 0, 0, tokyo);
    final scheduled = habitReminders([h], (_) => {}, before);
    expect(scheduled.first.fireAt, makeInstant(2026, 3, 2, 9, 0, 0, tokyo));
  });

  test('RM-3, SH-8: notification Complete and Snooze are ignored for read-only shared projects', () async {
    SharedPreferences.setMockInitialValues({});
    final store = emptyStoreForReminders();
    final p = store.addProject('Shared');
    store.actorId = 'me';
    store.members = [
      ProjectMember(projectId: p.id, userId: 'owner', role: 'owner'),
      ProjectMember(projectId: p.id, userId: 'me', role: 'commenter'),
    ];
    final t = store.addTask(title: 'Locked', projectId: p.id);
    final r = store.setReminder(t, at: store.now - 1000);
    final origAt = r.at;

    final io = RecordingNotifier();
    final service = ReminderService(store, io)..clock = () => store.now;
    await service.start();
    io.respond!(r.id, reminderSnoozeAction);
    expect(store.reminderOf(t.id)!.at, origAt);
    io.respond!(r.id, reminderCompleteAction);
    expect(store.task(t.id)!.isCompleted, isFalse);
    service.dispose();
  });

  group('RM-3: the OS delivers', () {
    late AppStore store;
    late RecordingNotifier io;
    late int clock;
    ReminderService launch() => ReminderService(store, io)..clock = () => clock;
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      store = emptyStoreForReminders();
      io = RecordingNotifier();
      clock = store.now;
    });

    test(
      'a delivered notification stays until its task is completed',
      () async {
        final t = store.addTask(title: 'Call');
        final r = store.setReminder(t, at: clock + 60000);
        final service = launch();
        await service.start();
        clock += 90000;
        service.check();
        await service.reconcile();
        expect([io.cancelled, io.shown], [isEmpty, isEmpty]);
        store.toggleTask(t);
        await service.reconcile();
        expect(io.cancelled, [r.id]);
        service.dispose();
      },
    );

    test(
      'one delivered while the app was closed is not announced again',
      () async {
        final t = store.addTask(title: 'Call');
        final r = store.setReminder(t, at: clock + 60000);
        final service = launch();
        await service.start();
        service.dispose();
        io.deliver(r.id);
        clock += 90000;
        // One the OS never had (it came in by sync) still is.
        store.setReminder(store.addTask(title: 'New'), at: clock - 1000);
        final again = launch();
        await again.start();
        expect(
          [io.shown, io.cancelled],
          [
            ['New'],
            isEmpty,
          ],
        );
        again.dispose();
      },
    );

    test('a changed title or first note line is booked anew', () async {
      final t = store.addTask(title: 'Call');
      final r = store.setReminder(t, at: clock + 60000);
      final service = launch();
      await service.start();
      store.updateTask(t, (x) {
        x.title = 'Call Ann';
        x.notes = 'Her new number';
      });
      await service.reconcile();
      final b = io.booking[r.id]!;
      expect([b.title, b.body], ['Call Ann', 'Her new number']);
      service.dispose();
    });
  });

  test('planReminderResponse: complete, snooze an hour, ignore the rest', () {
    final t = {'t1': task('t1')};
    expect(
      planReminderResponse(
        'r1',
        reminderCompleteAction,
        reminders: [rem()],
        tasks: t,
        now: now,
      ),
      isA<CompleteTask>(),
    );
    final s = planReminderResponse(
      'r1',
      reminderSnoozeAction,
      reminders: [rem()],
      tasks: t,
      now: now,
    ) as SnoozeReminder;
    expect(s.at, now + snoozeIntervalMs);
    expect(
      planReminderResponse(
        'r1',
        'other',
        reminders: [rem()],
        tasks: t,
        now: now,
      ),
      isA<IgnoreAction>(),
    );
    expect(
      planReminderResponse(
        'gone',
        reminderCompleteAction,
        reminders: [rem()],
        tasks: t,
        now: now,
      ),
      isA<IgnoreAction>(),
    );
    expect(
      planReminderResponse(
        'r1',
        reminderCompleteAction,
        reminders: [rem()],
        tasks: {'t1': task('t1', isCompleted: true)},
        now: now,
      ),
      isA<IgnoreAction>(),
    );
  });

  testWidgets(
    'RM-3: a notification that started the app opens its task once the app is up; Complete from it completes',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final store = await pumpApp(tester, empty: true);
      final open = store.addTask(title: 'Water plants');
      final done = store.addTask(title: 'Pay rent');
      final ro = store.setReminder(open, at: store.now - 1000);
      final rd = store.setReminder(done, at: store.now - 1000);

      final tapped = RecordingNotifier()..launch = (ro.id, null);
      final service = ReminderService(store, tapped)..clock = () => store.now;
      await tester.runAsync(service.start);
      final opened = <String>[];
      service.onOpen = (t) => opened.add(t.title);
      expect(opened, ['Water plants']);
      service.dispose();

      final completed = RecordingNotifier()
        ..launch = (rd.id, reminderCompleteAction);
      final again = ReminderService(store, completed)..clock = () => store.now;
      await tester.runAsync(again.start);
      expect(store.task(done.id)!.isCompleted, isTrue);
      again.dispose();
      await tester.pump(const Duration(seconds: 15));
    },
  );

  testWidgets(
    'the service books, announces, stamps and handles Snooze; quick add adds a morning reminder',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final store = await pumpApp(tester, empty: true);
      final io = RecordingNotifier();
      final service = ReminderService(store, io)..clock = () => store.now;
      store.reminderService = service;
      await tester.runAsync(service.start);
      final t = store.addTask(title: 'Call the bank');
      final r = store.setReminder(t, at: store.now + 3600000);
      await tester.runAsync(service.reconcile);
      expect(io.booking.keys, [r.id]);
      expect(io.booking[r.id]!.title, 'Call the bank');

      store.setReminder(t, at: store.now - 1000);
      await tester.runAsync(service.reconcile);
      expect(io.booking, isEmpty);
      service.check();
      expect(io.shown, ['Call the bank']);
      expect(store.reminderOf(t.id)!.firedAt, isNotNull);
      service.check();
      expect(io.shown, hasLength(1));

      io.respond!(r.id, reminderSnoozeAction);
      expect(
        store.reminderOf(t.id)!.at,
        closeTo(store.now + snoozeIntervalMs, 1000),
      );
      expect(store.reminderOf(t.id)!.firedAt, isNull);
      io.respond!(r.id, reminderCompleteAction);
      expect(store.task(t.id)!.isCompleted, isTrue);

      store.setPrefs((x) => x.remindersEnabled = false);
      await tester.runAsync(service.reconcile);
      expect(io.booking, isEmpty);
      store.setPrefs((x) => x.remindersEnabled = true);

      final day = store.addFromQuickAdd('Pay rent in 3 days')!;
      expect(store.reminderOf(day.id)?.offsetMinBeforeDue, 0);
      final timed = store.addFromQuickAdd('Dentist in 3 days at 14:00')!;
      expect(store.reminderOf(timed.id), isNull);
      service.dispose();
      await tester.pump(const Duration(seconds: 15));
    },
  );

  testWidgets('the task detail sets, offsets and removes a reminder', (
    tester,
  ) async {
    final store = await pumpApp(tester, empty: true);
    final t = store.addTask(
      title: 'Renew passport',
      dueAt: endOfDay(store.now + 5 * 86400000),
    );
    Nav.of(tester.element(find.byType(PageHeader).first)).openTask(t);
    await settle(tester);
    final chip = find.byKey(const ValueKey('reminder-offset-1440'));
    await tester.ensureVisible(chip);
    await tester.tap(chip);
    await settle(tester);
    expect(store.reminderOf(t.id)!.offsetMinBeforeDue, 1440);
    expect(find.textContaining('Add reminder'), findsNothing);
    await Scrollable.ensureVisible(
      tester.element(find.byTooltip('Remove reminder')),
      alignment: 0.5,
    );
    await settle(tester);
    await tester.tap(find.byTooltip('Remove reminder'));
    await settle(tester);
    expect(store.reminderOf(t.id), isNull);
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Undo'));
    await settle(tester);
    expect(store.reminderOf(t.id), isNotNull);
    await tester.pump(const Duration(seconds: 15));
  });

  testWidgets('the permissions sheet shows live status and asks', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final store = await pumpApp(tester, empty: true);
    final io = RecordingNotifier()..exact = false;
    store.reminderService = ReminderService(store, io);
    Nav.of(tester.element(find.byType(PageHeader).first))
        .go(const Destination(DestKind.settings));
    await settle(tester);
    await tester.tap(find.widgetWithText(ListTile, 'Notifications'));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('open-permissions')));
    await settle(tester);
    expect(find.byKey(const ValueKey('permissions-sheet')), findsOneWidget);
    expect(find.text('Allow'), findsNWidgets(2));
    await tester.tap(find.text('Allow').first);
    await settle(tester);
    expect(io.perm, NotifyPermission.granted);
    await tester.tap(find.text('Allow'));
    await settle(tester);
    expect(find.text('Allow'), findsNothing);
    await tester.tap(find.text('Done'));
    await settle(tester);
    expect(
      (await SharedPreferences.getInstance()).getBool(
        'atlas.permissionsSheet.seen',
      ),
      isTrue,
    );
    await tester.pump(const Duration(seconds: 15));
  });
}
