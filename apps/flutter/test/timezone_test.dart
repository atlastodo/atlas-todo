// TZ-1 / TZ-2: the time-zone preference and the "your time zone changed" prompt; T-SW-7: the due
// dialog's quick dates are the task menu's.

import 'package:atlas/core/iana_zone.dart';
import 'package:atlas/core/format.dart' show formatDateLong;
import 'package:atlas/core/quick_schedule.dart';
import 'package:atlas/core/zoned_time.dart';
import 'package:atlas/data/models.dart';
import 'package:atlas/ui/shell.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app.dart';

void main() {
  tearDown(() => TimeZoneRules.current = const LocalZone());

  test('shiftWallClockToZone keeps the clock time', () {
    final cph = zoneByName('Europe/Copenhagen'),
        ny = zoneByName('America/New_York');
    final nine = makeInstant(2026, 5, 10, 9, 0, 0, cph);
    final moved = shiftWallClockToZone(nine, cph, ny);
    final p = zonedParts(moved, ny);
    expect([p.month, p.day, p.hour, p.minute], [5, 10, 9, 0]);
    expect(moved - nine, 6 * 3600000);
  });

  testWidgets(
    'TZ-2: acknowledgeTimezone(reschedule: true) shifts startAt and absolute reminders, skipping read-only shared projects',
    (tester) async {
      final store = await pumpApp(tester, empty: true);
      final cph = zoneByName('Europe/Copenhagen');
      final atNine = makeInstant(2026, 5, 10, 9, 0, 0, cph);
      final atEight = makeInstant(2026, 5, 10, 8, 0, 0, cph);
      final editable = store.addTask(title: 'Mine', dueAt: atNine)
        ..startAt = atEight;
      final rem = store.setReminder(editable, at: atEight);

      final roProject = store.addProject('Read only');
      store.actorId = 'me';
      store.members = [
        ProjectMember(projectId: roProject.id, userId: 'owner', role: 'owner'),
        ProjectMember(projectId: roProject.id, userId: 'me', role: 'commenter'),
      ];
      final roTask = store.addTask(
        title: 'Commenter task',
        projectId: roProject.id,
        dueAt: atNine,
      )..startAt = atEight;
      final roRem = store.setReminder(roTask, at: atEight);

      store.setPrefs((p) => p.lastSeenTimezone = 'Europe/Copenhagen');
      store.deviceZone = 'America/New_York';
      store.acknowledgeTimezone(reschedule: true);

      expect(store.task(editable.id)!.dueAt, atNine + 6 * 3600000);
      expect(store.task(editable.id)!.startAt, atEight + 6 * 3600000);
      expect(store.reminderOf(editable.id)!.at, atEight + 6 * 3600000);
      expect(rem.at, atEight + 6 * 3600000);
      // Read-only shared project tasks and reminders stay untouched.
      expect(store.task(roTask.id)!.dueAt, atNine);
      expect(store.task(roTask.id)!.startAt, atEight);
      expect(roRem.at, atEight);
      await tester.pump(const Duration(seconds: 15));
    },
  );

  testWidgets(
    'a pinned zone becomes the app zone; clearing it follows the device',
    (tester) async {
      final store = await pumpApp(tester);
      store.setPrefs((p) => p.timezone = 'Asia/Tokyo');
      expect(TimeZoneRules.current, isA<IanaZone>());
      expect((TimeZoneRules.current as IanaZone).name, 'Asia/Tokyo');
      store.setPrefs((p) => p.timezone = '');
      expect(TimeZoneRules.current, isA<LocalZone>());
      await tester.pump(const Duration(seconds: 15));
    },
  );

  Future<void> moved(WidgetTester tester, {required bool reschedule}) async {
    final store = await pumpApp(tester);
    final cph = zoneByName('Europe/Copenhagen');
    final t = store.liveTasks.firstWhere((t) => !t.isCompleted);
    final due = makeInstant(2026, 5, 10, 9, 0, 0, cph);
    store.updateTask(t, (x) => x.dueAt = due);
    store.setPrefs((p) => p.lastSeenTimezone = 'Europe/Copenhagen');
    store.deviceZone = 'America/New_York';
    // Any rebuild of the shell notices.
    store.setPrefs((p) => p.showWeekNumbers = !p.showWeekNumbers);
    await settle(tester);
    expect(find.byKey(const ValueKey('timezone-prompt')), findsOneWidget);
    expect(
      find.textContaining('from Europe/Copenhagen to America/New_York'),
      findsOneWidget,
    );
    await tester.tap(find.text(reschedule ? 'Reschedule' : 'Keep as-is'));
    await settle(tester);
    expect(find.byKey(const ValueKey('timezone-prompt')), findsNothing);
    expect(store.prefs.lastSeenTimezone, 'America/New_York');
    expect(store.task(t.id)!.dueAt, reschedule ? due + 6 * 3600000 : due);
    expect(find.byType(AppShell), findsOneWidget);
    await tester.pump(const Duration(seconds: 15));
  }

  testWidgets(
    'a moved device offers to reschedule, and Reschedule keeps clock times',
    (tester) => moved(tester, reschedule: true),
  );
  testWidgets(
    'Keep as-is only records the new zone',
    (tester) => moved(tester, reschedule: false),
  );

  testWidgets('a pinned zone never prompts', (tester) async {
    final store = await pumpApp(tester);
    store.setPrefs((p) {
      p.lastSeenTimezone = 'Europe/Copenhagen';
      p.timezone = 'Europe/Copenhagen';
    });
    store.deviceZone = 'America/New_York';
    store.setPrefs((p) => p.showWeekNumbers = !p.showWeekNumbers);
    await settle(tester);
    expect(find.byKey(const ValueKey('timezone-prompt')), findsNothing);
    await tester.pump(const Duration(seconds: 15));
  });

  testWidgets(
    'TZ-1, T-SW-7: under a pinned zone the due dialog picks all-day dates there, the menu\'s days',
    (tester) async {
      final store = await pumpApp(tester);
      // Fourteen hours ahead of UTC: a day apart from most devices for part of every day.
      store.setPrefs((p) => p.timezone = 'Pacific/Kiritimati');
      final t = store.today.firstWhere((t) => t.parentId == null);
      store.updateTask(
        t,
        (x) => x.dueAt = endOfDay(store.now),
      ); // all day there
      await tester.tap(find.text(t.title).first);
      await settle(tester);
      final options = {
        for (final o in quickScheduleOptions(store.now)) o.key: o.dueAt,
      };
      for (final (label, key) in [
        ('Tomorrow', QuickScheduleKey.tomorrow),
        ('This weekend', QuickScheduleKey.weekend),
      ]) {
        await tester.tap(
          find.text(formatDateLong(store.task(t.id)!.dueAt!)).first,
        );
        await settle(tester);
        await tester.tap(find.text(label).last);
        await settle(tester);
        final picked = store.task(t.id)!.dueAt!;
        expect(isAllDay(picked), isTrue, reason: label);
        expect(picked, options[key], reason: label);
      }
      await tester.pump(const Duration(seconds: 15));
    },
  );
}
